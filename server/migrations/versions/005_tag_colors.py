import sqlalchemy as sa
from alembic import op

revision = "005"
down_revision = "004"


def upgrade():
    op.add_column(
        "tags",
        sa.Column("tone", sa.Integer(), sa.CheckConstraint("tone BETWEEN 0 AND 7")),
    )


def downgrade():
    raise RuntimeError("Restore a pre-upgrade snapshot on a separate volume")
