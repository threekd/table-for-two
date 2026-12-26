"""Optional built-in avatars. Custom photos still use users.avatar_id."""
from sqlalchemy import CheckConstraint, Column, ForeignKey, Table, Text

from app.db.schema_001 import metadata

presets = Table(
    "avatar_presets",
    metadata,
    Column("user_id", ForeignKey("users.id"), primary_key=True),
    Column("preset", Text, nullable=False),
    CheckConstraint("preset IN ('rice-smile','rice-shy','rice-happy','rice-sleepy')"),
)
