"""Offline release changes. The original volume is never mounted by the new version."""

import hashlib
import http.client
import json
import re
import socket
import sqlite3
import tempfile
import time
import uuid
from contextlib import closing
from datetime import datetime
from pathlib import Path
from zipfile import ZipFile

import tft
import tft_maintenance as m
from tft import checksum, docker, require, save

GATES = Path("/var/lib/table-for-two-gate")


def version(text):
    found = re.fullmatch(
        r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-rc\.([1-9]\d*))?", text
    )
    require(found, "Expected X.Y.Z or X.Y.Z-rc.N")
    major, minor, patch, rc = found.groups()
    return int(major), int(minor), int(patch), rc is None, int(rc or 0)


def manifest(base, state):
    version(state["release"])
    data = m.read(base / "releases" / state["release"] / "release.json")
    require(
        data
        and data["release"] == state["release"]
        and tft.matches_image(
            state["image_id"],
            data,
            base
            / "releases"
            / state["release"]
            / f"table-for-two-{state['release']}-linux-amd64.tar",
        )
        and data["api"] == 1
        and data["schema"] in ("004", "005", "006", "007","008","009","010")
        and data["parser"] == "1",
        "Matching release files required",
    )
    require(
        docker(
            "image",
            "inspect",
            state["image_id"],
            "--format",
            "{{.Os}}/{{.Architecture}}",
        )
        == "linux/amd64",
        "Wrong platform",
    )
    return data


def candidate(base, state, args):
    target = args.version
    require(
        version(target) > version(state["release"]), "Use rollback for older versions"
    )
    data = tft.bundle(args.bundle, args.sha256, version=target)
    require(
        data["parser"] == "1"
        and data["image_id"] != state["image_id"]
        and data["web_files_sha256"].get("index.html"),
        "Incompatible or unchanged candidate",
    )
    tar = f"table-for-two-{target}-linux-amd64.tar"
    tag = "table-for-two:" + target
    existing = docker("image", "ls", "--no-trunc", "-q", tag)
    require(
        not existing or tft.matches_image(existing, data, args.bundle), "Tag conflict"
    )
    dest = base / "releases" / target
    if dest.exists():
        require(
            m.read(dest / "release.json") == data
            and checksum(dest / tar) == data["sha256"][tar],
            "Stored release differs",
        )
    if args.apply:
        if not dest.exists():
            with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
                out = Path(tmp) / "package"
                out.mkdir()
                require(
                    tft.bundle(args.bundle, args.sha256, out, target) == data,
                    "Changed package",
                )
                out.rename(dest)
        if not existing:
            docker("image", "load", "-i", str(dest / tar))
        actual = docker("image", "inspect", tag, "--format", "{{.Id}}")
        require(
            tft.matches_image(actual, data, dest / tar) and actual != state["image_id"],
            "Bad loaded image",
        )
    new = dict(
        state,
        release=target,
        image_id=actual if args.apply else data["image_id"],
        sha256=args.sha256,
    )
    if args.apply:
        manifest(base, new)
    return new


def point(base, state, ident):
    found = [(p, r) for p, r in m.inventory(base, state) if p.name == ident]
    require(len(found) == 1, "Choose a local backup ID from backups")
    folder, row = found[0]
    path = folder / "snapshot.zip"
    require(checksum(path) == row["sha256"], "Backup checksum mismatch")
    meta = m.verify(path)
    require(all(row.get(k) == v for k, v in meta.items()), "Backup metadata changed")
    target = dict(
        state,
        image_id=row["image"],
        release=row["release"],
        sha256=row.get("package", state["sha256"]),
    )
    target.pop("previous", None)
    manifest(base, target)
    return path, target, row


def compare(current, target):
    # Report identifiers, never passwords, tokens, names or private text.
    def rows(db, table):
        cols = db.execute(f'PRAGMA table_info("{table}")').fetchall()
        keys = [c[0] for c in cols if c[5]]
        require(keys, "Missing primary key")
        return {
            tuple(row[i] for i in keys): hashlib.sha256(repr(row).encode()).digest()
            for row in db.execute(f'SELECT * FROM "{table}"')
        }

    def load(src, folder):
        with ZipFile(src) as z:
            dbfile = z.extract("family.sqlite3", folder)
            images = {
                k: v
                for k, v in json.loads(z.read("manifest.json"))["sha256"].items()
                if k.startswith("media/")
            }
        with closing(
            sqlite3.connect(Path(dbfile).as_uri() + "?mode=ro", uri=True)
        ) as db:
            tables = [
                r[0]
                for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'")
                if re.fullmatch("[a-z_]+", r[0])
                and r[0]
                not in {
                    "sessions",
                    "access_grants",
                    "alembic_version",
                    "sqlite_sequence",
                }
            ]
            return {**{name: rows(db, name) for name in tables}, "originals": images}

    with tempfile.TemporaryDirectory(dir=current.parent) as tmp:
        a = load(current, Path(tmp) / "current")
        b = load(target, Path(tmp) / "target")
    report = {}
    for name in sorted(a.keys() | b.keys()):
        left, right = a.get(name, {}), b.get(name, {})
        changed = [k for k in left.keys() & right.keys() if left[k] != right[k]]
        report[name] = {
            "current": len(left),
            "target": len(right),
            "lost": sorted(left.keys() - right.keys()),
            "returned": sorted(right.keys() - left.keys()),
            "replaced": sorted(changed),
        }
    return report


