
from collections import Counter, defaultdict
from datetime import date, datetime, timedelta, timezone
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from supabase import Client

from app.auth import get_verified_token
from app.database import get_supabase_client

router = APIRouter(prefix="/api/admin", tags=["Admin API"])

MODULES = {
    "Dashboard",
    "CourseManagement",
    "NotificationManagement",
    "UserManagement",
    "Reports",
    "Audit Log",
    "Roles"
}


# -----------------------
# Request models
# -----------------------

# UX_COURSE_NAME_ONLY_V1
from uuid import uuid4 as _course_uuid4


def _internal_course_code(value=None):
    return (value or '').strip() or ('UX' + _course_uuid4().hex[:13].upper())

class CourseInput(BaseModel):
    CourseCode: str | None = Field(default=None, min_length=1, max_length=15)
    CourseName: str = Field(min_length=1, max_length=150)
    CreditHours: int = Field(ge=1, le=30)


class CourseImport(BaseModel):
    records: list[CourseInput]


class NotificationInput(BaseModel):
    TemplateName: str = Field(min_length=1, max_length=100)
    MessageBody: str = Field(min_length=1)
    TriggerRule: str = Field(min_length=1, max_length=50)
    IsActive: bool = True


class StudentInput(BaseModel):
    FullName: str = Field(min_length=1, max_length=100)
    Programme: str = Field(min_length=1, max_length=100)
    YearOfStudy: str = Field(min_length=1, max_length=10)
    IsActive: bool


class RoleInput(BaseModel):
    PermittedModules: str = Field(max_length=255)


# -----------------------
# Database helpers
# -----------------------

def fetch(client: Client, table: str, columns: str = "*"):
    try:
        return (
            client.table(table)
            .select(columns)
            .limit(1000)
            .execute()
            .data or []
        )
    except Exception:
        raise HTTPException(
            503,
            f"Cannot read {table}. Verify table schema and RLS."
        ) from None


def execute(query):
    try:
        return query.execute().data
    except Exception:
        raise HTTPException(
            403,
            "Database operation failed. Verify constraints and RLS."
        ) from None


def admin_context(
    token: Annotated[str, Depends(get_verified_token)]
):
    client = get_supabase_client(token)

    try:
        auth_result = get_supabase_client().auth.get_user(token)
        user = auth_result.user

        # ADMIN_INITIAL_PASSWORD_GUARD
        from app.services import admin_login_security as als

        if user and als.must_change_password(str(user.id)):
            raise HTTPException(
                403,"Change your initial password first."
            )

        if not user or not user.email:
            raise HTTPException(403, "Administrator access required")

        admin_rows = (
            client.table("Admin")
            .select("AdminID,FullName,Email,RoleID,IsActive")
            .eq("AuthUserID", str(user.id))
            .limit(1)
            .execute()
            .data or []
        )

        if not admin_rows or not admin_rows[0]["IsActive"]:
            raise HTTPException(403, "Administrator account not active")

        admin = admin_rows[0]

        role_rows = (
            client.table("Role")
            .select("RoleID,RoleName,PermittedModules")
            .eq("RoleID", admin["RoleID"])
            .limit(1)
            .execute()
            .data or []
        )

        if not role_rows:
            raise HTTPException(403, "Administrator role not found")

        return {
            "client": client,
            "admin": admin,
            "role": role_rows[0]
        }

    except HTTPException:
        raise
    except Exception:
        raise HTTPException(
            503,
            "Admin verification unavailable. Check Admin/Role RLS."
        ) from None



def require(ctx, module: str):
    role = ctx["role"]
    if str(role["RoleName"]).upper() == "SUPERADMIN":
        return

    permitted = {
        x.strip().lower()
        for x in (role.get("PermittedModules") or "").split(",")
    }

    if module.lower() not in permitted:
        raise HTTPException(403, f"No access to {module}")


def require_superadmin(ctx):
    if str(ctx["role"]["RoleName"]).upper() != "SUPERADMIN":
        raise HTTPException(403, "SUPERADMIN access required")


def ensure_changed(result, message="Record not found or update denied"):
    if not result:
        raise HTTPException(404, message)
    return result


def date_from(value):
    try:
        return datetime.fromisoformat(
            str(value).replace("Z", "+00:00")
        ).date()
    except (ValueError, TypeError):
        return None


# -----------------------
# Admin Login / Profile
# -----------------------

@router.get("/me")
def admin_me(ctx=Depends(admin_context)):
    admin = ctx["admin"]
    role = ctx["role"]
    return {
        "AdminID": admin["AdminID"],
        "FullName": admin["FullName"],
        "Email": admin["Email"],
        "RoleID": role["RoleID"],
        "RoleName": role["RoleName"],
        "PermittedModules": role["PermittedModules"]
    }


# -----------------------
# Courses Management
# -----------------------

@router.get("/courses")
def list_courses(ctx=Depends(admin_context)):
    require(ctx, "CourseManagement")

    return execute(
        ctx["client"].table("Course")
        .select("*")
        .order("CourseID")
    )


@router.post("/courses")
def create_course(data: CourseInput, ctx=Depends(admin_context)):
    require_write(ctx, "CourseManagement")

    client = ctx["client"]
    code = _internal_course_code(data.CourseCode)
    existing = execute(client.table("Course").select("CourseID").eq("CourseCode", code))
    if existing:
        raise HTTPException(409, "Course already exists")
    payload = data.model_dump()
    payload["CourseCode"] = code
    payload["CourseName"] = payload["CourseName"].strip()
    payload["ManagedByAdminID"] = ctx["admin"]["AdminID"]

    return ensure_changed(execute(
        client.table("Course").insert(payload)
    ))


@router.patch("/courses/{course_id}")
def edit_course(
    course_id: int,
    data: CourseInput,
    ctx=Depends(admin_context)
):
    require_write(ctx, "CourseManagement")
    payload = data.model_dump()
    if data.CourseCode is None:
        payload.pop("CourseCode", None)
    else:
        payload["CourseCode"] = data.CourseCode.strip()
    payload["CourseName"] = payload["CourseName"].strip()
    payload["ManagedByAdminID"] = ctx["admin"]["AdminID"]

    return ensure_changed(execute(
        ctx["client"].table("Course")
        .update(payload)
        .eq("CourseID", course_id)
    ))


@router.delete("/courses/{course_id}")
def archive_course(course_id: int, ctx=Depends(admin_context)):
    require_write(ctx, "CourseManagement")
    # Soft delete follows the existing Course.Trash field.
    return ensure_changed(execute(
        ctx["client"].table("Course")
        .update({"Trash": True})
        .eq("CourseID", course_id)
    ))


