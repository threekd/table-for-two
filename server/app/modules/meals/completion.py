"""Atomic completion, photo replacement and preview-bound corrections."""

import json
from collections import OrderedDict, defaultdict
from threading import Lock

from fastapi import APIRouter, Request, Response
from sqlalchemy import func, select

from app.db.database import transaction
from app.db.schema_001 import household
from app.db.schema_002 import dishes
from app.db.schema_004 import meal_items, meal_photos, meals, wishes
from app.db.schema_006 import entries, pictures
from app.modules.catalog.taxonomy import Id
from app.modules.identity.routes import check_session
from app.modules.identity.security import Problem, digest, iso, now, secret
from app.modules.media.routes import bind_images, detach

from .models import (
    AffectedItem,
    Completion,
    Correction,
    CorrectionCommit,
    Impact,
    Meal,
    MealPhotos,
    WishRef,
)
from .read import contents, detail, find, today
from .routes import check_day, issue, reject, require_revision

router = APIRouter(prefix="/meals")
TTL = 600_000


class Confirmations:
    """Only fingerprints live here. A restart invalidates outstanding previews."""

    def __init__(self):
        self.entries = OrderedDict()
        self.lock = Lock()

    def issue(self, fingerprint, stamp):
        token = secret()
        with self.lock:
            while self.entries and (
                len(self.entries) >= 2048
                or next(iter(self.entries.values()))[0] <= stamp
            ):
                self.entries.popitem(last=False)
            self.entries[token] = (stamp + TTL, fingerprint)
        return token

    def check(self, token, fingerprint, stamp):
        with self.lock:
            expiry, expected = self.entries.get(token, (0, None))
            if stamp >= expiry or expected != fingerprint:
                raise Problem(
                    409, "impact_changed", "确认已过期或关联已变化，请重新预览"
                )

    def consume(self, token):
        with self.lock:
            self.entries.pop(token, None)


def completed(db, meal_id, rev):
    row = find(db, int(meal_id))
    if row.status != "completed":
        raise Problem(422, "invalid_state", "请先确认开饭")
    require_revision(row, rev)
    return row


def checked_ids(values, field):
    seen = set()
    for index, value in enumerate(values):
        if value in seen:
            path = f"{field}.{index}" + (".dish_id" if field == "actual_items" else "")
            reject([issue(path, "validation_failed", "同一项不能重复提交")])
        seen.add(value)
    return seen


def selection(db, row, data, *, correcting=False):
    if not data.actual_items:
        raise Problem(422, "empty_selection", "至少保留一道实做菜")
    ids = checked_ids([int(i.dish_id) for i in data.actual_items], "actual_items")
    current = {
        i.dish_id: i
        for i in db.execute(select(meal_items).where(meal_items.c.meal_id == row.id))
    }
    available = {
        d.id: d
        for d in db.execute(
            select(dishes.c.id, dishes.c.name, dishes.c.is_listed).where(
                dishes.c.id.in_(ids)
            )
        )
    }
    errors = []
    for index, item in enumerate(data.actual_items):
        i = int(item.dish_id)
        path = f"actual_items.{index}.dish_id"
        if i not in available:
            reject([issue(path, "validation_failed", "找不到这道菜")])
        if not correcting and i not in current and not available[i].is_listed:
            errors.append(
                (item.dish_id, issue(path, "dish_unlisted", "临时补的菜已下架"))
            )
    if errors:
        problem = Problem(409, "dish_unlisted", "请移除已下架的临时菜")
        problem.issues = [e for _, e in errors]
        problem.conflict = {
            "resource": "dish",
            "id": errors[0][0],
            "current_rev": None,
            "related_ids": [i for i, _ in errors],
        }
        raise problem
    return current, available


def save_items(db, row, data, current, available, user, stamp):
    audit = {"updated_by": user, "updated_at": stamp}
    for old in current.values():
        if old.is_actual and old.dish_id not in available:
            db.execute(
                meal_items.update()
                .where(meal_items.c.id == old.id)
                .values(is_actual=0, **audit)
            )
    for position, item in enumerate(data.actual_items):
        i = int(item.dish_id)
        old = current.get(i)
        values = dict(position=position, is_actual=1, is_skipped=0, **audit)
        if not old or not old.dish_name_snapshot:
            values["dish_name_snapshot"] = available[i].name
        if "note" in item.model_fields_set:
            values["note"] = item.note
        if old:
            db.execute(
                meal_items.update().where(meal_items.c.id == old.id).values(**values)
            )
        else:
            db.execute(
                meal_items.insert().values(
                    meal_id=row.id, dish_id=i, added_by=user, created_at=stamp, **values
                )
            )


def replace_photos(db, settings, row, data, user, stamp):
    ids = [int(i) for i in data.photo_ids]
    keep = checked_ids(ids, "photo_ids")
    previous = {
        r.media_id: r.created_at
        for r in db.execute(select(meal_photos).where(meal_photos.c.meal_id == row.id))
    }
    bind_images(db, settings, user, ids, stamp, previous=previous)
    db.execute(meal_photos.delete().where(meal_photos.c.meal_id == row.id))
    if ids:
        db.execute(
            meal_photos.insert(),
            [
                {
                    "meal_id": row.id,
                    "media_id": i,
                    "position": p,
                    "created_at": previous.get(i, stamp),
                    "updated_at": stamp,
                }
                for p, i in enumerate(ids)
            ],
        )
    detach(db, previous.keys() - keep, stamp)


