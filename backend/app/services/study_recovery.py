import asyncio
import logging
import os
from datetime import datetime, date, time, timedelta, timezone
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from supabase import create_client, Client, ClientOptions

from app.auth import get_authenticated_supabase
from app.config import get_settings
from app.routers.academic.academic import get_student_id
from app.routers.assessments.automatic_assessment import calculate_assessments

log = logging.getLogger("study_recovery")

MY = timezone(timedelta(hours=8))
router = APIRouter(prefix="/study-recovery", tags=["Study Recovery"])
AuthClient = Annotated[Client, Depends(get_authenticated_supabase)]


def now_my():
    return datetime.now(MY)


def monday(d):
    return d - timedelta(days=d.weekday())


def minute(value):
    t = time.fromisoformat(str(value))
    return t.hour * 60 + t.minute


def clock(value):
    return f"{value // 60:02d}:{value % 60:02d}:00"


def planned_seconds(row):
    return (
        minute(row["EndTime"]) - minute(row["StartTime"])
    ) * 60


def remaining_minutes(row):
    studied = row.get("StudiedSeconds")

    if studied is None:
        return None

    remaining = max(
        0,
        planned_seconds(row) - int(studied)
    )

    return (remaining + 59) // 60


def all_rows(query):
    rows = []
    offset = 0

    while True:
        page = query.range(offset, offset + 999).execute().data or []
        rows.extend(page)

        if len(page) < 1000:
            return rows

        offset += 1000


def student_sessions(client, student_id):
    tables = all_rows(
        client.table("StudyTimetable")
        .select("TimetableID,WeekStartDate")
        .eq("StudentID", student_id)
        .order("TimetableID")
    )

    ids = [x["TimetableID"] for x in tables]

    result = []

    for i in range(0, len(ids), 100):
        result.extend(all_rows(
            client.table("StudySession")
            .select("*")
            .in_("TimetableID", ids[i:i+100])
            .order("SessionID")
        ))

    return result


class AvailabilityRequest(BaseModel):
    week_start: date
    slots: list[dict] = Field(min_length=1)
    break_minutes: int = Field(default=0, ge=0, le=120)
    capacity_hours: float | None = Field(default=None, gt=0)


@router.post("/availability")
def save_availability(data: AvailabilityRequest, client: AuthClient):
    student_id = get_student_id(client)

    if data.week_start.weekday() != 0:
        raise HTTPException(422, "Week must start on Monday")

    validated = []

    for item in data.slots:
        try:
            start = datetime.fromisoformat(item["start"])
            end = datetime.fromisoformat(item["end"])
        except (ValueError, KeyError, TypeError):
            raise HTTPException(422, "Invalid availability slot")

        if start.tzinfo is not None or end.tzinfo is not None:
            raise HTTPException(422, "Use Malaysian local study times")

        if (
            end <= start
            or start.date() != end.date()
            or monday(start.date()) != data.week_start
            or start.time() < time(8)
            or end.time() > time(22)
            or start.second or end.second
        ):
            raise HTTPException(422, "Invalid availability range")

        validated.append({
            "start": start.isoformat(),
            "end": end.isoformat(),
        })

    client.table("StudyRecoveryAvailability").upsert({
        "StudentID": student_id,
        "WeekStartDate": data.week_start.isoformat(),
        "Slots": validated,
        "BreakMinutes": data.break_minutes,
        "CapacityHours": data.capacity_hours,
        "ModifiedDate": now_my().isoformat(),
    }, on_conflict="StudentID,WeekStartDate").execute()

    return {"Saved": True, "Slots": len(validated)}


def notice(client, student_id, session_id, kind, message):
    client.table("StudyRecoveryNotice").upsert({
        "StudentID": student_id,
        "SessionID": session_id,
        "Kind": kind,
        "Message": message,
    }, on_conflict="SessionID,Kind", ignore_duplicates=True).execute()


def ranking(row, academic):
    info = academic.get(int(row["StudentCourseID"]), {})

    return (
        -(info.get("PriorityScore") or 0),
        info.get("DaysToExam")
        if info.get("DaysToExam") is not None else 99999,
        row["SessionID"],
    )


