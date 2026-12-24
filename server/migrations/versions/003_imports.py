from alembic import op

from app.db.schema_003 import imports

revision = "003"
down_revision = "002"


def upgrade():
    imports.create(op.get_bind())


def downgrade():
    raise RuntimeError("Restore a backup instead of dropping originals")
