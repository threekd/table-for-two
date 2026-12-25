"""Prepare the local batch 08 debug release for the opt-in HTTP compatibility test."""

import hashlib
import json
import sys
import tarfile
import zipfile
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / ".local/release-08"
DEST = ROOT / ".local/rc08-for-16"


def checked(name):
    path = SOURCE / name
    manifest = json.loads((SOURCE / "release.json").read_bytes())
    assert manifest["android_build"] == 8
    with path.open("rb") as file:
        assert (
            hashlib.file_digest(file, "sha256").hexdigest() == manifest["sha256"][name]
        )
    return path


def prepare():
    # Only the three original project sources in our debug build are needed.
    with zipfile.ZipFile(checked("table-for-two-0.1.0-rc.1-debug.apk")) as apk:
        kernel = apk.read("assets/flutter_assets/kernel_blob.bin")
    for file in (
        "account/account_api.dart",
        "account/discovery.dart",
        "recipes/recipes.dart",
    ):
        relative = "mobile/lib/features/" + file
        marker = ("/" + relative).encode()
        start = kernel.index(marker)
        pos = start + len(marker)
        # This build stores each source string with a two-byte UInt30 length.
        size = int.from_bytes(kernel[pos : pos + 2], "big") - 0x8000
        assert 0 < size < 16384
        body = kernel[pos + 2 : pos + 2 + size]
        assert body.startswith(b"import ") and body.rstrip().endswith((b"}", b"});"))
        target = DEST / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(body)

    with tarfile.open(checked("table-for-two-0.1.0-rc.1-linux-amd64.tar")) as image:
        layers = json.load(image.extractfile("manifest.json"))[0]["Layers"]
        for layer in layers[-2:]:
            with tarfile.open(fileobj=image.extractfile(layer)) as files:
                for item in files:
                    path = PurePosixPath(item.name)
                    if not item.isfile() or not item.name.startswith(
                        ("srv/app/", "srv/migrations/")
                    ):
                        continue
                    assert ".." not in path.parts
                    target = DEST / "server" / path.relative_to("srv")
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes(files.extractfile(item).read())

    sys.path.insert(0, str(DEST / "server"))
    from app.main import app

    old = app.openapi()
    snapshot = (
        json.dumps(old, indent=2, ensure_ascii=False, sort_keys=True) + "\n"
    ).encode()
    manifest = json.loads((SOURCE / "release.json").read_bytes())
    assert (
        hashlib.sha256(snapshot).hexdigest()
        == manifest["sha256"]["contracts/openapi.json"]
    )
    new = json.loads((ROOT / "contracts/openapi.json").read_bytes())

    def operations(spec):
        return {
            (path, method)
            for path, row in spec["paths"].items()
            for method in row
            if method in {"get", "put", "post", "patch", "delete"}
        }

    before = operations(old)
    assert len(before) == 40
    # W03 retires one Web-only operation. The Android client never used it.
    retired = {("/api/v1/tags/{item_id}/merge", "post")}
    assert before - operations(new) == retired, before - operations(new)
    print("39 batch 08 operations remain available. Tag merge was retired in W03.")


if __name__ == "__main__":
    prepare()
