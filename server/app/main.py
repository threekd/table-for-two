from logging import getLogger
from time import perf_counter
from typing import Literal
from uuid import uuid4

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from pydantic import BaseModel
from starlette.exceptions import HTTPException

from app.core.settings import Settings
from app.db.database import database
from app.modules.catalog.routes import router as catalog
from app.modules.identity.instance import router
from app.modules.identity.routes import router as identity
from app.modules.identity.security import Limiter, Problem, hasher, secret

logger = getLogger("uvicorn.error")


class Issue(BaseModel):
    path: str
    code: str
    message: str
    severity: Literal["warning", "error"]
    line: int | None
    column: int | None


class Conflict(BaseModel):
    resource: str
    id: str | None
    current_rev: int | None
    related_ids: list[str]


class Error(BaseModel):
    code: str
    message: str
    request_id: str
    issues: list[Issue]
    conflict: Conflict | None


def error(request: Request, status: int) -> JSONResponse:
    code, message = {
        404: ("not_found", "找不到请求的资源"),
        405: ("method_not_allowed", "不支持此请求方法"),
        500: ("internal_error", "服务暂时不可用"),
    }.get(status, ("invalid_request", "请求无效"))
    request.state.error_code = code
    body = Error(
        code=code,
        message=message,
        request_id=request.state.request_id,
        issues=[],
        conflict=None,
    )
    return JSONResponse(body.model_dump(), status_code=status)


def create_app(settings: Settings) -> FastAPI:
    dev = settings.environment == "development"
    api = FastAPI(
        title="Table for Two",
        version="1.0.0",
        redoc_url=None,
        docs_url="/docs" if dev else None,
        openapi_url="/openapi.json" if dev else None,
    )

    api.state.settings = settings
    api.state.engine = database(settings.db_path)
    api.state.limiter = Limiter()
    api.state.dummy = hasher.hash(secret())

    @api.exception_handler(RequestValidationError)
    async def invalid(request: Request, exc: RequestValidationError):
        request.state.error_code = "validation_failed"
        issues = [
            Issue(
                path=".".join(map(str, e["loc"][1:])),
                code=e["type"],
                message="请检查输入内容",
                severity="error",
                line=None,
                column=None,
            )
            for e in exc.errors()
        ]
        return JSONResponse(
            Error(
                code="validation_failed",
                message="请检查必填字段和输入格式",
                issues=issues,
                request_id=request.state.request_id,
                conflict=None,
            ).model_dump(),
            status_code=422,
        )

    @api.exception_handler(HTTPException)
    async def http_error(request: Request, exc: HTTPException):
        response = error(request, exc.status_code)
        if isinstance(exc, Problem):
            request.state.error_code = exc.code
            response = JSONResponse(
                Error(
                    code=exc.code,
                    message=exc.detail,
                    issues=getattr(exc, "issues", []),
                    request_id=request.state.request_id,
                    conflict=getattr(exc, "conflict", None),
                ).model_dump(),
                status_code=exc.status_code,
            )
        if exc.headers:
            response.headers.update(exc.headers)
        return response

    @api.middleware("http")
    async def request_context(request: Request, call_next):
        started = perf_counter()
        request.state.request_id = uuid4().hex
        try:
            response = await call_next(request)
        except Exception:  # noqa: BLE001 - last boundary before returning a public error
            response = error(request, 500)
        log = logger.error if response.status_code >= 500 else logger.info
        log(
            "request_id=%s method=%s status=%d elapsed_ms=%.1f error=%s",
            request.state.request_id,
            request.method,
            response.status_code,
            (perf_counter() - started) * 1000,
            getattr(request.state, "error_code", "-"),
        )
        response.headers["X-Request-ID"] = request.state.request_id
        response.headers["Cache-Control"] = "no-store"
        return response

    api.include_router(
        identity, prefix="/api/v1", responses={"default": {"model": Error}}
    )
    api.include_router(
        router, prefix="/api/v1", responses={"default": {"model": Error}}
    )
    api.include_router(
        catalog, prefix="/api/v1", responses={"default": {"model": Error}}
    )
    return api


app = create_app(Settings())
