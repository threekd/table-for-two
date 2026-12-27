"""Keep positions dense for every writer, including legacy imports."""

from alembic import op

revision = "008"
down_revision = "007"


def upgrade():
    op.execute(
        "ALTER TABLE dishes ADD COLUMN menu_position INTEGER NOT NULL DEFAULT 1 CHECK(menu_position>=1)"
    )
    op.execute("""WITH ranks AS (
        SELECT id,row_number() OVER (PARTITION BY category_id ORDER BY name_key,id) AS n FROM dishes
    ) UPDATE dishes SET menu_position = (SELECT n FROM ranks WHERE ranks.id=dishes.id)""")
    op.execute("CREATE INDEX menu_order ON dishes(category_id, menu_position, id)")
    append = """UPDATE dishes SET menu_position = (
      SELECT count(*) FROM dishes WHERE category_id IS NEW.category_id
    ) WHERE id=NEW.id;"""
    close_gap = """UPDATE dishes SET menu_position=menu_position-1
      WHERE category_id IS OLD.category_id AND menu_position>OLD.menu_position;"""
    op.execute(f"CREATE TRIGGER menu_add AFTER INSERT ON dishes BEGIN {append} END")
    op.execute(f"""CREATE TRIGGER menu_move AFTER UPDATE OF category_id ON dishes
        WHEN OLD.category_id IS NOT NEW.category_id BEGIN {close_gap} {append} END""")
    op.execute(
        f"CREATE TRIGGER menu_remove AFTER DELETE ON dishes BEGIN {close_gap} END"
    )


def downgrade():
    raise RuntimeError("Restore a backup instead of dropping menu order")