@router.post("/courses/import")
def import_courses(
    data: CourseImport,
    ctx=Depends(admin_context)
):
    require_write(ctx, "CourseManagement")

    if len(data.records) > 200:
        raise HTTPException(422, "Maximum 200 records per import")

    if not data.records:
        return {"imported": 0}

    codes = [_internal_course_code(r.CourseCode) for r in data.records]
    if len(set(codes)) != len(codes):
        raise HTTPException(422, "Duplicate course records in CSV")

    payload = []
    for item, code in zip(data.records, codes):
        r = item.model_dump()
        r["CourseCode"] = code
        r["CourseName"] = r["CourseName"].strip()
        r["ManagedByAdminID"] = ctx["admin"]["AdminID"]
        payload.append(r)

    result = execute(
        ctx["client"].table("Course").insert(payload)
    )
    return {"imported": len(result or [])}


# -----------------------
# Notification Rules
# -----------------------

# UX_NOTIFICATION_TEMPLATE_SYNC_V1
from app.services.notification_templates import validate_template


def validate_notification_input(data):
    try:
        validate_template(data.TriggerRule, data.TemplateName, data.MessageBody)
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from None


@router.get("/notifications")
def list_rules(ctx=Depends(admin_context)):
    require(ctx, "NotificationManagement")
    return fetch(ctx["client"], "NotificationTemplate")


@router.post("/notifications")
def create_rule(
    data: NotificationInput,
    ctx=Depends(admin_context)
):
    require_write(ctx, "NotificationManagement")
    validate_notification_input(data)
    payload = data.model_dump()
    payload["AdminID"] = ctx["admin"]["AdminID"]

    return ensure_changed(execute(
        ctx["client"].table("NotificationTemplate")
        .insert(payload)
    ))


@router.patch("/notifications/{template_id}")
def edit_rule(
    template_id: int,
    data: NotificationInput,
    ctx=Depends(admin_context)
):
    require_write(ctx, "NotificationManagement")
    validate_notification_input(data)
    return ensure_changed(execute(
        ctx["client"].table("NotificationTemplate")
        .update({**data.model_dump(), "ModifiedDate": datetime.now(timezone.utc).isoformat()})
        .eq("TemplateID", template_id)
    ))


@router.delete("/notifications/{template_id}")
def delete_rule(
    template_id: int,
    ctx=Depends(admin_context)
):
    require_write(ctx, "NotificationManagement")
    return ensure_changed(execute(
        ctx["client"].table("NotificationTemplate")
        .delete()
        .eq("TemplateID", template_id)
    ))


# -----------------------
# Student Account Management
# -----------------------

@router.get("/students")
def list_students(ctx=Depends(admin_context)):
    require(ctx, "UserManagement")
    return fetch(
        ctx["client"], "Student",
        "StudentID,FullName,Email,Programme,"
        "YearOfStudy,IsActive,CreatedDate"
    )


@router.patch("/students/{student_id}")
def edit_student(
    student_id: int,
    data: StudentInput,
    ctx=Depends(admin_context)
):
    require_write(ctx, "UserManagement")

    # Profile-only changes; no academic score data exposed.
    return ensure_changed(execute(
        ctx["client"].table("Student")
        .update(data.model_dump())
        .eq("StudentID", student_id)
    ))


# -----------------------
# Roles & Permissions
# -----------------------

@router.get("/roles")
def list_roles(ctx=Depends(admin_context)):
    require(ctx, "Roles")
    return fetch(
        ctx["client"], "Role",
        "RoleID,RoleName,PermittedModules"
    )


@router.patch("/roles/{role_id}")
def edit_role(
    role_id: int,
    data: RoleInput,
    ctx=Depends(admin_context)
):
    require_superadmin(ctx)
    client = ctx["client"]

    existing = execute(
        client.table("Role")
        .select("RoleName")
        .eq("RoleID", role_id)
        .limit(1)
    )

    if not existing:
        raise HTTPException(404, "Role not found")

    if str(existing[0]["RoleName"]).upper() == "SUPERADMIN":
        raise HTTPException(403, "SUPERADMIN role is protected")

    requested = {
        x.strip()
        for x in data.PermittedModules.split(",")
        if x.strip()
    }

    if not requested.issubset(MODULES - {"Roles"}):
        raise HTTPException(422, "Unknown permission module")

    return ensure_changed(execute(
        client.table("Role")
        .update({"PermittedModules": ",".join(sorted(requested))})
        .eq("RoleID", role_id)
    ))


# -----------------------
# Risk Distribution Report
# -----------------------

def risk_counts(client: Client):

    from app.routers.assessments.automatic_assessment import (
        calculate_assessments
    )

    students = portal_rows(
        client, "Student", "StudentID,IsActive"
    )

    courses = portal_rows(
        client, "Course", "CourseID,CourseName"
    )

    enrolled = portal_rows(
        client, "StudentCourse",
        "StudentCourseID,CourseID"
    )

    course_by_enrollment = {
        x["StudentCourseID"]: x["CourseID"]
        for x in enrolled
    }

    names = {
        x["CourseID"]: x["CourseName"]
        for x in courses
    }

    counts = defaultdict(
        lambda: {
            "Low": 0,
            "Medium": 0,
            "High": 0,
            "NotAssessed": 0
        }
    )

    for student in students:

        if not student["IsActive"]:
            continue

        results = calculate_assessments(
            client,
            student["StudentID"]
        )

        for result in results:

            enrollment = result["StudentCourseID"]

            course_id = course_by_enrollment.get(
                enrollment
            )

            name = names.get(course_id)

            if not name:
                continue

            level = result.get("RiskLevel")

            if (
                result.get("AssessmentStatus") == "Ready"
                and level in ("Low", "Medium", "High")
            ):
                counts[name][level] += 1
            else:
                counts[name]["NotAssessed"] += 1

    return [
        {"CourseName": name, **values}
        for name, values in sorted(counts.items())
    ]


@router.get("/reports/risk")
def risk_report(ctx=Depends(admin_context)):
    return risk_counts(
        aggregate_client(ctx, "Reports")
    )


# -----------------------
# System Usage Report
# -----------------------

