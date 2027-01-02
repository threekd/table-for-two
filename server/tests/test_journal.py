from test_completion import OPEN, PATH, PHOTOS, actual, create, items
from test_upgrade import picture

from app.db.database import transaction
from app.db.schema_002 import dishes

pytest_plugins = ["test_completion"]


def test_journal_page(dinner):
    w, _, p = dinner
    assert "journal" in p.get("instance").json()["features"]
    assert p.get("journal/1").status_code == 404
    assert p.get("journal").json()["items"] == []
    one = p.post(OPEN, json=actual(3, 1)).json()
    create(p, items(1))
    p.post("meals/2/complete", json=actual(1))
    assert w.get("journal/1").json()["meal"] == one
    first = p.get("journal?limit=1&dish_id=1").json()
    assert first["items"][0]["meal_id"] == "2"
    token = first["next_cursor"]
    assert p.get("journal", params={"cursor": token}).status_code == 400
    assert w.get("journal", params={"dish_id": "1", "cursor": token}).status_code == 400
    second = p.get("journal", params={"dish_id": "1", "cursor": token}).json()
    assert second["next_cursor"] is None
    assert [d["name"] for d in second["items"][0]["dishes"]] == ["青菜", "鸡蛋"]
    assert p.get("journal?dish_id=2").json()["items"] == []
    day = one["meal_date"]
    assert len(p.get("journal", params={"from": day, "to": day}).json()["items"]) == 2
    assert p.get("journal?from=2020-01-02&to=2020-01-01").status_code == 422
    assert p.get("journal?from=2020-02-30").status_code == 422
    create(p, items(1))
    p.post("meals/3/abandon", json={"rev": 1})
    assert p.get("journal/3").status_code == 404


def test_journal_cover_and_correction(dinner):
    _, _, p = dinner
    original = p.post(OPEN, json=actual(1, 2)).json()
    ids = [str(picture(p)[0]) for _ in range(2)]

    def card():
        records = p.get("journal").json()["items"]
        assert len(records) == 1
        return records[0]

    assert card()["cover"] is None
    p.put(PHOTOS, json={"rev": 2, "photo_ids": ids})
    assert card()["cover"]["id"] == ids[0]
    p.put(PHOTOS, json={"rev": 3, "photo_ids": ids[::-1]})
    assert card()["cover"]["id"] == ids[1]
    p.put(PHOTOS, json={"rev": 4, "photo_ids": []})
    assert card()["cover"] is None
    data = {"rev": 5, "actual_items": items(2), "meal_date": "2020-01-02"}
    token = p.post(PATH + "/corrections/preview", json=data).json()["impact_token"]
    updated = p.post(
        PATH + "/corrections/commit",
        json={**data, "impact_token": token, "confirmed": False},
    ).json()
    assert card()["completed_at"] == original["completed_at"]
    assert card()["meal_date"] == "2020-01-02"
    assert (
        updated
        == p.get("journal/1").json()["meal"]
        == p.post(OPEN, json=actual(1)).json()
    )
    assert p.get("journal?dish_id=1").json()["items"] == []
    assert p.get("journal?from=2020-01-03").json()["items"] == []


def test_history_names_and_ids_are_per_meal(dinner):
    _, _, p = dinner
    first = p.post(OPEN, json=actual(1, 2)).json()
    with transaction(p.app.state.engine, write=True) as db:
        db.execute(dishes.update().where(dishes.c.id == 1).values(name="新名字"))
    create(p, items(1))
    second = p.post("meals/2/complete", json=actual(1)).json()
    for rev, selection in [(2, items(2)), (3, items(1, 2))]:
        change = {"rev": rev, "actual_items": selection}
        preview = p.post(PATH + "/corrections/preview", json=change).json()
        assert p.post(
            PATH + "/corrections/commit",
            json={
                **change,
                "impact_token": preview["impact_token"],
                "confirmed": False,
            },
        ).is_success
    cards = p.get("journal?dish_id=1").json()["items"]
    assert len(cards) == 2
    newest, oldest = [card["dishes"][0] for card in cards]
    assert newest["name"] == "新名字" and oldest["name"] == "鸡蛋"
    assert newest["item_id"] == second["items"][0]["id"]
    assert oldest["item_id"] == first["items"][0]["id"] != newest["item_id"]


