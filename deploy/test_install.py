"""Offline installer regression tests (no network or Docker required)."""

import hashlib
import io
import json
import sqlite3
import tarfile
import tempfile
import unittest
from contextlib import closing
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile

import tft
from tft_recipes import export_recipes, migrate, read_recipes


class InstallTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.base = self.root / "new"
        self.package = self.root / "release.zip"
        self.package.write_bytes(b"invalid package")
        self.manifest = {"image_id": "sha256:test"}
        self.args = (
            self.base,
            "tft",
            "table.example.com",
            18080,
            self.package,
            "expected",
        )
        self.rows = [
            {"markdown": "# 汤", "is_listed": True},
            {"markdown": "# 饭", "is_listed": False},
        ]

    def test_windows_cold_copy(self):
        db = self.root / "family.sqlite3"
        archive = self.root / "plan-b.zip"
        with closing(sqlite3.connect(db)) as c, c:
            c.executescript("""
            CREATE TABLE alembic_version(version_num TEXT);
            INSERT INTO alembic_version VALUES ('004');
            CREATE TABLE dishes(id INTEGER,is_listed INTEGER);
            CREATE TABLE recipes(dish_id INTEGER,markdown TEXT);
            INSERT INTO dishes VALUES(1,1),(2,0),(3,1);
            INSERT INTO recipes VALUES(1,'# 汤'),(2,'# 饭');
            CREATE TABLE users(secret TEXT);
            INSERT INTO users VALUES ('never-export-this');
            CREATE TABLE wishes(note TEXT);
            INSERT INTO wishes VALUES ('never-export-this');
            """)
        before = db.read_bytes()
        count, sha = export_recipes(db, archive)
        self.assertEqual(count, 2)
        self.assertEqual(before, db.read_bytes())
        self.assertEqual(read_recipes(archive, sha), self.rows)
        self.assertNotIn(b"never-export-this", archive.read_bytes())
        with ZipFile(archive) as z:
            self.assertEqual(z.namelist(), ["00001.md", "00002.md", "recipes.json"])
        with self.assertRaises(FileExistsError):
            export_recipes(db, archive)
        with self.assertRaisesRegex(ValueError, "checksum"):
            read_recipes(archive, "bad")

    def test_bad_domain(self):
        for name in (
            "https://table.example.com",
            "x.example/path",
            "x.example\nimport a",
            "127.0.0.1",
            "x..test",
            "*.test",
        ):
            with self.assertRaises(ValueError):
                tft.check_domain(name)

    def test_oci_manifest_must_reference_release_config(self):
        config = "sha256:" + "a" * 64
        raw = json.dumps({"config": {"digest": config}}).encode()
        digest = hashlib.sha256(raw).hexdigest()
        index = json.dumps({"manifests": [{"digest": "sha256:" + digest}]}).encode()
        archive = self.root / tft.TAR
        with tarfile.open(archive, "w") as tar:
            for path, content in (
                ("index.json", index),
                ("blobs/sha256/" + digest, raw),
            ):
                info = tarfile.TarInfo(path)
                info.size = len(content)
                tar.addfile(info, io.BytesIO(content))
        data = {
            "release": tft.VERSION,
            "image_id": config,
            "sha256": {tft.TAR: tft.checksum(archive)},
        }
        self.assertTrue(tft.matches_image(config, data, archive))
        self.assertTrue(tft.matches_image("sha256:" + digest, data, archive))
        self.assertFalse(tft.matches_image("sha256:" + "f" * 64, data, archive))
        data["image_id"] = "sha256:" + "b" * 64
        self.assertFalse(tft.matches_image("sha256:" + digest, data, archive))
        archive.write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "archive changed"):
            tft.matches_image("sha256:" + digest, data, archive)

    def test_bad_release(self):
        with self.assertRaisesRegex(ValueError, "checksum"):
            tft.bundle(self.package, "bad")
        self.assertFalse(self.base.exists())

    def test_interrupted_install_does_not_resume_automatically(self):
        self.base.mkdir()
        tft.save(
            self.base,
            dict(
                project="tft",
                volume="tft_data",
                release=tft.VERSION,
                domain="table.example.com",
                port=18080,
                sha256="expected",
                phase="installing",
                **self.manifest,
            ),
        )
        with (
            patch.object(tft, "check_host"),
            patch.object(tft, "bundle", return_value=self.manifest),
            patch.object(tft, "docker") as docker,
        ):
            with self.assertRaisesRegex(ValueError, "Interrupted"):
                tft.install(*self.args, True)
            docker.assert_not_called()

    def test_existing_volume_is_not_adopted(self):
        with (
            patch.object(tft, "check_host"),
            patch.object(tft, "bundle", return_value=self.manifest),
            patch.object(tft, "port_free", return_value=True),
            patch.object(tft, "docker", side_effect=["", "other\ntft_data"]),
        ):
            with self.assertRaisesRegex(ValueError, "Existing volume"):
                tft.install(*self.args, True)
            self.assertFalse(self.base.exists())

    def test_wrong_image(self):
        with (
            patch.object(tft, "check_host"),
            patch.object(tft, "bundle", return_value=self.manifest),
            patch.object(tft, "port_free", return_value=True),
            patch.object(tft, "docker", side_effect=["", "", "wrong"]),
        ):
            with self.assertRaisesRegex(ValueError, "another image"):
                tft.install(*self.args, True)
            self.assertFalse(self.base.exists())

    def test_duplicate_before_any_create(self):
        def preview(path, data):
            self.assertEqual(path, "recipe-previews")
            return {"name": data["markdown"][2:], "can_save": True}

        with self.assertRaisesRegex(ValueError, "duplicated"):
            migrate(preview, [{"markdown": "# A"}, {"markdown": "# ａ"}], True)

    def test_proxy_config(self):
        self.assertIn("127.0.0.1:18080", tft.proxy_config("table.example.com", 18080))

    def test_load_missing_image(self):
        calls = []

        def docker(*args):
            calls.append(args)
            if args[0:2] == ("image", "inspect"):
                return self.manifest["image_id"]
            if args[0:2] == ("volume", "inspect"):
                state = json.loads((self.base / "state.json").read_text())
                return json.dumps({"tft.install": state["install_id"]})
            return ""

        def bundle(path, sha, dest=None):
            if dest:
                (dest / "nginx-location.conf").write_text("127.0.0.1:18080")
            return self.manifest

        with (
            patch.object(tft, "check_host"),
            patch.object(tft, "bundle", bundle),
            patch.object(tft, "port_free", return_value=True),
            patch.object(tft, "docker", docker),
            patch.object(tft, "run"),
            patch.object(tft, "live", return_value={"initialized": False}),
        ):
            tft.install(*self.args, True)
        self.assertTrue(any(cmd[:2] == ("image", "load") for cmd in calls))


if __name__ == "__main__":
    unittest.main()
