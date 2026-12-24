"""Loopback-only disposable two-member fixture for the Flutter HTTP test."""

import json
import socket
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread
from time import sleep

import uvicorn
from conftest import family
from fastapi.testclient import TestClient


def run():
    with TemporaryDirectory() as tmp, family(Path(tmp)) as (web, _, phone):
        for name in ("鸡蛋", "汤", "青菜"):
            phone.post(
                "dishes", json={"markdown": "# " + name, "is_listed": True}
            ).raise_for_status()
        with TestClient(web.app, base_url=web.base_url) as second:
            token = second.post(
                "sessions",
                json={
                    "username": "alice",
                    "password": "password-for-tests",
                    "client_kind": "mobile",
                },
            ).json()["access_token"]
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            server = uvicorn.Server(
                uvicorn.Config(web.app, access_log=False, log_level="error")
            )
            thread = Thread(target=server.run, kwargs={"sockets": [sock]}, daemon=True)
            thread.start()
            while not server.started:
                if not thread.is_alive():
                    raise RuntimeError("Fixture startup failed")
                sleep(0.01)
            try:
                print(
                    json.dumps(
                        {
                            "port": sock.getsockname()[1],
                            "a": token,
                            "b": phone.headers["Authorization"].split()[1],
                        }
                    ),
                    flush=True,
                )
                sys.stdin.readline()
            finally:
                server.should_exit = True
                thread.join(timeout=5)


if __name__ == "__main__":
    run()
