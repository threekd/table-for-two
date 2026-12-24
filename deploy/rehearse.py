"""Local-only upgrade, restore and rollback drill. Run with the server dev environment."""

import io
import json
import secrets
import sqlite3
import subprocess
import time
import uuid
from contextlib import closing, contextmanager
from pathlib import Path
from zipfile import ZipFile

import httpx2 as httpx

ROOT = Path(__file__).resolve().parents[1]
OLD = "table-for-two:0.1.0-rc.1"
NEW = "table-for-two:0.2.0-rc.1"
PREFIX = "tft17-" + uuid.uuid4().hex
OUT = ROOT / ".local/rehearsals" / PREFIX
PASSWORD = secrets.token_hex(20)
GUEST = secrets.token_hex(20)
PHOTO = (
    ROOT / "mobile/android/app/src/main/res/mipmap-hdpi/ic_launcher.png"
).read_bytes()
RECIPE = (ROOT / "docs/design/recipe-example.md").read_text(encoding="utf8")
SOURCE = "# 清汤\n\n## 食材\n\n- 水 200ml\n\n## 步骤\n\n1. 煮开\n".encode()


def docker(*args, data=None, reject=None):
    result = subprocess.run(
        ["docker", *args], check=False, input=data, capture_output=True, timeout=100
    )
    if reject:
        assert result.returncode and reject.encode() in result.stderr, result.stderr[
            -350:
        ]
    elif result.returncode:
        raise RuntimeError(result.stderr[-450:])
    return result.stdout


def options(volume):
    return [
        "--pull=never",
        "--rm",
        "-v",
        PREFIX + "-" + volume + ":/data",
        "-e",
        "TFT_ENVIRONMENT=production",
        "-e",
        "TFT_SERVER_URL=https://drill.test",
    ]


@contextmanager
def serve(image, volume):
    cid = (
        docker("run", *options(volume), "-d", "-p", "127.0.0.1::8000", image)
        .decode()
        .strip()
    )
    try:
        port = docker("port", cid, "8000/tcp").decode().strip().split(":")[-1]
        with httpx.Client(
            base_url=f"http://127.0.0.1:{port}/api/v1/", trust_env=False, timeout=12
        ) as client:
            for _ in range(80):
                try:
                    if client.get("instance").is_success:
                        break
                except httpx.TransportError:
                    pass
                time.sleep(0.25)
            else:
                raise RuntimeError("Unhealthy drill container")
            yield client, cid
    finally:
        docker("stop", "-t", "60", cid)


def snapshot(image, volume, archive=None, reject=None):
    return docker(
        "run",
        "-i",
        *options(volume),
        image,
        "python",
        "-m",
        "app.snapshot",
        "backup" if archive is None else "restore",
        data=archive,
        reject=reject,
    )


def call(c, path, token=None, body=None, method=None, status=None, **kwargs):
    headers = kwargs.pop("headers", {})
    if token:
        headers["Authorization"] = "Bearer " + token
    r = c.request(
        method or ("POST" if body is not None or "files" in kwargs else "GET"),
        path,
        json=body,
        headers=headers,
        **kwargs,
    )
    if status:
        assert r.status_code == status, (path, r.status_code, status)
        return
    if not r.is_success:
        raise RuntimeError((path, r.status_code, r.json().get("code")))
    return (
        r.json()
        if "application/json" in r.headers.get("content-type", "")
        else r.content
    )


def login(c, user, password):
    return call(
        c,
        "sessions",
        body={"username": user, "password": password, "client_kind": "mobile"},
    )["access_token"]


def reset(c, admin):
    return call(c, "admin/members/2/password-resets", admin, {})["token"]


def seed(c, cid):
    code = docker("exec", cid, "python", "-m", "app.setup").decode().strip()
    admin = call(
        c,
        "bootstrap",
        body={
            "username": "chef",
            "password": PASSWORD,
            "client_kind": "mobile",
            "household_name": "演练",
            "timezone": "Asia/Shanghai",
            "bootstrap_code": code,
        },
    )["access_token"]
    invite = call(c, "admin/invitations", admin, {})["token"]
    guest = call(
        c,
        "invitations/redeem",
        body={
            "token": invite,
            "username": "guest",
            "password": PASSWORD,
            "client_kind": "mobile",
        },
    )["access_token"]
    call(
        c,
        "password-resets/consume",
        body={"token": reset(c, admin), "new_password": GUEST},
        status=204,
    )
    call(c, "me", guest, status=401)
    guest = login(c, "guest", GUEST)
    photo = call(c, "media", guest, files={"file": ("sample.png", PHOTO, "image/png")})[
        "id"
    ]
    call(c, "dishes", guest, {"markdown": RECIPE, "cover_id": photo, "is_listed": True})
    files = {"file": ("soup.md", SOURCE, "text/markdown")}
    info = call(c, "dish-imports/preview", guest, files=files)
    decision = {
        "content_digest": info["content_digest"],
        "parser_version": info["parser_version"],
        "action": "create",
        "confirmed_name": info["suggested_name"],
        "matched_ids": [],
        "target_id": None,
        "rev": None,
    }
    call(
        c,
        "dish-imports/commit",
        guest,
        files=files,
        data={"decision": json.dumps(decision)},
    )
    call(c, "dishes/2/listing", guest, {"rev": 1, "is_listed": True}, "PATCH")
    return admin, guest, reset(c, admin), call(c, "instance")["instance_key"]


def verify(c, guest, key):
    assert call(c, "instance")["instance_key"] == key
    assert call(c, "dishes/1", guest)["recipe"]["markdown"] == RECIPE
    assert call(c, "media/1/content?variant=original", guest) == PHOTO
    assert call(c, "media/1/content", guest)
    assert call(c, "dishes/2/imports/1/original", guest) == SOURCE
    assert (
        call(
            c, "dish-exports", guest, {"format": "markdown", "dish_ids": ["1"]}
        ).decode()
        == RECIPE
    )


