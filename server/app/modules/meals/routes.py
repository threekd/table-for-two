import json
from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Header, Query, Request, Response
from sqlalchemy import select

from app.db.database import transaction
from app.db.schema_002 import dishes
from app.db.schema_004 import meal_items, meals
from app.modules.catalog.taxonomy import Id
from app.modules.identity.routes import check_session
from app.modules.identity.security import Problem, digest, now

from .models import (
    Abandon,
    Day,
    Meal,
    MealChange,
    MealCreate,
    MealPage,
    Overview,
    Status,
)
from .read import detail, find, page, today

router = APIRouter(prefix="/meals")


def issue(path, code, message):
    return {
        "path": path,
        "code": code,
        "message": message,
        "severity": "error",
        "line": None,
        "column": None,
    }


def reject(issues):
    problem = Problem(422, "validation_failed", issues[0]["message"])
    problem.issues = issues
    raise problem


def check_day(day, current):
    if day and day > current:
        problem = Problem(422, "invalid_state", "用餐日期不能晚于家庭今天")
        problem.issues = [issue("meal_date", problem.code, problem.detail)]
        raise problem


def require_active(row, rev):
    if row.status == "completed":
        problem = Problem(409, "meal_completed", "已开饭，不能再修改计划")
        problem.conflict = {
            "resource": "meal",
            "id": str(row.id),
            "current_rev": row.rev,
            "related_ids": [],
        }
        raise problem
    require_revision(row, rev)


def require_revision(row, rev):
    if row.rev != rev:
        problem = Problem(409, "revision_conflict", "餐次已更新，请重新核对")
    else:
        return
    problem.conflict = {
        "resource": "meal",
        "id": str(row.id),
        "current_rev": row.rev,
        "related_ids": [],
    }
    raise problem


def check_additions(db, values, field, existing):
    if not values:
        return
    ids = [int(item.dish_id) for item in values]
    listed = dict(
        db.execute(
            select(dishes.c.id, dishes.c.is_listed).where(dishes.c.id.in_(ids))
        ).all()
    )
    seen = set()
    errors = []
    conflicts = []
    for index, i in enumerate(ids):
        path = f"{field}.{index}.dish_id"
        if i in seen or i not in listed:
            errors.append(issue(path, "validation_failed", "请检查重复或不存在的菜品"))
        elif i in existing:
            conflicts.append(
                (i, issue(path, "already_selected", "餐桌已有，请编辑或恢复原菜品"))
            )
        elif not listed[i]:
            conflicts.append((i, issue(path, "dish_unlisted", "菜品已下架")))
        seen.add(i)
    if errors:
        reject(errors)
    if conflicts:
        identifier, first = conflicts[0]
        problem = Problem(409, first["code"], first["message"])
        problem.issues = [entry for _, entry in conflicts]
        problem.conflict = {
            "resource": "dish",
            "id": str(identifier),
            "current_rev": None,
            "related_ids": [str(i) for i, _ in conflicts],
        }
        raise problem


def append_items(db, meal_id, values, start, actor, stamp):
    if values:
        db.execute(
            meal_items.insert(),
            [
                {
                    "meal_id": meal_id,
                    "dish_id": int(item.dish_id),
                    "position": pos,
                    "note": item.note,
                    "created_at": stamp,
                    "updated_at": stamp,
                    "added_by": actor,
                    "updated_by": actor,
                }
                for pos, item in enumerate(values, start)
            ],
        )


@router.get("")
def list_meals(
    request: Request,
    date: Day | Literal["today"] | None = None,
    before_date: Day | Literal["today"] | None = None,
    status: Status | None = None,
    limit: Annotated[int, Query(ge=1, le=100)] = 30,
    cursor: str | None = None,
) -> MealPage:
    with transaction(request.app.state.engine) as db:
        user, _, _ = check_session(request, db)
        return page(db, user.id, date, before_date, status, limit, cursor)


@router.get("/overview", response_model_exclude_unset=True)
def overview(
    request: Request,
    selected: Id | None = None,
    cooking: Id | None = None,
    revision: Annotated[str | None, Query(max_length=64)] = None,
) -> Overview:
    """A bounded, consistent snapshot. Clients fall back to paging on overflow."""
    with transaction(request.app.state.engine) as db:
        user, _, _ = check_session(request, db)
        current = page(db, user.id, "today", None, None, 100, None)
        earlier = page(db, user.id, None, current.household_today, "active", 100, None)
        first = next((m.id for m in current.items if m.status == "active"), None)
        ids = {selected or first or next((m.id for m in current.items), None),
               first or next((m.id for m in earlier.items), None), cooking}
        details = {}
        for ident in sorted(i for i in ids if i):
            exists = db.scalar(select(meals.c.id).where(
                meals.c.id == int(ident), meals.c.abandoned_at.is_(None)))
            if exists is not None:
                details[ident] = detail(db, int(ident))
        result = Overview(revision="", current=current, earlier=earlier, details=details)
        result.revision = digest(json.dumps(result.model_dump(mode="json"), sort_keys=True))
        return Overview(revision=revision) if result.revision == revision else result


