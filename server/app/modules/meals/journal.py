"""Family views of completed meals, with the original meal and item IDs."""

from collections import Counter, defaultdict
from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Query, Request
from pydantic import BaseModel, Field
from sqlalchemy import case, func, literal_column, or_, select

from app.db.database import transaction
from app.db.schema_001 import media, users
from app.db.schema_002 import dishes
from app.db.schema_004 import meal_items, meal_photos, meals, wishes
from app.db.schema_006 import entries, pictures
from app.db.schema_007 import presets
from app.modules.catalog.taxonomy import Id
from app.modules.identity.models import Input
from app.modules.identity.routes import check_session
from app.modules.identity.security import Problem, digest, iso, now
from app.modules.media.models import Media, info
from app.modules.media.routes import bind_images, detach

from .completion import checked_ids, replace_photos, save_items, selection, update_meal
from .completion import completed as require_done
from .models import ActualItem, Day, Kind, Meal, MealPhotos
from .read import contents, detail, find, paginate, today
from .routes import check_day

router = APIRouter(prefix="/journal")


class Writing(BaseModel):
    item_id: str | None
    topic: str
    author: str
    author_id: str
    avatar_id: str | None
    avatar_preset: str | None
    mine: bool
    body: str
    stars: int | None


class JournalDish(BaseModel):
    item_id: str
    dish_id: str
    is_simple: bool
    name: str
    cover: Media | None
    cutout: Media | None
    photos: list[str] = []
    writing: list[Writing] = []


class JournalCard(BaseModel):
    meal_id: str
    rev: int
    meal_date: Day
    kind: Kind
    name: str | None
    completed_at: str
    cover: Media | None
    dishes: list[JournalDish]
    photo_count: int
    diaries: list[Writing]


class JournalPage(BaseModel):
    total: int
    matched: int
    items: list[JournalCard]
    next_cursor: str | None


class JournalDetail(BaseModel):
    writing: list[Writing]
    pictures: dict[str, list[str]]
    meal: Meal


def completed():
    return select(meals).where(
        meals.c.status == "completed", meals.c.abandoned_at.is_(None)
    )


def visible_entry():
    # Older clients could leave ratings on simple dishes.
    simple = (
        select(meal_items.c.id)
        .join(dishes, dishes.c.id == meal_items.c.dish_id)
        .where(literal_column("dishes.is_simple") == 1)
        .correlate(None)
    )
    return or_(entries.c.topic != "rating", entries.c.item_id.not_in(simple))


def search(query, keyword, ids, kinds, content):
    m, i, e = meals.c, meal_items.c, entries.c
    actual = select(i.id).where(i.meal_id == m.id, i.is_actual == 1).correlate(meals)
    visible = select(e.id).where(
        e.meal_id == m.id,
        or_(e.item_id.is_(None), e.item_id.in_(actual)),
        visible_entry(),
    )
    if ids:
        query = query.where(actual.where(i.dish_id.in_(ids)).exists())
    if kinds:
        query = query.where(m.kind.in_(kinds))
    for flag in content:
        if flag == "photos":
            query = query.where(
                or_(
                    select(meal_photos.c.media_id)
                    .where(meal_photos.c.meal_id == m.id)
                    .exists(),
                    select(pictures.c.id)
                    .where(pictures.c.item_id.in_(actual))
                    .exists(),
                )
            )
        else:
            query = query.where(visible.where(e.topic == flag).exists())
    if keyword:

        def matches(column):
            return column.icontains(keyword, autoescape=True)

        names = {
            "早饭": "breakfast",
            "早餐": "breakfast",
            "午餐": "lunch",
            "晚餐": "dinner",
            "夜宵": "late_night",
            "其他": "other",
        }
        query = query.where(
            or_(
                matches(m.name),
                matches(m.note),
                m.kind.in_([v for k, v in names.items() if keyword in k]),
                actual.join(dishes, dishes.c.id == i.dish_id)
                .where(
                    or_(
                        matches(i.dish_name_snapshot),
                        matches(dishes.c.name),
                        matches(i.note),
                    )
                )
                .exists(),
                visible.where(
                    e.topic.in_(["diary", "lesson"]), matches(e.body)
                ).exists(),
            )
        )
    return query


