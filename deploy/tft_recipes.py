"""Plan B: transfer only current Markdown and menu visibility, never the family DB."""

import hashlib
import json
import os
import sqlite3
import tempfile
import unicodedata
import zipfile
from contextlib import closing
from urllib.parse import urlencode


def digest(data):
    return hashlib.sha256(data).hexdigest()


def export_recipes(database, destination):
    # A read transaction gives all rows the same snapshot. No SQLite copy on disk.
    with closing(
        sqlite3.connect(database.resolve().as_uri() + "?mode=ro", uri=True)
    ) as db:
        db.execute("BEGIN")
        if db.execute("SELECT version_num FROM alembic_version").fetchall() not in ([("004",)], [("005",)], [("006",)], [("007",)], [("008",)], [("009",)], [("010",)]):
            raise ValueError("Expected the 004, 005, 006, 007, 008, 009 or 010 database")
        rows = db.execute("""SELECT r.markdown, d.is_listed FROM recipes r
                           JOIN dishes d ON d.id=r.dish_id ORDER BY d.id""").fetchall()
    if not rows:
        raise ValueError("No recipes found")
    # Numeric filenames keep dish names out of directory listings.
    with tempfile.TemporaryFile() as temp:
        with zipfile.ZipFile(temp, "w") as archive:
            entries = []
            for i, (markdown, listed) in enumerate(rows, 1):
                data = markdown.encode()
                if len(data) > 1024**2:
                    raise ValueError(f"Recipe {i} exceeds 1 MiB")
                archive.writestr(f"{i:05}.md", data)
                entries.append({"sha256": digest(data), "listed": bool(listed)})
            archive.writestr(
                "recipes.json", json.dumps({"format": 1, "recipes": entries})
            )
        temp.seek(0)
        raw = temp.read()
    if len(raw) > 128 * 1024**2:
        raise ValueError("Recipe archive exceeds 128 MiB")
    with os.fdopen(
        os.open(destination, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600), "wb"
    ) as file:
        file.write(raw)
    return len(rows), digest(raw)


def read_recipes(path, expected):
    if path.stat().st_size > 128 * 1024**2:
        raise ValueError("Recipe archive exceeds 128 MiB")
    with path.open("rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != expected:
            raise ValueError("Recipe archive checksum mismatch")
        with zipfile.ZipFile(f) as z:
            if any(
                i.compress_type != zipfile.ZIP_STORED or i.file_size > 1024**2
                for i in z.infolist()
            ):
                raise ValueError("Unexpected recipe archive format")
            manifest = json.loads(z.read("recipes.json"))
            entries = manifest["recipes"]
            if (
                manifest["format"] != 1
                or not entries
                or z.namelist()
                != [*(f"{i:05}.md" for i in range(1, len(entries) + 1)), "recipes.json"]
            ):
                raise ValueError("Unexpected recipe files")
            result = []
            for i, item in enumerate(entries, 1):
                raw = z.read(f"{i:05}.md")
                if digest(raw) != item["sha256"] or not isinstance(
                    item["listed"], bool
                ):
                    raise ValueError(f"Invalid recipe {i}")
                result.append({"markdown": raw.decode(), "is_listed": item["listed"]})
            return result


def inventory(api):
    cursor = None
    items = {}
    while True:
        query = {"limit": 100}
        if cursor:
            query["cursor"] = cursor
        page = api("dishes?" + urlencode(query))
        for item in page["items"]:
            detail = api("dishes/" + item["id"])
            items[item["name"]] = {
                "markdown": (detail.get("recipe") or {}).get("markdown"),
                "is_listed": detail["is_listed"],
            }
        cursor = page["next_cursor"]
        if not cursor:
            return items


def migrate(api, recipes, apply=False):
    # Validate the entire set before the first write. Never update a remote dish.
    wanted = {}
    seen = set()
    for i, row in enumerate(recipes, 1):
        preview = api("recipe-previews", {"markdown": row["markdown"]})
        name = preview["name"]
        key = unicodedata.normalize("NFKC", name or "").strip().casefold()
        if not preview["can_save"] or not key or key in seen:
            raise ValueError(f"Recipe {i} is invalid or duplicated")
        seen.add(key)
        wanted[name] = row
    existing = inventory(api)
    if any(wanted.get(k) != v for k, v in existing.items()):
        raise ValueError("Target contains unrelated or changed dishes; no overwrite")
    todo = [v for k, v in wanted.items() if k not in existing]
    if apply:
        for row in todo:
            api("dishes", row)
        if inventory(api) != wanted:
            raise ValueError("Read-back mismatch; inspect before resuming")
    return len(existing), len(todo)
