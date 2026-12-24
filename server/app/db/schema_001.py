"""Immutable schema for Alembic revision 001. Extend via later migrations."""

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

metadata = MetaData()


def table(name, *fields):
    return Table(
        name,
        metadata,
        C("id", I, primary_key=True),
        C("created_at", I, nullable=False),
        C("updated_at", I, nullable=False),
        *fields,
        sqlite_autoincrement=True,
    )


def required(name, kind=T, **kw):
    return C(name, kind, nullable=False, **kw)


household = table(
    "household",
    Check("id = 1"),
    required("instance_key", unique=True),
    required("name"),
    required("timezone"),
    required("rev", I, default=1),
    Check("rev>0"),
)
users = table(
    "users",
    required("username"),
    required("username_key", unique=True),
    required("nickname"),
    required("password_hash"),
    required("is_admin", I),
    Check("is_admin in (0,1)"),
    C("avatar_id", FK("media.id")),
    required("rev", I, default=1),
    Check("rev>0"),
)
media = table(
    "media",
    required("storage_key", unique=True),
    required("mime_type"),
    required("byte_size", I),
    required("width", I),
    required("height", I),
    Check("width>0 and height>0 and byte_size>0"),
    C("uploaded_by", FK("users.id"), nullable=False),
    C("bound_at", I),
    C("unreferenced_at", I),
)
grants = table(
    "access_grants",
    required("kind"),
    required("token_digest", unique=True),
    C("issuer_id", FK("users.id")),
    C("target_id", FK("users.id")),
    C("expires_at", I),
    C("used_at", I),
    C("revoked_at", I),
    Check("used_at IS NULL OR revoked_at IS NULL"),
    Check("""(kind='bootstrap' AND issuer_id IS NULL AND target_id IS NULL)
 OR (kind='invite' AND issuer_id IS NOT NULL AND target_id IS NULL AND expires_at IS NOT NULL)
 OR (kind='reset' AND issuer_id IS NOT NULL AND target_id IS NOT NULL AND expires_at IS NOT NULL)"""),
    Index("grant_target", "target_id", "kind"),
    Index("grant_expiry", "kind", "expires_at"),
)
sessions = table(
    "sessions",
    C("user_id", FK("users.id"), nullable=False),
    required("client_kind"),
    Check("client_kind in ('web','mobile')"),
    required("token_digest", unique=True),
    required("expires_at", I),
    C("revoked_at", I),
    Index("user_sessions", "user_id", "revoked_at"),
)
