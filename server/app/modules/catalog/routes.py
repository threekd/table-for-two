from typing import Annotated, Literal

from fastapi import APIRouter, Query, Request
from pydantic import BaseModel, Field, ValidationError
from sqlalchemy import delete, func, literal_column, select, text, update
from sqlalchemy.dialects.sqlite import insert

from app.db.database import transaction
from app.db.flavors import flavor_tag
from app.db.schema_001 import media
from app.db.schema_002 import categories, dish_tags, dishes, recipes, tags
from app.db.schema_004 import dish_favorites
from app.modules.catalog.taxonomy import Id, Position, Revision, Taxon, taxon
from app.modules.identity.models import Input
from app.modules.identity.routes import check_session
from app.modules.identity.security import Problem, digest, iso, key, now
from app.modules.media.routes import Media, bind_images, detach, info
from app.modules.recipes.parser import VERSION, Content, Issue, Preview, parse

router = APIRouter()


class Draft(Input):
    markdown: str


class DishWrite(Draft):
    is_simple: bool = False
    summary: str | None = Field(None, max_length=2000)
    flavor: str | None = Field(None, max_length=100)
    category_id: Id | None = None
    tag_ids: list[Id] = Field(default_factory=list)
    cover_id: Id | None = None
    cutout_id: Id | None = None
    is_listed: bool = False


class Replacement(DishWrite):
    rev: int = Field(ge=1)
    summary: str | None = Field(max_length=2000)
    flavor: str | None = Field(max_length=100)
    category_id: Id | None
    tag_ids: list[Id]
    cover_id: Id | None
    cutout_id: Id | None
    is_listed: bool


class Recipe(BaseModel):
    markdown: str
    body_rev: int
    parser_version: str
    content: Content | None
    issues: list[Issue]


class Summary(BaseModel):
    is_simple: bool
    is_favorite: bool
    id: str
    rev: int
    name: str
    summary: str | None
    flavor: str | None
    category: Taxon | None = None
    tags: list[Taxon] = Field(default_factory=list)
    cover: Media | None = None
    cutout: Media | None = None
    is_listed: bool
    has_steps: bool
    created_at: str
    ingredients: list[str]
    main_ingredients: list[str]
    updated_at: str


class Detail(Summary):
    recipe: Recipe | None


class Page(BaseModel):
    items: list[Summary]
    next_cursor: str | None


def validate(request, draft, lines=None):
    with transaction(request.app.state.engine) as db:
        check_session(request, db)
    if len(draft.markdown.encode()) > 1024**2:
        raise Problem(413, "payload_too_large", "菜谱正文不能超过 1 MiB")
    return parse(draft.markdown, lines)


class PreviewDraft(Draft):
    include_lines: bool = False


class EditorPreview(Preview):
    lines: dict[str, int]


@router.post("/recipe-previews")
def preview(request: Request, draft: PreviewDraft) -> EditorPreview | Preview:
    if not draft.include_lines:
        return validate(request, draft)
    lines = {}
    result = validate(request, draft, lines)
    return EditorPreview(**result.model_dump(), lines=lines)


def derived(result, rev):
    return {
        "parsed_rev": rev,
        "parsed_json": result.model_dump_json(),
        "parser_version": VERSION,
        "has_steps": bool(result.content.steps),
        "ingredient_text": key(
            "\n".join(
                item.name
                for group in result.content.ingredient_groups
                for item in group.items
            )
        ),
    }


tag_position = literal_column("tags.position")


def read_tags(db, ids):
    grouped = {i: [] for i in ids}
    if grouped:
        rows = db.execute(
            select(tags, tag_position.label("position"), dish_tags.c.dish_id)
            .join(dish_tags)
            .where(dish_tags.c.dish_id.in_(ids))
            .order_by(tag_position, tags.c.id)
        )
        for t in rows:
            grouped[t.dish_id].append(
                {"id": str(t.id), "name": t.name, "rev": t.rev, "position": t.position}
            )
    return grouped


