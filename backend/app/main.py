
# LOAD_BACKEND_ENV_V1
from pathlib import Path as EnvPath
from dotenv import load_dotenv

load_dotenv(
    EnvPath(__file__).resolve().parents[1] / ".env",
    override=False
)

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.config import get_settings

from app.routers.authentication.auth import router as auth_router
from app.routers.academic.students import router as students_router
from app.routers.academic.academic import router as academic_router
from app.routers.academic.enrollment import router as enrollment_router
from app.routers.academic import catalog

from app.routers.assessments.scores import router as scores_router
from app.routers.assessments.exams import router as exams_router
from app.routers.assessments.automatic_assessment import (
    router as automatic_assessment_router,
)
from app.routers.planner.batch_reschedule import (
    router as batch_reschedule_router,
)
from app.routers.reminders.reminders import router as reminders_router

from app.routers.planner.planner import router as planner_router
from app.routers.planner.study_timetable import router as study_timetable_router
from app.routers.planner.session_progress import router as session_progress_router
from app.routers.admin.admin import router as admin_router

settings = get_settings()

app = FastAPI(
    title="UniXStudy API",
    version="0.1.0",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=False,
    allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE"],
    allow_headers=["Authorization", "Content-Type"],
)

# Authentication
app.include_router(auth_router)

# Academic
app.include_router(students_router)
app.include_router(academic_router)
app.include_router(catalog.router)
app.include_router(enrollment_router)

# Assessments
app.include_router(scores_router)
app.include_router(exams_router)
app.include_router(automatic_assessment_router)

# Reminders
app.include_router(reminders_router)

# Study Planner
app.include_router(planner_router)
app.include_router(study_timetable_router)
app.include_router(session_progress_router)
app.include_router(batch_reschedule_router)
app.include_router(admin_router)

@app.get("/health", tags=["Health"])
def health_check() -> dict[str, str]:
    return {
        "status": "ok",
        "system": "UniXStudy",
    }


# FastAPI Admin Website
from fastapi.staticfiles import StaticFiles
from pathlib import Path
from app.routers.admin.web_pages import router as admin_web_router

app.mount(
    "/static",
    StaticFiles(directory=str(Path(__file__).resolve().parent / "static")),
    name="static",
)
app.include_router(admin_web_router)

from app.routers.admin.ui_data import router as admin_ui_router
app.include_router(admin_ui_router)


# STUDY_RECOVERY_SCHEDULER_V1
import asyncio
from contextlib import suppress
from app.services.study_recovery import (
    router as study_recovery_router,
    recovery_worker,
)

app.include_router(study_recovery_router)

@app.on_event("startup")
async def start_study_recovery():
    app.state.study_recovery_task = asyncio.create_task(
        recovery_worker()
    )

@app.on_event("shutdown")
async def stop_study_recovery():
    task = getattr(app.state, "study_recovery_task", None)

    if task is not None:
        task.cancel()
        with suppress(asyncio.CancelledError):
            await task


# UX_TEMPLATE_RISK_ALERT_V1
from app.services.academic_risk_alerts import risk_alert_worker
import asyncio as _risk_asyncio
from contextlib import suppress as _risk_suppress

@app.on_event('startup')
async def start_risk_alert_worker():
    app.state.risk_alert_task = _risk_asyncio.create_task(risk_alert_worker())

@app.on_event('shutdown')
async def stop_risk_alert_worker():
    task = getattr(app.state, 'risk_alert_task', None)
    if task is not None:
        task.cancel()
        with _risk_suppress(_risk_asyncio.CancelledError):
            await task

# UX_ACADEMIC_CLOUD_V1
from app.routers.academic.academic_state import router as academic_state_router
app.include_router(academic_state_router)
# UX_NOTIFICATION_TEMPLATE_SYNC_V1
from app.services.notification_templates import router as notification_templates_router
app.include_router(notification_templates_router)

# UX_LOADING_SPEED_V1 — measure the actual server path without logging credentials.
import logging as _ux_perf_logging
import time as _ux_perf_time


class _UxRequestTiming:
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope.get("type") != "http" or scope.get("path", "").startswith("/static/"):
            return await self.app(scope, receive, send)
        started = _ux_perf_time.perf_counter()
        status = 500

        async def timed_send(message):
            nonlocal status
            if message["type"] == "http.response.start":
                status = message["status"]
                elapsed = (_ux_perf_time.perf_counter() - started) * 1000
                message = dict(message)
                message["headers"] = list(message.get("headers", [])) + [
                    (b"server-timing", f"app;dur={elapsed:.1f}".encode("ascii"))
                ]
            await send(message)

        try:
            await self.app(scope, receive, timed_send)
        finally:
            elapsed = (_ux_perf_time.perf_counter() - started) * 1000
            route = getattr(scope.get("route"), "path", "<unmatched>")
            _ux_perf_logging.getLogger("uvicorn.error").info(
                "[UX PERF] %s %s status=%s %.1f ms", scope.get("method"), route, status, elapsed
            )


app.add_middleware(_UxRequestTiming)
