
from datetime import date, datetime, time, timedelta, timezone
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from postgrest.exceptions import APIError
from supabase import Client

from app.auth import get_authenticated_supabase
from app.routers.academic.academic import get_student_id
from app.routers.assessments.automatic_assessment import (
    calculate_assessments,
)
from app.services.planner_algorithms import calculate_priority


router = APIRouter(
    prefix="/session-progress",
    tags=["Batch Reschedule"],
)

AuthClient = Annotated[
    Client,
    Depends(get_authenticated_supabase),
]


class BatchPreferences(BaseModel):
    available_days: list[int] = Field(min_length=1)
    available_start_hour: int = Field(ge=8, le=21)
    available_end_hour: int = Field(ge=9, le=22)


class BatchConfirmRequest(BaseModel):
    preferences: BatchPreferences
    sessions: list[dict] = Field(min_length=1)


def validate_preferences(data):
    if data.available_start_hour >= data.available_end_hour:
        raise HTTPException(422, "Invalid available hours")

    if any(day < 1 or day > 7 for day in data.available_days):
        raise HTTPException(422, "Days must be between 1 and 7")


def to_minutes(value):
    t = time.fromisoformat(str(value))
    return t.hour * 60 + t.minute


def load_student_sessions(client, student_id):
    timetables = (
        client.table("StudyTimetable")
        .select("TimetableID,WeekStartDate")
        .eq("StudentID", student_id)
        .execute()
    ).data or []

    if not timetables:
        return [], {}

    timetable_map = {
        int(row["TimetableID"]): row
        for row in timetables
    }

    sessions = (
        client.table("StudySession")
        .select(
            "SessionID,TimetableID,StudentCourseID,"
            "ScheduledDate,StartTime,EndTime,"
            "Status,RescheduledFromID,StudiedSeconds,FocusStarted"
        )
        .in_("TimetableID", list(timetable_map))
        .execute()
    ).data or []

    return sessions, timetable_map


def build_preview(client, student_id, preferences):
    validate_preferences(preferences)

    sessions, timetable_map = load_student_sessions(
        client, student_id
    )

    assessments = calculate_assessments(client, student_id)

    assessment_map = {
        int(item["StudentCourseID"]): item
        for item in assessments
    }

    replaced_ids = {
        int(row["RescheduledFromID"])
        for row in sessions
        if row.get("RescheduledFromID") is not None
    }

    missed = [
        row for row in sessions
        if row["Status"] == "Missed"
        and int(row["SessionID"]) not in replaced_ids
    ]

    def ranking(session):
        academic = assessment_map.get(
            int(session["StudentCourseID"]), {}
        )
        return (
            -(academic.get("PriorityScore") or 0),
            academic.get("DaysToExam")
            if academic.get("DaysToExam") is not None
            else 99999,
            int(session["SessionID"]),
        )

    missed.sort(key=ranking)

    occupied = []

    for session in sessions:
        if session["Status"] == "Missed":
            continue

        occupied.append((
            session["ScheduledDate"],
            to_minutes(session["StartTime"]),
            to_minutes(session["EndTime"]),
        ))

    proposed = []
    skipped = []
    now = datetime.now(timezone(timedelta(hours=8))).replace(tzinfo=None)

    for session in missed:
        academic = assessment_map.get(
            int(session["StudentCourseID"]), {}
        )

        if academic.get("AssessmentStatus") != "Ready":
            skipped.append({
                "SessionID": session["SessionID"],
                "Reason": "Incomplete academic assessment",
            })
            continue

        exam_raw = academic.get("ExamDate")

        if not exam_raw:
            skipped.append({
                "SessionID": session["SessionID"],
                "Reason": "Exam date missing",
            })
            continue

        exam_date = date.fromisoformat(str(exam_raw)[:10])

        # REMAINING_RECOVERY_V1
        planned_seconds = (
            to_minutes(session["EndTime"])
            - to_minutes(session["StartTime"])
        ) * 60

        if session.get("StudiedSeconds") is None:
            skipped.append({"SessionID": session["SessionID"],
                            "Reason": "Historical study progress is unknown"})
            continue
        studied_seconds = max(0, int(session["StudiedSeconds"]))

        remaining_seconds = max(
            0, planned_seconds - studied_seconds
        )

        duration = (remaining_seconds + 59) // 60

        if duration <= 0:
            skipped.append({
                "SessionID": session["SessionID"],
                "Reason": "Invalid duration",
            })
            continue

        timetable = timetable_map[int(session["TimetableID"])]
        week_start = date.fromisoformat(
            timetable["WeekStartDate"]
        )
        week_end = week_start + timedelta(days=6)

        # Preserve the existing timetable's weekly boundary.
        start_day = max(now.date(), week_start)
        end_day = min(
            week_end,
            exam_date - timedelta(days=1),
        )

        selected = None
        current = start_day

        while current <= end_day and selected is None:
            if current.isoweekday() in preferences.available_days:
                for hour in range(
                    preferences.available_start_hour,
                    preferences.available_end_hour,
                ):
                    start_min = hour * 60
                    end_min = start_min + duration

                    if end_min > preferences.available_end_hour * 60:
                        continue

                    candidate = datetime.combine(
                        current, time(hour=hour)
                    )

                    if candidate <= now:
                        continue

                    day_text = current.isoformat()

                    conflict = any(
                        day == day_text
                        and start_min < other_end
                        and end_min > other_start
                        for day, other_start, other_end in occupied
                    )

                    if conflict:
                        continue

                    selected = (
                        day_text, start_min, end_min
                    )
                    break

            current += timedelta(days=1)

        if selected is None:
            skipped.append({
                "SessionID": session["SessionID"],
                "Reason": "No free slot before exam",
            })
            continue

        day_text, start_min, end_min = selected

        occupied.append(selected)

        proposed.append({
            "OriginalSessionID": int(session["SessionID"]),
            "TimetableID": int(session["TimetableID"]),
            "StudentCourseID": int(session["StudentCourseID"]),
            "ScheduledDate": day_text,
            "StartTime": (
                f"{start_min // 60:02d}:"
                f"{start_min % 60:02d}:00"
            ),
            "EndTime": (
                f"{end_min // 60:02d}:"
                f"{end_min % 60:02d}:00"
            ),
            "PriorityScore": academic["PriorityScore"],
            "RiskLevel": academic["RiskLevel"],
        })

    return {
        "Confirmed": False,
        "Saved": False,
        "Sessions": proposed,
        "Skipped": skipped,
    }


