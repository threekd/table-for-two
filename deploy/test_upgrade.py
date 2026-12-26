"""Offline state-machine and data loss regression checks."""

import json
import sqlite3
import tempfile
import unittest
from contextlib import closing
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
from zipfile import ZipFile

import tft
import tft_maintenance as m
import tft_upgrade as u


class ChangeTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name)
        self.old = {
            "domain": "table.example.org",
            "port": 18080,
            "release": "0.2.0-rc.1",
            "install_id": "abc",
            "phase": "ready",
            "volume": "original",
        }
        self.new = dict(self.old, release=tft.VERSION)
        self.enterContext(patch.object(u, "GATES", self.base / "gate"))

    def state(self):
        return m.read(self.base / "state.json")

    def test_avatar_inventory(self):
        for operation in ("blocked", "stop", "populate", "publish", "trial"):
            self.enterContext(patch.object(u, operation, return_value=None))
        self.enterContext(patch.object(m, "backup", return_value="checkpoint"))
        before = dict(self.old, counts={"users": 2, "media": 6})
        self.enterContext(patch.object(u, "point", return_value=(None, None, before)))
        launch = self.enterContext(patch.object(u, "launch"))
        for users, avatars in [(2, 0), (2, 1), (1, 0)]:
            with self.subTest(users=users, avatars=avatars):
                launch.return_value = {
                    "schema": "007",
                    "counts": {"users": users, "media": 6, "avatar_presets": avatars},
                }
                if (users, avatars) == (2, 0):
                    u.change(self.base, self.old, self.new, "upgrade")
                else:
                    with self.assertRaisesRegex(ValueError, "Changed inventory"):
                        u.change(self.base, self.old, self.new, "upgrade")
                u.gate_path(self.old).unlink()

    def test_release_order(self):
        versions = ["0.2.0-rc.1", "0.2.0-rc.10", "0.2.0", "0.2.1", "0.10.0"]
        self.assertEqual(sorted(versions, key=u.version), versions)
        for unsafe in ("../../x", "latest", "0.02.0", "0.2.0-rc.0"):
            with self.assertRaises(ValueError):
                u.version(unsafe)

    def test_wrong_bundle_before_gate(self):
        package = self.base / "bad.zip"
        package.write_bytes(b"test")
        with self.assertRaisesRegex(ValueError, "checksum"):
            u.candidate(
                self.base,
                self.old,
                SimpleNamespace(version=tft.VERSION, bundle=package, sha256="wrong"),
            )
        self.assertFalse(u.gate_path(self.old).exists())

    def test_edit_with_same_count(self):
        def archive(name, text):
            db = self.base / (name + ".sqlite3")
            with closing(sqlite3.connect(db)) as conn:
                conn.execute("create table recipes(id integer primary key,body text)")
                conn.execute("insert into recipes values(1,?)", (text,))
                conn.commit()
            dest = self.base / (name + ".zip")
            with ZipFile(dest, "w") as z:
                z.write(db, "family.sqlite3")
                z.writestr("manifest.json", json.dumps({"sha256": {}}))
            return dest

        result = u.compare(archive("current", "private"), archive("target", "old"))
        self.assertEqual(result["recipes"]["replaced"], [(1,)])
        self.assertNotIn("private", str(result))

    def test_ssh_loss_during_backup_keeps_gate_after_reload(self):
        with (
            patch.object(u, "blocked"),
            patch.object(m, "backup", side_effect=KeyboardInterrupt),
            self.assertRaises(KeyboardInterrupt),
        ):
            u.change(self.base, self.old, self.new, "upgrade")
        job = self.state()
        self.assertEqual(job["stage"], "archiving")
        self.assertTrue(u.gate_path(self.old).exists())
        with (
            patch.object(tft, "check_host"),
            patch.object(u, "stop"),
            patch.object(
                tft, "managed", return_value={"Id": "old", "State": {"Running": False}}
            ),
            patch.object(u, "wait"),
            patch.object(u, "docker") as docker,
            patch.object(u, "blocked"),
            patch.object(m, "probe"),
        ):
            with self.assertRaisesRegex(ValueError, "confirmation"):
                u.execute(self.base, SimpleNamespace(action="cancel", confirm="other"))
            docker.assert_not_called()
            u.execute(self.base, SimpleNamespace(action="cancel", confirm=job["run"]))
            docker.assert_any_call("start", "old")
        self.assertEqual(self.state()["volume"], "original")
        self.assertFalse(u.gate_path(self.old).exists())

    def test_reboot_during_review_then_external_probe_failure(self):
        marker = u.gate_path(self.old)
        marker.parent.mkdir()
        marker.touch()
        job = {
            "phase": "maintenance",
            "run": "test",
            "stage": "review",
            "old": self.old,
            "new": self.new,
            "started": m.now(),
        }
        tft.save(self.base, job)
        with (
            patch.object(u, "blocked"),
            patch.object(
                tft, "managed", return_value={"Id": "new", "State": {"Running": False}}
            ),
            patch.object(u, "docker") as docker,
            patch.object(u, "wait"),
            patch.object(m, "probe", side_effect=[OSError(), 45]),
        ):
            with self.assertRaises(OSError):
                u.publish(self.base, self.state())
            docker.assert_any_call("start", "new")
            self.assertEqual(self.state()["stage"], "opening")
            with self.assertRaisesRegex(ValueError, "Possibly"):
                u.cancel(self.base, self.state())
            u.publish(self.base, self.state())
        self.assertEqual(self.state()["release"], self.new["release"])

    def test_local_only(self):
        self.assertFalse(m.enabled(self.base))
        rows = [
            (i, {"created": f"2026-01-{i:02}T00:00:00+00:00"}) for i in range(1, 11)
        ]
        rows[0][1]["checkpoint"] = True
        rows[1][1]["waiting"] = True
        self.assertEqual(list(m.retention(rows, None)), [3])
        (self.base / "remote.json").touch()
        self.assertTrue(m.enabled(self.base))
