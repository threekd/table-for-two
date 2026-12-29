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