def test_entry_photos_history_and_correction(dinner):
    _, _, p = dinner
    result = p.post(OPEN, json=actual(1, 2)).json()
    item = result["items"][0]["id"]
    url = "journal/1/writing"
    data = {"topic": "diary", "rev": 2, "body": "周末"}
    assert p.put(url, json=data).json()["writing"][0]["mine"]
    assert p.put(url, json=data).status_code == 409
    data.update(topic="rating", item_id=item, stars=5, rev=3)
    assert p.put(url, json={**data, "stars": 6}).status_code == 422
    assert p.put(url, json=data).is_success
    assert p.put(
        url, json={"topic": "lesson", "rev": 4, "item_id": item, "body": "小火"}
    ).is_success
    photo = str(picture(p)[0])
    assert p.put(
        f"journal/1/items/{item}/photos", json={"rev": 5, "photo_ids": [photo]}
    ).is_success
    timeline = p.get("journal").json()["items"][0]["dishes"][0]
    assert timeline["writing"][0]["author_id"]
    assert "avatar_id" in timeline["writing"][0]
    assert [(w["topic"], w["stars"]) for w in timeline["writing"]] == [("rating", 5)]
    dish = p.get("journal?dish_id=1").json()["items"][0]["dishes"][0]
    assert dish["photos"] == [photo] and len(dish["writing"]) == 2
    for rev, ids in [(6, items(2)), (7, items(2, 1))]:
        change = {"rev": rev, "actual_items": ids}
        preview = p.post(PATH + "/corrections/preview", json=change).json()
        if rev == 6:
            assert preview["affected"][0]["records"] == 3
        assert p.post(
            PATH + "/corrections/commit",
            json={**change, "impact_token": preview["impact_token"], "confirmed": True},
        ).is_success
        assert len(p.get("journal/1").json()["writing"]) == (1 if rev == 6 else 3)


def test_atomic_backfill_stats(dinner):
    from uuid import uuid4

    _, _, p = dinner
    data = {
        "key": str(uuid4()),
        "meal_date": "2025-01-01",
        "kind": "dinner",
        "photo_ids": [],
        "actual_items": items(4),
    }
    assert (
        p.post("journal/backfill", json={**data, "photo_ids": ["999"]}).status_code
        == 404
    )
    first = p.post("journal/backfill", json=data)
    assert first.is_success
    assert p.post("journal/backfill", json=data).json() == first.json()
    assert p.post("journal/backfill", json={**data, "kind": "lunch"}).status_code == 409
    stats = p.get("journal/stats/summary").json()
    assert stats["total"] == 1 and stats["ranking"][0]["id"] == "4"


def test_ranking_uses_current_dish_art_after_meal(dinner):
    from io import BytesIO

    from PIL import Image
    from test_catalog import defaults

    _, _, phone = dinner
    assert phone.post(OPEN, json=actual(1)).is_success
    url = "journal/stats/summary"
    old = phone.get(url).json()["ranking"][0]
    cover = str(picture(phone)[0])
    png = BytesIO()
    Image.new("RGBA", (32, 32), (255, 100, 0, 180)).save(png, "PNG")
    art = phone.post(
        "media?transparent=true", files={"file": ("egg.png", png.getvalue())}
    ).json()["id"]
    data = {**defaults, "markdown": "# 鸡蛋", "cover_id": cover, "cutout_id": art}
    assert phone.put("dishes/1", json={**data, "rev": 1}).is_success
    for period in ("all", "year", "month"):
        assert phone.get(f"{url}?period={period}").json()["ranking"] == [
            {**old, "cover_id": cover, "cutout_id": art}
        ]
    assert phone.put("dishes/1", json={**data, "rev": 2, "cutout_id": None}).is_success
    assert phone.get(url).json()["ranking"] == [{**old, "cover_id": cover}]


def test_separate_member_diaries(dinner):
    web, headers, phone = dinner
    phone.post(OPEN, json=actual(1))
    url = "journal/1/writing"
    diary = {"topic": "diary", "rev": 2, "body": "one"}
    assert phone.put(url, json=diary).is_success
    assert web.put(url, json=diary, headers=headers).status_code == 409
    assert web.put(
        url, json={**diary, "rev": 3, "body": "two"}, headers=headers
    ).is_success
    assert [x["mine"] for x in phone.get("journal/1").json()["writing"]] == [
        True,
        False,
    ]
    assert [x["mine"] for x in web.get("journal/1").json()["writing"]] == [False, True]
    assert (
        phone.put(url, json={**diary, "rev": 4, "body": ""}).json()["writing"][0][
            "body"
        ]
        == "two"
    )


