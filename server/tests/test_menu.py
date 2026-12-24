from sqlalchemy import select

from app.db.database import transaction
from app.db.schema_004 import dish_favorites


def test_personal_favorites(kitchen):
    web, headers, phone = kitchen
    dish = phone.post("dishes", json={"markdown": "# 汤", "is_listed": True}).json()
    assert not dish["is_favorite"]
    path = "dishes/1/favorite"
    yes = {"is_favorite": True}
    no = {"is_favorite": False}
    assert web.put(path, json=yes).status_code == 403
    for invalid in ({}, {"is_favorite": 1}, {**yes, "user_id": "2"}, {**yes, "rev": 1}):
        assert phone.put(path, json=invalid).status_code == 422
    assert phone.put("dishes/999/favorite", json=yes).status_code == 404
    for _ in range(2):
        assert phone.put(path, json=yes).json() == {"dish_id": "1", **yes}
    assert not web.get("dishes/1").json()["is_favorite"]
    assert web.put(path, headers=headers, json=yes).is_success
    for _ in range(2):
        assert web.put(path, headers=headers, json=no).is_success
    assert web.get("dishes/1").json() == dish
    assert phone.get("dishes/1").json() == {**dish, **yes}
    with transaction(phone.app.state.engine) as db:
        assert len(db.execute(select(dish_favorites)).all()) == 1
    for rev, listed in enumerate((False, True, False), 1):
        updated = phone.patch(
            "dishes/1/listing", json={"rev": rev, "is_listed": listed}
        ).json()
        assert updated["is_favorite"]
        assert (
            bool(phone.get("dishes?favorites_only=true&is_listed=true").json()["items"])
            == listed
        )
    assert phone.put(path, json=no).is_success
    assert not phone.get("dishes/1").json()["is_favorite"]


def test_combined_filters_and_cursor(kitchen):
    web, _, phone = kitchen
    for route, name in (("categories", "汤"), ("tags", "清淡"), ("tags", "快手")):
        assert phone.post(route, json={"name": name}).is_success
    for i in range(6):
        dish = phone.post(
            "dishes",
            json={
                "markdown": f"# 菜{i}",
                "is_listed": i != 5,
                "category_id": "1" if i != 4 else None,
                "tag_ids": ["1"] if i == 0 else ["2", "1"],
            },
        ).json()
        if i != 1:
            assert phone.put(
                "dishes/" + dish["id"] + "/favorite", json={"is_favorite": True}
            ).is_success
    query = "dishes?category_id=1&favorites_only=true&is_listed=true&q=菜&limit=1&tag_ids=1&tag_ids=2"
    page = phone.get(query).json()
    assert [x["name"] for x in page["items"]] == ["菜2"]
    next_page = (
        query.replace("tag_ids=1&tag_ids=2", "tag_ids=2&tag_ids=1")
        + "&cursor="
        + page["next_cursor"]
    )
    second = phone.get(next_page).json()
    assert second["items"][0]["name"] == "菜3" and second["next_cursor"] is None
    assert web.get(next_page).status_code == 400
    assert (
        phone.get(
            next_page.replace("favorites_only=true", "favorites_only=false")
        ).status_code
        == 400
    )
    assert len(phone.get("dishes?tag_id=1").json()["items"]) == 6
    for q in (
        "tag_ids=",
        "tag_ids=0",
        "tag_ids=x",
        "tag_ids=1&tag_id=2",
        "tag_ids=1&tag_ids=1",
    ):
        assert phone.get("dishes?" + q).status_code == 422
