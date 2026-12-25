"""Daily local archives, independent replication, isolated recovery and monitoring."""

import hashlib
import http.client
import json
import os
import shutil
import ssl
import subprocess
import tempfile
import time
import uuid
from contextlib import contextmanager
from datetime import UTC, datetime, timedelta, timezone
from pathlib import Path
from zipfile import ZipFile

import tft
from tft import checksum, docker, require, save
from tft_remote import SOURCE, Repository

MARKER = "backup-stop.json"
ZONE = timezone(timedelta(hours=8))


def now():
    return datetime.now(UTC).isoformat()


def read(path, default=None):
    return json.loads(path.read_bytes()) if path.exists() else default


def verify(path):
    with ZipFile(path) as archive:
        m = json.loads(archive.read("manifest.json"))
        names = archive.namelist()
        require(
            m["format"] == 1
            and "family.sqlite3" in m["sha256"]
            and len(names) == len(set(names))
            and set(names) == {"manifest.json", *m["sha256"]},
            "Invalid backup manifest",
        )
        for name, digest in m.pop("sha256").items():
            with archive.open(name) as src:
                require(
                    hashlib.file_digest(src, "sha256").hexdigest() == digest,
                    "Archive integrity failure",
                )
        return m


def inventory(base, state):
    rows = []
    root = base / "backups"
    require(not root.is_symlink(), "Unsafe backup directory")
    for folder in root.glob("?" * 32):
        if (
            folder.is_symlink()
            or not folder.is_dir()
            or not all(c in "0123456789abcdef" for c in folder.name)
        ):
            continue
        require(
            not (folder / "record.json").is_symlink()
            and not (folder / "snapshot.zip").is_symlink(),
            "Unsafe archive path",
        )
        row = read(folder / "record.json")
        if (
            row
            and row["install"] == state["install_id"]
            and (folder / "snapshot.zip").is_file()
        ):
            rows.append((folder, row))
    return sorted(rows, key=lambda entry: entry[1]["created"])


def reserve(base, size, volume_free):
    needed = (size * 12 + 9) // 10
    require(
        min(shutil.disk_usage(base).free, volume_free) >= needed,
        "Insufficient space including 20% margin",
    )


def usage(cid):
    return json.loads(
        docker(
            "exec",
            cid,
            "python",
            "-c",
            'import json,shutil,pathlib; p=pathlib.Path("/data"); print(json.dumps([sum(f.stat().st_size for f in p.rglob("*") if f.is_file()),*shutil.disk_usage(p)]))',
        )
    )


def recover(base, state):
    marker = base / MARKER
    intent = read(marker)
    if intent is None:
        return
    info = tft.managed(state)
    require(
        intent == {"cid": info["Id"], "install": state["install_id"]},
        "Container changed; inspect interrupted backup",
    )
    if info["State"]["Status"] == "exited":
        docker("start", info["Id"])
    for attempt in range(45):
        try:
            tft.live(state)
            marker.unlink()
            return
        except (RuntimeError, ValueError, OSError, http.client.HTTPException):
            if attempt == 44:
                raise
            time.sleep(2)


def snapshot(state, volume, action, stream):
    io = (
        {"stdout": stream}
        if action == "backup"
        else {"stdin": stream, "stdout": subprocess.DEVNULL}
    )
    result = subprocess.run(
        [
            "docker",
            "run",
            "--rm",
            "-i",
            "--pull=never",
            "--network",
            "none",
            "-v",
            volume + ":/data",
            state["image_id"],
            "python",
            "-m",
            "app.snapshot",
            action,
        ],
        **io,
        stderr=subprocess.DEVNULL,
        timeout=1800,
        check=False,
    )
    require(
        result.returncode == 0,
        f"Snapshot {action} failed; check volume, archive and capacity",
    )


def backup(base, state, checkpoint=False):
    tft.live(state)
    info = tft.managed(state)
    cid = info["Id"]
    require(info["State"]["Running"], "Service stopped")
    size, _, _, free = usage(cid)
    reserve(base, 2 * size + 16 * 1024**2, free)
    root = base / "backups"
    root.mkdir(mode=0o700, exist_ok=True)
    require(not root.is_symlink(), "Unsafe backup directory")
    stage = Path(tempfile.mkdtemp(dir=root, prefix=".partial-"))
    path = stage / "snapshot.zip"
    start = time.monotonic()
    try:
        with path.open("xb") as stream:
            if not checkpoint:
                save(base, {"install": state["install_id"], "cid": cid}, MARKER)
            try:
                docker("stop", "-t", "60", cid)
                snapshot(state, state["volume"], "backup", stream)
            finally:
                if not checkpoint:
                    recover(base, state)
            elapsed = round(time.monotonic() - start, 2)
            stream.flush()
            os.fsync(stream.fileno())
        row = dict(
            verify(path),
            install=state["install_id"],
            volume=state["volume"],
            image=state["image_id"],
            size=path.stat().st_size,
            sha256=checksum(path),
            maintenance_seconds=elapsed,
            waiting=enabled(base),
            checkpoint=checkpoint,
            package=state["sha256"],
        )
        save(stage, row, "record.json")
        folder = root / uuid.uuid4().hex
        stage.rename(folder)
        print(
            "Local backup verified",
            row["created"],
            row["size"],
            "bytes",
            elapsed,
            "seconds maintenance",
            flush=True,
        )
        return folder.name
    finally:
        if stage.exists():
            shutil.rmtree(stage)


