from test_catalog import defaults
from test_completion import OPEN, actual, create


def test_simple_meal(kitchen):
    web, h, phone = kitchen
    data = {**defaults, "is_listed": True, "markdown": "# 米饭", "is_simple": True}
    dish = web.post("dishes", headers=h, json=data).json()
    assert dish["recipe"] is None and dish["is_simple"]
    assert (
        phone.post("dishes", json={**data, "markdown": "# 汤\n## 做法"}).status_code
        == 422
    )
    assert (
        phone.put("dishes/1", json={**data, "rev": 1, "is_simple": False}).status_code
        == 409
    )
    assert phone.put("dishes/1", json={**data, "rev": 1, "summary": "香米"}).is_success
    assert phone.post(
        "dishes", json={"markdown": "# 青菜", "is_listed": True}
    ).is_success
    assert phone.put("dishes/1/favorite", json={"is_favorite": True}).is_success
    rice = next(i for i in phone.get("menu").json()["items"] if i["id"] == "1")
    assert rice["is_favorite"] and rice["is_simple"]
    assert [i["name"] for i in phone.get("dishes?has_steps=false").json()["items"]] == [
        "青菜"
    ]
    meal = create(phone, [{"dish_id": "1", "note": "两碗"}, {"dish_id": "2"}])
    assert meal["recipe_names"] == ["青菜"] and meal["item_count"] == 2
    assert meal["items"][0]["note"] == "两碗" and meal["items"][0]["is_simple"]
    assert phone.post(OPEN, json=actual(1, 2)).is_success
    assert "米饭" in [
        d["name"] for d in phone.get("journal").json()["items"][0]["dishes"]
    ]
    assert create(phone, [{"dish_id": "1"}])["recipe_count"] == 0


def test_footprints_count_meals_but_rank_only_regular_dishes(kitchen):
    _, _, phone = kitchen
    for name, simple in [("米饭", True), ("青菜", False)]:
        assert phone.post(
            "dishes",
            json={"markdown": f"# {name}", "is_listed": True, "is_simple": simple},
        ).is_success

    rice = {"dish_id": "1"}
    day = create(phone, [rice])["meal_date"]
    assert phone.post(OPEN, json=actual(1)).is_success
    stats = phone.get("journal/stats/summary").json()
    assert stats["ranking"] == []
    assert stats["total"] == 1 and stats["days"] == {day: 1}

    mixed = create(phone, [rice, {"dish_id": "2"}])
    assert phone.post(f"meals/{mixed['id']}/complete", json=actual(1, 2)).is_success
    for period in ("all", "year", "month"):
        stats = phone.get(f"journal/stats/summary?period={period}").json()
        assert stats["total"] == 2 and stats["days"] == {day: 2}
        assert stats["ranking"] == [{"id": "2", "name": "青菜", "count": 1}]
