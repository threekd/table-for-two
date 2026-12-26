import hashlib
import json
import runpy
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

change = runpy.run_path(
    str(Path(__file__).resolve().parents[2] / "deploy/android_channel.py")
)["change"]
base = "app-updates/android/"


def test_private_release(kitchen, monkeypatch, tmp_path):
    web, _, phone = kitchen
    root = tmp_path / "channel"
    root.mkdir()
    monkeypatch.setenv("TFT_ANDROID_RELEASES", str(root))
    assert web.get(base + "latest").status_code == 404
    src = tmp_path / "input"
    src.mkdir()
    data = b"abcde12345"
    (src / "app.apk").write_bytes(data)

    def publish(code):
        (src / "release.json").write_text(
            json.dumps(
                {
                    "version_name": "0.2.2",
                    "version_code": code,
                    "release_notes": ["更新"],
                    "sha256": hashlib.sha256(data).hexdigest(),
                }
            )
        )
        change(root, source=src)

    for n in range(20, 24):
        publish(n)
    assert not (root / "20").exists()
    assert [r["version_code"] for r in web.get(base + "releases").json()["items"]] == [
        23,
        22,
        21,
    ]
    url = base + "23/download"
    with TestClient(web.app, base_url=web.base_url) as anon:
        for path in (url, base + "latest", base + "releases"):
            assert anon.get(path).status_code == 401
    assert phone.get(base + "latest").json()["download_path"] == "/api/v1/" + url
    assert phone.get(url).content == data
    part = web.get(url, headers={"Range": "bytes=4-"})
    assert part.status_code == 206 and part.content == data[4:]
    assert web.get(url, headers={"Range": "bytes=40-"}).status_code == 416
    assert phone.get(base + "20/download").status_code == 404
    assert phone.get(base + "latest?abi=arm64-v8a").json()["abi"] is None
    assert phone.get(url + "?abi=arm64-v8a").status_code == 404
    change(root, withdraw=23)
    assert web.get(url).status_code == 404
    with pytest.raises(ValueError):
        publish(23)
    (src / "app.apk").write_bytes(b"bad")
    with pytest.raises(ValueError):
        publish(24)
    assert phone.get(base + "latest").json()["version_code"] == 22

    variant = b"arm64"
    (src / "app.apk").write_bytes(data)
    (src / "arm64-v8a.apk").write_bytes(variant)
    meta = json.loads((src / "release.json").read_bytes())
    meta["variants"] = {"arm64-v8a": hashlib.sha256(variant).hexdigest()}
    (src / "release.json").write_text(json.dumps(meta))
    change(root, source=src)
    latest = phone.get(base + "latest?abi=arm64-v8a").json()
    assert latest["file_size"] == len(variant)
    assert latest["sha256"] == meta["variants"]["arm64-v8a"]
    assert latest["download_path"].endswith("/24/download?abi=arm64-v8a")
    assert phone.get(base + "24/download").content == data
    assert phone.get(base + "24/download?abi=arm64-v8a", headers={"Range":"bytes=1-3"}).content == b"rm6"
    assert phone.get(base + "24/download?abi=invalid").status_code == 422
