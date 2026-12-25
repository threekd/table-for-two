"""Private stable Android channel. The publisher atomically replaces the index."""

import json
import os
from pathlib import Path
from typing import Literal

from fastapi import APIRouter, Request
from fastapi.responses import FileResponse
from pydantic import AwareDatetime, BaseModel, Field, computed_field

from app.db.database import transaction

from .identity.routes import check_session
from .identity.security import Problem

PREFIX = "/app-updates/android"
router = APIRouter(prefix=PREFIX)


class Release(BaseModel):
    platform: Literal["android"]
    channel: Literal["stable"]
    version_code: int = Field(gt=0, strict=True)
    version_name: str = Field(pattern=r"^\d+\.\d+\.\d+$")
    file_size: int = Field(gt=0, le=512 * 1024 * 1024)
    sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    published_at: AwareDatetime
    release_notes: list[str] = Field(min_length=1, max_length=20)
    minimum_supported_code: int = 1

    @computed_field
    @property
    def download_path(self) -> str:
        return f"/api/v1{PREFIX}/{self.version_code}/download"


class History(BaseModel):
    items: list[Release]


def root():
    return Path(os.getenv("TFT_ANDROID_RELEASES", "/app-releases/android"))


def catalog(request: Request) -> list[Release]:
    with transaction(request.app.state.engine) as db:
        check_session(request, db)
    index = root() / "current.json"
    if not index.exists():
        return []
    builds = json.loads(index.read_bytes())["builds"]
    if (
        not isinstance(builds, list)
        or len(builds) > 3
        or any(type(i) is not int or i <= 0 for i in builds)
        or sorted(set(builds), reverse=True) != builds
    ):
        raise Problem(503, "bad_channel", "更新目录异常")
    items = []
    for build in builds:
        directory = root() / str(build)
        item = Release.model_validate_json((directory / "release.json").read_bytes())
        if (
            item.version_code != build
            or (directory / "app.apk").stat().st_size != item.file_size
        ):
            raise Problem(503, "bad_channel", "更新包异常")
        items.append(item)
    return items


@router.get("/latest")
def latest(request: Request) -> Release:
    items = catalog(request)
    if not items:
        raise Problem(404, "no_release", "暂无可用版本")
    return items[0]


@router.get("/releases")
def history(request: Request) -> History:
    return History(items=catalog(request))


@router.get(
    "/{build}/download",
    response_class=FileResponse,
    responses={
        206: {"description": "Partial APK"},
        416: {"description": "Invalid range"},
    },
)
def download(request: Request, build: int):
    for item in catalog(request):
        if item.version_code == build:
            if "," in request.headers.get("range", ""):
                raise Problem(416, "invalid_range", "仅支持单段下载")
            return FileResponse(
                root() / str(build) / "app.apk",
                media_type="application/vnd.android.package-archive",
                filename=f"Table-for-Two-{item.version_name}-{build}.apk",
                headers={
                    "ETag": f'"{item.sha256}"',
                    "X-Content-Type-Options": "nosniff",
                },
            )
    raise Problem(404, "no_release", "该版本已撤回或不存在")
