from contextlib import asynccontextmanager
import logging
from traceback import format_tb
from uuid import uuid4

from fastapi import FastAPI, Request, status
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from starlette.middleware.base import BaseHTTPMiddleware

from core.database import DB_PATH, get_db, init_db
from core.rate_limit import RateLimitMiddleware, limiter
from core.request_limits import RequestBodySizeLimitMiddleware
from core.settings import (
    load_cors_origins,
    request_body_limit_bytes,
    validate_runtime_configuration,
)
from api.v1.api import api_router
from api.v1.endpoints import public_share
from services.text_parser import extract_chapters_from_text

logger = logging.getLogger(__name__)

validate_runtime_configuration()


class SecurityHeadersMiddleware(BaseHTTPMiddleware):
    async def dispatch(self, request: Request, call_next):
        response = await call_next(request)
        response.headers.setdefault("X-Content-Type-Options", "nosniff")
        response.headers.setdefault("X-Frame-Options", "DENY")
        response.headers.setdefault("Referrer-Policy", "strict-origin-when-cross-origin")
        response.headers.setdefault("Permissions-Policy", "camera=(), microphone=(), geolocation=()")
        if request.url.path.startswith("/api/"):
            response.headers.setdefault(
                "Content-Security-Policy",
                "default-src 'none'; frame-ancestors 'none'",
            )
        elif request.url.path.startswith("/s/") or request.url.path.startswith("/u/"):
            response.headers.setdefault(
                "Content-Security-Policy",
                "default-src 'none'; style-src 'unsafe-inline'; img-src https: http: data:; frame-ancestors 'none'",
            )
        if request.url.path.startswith("/api/v1/auth") or request.url.path.startswith("/api/v1/shelf"):
            response.headers["Cache-Control"] = "no-store"
        return response


@asynccontextmanager
async def lifespan(app: FastAPI):
    init_db()
    yield


app = FastAPI(
    title="Fable Literary API",
    version="1.0.0",
    description="Offline-first community & Gutenberg reading platform backend",
    lifespan=lifespan,
)


@app.exception_handler(RequestValidationError)
async def sanitized_validation_error_handler(
    _request: Request,
    error: RequestValidationError,
) -> JSONResponse:
    safe_errors = [
        {
            "type": item["type"],
            "loc": item["loc"],
            "msg": item["msg"],
        }
        for item in error.errors()
    ]
    return JSONResponse(status_code=422, content={"detail": safe_errors})


@app.exception_handler(Exception)
async def sanitized_unhandled_exception_handler(
    request: Request,
    error: Exception,
) -> JSONResponse:
    request_id = uuid4().hex
    stack = "".join(format_tb(error.__traceback__)).rstrip()
    route = request.scope.get("route")
    path = getattr(route, "path", request.url.path)
    safe_path = "".join(character for character in path if character.isprintable())[:256]
    safe_method = "".join(character for character in request.method if character.isprintable())[:16]
    logger.error(
        "Unhandled server error (request_id=%s method=%s path=%s exception_type=%s)\n%s",
        request_id,
        safe_method,
        safe_path,
        type(error).__name__,
        stack,
    )
    return JSONResponse(
        status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
        content={"detail": "An internal server error occurred."},
        headers={"X-Request-ID": request_id},
    )


app.add_middleware(SecurityHeadersMiddleware)
app.add_middleware(RateLimitMiddleware, rate_limiter=limiter)
app.add_middleware(RequestBodySizeLimitMiddleware, max_bytes=request_body_limit_bytes())
app.add_middleware(
    CORSMiddleware,
    allow_origins=load_cors_origins(),
    allow_credentials=False,
    allow_methods=["GET", "POST", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type"],
)

app.include_router(api_router, prefix="/api/v1")
app.include_router(public_share.router)

__all__ = ["app", "init_db", "get_db", "DB_PATH", "extract_chapters_from_text", "limiter"]

if __name__ == "__main__":
    import uvicorn

    uvicorn.run("main:app", host="0.0.0.0", port=8000, reload=True)
