"""Account changes and household administration."""

from typing import Annotated

from fastapi import APIRouter, Query, Request, Response
from pydantic import BaseModel, Field, SecretStr, field_validator
from sqlalchemy import func, select

from app.db.database import transaction
from app.db.schema_001 import grants, household, sessions, users
from app.db.schema_007 import presets

from ..media.routes import bind_images, detach
from .models import (
    Bootstrap,
    Grant,
    GrantIssue,
    Household,
    Input,
    Member,
    Name,
    Preset,
    Profile,
)
from .routes import check_session, issue, member, profile, valid_grant
from .security import COOKIE, Problem, hasher, iso, now, public_write, verify_password

router = APIRouter()
Limit = Annotated[int, Query(ge=1, le=100)]


class Personal(Input):
    rev: int = Field(gt=0)
    avatar_preset: Preset | None = None
    nickname: Name | None = None
    avatar_id: str | None = Field(default=None, pattern=r"^[1-9][0-9]{0,17}$")


class Family(Input):
    rev: int = Field(gt=0)
    name: str | None = Field(default=None, min_length=1, max_length=100)
    timezone: str | None = None

    @field_validator("name")
    @classmethod
    def trim(cls, v):
        if not v or not v.strip():
            raise ValueError()
        return v.strip()

    @field_validator("timezone")
    @classmethod
    def valid(cls, v):
        if not v:
            raise ValueError()
        return Bootstrap.zone(v)


class Password(Input):
    new_password: SecretStr = Field(min_length=12, max_length=128)


class Change(Password):
    current_password: SecretStr = Field(min_length=1, max_length=128)


class Reset(Password):
    token: SecretStr


class Members(BaseModel):
    items: list[Member]
    next_cursor: str | None


class PublicMember(BaseModel):
    id: str
    nickname: str
    avatar_id: str | None
    avatar_preset: Preset | None = None


class Directory(BaseModel):
    items: list[PublicMember]
    total: int
    next_cursor: str | None


@router.get("/about")
def about(request: Request) -> dict[str, str]:
    from app.snapshot import RELEASE

    with transaction(request.app.state.engine) as db:
        check_session(request, db)
    return {"release": RELEASE, "api": request.app.version}


class Invitations(BaseModel):
    items: list[Grant]
    next_cursor: str | None


def admin(request, db):
    user = check_session(request, db)[0]
    if not user.is_admin:
        raise Problem(403, "forbidden", "仅管理员可以操作")
    return user


def changes(data, row):
    if data.rev != row.rev:
        raise Problem(409, "revision_conflict", "资料已更新，请重新加载后再修改")
    fields = data.model_dump(exclude_unset=True, exclude={"rev"})
    if not fields or ("nickname" in fields and not fields["nickname"]):
        raise Problem(422, "validation_failed", "请填写要修改的内容")
    return dict(fields, updated_at=now(), rev=row.rev + 1)


@router.patch("/me")
def update_me(request: Request, data: Personal) -> Profile:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, proof = check_session(request, db)
        fields = changes(data, user)
        if (
            "avatar_preset" in fields
            or fields.get("avatar_id")
            or ("avatar_id" in fields and user.avatar_id)
        ):
            preset = fields.pop("avatar_preset", None)
            if preset and fields.get("avatar_id"):
                raise Problem(422, "validation_failed", "头像只能选择一种来源")
            db.execute(presets.delete().where(presets.c.user_id == user.id))
            if preset:
                db.execute(presets.insert().values(user_id=user.id, preset=preset))
            fields.setdefault("avatar_id", None)
        if fields.get("avatar_id"):
            avatar = int(fields["avatar_id"])
            bind_images(
                db,
                request.app.state.settings,
                user.id,
                [avatar],
                fields["updated_at"],
                previous={user.avatar_id},
            )
            fields["avatar_id"] = avatar
        updated = db.execute(
            users.update()
            .where(users.c.id == user.id)
            .values(**fields)
            .returning(users)
        ).one()
        if updated.avatar_id != user.avatar_id:
            detach(db, {user.avatar_id}, fields["updated_at"])
        return profile(request, db, updated, proof)


