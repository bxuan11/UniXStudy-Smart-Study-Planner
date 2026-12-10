import secrets
from pathlib import Path

from fastapi import APIRouter, Request, HTTPException
from fastapi.responses import HTMLResponse, RedirectResponse, JSONResponse
from fastapi.templating import Jinja2Templates
from pydantic import BaseModel

from app.database import get_supabase_client

router = APIRouter()
BASE = Path(__file__).resolve().parents[2]
templates = Jinja2Templates(directory=str(BASE / "templates"))

# Local development sessions. Restarting Python logs everyone out.
SESSIONS = {}

PAGES = {
    "dashboard": ("Dashboard", "Dashboard"),
    "courses": ("Courses Management", "CourseManagement"),
    "notifications": ("Notification Rules", "NotificationManagement"),
    "students": ("Student Account Management", "UserManagement"),
    "risk": ("Risk Distribution Reports", "Reports"),
    "usage": ("System Usage Reports", "Reports"),
    "delivery": ("Notification Delivery Reports", "Reports"),
    "audit": ("Audit Log", "Audit Log"),
    "roles": ("Roles and Permissions", "Roles"),
}

class LoginInput(BaseModel):
    email: str
    password: str

def current_admin(request):
    session_id = request.cookies.get("unixstudy_admin_session")
    return SESSIONS.get(session_id)

def permitted(admin, module):
    if admin["role"].lower() == "superadmin":
        return True
    permissions = {
        item.strip().lower()
        for item in admin["modules"].split(",")
    }
    return module.lower() in permissions

@router.get("/", include_in_schema=False)
def home():
    return RedirectResponse("/admin/login")

@router.get("/admin/login", response_class=HTMLResponse)
def login_page(request: Request):
    if current_admin(request):
        return RedirectResponse("/admin/dashboard")
    return templates.TemplateResponse(
        request=request,
        name="admin/login.html",
        context={}
    )

@router.post("/admin/web-login")
def login(data: LoginInput, request: Request):

    verify_profile_origin(request)

    error = als.validate_email(data.email)

    if error:
        raise HTTPException(422,error)

    if not data.password:
        raise HTTPException(422,"Password is required.")

    email = data.email.strip().lower()

    als.check_attempts(email)

    try:

        result = get_supabase_client().auth.sign_in_with_password({
            "email":email,
            "password":data.password
        })

        if not result.user or not result.session:
            raise ValueError("Authentication failed")

    except Exception as exc:

        if getattr(exc,"status",None) not in (400,401,403) and not isinstance(exc,ValueError):

            raise HTTPException(
                503,"Authentication service unavailable. Please try again."
            ) from None

        remaining = als.record_failure(email)

        als.audit_login(
            email,"Administrator Login Failed"
        )

        if remaining == 0:

            raise HTTPException(
                429,"Too many failed login attempts. Try again in 60 seconds."
            ) from None

        raise HTTPException(
            401,"Invalid email or password."
        ) from None

    try:

        admin,role = als.verify_live_admin(
            result.session.access_token
        )

    except HTTPException as exc:

        als.audit_login(
            email,"Administrator Access Denied"
        )

        raise exc

    except Exception:

        raise HTTPException(
            503,"Unable to verify administrator access."
        ) from None

    auth_id = str(result.user.id)

    must_change = als.must_change_password(auth_id)

    als.record_success(email,auth_id)

    als.audit_login(
        email,"Administrator Login Successful",admin
    )

    old_session = request.cookies.get(
        "unixstudy_admin_session"
    )

    SESSIONS.pop(old_session,None)

    session_id = secrets.token_urlsafe(32)

    SESSIONS[session_id] = {
        "name":admin["FullName"],
        "email":admin["Email"],
        "role":role["RoleName"],
        "modules":role.get("PermittedModules") or "",
        "token":result.session.access_token,
        "admin_id":admin["AdminID"],
        "auth_id":auth_id,
        "must_change":must_change,
        "last_activity":admin_time.time()
    }

    response = JSONResponse({
        "success":True,
        "must_change_password":must_change
    })

    response.set_cookie(
        "unixstudy_admin_session",
        session_id,
        httponly=True,
        samesite="strict",
        secure=request.url.scheme=="https",
        max_age=3600,
        path="/"
    )

    print("[ADMIN LOGIN] SUCCESS",flush=True)

    return response

@router.get("/admin/logout")
def logout(request: Request):
    session_id = request.cookies.get("unixstudy_admin_session")
    if session_id:
        SESSIONS.pop(session_id, None)

    response = RedirectResponse("/admin/login")
    response.delete_cookie("unixstudy_admin_session", path="/")
    return response

