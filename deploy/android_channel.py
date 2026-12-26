"""Admin-only Android channel. Run on the host, never inside the API."""

import argparse
import hashlib
import json
import re
import shutil
import tempfile
from contextlib import contextmanager
from datetime import UTC, datetime
from pathlib import Path

DEFAULT = Path("/opt/table-for-two/app-releases/android")


@contextmanager
def transaction(root):
    import fcntl

    root.mkdir(parents=True, exist_ok=True)
    root.chmod(0o755)
    with (root / ".publisher").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def change(root, *, source=None, withdraw=None):
    index = root / "current.json"
    state = (
        json.loads(index.read_bytes())
        if index.exists()
        else {"builds": [], "highest": 0}
    )
    builds = state["builds"]
    remove = []
    if withdraw is not None:
        if withdraw not in builds:
            raise ValueError("Not published")
        builds.remove(withdraw)
        remove.append(withdraw)
    else:
        item = json.loads((source / "release.json").read_text(encoding="utf-8-sig"))
        code = item["version_code"]
        notes = item["release_notes"]
        if (
            type(code) is not int
            or not state["highest"] < code <= 2100000000
            or not re.fullmatch(r"\d+\.\d+\.\d+", item["version_name"])
            or not isinstance(notes, list)
            or not 1 <= len(notes) <= 20
            or not all(
                isinstance(t, str) and t.strip() and len(t) <= 300 for t in notes
            )
        ):
            raise ValueError("Invalid release or non-increasing build")
        with tempfile.TemporaryDirectory(dir=root) as tmp:
            stage = Path(tmp) / "release"
            stage.mkdir(mode=0o755)
            stage.chmod(0o755)
            path = stage / "app.apk"
            shutil.copyfile(source / "app.apk", path)
            with path.open("rb") as apk:
                digest = hashlib.file_digest(apk, "sha256").hexdigest()
            if (
                digest != item["sha256"]
                or not 0 < path.stat().st_size <= 512 * 1024 * 1024
            ):
                raise ValueError("Bad APK size or checksum")
            meta = {
                "version_code": code,
                "version_name": item["version_name"],
                "sha256": digest,
                "release_notes": notes,
                "platform": "android",
                "channel": "stable",
                "minimum_supported_code": 1,
                "published_at": datetime.now(UTC).isoformat(),
                "file_size": path.stat().st_size,
            }
            variants = item.get("variants", {})
            for abi, checksum in variants.items():
                if abi not in ("armeabi-v7a", "arm64-v8a", "x86_64"):
                    raise ValueError("Unsupported ABI")
                target = stage / f"{abi}.apk"
                shutil.copyfile(source / target.name, target)
                with target.open("rb") as stream:
                    if (not 0 < target.stat().st_size <= 512 * 1024 * 1024
                            or hashlib.file_digest(stream, "sha256").hexdigest() != checksum):
                        raise ValueError("Invalid ABI package")
                meta.setdefault("variants", {})[abi] = {
                    "file_size": target.stat().st_size, "sha256": checksum
                }
            (stage / "release.json").write_text(json.dumps(meta), encoding="utf8")
            for file in stage.iterdir():
                file.chmod(0o644)
            stage.rename(root / str(code))
        builds.insert(0, code)
        remove = builds[3:]
        state["builds"] = builds[:3]
        state["highest"] = code
    tmp = root / ".next"
    tmp.write_text(json.dumps(state), encoding="utf8")
    tmp.chmod(0o644)
    tmp.replace(index)
    for old in remove:
        if type(old) is int and old > 0 and old not in state["builds"]:
            shutil.rmtree(root / str(old))
    return state


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=DEFAULT)
    actions = parser.add_mutually_exclusive_group(required=True)
    actions.add_argument("--publish", type=Path)
    actions.add_argument("--withdraw", type=int)
    args = parser.parse_args()
    with transaction(args.root):
        print(change(args.root, source=args.publish, withdraw=args.withdraw))


if __name__ == "__main__":
    main()
