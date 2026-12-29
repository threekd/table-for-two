from uuid import uuid4

from sqlalchemy import select
from test_completion import COMMIT, OPEN, PREVIEW, actual, items
from test_upgrade import picture

from app.db.database import transaction
from app.db.schema_001 import media

pytest_plugins = ["test_completion"]


def test_shared_pool(dinner):
    w, h, p = dinner
    assert "wishes" in p.get("instance").json()["features"]
    for bad in (
        {"name": " "},
        {"name": "鱼", "state": "fulfilled"},
        {"name": "鱼", "source_url": "file:///private"},
        {"name": "鱼", "source_url": "http://"},
    ):
        assert p.post("wishes", json=bad).status_code == 422
    for _ in range(2):
        r = p.post(
            "wishes",
            json={"name": " 鱼 ", "source_url": "https://example.org/鱼", "note": " "},
        )
        assert (
            r.status_code == 201
            and r.json()["name"] == "鱼"
            and r.json()["note"] is None
        )
    data = w.get("wishes?limit=1").json()
    assert data["items"][0]["id"] == "2"
    assert (
        w.get("wishes", params={"cursor": data["next_cursor"]}).json()["items"][0]["id"]
        == "1"
    )
    assert p.get("wishes", params={"cursor": data["next_cursor"]}).status_code == 400
    assert p.patch("wishes/1", json={"rev": 1}).status_code == 422
    assert w.patch(
        "wishes/1", headers=h, json={"rev": 1, "state": "learning", "archived": True}
    ).is_success
    assert (
        p.patch("wishes/1", json={"rev": 1, "name": "新名"}).json()["code"]
        == "revision_conflict"
    )
    assert p.get("wishes?state=learning").json()["items"] == []
    assert p.get("wishes?archived=true").json()["items"] == [p.get("wishes/1").json()]
    assert (
        p.patch("wishes/1", json={"rev": 2, "archived": False}).json()["state"]
        == "learning"
    )


def test_pool_groups_before_pagination_and_keeps_creation_order(dinner):
    _, _, p = dinner
    for name in ("老愿望", "已做过", "新愿望", "最近做过"):
        assert p.post("wishes", json={"name": name}).is_success
    for identifier in (4, 2):
        assert p.patch(
            f"wishes/{identifier}",
            json={"rev": 1, "state": "fulfilled", "fulfilled_date": "2020-01-01"},
        ).is_success
    assert p.patch(
        "wishes/1", json={"rev": 1, "state": "learning", "note": "最后修改"}
    ).is_success
    for size in (1, 2, 3):
        params = {"limit": size}
        ids = []
        while True:
            page = p.get("wishes", params=params).json()
            ids.extend(item["id"] for item in page["items"])
            if not page["next_cursor"]:
                break
            params["cursor"] = page["next_cursor"]
        assert ids == ["3", "1", "4", "2"]


def test_wish_cover_and_duplicate(dinner):
    w, h, p = dinner
    image = str(picture(p)[0])
    data = {"name": "糖醋鱼", "image_id": image}
    assert w.post("wishes", json=data, headers=h).status_code == 404
    assert p.post("wishes", json=data).status_code == 201
    url = "wishes/1/create-dish"
    duplicate = w.post(url, headers=h, json={"rev": 1, "name": " 鸡蛋 "})
    assert duplicate.status_code == 409 and duplicate.json()["conflict"][
        "related_ids"
    ] == ["1"]
    assert (
        p.post(url, json={"rev": 1, "name": "鱼", "tag_ids": ["99"]}).status_code == 422
    )
    assert p.get("wishes/1").json()["rev"] == 1
    created = w.post(
        url, headers=h, json={"rev": 1, "name": "糖醋鱼", "use_image": True}
    )
    assert created.status_code == 201
    dish = created.json()["dish"]
    assert dish["id"] == "5" and not dish["is_listed"] and not dish["has_steps"]
    assert p.get("dishes/5").json()["recipe"] is None
    assert dish["cover"]["id"] == image and created.json()["wish"]["state"] == "pending"
    assert (
        p.post(url, json={"rev": 2, "name": "鱼"}).json()["code"]
        == "wish_already_linked"
    )
    p.patch("wishes/1", json={"rev": 2, "image_id": None})

    def stamp():
        with transaction(p.app.state.engine) as db:
            return db.scalar(
                select(media.c.unreferenced_at).where(media.c.id == int(image))
            )

    assert stamp() is None
    assert p.put(
        "dishes/5",
        json={
            "rev": 1,
            "markdown": "# 糖醋鱼",
            "summary": None,
            "flavor": None,
            "category_id": None,
            "tag_ids": [],
            "cover_id": None,
            "cutout_id": None,
            "is_listed": False,
        },
    ).is_success
    assert stamp() is not None