def gate_path(state):
    return GATES / tft.check_domain(state["domain"])


def blocked(state):
    conn = http.client.HTTPSConnection(state["domain"], timeout=10)
    try:
        for url in ("/", "/api/v1/instance"):
            conn.request("GET", url)
            resp = conn.getresponse()
            require(
                resp.status == 503
                and resp.getheader("Retry-After") == "120"
                and resp.getheader("X-TFT-Maintenance") == "1",
                "Proxy did not isolate traffic",
            )
            resp.read(65536)
    finally:
        conn.close()


def inspect_app(base, state):
    data = manifest(base, state)
    tft.live(state)
    cid = tft.managed(state)["Id"]
    evidence = json.loads(
        docker(
            "exec",
            cid,
            "python",
            "-c",
            "import json,pathlib; from app.snapshot import RELEASE,inventory; print(json.dumps([RELEASE,inventory(pathlib.Path('/data/family.sqlite3'))[0]]))",
        )
    )
    require(
        evidence[0] == state["release"] and evidence[1]["schema"] == data["schema"],
        "Wrong version or schema",
    )
    assets = data["web_files_sha256"]
    require(
        "index.html" in assets and any(name.startswith("assets/") for name in assets),
        "Missing web manifest",
    )
    for path, expected in assets.items():
        with closing(
            http.client.HTTPConnection("127.0.0.1", state["port"], timeout=10)
        ) as conn:
            conn.request("GET", "/" if path == "index.html" else "/" + path)
            response = conn.getresponse()
            require(
                response.status == 200
                and hashlib.file_digest(response, "sha256").hexdigest() == expected,
                "Invalid web resource",
            )
    return evidence[1]


def fresh(state, port):
    project = "tft-" + uuid.uuid4().hex
    return dict(state, project=project, volume=project + "_data", port=port)


def create_volume(new):
    name = new["volume"]
    require(name not in docker("volume", "ls", "-q").splitlines(), "Occupied volume")
    docker(
        "volume",
        "create",
        "--label",
        "tft.install=" + new["install_id"],
        "--label",
        "tft.change=" + new["project"],
        name,
    )
    labels = json.loads(
        docker("volume", "inspect", name, "--format", "{{json .Labels}}")
    )
    require(
        labels.get("tft.change") == new["project"]
        and labels.get("tft.install") == new["install_id"],
        "Volume collision",
    )


def populate(old, new, path):
    create_volume(new)
    if path:
        with path.open("rb") as stream:
            m.snapshot(new, new["volume"], "restore", stream)
    else:
        # Cold copy preserves sessions, unlike restoring a snapshot.
        docker(
            "run",
            "--rm",
            "--network",
            "none",
            "--pull=never",
            "-v",
            old["volume"] + ":/data:ro",
            "-v",
            new["volume"] + ":/backups",
            old["image_id"],
            "python",
            "-c",
            """from pathlib import Path
from app.serve import exclusive
import shutil
root=Path('/data')
with exclusive(root):
    if any(Path('/backups').iterdir()) or any(p.is_symlink() for p in root.rglob('*')):
        raise ValueError('Unsafe copy')
    shutil.copytree(root,'/backups',dirs_exist_ok=True)
""",
        )


def launch(base, state):
    releases = base / "app-releases/android"
    releases.mkdir(parents=True, exist_ok=True, mode=0o755)
    releases.chmod(0o755)
    # Only trusted, fixed container settings. Do not execute bundle-provided scripts.
    docker(
        "run",
        "-d",
        "--pull=never",
        "--name",
        state["project"] + "-app",
        "--label",
        "com.docker.compose.project=" + state["project"],
        "--restart=no",
        "--stop-timeout",
        "60",
        "--read-only",
        "--tmpfs",
        "/tmp:mode=1777",
        "--cap-drop",
        "ALL",
        "--security-opt",
        "no-new-privileges:true",
        "-e",
        "TFT_SERVER_URL=https://" + state["domain"],
        "-e",
        "TFT_ENVIRONMENT=production",
        "-e",
        "TFT_MENU_ENABLED=" + ("0" if (base / "disable-menu").exists() else "1"),
        "-p",
        f"127.0.0.1:{state['port']}:8000",
        "-v",
        state["volume"] + ":/data",
        "-v",
        str(releases) + ":/app-releases/android:ro",
        "--health-cmd",
        """python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/api/v1/instance',timeout=4)" """,
        "--health-interval",
        "5s",
        "--health-timeout",
        "5s",
        "--health-start-period",
        "15s",
        state["image_id"],
    )
    return wait(base, state)


