import json
import sqlite3
from contextlib import closing
from io import BytesIO
from zipfile import ZipFile

import pytest
from conftest import family
from fastapi.testclient import TestClient
from PIL import Image
from sqlalchemy import event, false, null, select, text
from test_catalog import defaults
from test_exchange import decide, old, upload

from app.core.settings import Settings
from app.db.database import database, migrate, transaction
from app.db.schema_002 import dishes
from app.db.validation import ADDITIONS, BASE, schema
from app.main import create_app
from app.modules.media import cleanup
from app.modules.media.routes import detach, wish_cover
from app.snapshot import backup, inventory, restore


def structure(path):
    with closing(sqlite3.connect(path)) as db:
        return dict(
            db.execute(
                "SELECT name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'"
            )
        )


def original_rows(path):
    with closing(sqlite3.connect(path)) as db:
        return {
            t: db.execute(
                f"SELECT {'id,created_at,updated_at,name,name_key,rev' if t == 'tags' else ','.join(dishes.c.keys()) if t == 'dishes' else '*'} FROM {t} ORDER BY rowid"
            ).fetchall()
            for t in BASE
        }


def picture(phone):
    stream = BytesIO()
    Image.new("RGB", (20, 20)).save(stream, "PNG")
    result = phone.post("media", files={"file": ("demo.png", stream.getvalue())})
    assert result.status_code == 201
    return int(result.json()["id"]), stream.getvalue()


def test_upgrade_and_legacy_archive(tmp_path, monkeypatch):
    with family(tmp_path, "003") as clients:
        admin, _, phone = clients
        path = phone.app.state.settings.db_path
        engine = phone.app.state.engine
        # Only the old dish projection exists when seeding a pre-004 family.
        with monkeypatch.context() as legacy:
            legacy.setattr(
                "app.modules.catalog.routes.with_favorite",
                lambda _: select(
                    dishes, false().label("is_favorite"), false().label("is_simple")
                ),
            )
            legacy.setattr("app.modules.catalog.routes.is_simple", lambda *_: False)
            legacy.setattr("app.modules.catalog.routes.tag_position", null())
            info = upload(clients, old).json()
            assert upload(clients, old, decision=decide(info)).status_code == 201
        media_id, data = picture(phone)
        with engine.begin() as conn:
            conn.exec_driver_sql("UPDATE dishes SET cover_id=?", (media_id,))
            conn.exec_driver_sql("UPDATE media SET bound_at=created_at")
        before = original_rows(path)
        assert len(before) == 11 and len(before["sessions"]) == 2
        archive = BytesIO()
        backup(path, archive)
        with ZipFile(archive) as z:
            manifest = json.loads(z.read("manifest.json"))
            assert manifest["schema"] == "003"
            assert manifest["counts"] == {
                "users": 2,
                "dishes": 1,
                "recipes": 1,
                "media": 1,
                "recipe_imports": 1,
            }
        migrate(engine)
        migrate(engine)
        assert before == original_rows(path)
        summary, keys = inventory(path)
        assert summary["schema"] == "010" and len(keys) == 1
        assert all(summary["counts"][name] == 0 for name in ADDITIONS)
        assert phone.get("me").is_success and admin.get("me").is_success
        assert phone.get("dishes/1/imports/1/original").content == old
        assert admin.get(f"media/{media_id}/content?variant=original").content == data

        target = tmp_path / "other" / "family.sqlite3"
        target.parent.mkdir()
        archive.seek(0)
        restore(target, archive)
        assert inventory(target)[0]["schema"] == "003"
        restored = database(target)
        migrate(restored)
        restored.dispose()
        assert inventory(target) == (summary, keys)
        assert (target.with_suffix(".media") / next(iter(keys))).read_bytes() == data
        with closing(sqlite3.connect(target)) as db:
            assert db.execute(
                "SELECT count(*) FROM sessions WHERE revoked_at IS NULL"
            ).fetchone() == (0,)
        for table, rows in original_rows(target).items():
            if table not in ("sessions", "access_grants"):
                assert rows == before[table]


