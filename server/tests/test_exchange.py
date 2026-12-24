import io
import json
import os
import zipfile
from pathlib import Path

import pytest
from conftest import family
from test_catalog import defaults


def upload(client, raw, name="test.md", decision=None, rename=None):
    web, h, _ = client
    fields = {"decision": json.dumps(decision)} if decision else {}
    if rename:
        fields["confirmed_name"] = rename
    return web.post(
        "dish-imports/" + ("commit" if decision else "preview"),
        files={"file": (name, raw, "text/markdown")},
        data=fields,
        headers=h,
    )


def decide(info):
    hits = info["matches"]
    d = hits[0]["dish"] if hits else {}
    return {
        "content_digest": info["content_digest"],
        "parser_version": info["parser_version"],
        "action": "update"
        if hits
        else "create"
        if info["kind"] == "recipe"
        else "create_dish_only",
        "confirmed_name": info["suggested_name"],
        "matched_ids": [m["dish"]["id"] for m in hits],
        "target_id": d.get("id"),
        "rev": d.get("rev"),
    }


def export(c, ids):
    return c.post("dish-exports", json={"dish_ids": ids, "format": "markdown"})


old = """\ufeff---\r
title: 豆腐
permalink: /abc
tags: [嫩, 快手, 快手]
custom: {year: 2024}
---
## 步骤
1. **烹饪** 焯水
## 历史记录
::: timeline
- v1
  初版
- v2
  time=2020-01-02 type=important
  - 更嫩
:::
## 参考资料
@[bilibili](BV1vE411h7VP)
## 自定义
- 保留未知内容
""".encode()


def test_archive(kitchen):
    web, _, phone = kitchen
    assert (
        web.post("dish-imports/preview", files={"file": ("a.md", old)}).status_code
        == 403
    )
    info = upload(kitchen, old).json()
    assert info["history"][1]["date_text"] == "2020-01-02"
    assert info["history"][0]["date_text"] is None
    assert phone.get("dishes").json()["items"] == []
    d = decide(info)
    assert upload(kitchen, old + b" ", decision=d).status_code == 409
    r = upload(kitchen, old, decision=d)
    assert r.status_code == 201, r.text
    path = "dishes/1"
    item = phone.get(path).json()
    assert len(item["tags"]) == 2
    assert "保留未知内容" in item["recipe"]["markdown"]
    assert (
        phone.get(path + "/imports").json()["items"][0]["metadata"]["custom"]["year"]
        == "2024"
    )
    assert phone.get(path + "/imports/1/original").content == old
    assert phone.get("dishes/2/imports/1/original").status_code == 404
    changed = old.replace(b"v1\n", b"v3\n")
    choice = decide(upload(kitchen, changed).json())
    md = "# 豆腐\n## 做法\n1. 煎"
    assert (
        phone.put(
            path,
            json={
                **defaults,
                "tag_ids": [t["id"] for t in item["tags"]],
                "is_listed": True,
                "rev": 1,
                "markdown": md,
            },
        ).status_code
        == 200
    )
    assert upload(kitchen, changed, decision=choice).status_code == 409
    assert upload(kitchen, old, decision=d).json()["outcome"] == "skipped"
    assert export(phone, ["1"]).content == md.encode()
    pending = b"# " + "豆腐".encode()
    assert (
        upload(
            kitchen, pending, decision=decide(upload(kitchen, pending).json())
        ).status_code
        == 200
    )
    assert export(phone, ["1"]).content == md.encode()
    result = upload(
        kitchen, changed, decision=decide(upload(kitchen, changed).json())
    ).json()
    assert result["outcome"] == "updated" and result["dish"]["is_listed"]
    assert len(result["dish"]["tags"]) == 2
    assert phone.get(path + "/imports?limit=1").json()["next_cursor"] == "3"


def test_conflicts(kitchen):
    _, _, phone = kitchen
    for raw in [old, b"# soup"]:
        assert (
            upload(
                kitchen, raw, decision=decide(upload(kitchen, raw).json())
            ).status_code
            == 201
        )
    ambiguous = old.replace("豆腐".encode(), b"soup")
    info = upload(kitchen, ambiguous).json()
    assert len(info["matches"]) == 2
    assert upload(kitchen, ambiguous, decision=decide(info)).status_code == 409
    other = b"# soup\n## steps\n1. test"
    renamed = upload(kitchen, other, rename="new").json()
    assert not renamed["matches"]
    assert upload(kitchen, other, decision=decide(renamed)).status_code == 201
    assert len(phone.get("dishes").json()["items"]) == 3


