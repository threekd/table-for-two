"""Explicit local provisioning. Never log or persist the plaintext code."""

from argparse import ArgumentParser

from sqlalchemy import select, update

from app.core.settings import Settings
from app.db.database import database, migrate, transaction
from app.db.schema_001 import grants, household
from app.modules.identity.security import digest, now, secret


def provision(engine, rotate=False):
    with transaction(engine, write=True) as db:
        if db.scalar(select(household.c.id)):
            return None
        active = (
            (grants.c.kind == "bootstrap")
            & grants.c.used_at.is_(None)
            & grants.c.revoked_at.is_(None)
        )
        stamp = now()
        if db.scalar(select(grants.c.id).where(active)):
            if not rotate:
                return None
            db.execute(
                update(grants).where(active).values(revoked_at=stamp, updated_at=stamp)
            )
        code = secret()
        db.execute(
            grants.insert().values(
                kind="bootstrap",
                token_digest=digest(code),
                created_at=stamp,
                updated_at=stamp,
            )
        )
        return code


if __name__ == "__main__":
    parser = ArgumentParser()
    parser.add_argument("--rotate", action="store_true")
    args = parser.parse_args()
    path = Settings().db_path
    path.parent.mkdir(parents=True, exist_ok=True)
    engine = database(path)
    migrate(engine)
    print(provision(engine, args.rotate) or "No new bootstrap code issued.")
