"""Read-only views of completed meals, with the original meal and item IDs."""

from typing import Annotated

from fastapi import APIRouter, Query, Request
from pydantic import BaseModel
from sqlalchemy import select

from app.db.database import transaction
from app.db.schema_001 import media
from app.db.schema_004 import meal_items, meal_photos, meals
from app.modules.catalog.taxonomy import Id
from app.modules.identity.routes import check_session
from app.modules.identity.security import Problem, digest, iso
from app.modules.media.models import Media, info

from .models import Day, Kind, Meal
from .read import contents, detail, paginate

router = APIRouter(prefix="/journal")


class JournalDish(BaseModel):
    item_id: str
    dish_id: str
    name: str
    cover: Media | None
    cutout: Media | None


class JournalCard(BaseModel):
    meal_id: str
    rev: int
    meal_date: Day
    kind: Kind
    name: str | None
    completed_at: str
    cover: Media | None
    dishes: list[JournalDish]


class JournalPage(BaseModel):
    items: list[JournalCard]
    next_cursor: str | None


class JournalDetail(BaseModel):
    meal: Meal


def completed():
    return select(meals).where(
        meals.c.status == "completed", meals.c.abandoned_at.is_(None)
    )


@router.get("")
def journal(
    request: Request,
    start: Annotated[Day | None, Query(alias="from")] = None,
    to: Day | None = None,
    dish_id: Id | None = None,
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
        if dish_id:
            i = meal_items.c
            query = query.where(
                select(i.id)
                .where(
                    i.meal_id == meals.c.id,
                    i.dish_id == int(dish_id),
                    i.is_actual.is_(True),
                )
                .exists()
            )
        scope = digest(repr(("journal", user.id, start, to, dish_id)))[:16]
        rows, next_cursor = paginate(
            db, query, scope, meals.c.completed_at, limit, cursor
        )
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
        return JournalPage(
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
                    dishes=[
                        JournalDish(
                            item_id=i.id,
                            dish_id=i.dish_id,
                            name=i.name,
                            cover=i.cover,
                            cutout=i.cutout,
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
        check_session(request, db)
        if db.execute(completed().where(meals.c.id == int(meal_id))).first() is None:
            raise Problem(404, "not_found", "找不到这顿饭的食记")
        return JournalDetail(meal=detail(db, int(meal_id)))
