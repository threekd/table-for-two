"""Encrypted S3 snapshots. Keep secrets and backend diagnostics out of argv and logs."""

import json
import os
import re
import subprocess

from tft import checksum, require

IMAGE = "restic/restic@sha256:39d9072fb5651c80d75c7a811612eb60b4c06b32ffe87c2e9f3c7222e1797e76"
SOURCE = "/source/snapshot.zip"
KEYS = {
    "RESTIC_REPOSITORY",
    "AWS_ACCESS_KEY_ID",
    "AWS_SECRET_ACCESS_KEY",
    "AWS_DEFAULT_REGION",
}


class Repository:
    def __init__(self, base, network="bridge"):
        secret = base / "restic.pass"
        config = base / "remote.json"
        for path in (secret, config):
            require(
                path.is_file()
                and not path.is_symlink()
                and (os.name == "nt" or not path.stat().st_mode & 0o077),
                "Missing or unsafe remote.json/restic.pass (0600 required)",
            )
        try:
            self.config = json.loads(config.read_text(encoding="utf8"))
            require(
                isinstance(self.config, dict)
                and self.config.keys() == KEYS
                and all(isinstance(v, str) and v.strip() for v in self.config.values()),
                "Invalid remote settings",
            )
            require(
                len(secret.read_bytes().strip()) >= 24,
                "Use a long random repository password",
            )
        except (UnicodeError, json.JSONDecodeError):
            raise ValueError("Invalid remote settings") from None
        uri = self.config["RESTIC_REPOSITORY"]
        require(
            re.fullmatch(
                r"s3:https://[a-zA-Z0-9.-]+(:[0-9]+)?/[a-z0-9.-]+(/[a-zA-Z0-9_-]+)*",
                uri,
            )
            or (
                network.startswith("tft19-")
                and uri == "s3:http://storage:5000/tft-test"
            ),
            "Use a dedicated HTTPS S3 bucket",
        )
        self.options = [
            "--network",
            network,
            "-v",
            f"{secret}:/key:ro",
            "-e",
            "RESTIC_PASSWORD_FILE=/key",
        ]
        for key in sorted(KEYS):
            self.options.extend(["-e", key])

    def run(self, action, *args, source=None, out=None):
        mount = ["-v", f"{source}:/source:ro"] if source else []
        try:
            result = subprocess.run(
                [
                    "docker",
                    "run",
                    "--rm",
                    "--pull=never",
                    *self.options,
                    *mount,
                    IMAGE,
                    "--no-cache",
                    action,
                    *args,
                ],
                env={**os.environ, **self.config},
                stdout=out or subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                timeout=3600,
                check=False,
            )
        except subprocess.TimeoutExpired:
            raise RuntimeError(
                f"restic {action} timed out; inspect running jobs"
            ) from None
        require(
            result.returncode == 0,
            f"restic {action} failed; check image, network, repository, credentials and space",
        )
        return result.stdout

    def identity(self):
        return json.loads(self.run("cat", "config"))["id"]

    def upload(self, folder, row):
        data = self.run(
            "backup",
            "--json",
            "--host",
            row["install"],
            "--tag",
            "tft",
            "--tag",
            row["sha256"],
            "--time",
            row["created"][:19].replace("T", " "),
            SOURCE,
            source=folder,
        )
        short = json.loads(data.splitlines()[-1])["snapshot_id"]
        matches = [
            s
            for s in self.list(row["install"])
            if s["id"].startswith(short) and row["sha256"] in s["tags"]
        ]
        require(len(matches) == 1, "Cannot identify uploaded snapshot")
        return matches[0]["id"]

    def list(self, host=None):
        filters = ["--host", host] if host else []
        return json.loads(self.run("snapshots", "--json", "--tag", "tft", *filters))

    def download(self, snapshot, dest, digest):
        require(re.fullmatch("[0-9a-f]{64}", snapshot), "Use a full snapshot ID")
        with dest.open("xb") as target:
            self.run("dump", snapshot, SOURCE, out=target)
        require(checksum(dest) == digest, "Downloaded checksum mismatch")

    def retain(self, host):
        self.run(
            "forget",
            "--host",
            host,
            "--tag",
            "tft",
            "--keep-daily",
            "14",
            "--keep-weekly",
            "4",
            "--prune",
        )
