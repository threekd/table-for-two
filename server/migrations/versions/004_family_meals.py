from alembic import op

from app.db.schema_004 import tables

revision = "004"
down_revision = "003"


def upgrade():
    connection = op.get_bind()
    for table in tables:
        table.create(connection)
    if connection.exec_driver_sql("PRAGMA integrity_check").scalars().all() != ["ok"]:
        raise RuntimeError("Database integrity check failed during upgrade")
    if connection.exec_driver_sql("PRAGMA foreign_key_check").first():
        raise RuntimeError("Foreign key check failed during upgrade")


def downgrade():
    raise RuntimeError("Restore a pre-upgrade snapshot on a separate volume")