def test_ddl_failure_rolls_back_and_blocks_startup(tmp_path):
    path = tmp_path / "failed.db"
    engine = database(path)
    migrate(engine, "003")
    initial = structure(path)

    def interrupt(conn, cursor, statement, *args):
        if "CREATE INDEX ix_wishes_recent" in statement:
            raise RuntimeError("injected failure")

    event.listen(engine, "before_cursor_execute", interrupt)
    with pytest.raises(RuntimeError, match="injected failure"):
        migrate(engine)
    event.remove(engine, "before_cursor_execute", interrupt)
    assert structure(path) == initial
    assert inventory(path)[0]["schema"] == "003"
    app = create_app(Settings(environment="development", db_path=path))
    with pytest.raises(RuntimeError, match="upgrade required"), TestClient(app):
        pytest.fail("served an incomplete migration")
    app.state.engine.dispose()
    migrate(engine)
    engine.dispose()
    clean = tmp_path / "fresh.db"
    fresh = database(clean)
    migrate(fresh)
    fresh.dispose()
    assert structure(clean) == structure(path)
    with closing(sqlite3.connect(clean)) as db:
        assert schema(db) == "010"
        assert db.execute(
            "SELECT count(*) FROM sqlite_master WHERE type='table' AND name NOT IN ('alembic_version','sqlite_sequence')"
        ).fetchone() == (19,)
        db.execute("UPDATE alembic_version SET version_num='999'")
        db.commit()
    with pytest.raises(ValueError, match="Unsupported schema"):
        backup(clean, BytesIO())


def populate(db, image):
    db.execute("INSERT INTO dish_favorites VALUES (1,1,10)")
    for key in ("first", "second", "abandoned"):
        db.execute(
            """INSERT INTO meals(created_at,updated_at,created_by,updated_by,
                    meal_date,kind,name,request_key,request_digest)
                    VALUES(1,1,1,1,'2026-01-01','dinner','晚餐',?,'digest')""",
            (key,),
        )
    db.execute("UPDATE meals SET abandoned_at=2,abandoned_by=1 WHERE id=3")
    db.execute("UPDATE meals SET status='completed',completed_at=2 WHERE id=1")
    db.execute("""INSERT INTO meal_items(created_at,updated_at,meal_id,dish_id,
                position,added_by,updated_by,is_actual,dish_name_snapshot)
                VALUES (1,1,1,1,0,1,1,1,'汤'),(1,1,1,2,0,1,1,0,'饭')""")
    db.execute("INSERT INTO meal_photos VALUES(1,?,0,1,1)", (image,))
    db.execute(
        """INSERT INTO wishes(created_at,updated_at,created_by,updated_by,
                name,dish_id,state,fulfilled_date,fulfilled_item_id,archived_at,image_id)
                VALUES(1,1,1,1,'汤',1,'fulfilled','2026-01-01',1,3,?)""",
        (image,),
    )
    db.execute("UPDATE media SET bound_at=created_at WHERE id=?", (image,))


