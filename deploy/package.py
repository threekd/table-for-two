"""Assemble local release files from an exported Docker image and signed APK."""

import hashlib
import json
import tarfile
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / ".local/release-021"
NAME = "table-for-two-0.2.1"


def sha(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def sums(files):
    return "".join(f"{sha(f)}  {f.name}\n" for f in files)


def main():
    image = OUT / f"{NAME}-linux-amd64.tar"
    apk = ROOT / ".local/android-release/0.2.1+19/Table-for-Two-0.2.1-19.apk"
    with tarfile.open(image) as t:
        (entry,) = json.load(t.extractfile("manifest.json"))
        if "table-for-two:0.2.1" not in entry["RepoTags"]:
            raise ValueError("Wrong image")
        raw = t.extractfile(entry["Config"]).read()
        config = json.loads(raw)
        if (config["os"], config["architecture"]) != ("linux", "amd64"):
            raise ValueError("Wrong platform")
        web = {}
        with tarfile.open(fileobj=t.extractfile(entry["Layers"][-3])) as layer:
            for item in layer:
                if item.isfile() and item.name.startswith("srv/public/"):
                    name = item.name.removeprefix("srv/public/")
                    digest = hashlib.file_digest(
                        layer.extractfile(item), "sha256"
                    ).hexdigest()
                    if sha(ROOT / "web/dist" / name) != digest:
                        raise ValueError("Web build mismatch")
                    web[name] = digest
        if "index.html" not in web:
            raise ValueError("Missing web build")
    manifest = OUT / "release.json"
    locks = [
        "server/uv.lock",
        "mobile/pubspec.lock",
        "web/pnpm-lock.yaml",
        "contracts/openapi.json",
    ]
    record = {
        "release": "0.2.1",
        "image_id": "sha256:" + hashlib.sha256(raw).hexdigest(),
        "api": 1,
        "schema": "005",
        "parser": "1",
        "android_build": 19,
        "android_signature": "release",
        "web_files_sha256": web,
        "sha256": {
            str(p.relative_to(ROOT).as_posix()): sha(p)
            for p in (ROOT / x for x in locks)
        },
    }
    record["sha256"].update({f.name: sha(f) for f in (apk, image)})
    manifest.write_text(json.dumps(record, indent=2) + "\n", encoding="utf8")
    deploy = ROOT / "deploy"
    payload = [
        image,
        manifest,
        *(
            deploy / name
            for name in (
                "compose.yaml",
                ".env.example",
                "backup.sh",
                "nginx-location.conf",
                "README.md",
            )
        ),
    ]
    bundle = OUT / f"{NAME}-ubuntu-amd64.zip"
    with ZipFile(bundle, "w", ZIP_DEFLATED, compresslevel=3) as z:
        for file in payload:
            z.write(file, "deploy/" + file.name)
        z.writestr("deploy/SHA256SUMS", sums(payload))
    with ZipFile(bundle) as z:
        for line in z.read("deploy/SHA256SUMS").decode().splitlines():
            expected, name = line.split("  ")
            with z.open("deploy/" + name) as f:
                if hashlib.file_digest(f, "sha256").hexdigest() != expected:
                    raise ValueError("Bundle verification failed")
    (OUT / "SHA256SUMS").write_text(
        sums([apk, image, manifest, bundle]), encoding="ascii", newline="\n"
    )
    print(record["image_id"], bundle.name, bundle.stat().st_size)


if __name__ == "__main__":
    main()
