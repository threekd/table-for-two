"""Family meals, personal favorites and wishes. Frozen for revision 004."""

from sqlalchemy import CheckConstraint as Check
from sqlalchemy import Column as C
from sqlalchemy import ForeignKey as FK
from sqlalchemy import Index, Table, UniqueConstraint
from sqlalchemy import Integer as I
from sqlalchemy import Text as T

from app.db.schema_001 import required
from app.db.schema_002 import metadata


def entity(name, *fields):
    return Table(
        name,
        metadata,
        C("id", I, primary_key=True),
        required("created_at", I),
        required("updated_at", I),
        *fields,
        sqlite_autoincrement=True,
    )


def editable():
    return (
        required("created_by", FK("users.id")),
        required("updated_by", FK("users.id")),
        required("rev", I, server_default="1"),
        Check("typeof(rev)='integer' AND rev > 0"),
        C("note", T),
        Check("length(note) <= 2000"),
        Check("length(trim(name)) BETWEEN 1 AND 100"),
    )


def position():
    return (
        required("position", I),
        Check("typeof(position)='integer' AND position >= 0"),
    )


dish_favorites = Table(
    "dish_favorites",
    metadata,
    C("user_id", FK("users.id"), primary_key=True),
    C("dish_id", FK("dishes.id"), primary_key=True),
    required("created_at", I),
)

meals = entity(
    "meals",
    *editable(),
    required("meal_date"),
    required("kind"),
    C("name", T),
    required("status", server_default="active"),
    C("completed_at", I),
    C("abandoned_at", I),
    C("abandoned_by", FK("users.id")),
    required("request_key"),
    required("request_digest"),
    UniqueConstraint("created_by", "request_key"),
    Check("length(trim(request_key)) > 0 AND length(trim(request_digest)) > 0"),
    Check("kind IN ('breakfast','lunch','dinner','late_night','other')"),
    Check(
        "(status='active' AND completed_at IS NULL) OR "
        "(status='completed' AND completed_at IS NOT NULL AND abandoned_at IS NULL)"
    ),
    Check("(abandoned_at IS NULL) = (abandoned_by IS NULL)"),
)
Index(
    "ix_meals_day",
    meals.c.meal_date,
    meals.c.created_at,
    meals.c.id,
    sqlite_where=meals.c.abandoned_at.is_(None),
)
Index(
    "ix_meals_status_day",
    meals.c.status,
    meals.c.meal_date,
    meals.c.completed_at,
    meals.c.id,
    sqlite_where=meals.c.abandoned_at.is_(None),
)

meal_items = entity(
    "meal_items",
    required("meal_id", FK("meals.id")),
    required("dish_id", FK("dishes.id")),
    required("added_by", FK("users.id")),
    required("updated_by", FK("users.id")),
    C("note", T),
    Check("length(note) <= 2000"),
    *position(),
    required("is_skipped", I, server_default="0"),
    required("is_actual", I, server_default="0"),
    C("dish_name_snapshot", T),
    UniqueConstraint("meal_id", "dish_id"),
    Check("is_skipped IN (0,1) AND is_actual IN (0,1) AND is_skipped + is_actual <= 1"),
    Check("is_actual=0 OR dish_name_snapshot IS NOT NULL"),
    Check("length(trim(dish_name_snapshot)) > 0"),
)
Index(
    "ix_meal_items_order", meal_items.c.meal_id, meal_items.c.position, meal_items.c.id
)

meal_photos = Table(
    "meal_photos",
    metadata,
    C("meal_id", FK("meals.id"), primary_key=True),
    C("media_id", FK("media.id"), primary_key=True, index=True),
    *position(),
    required("created_at", I),
    required("updated_at", I),
    UniqueConstraint("meal_id", "position"),
)

wishes = entity(
    "wishes",
    *editable(),
    required("name"),
    C("source_url", T),
    C("image_id", FK("media.id"), index=True),
    C("dish_id", FK("dishes.id")),
    required("state", server_default="pending"),
    C("fulfilled_date", T),
    C("fulfilled_item_id", FK("meal_items.id"), index=True),
    C("archived_at", I),
    Check(
        "(state IN ('pending','learning') AND fulfilled_date IS NULL) OR "
        "(state='fulfilled' AND fulfilled_date IS NOT NULL)"
    ),
    Check("fulfilled_item_id IS NULL OR (state='fulfilled' AND dish_id IS NOT NULL)"),
)
Index(
    "ix_wishes_recent",
    wishes.c.updated_at,
    wishes.c.id,
    sqlite_where=wishes.c.archived_at.is_(None),
)
Index(
    "ix_wishes_state_recent",
    wishes.c.state,
    wishes.c.updated_at,
    wishes.c.id,
    sqlite_where=wishes.c.archived_at.is_(None),
)

tables = (dish_favorites, meals, meal_items, meal_photos, wishes)