def wait(base, state):
    for _ in range(45):
        info = tft.managed(state)["State"]
        require(info["Running"], "Startup or migration failed")
        if info["Health"]["Status"] == "healthy":
            return inspect_app(base, state)
        time.sleep(2)
    raise RuntimeError("Startup timed out")


def stop(state):
    ids = docker(
        "ps", "-aq", "--filter", "label=com.docker.compose.project=" + state["project"]
    )
    if ids:
        cid = tft.managed(state)["Id"]
        docker("update", "--restart=no", cid)
        docker("stop", "-t", "60", cid)


def mark(base, job, stage):
    job["stage"] = stage
    job["updated"] = m.now()
    save(base, job)
    print(job["run"], stage, flush=True)


def status(job):
    print(
        json.dumps(
            {
                k: job.get(k)
                for k in (
                    "run",
                    "stage",
                    "action",
                    "checkpoint",
                    "target",
                    "started",
                    "updated",
                    "changes",
                    "rehearsal",
                    "error",
                )
            }
        )
    )
    if job["stage"] == "opening":
        print("Traffic may have resumed. Only retry publish --confirm", job["run"])
    elif job["stage"] == "review":
        print("Review data loss before publish or cancel --confirm", job["run"])
    else:
        print("Check retained volumes and cancel --confirm", job["run"])


def finish(base, job, state, result):
    report = dict(
        job,
        result=result,
        ended=m.now(),
        seconds=round(
            (
                datetime.fromisoformat(m.now()) - datetime.fromisoformat(job["started"])
            ).total_seconds(),
            2,
        ),
    )
    if job.get("stopped_at"):
        report["maintenance_seconds"] = round(
            (
                datetime.fromisoformat(report["ended"])
                - datetime.fromisoformat(job["stopped_at"])
            ).total_seconds(),
            2,
        )
    save(base, report, "change-" + job["run"] + ".json")
    save(base, dict(state, last_change=job["run"]))
    print(result, state["release"], state["volume"], report["seconds"], "seconds")


def publish(base, job):
    require(job["stage"] in ("review", "opening"), "Not verified; inspect status")
    new = job["new"]
    marker = gate_path(new)
    if job["stage"] == "review":
        require(marker.is_file(), "Lost maintenance marker")
        blocked(new)
    info = tft.managed(new)
    if not info["State"]["Running"]:
        docker("start", info["Id"])
    wait(base, new)
    docker("update", "--restart=unless-stopped", info["Id"])
    # Durable point of no return. Recovery from here can only finish this cutover.
    mark(base, job, "opening")
    marker.unlink(missing_ok=True)
    m.probe(new)
    finish(base, job, new, "published")


def cancel(base, job):
    require(
        job["stage"] not in ("opening",),
        "Possibly exposed; finish publish, then prepare rollback",
    )
    old = job["old"]
    marker = gate_path(old)
    if job["stage"] not in ("isolating", "cancelling"):
        require(marker.is_file(), "Missing maintenance gate")
        blocked(old)
    mark(base, job, "cancelling")
    stop(job["new"])
    info = tft.managed(old)
    if not info["State"]["Running"]:
        docker("start", info["Id"])
    wait(base, old)
    docker("update", "--restart=unless-stopped", info["Id"])
    marker.unlink(missing_ok=True)
    m.probe(old)
    finish(base, job, old, "cancelled")


