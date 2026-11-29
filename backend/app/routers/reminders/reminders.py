
import logging
from datetime import datetime, timezone
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from postgrest.exceptions import APIError
from pydantic import BaseModel, Field, field_validator
from supabase import Client

from app.auth import get_authenticated_supabase
from app.routers.academic.academic import get_student_id

logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/reminders",
    tags=["Assessment Reminders"],
)

AuthClient = Annotated[
    Client,
    Depends(get_authenticated_supabase),
]


class ReminderRequest(BaseModel):
    student_course_id: int = Field(gt=0)
    assessment_type: str = Field(min_length=1, max_length=100)
    assessment_name: str = Field(min_length=1, max_length=150)
    due_at: datetime
    minutes_before: int = Field(ge=0, le=525600)
    reminder_enabled: bool = True

    @field_validator("assessment_type", "assessment_name")
    @classmethod
    def clean_text(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("This field cannot be empty")
        return value

    @field_validator("due_at")
    @classmethod
    def require_timezone(cls, value: datetime) -> datetime:
        if value.tzinfo is None or value.utcoffset() is None:
            raise ValueError("Date and time must include a timezone")
        return value


def verify_course(
    client: Client,
    student_id: int,
    student_course_id: int,
):
    result = (
        client.table("StudentCourse")
        .select("StudentCourseID")
        .eq("StudentCourseID", student_course_id)
        .eq("StudentID", student_id)
        .limit(1)
        .execute()
    )

    if not result.data:
        raise HTTPException(
            status_code=404,
            detail="Enrolled course not found or access denied",
        )


def owned_reminder(
    client: Client,
    student_id: int,
    reminder_id: int,
):
    result = (
        client.table("AssessmentReminder")
        .select("*")
        .eq("ReminderID", reminder_id)
        .limit(1)
        .execute()
    )

    if not result.data:
        raise HTTPException(
            status_code=404,
            detail="Reminder not found or access denied",
        )

    reminder = result.data[0]

    verify_course(
        client,
        student_id,
        reminder["StudentCourseID"],
    )

    return reminder


def payload(data: ReminderRequest):
    return {
        "StudentCourseID": data.student_course_id,
        "AssessmentType": data.assessment_type,
        "AssessmentName": data.assessment_name,
        "DueAt": data.due_at.astimezone(timezone.utc).isoformat(),
        "MinutesBefore": data.minutes_before,
        "ReminderEnabled": data.reminder_enabled,
    }


def db_failure(action: str, exc: APIError):
    logger.error("Reminder %s failed: %s", action, exc)
    raise HTTPException(
        status_code=503,
        detail=f"Unable to {action} reminder",
    ) from None


@router.get("/my-reminders")
def list_reminders(client: AuthClient):
    student_id = get_student_id(client)

    try:
        courses = (
            client.table("StudentCourse")
            .select("StudentCourseID")
            .eq("StudentID", student_id)
            .execute()
        ).data or []

        ids = [row["StudentCourseID"] for row in courses]

        if not ids:
            return []

        result = (
            client.table("AssessmentReminder")
            .select("*")
            .in_("StudentCourseID", ids)
            .order("DueAt")
            .execute()
        )

        return result.data or []

    except APIError as exc:
        db_failure("load", exc)


@router.post("/my-reminders", status_code=201)
def create_reminder(
    data: ReminderRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)

    try:
        verify_course(client, student_id, data.student_course_id)

        result = (
            client.table("AssessmentReminder")
            .insert(payload(data))
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=403,
                detail="Unable to create reminder",
            )

        return result.data[0]

    except APIError as exc:
        db_failure("create", exc)


@router.put("/my-reminders/{reminder_id}")
def update_reminder(
    reminder_id: int,
    data: ReminderRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)

    try:
        old = owned_reminder(client, student_id, reminder_id)

        if old["StudentCourseID"] != data.student_course_id:
            raise HTTPException(
                status_code=422,
                detail="Cannot move reminder to another course",
            )

        result = (
            client.table("AssessmentReminder")
            .update({
                **payload(data),
                "ModifiedDate": datetime.now(
                    timezone.utc
                ).isoformat(),
            })
            .eq("ReminderID", reminder_id)
            .eq("StudentCourseID", old["StudentCourseID"])
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=404,
                detail="Reminder not found or access denied",
            )

        return result.data[0]

    except APIError as exc:
        db_failure("update", exc)


@router.delete("/my-reminders/{reminder_id}")
def delete_reminder(
    reminder_id: int,
    client: AuthClient,
):
    student_id = get_student_id(client)

    try:
        old = owned_reminder(client, student_id, reminder_id)

        result = (
            client.table("AssessmentReminder")
            .delete()
            .eq("ReminderID", reminder_id)
            .eq("StudentCourseID", old["StudentCourseID"])
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=404,
                detail="Reminder not found or access denied",
            )

        return {"message": "Reminder deleted"}

    except APIError as exc:
        db_failure("delete", exc)