def retention(rows, repo):
    days = set()
    for folder, row in reversed(rows):
        if row.get("checkpoint"):
            continue
        day = datetime.fromisoformat(row["created"]).astimezone(ZONE).date()
        if len(days) < 7 and day not in days:
            days.add(day)
        elif (repo is None and not row.get("waiting")) or (
            row.get("repository") == repo and row.get("verified")
        ):
            yield folder


def sync(base, state, remote):
    rows = inventory(base, state)
    repo = remote.identity()
    for folder, row in rows:
        if row.get("repository") == repo and row.get("verified"):
            continue
        reserve(base, row["size"], shutil.disk_usage(base).free)
        require(
            checksum(folder / "snapshot.zip") == row["sha256"], "Local digest mismatch"
        )
        sid = remote.upload(folder, row)
        with tempfile.TemporaryDirectory(dir=base) as temp:
            remote.download(sid, Path(temp) / "check.zip", row["sha256"])
        row.update(repository=repo, snapshot=sid, verified=now(), waiting=False)
        save(folder, row, "record.json")
        save(
            base,
            {
                "created": row["created"],
                "repository": repo,
                "verified": row["verified"],
            },
            "last-remote.json",
        )
        print("Remote read-back verified", sid, flush=True)
    if rows and read(base / "retained.json") != rows[-1][1]["snapshot"]:
        remote.retain(state["install_id"])
        save(base, rows[-1][1]["snapshot"], "retained.json")
        prune(rows, repo)


def prune(rows, repo):
    for folder in retention(rows, repo):
        if {f.name for f in folder.iterdir()} == {"snapshot.zip", "record.json"}:
            (folder / "snapshot.zip").unlink()
            (folder / "record.json").unlink()
            folder.rmdir()


def drill(base, state, remote, sid):
    start = time.monotonic()
    matches = [s for s in remote.list() if s["id"] == sid]
    require(len(matches) == 1, "Choose a full snapshot ID from remote-list")
    tags = set(matches[0]["tags"]) - {"tft"}
    require(len(tags) == 1, "Missing remote checksum")
    size = next(
        json.loads(line)["size"]
        for line in remote.run("ls", "--json", sid).splitlines()
        if json.loads(line).get("path") == SOURCE
    )
    reserve(base, 4 * size + 16 * 1024**2, usage(tft.managed(state)["Id"])[3])
    volume = "tft-check-" + uuid.uuid4().hex
    owner = uuid.uuid4().hex
    with tempfile.TemporaryDirectory(dir=base) as temp:
        path = Path(temp) / "restore.zip"
        remote.download(sid, path, tags.pop())
        meta = verify(path)
        docker("volume", "create", "--label", "tft.drill=" + owner, volume)
        try:
            labels = json.loads(
                docker("volume", "inspect", volume, "--format", "{{json .Labels}}")
            )
            require(labels.get("tft.drill") == owner, "Foreign drill volume")
            with path.open("rb") as src:
                snapshot(state, volume, "restore", src)
            key = docker(
                "run",
                "--rm",
                "--network",
                "none",
                "-v",
                volume + ":/data",
                state["image_id"],
                "python",
                "-c",
                'import sqlite3; print(sqlite3.connect("file:/data/family.sqlite3?mode=ro",uri=True).execute("select instance_key from household").fetchone()[0])',
            )
            require(key == state["instance_key"], "Restored a different household")
            with path.open("rb") as src:
                try:
                    snapshot(state, volume, "restore", src)
                except ValueError:
                    pass
                else:
                    raise RuntimeError("Nonempty target was accepted")
        finally:
            if (
                json.loads(
                    docker("volume", "inspect", volume, "--format", "{{json .Labels}}")
                ).get("tft.drill")
                == owner
            ):
                docker("volume", "rm", volume)
    result = {
        "snapshot": sid,
        "created": meta["created"],
        "counts": meta["counts"],
        "checked": now(),
        "seconds": round(time.monotonic() - start, 2),
    }
    save(base, result, "last-drill.json")
    print(json.dumps(result))


