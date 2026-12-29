from secrets import compare_digest
from uuid import uuid4

from fastapi import APIRouter, Request, Response
from sqlalchemy import inspect, select, update

from app.db.database import transaction
from app.db.schema_001 import grants, household, media, sessions, users
from app.db.schema_007 import presets

from ..media.models import info
from .models import (
    Auth,
    Bootstrap,
    Grant,
    GrantIssue,
    Household,
    Input,
    Invitation,
    Invite,
    Login,
    Member,
    Profile,
    Redeem,
)
from .security import (
    COOKIE,
    DAY,
    Problem,
    csrf,
    digest,
    hasher,
    iso,
    key,
    now,
    public_write,
    secret,
    verify_password,
)

router = APIRouter()


def member(db, user):
    image = (
        db.execute(select(media).where(media.c.id == user.avatar_id)).first()
        if user.avatar_id
        else None
    )
    return Member(
        id=str(user.id),
        username=user.username,
        nickname=user.nickname,
        is_admin=bool(user.is_admin),
        rev=user.rev,
        avatar_preset=db.scalar(
            select(presets.c.preset).where(presets.c.user_id == user.id)
        )
        if inspect(db.connection()).has_table("avatar_presets")
        else None,
        avatar=info(image) if image else None,
    )


def profile(request, db, user, csrf_token):
    family = db.execute(select(household)).mappings().one()
    return Profile(
        member=member(db, user),
        household=Household(**family, server_url=request.app.state.settings.server_url),
        csrf_token=csrf_token,
    )


def check_session(request, db):
    cookie = request.cookies.get(COOKIE)
    auth = request.headers.get("authorization")
    if cookie is not None and auth is not None:
        raise Problem(400, "invalid_request", "不能混用登录凭证")
    web = cookie is not None
    token = cookie if web else (auth or "").removeprefix("Bearer ")
    expired = Problem(401, "session_expired", "登录已失效，请重新登录")
    if not token or (not web and not auth.startswith("Bearer ")):
        raise expired
    row = (
        db.execute(
            select(sessions).where(
                sessions.c.token_digest == digest(token),
                sessions.c.client_kind == ("web" if web else "mobile"),
                sessions.c.revoked_at.is_(None),
                sessions.c.expires_at > now(),
            )
        )
        .mappings()
        .first()
    )
    if not row:
        raise expired
    proof = csrf(token) if web else None
    if (
        web
        and request.method != "GET"
        and (
            request.headers.get("origin") != request.app.state.settings.server_url
            or not compare_digest(proof, request.headers.get("x-csrf-token", ""))
        )
    ):
        raise Problem(403, "csrf_failed", "页面已失效，请刷新后再试")
    user = db.execute(select(users).where(users.c.id == row.user_id)).mappings().one()
    return user, row.id, proof


def start_session(request, response, db, user, kind):
    token = secret()
    stamp = now()
    web = kind == "web"
    age = (7 if web else 30) * DAY
    db.execute(
        sessions.insert().values(
            user_id=user.id,
            client_kind=kind,
            token_digest=digest(token),
            created_at=stamp,
            updated_at=stamp,
            expires_at=stamp + age,
        )
    )
    if web:
        response.set_cookie(
            COOKIE,
            token,
            max_age=age // 1000,
            secure=True,
            httponly=True,
            samesite="lax",
            path="/",
        )
    return Auth(
        self=profile(request, db, user, csrf(token) if web else None),
        expires_at=iso(stamp + age),
        access_token=None if web else token,
    )


def valid_grant(db, token, kind):
    row = (
        db.execute(
            select(grants).where(
                grants.c.kind == kind,
                grants.c.token_digest == digest(token),
                grants.c.revoked_at.is_(None),
                grants.c.used_at.is_(None),
                grants.c.expires_at.is_(None) | (grants.c.expires_at > now()),
            )
        )
        .mappings()
        .first()
    )
    if not row:
        raise Problem(410, "grant_unavailable", "凭证已失效，请获取新的凭证")
    return row