@router.get("/admin/{page}", response_class=HTMLResponse)
def admin_page(page: str, request: Request):
    admin = current_admin(request)

    if not admin:
        return RedirectResponse("/admin/login")

    if page == "profile":
        navigation = [
            {"key": key, "title": value[0]}
            for key, value in PAGES.items()
            if permitted(admin, value[1])
        ]

        return templates.TemplateResponse(
            request=request,
            name="admin/page.html",
            context={
                "admin": admin,
                "page": "profile",
                "title": "My Profile",
                "navigation": navigation,
                "data": None,
                "error": None,
            }
        )

    # RISK_REPORT_REDIRECT
    if page == "risk":
        return RedirectResponse("/admin/usage")

    if page not in PAGES:
        raise HTTPException(404, "Page not found")

    title, module = PAGES[page]

    if not permitted(admin, module):
        raise HTTPException(403, "Access denied")

    data = None
    error = None

    if page == "dashboard":
        try:
            db = get_supabase_client(admin["token"])

            students = (
                db.table("Student")
                .select("StudentID,IsActive")
                .limit(1000)
                .execute()
                .data or []
            )
            courses = (
                db.table("Course")
                .select("CourseID,Trash")
                .limit(1000)
                .execute()
                .data or []
            )
            templates_data = (
                db.table("NotificationTemplate")
                .select("TemplateID,IsActive")
                .limit(1000)
                .execute()
                .data or []
            )

            data = {
                "students": sum(
                    1 for x in students if x.get("IsActive")
                ),
                "courses": sum(
                    1 for x in courses if not x.get("Trash")
                ),
                "notifications": sum(
                    1 for x in templates_data if x.get("IsActive")
                ),
            }
        except Exception:
            error = (
                "Dashboard data unavailable. "
                "Check Supabase RLS and Admin permissions."
            )

    navigation = [
        {"key": key, "title": value[0]}
        for key, value in PAGES.items()
        if permitted(admin, value[1])
    ]

    return templates.TemplateResponse(
        request=request,
        name="admin/page.html",
        context={
            "admin": admin,
            "page": page,
            "title": title,
            "navigation": navigation,
            "data": data,
            "error": error,
        },
    )
import httpx
from fastapi import Body
from fastapi.responses import Response

UI_API_PATHS = {
    "dashboard": "/api/admin/dashboard",
    "courses": "/api/admin/courses",
    "notifications": "/api/admin/notifications",
    "students": "/api/admin/students",
    "risk": "/api/admin/reports/risk",
    "usage": "/api/admin/reports/usage",
    "delivery": "/api/admin/reports/delivery",
    "audit": "/api/admin/audit",
    "roles": "/api/admin/roles",
}


async def forward_admin_api(
    request: Request,
    path: str,
    method: str = "GET",
    payload=None,
):
    admin = current_admin(request)

    if not admin:
        raise HTTPException(
            status_code=401,
            detail="Please log in again.",
        )

    # Check page permissions before forwarding.
    page = next(
        (
            key for key, value in UI_API_PATHS.items()
            if path == value or path.startswith(value + "/")
        ),
        None,
    )

    if page is None or page not in PAGES:
        raise HTTPException(404, "Unknown admin module")

    module = PAGES[page][1]

    if not permitted(admin, module):
        raise HTTPException(403, "Access denied")

    # Reuse existing API routes inside the same FastAPI app.
    # The Supabase token remains on the Python server.
    transport = httpx.ASGITransport(app=request.app)

    async with httpx.AsyncClient(
        transport=transport,
        base_url="http://localhost",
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
                "Authorization": f"Bearer {admin['token']}",
            },
            json=payload,
        )

    return Response(
        content=response.content,
        status_code=response.status_code,
        media_type=response.headers.get(
            "content-type", "application/json"
        ),
    )


@router.get("/admin/ui/data/{page}")
async def admin_ui_data(page: str, request: Request):
    if page not in UI_API_PATHS:
        raise HTTPException(404, "Unknown page")

    return await forward_admin_api(
        request,
        UI_API_PATHS[page],
    )


@router.post("/admin/ui/{page}")
async def admin_ui_create(
    page: str,
    request: Request,
    payload: dict = Body(...),
):
    if page not in ("courses", "notifications"):
        raise HTTPException(405, "Operation not allowed")

    return await forward_admin_api(
        request,
        UI_API_PATHS[page],
        "POST",
        payload,
    )


