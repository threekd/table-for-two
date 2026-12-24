"""First family, accounts, grants, sessions and media."""

from alembic import op

from app.db.schema_001 import grants, household, media, sessions, users

revision = "001"
down_revision = None


def upgrade():
    for table in (household, users, media, grants, sessions):
        table.create(op.get_bind())


def downgrade():
    raise RuntimeError("Restore a backup instead of dropping account data")
