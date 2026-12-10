from datetime import date, datetime, time, timedelta, timezone
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field, model_validator
from postgrest.exceptions import APIError
from supabase import Client

from app.auth import get_authenticated_supabase
from app.routers.academic.academic import get_student_id


router = APIRouter(
    prefix="/study-timetable",
    tags=["Study Timetable"],
)

AuthClient = Annotated[
    Client,
    Depends(get_authenticated_supabase),
]


def validate_study_clock(start_time, end_time):
    if (start_time.tzinfo is not None or end_time.tzinfo is not None
            or start_time.second or end_time.second
            or start_time.microsecond or end_time.microsecond):
        raise ValueError("Use Malaysian local study times with minute precision")
    if not time(8) <= start_time < end_time <= time(22):
        raise ValueError("Study time must be between 08:00 and 22:00")


def ensure_future_session(day, start_time):
    local_now = datetime.now(timezone(timedelta(hours=8))).replace(tzinfo=None, second=0, microsecond=0)
    if datetime.combine(day, start_time) < local_now:
        raise HTTPException(422, "Study sessions cannot be scheduled in the past")


class PlannedSession(BaseModel):
    student_course_id: int = Field(gt=0)
    scheduled_date: date
    start_time: time
    end_time: time

    @model_validator(mode="after")
    def check_times(self):
        validate_study_clock(self.start_time, self.end_time)
        if self.end_time <= self.start_time:
            raise ValueError("End time must be after start time")
        return self


class ConfirmPlanRequest(BaseModel):
    week_start_date: date
    sessions: list[PlannedSession] = Field(
        min_length=1,
        max_length=200,
    )

    @model_validator(mode="after")
    def check_week(self):
        if self.week_start_date.weekday() != 0:
            raise ValueError("WeekStartDate must be a Monday")

        week_end = self.week_start_date + timedelta(days=6)
        intervals = {}

        for session in self.sessions:
            if not (
                self.week_start_date
                <= session.scheduled_date
                <= week_end
            ):
                raise ValueError(
                    "All sessions must be within the selected week"
                )

            intervals.setdefault(
                session.scheduled_date, []
            ).append(
                (session.start_time, session.end_time)
            )

        for daily in intervals.values():
            daily.sort()

            for i in range(1, len(daily)):
                if daily[i][0] < daily[i - 1][1]:
                    raise ValueError(
                        "Study sessions cannot overlap"
                    )

        return self


class MoveSessionRequest(BaseModel):
    scheduled_date: date
    start_time: time
    end_time: time

    @model_validator(mode="after")
    def check_times(self):
        validate_study_clock(self.start_time, self.end_time)
        if self.end_time <= self.start_time:
            raise ValueError(
                "Session end time must be after start time"
            )
        return self


def verify_enrollments(
    client: Client,
    student_id: int,
    course_ids: set[int],
):
    try:
        result = (
            client.table("StudentCourse")
            .select("StudentCourseID")
            .eq("StudentID", student_id)
            .in_("StudentCourseID", sorted(course_ids))
            .execute()
        )

        owned_ids = {
            int(row["StudentCourseID"])
            for row in (result.data or [])
        }

        if owned_ids != course_ids:
            raise HTTPException(
                status_code=403,
                detail="You can only plan your own enrolled courses",
            )

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to verify enrolled courses",
        ) from None


def get_week_timetable(
    client: Client,
    student_id: int,
    week_start: date,
):
    result = (
        client.table("StudyTimetable")
        .select(
            "TimetableID,StudentID,WeekStartDate,"
            "TotalPlannedHours,GeneratedDate"
        )
        .eq("StudentID", student_id)
        .eq("WeekStartDate", week_start.isoformat())
        .limit(1)
        .execute()
    )

    return (result.data or [None])[0]


@router.get("/my-timetables")
def my_timetables(client: AuthClient):
    student_id = get_student_id(client)

    try:
        result = (
            client.table("StudyTimetable")
            .select(
                "TimetableID,WeekStartDate,"
                "TotalPlannedHours,GeneratedDate"
            )
            .eq("StudentID", student_id)
            .order("WeekStartDate", desc=True)
            .execute()
        )

        return result.data or []

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to load study timetables",
        ) from None