@router.patch("/admin/ui/{page}/{record_id}")
async def admin_ui_update(
    page: str,
    record_id: int,
    request: Request,
    payload: dict = Body(...),
):
    if page == "roles":
        verify_profile_origin(request)
        session, db, admin, role = verified_self_profile(request)

        if role["RoleName"].lower().replace(" ", "") != "superadmin":
            raise HTTPException(403, "Super Admin access required")

    if page not in ("courses", "notifications", "students", "roles"):
        raise HTTPException(405, "Operation not allowed")

    return await forward_admin_api(
        request,
        f"{UI_API_PATHS[page]}/{record_id}",
        "PATCH",
        payload,
    )


@router.delete("/admin/ui/{page}/{record_id}")
async def admin_ui_delete(
    page: str,
    record_id: int,
    request: Request,
):
    if page not in ("courses", "notifications"):
        raise HTTPException(405, "Operation not allowed")

    return await forward_admin_api(
        request,
        f"{UI_API_PATHS[page]}/{record_id}",
        "DELETE",
    )




from pydantic import BaseModel, Field


class SelfProfileInput(BaseModel):
    full_name: str = Field(min_length=2, max_length=100)


class SelfPasswordInput(BaseModel):
    current_password: str = Field(min_length=1)
    new_password: str = Field(min_length=12, max_length=128)
    confirm_password: str


def verified_self_profile(request):

    session = current_admin(request)

    if not session:
        raise HTTPException(401, "Please sign in again")

    try:
        auth = get_supabase_client().auth.get_user(
            session["token"]
        )

        if not auth.user:
            raise HTTPException(401, "Session expired")

        db = get_supabase_client(session["token"])

        records = (
            db.table("Admin")
            .select(
                "AdminID,AuthUserID,FullName,Email,"
                "RoleID,IsActive,CreatedDate"
            )
            .eq("AuthUserID", str(auth.user.id))
            .eq("IsActive", True)
            .limit(1)
            .execute().data or []
        )

        if not records:
            raise HTTPException(
                403, "Administrator account inactive"
            )

        admin = records[0]

        roles = (
            db.table("Role")
            .select("RoleName,PermittedModules")
            .eq("RoleID", admin["RoleID"])
            .limit(1)
            .execute().data or []
        )

        if not roles:
            raise HTTPException(403, "Role unavailable")

        role = roles[0]

        session["name"] = admin["FullName"]
        session["role"] = role["RoleName"]
        session["modules"] = role["PermittedModules"]

        return session, db, admin, role

    except HTTPException:
        raise

    except Exception:
        raise HTTPException(
            503, "Unable to verify administrator profile"
        ) from None


def verify_profile_origin(request):

    origin = request.headers.get("origin")

    if not origin or origin != str(
        request.base_url
    ).rstrip("/"):
        raise HTTPException(403, "Invalid request origin")


@router.get("/admin/self-profile/data")
def read_self_profile(request: Request):

    session, db, admin, role = verified_self_profile(
        request
    )

    return {
        "AdminID": admin["AdminID"],
        "FullName": admin["FullName"],
        "Email": admin["Email"],
        "IsActive": admin["IsActive"],
        "CreatedDate": admin["CreatedDate"],
        "RoleName": role["RoleName"],
        "PermittedModules": role["PermittedModules"],
    }


@router.patch("/admin/self-profile/data")
def save_self_profile(
    request: Request,
    data: SelfProfileInput
):

    verify_profile_origin(request)

    session, db, admin, role = verified_self_profile(
        request
    )

    name = data.full_name.strip()

    if len(name) < 2:
        raise HTTPException(422, "Enter a valid full name")

    try:
        result = db.rpc(
            "update_my_admin_profile",
            {"p_full_name": name}
        ).execute().data

    except Exception:
        raise HTTPException(
            503, "Unable to save profile"
        ) from None

    session["name"] = name

    return {
        "success": True,
        "FullName": name,
        "RoleName": role["RoleName"]
    }