@router.get("/reports/usage")
def usage_report(
    ctx=Depends(admin_context),
    period: str = None,
    anchor: str = None
):

    if period is not None:
        return filtered_usage_report(ctx, period, anchor)


    client = aggregate_client(ctx, "Reports")

    students = portal_rows(
        client, "Student",
        "StudentID,IsActive,CreatedDate"
    )

    tables = portal_rows(
        client, "StudyTimetable",
        "TimetableID,StudentID"
    )

    sessions = portal_rows(
        client, "StudySession",
        "TimetableID,LastProgressSyncAt,StudiedSeconds"
    )

    courses = portal_rows(
        client, "Course", "CourseID,Trash"
    )

    table_owner = {
        x["TimetableID"]: x["StudentID"]
        for x in tables
    }

    my = timezone(timedelta(hours=8))
    today = datetime.now(my).date()

    def local_day(value):

        if not value:
            return None

        try:
            parsed = datetime.fromisoformat(
                str(value).replace("Z", "+00:00")
            )

            if parsed.tzinfo:
                parsed = parsed.astimezone(my)

            return parsed.date()

        except ValueError:
            return None

    registrations = Counter()
    active_days = defaultdict(set)

    for student in students:

        created = local_day(student["CreatedDate"])

        if created:
            week = created - timedelta(
                days=created.weekday()
            )
            registrations[week] += 1

    for session in sessions:

        if not session.get("StudiedSeconds"):
            continue

        day = local_day(
            session.get("LastProgressSyncAt")
        )

        owner = table_owner.get(
            session["TimetableID"]
        )

        if day and owner is not None:
            active_days[day].add(owner)

    days = [
        today - timedelta(days=i)
        for i in reversed(range(30))
    ]

    monday = today - timedelta(
        days=today.weekday()
    )

    weeks = [
        monday - timedelta(weeks=i)
        for i in reversed(range(5))
    ]

    return {
        "total_students": len(students),

        "active_students": sum(
            1 for x in students if x["IsActive"]
        ),

        "courses": sum(
            1 for x in courses if not x["Trash"]
        ),

        "activity_definition":
            "Students with recorded focus progress",

        "active_users_trend": [
            {
                "name": d.isoformat(),
                "count": len(active_days[d])
            }
            for d in days
        ],

        "new_registrations": [
            {
                "name": d.isoformat(),
                "count": registrations[d]
            }
            for d in weeks
        ]
    }


# -----------------------
# Notification Delivery Report
# -----------------------

@router.get("/reports/delivery")
def delivery_report(
    ctx=Depends(admin_context),
    period: str = None,
    anchor: str = None
):

    if period is not None:
        return filtered_delivery_report(ctx, period, anchor)


    client = aggregate_client(ctx, "Reports")

    templates = portal_rows(
        client, "NotificationTemplate",
        "TemplateID,TemplateName"
    )

    notifications = portal_rows(
        client, "Notification",
        "TemplateID,SentStatus"
    )

    totals = defaultdict(Counter)

    for row in notifications:
        totals[row["TemplateID"]][
            row["SentStatus"]
        ] += 1

    result = []

    for template in templates:

        counts = totals[template["TemplateID"]]

        sent = counts["Sent"]
        pending = counts["Pending"]
        failed = counts["Failed"]

        total = sent + pending + failed

        result.append({
            "TemplateName": template["TemplateName"],
            "Sent": sent,
            "Pending": pending,
            "Failed": failed,
            "DeliveryRate": (
                round(sent / total * 100, 1)
                if total else None
            )
        })

    return result


# -----------------------
# Audit Log
# -----------------------

@router.get("/audit")
def audit_report(ctx=Depends(admin_context)):

    require(ctx, "Audit Log")

    return (
        ctx["client"].table("AuditLog")
        .select(
            "AuditID,AdminName,ActionType,"
            "AffectedRecord,Details,Timestamp,"
            "ReviewStatus"
        )
        .order("Timestamp", desc=True)
        .limit(1000)
        .execute()
        .data or []
    )


# -----------------------
# Admin Dashboard
# -----------------------

@router.get("/dashboard")
def dashboard(ctx=Depends(admin_context)):

    require(ctx, "Dashboard")

    data = ctx["client"].rpc(
        "portal_dashboard_stats"
    ).execute().data

    data["risk_distribution"] = None
    data["active_students_over_time"] = None
    data["recent_activity"] = None
    data["report_errors"] = {}

    try:

        require(ctx, "Reports")

        data["active_students_over_time"] = _ux_dashboard_active_trend(ctx)

    except Exception as exc:

        data["report_errors"]["reports"] = (
            "Report unavailable: " +
            type(exc).__name__
        )

    try:

        require(ctx, "Audit Log")

        data["recent_activity"] = (
            audit_report(ctx)[:2]
        )

    except Exception as exc:

        data["report_errors"]["audit"] = (
            "Audit unavailable: " +
            type(exc).__name__
        )

    return data




# ADMIN_AGGREGATE_CLIENT_V1

def aggregate_client(ctx, module):
    require(ctx, module)

    import os
    from supabase import create_client, ClientOptions
    from app.config import get_settings

    key = os.environ.get(
        "UNIXSTUDY_RECOVERY_SERVICE_KEY"
    )

    if not key:
        raise HTTPException(
            503,
            "Server aggregate reporting key is missing"
        )

    return create_client(
        get_settings().supabase_url,
        key,
        options=ClientOptions(
            persist_session=False,
            auto_refresh_token=False
        )
    )


def portal_rows(client, table, columns="*"):
    rows = []
    offset = 0

    while True:
        page = (
            client.table(table)
            .select(columns)
            .range(offset, offset + 499)
            .execute()
            .data or []
        )

        rows.extend(page)

        if len(page) < 500:
            return rows

        offset += 500


def require_write(ctx, module):
    require(ctx, module)

    role = str(ctx["role"]["RoleName"])
    role = role.lower().replace(" ", "")

    if role == "readonly":
        raise HTTPException(403, "Read Only access")


def role_is_superadmin(role):
    return (
        str(role).lower().replace(" ", "")
        == "superadmin"
    )


# COURSE_RESTORE_V1_START

@router.post("/courses/{course_id}/restore")

def restore_course(
    course_id: int,
    ctx=Depends(admin_context)
):

    require_write(ctx, "CourseManagement")

    print(
        "[COURSE RESTORE] Started:",
        course_id,
        flush=True
    )

    try:

        result = ensure_changed(
            execute(
                ctx["client"].table("Course")
                .update({"Trash": False})
                .eq("CourseID", course_id)
            )
        )

        print(
            "[COURSE RESTORE] SUCCESS:",
            course_id,
            flush=True
        )

        return result

    except HTTPException:
        raise

    except Exception as exc:

        import traceback

        traceback.print_exc()

        print(
            "[COURSE RESTORE] DATABASE ERROR:",
            type(exc).__name__,
            flush=True
        )

        raise HTTPException(
            500,
            "Unable to restore course."
        ) from None

# COURSE_RESTORE_V1_END


# ACADEMIC_CATALOGUE_V1_START

from pydantic import BaseModel, Field
from fastapi import Query
from typing import Optional
from postgrest.exceptions import APIError


class CatalogueUniversityInput(BaseModel):
    UniversityName: str = Field(
        min_length=2,
        max_length=250
    )