def candidate_slot(
    client, student_id, row, sessions, academic,
    explicit_preferences=None,
    option_limit=1,
    allowed_weekdays=None,
    preferred_period=None,
    availability_cache=None,
):
    duration = remaining_minutes(row)

    if duration is None:
        return None, "Historical study progress is unknown"

    if duration <= 0:
        return None, "No remaining study time"

    info = academic.get(int(row["StudentCourseID"]), {})

    if info.get("AssessmentStatus") != "Ready":
        return None, "Complete academic risk assessment first"

    if not info.get("ExamDate"):
        return None, "Exam date is missing"

    exam = date.fromisoformat(str(info["ExamDate"])[:10])
    current = now_my().replace(tzinfo=None)

    if exam <= current.date():
        return None, "Exam date has passed or is today"

    availability = availability_cache if availability_cache is not None else all_rows(
        client.table("StudyRecoveryAvailability")
        .select("*")
        .eq("StudentID", student_id)
        .order("WeekStartDate")
    )

    windows = []

    for week in availability:
        for slot in week["Slots"]:
            start = datetime.fromisoformat(slot["start"])
            end = datetime.fromisoformat(slot["end"])

            windows.append((
                start, end,
                int(week["BreakMinutes"]),
                week.get("CapacityHours")
            ))

    # Only use broad day/hour preferences when the user
    # explicitly confirms the availability quiz.

    if explicit_preferences is not None:
        windows = []

        days = explicit_preferences.available_days
        start_hour = explicit_preferences.available_start_hour
        end_hour = explicit_preferences.available_end_hour

        if not 8 <= start_hour < end_hour <= 22:
            return None, "Invalid available study hours"


        # Preserve confirmed break time and weekly limit
        # when broad availability preferences are supplied.

        applicable = [
            week for week in availability
            if date.fromisoformat(
                str(week["WeekStartDate"])[:10]
            ) <= monday(current.date())
        ]

        latest = (
            max(
                applicable,
                key=lambda week: str(week["WeekStartDate"])
            )
            if applicable else None
        )

        effective_break = (
            int(latest["BreakMinutes"])
            if latest else 30
        )

        effective_capacity = (
            latest.get("CapacityHours")
            if latest else None
        )

        day = current.date()

        while day < exam:
            if day.isoweekday() in days:
                windows.append((
                    datetime.combine(day, time(start_hour)),
                    datetime.combine(day, time(end_hour)),
                    effective_break,
                    effective_capacity,
                ))

            day += timedelta(days=1)



    # CROSS_WEEK_RECOVERY_V3
    #
    # Reuse the latest confirmed weekly availability
    # as a recurring pattern for future weeks.
    # Explicitly configured weeks always take precedence.

    if explicit_preferences is None and availability:

        configured_weeks = {}

        for week in availability:

            week_date = date.fromisoformat(
                str(week["WeekStartDate"])[:10]
            )

            configured_weeks[week_date] = week

        first_week = monday(current.date())
        final_week = monday(
            exam - timedelta(days=1)
        )

        target_week = first_week

        while target_week <= final_week:

            # Preserve the student's own availability
            # whenever this week has been configured.

            if target_week in configured_weeks:

                target_week += timedelta(days=7)
                continue

            previous_weeks = [
                day for day in configured_weeks
                if day <= target_week
            ]

            if not previous_weeks:

                target_week += timedelta(days=7)
                continue

            template_date = max(previous_weeks)

            template = configured_weeks[template_date]

            shift = target_week - template_date

            for slot in template.get("Slots") or []:

                slot_start = datetime.fromisoformat(
                    slot["start"]
                ) + shift

                slot_end = datetime.fromisoformat(
                    slot["end"]
                ) + shift

                if slot_end <= current:
                    continue

                if slot_start.date() >= exam:
                    continue

                if slot_end.date() >= exam:
                    continue

                if slot_end <= slot_start:
                    continue

                windows.append((
                    slot_start,
                    slot_end,
                    int(template["BreakMinutes"]),
                    template.get("CapacityHours"),
                ))

            target_week += timedelta(days=7)

    if not windows:

        return None, (
            "No saved study availability. "
            "Configure your weekly study availability first."
        )


    windows.sort(key=lambda item: item[0])

    occupied = [
        x for x in sessions
        if x["Status"] != "Missed"
    ]

    options = []
    for start, end, rest, capacity in windows:
        if allowed_weekdays and start.isoweekday() not in allowed_weekdays:
            continue
        if preferred_period == "Morning":
            end = min(end, datetime.combine(start.date(), time(12)))
        elif preferred_period == "Afternoon":
            start = max(start, datetime.combine(start.date(), time(12)))
            end = min(end, datetime.combine(start.date(), time(18)))
        elif preferred_period == "Evening":
            start = max(start, datetime.combine(start.date(), time(18)))

        if start.date() >= exam:
            continue

        if end <= current:
            continue

        if capacity is not None:
            week_start = monday(start.date())

            used = sum(
                planned_seconds(x)
                for x in occupied
                if monday(date.fromisoformat(
                    x["ScheduledDate"]
                )) == week_start
            )

            if used + duration * 60 > float(capacity) * 3600:
                continue

        candidate = max(
            start,
            current.replace(second=0, microsecond=0)
                + timedelta(minutes=1)
        )

        while candidate + timedelta(minutes=duration) <= end:

            finish = candidate + timedelta(minutes=duration)

            if candidate.date() >= exam:
                break

            if finish.date() >= exam:
                break


            candidate_start = candidate.hour * 60 + candidate.minute
            candidate_end = finish.hour * 60 + finish.minute

            conflict = any(
                x["ScheduledDate"] == candidate.date().isoformat()
                and candidate_start < minute(x["EndTime"]) + rest
                and candidate_end > minute(x["StartTime"]) - rest
                for x in occupied
            )

            if not conflict:
                found = {
                    "ScheduledDate": candidate.date().isoformat(),
                    "StartTime": clock(candidate_start),
                    "EndTime": clock(candidate_end),
                    "RiskLevel": info["RiskLevel"],
                    "PriorityScore": info["PriorityScore"],
                    "RemainingMinutes": duration,
                }
                if option_limit == 1:
                    return found, None
                if not any(x["ScheduledDate"]==found["ScheduledDate"] and x["StartTime"]==found["StartTime"] for x in options):
                    options.append(found)
                if len(options) >= option_limit:
                    return options, None
                # Alternatives are spaced apart; no multiple fake copies.
                candidate += timedelta(minutes=max(30, duration))
                continue

            candidate += timedelta(minutes=1)

    if options:
        return options, None

    return None, (
        "No suitable study slot before "
        + exam.strftime("%d %b %Y")
        + ". Saved availability, existing sessions, "
        "break time and weekly study limits were checked."
    )