def register(request, response, data):
    public_write(request, data.client_kind, data.username)
    first = isinstance(data, Bootstrap)
    token = (data.bootstrap_code if first else data.token).get_secret_value()
    kind = "bootstrap" if first else "invite"
    engine = request.app.state.engine

    def check(db):
        if first and db.scalar(select(household.c.id)):
            raise Problem(409, "already_initialized", "餐桌已创建，请登录")
        return valid_grant(db, token, kind)

    with transaction(engine) as db:
        check(db)
    hashed = hasher.hash(data.password.get_secret_value())
    with transaction(engine, write=True) as db:
        grant = check(db)
        if db.scalar(
            select(users.c.id).where(users.c.username_key == key(data.username))
        ):
            raise Problem(409, "name_taken", "用户名已被使用，请换一个")
        stamp = now()
        used = db.execute(
            update(grants)
            .where(
                grants.c.id == grant.id,
                grants.c.used_at.is_(None),
                grants.c.revoked_at.is_(None),
                grants.c.expires_at.is_(None) | (grants.c.expires_at > stamp),
            )
            .values(used_at=stamp, updated_at=stamp)
        )
        if used.rowcount != 1:
            raise Problem(410, "grant_unavailable", "凭证已失效")
        if first:
            db.execute(
                household.insert().values(
                    id=1,
                    name=data.household_name,
                    timezone=data.timezone,
                    instance_key=uuid4().hex,
                    created_at=stamp,
                    updated_at=stamp,
                )
            )
        user = (
            db.execute(
                users.insert()
                .values(
                    username=data.username,
                    username_key=key(data.username),
                    nickname=data.username,
                    password_hash=hashed,
                    is_admin=first,
                    created_at=stamp,
                    updated_at=stamp,
                )
                .returning(users)
            )
            .mappings()
            .one()
        )
        return start_session(request, response, db, user, data.client_kind)


@router.post("/bootstrap", status_code=201)
def bootstrap(request: Request, response: Response, data: Bootstrap) -> Auth:
    return register(request, response, data)


@router.post("/invitations/redeem", status_code=201)
def redeem(request: Request, response: Response, data: Redeem) -> Auth:
    return register(request, response, data)


@router.post("/invitations/inspect")
def inspect_invitation(request: Request, data: Invite) -> Invitation:
    public_write(request)
    with transaction(request.app.state.engine) as db:
        grant = valid_grant(db, data.token.get_secret_value(), "invite")
        return Invitation(
            household_name=db.scalar(select(household.c.name)),
            expires_at=iso(grant.expires_at),
        )


@router.post("/sessions", status_code=201)
def login(request: Request, response: Response, data: Login) -> Auth:
    public_write(request, data.client_kind, data.username)
    engine = request.app.state.engine
    with transaction(engine) as db:
        user = (
            db.execute(select(users).where(users.c.username_key == key(data.username)))
            .mappings()
            .first()
        )
    invalid = Problem(401, "invalid_credentials", "用户名或密码不正确")
    if (
        not verify_password(
            user.password_hash if user else request.app.state.dummy,
            data.password.get_secret_value(),
        )
        or not user
    ):
        raise invalid
    with transaction(engine, write=True) as db:
        current = (
            db.execute(select(users).where(users.c.id == user.id)).mappings().first()
        )
        if not current or current.password_hash != user.password_hash:
            raise invalid
        return start_session(request, response, db, current, data.client_kind)


@router.get("/me")
def me(request: Request) -> Profile:
    with transaction(request.app.state.engine) as db:
        user, _, proof = check_session(request, db)
        return profile(request, db, user, proof)


def end_web_session(response: Response):
    response.delete_cookie(COOKIE, secure=True, httponly=True, samesite="lax")
    # Leave local drafts and preferences intact.
    response.headers["Clear-Site-Data"] = '"cache"'


@router.delete("/sessions/current", status_code=204)
def logout(request: Request, response: Response):
    with transaction(request.app.state.engine, write=True) as db:
        _, sid, proof = check_session(request, db)
        stamp = now()
        db.execute(
            update(sessions)
            .where(sessions.c.id == sid)
            .values(revoked_at=stamp, updated_at=stamp)
        )
        if proof:
            end_web_session(response)


class InviteOptions(Input):
    expected_active: list[str]
    replace_active: bool = False


@router.post("/admin/invitations", status_code=201)
def invite(request: Request, options: InviteOptions | None = None) -> GrantIssue:
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        if not user.is_admin:
            raise Problem(403, "forbidden", "只有管理员可以邀请成员")
        if options is not None:
            stamp = now()
            c = grants.c
            active = (
                (c.kind == "invite")
                & c.revoked_at.is_(None)
                & c.used_at.is_(None)
                & (c.expires_at > stamp)
            )
            ids = {str(i) for i in db.scalars(select(c.id).where(active))}
            if ids != set(options.expected_active):
                raise Problem(
                    409, "invites_changed", "有效邀请已变化，请核对后重新邀请"
                )
            if options.replace_active:
                db.execute(
                    update(grants)
                    .where(active)
                    .values(revoked_at=stamp, updated_at=stamp)
                )
        return issue(db, user.id)


def issue(db, issuer, target=None):
    token = secret()
    stamp = now()
    kind = "reset" if target else "invite"
    expires = stamp + (30 * 60 * 1000 if target else DAY)
    gid = db.scalar(
        grants.insert()
        .values(
            kind=kind,
            token_digest=digest(token),
            issuer_id=issuer,
            target_id=target,
            created_at=stamp,
            updated_at=stamp,
            expires_at=expires,
        )
        .returning(grants.c.id)
    )
    return GrantIssue(
        grant=Grant(
            id=str(gid), kind=kind, created_at=iso(stamp), expires_at=iso(expires)
        ),
        token=token,
    )