@router.post("/admin/self-profile/password")
def change_self_password(
    request: Request,
    data: SelfPasswordInput
):

    verify_profile_origin(request)

    session, db, admin, role = verified_self_profile(
        request
    )

    if data.new_password != data.confirm_password:
        raise HTTPException(422, "Passwords do not match")

    if data.current_password == data.new_password:
        raise HTTPException(
            422, "Choose a different password"
        )

    # Request-scoped client.
    # Never use service_role for self-service password changes.

    auth_client = get_supabase_client()

    try:
        login = auth_client.auth.sign_in_with_password({
            "email": admin["Email"],
            "password": data.current_password
        })

    except Exception:
        raise HTTPException(
            401, "Current password is incorrect or authentication unavailable"
        ) from None

    if (
        not login.user
        or not login.session
        or str(login.user.id) != str(admin["AuthUserID"])
    ):
        raise HTTPException(403, "Account verification failed")

    try:
        auth_client.auth.update_user({
            "password": data.new_password
        })

    except Exception:
        raise HTTPException(
            400, "Password update rejected by authentication service"
        ) from None

    # Invalidate this website session after password change.

    session_id = request.cookies.get(
        "unixstudy_admin_session"
    )

    if session_id:
        SESSIONS.pop(session_id, None)

    response = JSONResponse({
        "success": True,
        "message": "Password changed. Please sign in again."
    })

    response.delete_cookie(
        "unixstudy_admin_session",
        path="/"
    )

    return response


# ADMIN_REGISTER_V1_START

from pydantic import BaseModel, Field


class RegisterAdministratorInput(BaseModel):
    full_name: str = Field(min_length=2, max_length=100)
    email: str = Field(min_length=5, max_length=254)
    password: str = Field(min_length=12, max_length=128)
    role_id: int


def portal_registration_client(request):

    import os
    from supabase import create_client, ClientOptions
    from app.config import get_settings

    session, db, admin, role = verified_self_profile(
        request
    )

    if role["RoleName"].lower().replace(" ", "") != "superadmin":
        raise HTTPException(
            403, "Super Admin access required"
        )

    key = os.environ.get(
        "UNIXSTUDY_RECOVERY_SERVICE_KEY"
    )

    if not key:
        raise HTTPException(
            503, "Server service key is missing"
        )

    client = create_client(
        get_settings().supabase_url,
        key,
        options=ClientOptions(
            persist_session=False,
            auto_refresh_token=False
        )
    )

    return client, admin


@router.get("/admin/administrator-accounts")
def list_portal_administrators(request: Request):

    client, admin = portal_registration_client(
        request
    )

    records = (
        client.table("Admin")
        .select(
            "AdminID,AdminCode,FullName,Email,RoleID,"
            "IsActive,CreatedDate"
        )
        .order("AdminID")
        .execute().data or []
    )

    roles = (
        client.table("Role")
        .select("RoleID,RoleName")
        .execute().data or []
    )

    names = {
        r["RoleID"]: r["RoleName"]
        for r in roles
    }

    for row in records:
        row["RoleName"] = names.get(
            row["RoleID"], "Unknown"
        )

    return records



@router.post("/admin/administrator-accounts")
def register_portal_administrator(
    request: Request,
    data: RegisterAdministratorInput
):

    verify_profile_origin(request)

    client, admin = portal_registration_client(
        request
    )

    name = data.full_name.strip()
    email = data.email.strip().lower()

    if len(name) < 2:
        raise HTTPException(422, "Enter a valid name")

    if not re.fullmatch(
        r"[^@\s]+@[^@\s]+\.[^@\s]+",
        email
    ):
        raise HTTPException(422, "Enter a valid email")

    roles = (
        client.table("Role")
        .select("RoleID,RoleName")
        .eq("RoleID", data.role_id)
        .limit(1)
        .execute().data or []
    )

    if not roles:
        raise HTTPException(404, "Role not found")

    role = roles[0]

    if role["RoleName"].lower().replace(" ", "") not in (
        "admin", "staff", "readonly"
    ):
        raise HTTPException(
            403, "This role cannot be registered here"
        )

    existing = (
        client.table("Admin")
        .select("AdminID")
        .ilike("Email", email)
        .limit(1)
        .execute().data or []
    )

    if existing:
        raise HTTPException(
            409, "Administrator email already exists"
        )

    uid = None
    created = None

    try:

        result = client.auth.admin.create_user({
            "email": email,
            "password": data.password,
            "email_confirm": True,
            "user_metadata": {
                "full_name": name,
                "unixstudy_role": "admin"
            }
        })

        uid = str(result.user.id)
        als.mark_new_admin(uid)

        created = (
            client.table("Admin")
            .insert({
                "AuthUserID": uid,
                "FullName": name,
                "Email": email,
                "RoleID": data.role_id,
                "IsActive": True
            })
            .execute().data or []
        )

        if not created:
            raise RuntimeError(
                "Administrator profile not saved"
            )

    except Exception:

        # Only clean up an auth account created
        # by this request, never an existing account.

        if uid:

            try:
                saved = (
                    client.table("Admin")
                    .select("AdminID")
                    .eq("AuthUserID", uid)
                    .execute().data or []
                )

                if not saved:
                    client.auth.admin.delete_user(uid)

            except Exception:
                print("[ADMIN REGISTER] Cleanup requires review")

        raise HTTPException(
            409,
            "Registration failed. Check the email, password and account records."
        ) from None

    audit_recorded = True

    try:

        client.table("AuditLog").insert({
            "AdminID": admin["AdminID"],
            "AdminName": admin["FullName"],
            "ActionType": "Administrator Registered",
            "AffectedRecord": "Admin ID " + str(
                created[0]["AdminID"]
            ),
            "Details": {
                "after": {
                    "FullName": name,
                    "RoleName": role["RoleName"],
                    "IsActive": True
                }
            }
        }).execute()

    except Exception:

        audit_recorded = False
        print("[ADMIN REGISTER] Audit record failed")

    return {
        "success": True,
        "FullName": name,
        "RoleName": role["RoleName"],
        "audit_recorded": audit_recorded
    }




