from fastapi import APIRouter, Request, HTTPException
from fastapi.responses import JSONResponse
import httpx

from app.routers.admin.web_pages import current_admin, permitted

router = APIRouter(prefix="/admin/ui", tags=["Admin Website Data"])

ENDPOINTS = {
    "dashboard": ("/api/admin/dashboard", "Dashboard"),
    "courses": ("/api/admin/courses", "CourseManagement"),
    "notifications": ("/api/admin/notifications", "NotificationManagement"),
    "students": ("/api/admin/students", "UserManagement"),
    "risk": ("/api/admin/reports/risk", "Reports"),
    "usage": ("/api/admin/reports/usage", "Reports"),
    "delivery": ("/api/admin/reports/delivery", "Reports"),
}

async def forward(request, path, method="GET", payload=None):
    admin = current_admin(request)
    if not admin:
        raise HTTPException(401, "Please sign in again")

    transport = httpx.ASGITransport(app=request.app)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://unixstudy.internal",
        timeout=30,
    ) as client:
        response = await client.request(
            method,
            path,
            params=(
                dict(request.query_params)
                if method == "GET" and path in (
                    "/api/admin/reports/usage",
                    "/api/admin/reports/delivery"
                )
                else None
            ),
            headers={
                "Authorization": f"Bearer {admin['token']}"
            },
            json=payload,
        )

    try:
        content = response.json()
    except ValueError:
        content = {"detail": "API returned an invalid response"}

    return JSONResponse(
        content=content,
        status_code=response.status_code,
    )

@router.get("/data/{page}")
async def page_data(page: str, request: Request):
    if page not in ENDPOINTS:
        raise HTTPException(404, "No data endpoint")

    path, permission = ENDPOINTS[page]
    admin = current_admin(request)

    if not admin:
        raise HTTPException(401, "Please sign in")

    if not permitted(admin, permission):
        raise HTTPException(403, "Access denied")

    return await forward(request, path)

@router.post("/courses")
async def create_course(request: Request):
    return await mutate(request, "courses", "POST")

@router.patch("/courses/{record_id}")
async def update_course(record_id: int, request: Request):
    return await mutate(
        request, "courses", "PATCH", record_id
    )

@router.delete("/courses/{record_id}")
async def archive_course(record_id: int, request: Request):
    return await mutate(
        request, "courses", "DELETE", record_id
    )

@router.post("/notifications")
async def create_notification(request: Request):
    return await mutate(request, "notifications", "POST")

@router.patch("/notifications/{record_id}")
async def update_notification(record_id: int, request: Request):
    return await mutate(
        request, "notifications", "PATCH", record_id
    )

@router.delete("/notifications/{record_id}")
async def delete_notification(record_id: int, request: Request):
    return await mutate(
        request, "notifications", "DELETE", record_id
    )

async def mutate(request, resource, method, record_id=None):
    admin = current_admin(request)

    if not admin:
        raise HTTPException(401, "Please sign in")

    permission = {
        "courses": "CourseManagement",
        "notifications": "NotificationManagement",
    }[resource]

    if not permitted(admin, permission):
        raise HTTPException(403, "Access denied")

    # Reject cross-origin browser writes.
    origin = request.headers.get("origin")
    if not origin or origin != str(request.base_url).rstrip("/"):
        raise HTTPException(403, "Invalid request origin")

    path = f"/api/admin/{resource}"
    if record_id is not None:
        path += f"/{record_id}"

    payload = None
    if method in ("POST", "PATCH"):
        payload = await request.json()
        if not isinstance(payload, dict):
            raise HTTPException(422, "Expected JSON object")

    return await forward(request, path, method, payload)


# ADMIN_CONNECTION_V2

ENDPOINTS.update({
    "audit": (
        "/api/admin/audit",
        "Audit Log"
    ),
    "roles": (
        "/api/admin/roles",
        "Roles"
    ),
    "profile": (
        "/api/admin/me",
        "Dashboard"
    ),
})


def check_admin_write(request, module):
    admin = current_admin(request)

    if not admin:
        raise HTTPException(401, "Please sign in")

    role = str(admin.get("role", "")).lower()
    role = role.replace(" ", "").replace("_", "")

    if role == "readonly":
        raise HTTPException(403, "Read Only access")

    if not permitted(admin, module):
        raise HTTPException(403, "Access denied")

    origin = request.headers.get("origin")

    if not origin or origin != str(
        request.base_url
    ).rstrip("/"):
        raise HTTPException(403, "Invalid request origin")

    return admin


@router.post("/courses/import")
async def import_courses_connection(request: Request):
    check_admin_write(request, "CourseManagement")

    payload = await request.json()

    return await forward(
        request,
        "/api/admin/courses/import",
        "POST",
        payload
    )


@router.patch("/students/{record_id}")
async def update_student_connection(
    record_id: int,
    request: Request,
):
    check_admin_write(request, "UserManagement")

    payload = await request.json()

    return await forward(
        request,
        f"/api/admin/students/{record_id}",
        "PATCH",
        payload
    )


@router.patch("/roles/{record_id}")
async def update_role_connection(
    record_id: int,
    request: Request,
):
    admin = check_admin_write(request, "Roles")

    role = str(admin.get("role", "")).lower()
    role = role.replace(" ", "").replace("_", "")

    if role != "superadmin":
        raise HTTPException(
            403,
            "Super Admin access required"
        )

    payload = await request.json()

    return await forward(
        request,
        f"/api/admin/roles/{record_id}",
        "PATCH",
        payload
    )