def commit_recovery(client, student_id, session_id, slot, automatic=False):
    result = client.rpc("commit_study_recovery", {
        "p_student_id": student_id,
        "p_session_id": session_id,
        "p_day": slot["ScheduledDate"],
        "p_start": slot["StartTime"],
        "p_end": slot["EndTime"],
        "p_automatic": automatic,
    }).execute().data

    if not isinstance(result, dict):
        raise HTTPException(503, "Recovery was not saved")

    rows = student_sessions(client, student_id)

    replacement = next(
        (row for row in rows
         if row.get("RescheduledFromID") == session_id),
        None,
    )

    if replacement is not None:
        result["rescheduled"] = True
        result["NewSession"] = replacement

        result["NotificationPublished"] = (
            publish_recovery_result(
                client, student_id,
                session_id, replacement
            )
        )

    elif result.get("rescheduled"):
        raise HTTPException(
            503, "Replacement session could not be verified"
        )

    return result


def recover_one(
    client, student_id, session_id,
    automatic=False,
    preferences=None,
    sessions=None,
    academic=None,
):
    if sessions is None:
        sessions = student_sessions(client, student_id)

    row = next(
        (x for x in sessions if x["SessionID"] == session_id),
        None
    )

    if row is None:
        raise HTTPException(404, "Study session not found")

    if row["Status"] != "Missed":
        raise HTTPException(409, "Only missed sessions can be recovered")

    child = next(
        (x for x in sessions
         if x.get("RescheduledFromID") == session_id),
        None
    )

    if child:
        return {
            "rescheduled": True,
            "message": "Session already recovered",
            "NewSession": child,
        }

    if academic is None:
        academic = {
            int(x["StudentCourseID"]): x
            for x in calculate_assessments(client, student_id)
        }

    slot, reason = candidate_slot(
        client, student_id, row, sessions, academic,
        explicit_preferences=preferences
    )

    if slot is None:
        client.table("StudySession").update({
            "RecoveryPendingReason": reason
        }).eq("SessionID", session_id).eq(
            "Status", "Missed"
        ).execute()

        return {
            "rescheduled": False,
            "message": reason,
        }

    result = commit_recovery(
        client, student_id, session_id, slot, automatic
    )

    result["RiskLevel"] = slot["RiskLevel"]
    result["PriorityScore"] = slot["PriorityScore"]

    return result