def related(db, rows):
    categories_by_id = {
        t.id: taxon(t)
        for t in db.execute(
            select(categories).where(
                categories.c.id.in_({r.category_id for r in rows} - {None})
            )
        )
    }
    photos = {
        t.id: info(t)
        for t in db.execute(
            select(media).where(
                media.c.id.in_(
                    {i for r in rows for i in (r.cover_id, r.cutout_id)} - {None}
                )
            )
        )
    }
    assigned = read_tags(db, [r.id for r in rows])
    return {
        r.id: {
            "tags": assigned[r.id],
            "category": categories_by_id.get(r.category_id),
            "cover": photos.get(r.cover_id),
            "cutout": photos.get(r.cutout_id),
        }
        for r in rows
    }


def summary(row, parsed, assigned):
    groups = parsed.content.ingredient_groups if parsed else []
    return Summary(
        id=str(row.id),
        **assigned,
        is_favorite=row.is_favorite,
        is_simple=bool(row.is_simple),
        rev=row.rev,
        name=row.name,
        summary=row.summary,
        flavor=row.flavor,
        is_listed=bool(row.is_listed),
        has_steps=bool(parsed and parsed.content.steps),
        created_at=iso(row.created_at),
        ingredients=[item.name for g in groups for item in g.items],
        main_ingredients=[
            item.name
            for g in groups
            if g.title in ("主料", "主材料", "食材", "食材清单", "用料", "材料")
            for item in g.items
        ],
        updated_at=iso(row.updated_at),
    )


def decode(record):
    if not record:
        return None
    if record.parser_version == VERSION and record.parsed_rev == record.body_rev:
        try:
            return Preview.model_validate_json(record.parsed_json)
        except ValidationError:
            pass
    return parse(record.markdown)


def with_favorite(user_id):
    saved = dish_favorites.c
    favorite = (
        select(saved.dish_id)
        .where(saved.user_id == user_id, saved.dish_id == dishes.c.id)
        .exists()
    )
    return select(
        dishes,
        literal_column("dishes.is_simple").label("is_simple"),
        favorite.label("is_favorite"),
    )


def detail(db, dish_id, user_id):
    row = (
        db.execute(with_favorite(user_id).where(dishes.c.id == dish_id))
        .mappings()
        .first()
    )
    if row is None:
        raise Problem(404, "not_found", "找不到这道菜")
    record = (
        db.execute(select(recipes).where(recipes.c.dish_id == dish_id))
        .mappings()
        .first()
    )
    parsed = decode(record)
    recipe = None
    if record:
        recipe = Recipe(
            markdown=record.markdown,
            body_rev=record.body_rev,
            parser_version=VERSION,
            content=parsed.content if parsed.can_save else None,
            issues=parsed.issues,
        )
    return Detail(
        **summary(row, parsed, related(db, [row])[row.id]).model_dump(),
        recipe=recipe,
    )


@router.get("/dishes/{dish_id}")
def get_dish(request: Request, dish_id: int) -> Detail:
    with transaction(request.app.state.engine) as db:
        user, _, _ = check_session(request, db)
        return detail(db, dish_id, user.id)


class FavoriteWrite(Input):
    is_favorite: bool


class FavoriteState(BaseModel):
    dish_id: str
    is_favorite: bool


@router.put("/dishes/{dish_id}/favorite")
def favorite(request: Request, dish_id: Id, data: FavoriteWrite) -> FavoriteState:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        if not db.scalar(select(dishes.c.id).where(dishes.c.id == int(dish_id))):
            raise Problem(404, "not_found", "找不到这道菜")
        identity = {"user_id": user.id, "dish_id": int(dish_id)}
        if data.is_favorite:
            db.execute(
                insert(dish_favorites)
                .values(**identity, created_at=now())
                .on_conflict_do_nothing()
            )
        else:
            db.execute(delete(dish_favorites).filter_by(**identity))
        return FavoriteState(dish_id=dish_id, is_favorite=data.is_favorite)


