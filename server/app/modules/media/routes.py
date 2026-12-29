"""Private originals and rebuildable thumbnails, stored next to each SQLite instance."""

from io import BytesIO
from typing import Literal
from uuid import uuid4

from fastapi import APIRouter, Request, Response, UploadFile
from PIL import Image, ImageOps
from sqlalchemy import or_, select

from app.db.database import transaction
from app.db.schema_001 import media, users
from app.db.schema_002 import dishes
from app.db.schema_004 import meal_photos, wishes
from app.db.schema_006 import pictures
from app.modules.identity.routes import check_session
from app.modules.identity.security import Problem, now

from .models import Media, info

router = APIRouter()
LIMIT = 15 * 1024**2


def folder(settings):
    return settings.db_path.with_suffix(".media")


def inspect(data):
    if len(data) > LIMIT:
        raise Problem(413, "payload_too_large", "图片不能超过 15 MiB")
    try:
        with Image.open(BytesIO(data), formats=["JPEG", "PNG", "WEBP"]) as im:
            if im.width * im.height > 40000000:
                raise Problem(413, "payload_too_large", "图片不能超过 4000 万像素")
            if getattr(im, "is_animated", False):
                raise ValueError()
            mime = Image.MIME[im.format]
            im.load()
            image = ImageOps.exif_transpose(im)
            alpha = (
                image.has_transparency_data
                and image.convert("RGBA").getchannel("A").getextrema()[0] < 255
            )
            size = image.size
            image.thumbnail((480, 480), Image.Resampling.LANCZOS)
            out = BytesIO()
            image.convert("RGBA" if alpha else "RGB").save(out, "WEBP", quality=85)
            return mime, size, alpha, out.getvalue()
    except Image.DecompressionBombError:
        raise Problem(413, "payload_too_large", "图片尺寸过大") from None
    except (OSError, ValueError, SyntaxError, OverflowError, KeyError):
        raise Problem(
            415, "unsupported_media_type", "请选择有效的静态 JPEG、PNG 或 WebP 图片"
        ) from None


def dish_reference(i):
    return (
        select(dishes.c.id)
        .where(or_(dishes.c.cover_id == i, dishes.c.cutout_id == i))
        .exists()
    )


def personal_reference(i):
    # Archived wishes still own their images.
    return or_(
        select(users.c.id).where(users.c.avatar_id == i).exists(),
        select(pictures.c.id).where(pictures.c.media_id == i).exists(),
        select(meal_photos.c.meal_id).where(meal_photos.c.media_id == i).exists(),
        select(wishes.c.id).where(wishes.c.image_id == i).exists(),
    )


def referenced(db, i):
    return db.scalar(select(or_(dish_reference(i), personal_reference(i))))


def authorize(db, settings, i, user):
    row = db.execute(select(media).where(media.c.id == i)).first()
    if (
        not row
        or (row.uploaded_by != user and not referenced(db, i))
        or not (folder(settings) / row.storage_key).is_file()
    ):
        raise Problem(404, "not_found", "图片不可用，请重新上传")
    return row


def bind_images(db, settings, user, ids, stamp, *, previous=(), cutout=None):
    """previous must come from this target's persisted links, never the request."""
    for i in set(ids) - {None}:
        row = authorize(db, settings, i, user)
        if i not in previous and (
            row.uploaded_by != user or row.bound_at is not None or referenced(db, i)
        ):
            raise Problem(404, "not_found", "图片不可用，请重新上传")
        if i == cutout and not row.storage_key.endswith(".alpha"):
            raise Problem(
                422,
                "validation_failed",
                "透明图需要包含透明像素，请上传透明 PNG 或 WebP",
            )
        db.execute(
            media.update()
            .where(media.c.id == i)
            .values(
                updated_at=stamp, bound_at=row.bound_at or stamp, unreferenced_at=None
            )
        )


def wish_cover(db, settings, user, wish_id, stamp):
    """Resolve the sole allowed shared cover from the wish in the write transaction."""
    image_id = db.scalar(select(wishes.c.image_id).where(wishes.c.id == wish_id))
    if image_id is None:
        raise Problem(404, "not_found", "愿望图片不可用")
    bind_images(db, settings, user, [image_id], stamp, previous={image_id})
    return image_id


def detach(db, previous, stamp):
    for i in previous - {None}:
        if not referenced(db, i):
            db.execute(
                media.update()
                .where(media.c.id == i, media.c.unreferenced_at.is_(None))
                .values(unreferenced_at=stamp, updated_at=stamp)
            )


@router.post("/media", status_code=201)
def upload(request: Request, file: UploadFile, transparent: bool = False) -> Media:
    with transaction(request.app.state.engine) as db:
        check_session(request, db)
    data = file.file.read(LIMIT + 1)
    mime, (width, height), alpha, thumb = inspect(data)
    if transparent and not alpha:
        raise Problem(
            422, "validation_failed", "图片没有透明区域，请选择透明 PNG 或 WebP"
        )
    root = folder(request.app.state.settings)
    root.mkdir(parents=True, exist_ok=True)
    name = uuid4().hex + (".alpha" if alpha else "")
    original, small = root / name, root / (name + ".webp")
    try:
        original.write_bytes(data)
        small.write_bytes(thumb)
        with transaction(request.app.state.engine, write=True) as db:
            user, _, _ = check_session(request, db)
            row = db.execute(
                media.insert()
                .values(
                    storage_key=name,
                    mime_type=mime,
                    byte_size=len(data),
                    width=width,
                    height=height,
                    uploaded_by=user.id,
                    created_at=now(),
                    updated_at=now(),
                )
                .returning(media)
            ).one()
            return info(row)
    except Exception:
        original.unlink(missing_ok=True)
        small.unlink(missing_ok=True)
        raise


@router.get("/media/{media_id}")
def metadata(request: Request, media_id: int) -> Media:
    with transaction(request.app.state.engine) as db:
        user, _, _ = check_session(request, db)
        return info(authorize(db, request.app.state.settings, media_id, user.id))


@router.get("/media/{media_id}/content", response_class=Response)
def content(
    request: Request,
    media_id: int,
    variant: Literal["original", "thumbnail"] = "thumbnail",
):
    settings = request.app.state.settings
    with transaction(request.app.state.engine) as db:
        user, _, web_proof = check_session(request, db)
        row = authorize(db, settings, media_id, user.id)
        # Replacing an image creates a new media ID and therefore a new URL.
        if web_proof and db.scalar(
            select(dish_reference(media_id) & ~personal_reference(media_id))
        ):
            request.state.cache_dish_image = True
    path = folder(settings) / row.storage_key
    mime = row.mime_type
    if variant == "thumbnail":
        thumb = path.with_name(path.name + ".webp")
        mime = "image/webp"
        if not thumb.exists():
            data = inspect(path.read_bytes())[-1]
            tmp = thumb.with_name(uuid4().hex + ".tmp")
            tmp.write_bytes(data)
            tmp.replace(thumb)
        path = thumb
    return Response(
        path.read_bytes(),
        media_type=mime,
        headers={
            "X-Content-Type-Options": "nosniff",
            "Cross-Origin-Resource-Policy": "same-origin",
        },
    )
