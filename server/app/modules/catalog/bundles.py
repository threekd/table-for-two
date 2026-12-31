"""Portable dish settings. No server identifiers or personal history in exports."""

import hashlib
import json
import zipfile
from typing import Literal

from pydantic import Field, ValidationError
from sqlalchemy import func, select
from sqlalchemy.dialects.sqlite import insert

from app.db.schema_002 import categories, dish_tags, dishes
from app.modules.catalog.taxonomy import Id, Name, tags
from app.modules.identity.models import Input
from app.modules.identity.security import Problem, key
from app.modules.media.routes import authorize, bind_images, detach, folder

MAX_TOTAL = 128 * 1024**2
SLOTS = ("cover", "cutout")


class Package(Input):
    category: str | None = Field(None, max_length=100)
    tags: list[Name] = Field(default_factory=list, max_length=1000)
    summary: str | None = Field(None, max_length=2000)
    is_listed: bool = False
    cover: str | None = Field(None, pattern=r"^cover\.(jpg|png|webp)$")
    cutout: str | None = Field(None, pattern=r"^cutout\.(png|webp)$")
    cover_sha256: str | None = Field(None, pattern=r"^[0-9a-f]{64}$")
    cutout_sha256: str | None = Field(None, pattern=r"^[0-9a-f]{64}$")


class Choices(Input):
    fields: list[Literal["summary", "category", "tags", "cover", "cutout"]] = Field(
        default_factory=list
    )
    restore_listing: bool = False
    cover_id: Id | None = None
    cutout_id: Id | None = None


def packaged(info, raw):
    if not raw:
        return None
    try:
        package = Package.model_validate_json(raw)
    except ValidationError:
        raise Problem(422, "validation_failed", "菜品信息格式有误") from None
    if package.category is not None and not key(package.category):
        raise Problem(422, "validation_failed", "分类名称不能为空")
    info.content_digest = hashlib.sha256(
        (info.content_digest + package.model_dump_json()).encode()
    ).hexdigest()
    return package


def ensure(db, table, name, stamp, **extra):
    k = key(name)
    if not k:
        raise Problem(422, "validation_failed", "名称不能为空")
    db.execute(
        insert(table)
        .values(
            name=name.strip(), name_key=k, created_at=stamp, updated_at=stamp, **extra
        )
        .on_conflict_do_nothing()
    )
    return db.scalar(select(table.c.id).where(table.c.name_key == k))


def settings(db, config, user, target, p, choices, stamp):
    values = {}
    if not p:
        return values
    if not target:
        values["is_listed"] = p.is_listed and choices.restore_listing
    if not target or "summary" in choices.fields:
        values["summary"] = p.summary
    if not target or "category" in choices.fields:
        values["category_id"] = (
            ensure(
                db,
                categories,
                p.category,
                stamp,
                position=(db.scalar(select(func.max(categories.c.position))) or 0) + 1,
            )
            if p.category
            else None
        )
    for slot in SLOTS:
        attr = slot + "_id"
        media_id = getattr(choices, attr)
        if media_id and getattr(p, slot) and (not target or slot in choices.fields):
            values[attr] = int(media_id)
    if values.get("cover_id") and values.get("cover_id") == values.get("cutout_id"):
        raise Problem(422, "validation_failed", "两张图片请分别上传")
    bind_images(
        db,
        config,
        user,
        [values.get(s + "_id") for s in SLOTS],
        stamp,
        cutout=values.get("cutout_id"),
    )
    for s in SLOTS:
        i = values.get(s + "_id")
        if i and getattr(p, s + "_sha256") != checksum(
            folder(config) / authorize(db, config, i, user).storage_key
        ):
            raise Problem(409, "import_changed", "图片已改变，请重新预览")
    return values


def checksum(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def finish(db, dish_id, old, p, choices, stamp):
    if not p:
        return
    if old:
        detach(db, {old.cover_id, old.cutout_id}, stamp)
        if "tags" not in choices.fields:
            return
    for tag in p.tags:
        i = ensure(db, tags, tag.name, stamp, tone=tag.tone)
        db.execute(
            insert(dish_tags)
            .values(dish_id=dish_id, tag_id=i, created_at=stamp)
            .on_conflict_do_nothing()
        )


def write_package(db, config, user, archive, prefix, dish_id, body):
    row = db.execute(select(dishes).where(dishes.c.id == dish_id)).one()
    p = Package(
        summary=row.summary,
        is_listed=bool(row.is_listed),
        category=db.scalar(
            select(categories.c.name).where(categories.c.id == row.category_id)
        ),
        tags=[
            Name(name=t.name, tone=t.tone)
            for t in db.execute(
                select(tags)
                .join(dish_tags, dish_tags.c.tag_id == tags.c.id)
                .where(dish_tags.c.dish_id == dish_id)
                .order_by(tags.c.position, tags.c.id)
            )
        ],
    )
    archive.writestr(prefix + "/recipe.md", body)
    for slot in SLOTS:
        i = getattr(row, slot + "_id")
        if i:
            image = authorize(db, config, i, user)
            ext = {"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp"}[
                image.mime_type
            ]
            name = slot + "." + ext
            setattr(p, slot, name)
            setattr(p, slot + "_sha256", checksum(folder(config) / image.storage_key))
            archive.write(
                folder(config) / image.storage_key,
                prefix + "/" + name,
                compress_type=zipfile.ZIP_STORED,
            )
    archive.writestr(
        prefix + "/dish.json", json.dumps(p.model_dump(), ensure_ascii=False, indent=2)
    )
    if sum(x.file_size for x in archive.infolist()) > MAX_TOTAL - 65536:
        raise Problem(413, "payload_too_large", "菜谱包超过 128 MiB，请分批导出")