@router.get("/admin/administrator-count")
def portal_administrator_count(request: Request):

    import os
    from supabase import create_client, ClientOptions
    from app.config import get_settings

    session, db, admin, role = verified_self_profile(
        request
    )

    if not permitted(session, "Dashboard"):
        raise HTTPException(403, "Dashboard access denied")

    key = os.environ.get(
        "UNIXSTUDY_RECOVERY_SERVICE_KEY"
    )

    if not key:
        raise HTTPException(503, "Service key missing")

    client = create_client(
        get_settings().supabase_url,
        key,
        options=ClientOptions(
            persist_session=False,
            auto_refresh_token=False
        )
    )

    result = (
        client.table("Admin")
        .select("AdminID", count="exact")
        .limit(1)
        .execute()
    )

    return {
        "total_administrators": result.count
    }

# ADMIN_REGISTER_V1_END

import re




# Specific routes must be registered before
# the generic /admin/{page} route.

priority_paths = {
    "/admin/administrator-accounts",
    "/admin/administrator-count",
    "/admin/self-profile/data",
    "/admin/self-profile/password",
}

priority_routes = [
    route for route in router.routes
    if getattr(route, "path", "") in priority_paths
]

remaining_routes = [
    route for route in router.routes
    if getattr(route, "path", "") not in priority_paths
]

router.routes[:] = priority_routes + remaining_routes



# ADMIN_ACCOUNT_CRUD_V1_START

class AdministratorUpdateInput(BaseModel):
    full_name: str = Field(min_length=2, max_length=100)
    role_id: int
    is_active: bool


@router.patch("/admin/administrator-accounts/{admin_id}")
def update_administrator_account(
    admin_id: int,
    request: Request,
    data: AdministratorUpdateInput
):

    verify_profile_origin(request)

    client, actor = portal_registration_client(request)

    if admin_id == actor["AdminID"]:
        raise HTTPException(
            403, "Manage your own name through My Profile"
        )

    records = (
        client.table("Admin")
        .select(
            "AdminID,FullName,RoleID,IsActive"
        )
        .eq("AdminID", admin_id)
        .limit(1)
        .execute().data or []
    )

    if not records:
        raise HTTPException(
            404, "Administrator not found"
        )

    current = records[0]

    roles = (
        client.table("Role")
        .select("RoleID,RoleName")
        .execute().data or []
    )

    role_names = {
        r["RoleID"]: r["RoleName"]
        for r in roles
    }

    old_role = role_names.get(current["RoleID"])
    new_role = role_names.get(data.role_id)

    if not old_role:
        raise HTTPException(
            409, "Current role unavailable"
        )

    if old_role.lower().replace(" ", "") == "superadmin":
        raise HTTPException(
            403, "Super Admin account is protected"
        )

    if not new_role:
        raise HTTPException(404, "Role not found")

    if new_role.lower().replace(" ", "") not in (
        "admin", "staff", "readonly"
    ):
        raise HTTPException(
            403, "This role cannot be assigned"
        )

    name = data.full_name.strip()

    if len(name) < 2:
        raise HTTPException(422, "Enter a valid name")

    payload = {
        "FullName": name,
        "RoleID": data.role_id,
        "IsActive": data.is_active
    }

    # Compare the original role and status to avoid
    # overwriting concurrent account permission changes.

    result = (
        client.table("Admin")
        .update(payload)
        .eq("AdminID", admin_id)
        .eq("RoleID", current["RoleID"])
        .eq("IsActive", current["IsActive"])
        .eq("FullName", current["FullName"])
        .execute().data or []
    )

    if not result:
        raise HTTPException(
            409, "Account changed. Refresh and try again."
        )

    action = "Administrator Updated"

    if current["IsActive"] != data.is_active:

        action = (
            "Administrator Activated"
            if data.is_active
            else "Administrator Deactivated"
        )

    elif current["RoleID"] != data.role_id:

        action = "Administrator Role Changed"

    audit_recorded = True

    try:

        client.table("AuditLog").insert({
            "AdminID": actor["AdminID"],
            "AdminName": actor["FullName"],
            "ActionType": action,
            "AffectedRecord": "Admin ID " + str(admin_id),
            "Details": {
                "before": {
                    "FullName": current["FullName"],
                    "RoleName": old_role,
                    "IsActive": current["IsActive"]
                },
                "after": {
                    "FullName": name,
                    "RoleName": new_role,
                    "IsActive": data.is_active
                }
            }
        }).execute()

    except Exception:
        audit_recorded = False
        print("[ADMIN UPDATE] Audit recording failed")

    return {
        "success": True,
        "AdminID": admin_id,
        "FullName": name,
        "RoleName": new_role,
        "IsActive": data.is_active,
        "audit_recorded": audit_recorded
    }


