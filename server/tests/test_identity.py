from concurrent.futures import ThreadPoolExecutor

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select, update

from app.core.settings import Settings
from app.db.database import migrate, transaction
from app.db.schema_001 import grants, sessions, users
from app.main import create_app
from app.setup import provision

origin = "https://table.test"
api = origin + "/api/v1/"
creds = {"username": "Neo", "password": "example-only-pass", "client_kind": "mobile"}


@pytest.fixture()
def family(tmp_path):
    app = create_app(
        Settings(environment="test", db_path=tmp_path / "test.db", server_url=origin)
    )
    engine = app.state.engine
    migrate(engine)
    code = provision(engine)
    assert provision(engine) is None
    migrate(engine)
    with TestClient(app, base_url=api) as client:
        yield (
            client,
            dict(
                **creds,
                bootstrap_code=code,
                household_name="两个人的小厨房",
                timezone="Asia/Shanghai",
            ),
        )
    engine.dispose()


def auth(response):
    assert response.status_code == 201, response.text
    return {"Authorization": "Bearer " + response.json()["access_token"]}


def test_race(family):
    client, data = family

    def race(path, body):
        with ThreadPoolExecutor(max_workers=2) as pool:
            return sorted(
                pool.map(lambda _: client.post(path, json=body), range(2)),
                key=lambda r: r.status_code,
            )

    win, lose = race("bootstrap", data)
    headers = auth(win)
    assert lose.status_code == 409
    assert (
        client.get("instance").json()["instance_key"]
        == win.json()["self"]["household"]["instance_key"]
    )
    invitation = client.post("admin/invitations", headers=headers).json()
    token = invitation["token"]
    assert (
        client.post("invitations/inspect", json={"token": token}).json()[
            "household_name"
        ]
        == data["household_name"]
    )
    assert (
        client.post(
            "invitations/redeem", json=dict(creds, token=token, username="ＮＥＯ")
        ).status_code
        == 409
    )
    win, lose = race("invitations/redeem", dict(creds, token=token, username="peach"))
    member = auth(win)
    assert lose.status_code == 410
    assert client.post("admin/invitations", headers=member).status_code == 403
    assert client.get("me", headers=member).json()["member"]["nickname"] == "peach"
    assert client.delete("sessions/current", headers=member).status_code == 204
    assert client.get("me", headers=member).status_code == 401
    assert client.get("me", headers=headers).status_code == 200
    with transaction(client.app.state.engine) as db:
        assert db.scalar(select(func.count()).select_from(users)) == 2
        assert db.scalar(select(func.count()).select_from(sessions)) == 2
        assert db.scalar(select(users.c.password_hash)).startswith("$argon2id$")
        assert token not in db.scalars(select(grants.c.token_digest)).all()


def test_cookie(family):
    client, data = family
    body = dict(data, client_kind="web")
    assert client.post("bootstrap", json=body).status_code == 403
    result = client.post("bootstrap", json=body, headers={"Origin": origin})
    assert result.status_code == 201, result.text
    assert result.json()["access_token"] is None
    assert all(
        x in result.headers["set-cookie"].lower()
        for x in ("httponly", "secure", "samesite=lax")
    )
    me = client.get("me").json()
    assert me == result.json()["self"]
    assert (
        client.post("admin/invitations", headers={"Origin": origin}).status_code == 403
    )
    assert client.get("me", headers={"Authorization": "Bearer abc"}).status_code == 400
    headers = {"Origin": origin, "X-CSRF-Token": me["csrf_token"]}
    assert client.post("admin/invitations", headers=headers).status_code == 201
    assert client.delete("sessions/current", headers=headers).status_code == 204
    assert client.get("me").status_code == 401
    assert (
        client.post(
            "sessions", json=dict(creds, client_kind="web"), headers={"Origin": origin}
        ).status_code
        == 201
    )


def test_expiry_and_rotation(family):
    client, data = family
    code = provision(client.app.state.engine, True)
    assert client.post("bootstrap", json=data).status_code == 410
    data["bootstrap_code"] = code
    for invalid in [
        {"password": "short"},
        {"is_admin": True},
        {"timezone": "invalid/invalid"},
    ]:
        response = client.post("bootstrap", json=dict(data, **invalid))
        assert response.status_code == 422 and code not in response.text
    admin = auth(client.post("bootstrap", json=data))
    assert provision(client.app.state.engine, True) is None
    token = client.post("admin/invitations", headers=admin).json()["token"]
    with transaction(client.app.state.engine, write=True) as db:
        db.execute(update(grants).values(expires_at=1))
        db.execute(update(sessions).values(expires_at=1))
    assert client.get("me", headers=admin).status_code == 401
    assert client.post("invitations/inspect", json={"token": token}).status_code == 410
    assert (
        client.post(
            "invitations/redeem", json=dict(creds, token=token, username="b")
        ).status_code
        == 410
    )
    assert client.post("sessions", json=dict(creds, password="bad")).status_code == 401
    assert client.post("sessions", json=creds).status_code == 201
