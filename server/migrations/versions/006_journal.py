from alembic import op
from app.db.schema_006 import entries, pictures

revision = "006"
down_revision = "005"


def upgrade():
    for table in (entries, pictures):
        table.create(op.get_bind())


def downgrade():
    raise RuntimeError("Restore a pre-upgrade snapshot on a separate volume")