def test_recheck_and_safe_exports(kitchen):
    web, _h, phone = kitchen
    a = b"# A/B\n## \xe5\x81\x9a\xe6\xb3\x95\n1. example"
    b = b"# A:B"
    d = decide(upload(kitchen, a).json())
    assert (
        upload(kitchen, a, decision={**d, "parser_version": "old"}).status_code == 409
    )
    assert upload(kitchen, a, decision=d).status_code == 201
    assert (
        upload(kitchen, b, decision=decide(upload(kitchen, b).json())).status_code
        == 201
    )
    archive = zipfile.ZipFile(io.BytesIO(export(phone, ["1", "2"]).content))
    assert len(set(archive.namelist())) == 2
    assert all("/" not in path for path in archive.namelist())
    assert export(phone, ["1", "1"]).status_code == 422
    assert export(phone, ["1", "3"]).status_code == 404
    assert export(web, ["1"]).status_code == 403
    phone.headers.clear()
    assert phone.get("dishes/1/imports/1/original").status_code == 401


def test_invalid(kitchen):
    for raw in [
        b"\xff",
        b"---\ntitle: [\n---",
        b"---\ntitle: a\ntitle: b\n---",
        b"---\nx: &a [*a]\n---",
    ]:
        assert upload(kitchen, raw).json()["kind"] == "invalid"
    assert upload(kitchen, b"x" * 1048577).status_code == 413
    assert upload(kitchen, old, "a.txt").status_code == 415
    assert upload(kitchen, old, "ReadMe.md").json()["kind"] == "template"


@pytest.mark.skipif(os.getenv("TFT_PRIVATE_RECIPES") != "1", reason="local opt-in only")
def test_local_roundtrip(kitchen, tmp_path):
    files = list(
        (Path(__file__).resolve().parents[2] / "examples/recipes").glob("*.md")
    )
    assert len(files) == 16
    phone = kitchen[2]
    previews = [(f, upload(kitchen, f.read_bytes(), f.name).json()) for f in files]
    assert phone.get("dishes").json()["items"] == []
    assert sum(bool(p["history"]) for _, p in previews) == 13
    assert sum(bool(p["metadata"].get("tags")) for _, p in previews) == 14
    assert (
        sum(bool(p["history"] and p["history"][0]["date_text"]) for _, p in previews)
        == 11
    )
    assert (
        sum(
            len(p["preview"]["content"]["sources"]) for _, p in previews if p["preview"]
        )
        == 12
    )
    by_name = {p["suggested_name"]: p for _, p in previews if p["preview"]}
    wings = by_name["可乐鸡翅"]
    assert not wings["history"][0]["date_text"]
    assert len(wings["preview"]["content"]["preparation"]) == 3
    assert len(wings["preview"]["content"]["steps"]) == 5
    onion = by_name["洋葱炒鸡蛋"]["preview"]["content"]
    assert (len(onion["preparation"]), len(onion["steps"]), len(onion["tips"])) == (
        3,
        6,
        4,
    )
    assert len(by_name["洋葱炒鸡蛋"]["metadata"]["tags"]) == 2
    assert not by_name["豆角焖面"]["preview"]["content"]["tips"]
    soup = {
        item["name"]: item["amount"]
        for group in by_name["虾仁三鲜汤"]["preview"]["content"]["ingredient_groups"]
        for item in group["items"]
    }
    assert soup["姜"] == soup["鸡精"] == "5g" and "鸡蛋" not in soup
    assert len(by_name["红烧猪蹄"]["history"][0]["raw"]) > 60
    assert (
        by_name["红烧猪蹄"]["preview"]["content"]["sources"][0]["provider"]
        == "xiachufang"
    )
    assert by_name["清炒酸辣土豆丝"]["kind"] == "dish_only"
    saved = {}
    for f, p in sorted(previews, key=lambda pair: pair[1]["kind"] == "dish_only"):
        if p["kind"] == "template":
            continue
        if p["kind"] == "dish_only":
            assert len(phone.get("dishes").json()["items"]) == 14
        raw = f.read_bytes()
        result = upload(kitchen, raw, f.name, decide(p))
        assert result.status_code == 201
        data = result.json()
        i = data["dish"]["id"]
        path = "dishes/" + i
        assert (
            phone.get(path + "/imports/" + data["import_id"] + "/original").content
            == raw
        )
        assert upload(kitchen, raw, f.name, decide(p)).json()["outcome"] == "skipped"
        saved[i] = phone.get(path).json()
    assert len(phone.get("dishes").json()["items"]) == 15
    assert sum(d["has_steps"] for d in saved.values()) == 14
    archive = zipfile.ZipFile(io.BytesIO(export(phone, list(saved)).content))
    assert len(archive.namelist()) == 15
    (tmp_path / "second").mkdir()
    with family(tmp_path / "second") as other:
        for filename in archive.namelist():
            raw = archive.read(filename)
            info = upload(other, raw, filename).json()
            r = upload(other, raw, filename, decide(info))
            assert r.status_code == 201
            item = other[2].get("dishes/" + r.json()["dish"]["id"]).json()
            original = next(d for d in saved.values() if d["name"] == item["name"])
            assert item["recipe"] == original["recipe"]
