from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from uuid import uuid4

import pytest
from sqlalchemy import select
from test_upgrade import picture

from app.db.database import transaction
from app.db.schema_004 import meal_items, meal_photos, meals
from app.modules.meals import routes


def key():
    return {"Idempotency-Key": str(uuid4())}


@pytest.fixture()
def table(kitchen):
    web, h, phone = kitchen
    for name in ("鸡蛋", "汤", "青菜", "米饭"):
        assert phone.post(
            "dishes", json={"markdown": "# " + name, "is_listed": True}
        ).is_success
    return web, h, phone


def test_auto_slot_checks_after_replay_and_excludes_abandoned(table):
    _, _, phone = table
    data = {"kind": "dinner", "items": [{"dish_id": "1"}]}
    headers = {**key(), "X-Meal-If-Absent": "1"}
    first = phone.post("meals", headers=headers, json=data)
    assert first.status_code == 201
    assert phone.post("meals", headers=headers, json=data).status_code == 200
    second = {**headers, **key()}
    clash = phone.post("meals", headers=second, json=data)
    assert (clash.status_code, clash.json()["code"]) == (409, "meal_exists")
    assert len(phone.get("meals").json()["items"]) == 1
    assert phone.post("meals/1/abandon", json={"rev": 1}).status_code == 204
    assert phone.post("meals", headers=second, json=data).status_code == 201


def test_parallel_menu_orders_share_one_slot(table):
    web, h, phone = table
    barrier = Barrier(2)

    def order(client, headers, dish):
        barrier.wait(timeout=5)
        return client.post(
            "meals",
            json={"kind": "lunch", "items": [{"dish_id": dish}]},
            headers={**headers, **key(), "X-Meal-If-Absent": "1"},
        )

    with ThreadPoolExecutor(2) as pool:
        jobs = [pool.submit(order, web, h, "1"), pool.submit(order, phone, {}, "2")]
        assert sorted(job.result().status_code for job in jobs) == [201, 409]
    assert len(phone.get("meals").json()["items"]) == 1


def test_creation_intent(table, monkeypatch):
    web, h, phone = table
    assert "meal_table" in phone.get("instance").json()["features"]
    data = {
        "kind": "dinner",
        "name": "  晚餐 ",
        "items": [{"dish_id": "1", "note": " 少盐 "}],
    }
    for invalid in ({}, {"Idempotency-Key": "invalid"}):
        r = phone.post("meals", json=data, headers=invalid)
        assert (r.status_code, r.json()["code"]) == (400, "invalid_request")
    assert web.post("meals", headers=key(), json=data).status_code == 403
    headers = key()
    monkeypatch.setattr(routes, "today", lambda db: "2025-10-01")
    first = phone.post("meals", headers=headers, json=data)
    assert first.status_code == 201
    assert first.json()["items"][0]["note"] == "少盐"
    assert phone.post("meals", headers=key(), json=data).status_code == 201
    assert web.post("meals", headers={**headers, **h}, json=data).status_code == 201
    changed = web.patch("meals/1", headers=h, json={"rev": 1, "name": "改名"}).json()
    assert changed["rev"] == 2
    phone.patch("dishes/1/listing", json={"rev": 1, "is_listed": False})
    monkeypatch.setattr(routes, "today", lambda db: "2025-10-02")
    replay = phone.post(
        "meals", headers=headers, json={**data, "name": "晚餐", "note": " "}
    )
    assert replay.status_code == 200 and replay.headers["Idempotent-Replay"] == "true"
    assert replay.json() == phone.get("meals/1").json()
    assert (
        replay.json()["meal_date"] == "2025-10-01" and replay.json()["name"] == "改名"
    )
    assert (
        phone.post(
            "meals", headers=headers, json={**data, "meal_date": "2025-10-01"}
        ).json()["code"]
        == "request_key_reused"
    )
    for _ in range(2):
        r = phone.post("meals/1/abandon", json={"rev": 2})
        assert r.status_code == 204 and not r.content
    assert phone.post("meals", headers=headers, json=data).status_code == 410
    assert phone.get("meals/1").status_code == 410
    assert phone.patch("meals/1", json={"rev": 1, "note": "x"}).status_code == 410
    assert len(phone.get("meals").json()["items"]) == 2