def test_constraints_queries_and_full_archive(kitchen, tmp_path):
    phone = kitchen[2]
    path = phone.app.state.settings.db_path
    for name in ("汤", "饭"):
        assert phone.post("dishes", json={"markdown": "# " + name}).is_success
    image, _ = picture(phone)
    with closing(sqlite3.connect(path)) as db, db:
        db.execute("PRAGMA foreign_keys=ON")
        populate(db, image)
        for invalid in (
            "INSERT INTO dish_favorites VALUES(1,1,1)",
            "INSERT INTO dish_favorites VALUES(9,1,1)",
            "UPDATE meals SET rev=0",
            "UPDATE meals SET kind='invalid'",
            "UPDATE meals SET request_key='first' WHERE id=2",
            "UPDATE meals SET completed_at=NULL WHERE id=1",
            "UPDATE meals SET abandoned_by=2 WHERE id=2",
            "UPDATE meals SET abandoned_at=1,abandoned_by=1 WHERE id=1",
            "UPDATE meal_items SET position=-1",
            "UPDATE meal_items SET dish_id=1",
            "UPDATE meal_items SET is_skipped=1 WHERE id=1",
            "UPDATE meal_items SET is_actual=2",
            "UPDATE meal_items SET dish_name_snapshot=NULL WHERE id=1",
            "UPDATE meal_items SET dish_name_snapshot=' ' WHERE id=1",
            "UPDATE meal_photos SET position=0.5",
            "UPDATE wishes SET state='pending'",
            "UPDATE wishes SET fulfilled_date=NULL",
            "UPDATE wishes SET dish_id=NULL",
        ):
            with pytest.raises(sqlite3.IntegrityError):
                db.execute(invalid)
        for index, query in (
            (
                "ix_meals_day",
                "meals WHERE abandoned_at IS NULL AND meal_date='2026-01-01' ORDER BY created_at DESC,id DESC",
            ),
            (
                "ix_meals_status_day",
                "meals WHERE abandoned_at IS NULL AND status='completed' ORDER BY meal_date DESC,completed_at DESC,id DESC",
            ),
            ("ix_meal_items_order", "meal_items WHERE meal_id=1 ORDER BY position,id"),
            (
                "ix_wishes_recent",
                "wishes WHERE archived_at IS NULL ORDER BY updated_at DESC,id DESC",
            ),
            (
                "ix_wishes_state_recent",
                "wishes WHERE archived_at IS NULL AND state='pending' ORDER BY updated_at DESC,id DESC",
            ),
            ("ix_wishes_fulfilled_item_id", "wishes WHERE fulfilled_item_id=1"),
            ("ix_meal_photos_media_id", "meal_photos WHERE media_id=1"),
            ("ix_wishes_image_id", "wishes WHERE image_id=1"),
        ):
            plan = db.execute("EXPLAIN QUERY PLAN SELECT * FROM " + query).fetchall()
            assert index in str(plan)
    archive = BytesIO()
    backup(path, archive)
    with ZipFile(archive) as z:
        manifest = json.loads(z.read("manifest.json"))
        assert manifest["schema"] == "010"
        assert [manifest["counts"][t] for t in ADDITIONS] == [1, 3, 2, 1, 1]
    target = tmp_path / "restored" / "copy.db"
    target.parent.mkdir()
    archive.seek(0)
    restore(target, archive)
    assert inventory(target) == inventory(path)
    with closing(sqlite3.connect(target)) as db:
        assert db.execute(
            "SELECT fulfilled_item_id, image_id FROM wishes"
        ).fetchone() == (1, image)
        db.execute("UPDATE wishes SET fulfilled_item_id=2")
        db.commit()
    with pytest.raises(ValueError, match="Inconsistent meal data"):
        inventory(target)


def test_shared_media_lifetime(kitchen, monkeypatch):
    admin, headers, phone = kitchen
    engine = phone.app.state.engine
    settings = phone.app.state.settings
    for name in ("汤", "饭"):
        assert phone.post("dishes", json={"markdown": "# " + name}).is_success
    image, raw = picture(phone)
    url = f"media/{image}/content?variant=original"
    with closing(sqlite3.connect(settings.db_path)) as db, db:
        populate(db, image)
        # Even stale cleanup markers cannot override a live link.
        db.execute("UPDATE media SET unreferenced_at=1")
    shared = admin.get(url)
    assert shared.content == raw
    assert shared.headers["cache-control"] == "no-store"
    attempt = {"markdown": "# 新菜", "cover_id": str(image)}
    assert admin.post("dishes", headers=headers, json=attempt).status_code == 404
    assert phone.post("dishes", json=attempt).status_code == 404
    assert (
        admin.patch(
            "me", headers=headers, json={"rev": 1, "avatar_id": str(image)}
        ).status_code
        == 404
    )
    with transaction(engine, write=True) as db:
        db.execute(text("UPDATE wishes SET image_id=NULL"))
        detach(db, {image}, 10)
    assert admin.get(url).content == raw  # only the meal photo remains
    assert cleanup.cleanup(engine, settings, True)["records"] == 0
    with transaction(engine, write=True) as db:
        db.execute(text("UPDATE wishes SET image_id=:id"), {"id": image})
        db.execute(text("DELETE FROM meal_photos"))
        detach(db, {image}, 11)
    assert admin.get(url).content == raw  # only the archived wish remains
    assert cleanup.cleanup(engine, settings)["records"] == 0
    assert cleanup.cleanup(engine, settings, True)["records"] == 0
    with transaction(engine, write=True) as db:
        db.execute(text("UPDATE wishes SET archived_at=NULL"))
        cover = wish_cover(db, settings, 1, 1, 12)
        assert cover == image
        db.execute(text("UPDATE dishes SET cover_id=:id WHERE id=1"), {"id": cover})
        db.execute(text("UPDATE wishes SET image_id=NULL"))
        detach(db, {image}, 13)
        assert db.scalar(text("SELECT unreferenced_at FROM media")) is None
    assert admin.get(url).content == raw
    assert cleanup.cleanup(engine, settings, True)["records"] == 0
    saved = admin.put(
        "dishes/1",
        headers=headers,
        json={**defaults, "markdown": "# 汤", "rev": 1, "cover_id": str(image)},
    )
    assert saved.is_success
    stamp = cleanup.now()
    with transaction(engine, write=True) as db:
        db.execute(text("UPDATE dishes SET cover_id=NULL"))
        detach(db, {image}, stamp)
        detach(db, {image}, stamp + 1000)
    assert admin.get(url).status_code == 404
    monkeypatch.setattr(cleanup, "now", lambda: stamp + cleanup.DAY - 1)
    assert cleanup.cleanup(engine, settings, True)["records"] == 0
    monkeypatch.setattr(cleanup, "now", lambda: stamp + cleanup.DAY + 1)
    assert cleanup.cleanup(engine, settings)["records"] == 1
    assert phone.get(url).content == raw
    assert cleanup.cleanup(engine, settings, True)["files"] == 2
    assert phone.get(url).status_code == 404