def probe(state):
    conn = http.client.HTTPSConnection(state["domain"], timeout=10)
    try:
        conn.connect()
        expiry = ssl.cert_time_to_seconds(conn.sock.getpeercert()["notAfter"])
        conn.request("GET", "/api/v1/instance")
        res = conn.getresponse()
        require(res.status == 200, "HTTPS instance failed")
        tft.validate_instance(state, json.loads(res.read(65536)))
        return int((expiry - time.time()) // 86400)
    finally:
        conn.close()


def stale(stamp):
    return not stamp or datetime.now(UTC) - datetime.fromisoformat(stamp) > timedelta(
        hours=26
    )


def enabled(base):
    return any(
        (base / name).exists()
        for name in ("remote.json", "restic.pass", "last-remote.json")
    )


def assess(base, state):
    rows = inventory(base, state)
    remote = read(base / "last-remote.json", {})
    last = rows[-1][1] if rows else {}
    return {
        "local": last.get("created"),
        "remote": remote.get("created"),
        "verified": remote.get("verified"),
        "remote_enabled": enabled(base),
        "pending": sum(not row.get("verified") for _, row in rows)
        if enabled(base)
        else 0,
        "bytes": last.get("size", 0),
        "growth": last["size"] - rows[-2][1]["size"] if len(rows) > 1 else None,
        "notification": "journal only; external alerts not configured",
        "interrupted": (base / MARKER).exists(),
    }


def report(base, state):
    print(
        json.dumps(
            dict(
                assess(base, state),
                health=read(base / "health.json"),
                drill=read(base / "last-drill.json"),
            )
        )
    )


def health(base, state):
    data = assess(base, state)
    alerts = []
    failed = []
    disks = {"host": shutil.disk_usage(base)}
    try:
        tft.check_host()
        tft.live(state)
        disks["volume"] = usage(tft.managed(state)["Id"])[1:]
    except (
        RuntimeError,
        ValueError,
        KeyError,
        OSError,
        subprocess.TimeoutExpired,
        http.client.HTTPException,
    ):
        failed.append("service")
    try:
        days = probe(state)
        data["certificate_days"] = days
        if days < 14:
            alerts.append("renew TLS certificate")
    except (ValueError, TypeError, KeyError, OSError, http.client.HTTPException):
        failed.append("HTTPS")
    count = read(base / "health.json", {}).get("failures", 0) + 1 if failed else 0
    if count >= 3:
        alerts.append("check service and HTTPS")
    for key, (_total, used, free) in disks.items():
        pct = used * 100 / max(1, used + free)
        data[key + "_free"] = free
        if pct >= 80:
            alerts.append(key + (" critical >=90%" if pct >= 90 else " warning >=80%"))
    for key in ("local", "remote") if data["remote_enabled"] else ("local",):
        if stale(data[key]):
            alerts.append("check " + key + " backup age")
    if data["pending"]:
        alerts.append("retry sync")
    data.update(checked=now(), failed=failed, failures=count, alerts=alerts)
    save(base, data, "health.json")
    print(json.dumps(data))
    require(not alerts, "Maintenance alert; inspect status")


def commands(sub):
    for name in (
        "backup",
        "media-report",
        "backups",
        "sync",
        "remote-init",
        "remote-list",
        "restore-check",
        "health",
        "recover",
    ):
        parser = sub.add_parser(name)
        parser.set_defaults(maintenance=True)
        if name == "restore-check":
            parser.add_argument("snapshot")
        if name == "remote-init":
            parser.add_argument("--apply", required=True, action="store_true")


@contextmanager
def scheduled_lock(base, action):
    for attempt in range(61):
        guard = tft.lock(base)
        try:
            guard.__enter__()
            break
        except BlockingIOError:
            if action in ("health", "sync"):
                yield False
                return
            if action not in ("backup", "media-report") or attempt == 60:
                raise
            time.sleep(5)
    try:
        yield True
    finally:
        guard.__exit__(None, None, None)


def execute(base, args):
    action = args.action
    require((base / "state.json").is_file(), "Missing installation")
    with scheduled_lock(base, action) as acquired:
        if not acquired:
            print("Scheduled check skipped during maintenance")
            return
        state = read(base / "state.json")
        if state["phase"] == "maintenance" and action in (
            "health",
            "sync",
            "media-report",
        ):
            print("Maintenance in progress; inspect status")
            return
        require(
            state["phase"] == "ready" and state["instance_key"],
            "Requires a ready bound instance",
        )
        if action == "backups":
            for folder, row in inventory(base, state):
                print(json.dumps({"id": folder.name, **row}))
            return
        if action == "health" and not (base / MARKER).exists():
            return health(base, state)
        tft.check_host()
        recover(base, state)
        if action == "recover":
            return
        if action == "health":
            return health(base, state)
        if action == "media-report":
            tft.live(state)
            print(
                docker(
                    "exec",
                    tft.managed(state)["Id"],
                    "python",
                    "-m",
                    "app.modules.media.cleanup",
                )
            )
            return
        if action == "backup":
            backup(base, state)
        if action in ("backup", "sync") and not enabled(base):
            if action == "backup":
                prune(inventory(base, state), None)
            print("Local only; remote disabled")
            return
        if action in ("backup", "sync"):
            return sync(base, state, Repository(base))
        remote = Repository(base)
        if action == "remote-init":
            remote.run("init")
            print("Initialized", remote.identity())
        if action == "remote-list":
            for item in remote.list():
                print(item["time"], item["id"])
        if action == "restore-check":
            drill(base, state, remote, args.snapshot)
