from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from uuid import uuid4

import pytest
from sqlalchemy import select
from test_upgrade import picture

from app.db.database import transaction
from app.db.schema_001 import media
from app.db.schema_002 import dishes
from app.db.schema_004 import meal_photos, wishes
from app.modules.meals import completion

PATH = "meals/1"
OPEN = PATH + "/complete"
PREVIEW = PATH + "/corrections/preview"
COMMIT = PATH + "/corrections/commit"
PHOTOS = PATH + "/photos"


def items(*ids):
    return [{"dish_id": str(i)} for i in ids]


def actual(*ids, rev=1, photos=()):
    return {
        "rev": rev,
        "actual_items": items(*ids),
        "photo_ids": list(map(str, photos)),
    }


def create(p, first):
    return p.post(
        "meals",
        headers={"Idempotency-Key": str(uuid4())},
        json={"kind": "dinner", "items": first},
    ).json()


@pytest.fixture
def dinner(kitchen):
    p = kitchen[2]
    for i, name in enumerate(["鸡蛋", "汤", "青菜", "饭"]):
        assert p.post(
            "dishes", json={"markdown": "# " + name, "is_listed": i != 3}
        ).is_success
    create(p, [{"dish_id": "1", "note": "少盐"}, {"dish_id": "2"}])
    return kitchen


def test_atomic_completion(dinner):
    w, h, p = dinner
    assert w.post(OPEN, json=actual(1)).status_code == 403
    assert p.put(PHOTOS, json={"rev": 1, "photo_ids": []}).status_code == 422
    assert p.post(OPEN, json=actual()).json()["code"] == "empty_selection"
    assert p.post(OPEN, json=actual(1, 1)).status_code == 422
    assert p.post(OPEN, json=actual(1, 3, 4)).json()["code"] == "dish_unlisted"
    assert p.get(PATH).json()["rev"] == 1
    w.patch(
        PATH, headers=h, json={"rev": 1, "edit": [{"item_id": "1", "is_skipped": True}]}
    )
    assert p.post(OPEN, json=actual(1)).json()["code"] == "revision_conflict"
    p.patch("dishes/1/listing", json={"rev": 1, "is_listed": False})
    result = p.post(OPEN, json=actual(3, 1, rev=2)).json()
    assert result["dish_names"] == ["青菜", "鸡蛋"] and result["rev"] == 3
    assert result["items"][1]["note"] == "少盐" and not result["items"][1]["is_listed"]
    assert all(i["is_actual"] and not i["is_skipped"] for i in result["items"])
    assert p.get("meals?status=active").json()["items"] == []
    assert (
        w.post(PATH + "/abandon", json={"rev": 2}, headers=h).json()["code"]
        == "meal_completed"
    )


def test_change_snapshot_and_replay(dinner):
    _, _, p = dinner
    original = p.post(OPEN, json=actual(1, 2)).json()
    with transaction(p.app.state.engine, write=True) as db:
        db.execute(dishes.update().where(dishes.c.id == 1).values(name="新名字"))
    change = {
        "rev": 2,
        "actual_items": items(4),
        "meal_date": "2020-05-01",
        "name": "晚饭",
    }
    preview = p.post(PREVIEW, json=change).json()
    assert [i["name"] for i in preview["affected"]] == ["鸡蛋", "汤"]
    assert not preview["requires_confirmation"]
    assert p.get(PATH).json() == original
    payload = {**change, "confirmed": False, "impact_token": preview["impact_token"]}
    changed = p.post(COMMIT, json=payload).json()
    assert (
        changed["dish_names"] == ["饭"]
        and changed["completed_at"] == original["completed_at"]
    )
    assert p.post(COMMIT, json=payload).status_code == 409
    replay = p.post(OPEN, json=actual(1, 2))
    assert replay.headers["Idempotent-Replay"] == "true" and replay.json() == changed
    new = {"rev": 3, "actual_items": [{"dish_id": "1", "note": None}]}
    again = p.post(PREVIEW, json=new).json()
    assert again["restorable"][0]["name"] == "鸡蛋"
    result = p.post(
        COMMIT, json={**new, "impact_token": again["impact_token"], "confirmed": False}
    ).json()
    assert result["items"][0]["id"] == original["items"][0]["id"]
    assert result["items"][0]["note"] is None and result["dish_names"] == ["鸡蛋"]