def test_backup_excludes_writers_until_archive_finished(kitchen):
    path = kitchen[2].app.state.settings.db_path

    class Probe(BytesIO):
        checked = False

        def write(self, data):
            if not self.checked:
                with (
                    closing(sqlite3.connect(path, timeout=0)) as db,
                    pytest.raises(sqlite3.OperationalError, match="locked"),
                ):
                    db.execute("BEGIN IMMEDIATE")
                self.checked = True
            return super().write(data)

    archive = Probe()
    backup(path, archive)
    assert archive.checked
    with closing(sqlite3.connect(path, timeout=0)) as db:
        db.execute("BEGIN IMMEDIATE")


@pytest.mark.parametrize("field", ["schema", "counts"])
def test_wrong_manifest_rejected_before_restore(kitchen, tmp_path, field):
    source, modified = BytesIO(), BytesIO()
    backup(kitchen[2].app.state.settings.db_path, source)
    with ZipFile(source) as z, ZipFile(modified, "w") as out:
        manifest = json.loads(z.read("manifest.json"))
        if field == "schema":
            manifest["schema"] = "004"
        else:
            del manifest["counts"]["wishes"]
        out.writestr("manifest.json", json.dumps(manifest))
        out.writestr("family.sqlite3", z.read("family.sqlite3"))
    target = tmp_path / "empty"
    target.mkdir()
    modified.seek(0)
    with pytest.raises(ValueError, match="Inventory mismatch"):
        restore(target / "copy.db", modified)
    assert not list(target.iterdir())


@pytest.mark.parametrize("version", ["004", "005", "006", "007", "008", "009"])
def test_restore_with_tags(tmp_path, version):
    path = tmp_path / "before.db"
    engine = database(path)
    migrate(engine, version)
    engine.dispose()
    with closing(sqlite3.connect(path)) as db:
        db.execute(
            "INSERT INTO tags (id,created_at,updated_at,name,name_key,rev) VALUES(1,10,10,'A','a',2)"
        )
        db.commit()
    archive = BytesIO()
    backup(path, archive)
    archive.seek(0)
    target = tmp_path / "restored"
    target.mkdir()
    restore(target / "family.sqlite3", archive)
    engine = database(target / "family.sqlite3")
    migrate(engine)
    engine.dispose()
    with closing(sqlite3.connect(target / "family.sqlite3")) as db:
        assert schema(db) == "010"
        assert db.execute("SELECT name,rev,tone FROM tags").fetchall() == [
            ("A", 2, None)
        ]
