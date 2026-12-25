"""One file per transaction. Preview is stateless and never persists uploads."""

import hashlib
import io
import json
import re
import unicodedata
import zipfile
from typing import Literal
from urllib.parse import quote

from fastapi import APIRouter, Form, Query, Request, Response, UploadFile
from pydantic import BaseModel, Field, ValidationError
from sqlalchemy import or_, select
from sqlalchemy.dialects.sqlite import insert

from app.db.database import transaction
from app.db.schema_002 import dish_tags, dishes, recipes, tags
from app.db.schema_003 import imports
from app.modules.catalog import bundles
from app.modules.catalog.routes import Summary, detail, write_body
from app.modules.identity.models import Input
from app.modules.identity.routes import check_session
from app.modules.identity.security import Problem, iso, key, now
from app.modules.recipes.legacy import History, prepare, tag_names
from app.modules.recipes.parser import VERSION, Issue, Preview, parse

router = APIRouter()
LIMIT = 1024**2


class Match(BaseModel):
    dish: Summary
    reasons: list[str]


class ImportPreview(BaseModel):
    filename: str
    content_digest: str
    parser_version: str = VERSION
    kind: Literal["template", "invalid", "dish_only", "recipe"]
    suggested_name: str | None = None
    preview: Preview | None = None
    markdown: str | None = None
    metadata: dict = Field(default_factory=dict)
    history: list[History] = Field(default_factory=list)
    matches: list[Match] = Field(default_factory=list)
    issues: list[Issue] = Field(default_factory=list)


class Decision(Input):
    content_digest: str
    parser_version: str
    action: Literal["create", "update", "create_dish_only"]
    confirmed_name: str = Field(min_length=1, max_length=100)
    target_id: str | None = None
    rev: int | None = None
    matched_ids: list[str]
    options: bundles.Choices = Field(default_factory=bundles.Choices)
    as_copy: bool = False


class Result(BaseModel):
    outcome: Literal["created", "updated", "skipped"]
    dish: Summary
    import_id: str
    issues: list[Issue]


class Record(BaseModel):
    id: str
    filename: str
    created_at: str
    metadata: dict
    history: list[History]


class Records(BaseModel):
    items: list[Record]
    next_cursor: str | None


class Export(Input):
    dish_ids: list[str] = Field(min_length=1, max_length=100)
    format: Literal["markdown", "package"]


def read(request, file):
    with transaction(request.app.state.engine) as db:
        check_session(request, db)
    filename = (file.filename or "").replace("\\", "/").split("/")[-1]
    if not filename.lower().endswith((".md", ".markdown")):
        raise Problem(415, "unsupported_media_type", "请选择 Markdown 文件")
    data = file.file.read(LIMIT + 1)
    if len(data) > LIMIT:
        raise Problem(413, "payload_too_large", "每个文件最多 1 MiB")
    return data, ImportPreview(
        filename=filename,
        kind="invalid",
        content_digest=hashlib.sha256(data).hexdigest(),
    )


def analyze(info, data, rename, packed=None):
    if not packed and info.filename.casefold() == "readme.md":
        info.kind = "template"
        return None
    try:
        if packed:
            body = data.decode("utf-8-sig")
            parsed = parse(body)
            if not parsed.name or "\x00" in body:
                raise ValueError("菜谱包正文缺少有效的一级标题")
            if rename and rename != parsed.name:
                if len(rename) > 100 or len(rename.splitlines()) != 1:
                    raise ValueError("请输入单行菜名")
                body = re.sub(
                    r"(?m)^#\s+[^\r\n]+", lambda _: "# " + rename, body, count=1
                )
                parsed = parse(body)
                if parsed.name != rename:
                    raise ValueError("无法替换菜谱标题")
            meta, history, warnings = {}, [], []
        else:
            meta, history, body, parsed, warnings = prepare(info.filename, data, rename)
    except (ValueError, RecursionError) as e:
        info.issues = [
            Issue(
                code="invalid_file",
                message=str(e) if isinstance(e, ValueError) else "文件嵌套过深",
            )
        ]
        return None
    info.markdown = body
    info.metadata = meta
    info.history = history
    info.suggested_name = parsed.name
    info.preview = parsed
    info.issues = warnings + parsed.issues
    if len(body.encode()) > LIMIT:
        info.issues.append(Issue(code="too_large", message="转换后的正文超过 1 MiB"))
    elif parsed.can_save:
        info.kind = "recipe" if parsed.content.steps else "dish_only"
    return body


def permalink(info):
    return info.metadata.get("permalink", "").strip() or None


