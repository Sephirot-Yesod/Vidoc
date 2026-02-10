"""Vidoc Backend — FastAPI application entry point.

Local-first architecture: only auth, ASR transcription, and payment
are handled by the backend. No video storage, no rendering.
"""

from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api import auth, media, payment
from app.core.config import settings
from app.core.database import engine, Base


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Create database tables on startup."""
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
    yield
    await engine.dispose()


app = FastAPI(
    title="Vidoc API",
    description="Text-driven video editing backend (local-first)",
    version="2.0.0",
    lifespan=lifespan,
)

# CORS — allow macOS app and development origins
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.CORS_ORIGINS,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Register route modules (slimmed down — no projects or export)
app.include_router(auth.router, prefix="/api/auth", tags=["Auth"])
app.include_router(media.router, prefix="/api/media", tags=["Media"])
app.include_router(payment.router, prefix="/api/payment", tags=["Payment"])


@app.get("/health")
async def health_check():
    return {"status": "ok", "service": "vidoc-api", "version": "2.0.0"}
