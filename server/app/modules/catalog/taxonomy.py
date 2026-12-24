from typing import Annotated

from fastapi import APIRouter, Request
from pydantic import BaseModel, Field, StringConstraints
from sqlalchemy import func, select
from sqlalchemy.dialects.sqlite import insert

from app.db.database import transaction
from app.db.schema_002 import categories, dish_tags, dishes, tags
from app.modules.identity.models import Input
from app.modules.identity.routes import check_session
from app.modules.identity.security import Problem, key, now

router = APIRouter()
Id = Annotated[str, StringConstraints(pattern=r"^[1-9][0-9]{0,17}$")]


class Taxon(BaseModel):
    id: str
    name: str
    rev: int
    position: int | None = None


class Counted(Taxon):
    dish_count: int


class Name(Input):
    name: Annotated[
        str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)
    ]


class Revision(Input):
    rev: int = Field(ge=1)


class Rename(Name, Revision):
    pass


class Position(Revision):
    id: Id


class Order(Input):
    items: list[Position]


class Merge(Revision):
    target_id: Id
    target_rev: int = Field(ge=1)


class Affected(BaseModel):
    affected_count: int


class Merged(Affected):
    tag: Taxon


def taxon(row):
    return Taxon(
        id=str(row.id),
        name=row.name,
        rev=row.rev,
        position=getattr(row, "position", None),
    )


def ordered(db, table):
    return [
        taxon(t)
        for t in db.execute(
            select(table).order_by(
                table.c.position if table is categories else table.c.name_key,
                table.c.id,
            )
        )
    ]


def conflict():
    raise Problem(409, "revision_conflict", "分类或标签已变更，请刷新后重试")


def check(db, table, i, rev):
    row = db.execute(select(table).where(table.c.id == i)).first()
    if not row:
        raise Problem(404, "not_found", "分类或标签不存在")
    if row.rev != rev:
        conflict()
    return row


def store(request, table, data, i=None):
    with transaction(request.app.state.engine, write=True) as db:
        check_session(request, db)
        if i is not None:
            check(db, table, i, data.rev)
        k = key(data.name)
        if not k:
            raise Problem(422, "validation_failed", "名称不能为空")
        if db.scalar(select(table.c.id).where(table.c.name_key == k, table.c.id != i)):
            raise Problem(409, "name_taken", "已有同名记录")
        stamp = now()
        if i is None:
            stmt = table.insert().values(created_at=stamp)
            if table is categories:
                stmt = stmt.values(
                    position=(db.scalar(select(func.max(categories.c.position))) or 0)
                    + 1
                )
        else:
            stmt = table.update().where(table.c.id == i).values(rev=data.rev + 1)
        return taxon(
            db.execute(
                stmt.values(name=data.name, name_key=k, updated_at=stamp).returning(
                    table
                )
            ).one()
        )


def register(table):
    path = "/" + table.name

    @router.get(path, name="list_" + table.name)
    def listing(request: Request) -> list[Counted]:
        with transaction(request.app.state.engine) as db:
            check_session(request, db)
            fk = dishes.c.category_id if table is categories else dish_tags.c.tag_id
            counts = dict(db.execute(select(fk, func.count()).group_by(fk)).all())
            return [
                Counted(**t.model_dump(), dish_count=counts.get(int(t.id), 0))
                for t in ordered(db, table)
            ]

    @router.post(path, status_code=201, name="add_" + table.name)
    def create(request: Request, data: Name) -> Taxon:
        return store(request, table, data)

    @router.patch(path + "/{item_id}", name="rename_" + table.name)
    def rename(request: Request, item_id: Id, data: Rename) -> Taxon:
        return store(request, table, data, int(item_id))

    @router.post(path + "/{item_id}/remove", name="remove_" + table.name)
    def remove(request: Request, item_id: Id, data: Revision) -> Affected:
        return change(request, table, int(item_id), data)


@router.put("/categories/order")
def order(request: Request, data: Order) -> list[Taxon]:
    with transaction(request.app.state.engine, write=True) as db:
        check_session(request, db)
        current = ordered(db, categories)
        if len(current) != len(data.items) or {t.id: t.rev for t in current} != {
            t.id: t.rev for t in data.items
        }:
            conflict()
        for pos, item in enumerate(data.items, 1):
            db.execute(
                categories.update()
                .where(categories.c.id == int(item.id), categories.c.position != pos)
                .values(position=pos, rev=item.rev + 1, updated_at=now())
            )
        return ordered(db, categories)


def change(request, table, i, data):
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        check(db, table, i, data.rev)
        stamp = now()
        stmt = dishes.update().values(
            rev=dishes.c.rev + 1, updated_at=stamp, updated_by=user.id
        )
        if table is categories:
            count = db.execute(
                stmt.where(dishes.c.category_id == i).values(category_id=None)
            ).rowcount
        else:
            related = select(dish_tags.c.dish_id).where(dish_tags.c.tag_id == i)
            count = db.execute(stmt.where(dishes.c.id.in_(related))).rowcount
            if isinstance(data, Merge):
                target = int(data.target_id)
                if i == target:
                    raise Problem(422, "validation_failed", "请选择其他标签")
                check(db, tags, target, data.target_rev)
                for dish_id in db.scalars(related).all():
                    db.execute(
                        insert(dish_tags)
                        .values(dish_id=dish_id, tag_id=target, created_at=stamp)
                        .on_conflict_do_nothing()
                    )
                merged = db.execute(
                    tags.update()
                    .where(tags.c.id == target)
                    .values(rev=data.target_rev + 1, updated_at=stamp)
                    .returning(tags)
                ).one()
            db.execute(dish_tags.delete().where(dish_tags.c.tag_id == i))
        db.execute(table.delete().where(table.c.id == i))
        if isinstance(data, Merge):
            return Merged(affected_count=count, tag=taxon(merged))
        return Affected(affected_count=count)


@router.post("/tags/{item_id}/merge")
def merge(request: Request, item_id: Id, data: Merge) -> Merged:
    return change(request, tags, int(item_id), data)


register(categories)
register(tags)