def recovery_cycle(client):

    now = now_my()

    students = all_rows(
        client.table("Student")
        .select("StudentID")
        .eq("IsActive", True)
        .order("StudentID")
    )

    for student in students:

        student_id = student["StudentID"]

        try:
            sessions = student_sessions(client, student_id)

            # Automatically expire sessions even when Flutter is closed.

            for row in sessions:

                if row["Status"] not in ("Planned", "Rescheduled"):
                    continue

                ending = datetime.combine(
                    date.fromisoformat(row["ScheduledDate"]),
                    time.fromisoformat(row["EndTime"]),
                    tzinfo=MY
                )

                if ending > now:
                    continue

                studied = row.get("StudiedSeconds")
                never_started = studied is None and row.get("FocusStarted") is False
                status = (
                    "Completed"
                    if studied is not None
                    and studied >= planned_seconds(row)
                    else "Missed"
                )

                query = client.table("StudySession").update({
                    "Status": status,
                    "ModifiedDate": now.isoformat(),
                    **({"MissedAt": row.get("MissedAt") or now.isoformat(),
                        "AutoRescheduleDueAt": row.get("AutoRescheduleDueAt") or
                        (ending + timedelta(hours=48)).isoformat()} if status == "Missed" else {}),
                    **({"StudiedSeconds": 0} if never_started else {}),
                }).eq(
                    "SessionID", row["SessionID"]
                ).eq("Status", row["Status"])

                if studied is None:
                    query = query.is_("StudiedSeconds", "null")
                    if never_started:
                        query = query.eq("FocusStarted", False)
                else:
                    query = query.eq("StudiedSeconds", studied)

                query.execute()

            sessions = student_sessions(client, student_id)

            replaced = {
                x["RescheduledFromID"]
                for x in sessions
                if x.get("RescheduledFromID") is not None
            }

            due = []

            for row in sessions:

                sid = row["SessionID"]

                if row["Status"] != "Missed" or sid in replaced:
                    continue

                deadline = row.get("AutoRescheduleDueAt")

                # Historical rows predating the recovery feature
                # are not silently scheduled.

                if not deadline:
                    continue

                deadline = datetime.fromisoformat(
                    deadline.replace("Z", "+00:00")
                )

                if remaining_minutes(row) in (None, 0):
                    continue

                scheduled_end = datetime.combine(date.fromisoformat(str(row["ScheduledDate"])[:10]), time.fromisoformat(str(row["EndTime"])), tzinfo=MY)
                if deadline.tzinfo is None:
                    deadline = deadline.replace(tzinfo=MY)
                deadline = max(deadline, scheduled_end + timedelta(hours=48))
                if deadline <= now:
                    due.append(row)

                elif deadline <= now + timedelta(hours=24):
                    notice(
                        client, student_id, sid,
                        "Reminder24h",
                        "You have unfinished study time. "
                        "Auto Adjust is available before the "
                        "48-hour recovery deadline."
                    )

            if not due:
                continue

            academic = {
                int(x["StudentCourseID"]): x
                for x in calculate_assessments(client, student_id)
            }

            due.sort(key=lambda row: ranking(row, academic))

            for row in due:
                try:
                    result = recover_one(
                        client, student_id,
                        row["SessionID"],
                        automatic=True,
                        academic=academic,
                    )

                    if result.get("rescheduled"):
                        log.info(
                            "[RECOVERY] Session %s recovered",
                            row["SessionID"]
                        )
                    else:
                        notice(
                            client, student_id,
                            row["SessionID"],
                            "PendingRecovery",
                            "Study recovery pending: " +
                            result.get("message", "No available slot")
                        )

                except Exception:
                    log.exception(
                        "Recovery failed for session %s",
                        row["SessionID"]
                    )

        except Exception:
            log.exception(
                "Recovery cycle failed for student %s",
                student_id
            )