@router.get("")
def journal(
    request: Request,
    start: Annotated[Day | None, Query(alias="from")] = None,
    to: Day | None = None,
    dish_id: Id | None = None,
    dish_ids: Annotated[list[Id] | None, Query(max_length=100)] = None,
    kinds: Annotated[list[Kind] | None, Query(max_length=5)] = None,
    content: Annotated[
        list[Literal["photos", "diary", "lesson"]] | None, Query(max_length=3)
    ] = None,
    q: Annotated[str, Query(max_length=100)] = "",
    by_kind: bool = False,
    limit: Annotated[int, Query(ge=1, le=100)] = 30,
    cursor: str | None = None,
) -> JournalPage:
    with transaction(request.app.state.engine) as db:
        user, _, _ = check_session(request, db)
        if start and to and start > to:
            raise Problem(422, "validation_failed", "开始日期不能晚于结束日期")
        query = completed()
        if start:
            query = query.where(meals.c.meal_date >= start)
        if to:
            query = query.where(meals.c.meal_date <= to)
        ids = [int(v) for v in (dish_ids or [])]
        if dish_id:
            ids.append(int(dish_id))
        query = search(query, q.strip(), ids, kinds, content or [])
        scope = digest(
            repr(("journal", user.id, start, to, ids, kinds, content, q, by_kind))
        )[:16]
        order = meals.c.completed_at
        if by_kind:
            # The sort key also participates in the cursor, including at day boundaries.
            order = case(
                {"breakfast": 1, "lunch": 2, "dinner": 3, "late_night": 4},
                value=meals.c.kind,
                else_=0,
            ).label("meal_slot")
        rows, next_cursor = paginate(db, query, scope, order, limit, cursor)
        items = contents(db, rows)
        p = meal_photos.c
        covers = {
            r.meal_id: info(r)
            for r in db.execute(
                select(media, p.meal_id)
                .join(meal_photos, p.media_id == media.c.id)
                .where(p.meal_id.in_([r.id for r in rows]), p.position == 0)
            )
        }
        page_ids = [r.id for r in rows]
        counts = Counter(db.scalars(select(p.meal_id).where(p.meal_id.in_(page_ids))))
        diaries = defaultdict(list)
        texts, images = extras(db, user.id, page_ids, "", diaries)
        needle = q.strip().lower()

        return JournalPage(
            total=db.scalar(select(func.count()).select_from(completed().subquery())),
            matched=db.scalar(select(func.count()).select_from(query.subquery())),
            next_cursor=next_cursor,
            items=[
                JournalCard(
                    meal_id=str(r.id),
                    rev=r.rev,
                    meal_date=r.meal_date,
                    kind=r.kind,
                    name=r.name,
                    completed_at=iso(r.completed_at),
                    cover=covers.get(r.id),
                    photo_count=counts[r.id],
                    diaries=diaries[r.id],
                    dishes=[
                        JournalDish(
                            item_id=i.id,
                            dish_id=i.dish_id,
                            is_simple=i.is_simple,
                            name=i.name,
                            cover=i.cover,
                            cutout=i.cutout,
                            photos=images[i.id],
                            writing=[
                                w
                                for w in texts[i.id]
                                if w.topic == "rating"
                                or i.dish_id == dish_id
                                or (
                                    needle
                                    and w.topic == "lesson"
                                    and needle in w.body.lower()
                                )
                            ],
                        )
                        for i in items[r.id]
                    ],
                )
                for r in rows
            ],
        )


@router.get("/{meal_id}")
def journal_detail(request: Request, meal_id: Id) -> JournalDetail:
    with transaction(request.app.state.engine) as db:
        user, _, _ = check_session(request, db)
        if db.execute(completed().where(meals.c.id == int(meal_id))).first() is None:
            raise Problem(404, "not_found", "找不到这顿饭的食记")
        return full(db, user.id, int(meal_id))


def extras(db, user, ids, dish=None, diaries=None):
    notes = defaultdict(list)
    photos = defaultdict(list)
    actual = select(meal_items.c.id).where(
        meal_items.c.meal_id.in_(ids), meal_items.c.is_actual == 1
    )
    for r in db.execute(
        select(pictures)
        .where(pictures.c.item_id.in_(actual))
        .order_by(pictures.c.position)
    ):
        photos[str(r.item_id)].append(str(r.media_id))
    if dish is not None:
        query = (
            select(entries, users.c.nickname, users.c.avatar_id, presets.c.preset)
            .join(users, users.c.id == entries.c.author_id)
            .outerjoin(presets, presets.c.user_id == users.c.id)
            .where(entries.c.meal_id.in_(ids), visible_entry())
        )
        if dish:
            query = query.where(
                entries.c.item_id.in_(actual.where(meal_items.c.dish_id == int(dish)))
            )
        else:
            query = query.where(
                entries.c.item_id.is_(None) | entries.c.item_id.in_(actual)
            )
        for r in db.execute(query.order_by(entries.c.id)):
            key = str(r.item_id) if r.item_id else None
            target = (
                diaries[r.meal_id]
                if diaries is not None and key is None
                else notes[key]
            )
            target.append(
                Writing(
                    item_id=key,
                    topic=r.topic,
                    author=r.nickname,
                    author_id=str(r.author_id),
                    avatar_id=str(r.avatar_id) if r.avatar_id else None,
                    avatar_preset=r.preset,
                    mine=user == r.author_id,
                    body=r.body,
                    stars=r.stars,
                )
            )
    return notes, photos