def change(base, state, target, action, source=None):
    new = fresh(target, state["port"])
    marker = gate_path(state)
    if not marker.parent.exists():
        marker.parent.mkdir(mode=0o755, parents=True)
        marker.parent.chmod(0o755)
    require(not marker.exists(), "Maintenance flag already exists")
    job = {
        "phase": "maintenance",
        "install_id": state["install_id"],
        "action": action,
        "run": uuid.uuid4().hex,
        "started": m.now(),
        "old": state,
        "new": new,
        "target": source[0].parent.name if source else new["release"],
    }
    mark(base, job, "isolating")
    try:
        marker.touch(exist_ok=False)
        marker.chmod(0o644)
        blocked(state)
        mark(base, job, "archiving")
        job["stopped_at"] = m.now()
        job["checkpoint"] = m.backup(base, state, checkpoint=True)
        stop(state)
        mark(base, job, "archived")
        path, _, row = point(base, state, job["checkpoint"])
        require(
            row["release"] == state["release"] and row["volume"] == state["volume"],
            "Wrong checkpoint",
        )
        if source:
            job["changes"] = {
                "from": row["created"],
                "to": source[2]["created"],
                "tables": compare(path, source[0]),
            }
            print(json.dumps(job["changes"]))
        else:
            new["previous"] = job["checkpoint"]
        mark(base, job, "migrating")
        populate(state, new, source[0] if source else None)
        result = launch(base, new)
        expected = (source[2] if source else row)["counts"].copy()
        if not source and "journal_entries" in result["counts"]:
            # Only a forward migration may add the two empty journal tables.
            expected.setdefault("journal_entries", 0)
            expected.setdefault("item_photos", 0)
        if not source and result["schema"] in ("007","008","009","010") and "avatar_presets" not in expected:
            expected["avatar_presets"] = 0
        require(result["counts"] == expected, "Changed inventory")
        blocked(state)
        mark(base, job, "review")
    except Exception as error:
        job["error"] = type(error).__name__
        if job["stage"] in ("isolating", "archiving", "archived"):
            cancel(base, job)
        else:
            mark(base, job, "failed")
            stop(new)
            if not source:
                job["rehearsal"] = trial(
                    base, state, point(base, state, job["checkpoint"])
                )
                mark(base, job, "failed")
        raise
    if not source:
        publish(base, job)
    else:
        print(
            "Review lost, returned and replaced IDs. Sessions will be revoked. Confirm with publish --confirm",
            job["run"],
        )


def trial(base, state, source):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    new = fresh(source[1], port)
    try:
        populate(state, new, source[0])
        result = launch(base, new)
        require(result["counts"] == source[2]["counts"], "Restored counts differ")
        print(
            "Verified isolated copy",
            new["project"],
            new["volume"],
            source[2]["created"],
            result,
        )
        return new["volume"]
    finally:
        stop(new)


def commands(sub):
    for name in ("upgrade", "restore", "rollback", "publish", "cancel", "history"):
        parser = sub.add_parser(name)
        parser.set_defaults(upgrade=True)
        if name == "upgrade":
            parser.add_argument("--version", required=True)
            parser.add_argument("--bundle", type=Path, required=True)
            parser.add_argument("--sha256", required=True)
            parser.add_argument("--apply", action="store_true")
        if name in ("restore", "rollback"):
            if name == "restore":
                parser.add_argument("backup_id")
            parser.add_argument("--prepare", action="store_true")
        if name in ("publish", "cancel"):
            parser.add_argument("--confirm", required=True)


def execute(base, args):
    require((base / "state.json").is_file(), "Missing installation")
    with tft.lock(base):
        state = m.read(base / "state.json")
        if args.action == "history":
            for file in sorted(
                base.glob("change-*.json"), key=lambda p: p.stat().st_mtime
            ):
                row = m.read(file)
                print(
                    row["run"],
                    row["action"],
                    row["started"],
                    row["result"],
                    row["old"]["release"],
                    row["new"]["release"],
                    row.get("checkpoint"),
                    row["seconds"],
                )
            return
        tft.check_host()
        if args.action in ("publish", "cancel"):
            require(
                state["phase"] == "maintenance" and args.confirm == state["run"],
                "Wrong operation or confirmation",
            )
            return (publish if args.action == "publish" else cancel)(base, state)
        require(
            state["phase"] == "ready"
            and state.get("instance_key")
            and not (base / m.MARKER).exists(),
            "Resolve unfinished maintenance first",
        )
        inspect_app(base, state)
        size, _, _, free = m.usage(tft.managed(state)["Id"])
        if args.action == "upgrade":
            m.reserve(
                base, 5 * size + args.bundle.stat().st_size * 4 + 64 * 1024**2, free
            )
            target = candidate(base, state, args)
            print(
                state["release"],
                "->",
                args.version,
                "cold copy; retain original and checkpoint",
            )
            if not args.apply:
                return
            m.probe(state)
            m.reserve(
                base, 5 * size + 64 * 1024**2, m.usage(tft.managed(state)["Id"])[3]
            )
            return change(base, state, target, "upgrade")
        ident = args.backup_id if args.action == "restore" else state.get("previous")
        source = point(base, state, ident)
        m.reserve(base, 4 * (size + source[2]["size"]) + 64 * 1024**2, free)
        if not args.prepare:
            return trial(base, state, source)
        m.probe(state)
        return change(base, state, source[1], args.action, source)