# Prioritise the specific account-management route.

account_update_routes = [
    r for r in router.routes
    if getattr(r, "path", "") ==
        "/admin/administrator-accounts/{admin_id}"
]

router.routes[:] = account_update_routes + [
    r for r in router.routes
    if r not in account_update_routes
]

# ADMIN_ACCOUNT_CRUD_V1_END


# COURSE_RESTORE_PROXY_V1_START

@router.post("/admin/ui/courses/{course_id}/restore")

async def restore_course_proxy(
    course_id: int,
    request: Request
):

    import httpx
    from fastapi.responses import JSONResponse

    admin = current_admin(request)

    if not admin:
        raise HTTPException(
            401,
            "Please sign in again."
        )

    if not permitted(admin, "CourseManagement"):
        raise HTTPException(
            403,
            "Access denied."
        )

    role = str(
        admin.get("role", "")
    ).lower().replace(" ", "").replace("_", "")

    if role == "readonly":
        raise HTTPException(
            403,
            "Read Only access."
        )

    origin = request.headers.get("origin")

    if not origin or origin != str(
        request.base_url
    ).rstrip("/"):

        raise HTTPException(
            403,
            "Invalid request origin."
        )

    sid = request.cookies.get(
        "unixstudy_admin_session"
    )

    session = SESSIONS.get(sid)

    if not session or not session.get("token"):

        raise HTTPException(
            401,
            "Your session has expired."
        )

    endpoint = (
        f"/api/admin/courses/{course_id}/restore"
    )

    try:

        transport = httpx.ASGITransport(
            app=request.app,
            raise_app_exceptions=False
        )

        async with httpx.AsyncClient(
            transport=transport,
            base_url=str(
                request.base_url
            ).rstrip("/"),
            timeout=30
        ) as client:

            response = await client.post(
                endpoint,
                headers={
                    "Authorization":
                        "Bearer " + session["token"],
                    "Accept": "application/json"
                }
            )

        print(
            "[RESTORE PROXY] Status:",
            response.status_code,
            "| CourseID:",
            course_id,
            flush=True
        )

        try:

            payload = response.json()

        except ValueError:

            raise HTTPException(
                502,
                "Restore API returned an invalid response."
            )

        return JSONResponse(
            content=payload,
            status_code=response.status_code
        )

    except HTTPException:
        raise

    except Exception:

        import traceback

        traceback.print_exc()

        raise HTTPException(
            500,
            "Unable to connect to Restore API."
        ) from None


course_restore_routes = [
    r for r in router.routes
    if getattr(r, "path", "") ==
        "/admin/ui/courses/{course_id}/restore"
]

router.routes[:] = course_restore_routes + [
    r for r in router.routes
    if r not in course_restore_routes
]

# COURSE_RESTORE_PROXY_V1_END


# ADMIN_LOGIN_SECURITY_V2_START

import time as admin_time

from app.services import admin_login_security as als


def current_admin(request):

    sid = request.cookies.get(
        "unixstudy_admin_session"
    )

    session = SESSIONS.get(sid)

    if not session:
        return None

    now = admin_time.time()

    if now-session.get("last_activity",0) >= als.IDLE_SECONDS:

        SESSIONS.pop(sid,None)

        return None

    try:

        admin,role = als.verify_live_admin(
            session["token"]
        )

    except Exception:

        SESSIONS.pop(sid,None)

        return None

    session.update({
        "name":admin["FullName"],
        "email":admin["Email"],
        "role":role["RoleName"],
        "modules":role.get("PermittedModules") or "",
        "admin_id":admin["AdminID"],
        "auth_id":str(admin["AuthUserID"])
    })

    session["must_change"] = (
        als.must_change_password(session["auth_id"])
    )

    if session["must_change"]:

        allowed = {
            "/admin/security/session",
            "/admin/security/change-initial-password",
            "/admin/security/skip-initial-password",
            "/admin/logout"
        }

        if request.url.path not in allowed:
            return None

    if request.url.path != "/admin/security/session":

        session["last_activity"] = now

    return session


