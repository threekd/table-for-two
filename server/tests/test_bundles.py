import io
import json
import zipfile

from PIL import Image
from test_exchange import decide, upload


def test_bundle(kitchen):
    web, h, c = kitchen

    def send(body, meta, choice=None, name=None):
        return web.post(
            "dish-imports/" + ("commit" if choice else "preview"),
            headers=h,
            files={"file": ("recipe.md", body)},
            data={
                "package": json.dumps(meta),
                **({"confirmed_name": name} if name else {}),
                **({"decision": json.dumps(choice)} if choice else {}),
            },
        )

    def pack(i):
        r = c.post("dish-exports", json={"dish_ids": [i], "format": "package"})
        assert r.status_code == 200, r.text
        z = zipfile.ZipFile(io.BytesIO(r.content))
        root = json.loads(z.read("manifest.json"))["dishes"][0] + "/"
        return (
            z.read(root + "recipe.md"),
            json.loads(z.read(root + "dish.json")),
            z.read(root + "cutout.png"),
        )

    out = io.BytesIO()
    image = Image.new("RGBA", (32, 32))
    image.putpixel((14, 15), (100, 100, 100, 255))
    image.save(out, "PNG")

    def photo(client=c):
        return client.post(
            "media?transparent=true",
            headers=h if client is web else {},
            files={"file": ("food.png", out.getvalue())},
        ).json()["id"]

    tag = c.post("tags", json={"name": "鲜", "tone": 5}).json()["id"]
    category = c.post("categories", json={"name": "荤菜"}).json()["id"]
    text = "# 鸡翅\n## 做法\n1. 煎\n## 历史记录\n保留正文"
    dish = c.post(
        "dishes",
        json={
            "markdown": text,
            "summary": "趁热吃",
            "cutout_id": photo(),
            "is_listed": True,
            "tag_ids": [tag],
            "category_id": category,
        },
    ).json()
    raw, data, png = pack(dish["id"])
    assert png == out.getvalue() and raw == text.encode()
    assert data["tags"] == [{"name": "鲜", "tone": 5}]
    assert "id" not in data and "is_favorite" not in data
    assert send(raw, {**data, "cover": "../x.jpg"}).status_code == 422
    data["tags"].append({"name": "新标签", "tone": 4})
    data["category"] = "新分类"
    preview = send(raw, data, name="煎鸡翅").json()
    choice = decide(preview)
    choice.update(as_copy=True, options={"cutout_id": dish["cutout"]["id"]})
    assert send(raw, data, choice).status_code == 404
    choice["options"]["cutout_id"] = photo(web)
    assert send(raw, {**data, "summary": "变动"}, choice).status_code == 409
    result = send(raw, data, choice)
    assert result.status_code == 201, result.text
    new = result.json()["dish"]
    assert not new["is_listed"] and new["summary"] == "趁热吃"
    assert new["category"]["name"] == "新分类" and len(new["tags"]) == 2
    copy, meta, photo_data = pack(new["id"])
    assert copy == text.replace("# 鸡翅", "# 煎鸡翅").encode()
    assert photo_data == png and {"name": "新标签", "tone": 4} in meta["tags"]
    update = {
        **meta,
        "summary": "改动",
        "category": None,
        "tags": [{"name": "追加", "tone": 3}],
    }
    body = copy + b"\n"
    result = send(body, update, decide(send(body, update).json())).json()["dish"]
    assert (
        result["summary"] == "趁热吃"
        and result["cutout"] == new["cutout"]
        and len(result["tags"]) == 2
    )
    body += b"\n"
    choice = decide(send(body, update).json())
    choice["options"] = {"fields": ["summary", "category", "tags"]}
    result = send(body, update, choice).json()["dish"]
    assert (
        result["summary"] == "改动"
        and result["category"] is None
        and len(result["tags"]) == 3
    )


def test_copy_legacy_permalink(kitchen):
    source = "---\npermalink: /food\n---\n# 鸡蛋\n## 做法\n1. 炒".encode()
    assert (
        upload(
            kitchen, source, decision=decide(upload(kitchen, source).json())
        ).status_code
        == 201
    )
    newer = source + b"\n"
    d = decide(upload(kitchen, newer, rename="煎蛋").json())
    assert d["action"] == "update"
    d.update(as_copy=True, action="create", matched_ids=[], rev=None, target_id=None)
    assert upload(kitchen, newer, decision=d).status_code == 201
    assert len(upload(kitchen, source).json()["matches"]) == 1
