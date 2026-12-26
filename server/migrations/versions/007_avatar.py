from alembic import op
from app.db.schema_007 import presets

revision = "007"
down_revision = "006"


def upgrade():
    presets.create(op.get_bind())


def downgrade():
    raise RuntimeError("Restore a pre-upgrade snapshot on a separate volume")