async def recovery_worker():

    key = (os.environ.get("UNIXSTUDY_RECOVERY_SERVICE_KEY") or os.environ.get("SUPABASE_SERVICE_ROLE_KEY"))

    if not key:
        log.warning(
            "[RECOVERY] Disabled: backend service key missing"
        )
        return

    client = create_client(
        get_settings().supabase_url,
        key,
        options=ClientOptions(
            persist_session=False,
            auto_refresh_token=False,
        ),
    )

    log.warning("[RECOVERY] Scheduler started; interval=60 seconds")

    while True:
        try:
            await asyncio.to_thread(recovery_cycle, client)
        except Exception:
            log.exception("Recovery scheduler cycle failed")

        await asyncio.sleep(60)


# RECOVERY_RESULT_API_V2

@router.get("/sessions/{session_id}/replacement")
def get_recovery_replacement(session_id: int, client: AuthClient):
    student_id = get_student_id(client)
    rows = student_sessions(client, student_id)
    original = next((row for row in rows if row["SessionID"] == session_id), None)
    if original is None:
        raise HTTPException(404, "Study session not found")
    children = {row["RescheduledFromID"]:row for row in rows if row.get("RescheduledFromID") is not None}
    replacement = children.get(session_id)
    seen = {session_id}
    while replacement is not None and replacement["SessionID"] not in seen:
        seen.add(replacement["SessionID"])
        nxt = children.get(replacement["SessionID"])
        if nxt is None or nxt["SessionID"] in seen: break
        replacement = nxt
    names = recovery_course_names(client, student_id)
    name = names.get(int(original["StudentCourseID"])) or "Course unavailable"
    return {
        "CourseName": name,
        "OriginalSession": {**original, "CourseName":name},
        "NewSession": {**replacement, "CourseName":name} if replacement else None,
    }


class HistoricalProgressInput(BaseModel):
    studied_minutes: int = Field(ge=0)


