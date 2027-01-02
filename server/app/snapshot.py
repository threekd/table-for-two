"""Offline volume snapshots. Binary archive on stdout/stdin, no raw SQL extraction."""

import hashlib
import json
import os
import re
import shutil
import sqlite3
import sys
from contextlib import closing
from datetime import UTC, datetime
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZIP_STORED, ZipFile

from app.core.settings import Settings
from app.db.validation import ADDITIONS, CURRENT, WRITING, schema, validate_meals
from app.modules.recipes.parser import VERSION
from app.serve import exclusive

FORMAT = 1
DATABASE = "family.sqlite3"
RELEASE = "0.4.10"
BASE_COUNTS = ("users", "dishes", "recipes", "media", "recipe_imports")
COUNT_TABLES = {
    "003": BASE_COUNTS,
    "004": BASE_COUNTS + ADDITIONS,
    "005": BASE_COUNTS + ADDITIONS,
    "006": BASE_COUNTS + ADDITIONS + WRITING,
    "007": BASE_COUNTS + ADDITIONS + WRITING + ("avatar_presets",),
    "008": BASE_COUNTS + ADDITIONS + WRITING + ("avatar_presets",),
    "009": BASE_COUNTS + ADDITIONS + WRITING + ("avatar_presets",),
    CURRENT: BASE_COUNTS + ADDITIONS + WRITING + ("avatar_presets",),
}


def checksum(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def inventory(path):
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)) as db:
        if (
            db.execute("PRAGMA integrity_check").fetchall() != [("ok",)]
            or db.execute("PRAGMA foreign_key_check").fetchone()
        ):
            raise ValueError("Database integrity check failed")
        revision = schema(db)
        if revision != "003":
            validate_meals(db)
        counts = {
            t: db.execute(f"SELECT count(*) FROM {t}").fetchone()[0]
            for t in COUNT_TABLES[revision]
        }
        keys = {
            k: size for k, size in db.execute("SELECT storage_key,byte_size FROM media")
        }
        if any(not re.fullmatch(r"[a-f0-9]{32}(?:\.alpha)?", k) for k in keys):
            raise ValueError("Invalid storage key")
        return {"schema": revision, "counts": counts}, keys


def backup(path, output):
    if not path.is_file() or path.is_symlink():
        raise ValueError("Missing database")
    # Keep cleanup writers out until every registered original has been archived.
    with closing(sqlite3.connect(path.as_uri() + "?mode=rw", uri=True)) as guard:
        guard.execute("BEGIN IMMEDIATE")
        _write_archive(path, output)


def _write_archive(path, output):
    with TemporaryDirectory(dir=path.parent) as temp:
        copy = Path(temp) / DATABASE
        with (
            closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)) as src,
            closing(sqlite3.connect(copy)) as dest,
        ):
            src.backup(dest)
        summary, keys = inventory(copy)
        files = {DATABASE: copy}
        for key, size in keys.items():
            original = path.with_suffix(".media") / key
            if (
                original.is_symlink()
                or original.parent.is_symlink()
                or not original.is_file()
                or original.stat().st_size != size
            ):
                raise ValueError("Missing or incomplete original")
            files["media/" + key] = original
        manifest = dict(
            summary,
            format=FORMAT,
            release=RELEASE,
            api=1,
            parser=VERSION,
            created=datetime.now(UTC).isoformat(),
            sha256={},
        )
        with ZipFile(output, "w", compression=ZIP_STORED) as archive:
            for name, file in files.items():
                manifest["sha256"][name] = checksum(file)
                archive.write(file, name)
            archive.writestr("manifest.json", json.dumps(manifest, sort_keys=True))


def restore(path, source):
    root = path.parent
    if any(root.iterdir()):
        raise ValueError("Restore requires an empty volume")
    with TemporaryDirectory(dir=root) as temp:
        stage = Path(temp)
        packed = stage / "incoming.zip"
        with packed.open("xb") as out:
            shutil.copyfileobj(source, out)
        with ZipFile(packed) as archive:
            names = archive.namelist()
            if len(names) != len(set(names)) or any(
                i.compress_type != ZIP_STORED for i in archive.infolist()
            ):
                raise ValueError("Unexpected archive format")
            manifest = json.loads(archive.read("manifest.json"))
            hashes = manifest["sha256"]
            if manifest["format"] != FORMAT or set(names) != {"manifest.json", *hashes}:
                raise ValueError("Invalid manifest")

            def unpack(name, dest):
                with archive.open(name) as src, dest.open("xb") as out:
                    shutil.copyfileobj(src, out)
                if checksum(dest) != hashes[name]:
                    raise ValueError("Checksum mismatch")

            dbfile = stage / DATABASE
            unpack(DATABASE, dbfile)
            summary, keys = inventory(dbfile)
            if any(manifest[k] != v for k, v in summary.items()) or set(hashes) != {
                DATABASE,
                *("media/" + k for k in keys),
            }:
                raise ValueError("Inventory mismatch")
            media = stage / "media"
            media.mkdir()
            for k, size in keys.items():
                name = "media/" + k
                if archive.getinfo(name).file_size != size:
                    raise ValueError("Invalid original size")
                unpack(name, media / k)
        # Old sessions and unconsumed grants must not come back after a rollback.
        with closing(sqlite3.connect(dbfile)) as db, db:
            db.execute("PRAGMA foreign_keys=ON")
            stamp = int(datetime.now(UTC).timestamp() * 1000)
            db.execute(
                "UPDATE sessions SET revoked_at=?,updated_at=? WHERE revoked_at IS NULL",
                (stamp, stamp),
            )
            db.execute(
                "UPDATE access_grants SET revoked_at=?,updated_at=? WHERE revoked_at IS NULL AND used_at IS NULL",
                (stamp, stamp),
            )
        media.rename(path.with_suffix(".media"))
        dbfile.rename(path)


def main():
    os.umask(0o077)
    path = Settings().db_path.resolve()
    with exclusive(path.parent):
        if sys.argv[1:] == ["backup"]:
            backup(path, sys.stdout.buffer)
        elif sys.argv[1:] == ["restore"]:
            restore(path, sys.stdin.buffer)
        else:
            raise SystemExit("Usage: python -m app.snapshot backup|restore")


if __name__ == "__main__":
    main()