@router.get("/week/{week_start_date}")
def get_week(
    week_start_date: date,
    client: AuthClient,
):
    student_id = get_student_id(client)

    if week_start_date.weekday() != 0:
        raise HTTPException(
            status_code=422,
            detail="Week start must be Monday",
        )

    try:
        timetable = get_week_timetable(
            client,
            student_id,
            week_start_date,
        )

        if timetable is None:
            return {
                "Timetable": None,
                "Sessions": [],
            }

        timetable_id = int(timetable["TimetableID"])

        sessions = (
            client.table("StudySession")
            .select(
                "SessionID,TimetableID,StudentCourseID,"
                "ScheduledDate,StartTime,EndTime,"
                "Status,RescheduledFromID,ModifiedDate,"
                "StudiedSeconds,FocusStarted,LastProgressSyncAt,MissedAt,AutoRescheduleDueAt,RecoveryPendingReason"
            )
            .eq("TimetableID", timetable_id)
            .order("ScheduledDate")
            .order("StartTime")
            .execute()
        )

        # keep history, annotate replaced slots.
        rows = sessions.data or []
        missed_ids = [
            row["SessionID"] for row in rows
            if row.get("Status") == "Missed"
        ]
        replaced_ids = set()
        # RLS remains enforced by the authenticated client. Look across weeks.
        for offset in range(0, len(missed_ids), 100):
            replacements = (
                client.table("StudySession")
                .select("RescheduledFromID")
                .in_("RescheduledFromID", missed_ids[offset:offset + 100])
                .execute()
            ).data or []
            replaced_ids.update(
                str(row["RescheduledFromID"]) for row in replacements
                if row.get("RescheduledFromID") is not None
            )
        return {
            "Timetable": timetable,
            "Sessions": [
                {**row, "HasRecoveryReplacement": (
                    row.get("Status") == "Missed"
                    and str(row["SessionID"]) in replaced_ids
                )} for row in rows
            ],
        }

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to load weekly study plan",
        ) from None


@router.post("/confirm", status_code=201)
def confirm_plan(
    data: ConfirmPlanRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)
    for session in data.sessions:
        ensure_future_session(session.scheduled_date, session.start_time)

    course_ids = {
        session.student_course_id
        for session in data.sessions
    }

    verify_enrollments(
        client,
        student_id,
        course_ids,
    )

    total_minutes = sum(
        (
            datetime.combine(
                session.scheduled_date,
                session.end_time,
            )
            - datetime.combine(
                session.scheduled_date,
                session.start_time,
            )
        ).total_seconds() / 60
        for session in data.sessions
    )

    total_hours = round(total_minutes / 60, 2)

    if total_hours > 999.99:
        raise HTTPException(
            status_code=422,
            detail="Total planned hours exceeds database limit",
        )

    timetable_id = None

    try:
        existing = get_week_timetable(
            client,
            student_id,
            data.week_start_date,
        )

        if existing is not None:
            raise HTTPException(
                status_code=409,
                detail=(
                    "A study timetable already exists for this week. "
                    "Existing plans will not be overwritten."
                ),
            )

        timetable_result = (
            client.table("StudyTimetable")
            .insert({
                "StudentID": student_id,
                "WeekStartDate":
                    data.week_start_date.isoformat(),
                "TotalPlannedHours": total_hours,
            })
            .execute()
        )

        if not timetable_result.data:
            raise RuntimeError(
                "Timetable was not returned after insertion"
            )

        timetable_id = int(
            timetable_result.data[0]["TimetableID"]
        )

        session_rows = [
            {
                "TimetableID": timetable_id,
                "StudentCourseID":
                    session.student_course_id,
                "ScheduledDate":
                    session.scheduled_date.isoformat(),
                "StartTime":
                    session.start_time.strftime("%H:%M:%S"),
                "EndTime":
                    session.end_time.strftime("%H:%M:%S"),
                "Status": "Planned",
                "StudiedSeconds": 0,
                "FocusStarted": False,
            }
            for session in data.sessions
        ]

        session_result = (
            client.table("StudySession")
            .insert(session_rows)
            .execute()
        )

        if len(session_result.data or []) != len(session_rows):
            raise RuntimeError(
                "Not all study sessions were saved"
            )

        return {
            "message": "Study plan confirmed",
            "TimetableID": timetable_id,
            "WeekStartDate":
                data.week_start_date.isoformat(),
            "TotalPlannedHours": total_hours,
            "SessionsCreated": len(session_rows),
        }

    except HTTPException:
        raise

    except (APIError, RuntimeError) as error:
        # Best-effort cleanup. REST inserts are not atomic.
        if timetable_id is not None:
            try:
                (
                    client.table("StudySession")
                    .delete()
                    .eq("TimetableID", timetable_id)
                    .execute()
                )
                (
                    client.table("StudyTimetable")
                    .delete()
                    .eq("TimetableID", timetable_id)
                    .eq("StudentID", student_id)
                    .execute()
                )
            except APIError:
                pass

        raise HTTPException(
            status_code=503,
            detail=(
                "Could not complete the study plan save. "
                "Check the saved timetable before retrying."
            ),
        ) from error



