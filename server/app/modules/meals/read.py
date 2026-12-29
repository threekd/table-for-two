from collections import defaultdict
from datetime import datetime
from zoneinfo import ZoneInfo

from sqlalchemy import literal_column, select, tuple_

from app.db.schema_001 import household, media
from app.db.schema_002 import dishes, recipes
from app.db.schema_004 import meal_items, meal_photos, meals
from app.modules.identity.security import Problem, digest, iso, now
from app.modules.media.models import info

from .models import Meal, MealItem, MealPage, MealSummary, calendar_day


def today(db):
    zone = ZoneInfo(db.scalar(select(household.c.timezone)))
    return datetime.fromtimestamp(now() / 1000, zone).date().isoformat()


def find(db, meal_id, *, allow_abandoned=False):
    row = db.execute(select(meals).where(meals.c.id == meal_id)).first()
    if row is None:
        raise Problem(404, "not_found", "找不到餐次")
    if row.abandoned_at is not None and not allow_abandoned:
        raise Problem(410, "meal_abandoned", "这顿饭已放弃，请重新选择餐次")
    return row


def contents(db, rows, *, include_hidden=False):
    grouped = defaultdict(list)
    if not rows:
        return grouped
    items = meal_items.c
    dishes_by_meal = {r.id: r for r in rows}
    records = db.execute(
        select(
            meal_items,
            dishes.c.name,
            literal_column("dishes.is_simple").label("is_simple"),
            dishes.c.is_listed,
            dishes.c.cover_id,
            dishes.c.cutout_id,
            recipes.c.has_steps,
        )
        .join(dishes, items.dish_id == dishes.c.id)
        .outerjoin(recipes, recipes.c.dish_id == items.dish_id)
        .where(items.meal_id.in_(dishes_by_meal.keys()))
        .order_by(items.meal_id, items.position, items.id)
    ).all()
    ids = {i for r in records for i in (r.cover_id, r.cutout_id) if i is not None}
    pictures = (
        {r.id: info(r) for r in db.execute(select(media).where(media.c.id.in_(ids)))}
        if ids
        else {}
    )
    for r in records:
        done = dishes_by_meal[r.meal_id].status == "completed"
        if done and not r.is_actual and not include_hidden:
            continue
        grouped[r.meal_id].append(
            MealItem(
                id=str(r.id),
                dish_id=str(r.dish_id),
                name=(r.dish_name_snapshot or r.name) if done else r.name,
                note=r.note,
                is_skipped=r.is_skipped,
                is_actual=r.is_actual,
                is_listed=r.is_listed,
                is_simple=bool(r.is_simple),
                has_steps=bool(r.has_steps),
                cover=pictures.get(r.cover_id),
                cutout=pictures.get(r.cutout_id),
            )
        )
    return grouped


def summary(row, items):
    planned = [i.name for i in items if not i.is_skipped]
    regular = [i.name for i in items if not i.is_skipped and not i.is_simple]
    return MealSummary(
        recipe_count=len(regular),
        recipe_names=regular[:3],
        id=str(row.id),
        rev=row.rev,
        meal_date=row.meal_date,
        kind=row.kind,
        name=row.name,
        note=row.note,
        status=row.status,
        created_at=iso(row.created_at),
        updated_at=iso(row.updated_at),
        completed_at=iso(row.completed_at) if row.completed_at is not None else None,
        item_count=len(planned),
        skipped_count=len(items) - len(planned),
        dish_names=planned[:3],
    )


def detail(db, meal_id):
    row = find(db, meal_id)
    items = contents(db, [row])[row.id]
    photos = []
    if row.status == "completed":
        photos = [
            info(m)
            for m in db.execute(
                select(media)
                .join(meal_photos, meal_photos.c.media_id == media.c.id)
                .where(meal_photos.c.meal_id == row.id)
                .order_by(meal_photos.c.position)
            )
        ]
    return Meal(**summary(row, items).model_dump(), items=items, photos=photos)


def paginate(db, query, scope, order, limit, cursor):
    c = meals.c
    if cursor is not None:
        try:
            prefix, day, stamp, identifier = cursor.split(".")
            if (
                prefix != scope
                or len(day) != 10
                or calendar_day(day) != day
                or not 0 < int(identifier) < 2**63
                or not 0 <= int(stamp) < 2**63
            ):
                raise ValueError
        except ValueError:
            raise Problem(400, "invalid_cursor", "请刷新列表") from None
        query = query.where(
            tuple_(c.meal_date, order, c.id) < (day, int(stamp), int(identifier))
        )
    if order.key == "meal_slot":
        query = query.add_columns(order)
    rows = db.execute(
        query.order_by(c.meal_date.desc(), order.desc(), c.id.desc()).limit(limit + 1)
    ).all()
    next_cursor = None
    if len(rows) > limit:
        rows = rows[:limit]
        r = rows[-1]
        next_cursor = f"{scope}.{r.meal_date}.{getattr(r, order.key)}.{r.id}"
    return rows, next_cursor


def page(db, user_id, date, before_date, status, limit, cursor):
    if date and before_date:
        raise Problem(422, "validation_failed", "不能同时指定日期和截止日期")
    current = today(db)
    date = current if date == "today" else date
    before_date = current if before_date == "today" else before_date
    c = meals.c
    query = select(meals).where(c.abandoned_at.is_(None))
    if date:
        query = query.where(c.meal_date == date)
    if before_date:
        query = query.where(c.meal_date < before_date)
    if status:
        query = query.where(c.status == status)
    scope = digest(repr(("meals", user_id, date, before_date, status)))[:16]
    rows, next_cursor = paginate(db, query, scope, c.created_at, limit, cursor)
    items = contents(db, rows)
    return MealPage(
        items=[summary(r, items[r.id]) for r in rows],
        next_cursor=next_cursor,
        household_today=current,
    )