class InitialPasswordInput(BaseModel):

    current_password: str
    new_password: str


@router.get("/admin/security/session")
def admin_security_session(request: Request):

    session = current_admin(request)

    if not session:

        raise HTTPException(
            401,"Session expired. Please sign in again."
        )

    return {
        "must_change_password":session["must_change"],
        "idle_seconds":als.IDLE_SECONDS,
        **als.login_information(session["auth_id"])
    }


@router.post("/admin/security/activity")
def admin_security_activity(request: Request):

    verify_profile_origin(request)

    session = current_admin(request)

    if not session:

        raise HTTPException(401,"Session expired.")

    return {"success":True}


@router.post("/admin/security/change-initial-password")
def change_initial_admin_password(
    request: Request,
    data: InitialPasswordInput
):

    verify_profile_origin(request)

    session = current_admin(request)

    if not session:

        raise HTTPException(401,"Please sign in again.")

    if not session.get("must_change"):

        raise HTTPException(
            403,"Initial password change is not required."
        )

    if len(data.new_password)<12:

        raise HTTPException(
            422,"Use at least 12 characters."
        )

    if data.new_password==data.current_password:

        raise HTTPException(
            422,"Choose a different password."
        )

    try:

        result = get_supabase_client().auth.sign_in_with_password({
            "email":session["email"],
            "password":data.current_password
        })

        if not result.user or str(result.user.id)!=session["auth_id"]:

            raise ValueError("Authentication failed")

    except Exception:

        raise HTTPException(
            400,"Current password is incorrect."
        ) from None

    admin,role = als.verify_live_admin(
        result.session.access_token
    )

    als.service_client().auth.admin.update_user_by_id(
        session["auth_id"],
        {"password":data.new_password}
    )

    als.password_changed(session["auth_id"])

    for sid,item in list(SESSIONS.items()):

        if item.get("auth_id")==session["auth_id"]:

            SESSIONS.pop(sid,None)

    als.audit_login(
        session["email"],
        "Administrator Password Changed",
        admin
    )

    response=JSONResponse({"success":True})

    response.delete_cookie(
        "unixstudy_admin_session",path="/"
    )

    return response


security_routes = [
    route for route in router.routes
    if getattr(route,"path","").startswith("/admin/security/")
]

router.routes[:] = security_routes + [
    route for route in router.routes
    if route not in security_routes
]

# ADMIN_LOGIN_SECURITY_V2_END




class LoginLockInput(BaseModel):

    email: str


@router.post("/admin/security/login-lock")
def login_lock_status(
    request: Request,
    data: LoginLockInput
):

    verify_profile_origin(request)

    if als.validate_email(data.email):

        return {"remaining_seconds": 0}

    return {
        "remaining_seconds":
            als.remaining_lock_seconds(data.email)
    }


@router.post("/admin/security/skip-initial-password")
def skip_initial_password(request: Request):

    verify_profile_origin(request)

    session = current_admin(request)

    if not session:

        raise HTTPException(
            401,
            "Please sign in again."
        )

    if session.get("must_change"):

        # The administrator has explicitly chosen
        # to retain the initial password.

        als.password_changed(
            session["auth_id"]
        )

        session["must_change"] = False

    return {"success": True}


# Place specific security routes before
# any generic page routes.

extra_security_routes = [

    route for route in router.routes

    if getattr(route, "path", "") in {

        "/admin/security/login-lock",

        "/admin/security/skip-initial-password"

    }

]

router.routes[:] = extra_security_routes + [

    route for route in router.routes

    if route not in extra_security_routes

]


# ACADEMIC_CATALOGUE_V1_START

import httpx as catalogue_httpx

from fastapi.responses import (
    JSONResponse as CatalogueJSONResponse
)