@router.post("/append", status_code=201)
def append_plan(
    data: ConfirmPlanRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)
    for session in data.sessions:
        ensure_future_session(session.scheduled_date, session.start_time)

    verify_enrollments(
        client,
        student_id,
        {item.student_course_id for item in data.sessions},
    )

    try:
        timetable = get_week_timetable(
            client, student_id, data.week_start_date
        )

        if timetable is None:
            raise HTTPException(
                409, "No saved timetable for this week. Generate a new plan."
            )

        timetable_id = int(timetable["TimetableID"])

        existing = (
            client.table("StudySession")
            .select("SessionID,ScheduledDate,StartTime,EndTime")
            .eq("TimetableID", timetable_id)
            .execute()
        ).data or []

        for new in data.sessions:
            for old in existing:
                if str(old["ScheduledDate"])[:10] != new.scheduled_date.isoformat():
                    continue

                start = time.fromisoformat(str(old["StartTime"]))
                end = time.fromisoformat(str(old["EndTime"]))

                if new.start_time < end and new.end_time > start:
                    raise HTTPException(
                        409, "A new session overlaps an existing study session."
                    )

        new_minutes = sum(
            (
                datetime.combine(item.scheduled_date, item.end_time)
                - datetime.combine(item.scheduled_date, item.start_time)
            ).total_seconds() / 60
            for item in data.sessions
        )

        old_hours = float(timetable.get("TotalPlannedHours") or 0)
        new_total = round(old_hours + new_minutes / 60, 2)

        if new_total > 999.99:
            raise HTTPException(422, "Total planned hours exceeds limit")

        rows = [
            {
                "TimetableID": timetable_id,
                "StudentCourseID": item.student_course_id,
                "ScheduledDate": item.scheduled_date.isoformat(),
                "StartTime": item.start_time.strftime("%H:%M:%S"),
                "EndTime": item.end_time.strftime("%H:%M:%S"),
                "Status": "Planned",
                "StudiedSeconds": 0,
                "FocusStarted": False,
            }
            for item in data.sessions
        ]

        saved_ids = []

        try:
            result = (
                client.table("StudySession")
                .insert(rows)
                .execute()
            )

            saved_ids = [
                int(row["SessionID"])
                for row in (result.data or [])
            ]

            if len(saved_ids) != len(rows):
                raise RuntimeError("Not all sessions were saved")

            updated = (
                client.table("StudyTimetable")
                .update({"TotalPlannedHours": new_total})
                .eq("TimetableID", timetable_id)
                .eq("StudentID", student_id)
                .execute()
            )

            if not updated.data:
                raise RuntimeError("Unable to update total study hours")

        except (APIError, RuntimeError) as exc:
            if saved_ids:
                try:
                    (
                        client.table("StudySession")
                        .delete()
                        .eq("TimetableID", timetable_id)
                        .in_("SessionID", saved_ids)
                        .execute()
                    )
                except APIError:
                    pass

            raise HTTPException(
                503,
                "Append failed. Refresh timetable before retrying."
            ) from exc

        return {
            "message": "Additional study sessions saved",
            "TimetableID": timetable_id,
            "SessionsCreated": len(saved_ids),
            "TotalPlannedHours": new_total,
        }

    except HTTPException:
        raise
    except APIError:
        raise HTTPException(
            503, "Unable to append study sessions"
        ) from None


