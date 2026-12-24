from contextlib import contextmanager

import pytest
from fastapi.testclient import TestClient

from app.core.settings import Settings
from app.db.database import migrate
from app.main import create_app
from app.setup import provision


@contextmanager
def family(tmp_path, revision="head"):
    app = create_app(
        Settings(
            environment="test",
            db_path=tmp_path / "kitchen.db",
            server_url="https://kitchen.test",
        )
    )
    engine = app.state.engine
    migrate(engine, "001")
    with TestClient(app, base_url="https://kitchen.test/api/v1/") as c:
        body = {
            "username": "alice",
            "password": "password-for-tests",
            "client_kind": "web",
            "household_name": "小厨房",
            "timezone": "Asia/Shanghai",
            "bootstrap_code": provision(engine),
        }
        origin = {"origin": "https://kitchen.test"}
        auth = c.post("bootstrap", json=body, headers=origin).json()
        headers = {**origin, "x-csrf-token": auth["self"]["csrf_token"]}
        token = c.post("admin/invitations", headers=headers).json()["token"]
        with TestClient(app, base_url=c.base_url) as phone:
            session = phone.post(
                "invitations/redeem",
                json={
                    "token": token,
                    "username": "bob",
                    "password": "another-password",
                    "client_kind": "mobile",
                },
            ).json()
            phone.headers["Authorization"] = "Bearer " + session["access_token"]
            # Upgrade a batch 02 family with two active sessions.
            migrate(engine, revision)
            yield c, headers, phone
    engine.dispose()


@pytest.fixture()
def kitchen(tmp_path):
    with family(tmp_path) as clients:
        yield clients