def test_progress_rules(dinner):
    _, _, p = dinner
    p.post("wishes", json={"name": "新菜"})

    def change(rev, **kw):
        return p.patch("wishes/1", json={"rev": rev, **kw})

    assert change(1, fulfilled_date="2020-01-01").status_code == 422
    assert change(1, state="fulfilled", fulfilled_date="2999-01-01").status_code == 422
    assert change(1, state="fulfilled", fulfilled_item_id="1").status_code == 409
    p.post(OPEN, json=actual(1, 2))
    assert change(1, state="fulfilled", fulfilled_date="2020-01-01").is_success
    done = change(2, fulfilled_item_id="1").json()
    assert done["fulfilled_date"] == "2020-01-01" and done["dish"]["id"] == "1"
    assert change(3, dish_id="2").status_code == 422
    assert change(3, fulfilled_item_id="2").status_code == 422
    assert change(3, dish_id="2", fulfilled_item_id=None).json()["meal_id"] is None
    assert change(4, fulfilled_item_id="2").json()["meal_id"] == "1"
    assert change(5, dish_id=None).json()["fulfilled_item_id"] is None
    assert change(6, fulfilled_item_id="1").is_success
    result = change(7, state="learning").json()
    assert (
        result["fulfilled_date"] is None
        and result["meal_id"] is None
        and result["dish"]["id"] == "1"
    )


def test_two_accounts_correct_and_restore(dinner):
    w, h, p = dinner
    for i in range(3):
        assert w.post(
            "wishes", headers=h, json={"name": "蛋", "dish_id": "1"}
        ).is_success
    photos = [str(picture(p)[0]) for _ in range(2)]
    meal = p.post(OPEN, json=actual(1, 2, photos=photos)).json()
    assert p.get("wishes/1").json()["state"] == "pending"
    assert p.post(
        "meals",
        headers={"Idempotency-Key": str(uuid4())},
        json={"kind": "late_night", "meal_date": "2020-01-02", "items": items(1)},
    ).is_success
    other = p.post("meals/2/complete", json=actual(1)).json()

    def link(i, m):
        return w.patch(
            f"wishes/{i}",
            headers=h,
            json={
                "rev": 1,
                "state": "fulfilled",
                "fulfilled_item_id": m["items"][0]["id"],
            },
        )

    def review(rev, selection):
        data = {"rev": rev, "actual_items": selection, "meal_date": "2020-01-01"}
        preview = p.post(PREVIEW, json=data).json()
        return {**data, "confirmed": True, "impact_token": preview["impact_token"]}

    assert link(1, meal).json()["fulfilled_date"] == meal["meal_date"]
    stale = review(2, items(2))
    assert link(2, meal).is_success and link(3, other).is_success
    assert p.post(COMMIT, json=stale).json()["code"] == "impact_changed"
    stale = review(2, items(2))
    assert w.patch("wishes/2", headers=h, json={"rev": 2, "archived": True}).is_success
    assert p.post(COMMIT, json=stale).json()["code"] == "impact_changed"
    cards = p.get("journal?dish_id=1").json()["items"]
    assert len(cards) == 2 and len(cards[0]["dishes"]) == 2
    assert p.post(COMMIT, json=review(2, items(2))).is_success
    assert (
        p.patch("wishes/1", json={"rev": 3, "fulfilled_item_id": "1"}).json()["code"]
        == "actual_item_changed"
    )
    assert p.post(COMMIT, json=review(3, items(1, 2))).is_success
    for i in (1, 2):
        result = w.get(f"wishes/{i}").json()
        assert (
            result["meal_id"] is None and result["fulfilled_date"] == meal["meal_date"]
        )
    assert w.get("wishes/3").json()["meal_id"] == "2"
    assert w.get("wishes/3").json()["fulfilled_date"] == "2020-01-02"
    assert len(p.get("journal?dish_id=1").json()["items"]) == 2
