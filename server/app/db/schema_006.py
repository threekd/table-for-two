"""Personal writing and shared photos, retained across corrections."""

from sqlalchemy import (
    CheckConstraint,
    Column,
    ForeignKey,
    Index,
    Integer,
    UniqueConstraint,
)

from app.db.schema_001 import required
from app.db.schema_004 import entity, position

entries = entity(
    "journal_entries",
    required("meal_id", ForeignKey("meals.id")),
    required("author_id", ForeignKey("users.id")),
    Column("item_id", ForeignKey("meal_items.id")),
    required("topic"),
    required("body"),
    Column("stars", Integer),
    CheckConstraint(
        "length(body)<=2000 AND ((topic='diary' AND item_id IS NULL) OR (topic IN ('rating','lesson') AND item_id IS NOT NULL))"
    ),
    CheckConstraint(
        "(topic='rating' AND stars IS NOT NULL AND stars BETWEEN 1 AND 5) OR (topic!='rating' AND stars IS NULL)"
    ),
    UniqueConstraint("meal_id", "author_id", "item_id", "topic"),
)
Index(
    "one_diary",
    entries.c.meal_id,
    entries.c.author_id,
    unique=True,
    sqlite_where=entries.c.item_id.is_(None),
)
pictures = entity(
    "item_photos",
    required("item_id", ForeignKey("meal_items.id")),
    required("media_id", ForeignKey("media.id"), unique=True),
    *position(),
    UniqueConstraint("item_id", "position"),
)