class CatalogueProgrammeInput(BaseModel):
    UniversityID: int = Field(gt=0)

    Qualification: str = Field(
        min_length=1,
        max_length=100
    )

    ProgrammeName: str = Field(
        min_length=2,
        max_length=250
    )


def catalogue_clean(value):

    value = " ".join(str(value or "").split())

    if not value:
        raise HTTPException(
            422,
            "Required field cannot be empty."
        )

    return value


def catalogue_execute(query):

    try:

        return query.execute().data or []

    except APIError as exc:

        code = str(getattr(exc, "code", ""))

        print(
            "[CATALOGUE DATABASE ERROR]",
            code,
            getattr(exc, "message", ""),
            flush=True
        )

        if code == "23505":
            raise HTTPException(
                409,
                "This record already exists."
            )

        if code == "42501":
            raise HTTPException(
                403,
                "Database permission denied."
            )

        if code == "23503":
            raise HTTPException(
                409,
                "Invalid related record."
            )

        raise HTTPException(
            500,
            "Unable to complete catalogue operation."
        ) from None


def catalogue_all(client, table, order_by):

    result = []
    offset = 0

    while True:

        rows = catalogue_execute(
            client.table(table)
            .select("*")
            .order(order_by)
            .range(offset, offset + 499)
        )

        result.extend(rows)

        if len(rows) < 500:
            break

        offset += 500

    return result


def catalogue_save(
    client,
    table,
    payload,
    pk,
    record_id=None
):

    query = client.table(table)

    if record_id is None:

        query = query.insert(payload)

    else:

        query = query.update(
            payload
        ).eq(pk, record_id)

    rows = catalogue_execute(query)

    if not rows:

        raise HTTPException(
            404,
            "Record not found or operation denied."
        )

    return rows[0]


def catalogue_check_university(client, uid):

    rows = catalogue_execute(

        client.table("University")
        .select("UniversityID")
        .eq("UniversityID", uid)
        .limit(1)

    )

    if not rows:

        raise HTTPException(
            404,
            "University not found."
        )


def catalogue_university_payload(
    client,
    data,
    record_id=None
):

    name = catalogue_clean(
        data.UniversityName
    )

    if len(name) < 2:
        raise HTTPException(
            422,
            "Enter a valid university name."
        )

    rows = catalogue_all(
        client,
        "University",
        "UniversityID"
    )

    for row in rows:

        if row["UniversityID"] == record_id:
            continue

        if (
            catalogue_clean(
                row["UniversityName"]
            ).casefold()
            == name.casefold()
        ):

            raise HTTPException(
                409,
                "This university already exists."
            )

    return {"UniversityName": name}


def catalogue_programme_payload(
    client,
    data,
    record_id=None
):

    catalogue_check_university(
        client,
        data.UniversityID
    )

    payload = {

        "UniversityID": data.UniversityID,

        "Qualification": catalogue_clean(
            data.Qualification
        ),

        "ProgrammeName": catalogue_clean(
            data.ProgrammeName
        )
    }

    if len(payload["ProgrammeName"]) < 2:

        raise HTTPException(
            422,
            "Enter a valid programme name."
        )

    rows = catalogue_all(
        client,
        "Programme",
        "ProgrammeID"
    )

    for row in rows:

        if row["ProgrammeID"] == record_id:
            continue

        if (

            row["UniversityID"]
            == payload["UniversityID"]

            and row["Qualification"].strip().casefold()
            == payload["Qualification"].casefold()

            and row["ProgrammeName"].strip().casefold()
            == payload["ProgrammeName"].casefold()

        ):

            raise HTTPException(
                409,
                "This programme already exists."
            )

    return payload


# ------------------------------------------
# UNIVERSITY MANAGEMENT
# ------------------------------------------


# UNIXSTUDY_ADMIN_UNIVERSITY_SEARCH_V1
# These are search aliases only. The stored UniversityName is never changed.
import re as _university_search_re
import unicodedata as _university_search_unicode

_UNIVERSITY_ALIAS_GROUPS = (
    (("tunku abdul rahman university of management and technology", "tar umt", "tarumt", "tunku abdul rahman university college", "tar uc", "taruc"), ("tar umt", "tarumt", "tar uc", "taruc")),
    (("asia pacific university of technology and innovation", "asia pacific university", "apu"), ("apu", "asia pacific university")),
    (("xiamen university malaysia", "xiamen university", "universiti xiamen malaysia", "xmum"), ("xmum", "xmu malaysia", "xiamen")),
    (("multimedia university", "universiti multimedia", "mmu"), ("mmu",)),
    (("universiti tunku abdul rahman", "tunku abdul rahman university", "utar"), ("utar",)),
    (("universiti malaya", "university of malaya", "um"), ("um",)),
    (("universiti teknologi malaysia", "university of technology malaysia", "utm"), ("utm",)),
    (("universiti kebangsaan malaysia", "national university of malaysia", "ukm"), ("ukm",)),
    (("universiti putra malaysia", "upm"), ("upm",)),
    (("universiti sains malaysia", "usm"), ("usm",)),
    (("universiti teknologi mara", "uitm"), ("uitm",)),
    (("universiti utara malaysia", "uum"), ("uum",)),
    (("universiti tun hussein onn malaysia", "uthm"), ("uthm",)),
    (("universiti malaysia pahang al sultan abdullah", "universiti malaysia pahang", "umpsa", "ump"), ("umpsa", "ump")),
    (("universiti malaysia perlis", "unimap"), ("unimap",)),
    (("universiti malaysia sabah", "ums"), ("ums",)),
    (("universiti malaysia sarawak", "unimas"), ("unimas",)),
    (("universiti islam antarabangsa malaysia", "international islamic university malaysia", "iium", "uiam"), ("iium", "uiam")),
    (("management and science university", "msu"), ("msu",)),
    (("universiti tenaga nasional", "uniten"), ("uniten",)),
    (("universiti teknologi petronas", "utp"), ("utp",)),
    (("open university malaysia", "oum"), ("oum",)),
    (("international medical university", "imu university", "imu"), ("imu",)),
    (("segi university", "segi"), ("segi",)),
    (("inti international university", "inti"), ("inti",)),
    (("sunway university", "sunway"), ("sunway",)),
    (("taylor s university", "taylors university", "taylor university"), ("taylors", "taylor s")),
    (("ucsi university", "ucsi"), ("ucsi",)),
    (("help university", "help"), ("help",)),
    (("university of nottingham malaysia", "nottingham malaysia", "unm"), ("unm", "nottingham")),
    (("monash university malaysia", "monash malaysia"), ("monash",)),
    (("universiti teknik malaysia melaka", "utem"), ("utem",)),
    (("universiti pendidikan sultan idris", "upsi"), ("upsi",)),
)


