
import logging
from datetime import date
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from postgrest.exceptions import APIError
from pydantic import BaseModel
from supabase import Client

from app.auth import get_authenticated_supabase
from app.routers.academic.academic import get_student_id
from app.services.risk_sync import sync_risk_safely

logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/exams",
    tags=["Exam Dates & Reminders"],
)

AuthClient = Annotated[
    Client,
    Depends(get_authenticated_supabase),
]


class ExamUpdateRequest(BaseModel):
    exam_date: date | None = None
    reminder_set: bool = False


@router.get("/my-exams")
def get_my_exams(client: AuthClient):
    student_id = get_student_id(client)

    try:
        enrollment_result = (
            client.table("StudentCourse")
            .select(
                "StudentCourseID,CourseID,Semester,"
                "EnrollmentType,CourseType,StudyType,ExamDate,ReminderSet"
            )
            .eq("StudentID", student_id)
            .order("StudentCourseID")
            .execute()
        )

        enrollments = enrollment_result.data or []

        if not enrollments:
            return []

        course_ids = list({
            row["CourseID"]
            for row in enrollments
        })

        course_result = (
            client.table("Course")
            .select(
                "CourseID,CourseCode,CourseName,CreditHours"
            )
            .in_("CourseID", course_ids)
            .execute()
        )

        course_map = {
            row["CourseID"]: row
            for row in (course_result.data or [])
        }

        return [
            {
                **row,
                "Course": course_map.get(
                    row["CourseID"]
                ),
            }
            for row in enrollments
        ]

    except APIError as exc:
        logger.error("Load exams failed: %s", exc)
        raise HTTPException(
            status_code=503,
            detail="Unable to load exam information",
        ) from None


@router.put("/my-exams/{student_course_id}")
def update_my_exam(
    student_course_id: int,
    data: ExamUpdateRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)

    try:
        existing = (
            client.table("StudentCourse")
            .select("StudentCourseID")
            .eq(
                "StudentCourseID",
                student_course_id,
            )
            .eq("StudentID", student_id)
            .limit(1)
            .execute()
        )

        if not existing.data:
            raise HTTPException(
                status_code=404,
                detail=(
                    "Enrolled course not found "
                    "or access denied"
                ),
            )

        if data.reminder_set and data.exam_date is None:
            raise HTTPException(
                status_code=422,
                detail=(
                    "Set an exam date before "
                    "enabling reminder"
                ),
            )

        result = (
            client.table("StudentCourse")
            .update({
                "ExamDate": (
                    data.exam_date.isoformat()
                    if data.exam_date
                    else None
                ),
                "ReminderSet": data.reminder_set,
            })
            .eq(
                "StudentCourseID",
                student_course_id,
            )
            .eq("StudentID", student_id)
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=403,
                detail=(
                    "Unable to update exam information"
                ),
            )

    except APIError as exc:
        logger.error("Update exam failed: %s", exc)
        raise HTTPException(
            status_code=503,
            detail="Unable to update exam information",
        ) from None

    saved = result.data[0]

    return {
        **saved,
        **sync_risk_safely(client),
    }
