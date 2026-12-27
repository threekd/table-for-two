"""Shared menu order and per-member, explicitly revalidated read models."""

from typing import Literal

from fastapi import APIRouter, Request, Response
from pydantic import BaseModel, Field
from sqlalchemy import literal_column, select, text

from app.db.database import transaction
from app.db.schema_002 import categories, dishes, recipes
from app.db.schema_004 import dish_favorites
from app.modules.catalog.routes import Summary, decode, related, summary, with_favorite
from app.modules.catalog.taxonomy import Id, Taxon, ordered, tags
from app.modules.identity.instance import menu_enabled
from app.modules.identity.models import Input
from app.modules.identity.routes import check_session
from app.modules.identity.security import Problem, digest

router = APIRouter()
position = literal_column("dishes.menu_position")


class Group(Input):
    category_id: Id | None
    order_version: str
    ids: list[Id]


class Change(Input):
    groups: list[Group] = Field(min_length=1)


class Entry(BaseModel):
    id: str
    name: str
    is_listed: bool
    cover_id: str | None
    cutout_id: str | None


class Workspace(BaseModel):
    groups: list[Group]
    categories: list[Taxon]
    items: list[Entry]


def member(request, db):
    user, _, _ = check_session(request, db)
    if not menu_enabled():
        raise Problem(404, "not_found", "菜单排序暂未启用")
    return user.id


def sid(value):
    return None if value is None else str(value)


def workspace(db):
    cats = ordered(db, categories)
    groups = {c.id: [] for c in cats}
    groups[None] = []
    items = []
    for r in db.execute(
        select(dishes).order_by(dishes.c.category_id, position, dishes.c.id)
    ):
        groups[sid(r.category_id)].append(str(r.id))
        items.append(
            Entry(
                id=str(r.id),
                name=r.name,
                is_listed=r.is_listed,
                cover_id=sid(r.cover_id),
                cutout_id=sid(r.cutout_id),
            )
        )
    return Workspace(
        categories=cats,
        items=items,
        groups=[
            Group(category_id=k, ids=v, order_version=digest(repr((k, v))))
            for k, v in groups.items()
        ],
    )


@router.get("/menu/order")
def read_order(request: Request) -> Workspace:
    with transaction(request.app.state.engine) as db:
        member(request, db)
        return workspace(db)


@router.put("/menu/order")
def save_order(request: Request, data: Change) -> Workspace:
    with transaction(request.app.state.engine, write=True) as db:
        member(request, db)
        old = {g.category_id: g for g in workspace(db).groups}
        changes = []
        seen = set()
        for g in data.groups:
            src = old.get(g.category_id)
            if not src or src.order_version != g.order_version:
                raise Problem(
                    409, "menu_order_conflict", "分类或菜品顺序已改变，请核对最新顺序"
                )
            if (
                g.category_id in seen
                or len(g.ids) != len(src.ids)
                or set(g.ids) != set(src.ids)
            ):
                raise Problem(422, "validation_failed", "请提交分类内不重复的全部菜品")
            seen.add(g.category_id)
            changes.extend(
                {"pos": i, "id": int(k)}
                for i, k in enumerate(g.ids, 1)
                if src.ids[i - 1] != k
            )
        if changes:
            db.execute(
                text("UPDATE dishes SET menu_position=:pos WHERE id=:id"), changes
            )
        return workspace(db)


class MenuItem(Summary):
    menu_position: int


class Snapshot(BaseModel):
    schema_version: Literal[1] = 1
    menu_version: str
    categories: list[Taxon]
    tags: list[Taxon]
    items: list[MenuItem]
    total_count: int
    favorite_count: int
    has_favorites: bool


@router.get("/menu", responses={304: {"description": "Unchanged"}})
def menu(
    request: Request, response: Response, include_unlisted: bool = False
) -> Snapshot:
    with transaction(request.app.state.engine) as db:
        uid = member(request, db)
        query = (
            with_favorite(uid)
            .add_columns(position.label("menu_position"))
            .outerjoin(categories, dishes.c.category_id == categories.c.id)
        )
        if not include_unlisted:
            query = query.where(dishes.c.is_listed == 1)
        rows = (
            db.execute(
                query.order_by(
                    dishes.c.category_id.is_(None),
                    categories.c.position,
                    dishes.c.category_id,
                    position,
                    dishes.c.id,
                )
            )
            .mappings()
            .all()
        )
        records = {
            r.dish_id: decode(r)
            for r in db.execute(
                select(recipes).where(recipes.c.dish_id.in_([r.id for r in rows]))
            ).mappings()
        }
        links = related(db, rows)
        items = [
            MenuItem(
                **summary(r, records.get(r.id), links[r.id]).model_dump(),
                menu_position=r.menu_position,
            )
            for r in rows
        ]
        used = {sid(r.category_id) for r in rows}
        result = Snapshot(
            menu_version="",
            items=items,
            categories=[c for c in ordered(db, categories) if c.id in used],
            tags=ordered(db, tags),
            total_count=len(rows),
            favorite_count=sum(i.is_favorite for i in items),
            has_favorites=db.scalar(
                select(dish_favorites.c.dish_id)
                .where(dish_favorites.c.user_id == uid)
                .limit(1)
            )
            is not None,
        )
    result.menu_version = digest(
        f"{uid}:{include_unlisted}:" + result.model_dump_json()
    )
    etag = '"' + result.menu_version + '"'
    headers = {"ETag": etag, "Vary": "Authorization, Cookie"}
    if etag in [
        s.strip().removeprefix("W/")
        for s in request.headers.get("if-none-match", "").split(",")
    ]:
        return Response(status_code=304, headers=headers)
    response.headers.update(headers)
    return result
