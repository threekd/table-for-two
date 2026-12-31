from io import BytesIO

from PIL import Image
from test_catalog import defaults


def test_organize(kitchen):
    web, _h, c = kitchen
    assert web.post("categories", json={"name": "A"}).status_code == 403
    for path in ("categories", "tags"):
        for name in ("A", "B"):
            assert c.post(path, json={"name": name}).status_code == 201
        assert c.post(path, json={"name": " ａ "}).status_code == 409
        assert c.patch(path + "/2", json={"rev": 1, "name": "C"}).json()["rev"] == 2
    order = {"items": [{"id": "2", "rev": 2}, {"id": "1", "rev": 1}]}
    assert [i["id"] for i in c.put("categories/order", json=order).json()] == ["2", "1"]
    assert c.put("categories/order", json=order).status_code == 409
    data = {
        "markdown": "# 青菜\n## 食材\n- 油 10g",
        "category_id": "1",
        "tag_ids": ["1", "2"],
    }
    assert c.post("dishes", json=data).status_code == 201
    assert c.post("dishes", json={"markdown": "# 汤"}).status_code == 201
    assert c.get("dishes?category_id=unassigned").json()["items"][0]["name"] == "汤"
    assert (
        len(
            c.get(
                "dishes?q=油&category_id=1&tag_id=2&is_listed=false&has_steps=false"
            ).json()["items"]
        )
        == 1
    )
    assert (
        c.patch("dishes/1/listing", json={"rev": 1, "is_listed": True}).json()["rev"]
        == 2
    )
    assert (
        c.patch("dishes/1/listing", json={"rev": 1, "is_listed": False}).status_code
        == 409
    )
    move = {"rev": 2, "target_id": "2", "target_rev": 3}
    assert (
        c.post("categories/1/remove", json={**move, "target_rev": 1}).status_code == 409
    )
    assert c.get("dishes/1").json()["rev"] == 2
    assert c.post("categories/1/remove", json=move).json()["affected_count"] == 1
    assert c.post("tags/1/remove", json={"rev": 1}).json()["affected_count"] == 1
    assert c.patch("tags/2", json={"rev": 2, "name": "C", "tone": 7}).status_code == 200
    assert c.get("tags").json()[0]["tone"] == 7
    item = c.get("dishes/1").json()
    assert (
        item["category"]["id"] == "2"
        and len(item["tags"]) == 1
        and item["rev"] == 4
        and item["is_listed"]
    )
    assert c.post("tags/2/remove", json={"rev": 3}).json()["affected_count"] == 1
    assert not c.get("dishes/1").json()["tags"]
    assert c.put("dishes/1", json={**defaults, **data, "rev": 5}).status_code == 422
    assert c.get("dishes/1").json()["recipe"]["body_rev"] == 1


def test_media(kitchen, tmp_path):
    w, h, c = kitchen

    def upload(data, query=""):
        return w.post(
            "media" + query,
            headers=h,
            files={"file": ("upload.jpg", data, "image/jpeg")},
        )

    assert upload(b"not an image").status_code == 415

    def picture(mode, fmt):
        out = BytesIO()
        Image.new(mode, (640, 320)).save(out, fmt)
        return out.getvalue()

    jpeg = picture("RGB", "JPEG")
    assert upload(jpeg, "?transparent=true").status_code == 422
    cover = upload(jpeg).json()
    cutout = upload(picture("RGBA", "PNG"), "?transparent=true").json()
    assert cutout["mime_type"] == "image/png"
    url = "media/" + cover["id"] + "/content"
    assert w.get(url).headers["cache-control"] == "no-store"
    assert w.get("media/" + cover["id"]).json() == cover
    assert c.get("media/" + cover["id"]).status_code == 404
    assert w.get(url + "?variant=original").content == jpeg
    assert c.get(url).status_code == 404
    data = {
        **defaults,
        "markdown": "# 豆腐\n## 做法\n1. 煎",
        "cover_id": cover["id"],
        "cutout_id": cutout["id"],
    }
    assert c.post("dishes", json=data).status_code == 404
    assert (
        w.post("dishes", headers=h, json={**data, "cutout_id": cover["id"]}).status_code
        == 422
    )
    r = w.post("dishes", headers=h, json=data)
    assert r.status_code == 201 and r.json()["cover"] == cover
    for src in (url, url + "?variant=original", f"media/{cutout['id']}/content"):
        response = w.get(src)
        assert response.headers["cache-control"] == "private, max-age=2592000"
        assert {"cookie", "authorization"} <= set(
            response.headers["vary"].lower().split(", ")
        )
    assert w.get("dishes").headers["cache-control"] == "no-store"
    assert w.get(url + "?variant=invalid").headers["cache-control"] == "no-store"
    assert c.get("dishes").json()["items"][0]["cutout"] == cutout
    for t in (tmp_path / "kitchen.media").glob("*.webp"):
        t.unlink()
    thumb = c.get(url)
    assert thumb.headers["cache-control"] == "no-store"
    assert thumb.headers["content-type"] == "image/webp"
    assert Image.open(BytesIO(thumb.content)).size == (480, 240)
    updated = c.put("dishes/1", json={**data, "rev": 1, "cover_id": None})
    assert w.get(url).headers["cache-control"] == "no-store"
    assert updated.json()["recipe"]["body_rev"] == 1
    assert c.get(url).status_code == 404
    c.headers.clear()
    assert c.get(url + "?variant=original").status_code == 401
    logout = w.delete("sessions/current", headers=h)
    assert logout.headers["clear-site-data"] == '"cache"'
    denied = w.get(f"media/{cutout['id']}/content")
    assert denied.status_code == 401 and denied.headers["cache-control"] == "no-store"