def _university_search_normalise(value):
    value = _university_search_unicode.normalize("NFKD", str(value or "")).casefold()
    value = "".join(c for c in value if not _university_search_unicode.combining(c))
    return " ".join(_university_search_re.findall(r"[a-z0-9]+", value.replace("&", " and ")))


def _university_search_aliases(name):
    normal = _university_search_normalise(name)
    # Longest matching institution prefix wins (TAR UMT must not become UTAR).
    matches = [(len(prefix), aliases) for prefixes, aliases in _UNIVERSITY_ALIAS_GROUPS
               for prefix in prefixes if normal == prefix or normal.startswith(prefix + " ")]
    aliases = list(max(matches, key=lambda entry: entry[0])[1]) if matches else []
    words = normal.split()
    for seq in (words, [w for w in words if w not in {"of", "the", "and", "dan", "for", "in"}]):
        if len(seq) >= 2:
            aliases.append("".join(w[0] for w in seq))
    return aliases


def _university_search_matches(name, query):
    normal = _university_search_normalise(name)
    aliases = _university_search_aliases(name)
    query = _university_search_normalise(query)
    if not query:
        return True
    compact = query.replace(" ", "")
    if query in normal or compact in normal.replace(" ", ""):
        return True
    if any(a.replace(" ", "").startswith(compact) for a in aliases):
        return True
    # Alias plus campus / additional terms, e.g. TAR UMT Johor or MMU Melaka.
    for alias in aliases:
        forms = {alias, alias.replace(" ", "")}
        for form in forms:
            if query.startswith(form + " "):
                rest = query[len(form):].strip()
                if all(any(word.startswith(token) for word in normal.split()) for token in rest.split()):
                    return True
    # Full-name terms in any order, using word prefixes for incremental search.
    return all(any(word.startswith(token) for word in normal.split()) for token in query.split())


def _university_search_rows(rows, query):
    query = _university_search_normalise(query)
    found = [row for row in rows if _university_search_matches(row.get("UniversityName"), query)]
    # Some catalogues store only the parent university, not individual campuses.
    # Do not invent a Johor record or return a different branch as if it were Johor.
    if not found and _university_search_re.fullmatch(r"(?:tar\s*umt|tar\s*uc)\s+johor(?:\s+(?:branch|campus))?", query):
        parents = {"tunku abdul rahman university of management and technology", "tar umt", "tarumt",
                   "tunku abdul rahman university college", "tar uc", "taruc"}
        found = [row for row in rows if _university_search_normalise(row.get("UniversityName")) in parents]
    return sorted(found, key=lambda row: _university_search_normalise(row.get("UniversityName")))


@router.get("/catalogue/university-search")
def catalogue_search_universities(q: str = Query("", max_length=160), ctx=Depends(admin_context)):
    require(ctx, "CourseManagement")
    rows = catalogue_all(ctx["client"], "University", "UniversityID")
    # The existing full catalogue supplies ProgrammeCount and CRUD records.
    # This endpoint deliberately reads only University, not all Programme rows.
    return [{"UniversityID": row["UniversityID"]} for row in _university_search_rows(rows, q)]


@router.get("/catalogue/universities")
def catalogue_list_universities(
    ctx=Depends(admin_context)
):

    require(ctx, "CourseManagement")

    client = ctx["client"]

    universities = catalogue_all(
        client,
        "University",
        "UniversityID"
    )

    programmes = catalogue_all(
        client,
        "Programme",
        "ProgrammeID"
    )

    counts = {}

    for row in programmes:

        uid = row["UniversityID"]

        counts[uid] = counts.get(uid, 0) + 1

    for row in universities:

        row["ProgrammeCount"] = counts.get(
            row["UniversityID"], 0
        )

    return sorted(
        universities,
        key=lambda x: x["UniversityName"].casefold()
    )


@router.post("/catalogue/universities")
def catalogue_create_university(
    data: CatalogueUniversityInput,
    ctx=Depends(admin_context)
):

    require_write(ctx, "CourseManagement")

    client = ctx["client"]

    payload = catalogue_university_payload(
        client,
        data
    )

    record = catalogue_save(
        client,
        "University",
        payload,
        "UniversityID"
    )

    return {
        "message": "University added successfully.",
        "record": record
    }


@router.patch(
    "/catalogue/universities/{university_id}"
)
def catalogue_update_university(
    university_id: int,
    data: CatalogueUniversityInput,
    ctx=Depends(admin_context)
):

    require_write(ctx, "CourseManagement")

    client = ctx["client"]

    payload = catalogue_university_payload(
        client,
        data,
        university_id
    )

    record = catalogue_save(
        client,
        "University",
        payload,
        "UniversityID",
        university_id
    )

    return {
        "message": "University updated successfully.",
        "record": record
    }


# ------------------------------------------
# PROGRAMME MANAGEMENT
# ------------------------------------------

@router.get("/catalogue/programmes")
def catalogue_list_programmes(
    university_id: Optional[int] = Query(None),
    ctx=Depends(admin_context)
):

    require(ctx, "CourseManagement")

    client = ctx["client"]

    rows = catalogue_all(
        client,
        "Programme",
        "ProgrammeID"
    )

    universities = catalogue_all(
        client,
        "University",
        "UniversityID"
    )

    lookup = {
        row["UniversityID"]: row["UniversityName"]
        for row in universities
    }

    if university_id is not None:

        rows = [

            row for row in rows

            if row["UniversityID"] == university_id

        ]

    for row in rows:

        row["UniversityName"] = lookup.get(
            row["UniversityID"], ""
        )

    return sorted(
        rows,
        key=lambda x: (
            x["UniversityName"].casefold(),
            x["ProgrammeName"].casefold()
        )
    )


@router.post("/catalogue/programmes")
def catalogue_create_programme(
    data: CatalogueProgrammeInput,
    ctx=Depends(admin_context)
):

    require_write(ctx, "CourseManagement")

    client = ctx["client"]

    payload = catalogue_programme_payload(
        client,
        data
    )

    record = catalogue_save(
        client,
        "Programme",
        payload,
        "ProgrammeID"
    )

    return {
        "message": "Programme added successfully.",
        "record": record
    }


@router.patch(
    "/catalogue/programmes/{programme_id}"
)
def catalogue_update_programme(
    programme_id: int,
    data: CatalogueProgrammeInput,
    ctx=Depends(admin_context)
):

    require_write(ctx, "CourseManagement")

    client = ctx["client"]

    existing = catalogue_execute(
        client.table("Programme")
        .select("UniversityID")
        .eq("ProgrammeID", programme_id)
        .limit(1)
    )

    if not existing:

        raise HTTPException(
            404,
            "Programme not found."
        )

    if existing[0]["UniversityID"] != data.UniversityID:

        raise HTTPException(
            409,
            "An existing programme cannot be moved to another university."
        )

    payload = catalogue_programme_payload(
        client,
        data,
        programme_id
    )

    record = catalogue_save(
        client,
        "Programme",
        payload,
        "ProgrammeID",
        programme_id
    )

    return {
        "message": "Programme updated successfully.",
        "record": record
    }


