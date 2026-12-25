"""Use an isolated candidate image and a loopback Caddy test site."""

import http.client
import json
import secrets
import sys
from unittest.mock import patch
from zipfile import ZipFile

import tft
import tft_maintenance as m
import tft_upgrade as u
from tft import checksum, docker
from tft_recipes import inventory


def build(root, bundle, version, tag):
    context = root / "build"
    context.mkdir()
    (context / "Dockerfile").write_text(f"""FROM {tft.IMAGE}
USER root
RUN sed -i 's/{tft.VERSION}/{version}/g' /srv/app/snapshot.py
USER 10001:10001
""")
    docker("build", "--network", "none", "-t", tag, str(context))
    image = docker("image", "inspect", tag, "--format", "{{.Id}}")
    tar = root / f"table-for-two-{version}-linux-amd64.tar"
    docker("image", "save", "-o", str(tar), tag)
    package = root / "candidate.zip"
    with ZipFile(bundle) as z, ZipFile(package, "w") as out:
        meta = json.loads(z.read("deploy/release.json"))
        meta.update(release=version, image_id=image)
        meta["sha256"][tar.name] = checksum(tar)
        sums = {}
        for name in tft.FILES - {"release.json", "SHA256SUMS", tft.TAR}:
            data = z.read("deploy/" + name)
            out.writestr("deploy/" + name, data)
            sums[name] = u.hashlib.sha256(data).hexdigest()
        data = json.dumps(meta).encode()
        out.writestr("deploy/release.json", data)
        sums["release.json"] = u.hashlib.sha256(data).hexdigest()
        out.write(tar, "deploy/" + tar.name)
        sums[tar.name] = checksum(tar)
        out.writestr(
            "deploy/SHA256SUMS", "".join(f"{v}  {k}\n" for k, v in sums.items())
        )
    return package


def exercise_upgrade(base, bundle, api):
    def state():
        return m.read(base / "state.json")

    def run(*args):
        with patch.object(sys, "argv", ["tft", "--base", str(base), *args]):
            tft.main()

    old = state()
    version = "0.2.0-rc." + str(100000 + secrets.randbelow(900000000))
    tag = "table-for-two:" + version
    assert not docker("image", "ls", "-q", tag)
    root = base.parent
    gates = root / "gates"
    gates.mkdir()
    site = root / "test-gate"
    site.write_text(
        tft.proxy_config(old["domain"], old["port"])
        .replace(old["domain"] + " {", ":8080 {")
        .replace("/var/lib/table-for-two-gate", "/gate")
    )
    proxy = docker(
        "run",
        "-d",
        "--rm",
        "--pull=never",
        "-v",
        str(site) + ":/etc/caddy/Caddyfile:ro",
        "-v",
        str(gates) + ":/gate:ro",
        "-p",
        "127.0.0.1::8080",
        "caddy:2-alpine",
    )
    try:
        port = int(docker("port", proxy, "8080/tcp").split(":")[-1])
        plain = http.client.HTTPConnection

        def blocked(s):
            with patch.object(
                http.client,
                "HTTPSConnection",
                side_effect=lambda *a, **kw: plain("127.0.0.1", port, timeout=10),
            ):
                original(s)

        original = u.blocked
        with (
            patch.object(u, "GATES", gates),
            patch.object(u, "blocked", blocked),
            patch.object(m, "probe", side_effect=lambda s: tft.live(s)),
        ):
            u.inspect_app(base, old)
            package = build(root, bundle, version, tag)
            args = [
                "upgrade",
                "--version",
                version,
                "--bundle",
                str(package),
                "--sha256",
                checksum(package),
                "--apply",
            ]
            populate = u.populate

            def incompatible(source, target, path):
                populate(source, target, path)
                if path is not None:
                    return
                assert target["volume"] != old["volume"]
                docker(
                    "run",
                    "--rm",
                    "--network",
                    "none",
                    "-v",
                    target["volume"] + ":/data",
                    target["image_id"],
                    "python",
                    "-c",
                    "import sqlite3; db=sqlite3.connect('/data/family.sqlite3'); db.execute(\"UPDATE alembic_version SET version_num='test_invalid'\"); db.commit()",
                )

            with patch.object(u, "populate", incompatible):
                try:
                    run(*args)
                except ValueError as exc:
                    assert "migration failed" in str(exc)
                else:
                    raise AssertionError
            assert state()["stage"] == "failed" and state()["rehearsal"]
            blocked(old)
            run("cancel", "--confirm", state()["run"])
            assert state()["volume"] == old["volume"]
            print("PASS migration failure held behind gate and cancelled")
            run(*args)
            assert state()["release"] == version
            print("PASS cold upgrade and gate")
            rows = [
                {"markdown": "# 升级后新菜\n\n## 做法\n\n1. 加水\n", "is_listed": True}
            ]
            api("dishes", rows[0])
            assert len(inventory(api)) == 3
            run("rollback")
            run("rollback", "--prepare")
            job = state()
            assert job["changes"]["tables"]["dishes"]["lost"]
            blocked(old)
            print("PASS isolated restore, retained login and post-release loss report")
            docker("stop", tft.managed(job["new"])["Id"])
            blocked(old)
            run("publish", "--confirm", job["run"])
            new = state()
            assert new["release"] == tft.VERSION and new["volume"] != old["volume"]
            run("backup")
            assert m.inventory(base, new)[-1][1]["volume"] == new["volume"]
            print("PASS confirmed rollback and scheduled backup ownership")
            run("history")
    finally:
        docker("stop", proxy)
        for name in docker(
            "volume", "ls", "--filter", "label=tft.install=" + old["install_id"], "-q"
        ).splitlines():
            labels = json.loads(
                docker("volume", "inspect", name, "--format", "{{json .Labels}}")
            )
            project = labels.get("tft.change")
            if project and name == project + "_data":
                for cid in docker(
                    "ps",
                    "-aq",
                    "--filter",
                    "volume=" + name,
                    "--filter",
                    "label=com.docker.compose.project=" + project,
                ).splitlines():
                    docker("rm", "-f", cid)
                docker("volume", "rm", name)
        if docker("image", "ls", "-q", tag):
            docker("image", "rm", tag)
