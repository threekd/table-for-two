"""Two isolated debug clients using loopback ADB forwards. Never opens the daily DB."""

import argparse
import json
import socket
import subprocess
from contextlib import ExitStack
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Barrier, BrokenBarrierError, Event, Thread
from time import monotonic

from conftest import family
from fastapi.testclient import TestClient

PACKAGE = "dev.tablefortwo.table_for_two.pair16"
API = "tcp:18616"
CONTROL = "tcp:18617"


def adb(serial, *args):
    return subprocess.check_output(["adb", "-s", serial, *args], text=True, timeout=30)


def log(*args):
    print(round(monotonic(), 1), *args, flush=True)


def handler(client, serial, role, barriers, passed, failed):
    class Bridge(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def reply(self, code, body, mime="text/plain"):
            self.send_response(code)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if self.path.startswith("/api/v1/"):
                return self.forward()
            step = self.path[1:]
            log(role, step)
            try:
                if step in barriers:
                    barriers[step].wait(55)
                elif step == "cut" and role == "alice":
                    adb(serial, "reverse", "--remove", API)
                elif step == "restore" and role == "alice":
                    assert self.server.creations in (0, 2)
                    log("server creations before retry", self.server.creations)
                    adb(serial, "reverse", "--no-rebind", API, self.server.address)
                elif step == "lose" and role == "alice":
                    self.server.drop = True
                elif step == "pass":
                    passed.set()
                elif step != "role":
                    failed.set()
                self.reply(200, role.encode())
            except (
                BrokenBarrierError,
                OSError,
                subprocess.SubprocessError,
                AssertionError,
            ):
                failed.set()
                self.reply(500, b"failed")

        def forward(self):
            if not self.path.startswith("/api/v1/"):
                self.reply(404, b"")
                return
            route = self.path.split("?")[0]
            headers = {
                k: self.headers[k]
                for k in ("Authorization", "Content-Type", "Idempotency-Key")
                if k in self.headers
            }
            data = self.rfile.read(int(self.headers.get("Content-Length", "0")))
            response = client.request(
                self.command,
                self.path.removeprefix("/api/v1/"),
                headers=headers,
                content=data,
            )
            if response.status_code >= 400:
                log(role, self.command, route, response.status_code)
            if route == "/api/v1/meals" and self.command == "POST":
                replay = response.headers.get("Idempotent-Replay") == "true"
                if response.status_code == 201 and not replay:
                    self.server.creations += 1
                log(role, "create", response.status_code, "replay", replay)
                if self.server.drop and response.status_code == 201:
                    self.server.drop = False
                    adb(serial, "reverse", "--remove", API)
                    self.connection.shutdown(socket.SHUT_RDWR)
                    return
            if route.startswith("/api/v1/meals/") and response.status_code < 400:
                log(role, self.command, route, response.status_code)
            self.reply(
                response.status_code,
                response.content,
                response.headers.get("content-type", "application/json"),
            )

        do_POST = do_PATCH = do_DELETE = do_PUT = forward

    return Bridge


def run(devices):
    barriers = {k: Barrier(2) for k in ("ready", "dinner", "soup", "verified")}
    passed = [Event(), Event()]
    failed = Event()
    with (
        TemporaryDirectory() as tmp,
        family(Path(tmp)) as (web, _, phone),
        ExitStack() as stack,
    ):
        for name in ("鸡蛋", "汤", "青菜"):
            phone.post(
                "dishes", json={"markdown": "# " + name, "is_listed": True}
            ).raise_for_status()
        for i, serial in enumerate(devices):
            role = ("alice", "bob")[i]
            client = stack.enter_context(TestClient(web.app, base_url=web.base_url))
            server = stack.enter_context(
                ThreadingHTTPServer(
                    ("127.0.0.1", 0),
                    handler(client, serial, role, barriers, passed[i], failed),
                )
            )
            server.address = f"tcp:{server.server_port}"
            server.drop = False
            server.creations = 0
            Thread(target=server.serve_forever, daemon=True).start()
            stack.callback(server.shutdown)
            for port in (CONTROL, API):
                adb(serial, "reverse", "--no-rebind", port, server.address)
                stack.callback(
                    subprocess.run,
                    ["adb", "-s", serial, "reverse", "--remove", port],
                    check=False,
                )
        for serial in devices:
            adb(serial, "shell", "am", "force-stop", PACKAGE)
            adb(
                serial,
                "shell",
                "am",
                "start",
                "-n",
                PACKAGE + "/dev.tablefortwo.table_for_two.MainActivity",
            )
        for event in passed:
            deadline = monotonic() + 95
            while (
                not event.wait(0.25) and not failed.is_set() and monotonic() < deadline
            ):
                pass
            if failed.is_set() or not event.is_set():
                raise RuntimeError("Device check incomplete")
        meals = phone.get("meals").json()["items"]
        assert len(meals) == 2 and sorted(m["item_count"] for m in meals) == [1, 2]
        log("PAIR PASSED", json.dumps([m["item_count"] for m in meals]))
        input("Press Enter to end the isolated session.\n")


if __name__ == "__main__":
    args = argparse.ArgumentParser()
    args.add_argument("devices", nargs=2)
    run(args.parse_args().devices)
