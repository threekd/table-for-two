"""Shared wishes. Only an explicit member action marks a wish fulfilled."""

from typing import Annotated, Literal
from urllib.parse import urlsplit

from fastapi import APIRouter, Query, Request
from pydantic import BaseModel, BeforeValidator, Field, field_validator, model_validator
from sqlalchemy import case, select, tuple_

from app.db.database import transaction
from app.db.schema_001 import media
from app.db.schema_002 import categories, dish_tags, dishes, recipes, tags
from app.db.schema_004 import meal_items, meals, wishes
from app.modules.catalog.routes import Summary, decode, related, summary, with_favorite
from app.modules.catalog.taxonomy import Id
from app.modules.identity.models import Input
from app.modules.identity.routes import check_session
from app.modules.identity.security import Problem, digest, iso, key, now
from app.modules.meals.models import Day, Note, clean
from app.modules.meals.read import today
from app.modules.media.routes import Media, bind_images, detach, info, wish_cover

router = APIRouter(prefix="/wishes")
State = Literal["pending", "learning", "fulfilled"]
Title = Annotated[str, Field(min_length=1, max_length=100), BeforeValidator(clean)]


class Wish(BaseModel):
    id: str
    rev: int
    name: str
    note: str | None
    source_url: str | None
    image: Media | None
    dish: Summary | None
    state: State
    fulfilled_date: Day | None
    fulfilled_item_id: str | None
    meal_id: str | None
    archived_at: str | None
    updated_at: str


class WishPage(BaseModel):
    items: list[Wish]
    next_cursor: str | None


class WishCreate(Input):
    name: Title
    note: Note = None
    source_url: Annotated[str | None, BeforeValidator(clean)] = None
    image_id: Id | None = None
    dish_id: Id | None = None

    @field_validator("source_url")
    @classmethod
    def url(cls, value):
        if value is not None:
            url = urlsplit(value)
            if (
                url.scheme not in {"https", "http"}
                or not url.hostname
                or any(c.isspace() for c in value)
            ):
                raise ValueError("Invalid URL")
            _ = url.port
        return value


class WishChange(WishCreate):
    rev: int = Field(ge=1)
    name: Title = Field(default_factory=lambda: None)
    state: State = Field(default_factory=lambda: None)
    fulfilled_date: Day | None = None
    fulfilled_item_id: Id | None = None
    archived: bool = Field(default_factory=lambda: None)

    @model_validator(mode="after")
    def changed(self):
        if not self.model_fields_set - {"rev"}:
            raise ValueError("No changes")
        return self


class WishDishCreate(Input):
    rev: int = Field(ge=1)
    name: Title
    category_id: Id | None = None
    tag_ids: list[Id] = Field(default_factory=list)
    use_image: bool = False


class WishDishResult(BaseModel):
    wish: Wish
    dish: Summary


def as_id(value):
    return str(value) if value is not None else None


def project(db, rows, user):
    if not rows:
        return []
    ids = {r.dish_id for r in rows} - {None}
    linked = (
        db.execute(with_favorite(user).where(dishes.c.id.in_(ids))).mappings().all()
    )
    assigned = related(db, linked)
    bodies = {
        r.dish_id: decode(r)
        for r in db.execute(
            select(recipes).where(recipes.c.dish_id.in_(ids))
        ).mappings()
    }
    catalog = {r.id: summary(r, bodies.get(r.id), assigned[r.id]) for r in linked}
    photos = {
        r.id: info(r)
        for r in db.execute(
            select(media).where(media.c.id.in_({r.image_id for r in rows} - {None}))
        )
    }
    m = meal_items.c
    parents = dict(
        db.execute(
            select(m.id, m.meal_id).where(
                m.id.in_({r.fulfilled_item_id for r in rows} - {None})
            )
        ).all()
    )
    return [
        Wish(
            id=str(r.id),
            rev=r.rev,
            name=r.name,
            note=r.note,
            source_url=r.source_url,
            image=photos.get(r.image_id),
            dish=catalog.get(r.dish_id),
            state=r.state,
            fulfilled_date=r.fulfilled_date,
            fulfilled_item_id=as_id(r.fulfilled_item_id),
            meal_id=as_id(parents.get(r.fulfilled_item_id)),
            archived_at=iso(r.archived_at) if r.archived_at is not None else None,
            updated_at=iso(r.updated_at),
        )
        for r in rows
    ]