@router.post("/sessions/{session_id}/confirm-history")
def confirm_historical_progress(
    session_id: int,
    data: HistoricalProgressInput,
    client: AuthClient,
):
    student_id = get_student_id(client)
    rows = student_sessions(client, student_id)

    original = next(
        (row for row in rows
         if row["SessionID"] == session_id),
        None,
    )

    if original is None:
        raise HTTPException(404, "Study session not found")

    if original["Status"] != "Missed":
        raise HTTPException(
            409, "Only missed sessions can be confirmed"
        )

    if original.get("StudiedSeconds") is not None:
        raise HTTPException(
            409, "Study progress has already been recorded"
        )

    if any(
        row.get("RescheduledFromID") == session_id
        for row in rows
    ):
        raise HTTPException(
            409, "This session has already been recovered"
        )

    target = planned_seconds(original)
    # Only the system's recorded progress is used.
    # Missing progress for an unstarted session means zero.

    if original.get("FocusStarted") is True:
        raise HTTPException(
            409,
            "Study progress is not fully synchronised. "
            "Refresh the session and try again."
        )

    studied = 0

    if studied > target:
        raise HTTPException(
            422, "Studied time exceeds the original duration"
        )

    result = (
        client.table("StudySession")
        .update({
            "StudiedSeconds": studied,
            "RecoveryPendingReason": None,
            "ModifiedDate": now_my().isoformat(),
        })
        .eq("SessionID", session_id)
        .eq("Status", "Missed")
        .is_("StudiedSeconds", "null")
        .eq("FocusStarted", False)
        .execute()
    ).data or []

    if not result:
        raise HTTPException(
            409, "Study progress changed. Refresh and try again."
        )

    return {
        "Session": result[0],
        "RemainingMinutes":
            max(0, (target - studied + 59) // 60),
    }


# ------------------------------------------
# 3. Recovery notification
# ------------------------------------------

def publish_recovery_result(
    client, student_id, session_id, replacement
):
    try:
        key = (os.environ.get("UNIXSTUDY_RECOVERY_SERVICE_KEY")
               or os.environ.get("SUPABASE_SERVICE_ROLE_KEY"))

        if not key:
            log.warning(
                "[RECOVERY NOTICE] Server key unavailable"
            )
            return False

        # Confirm ownership using the existing client.
        rows = student_sessions(client, student_id)

        original = next(
            (row for row in rows
             if row["SessionID"] == session_id),
            None,
        )

        if original is None:
            return False

        saved = next(
            (row for row in rows
             if row["SessionID"] ==
                 replacement.get("SessionID")
             and row.get("RescheduledFromID") ==
                 session_id),
            None,
        )

        if saved is None:
            return False

        course_rows = (
            client.table("StudentCourse")
            .select("Course(CourseName)")
            .eq("StudentCourseID",
                original["StudentCourseID"])
            .eq("StudentID", student_id)
            .limit(1)
            .execute()
        ).data or []

        course_name = "Your study session"

        if course_rows:
            course = course_rows[0].get("Course") or {}
            course_name = (
                course.get("CourseName") or course_name
            )

        message = (
            f"{course_name} has been rescheduled from "
            f"{original['ScheduledDate']} "
            f"{str(original['StartTime'])[:5]} to "
            f"{saved['ScheduledDate']} "
            f"{str(saved['StartTime'])[:5]} - "
            f"{str(saved['EndTime'])[:5]}."
        )

        service = create_client(
            get_settings().supabase_url,
            key,
            options=ClientOptions(
                persist_session=False,
                auto_refresh_token=False,
            ),
        )

        existing = (
            service.table("StudyRecoveryNotice")
            .select("Kind,Message")
            .eq("StudentID", student_id)
            .eq("SessionID", session_id)
            .execute()
        ).data or []

        # Avoid an extra notice when the existing RPC
        # has already published the replacement details.
        if any(
            saved["ScheduledDate"] in
            str(row.get("Message", ""))
            and str(saved["StartTime"])[:5] in
            str(row.get("Message", ""))
            for row in existing
        ):
            return True

        notice(
            service,
            student_id,
            session_id,
            "Recovered",
            message,
        )

        return True

    except Exception:
        log.exception(
            "[RECOVERY NOTICE] Could not publish session %s",
            session_id,
        )

        return False



# UX_BUGFIX_20261128_V4

def recovery_course_names(client, student_id):
    enrollments = all_rows(client.table("StudentCourse").select("StudentCourseID,CourseID").eq("StudentID",student_id).order("StudentCourseID"))
    course_ids = sorted({int(row["CourseID"]) for row in enrollments})
    names = {}
    for i in range(0,len(course_ids),100):
        for row in all_rows(client.table("Course").select("CourseID,CourseName").in_("CourseID",course_ids[i:i+100]).order("CourseID")):
            names[int(row["CourseID"])]=row.get("CourseName")
    return {int(row["StudentCourseID"]):names.get(int(row["CourseID"])) for row in enrollments}


def recovery_reason(row, academic):
    if remaining_minutes(row) is not None and remaining_minutes(row) <= 0:
        return "No remaining study time."
    info=academic.get(int(row["StudentCourseID"]),{})
    if not info.get("ExamDate"):
        return "Exam date required."
    if date.fromisoformat(str(info["ExamDate"])[:10]) <= now_my().date():
        return "Exam date has passed or is today."
    if info.get("AssessmentStatus") != "Ready":
        return "Add at least one available assessment score."
    return None


@router.get("/calendar-links")
def calendar_recovery_links(client: AuthClient):
    student_id=get_student_id(client)
    rows=student_sessions(client,student_id)
    return {"RecoveredIds":sorted({row["RescheduledFromID"] for row in rows if row.get("RescheduledFromID") is not None})}


@router.get("/period")
def recovery_period(start_date: date, end_date: date, client: AuthClient):
    if end_date < start_date or (end_date-start_date).days>366:
        raise HTTPException(422,"Invalid recovery period")
    student_id=get_student_id(client)
    rows=student_sessions(client,student_id)
    replaced={row["RescheduledFromID"] for row in rows if row.get("RescheduledFromID") is not None}
    academic={int(row["StudentCourseID"]):row for row in calculate_assessments(client,student_id)}
    names=recovery_course_names(client,student_id)
    result=[]
    recovered=0
    for row in rows:
        day=date.fromisoformat(str(row["ScheduledDate"])[:10])
        if row["Status"]!="Missed" or not start_date<=day<=end_date: continue
        if row["SessionID"] in replaced:
            recovered+=1
            continue
        reason=recovery_reason(row,academic)
        result.append({**row,"CourseName":names.get(int(row["StudentCourseID"])) or "Course unavailable",
                       "Eligible":reason is None and row.get("StudiedSeconds") is not None,
                       "RequiresHistoryConfirmation":reason is None and row.get("StudiedSeconds") is None,
                       "RecoveryReason":reason or ("Confirm historical progress before recovery." if row.get("StudiedSeconds") is None else None)})
    result.sort(key=lambda row:ranking(row,academic))
    return {"Sessions":result,"AlreadyRecoveredCount":recovered}


class BatchRecoveryInput(BaseModel):
    session_ids: list[int] = Field(min_length=1, max_length=200)


@router.post("/batch")
def recover_batch(data: BatchRecoveryInput, client: AuthClient):
    student_id=get_student_id(client)
    rows=student_sessions(client,student_id)
    by_id={row["SessionID"]:row for row in rows}
    selected=set(data.session_ids)
    if not selected.issubset(by_id):
        raise HTTPException(404,"One or more sessions were not found")
    academic={int(row["StudentCourseID"]):row for row in calculate_assessments(client,student_id)}
    results=[]
    for original in sorted((by_id[sid] for sid in selected),key=lambda row:ranking(row,academic)):
        try:
            result=recover_one(client,student_id,original["SessionID"],sessions=rows,academic=academic)
            replacement=result.get("NewSession")
            success=bool(result.get("rescheduled") and isinstance(replacement,dict))
            results.append({"original":original,"success":success,"replacement":replacement,"message":result.get("message")})
            if success:
                # Maintain a fresh occupied set after every successful commit.
                rows=student_sessions(client,student_id)
        except HTTPException as exc:
            results.append({"original":original,"success":False,"message":str(exc.detail)})
        except Exception:
            log.exception("Batch recovery failed for %s",original["SessionID"])
            results.append({"original":original,"success":False,"message":"Unable to save recovery. Please refresh and retry."})
            # Reload in case a database transaction committed before a response failed.
            rows=student_sessions(client,student_id)
    return {"Results":results}


@router.get("/sessions/{session_id}/options")
def recovery_options(session_id: int, client: AuthClient, period: str="Any time", days: str="Any"):
    student_id=get_student_id(client)
    rows=student_sessions(client,student_id)
    row=next((item for item in rows if item["SessionID"]==session_id),None)
    if row is None: raise HTTPException(404,"Study session not found")
    if row["Status"]!="Missed": raise HTTPException(409,"Only missed sessions use recovery options")
    if any(item.get("RescheduledFromID")==session_id for item in rows):
        raise HTTPException(409,"This session has already been rescheduled")
    academic={int(item["StudentCourseID"]):item for item in calculate_assessments(client,student_id)}
    allowed = [1,2,3,4,5] if days=="Weekdays" else [6,7] if days=="Weekends" else None
    options,reason=candidate_slot(client,student_id,row,rows,academic,option_limit=8,
                                 allowed_weekdays=allowed,preferred_period=period)
    return {"Options":options or [],"message":reason}
