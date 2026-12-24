import json
from pathlib import Path

from fastapi.testclient import TestClient

from app.core.settings import Settings
from app.db.database import migrate
from app.main import create_app

contracts = Path(__file__).resolve().parents[2] / "contracts"
app = create_app(Settings(environment="test"))
client = TestClient(app)


def test_discovery(tmp_path):
    test_app = create_app(Settings(environment="test", db_path=tmp_path / "empty.db"))
    migrate(test_app.state.engine)
    client = TestClient(test_app)
    result = client.get("/api/v1/instance")
    assert result.status_code == 200
    assert result.json() == json.loads((contracts / "instance.json").read_text())
    assert result.headers["cache-control"] == "no-store"
    assert (
        result.headers["x-request-id"]
        != client.get("/api/v1/instance").headers["x-request-id"]
    )


def test_errors():
    for response, status in [
        (client.get("/api/v1/missing"), 404),
        (client.post("/api/v1/instance"), 405),
    ]:
        assert response.status_code == status
        assert response.json()["request_id"] == response.headers["x-request-id"]
        assert response.json()["issues"] == []
    assert client.get("/docs").status_code == 404


def test_snapshot():
    assert app.openapi() == json.loads(
        (contracts / "openapi.json").read_text(encoding="utf-8")
    )


def test_internal_error_does_not_expose_details():
    failing_app = create_app(Settings(environment="test"))

    @failing_app.get("/broken")
    def broken():
        raise RuntimeError("private details")

    response = TestClient(failing_app).get("/broken")
    assert response.status_code == 500
    assert response.json()["code"] == "internal_error"
    assert response.json()["request_id"] == response.headers["x-request-id"]
    assert "private details" not in response.text
