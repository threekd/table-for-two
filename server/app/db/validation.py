"""Read-only checks for startup and offline archives."""

BASE = {
    "household",
    "users",
    "media",
    "access_grants",
    "sessions",
    "categories",
    "tags",
    "dishes",
    "dish_tags",
    "recipes",
    "recipe_imports",
}
ADDITIONS = ("dish_favorites", "meals", "meal_items", "meal_photos", "wishes")
WRITING = ("journal_entries", "item_photos")
CURRENT = "010"


def schema(db):
    tables = {
        r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'")
    }
    if "alembic_version" not in tables:
        raise ValueError("Uninitialized database")
    versions = db.execute("SELECT version_num FROM alembic_version").fetchall()
    if len(versions) != 1 or versions[0][0] not in (
        "003",
        "004",
        "005",
        "006",
        "007",
        "008",
        "009",
        CURRENT,
    ):
        raise ValueError("Unsupported schema")
    revision = versions[0][0]
    expected = set(ADDITIONS) if revision != "003" else set()
    if not BASE <= tables or tables.intersection(ADDITIONS) != expected:
        raise ValueError("Schema mismatch")
    has_color = any(r[1] == "tone" for r in db.execute("PRAGMA table_info(tags)"))
    if tables.intersection(WRITING) != (
        set(WRITING) if revision in ("006", "007", "008", "009", CURRENT) else set()
    ):
        raise ValueError("Journal schema mismatch")
    if has_color != (revision in ("005", "006", "007", "008", "009", CURRENT)):
        raise ValueError("Tag schema mismatch")
    if ("avatar_presets" in tables) != (revision in ("007", "008", "009", CURRENT)):
        raise ValueError("Avatar schema mismatch")
    if any(
        r[1] == "menu_position" for r in db.execute("PRAGMA table_info(dishes)")
    ) != (revision in ("008", "009", CURRENT)):
        raise ValueError("Menu schema mismatch")
    if (
        revision in ("008", "009", CURRENT)
        and db.execute("""
        SELECT category_id FROM dishes GROUP BY category_id
        HAVING min(menu_position)<>1 OR max(menu_position)<>count(*)
        OR count(distinct menu_position)<>count(*) LIMIT 1""").fetchone()
    ):
        raise ValueError("Invalid menu positions")
    if any(r[1] == "is_simple" for r in db.execute("PRAGMA table_info(dishes)")) != (
        revision in ("009", CURRENT)
    ):
        raise ValueError("Dish schema mismatch")
    if (
        revision in ("009", CURRENT)
        and db.execute(
            "SELECT 1 FROM dishes JOIN recipes ON recipes.dish_id=dishes.id WHERE is_simple LIMIT 1"
        ).fetchone()
    ):
        raise ValueError("Simple dish has a recipe")
    if any(r[1] == "position" for r in db.execute("PRAGMA table_info(tags)")) != (
        revision == CURRENT
    ):
        raise ValueError("Tag order schema mismatch")
    if (
        revision == CURRENT
        and db.execute(
            "SELECT position FROM tags GROUP BY position HAVING position < 1 OR count(*) > 1 LIMIT 1"
        ).fetchone()
    ):
        raise ValueError("Invalid tag positions")
    return revision


def validate_meals(db):
    # A foreign key alone cannot verify that a wish still points at an actual dish.
    checks = {
        "completion": """
            SELECT 1 FROM meals m WHERE (status='completed') <> EXISTS (
                SELECT 1 FROM meal_items i WHERE i.meal_id=m.id AND i.is_actual=1
            )""",
        "photos": """
            SELECT 1 FROM meal_photos p JOIN meals m ON p.meal_id=m.id
            GROUP BY p.meal_id HAVING m.status <> 'completed'
                OR min(position) <> 0 OR max(position) <> count(*)-1""",
        "wish": """
            SELECT 1 FROM wishes w JOIN meal_items i ON w.fulfilled_item_id=i.id
            WHERE i.is_actual=0 OR i.dish_id<>w.dish_id""",
    }
    if schema(db) in ("006", "007", "008", "009", CURRENT):
        checks[
            "writing"
        ] = """SELECT 1 FROM journal_entries e JOIN meals m ON m.id=e.meal_id
        LEFT JOIN meal_items i ON i.id=e.item_id
        WHERE m.status!='completed' OR i.meal_id!=m.id"""
        checks[
            "dish photos"
        ] = """SELECT 1 FROM item_photos p JOIN meal_items i ON i.id=p.item_id
        JOIN meals m ON m.id=i.meal_id GROUP BY p.item_id
        HAVING m.status!='completed' OR min(p.position)!=0 OR max(p.position)!=count(*)-1"""
    for name, query in checks.items():
        if db.execute(query).fetchone():
            raise ValueError(f"Inconsistent meal data ({name})")
