def test_menu_scope_and_order(kitchen, monkeypatch):
    w, _, p = kitchen
    for name in ("甲", "乙"):
        assert p.post("categories", json={"name": name}).is_success
    for i, name in enumerate(("Z", "A", "B", "D", "C", "F")):
        assert p.post(
            "dishes",
            json={
                "markdown": "# " + name,
                "category_id": ("1", "1", "1", "2", "2", None)[i],
                "is_listed": i != 2,
            },
        ).is_success
    url = "menu/order"
    snap = p.get("menu")
    assert [i["name"] for i in snap.json()["items"]] == list("ZADCF")
    headers = {"If-None-Match": snap.headers["etag"]}
    assert p.get("menu", headers=headers).status_code == 304
    assert w.get("menu", headers=headers).status_code == 200
    assert p.put("dishes/3/favorite", json={"is_favorite": True}).is_success
    assert p.get("menu", headers=headers).json()["has_favorites"]
    assert not w.get("menu").json()["has_favorites"]
    a, b, c = p.get(url).json()["groups"]
    assert c["ids"] == ["6"]
    for invalid in (["1", "1", "2"], ["2", "1"], ["1", "2", "4"]):
        assert p.put(url, json={"groups": [{**a, "ids": invalid}]}).status_code == 422
    a["ids"].reverse()
    b["ids"].reverse()
    assert p.put(url, json={"groups": [a]}).is_success
    assert p.put(url, json={"groups": [b, a]}).status_code == 409
    assert p.get(url).json()["groups"][1]["ids"] == ["4", "5"]
    assert p.put(url, json={"groups": [b]}).is_success
    items = p.get("menu?include_unlisted=true").json()["items"]
    assert [x["id"] for x in items] == list("321546")
    assert all(x["rev"] == 1 for x in items)
    assert [x["name"] for x in p.get("dishes").json()["items"]] == list("ABCDFZ")
    assert p.post(
        "categories/1/remove", json={"rev": 1, "target_id": "2", "target_rev": 1}
    ).is_success
    after = p.get(url).json()["groups"]
    assert after[0]["ids"] == list("54321")
    assert (
        p.post(
            "dishes/batch",
            json={
                "items": [{"id": "3", "rev": 2}],
                "change": {"action": "category", "category_id": None},
            },
        ).json()["affected_count"]
        == 1
    )
    assert [g["ids"] for g in p.get(url).json()["groups"]] == [list("5421"), list("63")]
    assert [
        i["menu_position"] for i in p.get("menu?include_unlisted=true").json()["items"]
    ] == [1, 2, 3, 4, 1, 2]
    monkeypatch.setenv("TFT_MENU_ENABLED", "0")
    assert p.get("menu").status_code == 404
    assert "menu_snapshot" not in p.get("instance").json()["features"]


def test_complete_menu_vs_old_cursors(kitchen):
    _, _, p = kitchen
    for name in ("C", "B", "A", "D"):
        p.post(
            "dishes", json={"markdown": "# " + name, "is_listed": True}
        ).raise_for_status()
    one = p.get("dishes?limit=2").json()
    group = p.get("menu/order").json()["groups"][0]
    group["ids"].reverse()
    p.put("menu/order", json={"groups": [group]}).raise_for_status()
    two = p.get("dishes", params={"limit": 2, "cursor": one["next_cursor"]}).json()
    assert [i["name"] for i in one["items"] + two["items"]] == list("ABCD")
    assert [i["name"] for i in p.get("menu").json()["items"]] == list("DABC")