@router.post("/batch-reschedule/preview")
def preview_batch(
    data: BatchPreferences,
    client: AuthClient,
):
    student_id = get_student_id(client)

    try:
        return build_preview(client, student_id, data)
    except HTTPException:
        raise
    except APIError:
        raise HTTPException(
            503, "Unable to prepare batch reschedule"
        ) from None


@router.post("/batch-reschedule/confirm")
def confirm_batch(
    data: BatchConfirmRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)

    try:
        # Recalculate using current database data.
        current = build_preview(
            client, student_id, data.preferences
        )

        expected = {
            (
                int(item["OriginalSessionID"]),
                item["ScheduledDate"],
                item["StartTime"],
                item["EndTime"],
            )
            for item in current["Sessions"]
        }

        requested = {
            (
                int(item["OriginalSessionID"]),
                item["ScheduledDate"],
                item["StartTime"],
                item["EndTime"],
            )
            for item in data.sessions
        }

        if len(requested) != len(data.sessions):
            raise HTTPException(
                409, "Duplicate sessions in confirmation"
            )

        if requested != expected:
            raise HTTPException(
                409,
                "Timetable has changed. Preview again.",
            )

        # All recovery routes share the existing per-session atomic RPC.
        # A batch remains multiple transactions; accurately report partial success.
        from app.services.study_recovery import commit_recovery
        saved_ids = []

        for item in current["Sessions"]:
            try:
                result = commit_recovery(client, student_id, item["OriginalSessionID"], item)
                replacement = result.get("NewSession")
                if not result.get("rescheduled") or not isinstance(replacement, dict):
                    raise RuntimeError("Recovery could not be verified")
                saved_ids.append(replacement["SessionID"])

            except (APIError, RuntimeError, HTTPException):
                raise HTTPException(
                    status_code=503,
                    detail={
                        "message": (
                            "Batch save stopped. Some sessions "
                            "may already have been saved."
                        ),
                        "SavedSessionIDs": saved_ids,
                        "Action": (
                            "Refresh timetable before retrying."
                        ),
                    },
                ) from None

        return {
            "Confirmed": True,
            "Saved": True,
            "SessionsCreated": len(saved_ids),
            "NewSessionIDs": saved_ids,
        }

    except HTTPException:
        raise
    except APIError:
        raise HTTPException(
            503, "Unable to confirm batch reschedule"
        ) from None