@router.patch("/sessions/{session_id}/move")
def move_study_session(
    session_id: int,
    data: MoveSessionRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)

    ensure_future_session(data.scheduled_date, data.start_time)
    if session_id <= 0:
        raise HTTPException(
            status_code=422,
            detail="Invalid session ID",
        )

    try:
        result = (
            client.table("StudySession")
            .select(
                "SessionID,TimetableID,StudentCourseID,"
                "ScheduledDate,StartTime,EndTime,Status"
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
        timetable_id = int(session["TimetableID"])

        timetable_result = (
            client.table("StudyTimetable")
            .select("TimetableID,WeekStartDate")
            .eq("TimetableID", timetable_id)
            .eq("StudentID", student_id)
            .limit(1)
            .execute()
        )

        if not timetable_result.data:
            raise HTTPException(
                status_code=403,
                detail="You cannot edit this timetable",
            )

        verify_enrollments(
            client,
            student_id,
            {int(session["StudentCourseID"])},
        )

        status = session["Status"]

        if status not in ("Planned", "Rescheduled"):
            raise HTTPException(
                status_code=409,
                detail=(
                    "Completed or missed sessions "
                    "cannot be moved"
                ),
            )

        week_start = date.fromisoformat(
            timetable_result.data[0]["WeekStartDate"]
        )

        if not (
            week_start
            <= data.scheduled_date
            <= week_start + timedelta(days=6)
        ):
            raise HTTPException(
                status_code=422,
                detail=(
                    "The new date must be within "
                    "the same timetable week"
                ),
            )

        old_start = time.fromisoformat(
            session["StartTime"]
        )
        old_end = time.fromisoformat(
            session["EndTime"]
        )

        old_duration = (
            datetime.combine(date.min, old_end)
            - datetime.combine(date.min, old_start)
        )

        new_duration = (
            datetime.combine(date.min, data.end_time)
            - datetime.combine(date.min, data.start_time)
        )

        if old_duration != new_duration:
            raise HTTPException(
                status_code=422,
                detail="Session duration must remain unchanged",
            )

        # Match the Flutter timetable's visible hours.
        if (
            data.start_time < time(8, 0)
            or data.end_time > time(22, 0)
        ):
            raise HTTPException(
                status_code=422,
                detail="Study time must be between 08:00 and 22:00",
            )

        other_result = (
            client.table("StudySession")
            .select(
                "SessionID,StartTime,EndTime"
            )
            .eq("TimetableID", timetable_id)
            .eq(
                "ScheduledDate",
                data.scheduled_date.isoformat(),
            )
            .neq("SessionID", session_id)
            .execute()
        )

        for other in other_result.data or []:
            other_start = time.fromisoformat(
                other["StartTime"]
            )
            other_end = time.fromisoformat(
                other["EndTime"]
            )

            if (
                data.start_time < other_end
                and data.end_time > other_start
            ):
                raise HTTPException(
                    status_code=409,
                    detail="Time conflict with another study session",
                )

        updated = (
            client.table("StudySession")
            .update({
                "ScheduledDate":
                    data.scheduled_date.isoformat(),
                "StartTime":
                    data.start_time.strftime("%H:%M:%S"),
                "EndTime":
                    data.end_time.strftime("%H:%M:%S"),
                "ModifiedDate":
                    datetime.now().isoformat(),
            })
            .eq("SessionID", session_id)
            .eq("TimetableID", timetable_id)
            .in_("Status", ["Planned", "Rescheduled"])
            .execute()
        )

        if not updated.data:
            raise HTTPException(
                status_code=403,
                detail=(
                    "Update not permitted. "
                    "Check StudySession RLS UPDATE policy."
                ),
            )

        return {
            "message": "Session moved successfully",
            "Session": updated.data[0],
        }

    except HTTPException:
        raise

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to update study session",
        ) from None
