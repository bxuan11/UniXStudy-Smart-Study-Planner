from datetime import date, datetime, timedelta, time
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from postgrest.exceptions import APIError
from supabase import Client

from app.auth import get_authenticated_supabase
from app.routers.academic.academic import get_student_id


router = APIRouter(
    prefix="/session-progress",
    tags=["Session Progress"],
)

AuthClient = Annotated[
    Client,
    Depends(get_authenticated_supabase),
]


class SessionStatusRequest(BaseModel):
    status: Literal["Completed", "Missed"]


class AutoRescheduleRequest(BaseModel):
    use_explicit_preferences: bool = False
    risk_level: Literal["Low", "Medium", "High"]
    days_to_exam: int = Field(ge=0)
    total_days: int = Field(gt=0)
    exam_date: date
    available_days: list[int] = Field(min_length=1)
    available_start_hour: int = Field(ge=0, le=23)
    available_end_hour: int = Field(ge=1, le=24)


def get_owned_session(
    client: Client,
    student_id: int,
    session_id: int,
):
    result = (
        client.table("StudySession")
        .select(
            "SessionID,TimetableID,StudentCourseID,"
            "ScheduledDate,StartTime,EndTime,"
            "Status,RescheduledFromID,StudiedSeconds,FocusStarted,MissedAt,AutoRescheduleDueAt"
        )
        .eq("SessionID", session_id)
        .limit(1)
        .execute()
    )

    if not result.data:
        raise HTTPException(
            status_code=404,
            detail="Study session not found",
        )

    session = result.data[0]

    timetable = (
        client.table("StudyTimetable")
        .select("TimetableID,StudentID,WeekStartDate")
        .eq("TimetableID", session["TimetableID"])
        .eq("StudentID", student_id)
        .limit(1)
        .execute()
    )

    if not timetable.data:
        raise HTTPException(
            status_code=403,
            detail="You cannot access this session",
        )

    return session, timetable.data[0]


def parse_time(value):
    return time.fromisoformat(str(value))


def session_minutes(session):
    start = parse_time(session["StartTime"])
    end = parse_time(session["EndTime"])

    return (
        end.hour * 60 + end.minute
        - start.hour * 60 - start.minute
    )


def priority_score(risk_level, days_to_exam, total_days):
    risk_value = {
        "Low": 1,
        "Medium": 2,
        "High": 3,
    }[risk_level]

    urgency = max(
        0.0,
        min(1.0, 1 - days_to_exam / total_days),
    )

    return round(
        (
            0.60 * risk_value / 3
            + 0.40 * urgency
        ) * 100,
        2,
    )