def test_atomic_plan(table):
    web, h, p = table
    headers = key()
    one = {"dish_id": "1", "note": "少盐"}
    data = {"kind": "dinner", "items": [one, one]}
    bad = p.post("meals", json=data, headers=headers)
    assert (
        bad.status_code == 422 and bad.json()["issues"][0]["path"] == "items.1.dish_id"
    )
    assert p.get("meals").json()["items"] == []
    data["items"].pop()
    meal = p.post("meals", json=data, headers=headers).json()
    assert meal["dish_names"] == ["鸡蛋"] and meal["photos"] == []
    other = p.post("meals", json={**data, "kind": "late_night"}, headers=key()).json()
    assert p.patch("dishes/2/listing", json={"rev": 1, "is_listed": False}).is_success
    change = {
        "rev": 1,
        "name": "夜饭",
        "note": "两人",
        "edit": [{"item_id": "1", "is_skipped": True}],
    }
    for conflict, code in (("1", "already_selected"), ("2", "dish_unlisted")):
        r = web.patch(
            "meals/1",
            headers=h,
            json={**change, "add": [{"dish_id": "3"}, {"dish_id": conflict}]},
        )
        assert r.status_code == 409 and r.json()["code"] == code
        assert r.json()["issues"][0]["path"] == "add.1.dish_id"
        assert r.json()["conflict"]["resource"] == "dish"
        assert p.get("meals/1").json() == meal
    for bad in (
        {"add": []},
        {"name": None},
        {"note": None},
        {"kind": None},
        {"add": None},
        {"edit": [{"item_id": "2", "note": "x"}]},
        {"created_by": 1},
        {"meal_date": "2099-12-31"},
        {"meal_date": "2025-02-30"},
        {"edit": [{"item_id": "1", "is_skipped": None}]},
        {"edit": [{"item_id": "1", "note": "x"}] * 2},
    ):
        assert p.patch("meals/1", json={"rev": 1, **bad}).status_code == 422
    result = web.patch(
        "meals/1", headers=h, json={**change, "add": [{"dish_id": "3"}]}
    ).json()
    assert (
        result["rev"] == 2
        and result["dish_names"] == ["青菜"]
        and result["skipped_count"] == 1
    )
    assert result["items"][0]["note"] == "少盐" and "added_by" not in result["items"][0]
    assert p.get("meals/2").json() == other
    assert (
        p.patch("meals/1", json={**change, "add": [one]}).json()["code"]
        == "revision_conflict"
    )
    p.patch("dishes/1/listing", json={"rev": 1, "is_listed": False})
    restored = p.patch(
        "meals/1",
        json={"rev": 2, "note": None, "edit": [{"item_id": "1", "is_skipped": False}]},
    ).json()
    assert restored["dish_names"] == ["鸡蛋", "青菜"] and restored["note"] is None
    assert not restored["items"][0]["is_listed"]


