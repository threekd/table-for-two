"""End-to-end installation drill on a local Docker daemon. Synthetic household only."""

import argparse
import json
import secrets
import socket
import sys
import tempfile
from pathlib import Path
from unittest.mock import patch

import tft
from tft_recipes import migrate, read_recipes


def refused(fn, text):
    try:
        fn()
    except ValueError as e:
        if text in str(e):
            return
        raise
    raise AssertionError("Expected rejection: " + text)


def drill(bundle, sha, rows, base, domain):
    project = "tft18-" + secrets.token_hex(10)
    volume = project + "_data"
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        refused(
            lambda: tft.install(base, project, domain, port, bundle, sha, True),
            "port occupied",
        )

    def install(apply=True):
        tft.install(base, project, domain, port, bundle, sha, apply)

    install(False)
    assert not base.exists()
    release = base / "releases" / tft.VERSION
    try:
        install()
        state = json.loads((base / "state.json").read_text())
        assert not tft.live(state)["initialized"]
        install()
        refused(
            lambda: tft.live({**state, "install_id": "other"}), "Unrecognized volume"
        )
        refused(lambda: tft.live({**state, "instance_key": "other"}), "Family changed")
        # Validate the combined site list without changing the existing proxy.
        old = base.parent / "Caddyfile"
        original = "other.example.org {\n    respond 200\n}\n"
        old.write_text(original)
        site = base.parent / "Caddyfile.test"
        site.write_text(old.read_text() + (release / "Caddyfile.site").read_text())
        assert old.read_text() == original
        tft.docker(
            "run",
            "--rm",
            "--pull=never",
            "--network",
            "none",
            "-v",
            str(site) + ":/etc/caddy/Caddyfile:ro",
            "caddy:2-alpine",
            "caddy",
            "validate",
            "--config",
            "/etc/caddy/Caddyfile",
        )
        print(
            "PASS first install, rerun, occupied port, identity/volume guards, Caddy validation",
            flush=True,
        )
        cid = tft.docker(
            "ps", "-q", "--filter", "label=com.docker.compose.project=" + project
        )
        code = tft.docker("exec", cid, "python", "-m", "app.setup")
        pwd = secrets.token_hex(20)
        auth = tft.api(
            port,
            "bootstrap",
            {
                "username": "admin",
                "password": pwd,
                "client_kind": "mobile",
                "household_name": "Batch 18",
                "timezone": "Asia/Shanghai",
                "bootstrap_code": code,
            },
        )
        with patch.object(sys, "argv", ["tft", "--base", str(base), "bind"]):
            tft.main()
        state = json.loads((base / "state.json").read_text())
        assert state["instance_key"] == auth["self"]["household"]["instance_key"]
        tft.api(port, "sessions/current", token=auth["access_token"], method="DELETE")
        auth = tft.api(
            port,
            "sessions",
            {"username": "admin", "password": pwd, "client_kind": "mobile"},
        )

        def api(path, body=None):
            return tft.api(port, path, body, auth["access_token"])

        assert migrate(api, rows) == (0, len(rows))
        assert not api("dishes")["items"]
        if args.recipes:
            with (
                patch.object(
                    sys,
                    "argv",
                    [
                        "tft",
                        "--base",
                        str(base),
                        "import-recipes",
                        str(args.recipes),
                        "--sha256",
                        args.digest,
                        "--apply",
                    ],
                ),
                patch.object(sys.stdin, "isatty", return_value=True),
                patch("builtins.input", return_value="admin"),
                patch.object(tft.getpass, "getpass", return_value=pwd),
            ):
                tft.main()
        else:
            assert migrate(api, rows, True) == (0, len(rows))
        assert migrate(api, rows, True) == (len(rows), 0)
        conflict = [{**rows[0], "is_listed": not rows[0]["is_listed"]}, *rows[1:]]
        refused(lambda: migrate(api, conflict, True), "no overwrite")
        assert migrate(api, rows) == (len(rows), 0)
        assert all(
            not api(p)["items"]
            for p in ("meals", "wishes", "journal", "dishes?favorites_only=true")
        )
        install()
        if args.upgrade:
            from rehearse_maintenance import synthetic_media
            from rehearse_upgrade import exercise_upgrade

            synthetic_media(port, auth["access_token"])
            exercise_upgrade(base, bundle, api)
        if args.maintenance:
            from rehearse_maintenance import exercise

            exercise(base, auth["access_token"])
        print(
            "PASS preview, exact read-back, repeat, conflict, empty family history",
            len(rows),
            flush=True,
        )
    finally:
        if (base / "state.json").exists():
            state = json.loads((base / "state.json").read_text())
            labels = json.loads(
                tft.docker("volume", "inspect", volume, "--format", "{{json .Labels}}")
            )
            if labels and labels.get("tft.install") == state["install_id"]:
                tft.docker(
                    "compose",
                    "-p",
                    project,
                    "--env-file",
                    str(release / ".env"),
                    "-f",
                    str(release / "compose.yaml"),
                    "-f",
                    str(release / "instance.json"),
                    "down",
                )
                tft.docker("volume", "rm", volume)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("bundle", type=Path)
    parser.add_argument("sha")
    parser.add_argument("--recipes", type=Path)
    parser.add_argument("--digest")
    parser.add_argument("--domain", default="table.example.com")
    parser.add_argument("--maintenance", action="store_true")
    parser.add_argument("--upgrade", action="store_true")
    args = parser.parse_args()
    if args.upgrade and args.maintenance:
        parser.error("Choose a single drill")
    if (args.maintenance or args.upgrade) and args.recipes:
        parser.error("Maintenance drill uses synthetic data only")
    if not __debug__:
        raise RuntimeError("Do not disable assertions")
    with patch.object(tft, "docker", return_value="linux/arm64"):
        refused(tft.check_host, "linux/amd64")
    rows = (
        read_recipes(args.recipes, args.digest)
        if args.recipes
        else [
            {"markdown": "# 鸡蛋\n\n## 做法\n\n1. 煮熟\n", "is_listed": True},
            {"markdown": "# 清汤\n\n## 做法\n\n1. 煮开\n", "is_listed": False},
        ]
    )
    with tempfile.TemporaryDirectory() as tmp:
        drill(args.bundle.resolve(), args.sha, rows, Path(tmp) / "install", args.domain)