@router.patch("/sessions/{session_id}/status")
def update_session_status(
    session_id: int,
    data: SessionStatusRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)

    try:
        session, _ = get_owned_session(
            client, student_id, session_id
        )

        current_status = session["Status"]

        if current_status not in (
            "Planned",
            "Rescheduled",
            "Completed",
            "Missed",
        ):
            raise HTTPException(
                status_code=409,
                detail="This session cannot change status",
            )

        if current_status == "Completed" and data.status != "Completed":
            raise HTTPException(409, "Completed session is locked")

        
        # Completion depends on recorded study duration.
        # Existing focus timing behaviour remains unchanged.

        if data.status == "Completed" and current_status != "Completed":

            required_seconds = session_minutes(session) * 60

            studied_seconds = int(
                session.get("StudiedSeconds") or 0
            )

            if required_seconds <= 0:
                raise HTTPException(
                    422, "Invalid study session duration"
                )

            if not session.get("FocusStarted"):
                raise HTTPException(
                    409, "Start the focus session first"
                )

            if studied_seconds < required_seconds:
                raise HTTPException(
                    409,
                    "Complete the remaining study time first"
                )

            replacement = (
                client.table("StudySession")
                .select("SessionID")
                .eq("RescheduledFromID", session_id)
                .limit(1)
                .execute()
            ).data or []

            if replacement:
                raise HTTPException(
                    409,
                    "This session has already been rescheduled. "
                    "Complete the replacement session instead."
                )

        
        from app.services.study_recovery import now_my, MY, focus_entry_deadline
        ending = datetime.combine(date.fromisoformat(str(session["ScheduledDate"])[:10]), time.fromisoformat(str(session["EndTime"])), tzinfo=MY)
        never_started = (data.status == "Missed" and current_status in ("Planned", "Rescheduled") and focus_entry_deadline(ending) <= now_my()
                         and session.get("StudiedSeconds") is None and session.get("FocusStarted") is False)
        if data.status == "Missed" and current_status in ("Planned", "Rescheduled") and focus_entry_deadline(ending) > now_my():
            raise HTTPException(409, "Study session has not ended yet")
        payload = {"Status": data.status, "ModifiedDate": datetime.now().isoformat()}
        if never_started:
            payload["StudiedSeconds"] = 0
        if data.status == "Missed" and current_status in ("Planned", "Rescheduled"):
            from datetime import timedelta
            payload["MissedAt"] = session.get("MissedAt") or now_my().isoformat()
            payload["AutoRescheduleDueAt"] = session.get("AutoRescheduleDueAt") or (ending + timedelta(hours=48)).isoformat()
        query = client.table("StudySession").update(payload).eq("SessionID",session_id).eq("Status",current_status)
        if never_started:
            query = query.is_("StudiedSeconds", "null").eq("FocusStarted", False)
        result = query.execute()

        if not result.data:
            raise HTTPException(
                status_code=503,
                detail="Status update was not saved",
            )

        # A successful study completion changes the academic effort component.
        # A failed risk refresh must not undo a saved focus result.
        from app.services.risk_sync import sync_risk_safely
        risk_update = {}
        
        if data.status in ("Completed", "Missed") and current_status != data.status:
            try:
                risk_update = sync_risk_safely(client)
            except Exception:
                import logging
                logging.getLogger(__name__).exception("Risk refresh after completion failed")
                risk_update = {"RiskSynced": False, "RiskSyncWarning": "Study completion saved; risk refresh unavailable."}
        return {
            **risk_update,
            "message": "Session status updated",
            "SessionID": session_id,
            "Status": data.status,
        }

    except APIError as error:
        raise HTTPException(
            status_code=503,
            detail=f"Database error: {error}",
        ) from None





def remaining_recovery_minutes(session):
    planned = session_minutes(session) * 60
    studied = max(0, int(session.get("StudiedSeconds") or 0))
    remaining = max(0, planned - studied)
    return (remaining + 59) // 60


@router.post("/sessions/{session_id}/auto-reschedule")
def auto_reschedule_session(
    session_id: int,
    data: AutoRescheduleRequest,
    client: AuthClient,
):
    from app.services.study_recovery import recover_one

    student_id = get_student_id(client)

    return recover_one(
        client,
        student_id,
        session_id,
        automatic=False,
        preferences=data if data.use_explicit_preferences else None,
    )


class ManualMissedRescheduleRequest(BaseModel):
    scheduled_date: date
    start_time: time
    end_time: time


@router.post("/sessions/{session_id}/manual-reschedule", status_code=201)
def manual_reschedule_missed(
    session_id: int,
    data: ManualMissedRescheduleRequest,
    client: AuthClient,
):
    from app.services.study_recovery import commit_recovery

    student_id = get_student_id(client)

    get_owned_session(client, student_id, session_id)

    return commit_recovery(
        client,
        student_id,
        session_id,
        {
            "ScheduledDate": data.scheduled_date.isoformat(),
            "StartTime": data.start_time.isoformat(),
            "EndTime": data.end_time.isoformat(),
        },
    )




class FocusProgressRequest(BaseModel):
    studied_seconds: int = Field(ge=0)
    started: bool = False


@router.get("/sessions/{session_id}/focus-progress")
def get_focus_progress(session_id: int, client: AuthClient):
    student_id = get_student_id(client)
    get_owned_session(client, student_id, session_id)

    rows = (
        client.table("StudySession")
        .select(
            "StudiedSeconds,FocusStarted,Status,"
            "MissedAt,AutoRescheduleDueAt"
        )
        .eq("SessionID", session_id)
        .limit(1)
        .execute()
    ).data or []

    if not rows:
        raise HTTPException(404, "Session not found")

    return rows[0]


