"""Disposable S3 emulator on a private Docker network, with synthetic data only."""

import base64
import http.client
import secrets
from unittest.mock import patch

import tft
import tft_maintenance as m
from tft_remote import Repository


def synthetic_media(port, token):
    png = base64.b64decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
    )
    body = (
        b'--tft19\r\nContent-Disposition: form-data; name="file"; filename="test.png"\r\nContent-Type: image/png\r\n\r\n'
        + png
        + b"\r\n--tft19--\r\n"
    )
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=15)
    try:
        connection.request(
            "POST",
            "/api/v1/media",
            body,
            {
                "Authorization": "Bearer " + token,
                "Content-Type": "multipart/form-data; boundary=tft19",
            },
        )
        assert connection.getresponse().status == 201
    finally:
        connection.close()


def exercise(base, token):
    state = m.read(base / "state.json")
    synthetic_media(state["port"], token)
    network = "tft19-" + secrets.token_hex(10)
    password = base / "restic.pass"
    password.write_text(secrets.token_hex(32))
    password.chmod(0o600)
    tft.save(
        base,
        {
            "RESTIC_REPOSITORY": "s3:http://storage:5000/tft-test",
            "AWS_DEFAULT_REGION": "us-east-1",
            "AWS_ACCESS_KEY_ID": "test",
            "AWS_SECRET_ACCESS_KEY": "test",
        },
        "remote.json",
    )
    remote = Repository(base, network)
    net = tft.docker("network", "create", "--internal", network)
    try:
        cid = tft.docker(
            "run",
            "--rm",
            "-d",
            "--pull=never",
            "--network",
            network,
            "--network-alias",
            "storage",
            "motoserver/moto:5.1.12",
        )
        try:
            remote.run("init")
            print("PASS S3 init")
            with patch.object(m, "snapshot", side_effect=InterruptedError):
                try:
                    m.backup(base, state)
                except InterruptedError:
                    pass
                else:
                    raise AssertionError
            tft.live(state)
            assert not m.inventory(base, state)
            print("PASS interrupted archive")
            m.backup(base, state)
            bad = Repository(base, network + "-offline")
            try:
                with patch.object(bad, "identity", return_value=remote.identity()):
                    m.sync(base, state, bad)
            except ValueError as err:
                assert "restic" in str(err)
            else:
                raise AssertionError
            assert m.assess(base, state)["pending"] == 1
            print("PASS offline queue")
            m.sync(base, state, remote)
            row = m.inventory(base, state)[0][1]
            assert row["verified"] and row["counts"]["media"] == 1
            latest = m.assess(base, state)
            key = password.read_bytes()
            password.write_text(secrets.token_hex(32))
            try:
                m.drill(base, state, remote, row["snapshot"])
            except ValueError as err:
                assert "restic snapshots" in str(err)
            else:
                raise AssertionError
            finally:
                password.write_bytes(key)
            assert latest == m.assess(base, state)
            print("PASS wrong key")
            m.drill(base, state, remote, row["snapshot"])
            tft.live(state)
            with patch.object(m, "probe", return_value=45):
                try:
                    m.health(base, state)
                except ValueError:
                    health = m.read(base / "health.json")
                    assert health["alerts"] == ["host warning >=80%"]
                assert not m.read(base / "health.json")["failed"]
            print("PASS verified restore, nonempty rejection, original service, health")
        finally:
            tft.docker("stop", cid)
    finally:
        tft.docker("network", "rm", net)