# ACADEMIC_CATALOGUE_V1_END



# CATALOGUE_HIERARCHY_V1














# SIMPLE_PROGRAMME_COURSE_V2

class ProgrammeCourseAssignmentInput(BaseModel):

    ProgrammeID: int = Field(gt=0)
    CourseID: int = Field(gt=0)

    CourseType: Optional[str] = Field(
        default=None,
        max_length=50
    )


class ProgrammeCourseRemoveInput(BaseModel):

    ProgrammeID: int = Field(gt=0)


def catalogue_programme_exists(client, programme_id):

    rows = catalogue_execute(
        client.table("Programme")
        .select("*")
        .eq("ProgrammeID", programme_id)
        .limit(1)
    )

    if not rows:

        raise HTTPException(
            404,
            "Programme not found."
        )

    return rows[0]


@router.get("/catalogue/programme-courses/{programme_id}")
def catalogue_programme_courses(
    programme_id: int,
    ctx=Depends(admin_context)
):

    require(ctx, "CourseManagement")

    client = ctx["client"]

    programme = catalogue_programme_exists(
        client,
        programme_id
    )

    links = [

        row for row in catalogue_all(
            client,
            "ProgrammeCourseLink",
            "ProgrammeCourseLinkID"
        )

        if row["ProgrammeID"] == programme_id

    ]

    courses = catalogue_all(
        client,
        "Course",
        "CourseID"
    )

    lookup = {
        row["CourseID"]: row
        for row in courses
    }

    assignments = []

    for link in links:

        course = lookup.get(
            link["CourseID"]
        )

        if not course:
            continue

        assignments.append({

            **course,

            "ProgrammeCourseID":
                link["ProgrammeCourseLinkID"],

            "CourseType":
                link.get("CourseType")

        })

    assigned_ids = {
        row["CourseID"]
        for row in links
    }

    return {

        "programme": programme,

        "assignments": sorted(
            assignments,
            key=lambda row: (str(row.get("CourseName") or "").casefold(), row["CourseID"])
        ),

        "available_courses": [

            row for row in courses

            if not row["Trash"]
            and row["CourseID"] not in assigned_ids

        ]

    }


@router.post("/catalogue/programme-courses")
def catalogue_assign_programme_course(
    data: ProgrammeCourseAssignmentInput,
    ctx=Depends(admin_context)
):

    require_write(ctx, "CourseManagement")

    client = ctx["client"]

    catalogue_programme_exists(
        client,
        data.ProgrammeID
    )

    courses = catalogue_execute(

        client.table("Course")
        .select("CourseID")
        .eq("CourseID", data.CourseID)
        .eq("Trash", False)
        .limit(1)

    )

    if not courses:

        raise HTTPException(
            404,
            "Active course not found."
        )

    course_type = (
        (data.CourseType or "").strip()
        or None
    )

    if course_type not in (
        None, "Core", "Elective"
    ):

        raise HTTPException(
            422,
            "Invalid course type."
        )

    record = catalogue_save(

        client,

        "ProgrammeCourseLink",

        {

            "ProgrammeID": data.ProgrammeID,
            "CourseID": data.CourseID,
            "CourseType": course_type

        },

        "ProgrammeCourseLinkID"

    )

    return {

        "message":
            "Course assigned successfully.",

        "record": record

    }


@router.patch(
    "/catalogue/programme-courses/{assignment_id}"
)
def catalogue_remove_programme_course(
    assignment_id: int,
    data: ProgrammeCourseRemoveInput,
    ctx=Depends(admin_context)
):

    require_write(ctx, "CourseManagement")

    client = ctx["client"]

    deleted = catalogue_execute(

        client.table("ProgrammeCourseLink")
        .delete()
        .eq(
            "ProgrammeCourseLinkID",
            assignment_id
        )
        .eq(
            "ProgrammeID",
            data.ProgrammeID
        )

    )

    if not deleted:

        raise HTTPException(
            404,
            "Course association not found."
        )

    return {

        "message":
            "Course association removed successfully."

    }



# CATALOGUE_CRUD_V3

class CatalogueDeleteInput(BaseModel):

    Confirm: bool = False


class CatalogueLinkEditInput(BaseModel):

    ProgrammeID: int = Field(gt=0)

    CourseType: Optional[str] = Field(
        default=None,
        max_length=50
    )


def catalogue_delete_record(
    client,
    table,
    pk,
    record_id
):

    try:

        rows = (
            client.table(table)
            .delete()
            .eq(pk, record_id)
            .execute()
            .data or []
        )

    except APIError as exc:

        if str(exc.code) == "23503":

            raise HTTPException(
                409,
                "This record is still used by related records."
            )

        if str(exc.code) == "42501":

            raise HTTPException(
                403,
                "Database permission denied."
            )

        raise HTTPException(
            500,
            "Unable to delete this record."
        ) from None

    if not rows:

        raise HTTPException(
            404,
            "Record not found or access denied."
        )

    return rows[0]


@router.patch("/catalogue/university-delete/{record_id}")
def catalogue_delete_university(
    record_id: int,
    data: CatalogueDeleteInput,
    ctx=Depends(admin_context)
):

    require_write(ctx, "CourseManagement")

    if not data.Confirm:

        raise HTTPException(
            422,
            "Deletion confirmation is required."
        )

    client = ctx["client"]

    programmes = catalogue_execute(

        client.table("Programme")
        .select("ProgrammeID")
        .eq("UniversityID", record_id)
        .limit(1)

    )

    if programmes:

        raise HTTPException(
            409,
            "Remove related programmes before deleting this university."
        )

    catalogue_delete_record(
        client,
        "University",
        "UniversityID",
        record_id
    )

    return {
        "message": "University deleted successfully."
    }


@router.patch("/catalogue/programme-delete/{record_id}")
def catalogue_delete_programme(
    record_id: int,
    data: CatalogueDeleteInput,
    ctx=Depends(admin_context)
):

    require_write(ctx, "CourseManagement")

    if not data.Confirm:

        raise HTTPException(
            422,
            "Deletion confirmation is required."
        )

    client = ctx["client"]

    links = catalogue_execute(

        client.table("ProgrammeCourseLink")
        .select("ProgrammeCourseLinkID")
        .eq("ProgrammeID", record_id)
        .limit(1)

    )

    structures = catalogue_execute(

        client.table("ProgrammeStructure")
        .select("StructureID")
        .eq("ProgrammeID", record_id)
        .limit(1)

    )

    if links or structures:

        raise HTTPException(
            409,
            "Remove related course associations before deleting this programme."
        )

    catalogue_delete_record(
        client,
        "Programme",
        "ProgrammeID",
        record_id
    )

    return {
        "message": "Programme deleted successfully."
    }