def test_wish_scope(dinner, monkeypatch):
    w, h, p = dinner
    p.post(OPEN, json=actual(1, 2))
    body = {"rev": 2, "actual_items": items(2)}

    def review():
        data = p.post(PREVIEW, json=body).json()
        return data, {**body, "confirmed": True, "impact_token": data["impact_token"]}

    _, empty = review()
    with transaction(p.app.state.engine, write=True) as db:
        for i in (1, 2):
            db.execute(
                wishes.insert().values(
                    created_by=1,
                    updated_by=1,
                    name="蛋",
                    created_at=i,
                    updated_at=i,
                    dish_id=1,
                    state="fulfilled",
                    fulfilled_date="2020-03-01",
                    fulfilled_item_id=1,
                    archived_at=i if i == 2 else None,
                )
            )
    assert p.post(COMMIT, json=empty).json()["code"] == "impact_changed"
    preview, data = review()
    assert (
        preview["requires_confirmation"] and preview["affected"][0]["wish_count"] == 2
    )
    assert preview["affected"][0]["wishes"][1]["archived"]
    assert w.post(COMMIT, json=data, headers=h).json()["code"] == "impact_changed"
    assert (
        p.post(COMMIT, json={**data, "note": "修改"}).json()["code"] == "impact_changed"
    )
    assert (
        p.post(COMMIT, json={**data, "confirmed": False}).json()["code"]
        == "confirmation_required"
    )
    with transaction(p.app.state.engine, write=True) as db:
        db.execute(wishes.update().where(wishes.c.id == 1).values(rev=2, archived_at=3))
    assert p.post(COMMIT, json=data).json()["code"] == "impact_changed"
    _, data = review()
    with monkeypatch.context() as m:
        m.setattr(completion, "now", lambda: 10**15)
        assert p.post(COMMIT, json=data).json()["code"] == "impact_changed"
    p.app.state.confirmations = completion.Confirmations()
    assert p.post(COMMIT, json=data).json()["code"] == "impact_changed"
    _, data = review()
    assert p.post(COMMIT, json=data).json()["rev"] == 3
    with transaction(p.app.state.engine) as db:
        for wish in db.execute(select(wishes)):
            assert wish.fulfilled_item_id is None and wish.dish_id == 1
            assert (
                wish.fulfilled_date == "2020-03-01"
                and wish.state == "fulfilled"
                and wish.archived_at
            )
    restore = {"rev": 3, "actual_items": items(1)}
    assert not p.post(PREVIEW, json=restore).json()["requires_confirmation"]


def test_photo_ownership_order_and_detach(dinner):
    w, h, p = dinner
    ids = [picture(p)[0] for _ in range(2)]
    assert w.post(OPEN, json=actual(1, photos=ids), headers=h).status_code == 404
    assert p.post(OPEN, json=actual(3, photos=ids * 2)).status_code == 422
    assert p.get(PATH).json()["item_count"] == 2
    assert p.post(OPEN, json=actual(1, photos=ids)).is_success
    create(p, items(2))
    assert p.post("meals/2/complete", json=actual(2, photos=ids)).status_code == 404

    def stamps():
        with transaction(p.app.state.engine) as db:
            return dict(
                db.execute(
                    select(meal_photos.c.media_id, meal_photos.c.created_at)
                ).all()
            )

    before = stamps()
    updated = w.put(PHOTOS, json={"rev": 2, "photo_ids": ["2", "1"]}, headers=h).json()
    assert [m["id"] for m in updated["photos"]] == ["2", "1"] and before == stamps()
    assert (
        p.put(PHOTOS, json={"rev": 2, "photo_ids": []}).json()["code"]
        == "revision_conflict"
    )
    assert p.put(PHOTOS, json={"rev": 3, "photo_ids": ["1", "999"]}).status_code == 404
    assert p.get(PATH).json() == updated
    assert p.put(PHOTOS, json={"rev": 3, "photo_ids": []}).json()["photos"] == []
    with transaction(p.app.state.engine) as db:
        assert all(db.scalars(select(media.c.unreferenced_at)))


@pytest.mark.parametrize("race", ["abandon", "complete", "add"])
def test_concurrent_completion(dinner, race):
    w, h, p = dinner
    barrier = Barrier(2)

    def first():
        barrier.wait(timeout=5)
        return p.post(OPEN, json=actual(1))

    def second():
        barrier.wait(timeout=5)
        if race == "add":
            return w.patch(PATH, json={"rev": 1, "add": items(3)}, headers=h)
        return w.post(
            PATH + "/" + race,
            json=actual(2) if race == "complete" else {"rev": 1},
            headers=h,
        )

    with ThreadPoolExecutor(2) as pool:
        a, b = pool.submit(first), pool.submit(second)
        left, right = a.result(), b.result()
    if race == "complete":
        assert left.json() == right.json() and left.json()["rev"] == 2
        assert sum("Idempotent-Replay" in r.headers for r in (left, right)) == 1
    else:
        assert left.is_success != right.is_success
        assert (right if left.is_success else left).status_code in (409, 410)
