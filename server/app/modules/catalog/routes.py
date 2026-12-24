from typing import Annotated

from fastapi import APIRouter, Query, Request
from pydantic import BaseModel, Field, ValidationError
from sqlalchemy import delete, select, update
from sqlalchemy.dialects.sqlite import insert

from app.db.database import transaction
from app.db.schema_002 import dishes, recipes
from app.modules.identity.models import Input
from app.modules.identity.routes import check_session
from app.modules.identity.security import Problem, digest, iso, key, now
from app.modules.recipes.parser import VERSION, Content, Issue, Preview, parse

router = APIRouter()


class Draft(Input):
    markdown: str


class DishWrite(Draft):
    summary: str | None = Field(None, max_length=2000)
    flavor: str | None = Field(None, max_length=100)
    category_id: str | None = None
    tag_ids: list[str] = Field(default_factory=list)
    cover_id: str | None = None
    cutout_id: str | None = None
    is_listed: bool = False


class Replacement(DishWrite):
    rev: int = Field(ge=1)
    summary: str | None = Field(max_length=2000)
    flavor: str | None = Field(max_length=100)
    category_id: str | None
    tag_ids: list[str]
    cover_id: str | None
    cutout_id: str | None
    is_listed: bool


class Recipe(BaseModel):
    markdown: str
    body_rev: int
    parser_version: str
    content: Content | None
    issues: list[Issue]


class Summary(BaseModel):
    id: str
    rev: int
    name: str
    summary: str | None
    flavor: str | None
    category: None = None
    tags: list[dict] = Field(default_factory=list)
    cover: None = None
    cutout: None = None
    is_listed: bool
    has_steps: bool
    main_ingredients: list[str]
    updated_at: str


class Detail(Summary):
    recipe: Recipe | None


class Page(BaseModel):
    items: list[Summary]
    next_cursor: str | None


def validate(request, draft):
    with transaction(request.app.state.engine) as db:
        check_session(request, db)
    if len(draft.markdown.encode()) > 1024**2:
        raise Problem(413, "payload_too_large", "菜谱正文不能超过 1 MiB")
    return parse(draft.markdown)


@router.post("/recipe-previews")
def preview(request: Request, draft: Draft) -> Preview:
    return validate(request, draft)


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


def summary(row, parsed):
    groups = parsed.content.ingredient_groups if parsed else []
    return Summary(
        id=str(row.id),
        rev=row.rev,
        name=row.name,
        summary=row.summary,
        flavor=row.flavor,
        is_listed=bool(row.is_listed),
        has_steps=bool(parsed and parsed.content.steps),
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


def detail(db, dish_id):
    row = db.execute(select(dishes).where(dishes.c.id == dish_id)).mappings().first()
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
    return Detail(**summary(row, parsed).model_dump(), recipe=recipe)


@router.get("/dishes/{dish_id}")
def get_dish(request: Request, dish_id: int) -> Detail:
    with transaction(request.app.state.engine) as db:
        check_session(request, db)
        return detail(db, dish_id)


@router.get("/dishes")
def library(
    request: Request,
    limit: Annotated[int, Query(ge=1, le=100)] = 30,
    cursor: str | None = None,
    q: str = "",
    is_listed: bool | None = None,
    has_steps: bool | None = None,
) -> Page:
    with transaction(request.app.state.engine) as db:
        check_session(request, db)
        query = select(dishes).outerjoin(recipes, recipes.c.dish_id == dishes.c.id)
        if is_listed is not None:
            query = query.where(dishes.c.is_listed == is_listed)
        if has_steps is not None:
            query = query.where(
                recipes.c.has_steps == 1
                if has_steps
                else (recipes.c.has_steps == 0) | recipes.c.dish_id.is_(None)
            )
        if key(q):
            query = query.where(
                dishes.c.name_key.contains(key(q), autoescape=True)
                | recipes.c.ingredient_text.contains(key(q), autoescape=True)
            )
        scope = digest(repr((key(q), is_listed, has_steps)))[:16]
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
        return Page(
            items=[summary(r, data.get(r.id)) for r in rows],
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
    if (
        any(x is not None for x in [data.category_id, data.cover_id, data.cutout_id])
        or data.tag_ids
    ):
        raise Problem(422, "validation_failed", "本版本暂未开放分类、标签和图片设置")
    name_key = key(parsed.name)
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        stamp = now()
        values = {
            "name": parsed.name,
            "name_key": name_key,
            "summary": (data.summary or "").strip() or None,
            "flavor": (data.flavor or "").strip() or None,
            "is_listed": data.is_listed,
            "updated_by": user.id,
            "updated_at": stamp,
        }
        if dish_id is not None:
            current = db.scalar(select(dishes.c.rev).where(dishes.c.id == dish_id))
            if current is None:
                raise Problem(404, "not_found", "找不到这道菜")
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
        previous = (
            db.execute(select(recipes).where(recipes.c.dish_id == dish_id))
            .mappings()
            .first()
        )
        if "\n" not in data.markdown.strip() and not any(
            parsed.content.model_dump().values()
        ):
            db.execute(delete(recipes).where(recipes.c.dish_id == dish_id))
        else:
            rev = (
                previous.body_rev + int(previous.markdown != data.markdown)
                if previous
                else 1
            )
            fields = dict(
                markdown=data.markdown,
                body_rev=rev,
                updated_at=stamp,
                **derived(parsed, rev),
            )
            db.execute(
                insert(recipes)
                .values(dish_id=dish_id, created_at=stamp, **fields)
                .on_conflict_do_update(index_elements=["dish_id"], set_=fields)
            )
        return detail(db, dish_id)


@router.post("/dishes", status_code=201)
def create(request: Request, data: DishWrite) -> Detail:
    return save(request, data)


@router.put("/dishes/{dish_id}")
def replace(request: Request, dish_id: int, data: Replacement) -> Detail:
    return save(request, data, dish_id)