@router.get("/dishes")
def library(
    request: Request,
    limit: Annotated[int, Query(ge=1, le=100)] = 30,
    cursor: str | None = None,
    q: str = "",
    category_id: Id | Literal["unassigned"] | None = None,
    tag_id: Id | None = None,
    tag_ids: Annotated[list[Id] | None, Query()] = None,
    favorites_only: bool = False,
    is_listed: bool | None = None,
    has_steps: bool | None = None,
) -> Page:
    with transaction(request.app.state.engine) as db:
        user, _, _ = check_session(request, db)
        if (
            (tag_id and tag_ids)
            or len(request.query_params.getlist("tag_id")) > 1
            or (tag_ids and len(set(tag_ids)) != len(tag_ids))
        ):
            raise Problem(422, "validation_failed", "请使用一组不重复的标签")
        selected = sorted(int(i) for i in (tag_ids or ([tag_id] if tag_id else [])))
        query = with_favorite(user.id).outerjoin(
            recipes, recipes.c.dish_id == dishes.c.id
        )
        if favorites_only:
            query = query.where(query.selected_columns.is_favorite)
        if category_id:
            query = query.where(
                dishes.c.category_id.is_(None)
                if category_id == "unassigned"
                else dishes.c.category_id == int(category_id)
            )
        if selected:
            query = query.where(
                dishes.c.id.in_(
                    select(dish_tags.c.dish_id)
                    .where(dish_tags.c.tag_id.in_(selected))
                    .group_by(dish_tags.c.dish_id)
                    .having(func.count() == len(selected))
                )
            )
        if is_listed is not None:
            query = query.where(dishes.c.is_listed == is_listed)
        if has_steps is not None:
            query = query.where(
                recipes.c.has_steps == 1
                if has_steps
                else ((recipes.c.has_steps == 0) | recipes.c.dish_id.is_(None))
                & (literal_column("dishes.is_simple") == 0)
            )
        if key(q):
            query = query.where(
                dishes.c.name_key.contains(key(q), autoescape=True)
                | recipes.c.ingredient_text.contains(key(q), autoescape=True)
            )
        scope = digest(
            repr(
                (
                    "dishes",
                    user.id,
                    key(q),
                    is_listed,
                    has_steps,
                    category_id,
                    selected,
                    favorites_only,
                )
            )
        )[:16]
        if cursor is not None:
            prefix, _, marker = cursor.partition(".")
            if prefix != scope or not marker:
                raise Problem(400, "invalid_cursor", "请刷新菜谱库")
            query = query.where(dishes.c.name_key > marker)
        rows = (
            db.execute(query.order_by(dishes.c.name_key).limit(limit + 1))
            .mappings()
            .all()
        )
        more = len(rows) > limit
        rows = rows[:limit]
        data = {
            r.dish_id: decode(r)
            for r in db.execute(
                select(recipes).where(recipes.c.dish_id.in_([r.id for r in rows]))
            ).mappings()
        }
        assigned = related(db, rows)
        return Page(
            items=[summary(r, data.get(r.id), assigned[r.id]) for r in rows],
            next_cursor=scope + "." + rows[-1].name_key if more else None,
        )


