import json
import sqlite3
from contextlib import closing
from io import BytesIO
from zipfile import ZipFile

import pytest
from fastapi.testclient import TestClient
from PIL import Image

from app.core.settings import Settings
from app.main import create_app
from app.snapshot import backup, restore


def test_offline_copy(kitchen, tmp_path):
    admin, h, phone = kitchen
    path = admin.app.state.settings.db_path
    image = BytesIO()
    Image.new("RGB", (20, 20)).save(image, "PNG")
    media = phone.post("media", files={"file": ("demo.png", image.getvalue())}).json()
    dish = phone.post(
        "dishes", json={"markdown": "# 示例", "cover_id": media["id"]}
    ).json()
    token = admin.post("admin/invitations", headers=h).json()["token"]
    archive = BytesIO()
    backup(path, archive)
    archive.seek(0)
    target = tmp_path / "restore" / "family.sqlite3"
    target.parent.mkdir()
    restore(target, archive)
    with pytest.raises(ValueError, match="empty volume"):
        restore(target, archive)
    with closing(sqlite3.connect(target)) as db:
        assert db.execute(
            "select count(*) from sessions where revoked_at is null"
        ).fetchone() == (0,)
    test = create_app(Settings(environment="test", db_path=target))
    with TestClient(test, base_url="https://test/api/v1/") as client:
        assert (
            client.post("invitations/inspect", json={"token": token}).status_code == 410
        )
        auth = client.post(
            "sessions",
            json={
                "username": "bob",
                "password": "another-password",
                "client_kind": "mobile",
            },
        ).json()
        client.headers["Authorization"] = "Bearer " + auth["access_token"]
        assert client.get("dishes/" + dish["id"]).json() == dish
        assert (
            client.get("media/" + media["id"] + "/content?variant=original").content
            == image.getvalue()
        )
        assert client.get("media/" + media["id"] + "/content").is_success
    test.state.engine.dispose()
    assert phone.get("me").is_success
    assert admin.post("invitations/inspect", json={"token": token}).is_success
    damaged = BytesIO()
    with ZipFile(archive) as z, ZipFile(damaged, "w") as w:
        assert json.loads(z.read("manifest.json"))["counts"]["media"] == 1
        for f in z.namelist():
            w.writestr(f, b"invalid" if f.startswith("media/") else z.read(f))
    damaged.seek(0)
    other = tmp_path / "empty"
    other.mkdir()
    with pytest.raises(ValueError):
        restore(other / "family.sqlite3", damaged)
    assert not list(other.iterdir())


def test_web_mount(kitchen, tmp_path):
    public = tmp_path / "public"
    public.mkdir()
    (public / "index.html").write_text("home", encoding="utf8")
    app = create_app(
        Settings(
            environment="production",
            web_dir=public,
            db_path=kitchen[0].app.state.settings.db_path,
        )
    )
    with TestClient(app) as client:
        assert client.get("/").text == "home"
        assert client.get("/api/v1/instance").json()["initialized"]
        for path in ("/api/v1/missing", "/docs", "/openapi.json", "/family.sqlite3"):
            res = client.get(path)
            assert res.status_code == 404 and res.json()["code"] == "not_found"
    app.state.engine.dispose()