def replace_password(db, uid, hashed):
    stamp = now()
    db.execute(
        users.update()
        .where(users.c.id == uid)
        .values(password_hash=hashed, updated_at=stamp, rev=users.c.rev + 1)
    )
    db.execute(
        sessions.update()
        .where(sessions.c.user_id == uid, sessions.c.revoked_at.is_(None))
        .values(revoked_at=stamp, updated_at=stamp)
    )
    db.execute(
        grants.update()
        .where(
            grants.c.kind == "reset",
            grants.c.target_id == uid,
            grants.c.used_at.is_(None),
            grants.c.revoked_at.is_(None),
        )
        .values(revoked_at=stamp, updated_at=stamp)
    )


@router.post("/me/password", status_code=204)
def change_password(request: Request, response: Response, data: Change):
    engine = request.app.state.engine
    with transaction(engine) as db:
        user, sid, proof = check_session(request, db)
    request.app.state.limiter.check(("change", user.id), 10)
    if not verify_password(
        user.password_hash, data.current_password.get_secret_value()
    ):
        raise Problem(422, "validation_failed", "当前密码不正确")
    hashed = hasher.hash(data.new_password.get_secret_value())
    with transaction(engine, write=True) as db:
        current, active, _ = check_session(request, db)
        if active != sid or current.password_hash != user.password_hash:
            raise Problem(401, "session_expired", "请重新登录")
        replace_password(db, user.id, hashed)
    if proof:
        response.delete_cookie(COOKIE, secure=True, httponly=True, samesite="lax")


@router.post("/password-resets/consume", status_code=204)
def consume(request: Request, data: Reset):
    public_write(request)
    engine = request.app.state.engine
    token = data.token.get_secret_value()
    with transaction(engine) as db:
        valid_grant(db, token, "reset")
    hashed = hasher.hash(data.new_password.get_secret_value())
    with transaction(engine, write=True) as db:
        grant = valid_grant(db, token, "reset")
        stamp = now()
        used = db.execute(
            grants.update()
            .where(
                grants.c.id == grant.id,
                grants.c.kind == "reset",
                grants.c.used_at.is_(None),
                grants.c.revoked_at.is_(None),
                grants.c.expires_at > stamp,
            )
            .values(used_at=stamp, updated_at=stamp)
        )
        if used.rowcount != 1:
            raise Problem(410, "grant_unavailable", "重置链接已失效")
        replace_password(db, grant.target_id, hashed)


@router.get("/admin/household")
def get_family(request: Request) -> Household:
    with transaction(request.app.state.engine) as db:
        admin(request, db)
        return Household(
            **db.execute(select(household)).mappings().one(),
            server_url=request.app.state.settings.server_url,
        )


@router.patch("/admin/household")
def update_family(request: Request, data: Family) -> Household:
    with transaction(request.app.state.engine, write=True) as db:
        admin(request, db)
        fields = changes(data, db.execute(select(household)).one())
        row = (
            db.execute(
                household.update()
                .where(household.c.id == 1)
                .values(**fields)
                .returning(household)
            )
            .mappings()
            .one()
        )
        return Household(**row, server_url=request.app.state.settings.server_url)


def marker(cursor, scope):
    parts = cursor.split(".")
    if (
        parts[0] != scope
        or len(parts) != (2 if scope == "members" else 3)
        or not all(x.isascii() and x.isdigit() and 0 < len(x) <= 18 for x in parts[1:])
    ):
        raise Problem(400, "invalid_cursor", "请刷新列表")
    return [int(x) for x in parts[1:]]