def save(request, data, dish_id=None):
    parsed = validate(request, data)
    if not parsed.can_save:
        problem = Problem(
            422,
            "recipe_invalid",
            next(i.message for i in parsed.issues if i.severity == "error"),
        )
        problem.issues = [i.model_dump() for i in parsed.issues]
        raise problem
    if data.is_simple and data.markdown.strip() != "# " + parsed.name:
        raise Problem(422, "validation_failed", "简单菜品只需填写菜名")
    category = int(data.category_id) if data.category_id else None
    assigned = {int(i) for i in data.tag_ids}
    cover = int(data.cover_id) if data.cover_id else None
    cutout = int(data.cutout_id) if data.cutout_id else None
    name_key = key(parsed.name)
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        stamp = now()
        values = {
            "name": parsed.name,
            "category_id": category,
            "cover_id": cover,
            "cutout_id": cutout,
            "name_key": name_key,
            "summary": (data.summary or "").strip() or None,
            "flavor": None,
            "is_listed": data.is_listed,
            "updated_by": user.id,
            "updated_at": stamp,
        }
        if dish_id is not None:
            current = db.scalar(select(dishes.c.rev).where(dishes.c.id == dish_id))
            if current is None:
                raise Problem(404, "not_found", "找不到这道菜")
            if is_simple(db, dish_id) != data.is_simple:
                raise Problem(409, "dish_type_conflict", "请按原菜品类型编辑")
            if current != data.rev:
                problem = Problem(
                    409, "revision_conflict", "另一端已更新菜谱，你的编辑仍保留在本页"
                )
                problem.conflict = {
                    "resource": "dish",
                    "id": str(dish_id),
                    "current_rev": current,
                    "related_ids": [],
                }
                raise problem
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
            raise Problem(422, "validation_failed", "请重新选择有效分类和不重复的标签")
        if data.flavor and key(data.flavor):
            assigned.add(flavor_tag(db, data.flavor, stamp))
        previous = (
            set(
                db.execute(
                    select(dishes.c.cover_id, dishes.c.cutout_id).where(
                        dishes.c.id == dish_id
                    )
                ).one()
            )
            if dish_id
            else set()
        )
        bind_images(
            db,
            request.app.state.settings,
            user.id,
            [cover, cutout],
            stamp,
            previous=previous,
            cutout=cutout,
        )
        duplicate = db.scalar(select(dishes.c.id).where(dishes.c.name_key == name_key))
        if duplicate and duplicate != dish_id:
            raise Problem(409, "name_taken", "菜名已存在，请更换名称或打开已有菜谱")
        if dish_id is None:
            dish_id = db.scalar(
                dishes.insert()
                .values(**values, created_at=stamp, created_by=user.id)
                .returning(dishes.c.id)
            )
        else:
            db.execute(
                update(dishes)
                .where(dishes.c.id == dish_id, dishes.c.rev == data.rev)
                .values(**values, rev=data.rev + 1)
            )
        detach(db, previous - {cover, cutout}, stamp)
        db.execute(
            dish_tags.delete().where(
                dish_tags.c.dish_id == dish_id, dish_tags.c.tag_id.not_in(assigned)
            )
        )
        for tag_id in assigned:
            db.execute(
                insert(dish_tags)
                .values(dish_id=dish_id, tag_id=tag_id, created_at=stamp)
                .on_conflict_do_nothing()
            )
        if data.is_simple:
            db.execute(
                text("UPDATE dishes SET is_simple=1 WHERE id=:id"), {"id": dish_id}
            )
        else:
            write_body(db, dish_id, data.markdown, parsed, stamp)
        return detail(db, dish_id, user.id)


@router.post("/dishes", status_code=201)
def create(request: Request, data: DishWrite) -> Detail:
    return save(request, data)


@router.put("/dishes/{dish_id}")
def replace(request: Request, dish_id: int, data: Replacement) -> Detail:
    return save(request, data, dish_id)


def is_simple(db, dish_id):
    return bool(
        db.scalar(
            select(literal_column("dishes.is_simple"))
            .select_from(dishes)
            .where(dishes.c.id == dish_id)
        )
    )


def write_body(db, dish_id, markdown, parsed, stamp):
    if is_simple(db, dish_id):
        raise Problem(409, "dish_type_conflict", "简单菜品不能导入菜谱，请换个菜名")
    previous = (
        db.execute(select(recipes).where(recipes.c.dish_id == dish_id))
        .mappings()
        .first()
    )
    if "\n" not in markdown.strip() and not any(parsed.content.model_dump().values()):
        db.execute(delete(recipes).where(recipes.c.dish_id == dish_id))
    else:
        rev = previous.body_rev + int(previous.markdown != markdown) if previous else 1
        fields = dict(
            markdown=markdown,
            body_rev=rev,
            updated_at=stamp,
            **derived(parsed, rev),
        )
        db.execute(
            insert(recipes)
            .values(dish_id=dish_id, created_at=stamp, **fields)
            .on_conflict_do_update(index_elements=["dish_id"], set_=fields)
        )