def test_web_cache_cleared_on_password_change_and_expired_session(kitchen):
    web, headers, _ = kitchen
    cookies = dict(web.cookies)
    result = web.post(
        "me/password",
        headers=headers,
        json={
            "current_password": "password-for-tests",
            "new_password": "new-password-for-tests",
        },
    )
    assert result.status_code == 204
    assert result.headers["clear-site-data"] == '"cache"'
    web.cookies.update(cookies)
    stale = web.get("dishes")
    assert stale.status_code == 401
    assert stale.headers["clear-site-data"] == '"cache"'


def test_cleanup(kitchen, tmp_path, monkeypatch):
    import time

    from app.core.settings import Settings
    from app.db.database import database
    from app.modules.media import cleanup

    _, _, phone = kitchen
    out = BytesIO()
    Image.new("RGB", (100, 100)).save(out, "WEBP")
    for _ in range(2):
        assert (
            phone.post("media", files={"file": ("a.webp", out.getvalue())}).status_code
            == 201
        )
    assert (
        phone.post("dishes", json={"markdown": "# 汤", "cover_id": "1"}).status_code
        == 201
    )
    cfg = Settings(environment="test", db_path=tmp_path / "kitchen.db")
    engine = database(cfg.db_path)
    try:
        assert cleanup.cleanup(engine, cfg, True)["records"] == 0
        monkeypatch.setattr(
            cleanup, "now", lambda: int(time.time() * 1000) + 2 * cleanup.DAY
        )
        assert cleanup.cleanup(engine, cfg)["records"] == 1
        assert phone.get("media/2/content").status_code == 200
        assert cleanup.cleanup(engine, cfg, True)["files"] == 2
        assert phone.get("media/2/content").status_code == 404
        assert phone.get("media/1/content").status_code == 200
    finally:
        engine.dispose()


def test_library_batch(kitchen):
    w, _, c = kitchen
    for name in ["豆腐", "青菜"]:
        c.post("tags", json={"name": name})
        c.post("dishes", json={"markdown": "# " + name, "tag_ids": ["1"]})
    body = {
        "items": [{"id": "1", "rev": 1}, {"id": "2", "rev": 2}],
        "change": {"action": "add", "tag_ids": ["2"]},
    }
    assert w.post("dishes/batch", json=body).status_code == 403
    assert c.post("dishes/batch", json=body).json() == {
        "affected_count": 1,
        "conflicts": ["2"],
    }
    assert len(c.get("dishes/1").json()["tags"]) == 2
    body["items"] = [{"id": "1", "rev": 2}]
    body["change"]["action"] = "remove"
    assert c.post("dishes/batch", json=body).json()["affected_count"] == 1
    assert [t["id"] for t in c.get("dishes/1").json()["tags"]] == ["1"]
    assert c.get("dishes/2").json()["rev"] == 1


def test_flavor_conversion(kitchen):
    from app.db.database import migrate

    _, _, c = kitchen
    c.post("tags", json={"name": "咸鲜"})
    body = {"markdown": "# 小炒", "flavor": " 咸鲜 ", "tag_ids": ["1"]}
    d = c.post("dishes", json=body).json()
    assert d["flavor"] is None and [t["name"] for t in d["tags"]] == ["咸鲜"]
    engine = c.app.state.engine
    with engine.begin() as db:
        db.exec_driver_sql("UPDATE dishes SET flavor='咸鲜'")
    migrate(engine)
    migrate(engine)
    d = c.get("dishes/1").json()
    assert d["rev"] == 2 and len(d["tags"]) == 1 and d["flavor"] is None


def test_tag_order_updates_snapshot_and_checks_revisions(kitchen):
    web, headers, c = kitchen
    for name in ("快手", "蔬菜", "鸡蛋"):
        assert c.post("tags", json={"name": name}).status_code == 201
    data = {"markdown": "# 炒蛋", "tag_ids": ["1", "3"], "is_listed": True}
    assert c.post("dishes", json=data).status_code == 201
    before = c.get("menu")
    body = {"items": [{"id": i, "rev": 1} for i in ("3", "1", "2")]}
    assert web.put("tags/order", json=body).status_code == 403
    for invalid in (body["items"][:2], [body["items"][0]] * 3):
        assert c.put("tags/order", json={"items": invalid}).status_code == 409
    result = web.put("tags/order", headers=headers, json=body)
    assert result.status_code == 200
    assert [t["id"] for t in result.json()] == ["3", "1", "2"]
    assert c.put("tags/order", json=body).status_code == 409
    after = c.get("menu", headers={"If-None-Match": before.headers["etag"]})
    assert after.status_code == 200
    assert [t["id"] for t in after.json()["tags"]] == ["3", "1", "2"]
    assert [t["position"] for t in after.json()["items"][0]["tags"]] == [1, 2]
    assert c.post("tags", json={"name": "新标签"}).json()["position"] == 4
    assert [t["id"] for t in c.get("tags").json()] == ["3", "1", "2", "4"]
