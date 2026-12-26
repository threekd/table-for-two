"""Loopback-only fixture for the isolated Android upgrade exercise."""

import asyncio
import hashlib
import shutil
import json
import os
import runpy
from pathlib import Path

import uvicorn
from fastapi.testclient import TestClient

from app.core.settings import Settings
from app.db.database import migrate
from app.main import create_app
from app.setup import provision


def main():
    root = Path(__file__).resolve().parents[2]
    work = root / ".local/u07-trial"
    work.mkdir(exist_ok=True)
    channel = work / "channel"
    channel.mkdir(exist_ok=True)
    os.environ["TFT_ANDROID_RELEASES"] = str(channel)
    src = work / "stage"
    src.mkdir(exist_ok=True)
    apk = src / "app.apk"
    with apk.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    shutil.copyfile(apk, src / "arm64-v8a.apk")
    (src / "release.json").write_text(
        json.dumps(
            {
                "version_name": "0.2.2",
                "version_code": 21,
                "release_notes": ["验证断点续传与系统安装", "保留登录状态"],
                "sha256": digest,
                "variants": {"arm64-v8a": digest},
            }
        )
    )
    if not (channel / "current.json").exists():
        runpy.run_path(str(root / "deploy/android_channel.py"))["change"](
            channel, source=src
        )
    assert hashlib.sha256((channel / "21/app.apk").read_bytes()).hexdigest() == digest
    origin = "http://127.0.0.1:18182"
    app = create_app(
        Settings(
            environment="development", db_path=work / "fixture.db", server_url=origin
        )
    )
    migrate(app.state.engine)
    code = provision(app.state.engine)
    if code:
        with TestClient(app, base_url=origin) as client:
            response = client.post(
                "/api/v1/bootstrap",
                json={
                    "username": "trial",
                    "password": "local-test-only-802",
                    "client_kind": "mobile",
                    "household_name": "测试厨房",
                    "timezone": "Asia/Shanghai",
                    "bootstrap_code": code,
                },
            )
            response.raise_for_status()
    async def measured(scope, receive, send):
        if not scope.get("path", "").endswith("/download"):
            return await app(scope, receive, send)
        interval = dict(scope["headers"]).get(b"range", b"full")
        print("request", interval, flush=True)
        sent = 0

        async def slow(message):
            nonlocal sent
            if message["type"] == "http.response.body":
                await asyncio.sleep(0.085)
                sent += len(message["body"])
                if sent and sent % (1024 * 1024) == 0:
                    print(interval, sent, flush=True)
            await send(message)

        await app(scope, receive, slow)

    uvicorn.run(measured, host="127.0.0.1", port=18182)


if __name__ == "__main__":
    main()