class Listing(Revision):
    is_listed: bool


@router.patch("/dishes/{dish_id}/listing")
def listing(request: Request, dish_id: int, data: Listing) -> Summary:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        row = detail(db, dish_id, user.id)
        if row.rev != data.rev:
            exc = Problem(409, "revision_conflict", "菜品已被修改，请刷新后重试")
            exc.conflict = {
                "resource": "dish",
                "id": str(dish_id),
                "current_rev": row.rev,
                "related_ids": [],
            }
            raise exc
        if row.is_listed != data.is_listed:
            db.execute(
                dishes.update()
                .where(dishes.c.id == dish_id)
                .values(
                    is_listed=data.is_listed,
                    rev=row.rev + 1,
                    updated_at=now(),
                    updated_by=user.id,
                )
            )
        return detail(db, dish_id, user.id)


class Categorize(Input):
    action: Literal["category"]
    category_id: Id | None


class TagChange(Input):
    action: Literal["add", "remove", "set"]
    tag_ids: list[Id]


class Visibility(Input):
    action: Literal["listing"]
    is_listed: bool


class Batch(Input):
    items: list[Position] = Field(min_length=1, max_length=500)
    change: Categorize | TagChange | Visibility


class BatchResult(BaseModel):
    affected_count: int
    conflicts: list[str]


@router.post("/dishes/batch")
def batch(request: Request, data: Batch) -> BatchResult:
    ids = {int(t.id) for t in data.items}
    change = data.change
    if len(ids) != len(data.items):
        raise Problem(422, "validation_failed", "菜品重复")
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        if (
            isinstance(change, Categorize)
            and change.category_id
            and not db.scalar(
                select(categories.c.id).where(
                    categories.c.id == int(change.category_id)
                )
            )
        ):
            raise Problem(422, "validation_failed", "分类已失效")
        if isinstance(change, TagChange):
            chosen = {int(i) for i in change.tag_ids}
            if chosen != set(
                db.scalars(select(tags.c.id).where(tags.c.id.in_(chosen)))
            ):
                raise Problem(422, "validation_failed", "标签已失效")
            assigned = read_tags(db, ids)
        rows = {r.id: r for r in db.execute(select(dishes).where(dishes.c.id.in_(ids)))}
        result = BatchResult(affected_count=0, conflicts=[])
        stamp = now()
        for item in data.items:
            i = int(item.id)
            row = rows.get(i)
            if not row or row.rev != item.rev:
                result.conflicts.append(item.id)
                continue
            values = {}
            if isinstance(change, Categorize):
                target = int(change.category_id) if change.category_id else None
                if row.category_id == target:
                    continue
                values["category_id"] = target
            elif isinstance(change, Visibility):
                if row.is_listed == change.is_listed:
                    continue
                values["is_listed"] = change.is_listed
            else:
                before = {int(t["id"]) for t in assigned[i]}
                after = {
                    "add": before | chosen,
                    "remove": before - chosen,
                    "set": chosen,
                }[change.action]
                if before == after:
                    continue
                if before - after:
                    db.execute(
                        dish_tags.delete().where(
                            dish_tags.c.dish_id == i,
                            dish_tags.c.tag_id.in_(before - after),
                        )
                    )
                for tag in after - before:
                    db.execute(
                        dish_tags.insert().values(
                            dish_id=i, tag_id=tag, created_at=stamp
                        )
                    )
            db.execute(
                dishes.update()
                .where(dishes.c.id == i)
                .values(**values, updated_by=user.id, updated_at=stamp, rev=row.rev + 1)
            )
            result.affected_count += 1
        return result
