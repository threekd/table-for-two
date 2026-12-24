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