def full(db, user, identifier):
    notes, photos = extras(db, user, [identifier], "")
    return JournalDetail(
        meal=detail(db, identifier),
        writing=[v for group in notes.values() for v in group],
        pictures=photos,
    )


class Entry(Input):
    rev: int
    topic: Literal["diary", "rating", "lesson"]
    item_id: Id | None = None
    body: str = Field(max_length=2000)
    stars: int | None = Field(None, ge=1, le=5)


def check_item(db, row, item, *, rating=False):
    simple = db.scalar(
        select(literal_column("dishes.is_simple"))
        .select_from(meal_items)
        .join(dishes, dishes.c.id == meal_items.c.dish_id)
        .where(
            meal_items.c.id == int(item),
            meal_items.c.meal_id == row.id,
            meal_items.c.is_actual == 1,
        )
    )
    if simple is None:
        raise Problem(404, "not_found", "本餐没有这道实做菜")
    if rating and simple:
        raise Problem(422, "validation_failed", "简单菜品不支持评价")


@router.put("/{meal_id}/writing")
def write(request: Request, meal_id: Id, data: Entry) -> JournalDetail:
    if (data.topic == "diary") != (data.item_id is None) or (
        data.topic == "rating"
    ) != (data.stars is not None):
        raise Problem(422, "validation_failed", "请核对记录类型和星级")
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        row = require_done(db, meal_id, data.rev)
        if data.item_id:
            check_item(db, row, data.item_id, rating=data.topic == "rating")
        stamp = now()
        key = {
            "meal_id": row.id,
            "author_id": user.id,
            "item_id": int(data.item_id) if data.item_id else None,
            "topic": data.topic,
        }
        match = entries.delete().filter_by(**key)
        if not data.body.strip() and data.stars is None:
            db.execute(match)
        else:
            fields = {
                "updated_at": stamp,
                "stars": data.stars,
                "body": data.body.strip(),
            }
            if not db.execute(
                entries.update().filter_by(**key).values(**fields)
            ).rowcount:
                db.execute(entries.insert().values(**key, **fields, created_at=stamp))
        update_meal(db, row, user.id, stamp)
        return full(db, user.id, row.id)


@router.put("/{meal_id}/items/{item_id}/photos")
def item_photos(
    request: Request, meal_id: Id, item_id: Id, data: MealPhotos
) -> JournalDetail:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        row = require_done(db, meal_id, data.rev)
        check_item(db, row, item_id)
        stamp = now()
        target = pictures.c.item_id == int(item_id)
        old = {
            r.media_id: r.created_at for r in db.execute(select(pictures).where(target))
        }
        ids = list(map(int, data.photo_ids))
        keep = checked_ids(ids, "photo_ids")
        bind_images(db, request.app.state.settings, user.id, ids, stamp, previous=old)
        db.execute(pictures.delete().where(target))
        for index, i in enumerate(ids):
            db.execute(
                pictures.insert().values(
                    item_id=int(item_id),
                    media_id=i,
                    position=index,
                    created_at=old.get(i, stamp),
                    updated_at=stamp,
                )
            )
        detach(db, old.keys() - keep, stamp)
        update_meal(db, row, user.id, stamp)
        return full(db, user.id, row.id)


class Backfill(Input):
    key: str
    meal_date: Day
    kind: Kind
    actual_items: list[ActualItem]
    photo_ids: list[Id]