async def catalogue_proxy(
    request,
    resource,
    method="GET",
    record_id=None
):

    
    if resource == "university-search" and method != "GET":
        raise HTTPException(405, "Method not allowed.")

    if resource not in (
        "university-search",
        "universities",
        "programmes",
        "programme-courses",
        "university-delete",
        "programme-delete",
        "programme-course-edit",
        "direct-courses",
        "statistics"
    ):

        raise HTTPException(
            404,
            "Unknown catalogue resource."
        )

    admin = current_admin(request)

    if not admin:

        raise HTTPException(
            401,
            "Please sign in again."
        )

    if not permitted(
        admin,
        "CourseManagement"
    ):

        raise HTTPException(
            403,
            "Access denied."
        )

    payload = None

    if method != "GET":

        role = str(
            admin.get("role", "")
        ).lower()

        role = (
            role.replace(" ", "")
            .replace("_", "")
            .replace("-", "")
        )

        if role == "readonly":

            raise HTTPException(
                403,
                "Read Only access."
            )

        origin = request.headers.get("origin")

        if origin != str(
            request.base_url
        ).rstrip("/"):

            raise HTTPException(
                403,
                "Invalid request origin."
            )

        try:

            payload = await request.json()

        except ValueError:

            raise HTTPException(
                422,
                "Invalid JSON request."
            )

        if not isinstance(payload, dict):

            raise HTTPException(
                422,
                "Invalid request data."
            )

    token = (
        admin.get("token")
        or admin.get("access_token")
    )

    if not token:

        sid = request.cookies.get(
            "unixstudy_admin_session"
        )

        sessions = globals().get(
            "SESSIONS", {}
        )

        session = sessions.get(sid) or {}

        token = (
            session.get("token")
            or session.get("access_token")
        )

    if not token:

        raise HTTPException(
            401,
            "Session token unavailable. Please sign in again."
        )

    path = "/api/admin/catalogue/" + resource

    if record_id is not None:

        path += f"/{record_id}"

    params = {}

    if resource == "university-search" and method == "GET":
        params["q"] = request.query_params.get("q", "")

    if resource == "programmes" and method == "GET":

        uid = request.query_params.get(
            "university_id"
        )

        if uid is not None:

            try:

                params["university_id"] = int(uid)

            except ValueError:

                raise HTTPException(
                    422,
                    "Invalid university."
                )

    try:

        transport = catalogue_httpx.ASGITransport(
            app=request.app,
            raise_app_exceptions=False
        )

        async with catalogue_httpx.AsyncClient(
            transport=transport,
            base_url="http://unixstudy.internal",
            timeout=30
        ) as client:

            response = await client.request(
                method,
                path,
                params=params,
                json=payload,
                headers={
                    "Authorization": "Bearer " + token,
                    "Accept": "application/json"
                }
            )

        print(
            "[CATALOGUE AJAX]",
            method,
            path,
            response.status_code,
            flush=True
        )

        try:

            result = response.json()

        except ValueError:

            raise HTTPException(
                502,
                "Catalogue API returned an invalid response."
            )

        return CatalogueJSONResponse(
            content=result,
            status_code=response.status_code
        )

    except HTTPException:
        raise

    except Exception:

        import traceback

        traceback.print_exc()

        raise HTTPException(
            500,
            "Unable to connect to catalogue service."
        ) from None


@router.get("/admin/ui/catalogue/{resource}")
async def catalogue_web_list(
    resource: str,
    request: Request
):

    return await catalogue_proxy(
        request,
        resource
    )


@router.post("/admin/ui/catalogue/{resource}")
async def catalogue_web_create(
    resource: str,
    request: Request
):

    return await catalogue_proxy(
        request,
        resource,
        "POST"
    )


@router.patch(
    "/admin/ui/catalogue/{resource}/{record_id}"
)
async def catalogue_web_update(
    resource: str,
    record_id: int,
    request: Request
):

    return await catalogue_proxy(
        request,
        resource,
        "PATCH",
        record_id
    )


# Ensure catalogue routes precede generic routes.

catalogue_routes = [

    route for route in router.routes

    if getattr(route, "path", "").startswith(
        "/admin/ui/catalogue/"
    )

]

router.routes[:] = catalogue_routes + [

    route for route in router.routes

    if route not in catalogue_routes

]


# ACADEMIC_CATALOGUE_V1_END





@router.get(
    "/admin/ui/catalogue/programme-courses/{programme_id}"
)
async def catalogue_web_programme_courses(
    programme_id: int,
    request: Request
):

    return await catalogue_proxy(
        request,
        "programme-courses",
        "GET",
        programme_id
    )


hierarchy_routes = [

    route for route in router.routes

    if getattr(route, "path", "").startswith(
        "/admin/ui/catalogue/"
    )

]

router.routes[:] = hierarchy_routes + [

    route for route in router.routes

    if route not in hierarchy_routes

]

