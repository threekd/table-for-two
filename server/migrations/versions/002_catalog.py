from alembic import op

from app.db.schema_002 import categories, dish_tags, dishes, recipes, tags

revision = "002"
down_revision = "001"


def upgrade():
    for table in (categories, tags, dishes, dish_tags, recipes):
        table.create(op.get_bind())


def downgrade():
    raise RuntimeError("Restore a backup instead of dropping recipes")