def test_search_filters(dinner):
    _, _, p = dinner
    meal = p.post(OPEN, json=actual(1, 2)).json()
    for index, topic in enumerate(["diary", "lesson"]):
        data = {"rev": 2 + index, "topic": topic, "body": "辣椒" + topic}
        if index:
            data["item_id"] = meal["items"][0]["id"]
        assert p.put("journal/1/writing", json=data).status_code == 200
    create(p, items(1))
    p.post("meals/2/complete", json=actual(1))

    def find(**params):
        return p.get("journal", params={"by_kind": "true", **params}).json()

    result = find(
        q="辣椒", content=["lesson", "diary"], dish_ids=["3", "1"], kinds=[meal["kind"]]
    )
    assert result["matched"] == 1 and result["total"] == 2
    card = result["items"][0]
    assert card["diaries"][0]["body"] == "辣椒diary"
    assert card["dishes"][0]["writing"][0]["body"] == "辣椒lesson"
    assert find(content="photos")["matched"] == find(q="%")["matched"] == 0
    cursor = find(limit=1)["next_cursor"]
    assert find(cursor=cursor)["items"][0]["meal_id"] == "1"
    assert find(q="鸡蛋")["matched"] == 2
    assert p.get("journal/stats/summary?dish_id=2").json()["total"] == 1
    change = {"rev": 4, "actual_items": items(2)}
    preview = p.post(PATH + "/corrections/preview", json=change).json()
    change.update(impact_token=preview["impact_token"], confirmed=True)
    assert p.post(PATH + "/corrections/commit", json=change).status_code == 200
    assert find(q="辣椒lesson")["matched"] == find(content="lesson")["matched"] == 0
    assert find(q="辣椒diary")["matched"] == 1


def test_simple_items_exclude_legacy_ratings_and_reject_both_writers(dinner):
    p = dinner[2]
    meal = p.post(OPEN, json=actual(1, 2)).json()
    first, second = meal["items"]
    url = f"journal/1/items/{first['id']}/rating"
    score = {"stars": 4, "body": "米饭软硬合适"}
    change = {"before": None, "after": score}
    assert p.put(url, json=change).is_success
    with transaction(p.app.state.engine, write=True) as db:
        db.connection().exec_driver_sql(
            "UPDATE dishes SET is_simple=1 WHERE id=?", (int(first["dish_id"]),)
        )
    detail = p.get("journal/1").json()
    assert not detail["writing"]
    summary = p.get("journal").json()["items"][0]["dishes"]
    assert [d["is_simple"] for d in summary] == [True, False]
    assert not summary[0]["writing"]
    assert not p.get("journal", params={"q": score["body"]}).json()["matched"]
    assert p.put(url, json=change).status_code == 422
    entry = {
        "rev": detail["meal"]["rev"],
        "item_id": first["id"],
        "topic": "rating",
        **score,
    }
    assert p.put("journal/1/writing", json=entry).status_code == 422
    assert p.put(f"journal/1/items/{second['id']}/rating", json=change).is_success


def test_item_ratings(dinner):
    web, headers, phone = dinner
    result = phone.post(OPEN, json=actual(1, 2)).json()
    one, two = [f"journal/1/items/{i['id']}/rating" for i in result["items"]]
    base = dict(stars=3, body="ok")
    new = dict(before=None, after=base)
    assert phone.put(one, json=new).is_success
    assert web.put(one, headers=headers, json=new).is_success
    assert phone.put(two, json=new).is_success
    assert phone.put(one, json=new).json()["meal"]["rev"] == 5
    assert phone.put(
        one, json=dict(before=base, after=dict(stars=4, body="ok"))
    ).is_success
    patch = dict(before=base, after=dict(stars=3, body="better"))
    data = phone.put(one, json=patch).json()
    assert data["meal"]["rev"] == 7
    assert phone.put(one, json=patch).json()["meal"]["rev"] == 7
    for after in (None, dict(stars=1, body="ok"), dict(stars=3, body="other")):
        assert phone.put(one, json=dict(before=base, after=after)).status_code == 409
    clear = dict(before=dict(stars=4, body="better"), after=None)
    assert phone.put(one, json=clear).is_success
    final = phone.put(one, json=clear).json()
    assert final["meal"]["rev"] == 8
    assert len(final["writing"]) == 2
    assert sum(r["mine"] for r in final["writing"]) == 1
    assert phone.put("journal/1/items/999/rating", json=new).status_code == 404
    assert (
        phone.put(one, json=dict(before=None, after=dict(stars=0, body=""))).status_code
        == 422
    )