def matches(db, info, user_id, as_copy=False):
    reasons = {}
    same = db.scalar(
        select(dishes.c.id).where(dishes.c.name_key == key(info.suggested_name))
    )
    if same:
        reasons[same] = {"name"}
    link = None if as_copy else permalink(info)
    condition = imports.c.content_digest == info.content_digest
    if link:
        condition = or_(condition, imports.c.permalink == link)
    for r in db.execute(
        select(imports.c.dish_id, imports.c.content_digest, imports.c.permalink).where(
            condition
        )
    ):
        hit = reasons.setdefault(r.dish_id, set())
        if link and r.permalink == link:
            hit.add("permalink")
        if r.content_digest == info.content_digest:
            hit.add("digest")
    return [
        Match(dish=detail(db, i, user_id), reasons=sorted(why))
        for i, why in reasons.items()
    ]


@router.post("/dish-imports/preview")
def preview(
    request: Request,
    file: UploadFile,
    confirmed_name: str | None = Form(None),
    package: str | None = Form(None),
    as_copy: bool = Form(False),
) -> ImportPreview:
    data, info = read(request, file)
    packed = bundles.packaged(info, package)
    if analyze(info, data, confirmed_name, packed) and info.kind != "invalid":
        with transaction(request.app.state.engine) as db:
            user, _, _ = check_session(request, db)
            info.matches = matches(db, info, user.id, as_copy)
    return info


def attach_tags(db, dish_id, meta, stamp):
    for name in tag_names(meta):
        k = key(name)
        if not k:
            continue
        db.execute(
            insert(tags)
            .values(name=name, name_key=k, created_at=stamp, updated_at=stamp)
            .on_conflict_do_nothing()
        )
        tag_id = db.scalar(select(tags.c.id).where(tags.c.name_key == k))
        db.execute(
            insert(dish_tags)
            .values(dish_id=dish_id, tag_id=tag_id, created_at=stamp)
            .on_conflict_do_nothing()
        )


def changed():
    raise Problem(409, "import_changed", "文件、匹配结果或目标菜谱已改变，请重新预览")


@router.post("/dish-imports/commit", responses={201: {"model": Result}})
def commit(
    request: Request,
    response: Response,
    file: UploadFile,
    decision: str = Form(),
    package: str | None = Form(None),
) -> Result:
    data, info = read(request, file)
    try:
        choice = Decision.model_validate_json(decision)
    except ValidationError:
        raise Problem(422, "validation_failed", "请检查导入选项") from None
    packed = bundles.packaged(info, package)
    if choice.content_digest != info.content_digest:
        changed()
    body = analyze(info, data, choice.confirmed_name, packed)
    if info.kind not in ("recipe", "dish_only") or not choice.confirmed_name.strip():
        raise Problem(422, "recipe_invalid", "请先修正文件并重新预览")
    with transaction(request.app.state.engine, write=True) as db:
        user, _, _ = check_session(request, db)
        hits = matches(db, info, user.id, choice.as_copy)
        if len(hits) > 1:
            changed()
        if hits and "digest" in hits[0].reasons:
            dish = hits[0].dish
            original = db.scalar(
                select(imports.c.id).where(
                    imports.c.dish_id == int(dish.id),
                    imports.c.content_digest == info.content_digest,
                )
            )
            return Result(
                dish=dish,
                import_id=str(original),
                issues=info.issues,
                outcome="skipped",
            )
        if choice.parser_version != VERSION or choice.matched_ids != [
            m.dish.id for m in hits
        ]:
            changed()
        if choice.as_copy and hits:
            changed()
        stamp = now()
        old = (
            db.execute(
                select(dishes).where(dishes.c.id == int(hits[0].dish.id))
            ).first()
            if hits
            else None
        )
        name = info.suggested_name
        values = {
            "name": name,
            "name_key": key(name),
            "updated_at": stamp,
            "updated_by": user.id,
            **bundles.settings(
                db,
                request.app.state.settings,
                user.id,
                old,
                packed,
                choice.options,
                stamp,
            ),
        }
        if hits:
            target = hits[0].dish
            if (
                choice.action != "update"
                or choice.target_id != target.id
                or choice.rev != target.rev
            ):
                changed()
            dish_id = int(target.id)
            # A title-only import cannot replace an existing recipe or desync its H1.
            if name != target.name:
                body = analyze(info, data, target.name, packed)
                if info.kind == "invalid":
                    changed()
            if info.kind == "dish_only" or name != target.name:
                values.update(name=target.name, name_key=key(target.name))
            db.execute(
                dishes.update()
                .where(dishes.c.id == dish_id)
                .values(**values, rev=target.rev + 1)
            )
        else:
            expected = "create" if info.kind == "recipe" else "create_dish_only"
            if (
                choice.action != expected
                or choice.target_id is not None
                or choice.rev is not None
            ):
                changed()
            dish_id = db.scalar(
                dishes.insert()
                .values(**values, created_at=stamp, created_by=user.id)
                .returning(dishes.c.id)
            )
            response.status_code = 201
        if info.kind == "recipe" or not hits:
            write_body(db, dish_id, body, info.preview, stamp)
        if not hits or "tags" in choice.options.fields:
            attach_tags(db, dish_id, info.metadata, stamp)
        bundles.finish(db, dish_id, old, packed, choice.options, stamp)
        info.metadata["_exchange"] = {
            "package": packed.model_dump() if packed else None,
            "action": "update" if hits else "create",
        }
        original = db.scalar(
            imports.insert()
            .values(
                dish_id=dish_id,
                filename=info.filename,
                created_at=stamp,
                imported_by=user.id,
                original_bytes=data,
                content_digest=info.content_digest,
                permalink=None if choice.as_copy else permalink(info),
                metadata_json=json.dumps(info.metadata),
                history_json=json.dumps([h.model_dump() for h in info.history]),
            )
            .returning(imports.c.id)
        )
        return Result(
            dish=detail(db, dish_id, user.id),
            import_id=str(original),
            issues=info.issues,
            outcome="updated" if hits else "created",
        )


