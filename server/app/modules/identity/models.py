from typing import Annotated, Literal
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import (
    BaseModel,
    ConfigDict,
    SecretStr,
    StringConstraints,
    field_validator,
)

from ..media.models import Media

Name = Annotated[
    str, StringConstraints(strip_whitespace=True, min_length=1, max_length=40)
]
Kind = Literal["web", "mobile"]


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)


class Login(Input):
    username: Name
    password: SecretStr
    client_kind: Kind

    @field_validator("password")
    @classmethod
    def valid_length(cls, value):
        if not 1 <= len(value) <= 128:
            raise ValueError("invalid length")
        return value


class Register(Login):
    @field_validator("password")
    @classmethod
    def min_length(cls, value):
        if len(value) < 12:
            raise ValueError("too short")
        return value


class Bootstrap(Register):
    bootstrap_code: SecretStr
    household_name: Annotated[
        str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)
    ]
    timezone: str

    @field_validator("timezone")
    @classmethod
    def zone(cls, value):
        try:
            ZoneInfo(value)
        except (ZoneInfoNotFoundError, ValueError) as exc:
            raise ValueError("invalid timezone") from exc
        return value


class Invite(Input):
    token: SecretStr


class Redeem(Register, Invite):
    pass


Preset = Literal["rice-smile", "rice-shy", "rice-happy", "rice-sleepy"]


class Member(BaseModel):
    id: str
    username: str
    nickname: str
    is_admin: bool
    avatar_preset: Preset | None = None
    avatar: Media | None = None
    rev: int


class Household(BaseModel):
    name: str
    instance_key: str
    timezone: str
    server_url: str
    rev: int


class Profile(BaseModel):
    member: Member
    household: Household
    csrf_token: str | None


class Auth(BaseModel):
    self: Profile
    expires_at: str
    access_token: str | None


class Grant(BaseModel):
    id: str
    kind: Literal["invite", "reset"] = "invite"
    status: Literal["active", "used", "expired", "revoked"] = "active"
    created_at: str
    expires_at: str


class GrantIssue(BaseModel):
    grant: Grant
    token: str


class Invitation(BaseModel):
    household_name: str
    expires_at: str
