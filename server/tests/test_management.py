import runpy
import sys
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO

import pytest
from fastapi.testclient import TestClient
from PIL import Image

from app import reset_admin
from app.db.database import transaction
from app.db.schema_001 import grants


def test_settings(kitchen):
    c, h, p = kitchen
    for path in ["household", "members", "invitations"]:
        assert p.get("admin/" + path).status_code == 403
    assert p.post("admin/members/2/password-resets").status_code == 403
    assert c.post("admin/members/1/password-resets", headers=h).status_code == 403
    assert c.patch("me", json={"rev": 1, "nickname": "A"}).status_code == 403
    assert (
        c.patch("me", headers=h, json={"rev": 1, "is_admin": False}).status_code == 422
    )
    pic = BytesIO()
    Image.new("RGB", (5, 5)).save(pic, "PNG")
    i = p.post("media", files={"file": ("a.png", pic.getvalue())}).json()["id"]
    assert c.patch("me", headers=h, json={"rev": 1, "avatar_id": i}).status_code == 404
    user = p.patch("me", json={"rev": 1, "avatar_id": i, "nickname": "桃子"}).json()[
        "member"
    ]
    assert (
        user["nickname"] == "桃子"
        and user["avatar"]["id"] == i
        and user["username"] == "bob"
    )
    assert p.patch("me", json={"rev": 1, "nickname": "B"}).status_code == 409
    avatar = c.get(f"media/{i}/content")
    assert avatar.is_success and avatar.headers["cache-control"] == "no-store"
    assert (
        p.patch("me", json={"rev": 2, "avatar_id": None}).json()["member"]["avatar"]
        is None
    )
    assert c.get(f"media/{i}/content").status_code == 404
    url = "admin/household"
    assert (
        c.patch(url, headers=h, json={"rev": 1, "timezone": "Invalid/Zone"}).status_code
        == 422
    )
    assert c.patch(
        url, headers=h, json={"rev": 1, "name": "新家", "timezone": "UTC"}
    ).is_success
    assert c.patch(url, headers=h, json={"rev": 1, "name": "旧家"}).status_code == 409
    assert p.get("me").json()["household"] == c.get(url).json()
    first = c.get("admin/members?limit=1").json()
    assert first["items"][0]["is_admin"]
    assert c.get("admin/members", params={"cursor": first["next_cursor"]}).json()[
        "items"
    ] == [p.get("me").json()["member"]]
    assert (
        c.get("admin/invitations", params={"cursor": first["next_cursor"]}).status_code
        == 400
    )


def test_directory_and_replace(kitchen):
    c, h, p = kitchen
    assert p.get("about").json()["release"]
    page = p.get("household/members?limit=1").json()
    assert page["total"] == 2
    assert set(page["items"][0]) == {"id", "nickname", "avatar_id","avatar_preset"}
    assert (
        p.get("household/members", params={"cursor": page["next_cursor"]}).json()[
            "items"
        ][0]["nickname"]
        == "bob"
    )
    url = "admin/invitations"
    first = c.post(url, headers=h).json()["grant"]["id"]
    opts = {"expected_active": [first], "replace_active": True}
    assert p.post(url, json=opts).status_code == 403
    second = c.post(url, headers=h, json={**opts, "replace_active": False}).json()[
        "grant"
    ]["id"]
    assert c.post(url, headers=h, json=opts).status_code == 409
    assert [g["status"] for g in c.get(url).json()["items"]][:2] == ["active", "active"]
    assert len(c.get(url, params={"active_only": True}).json()["items"]) == 2
    opts["expected_active"].append(second)
    assert c.post(url, headers=h, json=opts).status_code == 201
    assert [g["status"] for g in c.get(url).json()["items"]][:4] == [
        "active",
        "revoked",
        "revoked",
        "used",
    ]


