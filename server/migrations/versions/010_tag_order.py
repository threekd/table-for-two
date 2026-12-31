"""Persist tag order, initially ranking the most used tags first."""

from alembic import op

revision = "010"
down_revision = "009"


def upgrade():
    op.execute(
        "ALTER TABLE tags ADD COLUMN position INTEGER NOT NULL DEFAULT 0 CHECK(position >= 0)"
    )
    op.execute("""
        WITH ranked AS (
            SELECT t.id, row_number() OVER (ORDER BY count(dt.dish_id) DESC,
                t.name_key, t.id) AS pos
            FROM tags t LEFT JOIN dish_tags dt ON dt.tag_id = t.id
            GROUP BY t.id
        )
        UPDATE tags SET position = (SELECT pos FROM ranked WHERE ranked.id = tags.id)
    """)
    # Imports and legacy flavor conversion also create tags.
    op.execute("""
        CREATE TRIGGER tags_append AFTER INSERT ON tags WHEN NEW.position = 0
        BEGIN
            UPDATE tags SET position = (SELECT max(position) + 1 FROM tags)
            WHERE id = NEW.id;
        END
    """)


def downgrade():
    raise RuntimeError("Restore a backup instead of dropping tag order")
