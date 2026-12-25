import json
from pathlib import Path

from app.modules.recipes.parser import parse

root = Path(__file__).resolve().parents[2]
sample = (root / "docs/design/recipe-example.md").read_text(encoding="utf8")
defaults = {
    "summary": None,
    "flavor": None,
    "cover_id": None,
    "cutout_id": None,
    "category_id": None,
    "tag_ids": [],
    "is_listed": False,
}


def test_lifecycle(kitchen):
    web, h, phone = kitchen
    draft = {"markdown": sample}
    assert web.post("dishes", json=draft).status_code == 403
    expected = json.loads(
        (root / "contracts/recipe-preview.json").read_text(encoding="utf8")
    )
    assert web.post("recipe-previews", headers=h, json=draft).json() == expected
    assert phone.get("dishes").json()["items"] == []
    created = web.post("dishes", headers=h, json=draft)
    assert created.status_code == 201, created.text
    dish = created.json()
    path = "dishes/" + dish["id"]
    assert dish["recipe"]["content"] == expected["content"]
    assert dish["main_ingredients"] == ["鸡蛋", "洋葱"]
    assert phone.get(path).json() == dish
    first = sample.replace("生抽 15ml", "生抽 12ml", 1)
    assert web.post("recipe-previews", headers=h, json={"markdown": first}).json()[
        "can_save"
    ]
    assert phone.get(path).json() == dish
    update = {**defaults, "rev": 1, "markdown": first}
    assert web.put(path, headers=h, json=update).status_code == 200
    data = phone.get(path).json()["recipe"]["content"]
    assert data["ingredient_groups"][1]["items"][2]["amount"] == "12ml"
    assert data["steps"][3]["amounts"][2]["amount"] == "15ml"
    assert not data["steps"][-1]["amounts"]
    stale = web.put(path, headers=h, json=update)
    assert stale.status_code == 409 and stale.json()["conflict"]["current_rev"] == 2
    update.update(rev=2, markdown=first.replace("生抽 15ml", "生抽 12ml"))
    assert web.put(path, headers=h, json=update).status_code == 200
    final = phone.get(path).json()
    assert final["recipe"]["content"]["steps"][3]["amounts"][2]["amount"] == "12ml"
    assert final["recipe"]["body_rev"] == 3
    assert web.post("dishes", headers=h, json=draft).status_code == 409
    assert phone.get("dishes?q=鸡蛋").json()["items"][0]["id"] == dish["id"]


def test_drafts_and_pagination(kitchen):
    web, h, phone = kitchen
    for md in [
        "",
        "缺少标题",
        "# 两个\n# 标题",
        "# 菜\n## 来源\n- [link](javascript:alert)",
    ]:
        r = web.post("dishes", headers=h, json={"markdown": md})
        assert r.status_code == 422 and r.json()["issues"][0]["line"]
    for title in ["A", "B"]:
        result = web.post("dishes", headers=h, json={"markdown": "# " + title})
        assert result.json()["recipe"] is None and not result.json()["has_steps"]
    page = phone.get("dishes?limit=1").json()
    assert page["items"][0]["name"] == "A"
    assert (
        phone.get("dishes", params={"cursor": page["next_cursor"]}).json()["items"][0][
            "name"
        ]
        == "B"
    )
    assert phone.get("dishes?cursor=bad").status_code == 400
    assert phone.get("dishes/888").status_code == 404
    phone.headers.clear()
    assert phone.get("dishes").status_code == 401


def test_examples_after_upgrade(kitchen):
    web, h, phone = kitchen
    for filename, markdown, status in [
        (
            "dish-detail",
            sample + "\n## 来源\n- [原文](https://example.org/recipe)\n",
            201,
        ),
        ("dish-pending", "# 番茄汤", 201),
        ("dish-error", "没有标题", 422),
    ]:
        response = web.post("dishes", headers=h, json={"markdown": markdown})
        assert response.status_code == status
        actual = response.json()
        if status == 201:
            assert phone.get("dishes/" + actual["id"]).json() == actual
            actual["created_at"] = actual["updated_at"] = "2026-01-01T00:00:00Z"
        else:
            actual["request_id"] = "example"
        path = root / "contracts" / f"{filename}.json"
        assert actual == json.loads(path.read_text(encoding="utf8"))


def test_markdown():
    result = parse(
        sample
        + "\n## 参考资料\n- [原文](https://example.org/a)\n- [视频](https://www.bilibili.com/video/BV1vE411h7VP)\n## 自己的注释\n保留"
    )
    assert result.can_save
    assert result.content.sources[1].external_id == "BV1vE411h7VP"
    assert result.content.extra_sections[0].markdown == "保留"
    assert result.content.ingredient_groups[1].items[0].amount.startswith("15+15ml")
    assert (
        len(result.content.preparation) == 3
        and len(result.content.steps) == 6
        and len(result.content.tips) == 4
    )


def test_editor_source_positions(kitchen):
    web, h, _ = kitchen
    draft = {
        "markdown": "# 汤\n## 食材\n### 主料\n- 水 1L\n### 调料\n- 盐\n## 做法\n1. **烧开** 加水\n\n   等待\n2. 加盐\n## 参考资料\n- [来源](https://example.org/)"
    }
    plain = web.post("recipe-previews", headers=h, json=draft).json()
    mapped = web.post(
        "recipe-previews", headers=h, json={**draft, "include_lines": True}
    ).json()
    lines = mapped.pop("lines")
    assert mapped == plain
    assert lines["title"] == 1 and lines["group-1"] == 5 and lines["item-1-0"] == 6
    assert lines["steps-0"] == 8 and lines["steps-1"] == 11 and lines["sources-0"] == 13