def conflict(row, code, message, ids=()):
    error = Problem(409, code, message)
    error.conflict = {
        "resource": "wish",
        "id": str(row.id),
        "current_rev": row.rev,
        "related_ids": [str(i) for i in ids],
    }
    raise error


def find(db, identifier, rev=None):
    row = db.execute(select(wishes).where(wishes.c.id == int(identifier))).first()
    if row is None:
        raise Problem(404, "not_found", "找不到愿望")
    if rev is not None and row.rev != rev:
        conflict(row, "revision_conflict", "愿望已更新，请重新核对")
    return row


def detail(db, identifier, user):
    return project(db, [find(db, identifier)], user)[0]


@router.get("")
def list_wishes(
    request: Request,
    state: State | None = None,
    archived: bool = False,
    limit: Annotated[int, Query(ge=1, le=100)] = 30,
    cursor: str | None = None,
) -> WishPage:
    with transaction(request.app.state.engine) as db:
        user, _, _ = check_session(request, db)
        c = wishes.c
        query = select(wishes).where(
            c.archived_at.is_not(None) if archived else c.archived_at.is_(None)
        )
        if state:
            query = query.where(c.state == state)
        # Legacy learning wishes belong with the outstanding wishes.
        outstanding = case((c.state == "fulfilled", 0), else_=1)
        scope = digest(repr(("wishes-created", user.id, state, archived)))[:16]
        if cursor is not None:
            try:
                prefix, group, stamp, identifier = cursor.split(".")
                if (
                    prefix != scope
                    or group not in ("0", "1")
                    or not 0 <= int(stamp) < 2**63
                    or not 0 < int(identifier) < 2**63
                ):
                    raise ValueError
            except ValueError:
                raise Problem(400, "invalid_cursor", "请刷新许愿池") from None
            query = query.where(
                tuple_(outstanding, c.created_at, c.id)
                < (int(group), int(stamp), int(identifier))
            )
        rows = db.execute(
            query.order_by(outstanding.desc(), c.created_at.desc(), c.id.desc()).limit(
                limit + 1
            )
        ).all()
        marker = None
        if len(rows) > limit:
            rows = rows[:limit]
            last = rows[-1]
            rank = int(last.state != "fulfilled")
            marker = f"{scope}.{rank}.{last.created_at}.{last.id}"
        return WishPage(items=project(db, rows, user.id), next_cursor=marker)


@router.get("/{wish_id}")
def get_wish(request: Request, wish_id: Id) -> Wish:
    with transaction(request.app.state.engine) as db:
        user, _, _ = check_session(request, db)
        return detail(db, wish_id, user.id)


def values(db, request, data, user, stamp, old=None):
    changes = data.model_dump(exclude_unset=True, exclude={"rev"})
    for field in ("dish_id", "image_id", "fulfilled_item_id"):
        if changes.get(field):
            changes[field] = int(changes[field])
    if changes.get("dish_id") and not db.scalar(
        select(dishes.c.id).where(dishes.c.id == changes["dish_id"])
    ):
        raise Problem(404, "not_found", "找不到关联菜品")
    if "image_id" in changes and changes["image_id"] is not None:
        bind_images(
            db,
            request.app.state.settings,
            user,
            [changes["image_id"]],
            stamp,
            previous={old.image_id} if old else set(),
        )
    if "archived" in changes:
        changes["archived_at"] = (
            (old.archived_at or stamp) if changes.pop("archived") else None
        )
    return dict(changes, updated_by=user, updated_at=stamp)


