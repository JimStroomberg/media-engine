from __future__ import annotations

import logging
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import Depends, FastAPI
from fastapi.staticfiles import StaticFiles

from . import __version__
from .api.admin import router as admin_router
from .api.dashboard import router as dashboard_router
from .api.internal import router as internal_worker_router
from .api.observability import router as observability_router
from .api.v2 import router as v2_router
from .config import Settings, ensure_control_plane_directories, get_settings, validate_control_plane_configuration
from .persistence.database import check_database, close_database, configure_database, get_session_factory
from .security import CredentialCipher
from .services.providers import ProviderConfigurationService
from .services.worker_access import WorkerAccessService
from .storage.s3 import S3Store

logger = logging.getLogger(__name__)
logging.basicConfig(level=logging.INFO)


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings = get_settings()
    ensure_control_plane_directories(settings)
    app.state.settings = settings
    validate_control_plane_configuration(settings)
    if not settings.database_url or not settings.s3_bucket:
        raise RuntimeError(
            "The Media Engine control plane requires MEDIA_ENGINE_DATABASE_URL and MEDIA_ENGINE_S3_BUCKET"
        )
    if settings.credential_encryption_key is None:
        raise RuntimeError("MEDIA_ENGINE_CREDENTIAL_ENCRYPTION_KEY is required")
    app.state.credential_cipher = CredentialCipher(settings.credential_encryption_key.get_secret_value())
    configure_database(settings.database_url)
    await check_database()
    async with get_session_factory()() as session:
        await ProviderConfigurationService(
            settings,
            app.state.credential_cipher,
        ).import_environment(session)
        if settings.initial_worker_token:
            await WorkerAccessService().import_initial(
                session,
                worker_key=settings.initial_worker_key,
                display_name=settings.initial_worker_display_name,
                profile=settings.initial_worker_profile,
                token=settings.initial_worker_token,
            )
    app.state.s3_store = S3Store(settings)
    await app.state.s3_store.check_bucket()
    logger.info("PostgreSQL and S3 dependencies are ready")

    try:
        yield
    finally:
        await close_database()


app = FastAPI(
    title="Media Engine",
    version=__version__,
    description=(
        "Product-neutral, S3-backed media processing with durable, versioned pipeline graphs."
    ),
    openapi_tags=[
        {
            "name": "platform-v2",
            "description": "Public asset, pipeline, job, artifact, and manifest contracts.",
        },
        {
            "name": "internal-workers",
            "description": "Bearer-authenticated worker control protocol; not a public client API.",
        },
        {
            "name": "management",
            "description": "Administrator-only provider, client, API-key, webhook, and usage management contracts.",
        },
    ],
    lifespan=lifespan,
)
app.include_router(v2_router)
app.include_router(admin_router)
app.include_router(observability_router)
app.include_router(internal_worker_router)
app.include_router(dashboard_router)
app.mount(
    "/admin/assets",
    StaticFiles(directory=Path(__file__).resolve().parent / "dashboard"),
    name="admin-assets",
)


@app.middleware("http")
async def administrator_security_headers(request, call_next):
    response = await call_next(request)
    if request.url.path.startswith("/admin") or request.url.path.startswith("/v2/admin"):
        response.headers["Cache-Control"] = "no-store"
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Referrer-Policy"] = "no-referrer"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Content-Security-Policy"] = (
            "default-src 'self'; base-uri 'none'; connect-src 'self'; "
            "font-src 'self'; form-action 'self'; frame-ancestors 'none'; "
            "img-src 'self' data:; object-src 'none'; script-src 'self'; style-src 'self'"
        )
    return response


@app.get("/healthz")
async def healthz(settings: Settings = Depends(get_settings)) -> dict[str, str]:
    return {"status": "ok", "app": settings.app_name}


@app.get("/readyz")
async def readyz(settings: Settings = Depends(get_settings)) -> dict[str, str]:
    platform_state = "ready" if settings.platform_v2_enabled and app.state.s3_store is not None else "disabled"
    return {"status": "ready", "app": settings.app_name, "platform_v2": platform_state}