@router.patch("/catalogue/programme-course-edit/{record_id}")
def catalogue_edit_course_link(
    record_id: int,
    data: CatalogueLinkEditInput,
    ctx=Depends(admin_context)
):

    require_write(ctx, "CourseManagement")

    client = ctx["client"]

    course_type = (
        (data.CourseType or "").strip()
        or None
    )

    if course_type not in (
        None, "Core", "Elective"
    ):

        raise HTTPException(
            422,
            "Invalid course type."
        )

    rows = catalogue_execute(

        client.table("ProgrammeCourseLink")
        .update({
            "CourseType": course_type
        })
        .eq("ProgrammeCourseLinkID", record_id)
        .eq("ProgrammeID", data.ProgrammeID)

    )

    if not rows:

        raise HTTPException(
            404,
            "Course association not found."
        )

    return {
        "message": "Course details updated successfully.",
        "record": rows[0]
    }



# DIRECT_PROGRAMME_COURSE_V4

class DirectProgrammeCourseInput(BaseModel):

    ProgrammeID: int = Field(gt=0)

    CourseCode: str | None = Field(default=None, min_length=1, max_length=30)

    CourseName: str = Field(
        min_length=1,
        max_length=250
    )

    CreditHours: int = Field(
        ge=1,
        le=30
    )

    CourseType: Optional[str] = Field(
        default=None,
        max_length=50
    )


def save_direct_programme_course(
    ctx,
    data,
    link_id=None
):

    require_write(
        ctx,
        "CourseManagement"
    )

    client = ctx["client"]

    name = data.CourseName.strip()
    # When editing, keep the existing code attached to this programme link.
    if link_id is not None and data.CourseCode is None:
        links = catalogue_execute(client.table("ProgrammeCourseLink")
            .select("CourseID").eq("ProgrammeCourseLinkID", link_id)
            .eq("ProgrammeID", data.ProgrammeID).limit(1))
        if not links:
            raise HTTPException(404, "Course association not found.")
        records = catalogue_execute(client.table("Course").select("CourseCode")
            .eq("CourseID", links[0]["CourseID"]).limit(1))
        if not records or not records[0].get("CourseCode"):
            raise HTTPException(409, "Existing course could not be identified.")
        code = records[0]["CourseCode"]
    else:
        code = _internal_course_code(data.CourseCode)
    if not name:

        raise HTTPException(
            422,
            "Course name is required."
        )

    try:

        result = client.rpc(

            "portal_save_programme_course",

            {

                "p_programme_id":
                    data.ProgrammeID,

                "p_course_code":
                    code,

                "p_course_name":
                    name,

                "p_credit_hours":
                    data.CreditHours,

                "p_course_type":
                    data.CourseType,

                "p_link_id":
                    link_id

            }

        ).execute()

    except Exception as exc:

        print(
            "[DIRECT COURSE SAVE]",
            type(exc).__name__,
            str(exc),
            flush=True
        )

        code = str(
            getattr(exc, "code", "")
        )

        message = str(
            getattr(
                exc,
                "message",
                "Unable to save course."
            )
        )

        if code == "42501":

            raise HTTPException(
                403,
                "You do not have permission to modify courses."
            ) from None

        if code in (
            "23505",
            "23503",
            "P0001",
            "22023"
        ):

            raise HTTPException(
                409,
                message
            ) from None

        raise HTTPException(
            500,
            "Unable to save course. Check the backend terminal."
        ) from None

    return result.data


@router.post("/catalogue/direct-courses")
def create_direct_programme_course(
    data: DirectProgrammeCourseInput,
    ctx=Depends(admin_context)
):

    return save_direct_programme_course(
        ctx,
        data
    )


@router.patch("/catalogue/direct-courses/{record_id}")
def edit_direct_programme_course(
    record_id: int,
    data: DirectProgrammeCourseInput,
    ctx=Depends(admin_context)
):

    return save_direct_programme_course(
        ctx,
        data,
        record_id
    )



# CATALOGUE_NAVIGATION_V5

@router.get("/catalogue/statistics")
def catalogue_statistics(
    ctx=Depends(admin_context)
):

    require(ctx, "CourseManagement")

    client = ctx["client"]

    def count_records(table, pk):

        result = (
            client.table(table)
            .select(pk, count="exact")
            .limit(1)
            .execute()
        )

        if result.count is None:
            raise HTTPException(
                502,
                "Unable to retrieve catalogue count."
            )

        return result.count

    return {

        "TotalUniversities": count_records(
            "University",
            "UniversityID"
        ),

        "TotalProgrammes": count_records(
            "Programme",
            "ProgrammeID"
        ),

        "TotalCourses": count_records(
            "Course",
            "CourseID"
        )

    }



# REPORT_PERIOD_V1

from calendar import monthrange
from collections import Counter, defaultdict

REPORT_MY = timezone(timedelta(hours=8))


def report_period_range(period, anchor):

    today = datetime.now(REPORT_MY).date()

    try:
        selected = date.fromisoformat(anchor) if anchor else today
    except (ValueError, TypeError):
        raise HTTPException(422, "Invalid report date.")

    if selected > today:
        raise HTTPException(422, "Future report dates are not allowed.")

    if period == "daily":

        start = selected
        end = start + timedelta(days=1)

    elif period == "weekly":

        start = selected - timedelta(
            days=selected.weekday()
        )

        end = start + timedelta(days=7)

    elif period == "monthly":

        start = selected.replace(day=1)

        end = start + timedelta(
            days=monthrange(start.year, start.month)[1]
        )

    elif period == "yearly":

        start = date(selected.year, 1, 1)
        end = date(selected.year + 1, 1, 1)

    else:

        raise HTTPException(
            422,
            "Invalid report period."
        )

    start_dt = datetime.combine(
        start, datetime.min.time(),
        tzinfo=REPORT_MY
    )

    end_dt = datetime.combine(
        end, datetime.min.time(),
        tzinfo=REPORT_MY
    )

    return start_dt, end_dt


def report_local_datetime(value):

    if not value:
        return None

    try:

        parsed = datetime.fromisoformat(
            str(value).replace("Z", "+00:00")
        )

        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=REPORT_MY)

        return parsed.astimezone(REPORT_MY)

    except (ValueError, TypeError):
        return None