def update_meal(db, row, user, stamp, **fields):
    db.execute(
        meals.update()
        .where(meals.c.id == row.id)
        .values(rev=row.rev + 1, updated_by=user, updated_at=stamp, **fields)
    )
    return detail(db, row.id)


@router.post(
    "/{meal_id}/complete",
    responses={200: {"headers": {"Idempotent-Replay": {"schema": {"type": "string"}}}}},
)
def complete(
    request: Request, response: Response, meal_id: Id, data: Completion
) -> Meal:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        row = find(db, int(meal_id))
        if row.status == "completed":
            response.headers["Idempotent-Replay"] = "true"
            return detail(db, row.id)
        require_revision(row, data.rev)
        current, available = selection(db, row, data)
        stamp = now()
        save_items(db, row, data, current, available, user.id, stamp)
        replace_photos(db, request.app.state.settings, row, data, user.id, stamp)
        return update_meal(
            db, row, user.id, stamp, status="completed", completed_at=stamp
        )


@router.put("/{meal_id}/photos")
def photos(request: Request, meal_id: Id, data: MealPhotos) -> Meal:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        row = completed(db, meal_id, data.rev)
        stamp = now()
        replace_photos(db, request.app.state.settings, row, data, user.id, stamp)
        return update_meal(db, row, user.id, stamp)


def impact(db, row, data, user, current, available):
    removed = sorted(
        (i for i in current.values() if i.is_actual and i.dish_id not in available),
        key=lambda i: (i.position, i.id),
    )
    linked = defaultdict(list)
    for w in db.execute(
        select(wishes)
        .where(wishes.c.fulfilled_item_id.in_([i.id for i in removed]))
        .order_by(wishes.c.id)
    ):
        linked[w.fulfilled_item_id].append(
            WishRef(
                id=str(w.id), rev=w.rev, name=w.name, archived=w.archived_at is not None
            )
        )
    affected = [
        AffectedItem(
            item_id=str(i.id),
            name=i.dish_name_snapshot,
            records=sum(
                db.scalar(
                    select(func.count()).select_from(t).where(t.c.item_id == i.id)
                )
                for t in (entries, pictures)
            ),
            wish_count=len(linked[i.id]),
            wishes=linked[i.id],
        )
        for i in removed
    ]
    payload = data.model_dump(exclude_unset=True, exclude={"impact_token", "confirmed"})
    fingerprint = digest(
        json.dumps(
            [
                db.scalar(select(household.c.instance_key)),
                user,
                row.id,
                row.rev,
                payload,
                [item.model_dump() for item in affected],
            ],
            sort_keys=True,
        )
    )
    return affected, fingerprint


@router.post("/{meal_id}/corrections/preview")
def preview(request: Request, meal_id: Id, data: Correction) -> Impact:
    with transaction(request.app.state.engine) as db:
        user, _, _ = check_session(request, db)
        row = completed(db, meal_id, data.rev)
        check_day(data.meal_date, today(db))
        current, available = selection(db, row, data, correcting=True)
        affected, fingerprint = impact(db, row, data, user.id, current, available)
        items = contents(db, [row], include_hidden=True)[row.id]
        stamp = now()
        return Impact(
            rev=row.rev,
            impact_token=request.app.state.confirmations.issue(fingerprint, stamp),
            expires_at=iso(stamp + TTL),
            requires_confirmation=any(a.wish_count for a in affected),
            affected=affected,
            restorable=[i for i in items if not i.is_actual],
        )


@router.post("/{meal_id}/corrections/commit")
def commit(request: Request, meal_id: Id, data: CorrectionCommit) -> Meal:
    confirmations = request.app.state.confirmations
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        row = completed(db, meal_id, data.rev)
        check_day(data.meal_date, today(db))
        current, available = selection(db, row, data, correcting=True)
        affected, fingerprint = impact(db, row, data, user.id, current, available)
        stamp = now()
        confirmations.check(data.impact_token, fingerprint, stamp)
        if any(a.wish_count for a in affected):
            if not data.confirmed:
                raise Problem(
                    409, "confirmation_required", "请确认解除相关愿望的食记关联"
                )
            db.execute(
                wishes.update()
                .where(
                    wishes.c.fulfilled_item_id.in_([int(a.item_id) for a in affected])
                )
                .values(
                    fulfilled_item_id=None,
                    updated_by=user.id,
                    updated_at=stamp,
                    rev=wishes.c.rev + 1,
                )
            )
        save_items(db, row, data, current, available, user.id, stamp)
        fields = data.model_dump(
            exclude_unset=True, include={"name", "kind", "meal_date", "note"}
        )
        result = update_meal(db, row, user.id, stamp, **fields)
    confirmations.consume(data.impact_token)
    return result