@router.patch("/sessions/{session_id}/focus-progress")
def save_focus_progress(
    session_id: int,
    data: FocusProgressRequest,
    client: AuthClient,
):
    from datetime import timezone

    student_id = get_student_id(client)

    session, _ = get_owned_session(
        client, student_id, session_id
    )

    duration_seconds = session_minutes(session) * 60

    if data.studied_seconds > duration_seconds:
        raise HTTPException(422, "Invalid studied duration")

    current = get_focus_progress(session_id, client)

    if current["Status"] == "Completed":
        return current

    if current["Status"] == "Missed":
        replacement = (
            client.table("StudySession")
            .select("SessionID")
            .eq("RescheduledFromID", session_id)
            .limit(1)
            .execute()
        ).data or []

        if replacement:
            return current

    old = current.get("StudiedSeconds")

    studied = max(
        int(old or 0),
        data.studied_seconds,
    )

    started = bool(
        current.get("FocusStarted")
        or data.started
        or studied > 0
    )

    query = (
        client.table("StudySession")
        .update({
            "StudiedSeconds": studied,
            "FocusStarted": started,
            "LastProgressSyncAt":
                datetime.now(timezone.utc).isoformat(),
        })
        .eq("SessionID", session_id)
        .eq("Status", current["Status"])
    )

    if old is None:
        query = query.is_("StudiedSeconds", "null")
    else:
        query = query.eq("StudiedSeconds", old)

    result = query.execute()

    if not result.data:
        return get_focus_progress(session_id, client)

    return result.data[0]




@router.get("/history")
def study_history(
    start_date: date,
    end_date: date,
    client: AuthClient,
):
    student_id = get_student_id(client)

    if end_date < start_date:
        raise HTTPException(
            422, "Invalid study history date range."
        )

    if (end_date - start_date).days > 366:
        raise HTTPException(
            422, "Select a period of up to one year."
        )

    def fetch_all(query_factory):
        records = []
        offset = 0

        while True:
            result = (
                query_factory()
                .range(offset, offset + 499)
                .execute()
            )

            page = result.data or []
            records.extend(page)

            if len(page) < 500:
                break

            offset += 500

        return records

    timetables = fetch_all(
        lambda: client.table("StudyTimetable")
        .select("TimetableID")
        .eq("StudentID", student_id)
        .order("TimetableID")
    )

    timetable_ids = [
        row["TimetableID"]
        for row in timetables
    ]

    if not timetable_ids:
        return {"Sessions": []}

    enrollments = fetch_all(
        lambda: client.table("StudentCourse")
        .select("StudentCourseID,CourseID")
        .eq("StudentID", student_id)
        .order("StudentCourseID")
    )

    enrollment_map = {
        row["StudentCourseID"]: row["CourseID"]
        for row in enrollments
    }

    course_ids = list(set(enrollment_map.values()))
    courses = []

    for i in range(0, len(course_ids), 100):

        batch = course_ids[i:i+100]

        courses.extend(fetch_all(
            lambda: client.table("Course")
            .select("CourseID,CourseCode,CourseName")
            .in_("CourseID", batch)
            .order("CourseID")
        ))

    course_map = {
        row["CourseID"]: row
        for row in courses
    }

    sessions = []

    for i in range(0, len(timetable_ids), 100):

        batch = timetable_ids[i:i+100]

        sessions.extend(fetch_all(
            lambda: client.table("StudySession")
            .select(
                "SessionID,TimetableID,StudentCourseID,"
                "ScheduledDate,StartTime,EndTime,Status,"
                "StudiedSeconds,RescheduledFromID"
            )
            .in_("TimetableID", batch)
            .gte("ScheduledDate", start_date.isoformat())
            .lte("ScheduledDate", end_date.isoformat())
            .order("SessionID")
        ))

    for session in sessions:

        course_id = enrollment_map.get(
            session["StudentCourseID"]
        )

        course = course_map.get(course_id, {})

        session["CourseName"] = course.get(
            "CourseName",
            "Course unavailable"
        )

        session["CourseCode"] = course.get(
            "CourseCode", ""
        )

    sessions.sort(
        key=lambda row: (
            row["ScheduledDate"],
            row["StartTime"],
            row["SessionID"]
        ),
        reverse=True
    )

    return {"Sessions": sessions}