def report_bucket(value, period):

    if period == "daily":
        return value.strftime("%Y-%m-%d %H:00")

    if period == "yearly":
        return value.strftime("%Y-%m")

    return value.strftime("%Y-%m-%d")


def report_bucket_list(start, end, period):

    labels = []
    current = start

    while current < end:

        labels.append(
            report_bucket(current, period)
        )

        if period == "daily":

            current += timedelta(hours=1)

        elif period == "yearly":

            if current.month == 12:
                current = current.replace(
                    year=current.year+1,
                    month=1
                )
            else:
                current = current.replace(
                    month=current.month+1
                )

        else:

            current += timedelta(days=1)

    return labels


def report_metadata(period, start, end):

    return {

        "period": period,

        "start_date":
            start.date().isoformat(),

        "end_date":
            (end.date()-timedelta(days=1)).isoformat(),

        "timezone": "MYT",

        "granularity": (
            "Hourly" if period == "daily"
            else "Monthly" if period == "yearly"
            else "Daily"
        )

    }


def report_filtered_rows(
    client,
    table,
    columns,
    timestamp_column,
    primary_key,
    start,
    end
):

    result = []
    offset = 0

    while True:

        page = (

            client.table(table)
            .select(columns)

            .gte(
                timestamp_column,
                start.isoformat()
            )

            .lt(
                timestamp_column,
                end.isoformat()
            )

            .order(primary_key)

            .range(offset, offset+499)
            .execute()
            .data or []

        )

        result.extend(page)

        if len(page) < 500:
            break

        offset += 500

    return result


def filtered_usage_report(ctx, period, anchor):

    client = aggregate_client(ctx, "Reports")

    start, end = report_period_range(
        period, anchor
    )

    labels = report_bucket_list(
        start, end, period
    )

    students = report_filtered_rows(

        client,

        "Student",

        "StudentID,CreatedDate",

        "CreatedDate",

        "StudentID",

        start,end

    )

    sessions = report_filtered_rows(

        client,

        "StudySession",

        "SessionID,TimetableID,LastProgressSyncAt,StudiedSeconds",

        "LastProgressSyncAt",

        "SessionID",

        start,end

    )

    tables = catalogue_all(
        client,
        "StudyTimetable",
        "TimetableID"
    )

    owners = {

        row["TimetableID"]:
            row["StudentID"]

        for row in tables

    }

    active = defaultdict(set)
    registrations = Counter()

    for student in students:

        value = report_local_datetime(
            student.get("CreatedDate")
        )

        if value and start <= value < end:

            registrations[
                report_bucket(value, period)
            ] += 1

    for session in sessions:

        if not session.get("StudiedSeconds"):
            continue

        value = report_local_datetime(
            session.get("LastProgressSyncAt")
        )

        owner = owners.get(
            session["TimetableID"]
        )

        if value and start <= value < end and owner is not None:

            active[
                report_bucket(value, period)
            ].add(owner)

    return {

        "report_period":
            report_metadata(period,start,end),

        "activity_definition":
            "Students with recorded focus progress",

        "active_users_trend": [

            {
                "name": label,
                "count": len(active[label])
            }

            for label in labels

        ],

        "new_registrations": [

            {
                "name": label,
                "count": registrations[label]
            }

            for label in labels

        ]

    }


def filtered_delivery_report(ctx, period, anchor):

    client = aggregate_client(ctx, "Reports")

    start,end = report_period_range(
        period,anchor
    )

    templates = catalogue_all(
        client,
        "NotificationTemplate",
        "TemplateID"
    )

    notifications = report_filtered_rows(

        client,

        "Notification",

        "NotificationID,TemplateID,SentStatus,ScheduledTime",

        "ScheduledTime",

        "NotificationID",

        start,end

    )

    totals = defaultdict(Counter)
    timeline = defaultdict(Counter)

    names = {

        row["TemplateID"]:
            row["TemplateName"]

        for row in templates

    }

    for row in notifications:

        status = row.get("SentStatus")

        if status not in (
            "Sent","Pending","Failed"
        ):
            continue

        # UX_REPORT_PERIOD_ACCURACY_V2
        value = report_local_datetime(row.get("ScheduledTime"))
        if value is None or not (start <= value < end):
            continue
        template_id = row["TemplateID"]
        totals[template_id][status] += 1
        timeline[report_bucket(value, period)][status] += 1

    result = []

    for template_id in set(names) | set(totals):

        counts = totals[template_id]

        sent = counts["Sent"]
        pending = counts["Pending"]
        failed = counts["Failed"]

        total = sent+pending+failed

        result.append({

            "TemplateName": names.get(
                template_id,
                "Unavailable template"
            ),

            "Sent": sent,

            "Pending": pending,

            "Failed": failed,

            "DeliveryRate": (
                round(sent/total*100,1)
                if total else None
            )

        })

    result.sort(
        key=lambda row: row["TemplateName"]
    )

    return {

        "report_period":
            report_metadata(period,start,end),

        "records": result,

        "timeline": [

            {
                "name": label,
                "Sent": timeline[label]["Sent"],
                "Pending": timeline[label]["Pending"],
                "Failed": timeline[label]["Failed"]
            }

            for label in report_bucket_list(
                start,end,period
            )

        ]

    }



# UX_LOADING_SPEED_V1

def _ux_dashboard_active_trend(ctx):
    client = aggregate_client(ctx, "Reports")
    today = datetime.now(REPORT_MY).date()
    first = today - timedelta(days=29)
    start = datetime.combine(first, datetime.min.time(), tzinfo=REPORT_MY)
    end = datetime.combine(today + timedelta(days=1), datetime.min.time(), tzinfo=REPORT_MY)
    sessions = report_filtered_rows(
        client, "StudySession", "SessionID,TimetableID,LastProgressSyncAt,StudiedSeconds",
        "LastProgressSyncAt", "SessionID", start, end
    )
    usable = [row for row in sessions if row.get("StudiedSeconds") and row.get("TimetableID") is not None]
    ids = sorted({row["TimetableID"] for row in usable})
    owners = {}
    for i in range(0, len(ids), 100):
        rows = (client.table("StudyTimetable").select("TimetableID,StudentID")
                .in_("TimetableID", ids[i:i+100]).execute().data or [])
        owners.update({row["TimetableID"]: row["StudentID"] for row in rows})
    active = defaultdict(set)
    for row in usable:
        value = report_local_datetime(row.get("LastProgressSyncAt"))
        owner = owners.get(row["TimetableID"])
        if value is not None and start <= value < end and owner is not None:
            active[value.date()].add(owner)
    return [{"name": (first + timedelta(days=i)).isoformat(),
             "count": len(active[first + timedelta(days=i)])} for i in range(30)]