@router.get("/dishes/{dish_id}/imports")
def records(
    request: Request,
    dish_id: int,
    limit: int = Query(30, ge=1, le=100),
    cursor: str | None = None,
) -> Records:
    with transaction(request.app.state.engine) as db:
        check_session(request, db)
        if not db.scalar(select(dishes.c.id).where(dishes.c.id == dish_id)):
            raise Problem(404, "not_found", "找不到这道菜")
        c = imports.c
        q = select(
            c.id, c.filename, c.created_at, c.metadata_json, c.history_json
        ).where(c.dish_id == dish_id)
        if cursor:
            if not re.fullmatch(r"[1-9]\d{0,17}", cursor):
                raise Problem(400, "invalid_cursor", "请刷新归档")
            q = q.where(c.id < int(cursor))
        rows = db.execute(q.order_by(c.id.desc()).limit(limit + 1)).all()
        return Records(
            items=[
                Record(
                    id=str(r.id),
                    filename=r.filename,
                    created_at=iso(r.created_at),
                    metadata=json.loads(r.metadata_json),
                    history=json.loads(r.history_json),
                )
                for r in rows[:limit]
            ],
            next_cursor=str(rows[limit - 1].id) if len(rows) > limit else None,
        )


def safe(name):
    name = unicodedata.normalize("NFKC", name)
    value = re.sub(r'[\x00-\x1f\\/:*?"<>|]', "_", name).strip(" .")[:78] or "recipe"
    if re.match(r"(?i)^(con|prn|aux|nul|com\d|lpt\d)(\.|$)", value):
        value = "_" + value
    return value


def download(name, data, mime):
    return Response(
        data,
        media_type=mime,
        headers={
            "Content-Disposition": "attachment; filename*=UTF-8''"
            + quote(name, safe=""),
            "X-Content-Type-Options": "nosniff",
        },
    )


@router.get("/dishes/{dish_id}/imports/{import_id}/original", response_class=Response)
def original(request: Request, dish_id: int, import_id: int):
    with transaction(request.app.state.engine) as db:
        check_session(request, db)
        r = db.execute(
            select(imports.c.filename, imports.c.original_bytes).where(
                imports.c.id == import_id, imports.c.dish_id == dish_id
            )
        ).first()
        if not r:
            raise Problem(404, "not_found", "未找到归档")
        return download(r.filename, r.original_bytes, "application/octet-stream")


@router.post("/dish-exports", response_class=Response)
def export(request: Request, selection: Export):
    ids = selection.dish_ids
    if len(set(ids)) != len(ids) or any(
        not re.fullmatch(r"[1-9]\d{0,17}", i) for i in ids
    ):
        raise Problem(422, "validation_failed", "请选择不同的菜品")
    output = io.BytesIO()
    with (
        transaction(request.app.state.engine) as db,
        zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as archive,
    ):
        user, _, _ = check_session(request, db)
        folders = []
        used = {"readme.md", "manifest.json.md"}
        for i in ids:
            row = db.execute(
                select(dishes.c.name, recipes.c.markdown)
                .outerjoin(recipes)
                .where(dishes.c.id == int(i))
            ).first()
            if not row:
                raise Problem(404, "not_found", "选中的菜品不存在")
            base = safe(row.name)
            filename = base + ".md"
            suffix = 0
            while filename.casefold() in used:
                suffix += 1
                base = safe(row.name) + "-" + str(suffix)
                filename = base + ".md"
            used.add(filename.casefold())
            data = (row.markdown or "# " + row.name + "\n").encode()
            if selection.format == "package":
                folders.append(base)
                bundles.write_package(
                    db, request.app.state.settings, user.id, archive, base, int(i), data
                )
                continue
            if len(ids) == 1:
                return download(filename, data, "text/markdown")
            archive.writestr(filename, data)
        if folders:
            archive.writestr(
                "manifest.json",
                json.dumps(
                    {"format": "table-for-two", "version": 1, "dishes": folders},
                    ensure_ascii=False,
                ),
            )
    return download("table-for-two.zip", output.getvalue(), "application/zip")