def fulfillment(db, old, changes):
    invalid = Problem(422, "invalid_state", "请核对愿望状态、实现日期和关联菜品")
    state = changes.get("state", old.state)
    if state != "fulfilled":
        if changes.get("fulfilled_date") or changes.get("fulfilled_item_id"):
            raise invalid
        changes.update(fulfilled_date=None, fulfilled_item_id=None)
        return
    day = today(db)
    default = old.fulfilled_date or day
    dish = changes.get("dish_id", old.dish_id)
    item = changes.get("fulfilled_item_id", old.fulfilled_item_id)
    if "dish_id" in changes and dish is None:
        if changes.get("fulfilled_item_id"):
            raise invalid
        item = None
    if item:
        m = meal_items.c
        target = db.execute(
            select(m.dish_id, meals.c.meal_date)
            .join(meals, m.meal_id == meals.c.id)
            .where(
                m.id == item,
                m.is_actual.is_(True),
                meals.c.status == "completed",
                meals.c.abandoned_at.is_(None),
            )
        ).first()
        if target is None:
            conflict(old, "actual_item_changed", "实做项已变化，请重新选择食记")
        if dish is not None and target.dish_id != dish:
            raise invalid
        changes["dish_id"] = target.dish_id
        default = old.fulfilled_date or target.meal_date
    date = changes.get("fulfilled_date", default)
    if not date or date > day:
        raise invalid
    changes.update(fulfilled_date=date, fulfilled_item_id=item)


def update(db, row, user, **fields):
    db.execute(
        wishes.update().where(wishes.c.id == row.id).values(**fields, rev=row.rev + 1)
    )
    return detail(db, row.id, user)


@router.post("", status_code=201)
def create_wish(request: Request, data: WishCreate) -> Wish:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        stamp = now()
        fields = values(db, request, data, user.id, stamp)
        identifier = db.scalar(
            wishes.insert()
            .values(**fields, created_by=user.id, created_at=stamp)
            .returning(wishes.c.id)
        )
        return detail(db, identifier, user.id)


@router.patch("/{wish_id}")
def change_wish(request: Request, wish_id: Id, data: WishChange) -> Wish:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        row = find(db, wish_id, data.rev)
        fields = values(db, request, data, user.id, now(), row)
        fulfillment(db, row, fields)
        result = update(db, row, user.id, **fields)
        if "image_id" in fields and fields["image_id"] != row.image_id:
            detach(db, {row.image_id}, fields["updated_at"])
        return result


@router.post("/{wish_id}/create-dish", status_code=201)
def create_dish(request: Request, wish_id: Id, data: WishDishCreate) -> WishDishResult:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        row = find(db, wish_id, data.rev)
        if row.dish_id:
            conflict(
                row, "wish_already_linked", "已经关联菜品，请重新核对", [row.dish_id]
            )
        duplicate = db.scalar(
            select(dishes.c.id).where(dishes.c.name_key == key(data.name))
        )
        if duplicate:
            conflict(row, "name_taken", "已有同名菜品，可改为关联", [duplicate])
        category = int(data.category_id) if data.category_id else None
        assigned = {int(i) for i in data.tag_ids}
        if (
            len(assigned) != len(data.tag_ids)
            or assigned
            != set(db.scalars(select(tags.c.id).where(tags.c.id.in_(assigned))))
            or (
                category
                and not db.scalar(
                    select(categories.c.id).where(categories.c.id == category)
                )
            )
        ):
            raise Problem(422, "validation_failed", "请核对分类和标签")
        stamp = now()
        cover = (
            wish_cover(db, request.app.state.settings, user.id, row.id, stamp)
            if data.use_image
            else None
        )
        identifier = db.scalar(
            dishes.insert()
            .values(
                name=data.name,
                name_key=key(data.name),
                category_id=category,
                cover_id=cover,
                is_listed=False,
                created_at=stamp,
                created_by=user.id,
                updated_at=stamp,
                updated_by=user.id,
            )
            .returning(dishes.c.id)
        )
        for tag in assigned:
            db.execute(
                dish_tags.insert().values(
                    dish_id=identifier, tag_id=tag, created_at=stamp
                )
            )
        wish = update(
            db, row, user.id, dish_id=identifier, updated_at=stamp, updated_by=user.id
        )
        return WishDishResult(wish=wish, dish=wish.dish)