def test_listing_and_completed(table):
    _, _, p = table
    today = p.get("meals?date=today").json()["household_today"]
    for day in (today, today, "2020-03-01"):
        assert (
            p.post(
                "meals", headers=key(), json={"meal_date": day, "kind": "other"}
            ).status_code
            == 201
        )
    first = p.get("meals?date=today&limit=1").json()
    assert first["items"][0]["id"] == "2"
    cursor = first["next_cursor"]
    assert p.get(f"meals?date={today}&cursor={cursor}").json()["items"][0]["id"] == "1"
    assert p.get("meals?cursor=" + cursor).status_code == 400
    assert p.get("meals?date=today&before_date=today").status_code == 422
    assert p.get("meals?date=2025-13-15").status_code == 422
    assert [
        r["id"] for r in p.get("meals?before_date=today&status=active").json()["items"]
    ] == ["3"]
    assert p.get("meals/9999").status_code == 404
    assert p.patch(
        "meals/1", json={"rev": 1, "add": [{"dish_id": "1"}, {"dish_id": "2"}]}
    ).is_success
    photos = [picture(p)[0] for _ in range(2)]
    with transaction(p.app.state.engine, write=True) as db:
        for position, image in enumerate(reversed(photos)):
            db.execute(
                meal_photos.insert().values(
                    meal_id=1,
                    media_id=image,
                    position=position,
                    created_at=1,
                    updated_at=1,
                )
            )
        db.execute(
            meal_items.update()
            .where(meal_items.c.dish_id == 1)
            .values(is_actual=1, dish_name_snapshot="旧菜名")
        )
        db.execute(
            meals.update()
            .where(meals.c.id == 1)
            .values(status="completed", completed_at=1)
        )
    finished = p.get("meals/1").json()
    assert [int(photo["id"]) for photo in finished["photos"]] == photos[::-1]
    assert finished["dish_names"] == ["旧菜名"] and len(finished["items"]) == 1
    assert finished["items"][0]["is_actual"] and finished["skipped_count"] == 0
    assert p.get("meals?status=completed").json()["items"][0]["dish_names"] == [
        "旧菜名"
    ]
    for r in (
        p.post("meals/1/abandon", json={"rev": 9}),
        p.patch("meals/1", json={"rev": 9, "name": "x"}),
    ):
        assert r.json()["code"] == "meal_completed"


def test_parallel_creation_and_ownership(table):
    _, _, p = table
    headers = key()
    barrier = Barrier(2)

    def create():
        barrier.wait(timeout=5)
        return p.post("meals", json={"kind": "lunch"}, headers=headers)

    with ThreadPoolExecutor(2) as pool:
        requests = [pool.submit(create) for _ in range(2)]
        results = [r.result() for r in requests]
    assert sorted(r.status_code for r in results) == [200, 201]
    assert results[0].json() == results[1].json()
    assert p.get("meals").json()["items"][0]["item_count"] == 0
    p.headers.clear()
    assert p.get("meals").status_code == 401
    assert p.get("meals/1").status_code == 401
    assert p.post("meals/1/abandon", json={"rev": 1}).status_code == 401


@pytest.mark.parametrize("abandon", [False, True])
def test_two_writers(table, abandon):
    web, h, p = table
    assert p.post("meals", headers=key(), json={"kind": "dinner"}).is_success
    barrier = Barrier(2)

    def first():
        barrier.wait(timeout=5)
        return (
            web.post("meals/1/abandon", headers=h, json={"rev": 1})
            if abandon
            else web.patch("meals/1", headers=h, json={"rev": 1, "note": "甲"})
        )

    def second():
        barrier.wait(timeout=5)
        return p.patch(
            "meals/1",
            json={
                "rev": 1,
                **({"add": [{"dish_id": "1"}]} if abandon else {"note": "乙"}),
            },
        )

    with ThreadPoolExecutor(2) as pool:
        a, b = pool.submit(first), pool.submit(second)
        results = [a.result(), b.result()]
    winner, loser = sorted(results, key=lambda r: r.status_code)
    assert winner.is_success and loser.status_code in (409, 410)
    if winner.status_code == 204:
        assert p.get("meals/1").status_code == 410
    else:
        assert loser.json()["conflict"]["current_rev"] == 2
        assert p.get("meals/1").json() == winner.json()
    with transaction(p.app.state.engine) as db:
        assert db.scalar(select(meals.c.rev)) == 2


def test_overview(table):
    _, _, phone = table
    empty = phone.get("meals/overview").json()
    assert not empty["current"]["items"]
    assert phone.get("meals/overview", params={"revision": empty["revision"]}).json() == {"revision": empty["revision"]}
    meal = phone.post("meals", headers=key(), json={"kind":"lunch","items":[{"dish_id":"1"}]}).json()
    snap = phone.get("meals/overview", params={"revision":empty["revision"]}).json()
    assert snap["details"][meal["id"]] == phone.get("meals/"+meal["id"]).json()
    assert snap["revision"] != empty["revision"]