@router.post("/backfill")
def backfill(request: Request, data: Backfill) -> Meal:
    try:
        key = UUID(data.key)
        if key.version != 4:
            raise ValueError
    except ValueError:
        raise Problem(422, "validation_failed", "无效的补记键") from None
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        check_day(data.meal_date, today(db))
        fingerprint = digest("backfill:" + data.model_dump_json())
        prior = db.execute(
            select(meals).where(
                meals.c.created_by == user.id, meals.c.request_key == str(key)
            )
        ).first()
        if prior:
            if prior.request_digest != fingerprint:
                raise Problem(409, "request_key_reused", "已保存其他内容，请刷新食记")
            return detail(db, prior.id)
        stamp = now()
        row = db.execute(
            meals.insert()
            .values(
                meal_date=data.meal_date,
                kind=data.kind,
                status="completed",
                completed_at=stamp,
                created_by=user.id,
                updated_by=user.id,
                created_at=stamp,
                updated_at=stamp,
                request_key=str(key),
                request_digest=fingerprint,
            )
            .returning(*meals.c)
        ).first()
        current, available = selection(db, row, data, correcting=True)
        save_items(db, row, data, current, available, user.id, stamp)
        replace_photos(db, request.app.state.settings, row, data, user.id, stamp)
        return detail(db, row.id)


@router.get("/stats/summary")
def summary(
    request: Request,
    period: Literal["all", "year", "month"] = "all",
    dish_id: Id | None = None,
) -> dict:
    with transaction(request.app.state.engine) as db:
        check_session(request, db)
        current = today(db)
        prefix = current[: {"all": 0, "year": 4, "month": 7}[period]]
        days = [
            r.meal_date
            for r in db.execute(
                search(
                    completed(), "", [int(dish_id)] if dish_id else [], None, []
                ).where(meals.c.meal_date.startswith(prefix))
            )
        ]
        counts = Counter()
        ranked = {}
        for i in db.execute(
            select(
                meal_items.c.dish_id,
                meal_items.c.dish_name_snapshot,
                dishes.c.cover_id,
                dishes.c.cutout_id,
            )
            .join(meals, meals.c.id == meal_items.c.meal_id)
            .join(dishes, dishes.c.id == meal_items.c.dish_id)
            .where(
                meals.c.meal_date.startswith(prefix),
                meal_items.c.is_actual == 1,
                literal_column("dishes.is_simple") == 0,
                meals.c.status == "completed",
            )
            .order_by(meals.c.meal_date)
        ):
            counts[i.dish_id] += 1
            ranked[i.dish_id] = i
        ranking = []
        for dish_id, count in counts.most_common():
            dish = ranked[dish_id]
            item = {"id": str(dish_id), "name": dish.dish_name_snapshot, "count": count}
            if dish.cover_id is not None:
                item["cover_id"] = str(dish.cover_id)
            if dish.cutout_id is not None:
                item["cutout_id"] = str(dish.cutout_id)
            ranking.append(item)
        fulfilled = db.scalars(
            select(wishes.c.id).where(
                wishes.c.state == "fulfilled",
                wishes.c.fulfilled_date.startswith(prefix),
            )
        ).all()
        return {
            "total": len(days),
            "first": min(days, default=None),
            "days": Counter(days),
            "wishes": len(fulfilled),
            "ranking": ranking,
        }


class Rating(Input):
    stars: int = Field(ge=1, le=5)
    body: str = Field(max_length=2000)


class RatingChange(Input):
    before: Rating | None
    after: Rating | None


def merged_rating(current, before, after):
    """Compare only the author's edited fields, including absence on delete."""
    if before == current or after == current:
        return after
    if current and before and after:
        values = {}
        for field in ("stars", "body"):
            old, remote, local = (getattr(x, field) for x in (before, current, after))
            if remote != old and local not in (old, remote):
                break
            values[field] = remote if local == old else local
        else:
            return Rating(**values)
    raise Problem(409, "rating_conflict", "这条评价有新修改")


@router.put("/{meal_id}/items/{item_id}/rating")
def save_rating(
    request: Request, meal_id: Id, item_id: Id, data: RatingChange
) -> JournalDetail:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        row = find(db, int(meal_id))
        if row.status != "completed":
            raise Problem(422, "invalid_state", "请先确认开饭")
        check_item(db, row, item_id, rating=data.after is not None)
        key = dict(
            meal_id=row.id, author_id=user.id, item_id=int(item_id), topic="rating"
        )
        saved = db.execute(select(entries).filter_by(**key)).first()
        current = Rating(stars=saved.stars, body=saved.body) if saved else None
        if data.after:
            data.after.body = data.after.body.strip()
        result = merged_rating(current, data.before, data.after)
        if current != result:
            stamp = now()
            if result is None:
                db.execute(entries.delete().filter_by(**key))
            else:
                values = dict(updated_at=stamp, stars=result.stars, body=result.body)
                if saved:
                    db.execute(entries.update().filter_by(**key).values(**values))
                else:
                    db.execute(
                        entries.insert().values(**key, **values, created_at=stamp)
                    )
            update_meal(db, row, user.id, stamp)
        return full(db, user.id, row.id)
