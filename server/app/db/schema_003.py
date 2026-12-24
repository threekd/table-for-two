from sqlalchemy import (
    Column,
    ForeignKey,
    Integer,
    LargeBinary,
    Table,
    Text,
    UniqueConstraint,
)

from app.db.schema_001 import required
from app.db.schema_002 import metadata

imports = Table(
    "recipe_imports",
    metadata,
    Column("id", Integer, primary_key=True),
    Column("dish_id", ForeignKey("dishes.id"), nullable=False),
    Column("imported_by", ForeignKey("users.id"), nullable=False),
    required("created_at", Integer),
    required("filename"),
    required("original_bytes", LargeBinary),
    required("content_digest", index=True),
    Column("permalink", Text, index=True),
    required("metadata_json"),
    required("history_json"),
    UniqueConstraint("dish_id", "content_digest"),
    sqlite_autoincrement=True,
)