@router.get("/{meal_id}")
def get_meal(request: Request, meal_id: Id) -> Meal:
    with transaction(request.app.state.engine) as db:
        check_session(request, db)
        return detail(db, int(meal_id))


@router.post(
    "",
    status_code=201,
    responses={
        200: {
            "model": Meal,
            "headers": {"Idempotent-Replay": {"schema": {"type": "string"}}},
        }
    },
)
def create(
    request: Request,
    response: Response,
    data: MealCreate,
    idempotency_key: Annotated[str, Header()],
) -> Meal:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        try:
            key = UUID(idempotency_key)
            if (
                key.version != 4
                or str(key) != idempotency_key.lower()
                or len(request.headers.getlist("idempotency-key")) != 1
            ):
                raise ValueError
        except ValueError:
            raise Problem(400, "invalid_request", "请使用有效的餐次创建键") from None
        fingerprint = digest("create_meal:" + data.model_dump_json())
        prior = db.execute(
            select(meals).where(
                meals.c.created_by == user.id, meals.c.request_key == str(key)
            )
        ).first()
        if prior:
            if prior.request_digest != fingerprint:
                raise Problem(409, "request_key_reused", "该创建键已用于其他内容")
            response.status_code = 200
            response.headers["Idempotent-Replay"] = "true"
            return detail(db, prior.id)
        current = today(db)
        check_day(data.meal_date, current)
        # Keep legacy manual creation available. Automatic menu submissions
        # must check the slot in the write transaction, after replay handling.
        if request.headers.get("X-Meal-If-Absent") == "1":
            existing = db.scalar(
                select(meals.c.id)
                .where(
                    meals.c.meal_date == (data.meal_date or current),
                    meals.c.kind == data.kind,
                    meals.c.status == "active",
                    meals.c.abandoned_at.is_(None),
                )
                .limit(1)
            )
            if existing is not None:
                raise Problem(409, "meal_exists", "这顿饭已有人点菜，请核对后加入")
        check_additions(db, data.items, "items", set())
        stamp = now()
        meal_id = db.scalar(
            meals.insert()
            .values(
                kind=data.kind,
                meal_date=data.meal_date or current,
                name=data.name,
                note=data.note,
                created_at=stamp,
                updated_at=stamp,
                created_by=user.id,
                updated_by=user.id,
                request_key=str(key),
                request_digest=fingerprint,
            )
            .returning(meals.c.id)
        )
        append_items(db, meal_id, data.items, 0, user.id, stamp)
        return detail(db, meal_id)


@router.patch("/{meal_id}")
def change(request: Request, meal_id: Id, data: MealChange) -> Meal:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        row = find(db, int(meal_id))
        require_active(row, data.rev)
        check_day(data.meal_date, today(db))
        items = {
            i.id: i
            for i in db.execute(
                select(meal_items).where(meal_items.c.meal_id == row.id)
            )
        }
        fields = {
            k: v
            for k, v in data.model_dump(
                exclude_unset=True, exclude={"rev", "add", "edit"}
            ).items()
            if getattr(row, k) != v
        }
        seen = set()
        updates = {}
        for index, edit in enumerate(data.edit):
            i = int(edit.item_id)
            if i in seen or i not in items:
                reject(
                    [
                        issue(
                            f"edit.{index}.item_id",
                            "validation_failed",
                            "明细重复或不属于本餐",
                        )
                    ]
                )
            seen.add(i)
            diff = {
                k: v
                for k, v in edit.model_dump(
                    exclude_unset=True, exclude={"item_id"}
                ).items()
                if getattr(items[i], k) != v
            }
            if diff:
                updates[i] = diff
        check_additions(db, data.add, "add", {i.dish_id for i in items.values()})
        if not fields and not updates and not data.add:
            raise Problem(422, "validation_failed", "没有实际变更")
        stamp = now()
        for i, values in updates.items():
            db.execute(
                meal_items.update()
                .where(meal_items.c.id == i)
                .values(**values, updated_by=user.id, updated_at=stamp)
            )
        start = max((i.position for i in items.values()), default=-1) + 1
        append_items(db, row.id, data.add, start, user.id, stamp)
        db.execute(
            meals.update()
            .where(meals.c.id == row.id)
            .values(**fields, updated_at=stamp, updated_by=user.id, rev=row.rev + 1)
        )
        return detail(db, row.id)


@router.post("/{meal_id}/abandon", status_code=204)
def abandon(request: Request, meal_id: Id, data: Abandon) -> Response:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        row = find(db, int(meal_id), allow_abandoned=True)
        if row.abandoned_at is None:
            require_active(row, data.rev)
            stamp = now()
            db.execute(
                meals.update()
                .where(meals.c.id == row.id)
                .values(
                    abandoned_at=stamp,
                    abandoned_by=user.id,
                    updated_at=stamp,
                    updated_by=user.id,
                    rev=row.rev + 1,
                )
            )
        return Response(status_code=204)