def business(c, a, b):
    call(c, "dishes/1/favorite", b, {"is_favorite": True}, "PUT")
    call(c, "wishes", b, {"name": "晚餐"})
    for member in (b, a):
        call(c, "media", member, files={"file": ("sample.png", PHOTO, "image/png")})
    call(c, "wishes", b, {"name": "新菜", "image_id": "2"})
    call(c, "wishes/2/create-dish", a, {"rev": 1, "name": "新菜", "use_image": True})
    call(c, "wishes/2", b, {"rev": 2, "archived": True}, "PATCH")
    items = [{"dish_id": "1"}]

    def create():
        return call(
            c,
            "meals",
            b,
            {"kind": "dinner", "items": items},
            headers={"Idempotency-Key": str(uuid.uuid4())},
        )

    create()
    call(c, "meals/1", a, {"rev": 1, "add": [{"dish_id": "2"}]}, "PATCH")
    assert len(call(c, "meals/1", b)["items"]) == 2
    call(
        c, "meals/1/complete", a, {"rev": 2, "actual_items": items, "photo_ids": ["3"]}
    )
    call(
        c,
        "wishes/1",
        b,
        {"rev": 1, "state": "fulfilled", "fulfilled_item_id": "1"},
        "PATCH",
    )
    call(c, "wishes/1", a, {"rev": 2, "archived": True}, "PATCH")
    create()
    call(c, "meals/2/abandon", b, {"rev": 1})


def check_business(c, a, b):
    assert (
        call(c, "dishes/1", b)["is_favorite"]
        and not call(c, "dishes/1", a)["is_favorite"]
    )
    assert len(call(c, "journal", b)["items"]) == 1
    meal = call(c, "journal/1", a)["meal"]
    assert len(meal["items"]) == 1 and meal["photos"][0]["id"] == "3"
    wish = call(c, "wishes/1", b)
    assert wish["archived_at"] and wish["meal_id"] == "1"
    shared = call(c, "wishes/2", b)
    assert (
        shared["archived_at"]
        and shared["image"]["id"] == call(c, "dishes/3", a)["cover"]["id"] == "2"
    )
    for n in (2, 3):
        assert call(c, f"media/{n}/content?variant=original", b) == PHOTO
    call(c, "meals/2", a, status=410)


def inspect_archive(archive, version):
    with ZipFile(io.BytesIO(archive)) as z, closing(sqlite3.connect(":memory:")) as db:
        m = json.loads(z.read("manifest.json"))
        assert m["schema"] == version
        db.deserialize(z.read("family.sqlite3"))
        counts = m["counts"]
        for table, n in counts.items():
            assert db.execute(f"SELECT count(*) FROM {table}").fetchone()[0] == n
        assert (
            db.execute(
                "SELECT count(*) FROM access_grants WHERE revoked_at IS NULL AND used_at IS NULL"
            ).fetchone()[0]
            > 0
        )
        if version == "004":
            assert m["release"] == "0.2.0-rc.1"
            assert db.execute(
                "SELECT count(*) FROM meal_items WHERE meal_id=1 AND is_actual=0"
            ).fetchone() == (1,)
            assert db.execute(
                "SELECT count(*) FROM meals WHERE abandoned_at IS NOT NULL"
            ).fetchone() == (1,)
        print(version, counts, flush=True)
        return counts


def damaged(archive, unknown):
    out = io.BytesIO()
    with ZipFile(io.BytesIO(archive)) as src, ZipFile(out, "w") as dst:
        for name in src.namelist():
            data = src.read(name)
            if unknown and name == "manifest.json":
                data = json.dumps({**json.loads(data), "schema": "999"}).encode()
            if not unknown and name.startswith("media/"):
                data = bytes([data[0] ^ 1]) + data[1:]
            dst.writestr(name, data)
    return out.getvalue()


def main():
    OUT.mkdir(parents=True)
    print(PREFIX, flush=True)
    with serve(OLD, "source") as (c, cid):
        a, b, grant, key = seed(c, cid)
        verify(c, b, key)
    before = snapshot(OLD, "source")
    (OUT / "003.zip").write_bytes(before)
    base = inspect_archive(before, "003")
    with serve(NEW, "source") as (c, _):
        verify(c, b, key)
        business(c, a, b)
        check_business(c, a, b)
    after = snapshot(NEW, "source")
    (OUT / "004.zip").write_bytes(after)
    current = inspect_archive(after, "004")
    print(
        "Delta",
        {k: v - base.get(k, 0) for k, v in current.items() if v != base.get(k, 0)},
        flush=True,
    )
    snapshot(NEW, "copy", damaged(after, False), "Checksum mismatch")
    snapshot(NEW, "copy", damaged(after, True), "Inventory mismatch")
    for image, name, archive in [
        (NEW, "upgrade", before),
        (NEW, "copy", after),
        (OLD, "rollback", before),
    ]:
        snapshot(image, name, archive)
        snapshot(image, name, archive, "empty volume")
        with serve(image, name) as (c, _):
            for prior in (a, b):
                call(c, "me", prior, status=401)
            call(
                c,
                "password-resets/consume",
                body={"token": grant, "new_password": PASSWORD},
                status=410,
            )
            admin = login(c, "chef", PASSWORD)
            guest = login(c, "guest", GUEST)
            verify(c, guest, key)
            if name == "copy":
                check_business(c, admin, guest)
            elif name == "upgrade":
                assert not call(c, "meals", guest)["items"]
            else:
                assert not call(c, "instance")["features"]
        print("PASS", name, flush=True)


if __name__ == "__main__":
    main()
