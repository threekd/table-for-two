"""Inspect unreferenced media. Nothing is deleted unless --apply is passed."""

import argparse
import re

from sqlalchemy import and_, or_, select

from app.core.settings import Settings
from app.db.database import database, transaction
from app.db.schema_001 import media
from app.modules.identity.security import now
from app.modules.media.routes import folder, referenced

DAY = 24 * 60 * 60 * 1000


def cleanup(engine, settings, apply=False):
    cutoff = now() - DAY
    c = media.c
    with transaction(engine, write=apply) as db:
        candidates = db.execute(
            select(c.id, c.storage_key).where(
                or_(
                    and_(c.bound_at.is_(None), c.created_at < cutoff),
                    c.unreferenced_at < cutoff,
                )
            )
        ).all()
        stale = {r.id: r.storage_key for r in candidates if not referenced(db, r.id)}
        if apply and stale:
            db.execute(media.delete().where(c.id.in_(stale)))
        keep = set(db.scalars(select(c.storage_key))) - set(stale.values())
    files = failed = 0
    root = folder(settings)
    for path in root.glob("*"):
        match = re.fullmatch(r"([a-f0-9]{32}(?:\.alpha)?)(?:\.webp)?", path.name)
        if not match or match[1] in keep or path.is_symlink() or not path.is_file():
            continue
        try:
            if path.stat().st_mtime * 1000 >= cutoff:
                continue
            files += 1
            if apply:
                path.unlink(missing_ok=True)
        except OSError:
            failed += 1
    return {"records": len(stale), "files": files, "failed": failed, "applied": apply}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    settings = Settings()
    if not settings.db_path.is_file():
        parser.error("Database not found")
    print(cleanup(database(settings.db_path), settings, parser.parse_args().apply))