@router.get("/household/members")
def directory(
    request: Request, limit: Limit = 30, cursor: str | None = None
) -> Directory:
    with transaction(request.app.state.engine) as db:
        check_session(request, db)
        start = 0 if cursor is None else marker(cursor, "members")[0]
        c = users.c
        rows = db.execute(
            select(c.id, c.nickname, c.avatar_id, presets.c.preset)
            .outerjoin(presets, presets.c.user_id == c.id)
            .where(c.id > start)
            .order_by(c.id)
            .limit(limit + 1)
        ).all()
        return Directory(
            items=[
                PublicMember(
                    id=str(r.id),
                    nickname=r.nickname,
                    avatar_preset=r.preset,
                    avatar_id=str(r.avatar_id) if r.avatar_id else None,
                )
                for r in rows[:limit]
            ],
            total=db.scalar(select(func.count()).select_from(users)),
            next_cursor=f"members.{rows[limit - 1].id}" if len(rows) > limit else None,
        )


@router.get("/admin/members")
def members(request: Request, limit: Limit = 30, cursor: str | None = None) -> Members:
    with transaction(request.app.state.engine) as db:
        admin(request, db)
        start = 0 if cursor is None else marker(cursor, "members")[0]
        rows = db.execute(
            select(users)
            .where(users.c.id > start)
            .order_by(users.c.id)
            .limit(limit + 1)
        ).all()
        return Members(
            items=[member(db, r) for r in rows[:limit]],
            next_cursor=f"members.{rows[limit - 1].id}" if len(rows) > limit else None,
        )


@router.get("/admin/invitations")
def invitations(
    request: Request,
    limit: Limit = 30,
    cursor: str | None = None,
    active_only: bool = False,
) -> Invitations:
    with transaction(request.app.state.engine) as db:
        admin(request, db)
        c = grants.c
        query = select(grants).where(c.kind == "invite")
        if active_only:
            query = query.where(
                c.used_at.is_(None), c.revoked_at.is_(None), c.expires_at > now()
            )
        if cursor is not None:
            stamp, gid = marker(cursor, "invites")
            query = query.where(
                (c.created_at < stamp) | ((c.created_at == stamp) & (c.id < gid))
            )
        rows = db.execute(
            query.order_by(c.created_at.desc(), c.id.desc()).limit(limit + 1)
        ).all()
        more = None
        if len(rows) > limit:
            r = rows[limit - 1]
            more = f"invites.{r.created_at}.{r.id}"
        items = []
        for row in rows[:limit]:
            status = (
                "used"
                if row.used_at
                else "revoked"
                if row.revoked_at
                else "expired"
                if row.expires_at <= now()
                else "active"
            )
            items.append(
                Grant(
                    id=str(row.id),
                    status=status,
                    created_at=iso(row.created_at),
                    expires_at=iso(row.expires_at),
                )
            )
        return Invitations(items=items, next_cursor=more)


@router.delete("/admin/invitations/{id}", status_code=204)
def revoke(request: Request, id: int):
    with transaction(request.app.state.engine, write=True) as db:
        admin(request, db)
        row = db.execute(
            select(grants).where(grants.c.id == id, grants.c.kind == "invite")
        ).first()
        if not row:
            raise Problem(404, "not_found", "未找到邀请")
        if row.used_at:
            raise Problem(409, "grant_used", "邀请已使用")
        if not row.revoked_at:
            stamp = now()
            db.execute(
                grants.update()
                .where(grants.c.id == id)
                .values(revoked_at=stamp, updated_at=stamp)
            )


@router.post("/admin/members/{id}/password-resets", status_code=201)
def reset_link(request: Request, id: int) -> GrantIssue:
    with transaction(request.app.state.engine, write=True) as db:
        issuer = admin(request, db)
        target = db.execute(select(users).where(users.c.id == id)).first()
        if not target:
            raise Problem(404, "not_found", "未找到成员")
        if target.is_admin:
            raise Problem(403, "forbidden", "管理员请通过服务器终端重置")
        return issue(db, issuer.id, id)
