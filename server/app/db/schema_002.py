"""Catalog schema for revision 002."""

from sqlalchemy import CheckConstraint as Check
from sqlalchemy import Column as C
from sqlalchemy import ForeignKey as FK
from sqlalchemy import (
    Index,
    MetaData,
    Table,
)
from sqlalchemy import Integer as I
from sqlalchemy import Text as T

from app.db.schema_001 import media, required, users

metadata = MetaData()
for parent in (users, media):
    parent.to_metadata(metadata)


def named(name, *fields):
    return Table(
        name,
        metadata,
        C("id", I, primary_key=True),
        required("created_at", I),
        required("updated_at", I),
        required("name"),
        required("name_key", unique=True),
        required("rev", I, default=1),
        Check("rev>0"),
        *fields,
        sqlite_autoincrement=True,
    )


categories = named("categories", required("position", I, default=0))
tags = named("tags")
dishes = named(
    "dishes",
    C("summary", T),
    C("flavor", T),
    C("category_id", FK("categories.id")),
    C("cover_id", FK("media.id")),
    C("cutout_id", FK("media.id")),
    required("is_listed", I, default=0),
    Check("is_listed in (0,1)"),
    C("created_by", FK("users.id"), nullable=False),
    C("updated_by", FK("users.id"), nullable=False),
    Index("menu_filter", "is_listed", "category_id", "name_key"),
)
dish_tags = Table(
    "dish_tags",
    metadata,
    C("dish_id", FK("dishes.id"), primary_key=True),
    C("tag_id", FK("tags.id"), primary_key=True),
    required("created_at", I),
    Index("by_tag", "tag_id", "dish_id"),
)
recipes = Table(
    "recipes",
    metadata,
    C("dish_id", FK("dishes.id"), primary_key=True),
    required("created_at", I),
    required("updated_at", I),
    required("markdown"),
    required("body_rev", I),
    required("parsed_json"),
    required("parsed_rev", I),
    required("parser_version"),
    required("has_steps", I),
    required("ingredient_text"),
    Check("body_rev>0 AND parsed_rev>0 AND has_steps IN (0,1)"),
)
