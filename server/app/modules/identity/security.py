import hashlib
import hmac
import secrets
import time
import unicodedata
from collections import OrderedDict
from datetime import UTC, datetime
from threading import Lock

from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from fastapi import HTTPException, Request

COOKIE = "__Host-tft"
DAY = 86400000
hasher = PasswordHasher()


def secret():
    return secrets.token_urlsafe(32)


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def csrf(token):
    return hmac.digest(token.encode(), b"tft-csrf-v1", "sha256").hex()


def now():
    return time.time_ns() // 1000000


def iso(stamp):
    return (
        datetime.fromtimestamp(stamp / 1000, UTC)
        .isoformat(timespec="milliseconds")
        .replace("+00:00", "Z")
    )


def key(name):
    return unicodedata.normalize("NFKC", name).strip().casefold()


class Problem(HTTPException):
    def __init__(self, status, code, message, headers=None):
        self.code = code
        super().__init__(status, detail=message, headers=headers)


class Limiter:
    """Bounded fixed windows for the single-process family instance."""

    def __init__(self):
        self.entries = OrderedDict()
        self.lock = Lock()

    def check(self, bucket, limit):
        window = int(time.monotonic() // 60)
        with self.lock:
            count = self.entries.get((window, bucket), 0)
            if count >= limit:
                raise Problem(
                    429,
                    "rate_limited",
                    "请求过于频繁，请稍后重试",
                    {"Retry-After": "60"},
                )
            self.entries[window, bucket] = count + 1
            if len(self.entries) > 4096:
                self.entries.popitem(last=False)


def public_write(request: Request, kind=None, account=None):
    origin = request.headers.get("origin")
    if (
        origin is not None or kind == "web"
    ) and origin != request.app.state.settings.server_url:
        raise Problem(403, "csrf_failed", "请从当前餐桌页面操作")
    if kind == "mobile" and origin is not None:
        raise Problem(403, "forbidden", "请使用网页登录")
    limiter = request.app.state.limiter
    limiter.check(("source", request.client.host if request.client else ""), 40)
    if account:
        limiter.check(("account", key(account)), 10)


def verify_password(stored, password):
    try:
        return hasher.verify(stored, password)
    except VerifyMismatchError:
        return False
