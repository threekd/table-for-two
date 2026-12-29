"""Explicit opt-out of recipes. Existing dishes retain their original behavior."""

from alembic import op

revision = "009"
down_revision = "008"


def upgrade():
    op.execute(
        "ALTER TABLE dishes ADD COLUMN is_simple INTEGER NOT NULL DEFAULT 0 CHECK(is_simple IN (0,1))"
    )


def downgrade():
    raise RuntimeError("Restore a backup instead of dropping dish types")
