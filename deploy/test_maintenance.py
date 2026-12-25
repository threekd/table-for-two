"""Failure and retention checks without a daemon, storage provider or clock changes."""

import json
import tempfile
import unittest
from datetime import UTC, datetime, timedelta
from pathlib import Path
from unittest.mock import Mock, patch
from zipfile import ZipFile

import tft
import tft_maintenance as m
from tft_remote import Repository


class MaintenanceTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.state = {"install_id": "a", "instance_key": "bound"}
        self.folder = self.root / "backups" / ("a" * 32)
        self.folder.mkdir(parents=True)
        self.path = self.folder / "snapshot.zip"
        self.path.write_bytes(b"archive")
        self.row = {
            "created": m.now(),
            "install": "a",
            "size": 7,
            "sha256": tft.checksum(self.path),
        }
        tft.save(self.folder, self.row, "record.json")

    def test_low_space_does_not_stop(self):
        with (
            patch.object(tft, "live"),
            patch.object(
                tft, "managed", return_value={"Id": "id", "State": {"Running": True}}
            ),
            patch.object(m, "usage", return_value=(200, 1000, 999, 1)),
            patch.object(m, "docker") as docker,
        ):
            with self.assertRaisesRegex(ValueError, "Insufficient"):
                m.backup(self.root, self.state)
            docker.assert_not_called()
            self.assertFalse((self.root / m.MARKER).exists())

    def test_retention_preserves_pending_and_foreign(self):
        rows = [
            (
                i,
                {
                    "created": f"2026-01-{i:02}T12:00:00+00:00",
                    "verified": "ok",
                    "repository": "a",
                },
            )
            for i in range(1, 11)
        ]
        rows[0][1].pop("verified")
        rows[1][1]["repository"] = "other"
        self.assertEqual(list(m.retention(rows, "a")), [3])

    def test_failed_readback_then_retry(self):
        old = {"created": "previous"}
        tft.save(self.root, old, "last-remote.json")
        repo = Mock()
        repo.identity.return_value = "test"
        repo.upload.return_value = "snapshot"
        repo.download.side_effect = ValueError("corrupt")
        with self.assertRaisesRegex(ValueError, "corrupt"):
            m.sync(self.root, self.state, repo)
        self.assertEqual(m.read(self.root / "last-remote.json"), old)
        repo.retain.assert_not_called()
        self.assertEqual(m.assess(self.root, self.state)["pending"], 1)
        repo.download.side_effect = None
        m.sync(self.root, self.state, repo)
        m.sync(self.root, self.state, repo)
        self.assertEqual(repo.upload.call_count, 2)
        self.assertEqual(m.assess(self.root, self.state)["pending"], 0)

    def test_corrupt_manifest(self):
        with ZipFile(self.path, "w") as z:
            z.writestr("family.sqlite3", "bad")
            z.writestr(
                "manifest.json",
                json.dumps({"format": 1, "sha256": {"family.sqlite3": "wrong"}}),
            )
        with self.assertRaisesRegex(ValueError, "integrity"):
            m.verify(self.path)

    def test_credential_in_url_rejected(self):
        tft.save(
            self.root,
            {
                "RESTIC_REPOSITORY": "s3:https://user:pwd@example.com/bucket",
                "AWS_ACCESS_KEY_ID": "a",
                "AWS_SECRET_ACCESS_KEY": "b",
                "AWS_DEFAULT_REGION": "auto",
            },
            "remote.json",
        )
        key = self.root / "restic.pass"
        key.write_bytes(b"x" * 40)
        key.chmod(0o600)
        with self.assertRaisesRegex(ValueError, "HTTPS"):
            Repository(self.root)

    def test_recover_ignores_stopped_and_changed(self):
        with (
            patch.object(m, "docker") as docker,
            patch.object(tft, "managed", return_value={"Id": "other"}),
        ):
            m.recover(self.root, self.state)
            tft.save(self.root, {"cid": "old", "install": "a"}, m.MARKER)
            with self.assertRaisesRegex(ValueError, "changed"):
                m.recover(self.root, self.state)
            docker.assert_not_called()

    def test_health_thresholds_and_reset(self):
        self.assertTrue(m.stale((datetime.now(UTC) - timedelta(hours=27)).isoformat()))
        self.assertFalse(m.stale(m.now()))
        with (
            patch.object(tft, "check_host"),
            patch.object(tft, "live"),
            patch.object(tft, "managed", return_value={"Id": "id"}),
            patch.object(m, "usage", return_value=(1, 100, 90, 10)),
            patch.object(m.shutil, "disk_usage", return_value=(100, 80, 20)),
            patch.object(m, "probe", side_effect=[OSError(), OSError(), OSError(), 13]),
            patch("builtins.print"),
        ):
            for n in (1, 2, 3, 0):
                with self.assertRaisesRegex(ValueError, "alert"):
                    m.health(self.root, self.state)
                health = m.read(self.root / "health.json")
                self.assertEqual(health["failures"], n)
                self.assertEqual("check service and HTTPS" in health["alerts"], n == 3)
                self.assertIn("host warning >=80%", health["alerts"])
                self.assertIn("volume critical >=90%", health["alerts"])
                self.assertEqual("renew TLS certificate" in health["alerts"], n == 0)