def test_invites(kitchen):
    c, h, p = kitchen
    url = "admin/invitations"
    issued = c.post(url, headers=h).json()
    page = c.get(url + "?limit=1").json()
    assert page["items"] == [issued["grant"]]
    used = c.get(url, params={"cursor": page["next_cursor"]}).json()["items"][0]
    assert used["status"] == "used"
    assert c.delete(url + "/" + used["id"], headers=h).status_code == 409
    path = url + "/" + issued["grant"]["id"]
    assert p.delete(path).status_code == 403
    for _ in range(2):
        assert c.delete(path, headers=h).status_code == 204
    assert (
        p.post("invitations/inspect", json={"token": issued["token"]}).status_code
        == 410
    )
    assert c.get(url).json()["items"][0]["status"] == "revoked"


def test_reset(kitchen):
    c, h, p = kitchen

    def link():
        return c.post("admin/members/2/password-resets", headers=h).json()["token"]

    url = "password-resets/consume"

    def body(token):
        return {"token": token, "new_password": "brand-new-secret"}

    a, b = link(), link()
    with TestClient(c.app, base_url="https://kitchen.test/api/v1/") as client:
        auth = {"client_kind": "web", "username": "bob", "password": "another-password"}
        assert client.post("sessions", headers=h, json=auth).is_success
        assert (
            p.post(url, json={"token": a, "new_password": "short"}).status_code == 422
        )
        with ThreadPoolExecutor(2) as pool:
            assert sorted(
                pool.map(lambda _: p.post(url, json=body(a)).status_code, range(2))
            ) == [204, 410]
        assert p.post(url, json=body(b)).status_code == 410
        assert p.get("me").status_code == client.get("me").status_code == 401
        assert client.post("sessions", headers=h, json=auth).status_code == 401
        assert client.post(
            "sessions", headers=h, json={**auth, "password": body(a)["new_password"]}
        ).is_success
        assert c.get("me").is_success


def test_change_and_expiry(kitchen):
    c, h, p = kitchen

    def link():
        return c.post("admin/members/2/password-resets", headers=h).json()["token"]

    a = link()
    with transaction(c.app.state.engine, write=True) as db:
        db.execute(grants.update().where(grants.c.kind == "reset").values(expires_at=1))

    def consume(token):
        return p.post(
            "password-resets/consume",
            json={"token": token, "new_password": "brand-new-secret"},
        )

    assert consume(a).status_code == 410
    a = link()
    body = {"current_password": "bad", "new_password": "new-password-bob"}
    assert p.post("me/password", json=body).status_code == 422
    body["current_password"] = "another-password"
    assert p.post("me/password", json=body).status_code == 204
    assert p.get("me").status_code == 401
    assert consume(a).status_code == 410
    assert c.get("me").is_success


def test_terminal(kitchen, monkeypatch):
    c, h, p = kitchen
    password = "local-recovery-only"
    answers = iter([password, "mismatch", password, password])
    monkeypatch.setattr(reset_admin, "getpass", lambda _: next(answers))
    with pytest.raises(SystemExit):
        reset_admin.recover(c.app.state.engine)
    assert c.get("me").is_success
    monkeypatch.setenv("TFT_DB_PATH", str(c.app.state.settings.db_path))
    monkeypatch.setattr("getpass.getpass", lambda _: next(answers))
    monkeypatch.delitem(sys.modules, "app.reset_admin")
    runpy.run_module("app.reset_admin", run_name="__main__")
    assert c.get("me").status_code == 401
    assert p.get("me").is_success
    assert c.post(
        "sessions",
        headers=h,
        json={"client_kind": "web", "username": "alice", "password": password},
    ).is_success


def test_preset(kitchen):
    web, _, phone = kitchen
    patch = {"rev": 1, "avatar_preset": "rice-shy"}
    assert phone.patch("me", json=patch).is_success
    assert phone.patch("me", json=patch).status_code == 409
    assert (
        phone.patch("me", json={"rev": 2, "avatar_preset": "unknown"}).status_code
        == 422
    )
    saved = phone.patch("me", json={"rev": 2, "nickname": "A", "avatar_id": None})
    assert saved.json()["member"]["avatar_preset"] == "rice-shy"
    assert (
        web.get("household/members").json()["items"][-1]["avatar_preset"] == "rice-shy"
    )
    assert phone.patch("me", json={"rev": 3, "avatar_preset": None}).is_success
    assert phone.get("me").json()["member"]["avatar_preset"] is None
