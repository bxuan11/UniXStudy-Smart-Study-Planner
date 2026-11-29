
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from postgrest.exceptions import APIError
from pydantic import BaseModel, Field
from supabase import Client

from app.auth import get_authenticated_supabase
from app.routers.academic.academic import get_student_id


router = APIRouter(
    prefix="/enrollment",
    tags=["Course Enrollment"]
)

AuthClient = Annotated[
    Client,
    Depends(get_authenticated_supabase)
]


class EnrollmentRequest(BaseModel):
    course_id: int = Field(gt=0)
    semester: str = Field(min_length=1, max_length=50)
    enrollment_type: str = Field(
        default="Core",
        min_length=1,
        max_length=50
    )
    study_type: str | None = Field(default=None, max_length=20)


def is_mpu_course(course):
    return str(course.get("CourseCode") or "").strip().upper().startswith("MPU")


def enrollment_classification(enrollment_type, study_type=None):
    # Keep legacy Resit/Repeat clients working; their course category is unknown.
    kind = enrollment_type.strip().title()
    if kind in ("Core", "Elective"):
        attempt = "Normal" if study_type is None else study_type.strip().title()
        if attempt in ("Normal", "Resit", "Repeat"):
            return kind, kind, attempt
    elif kind in ("Resit", "Repeat") and study_type is None:
        return kind, None, kind
    raise HTTPException(422, "Choose Core or Elective and Normal, Resit or Repeat")


@router.get("/available-courses")
def get_available_courses(client: AuthClient):
    try:
        result = (
            client.table("Course")
            .select(
                "CourseID,CourseCode,"
                "CourseName,CreditHours"
            )
            .eq("Trash", False)
            .order("CourseCode")
            .execute()
        )

        return [row for row in (result.data or []) if not is_mpu_course(row)]

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to load available courses"
        ) from None


@router.get("/my-courses")
def get_enrolled_courses(client: AuthClient):
    student_id = get_student_id(client)

    try:
        enrollment_result = (
            client.table("StudentCourse")
            .select(
                "StudentCourseID,StudentID,CourseID,"
                "Semester,EnrollmentType,CourseType,StudyType,ExamDate,"
                "ReminderSet"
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
                "CourseID,CourseCode,"
                "CourseName,CreditHours"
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
                "Course": course_map.get(row["CourseID"])
            }
            for row in enrollments
        ]

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to load enrolled courses"
        ) from None


@router.post("/my-courses", status_code=201)
def enroll_course(
    data: EnrollmentRequest,
    client: AuthClient
):
    student_id = get_student_id(client)

    semester = data.semester.strip()
    enrollment_type = data.enrollment_type.strip()

    if not semester or not enrollment_type:
        raise HTTPException(
            status_code=422,
            detail="Semester and enrollment type are required"
        )

    enrollment_type, course_type, study_type = enrollment_classification(
        enrollment_type, data.study_type
    )

    try:
        course_result = (
            client.table("Course")
            .select("CourseID,CourseCode")
            .eq("CourseID", data.course_id)
            .eq("Trash", False)
            .limit(1)
            .execute()
        )

        if not course_result.data:
            raise HTTPException(
                status_code=404,
                detail="Active course not found"
            )

        if is_mpu_course(course_result.data[0]):
            raise HTTPException(422, "MPU courses are excluded from new study-plan enrollments")

        existing = (
            client.table("StudentCourse")
            .select("StudentCourseID")
            .eq("StudentID", student_id)
            .eq("CourseID", data.course_id)
            .eq("Semester", semester)
            .limit(1)
            .execute()
        )

        if existing.data:
            raise HTTPException(
                status_code=409,
                detail="Course already enrolled for this semester"
            )

        result = (
            client.table("StudentCourse")
            .insert({
                "StudentID": student_id,
                "CourseID": data.course_id,
                "Semester": semester,
                "EnrollmentType": enrollment_type,
                "CourseType": course_type,
                "StudyType": study_type
            })
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=403,
                detail="Unable to enroll in course"
            )

        return result.data[0]

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to enroll in course"
        ) from None


@router.delete("/my-courses/{student_course_id}")
def delete_enrollment(
    student_course_id: int,
    client: AuthClient
):
    student_id = get_student_id(client)

    try:
        enrollment = (
            client.table("StudentCourse")
            .select("StudentCourseID")
            .eq("StudentCourseID", student_course_id)
            .eq("StudentID", student_id)
            .limit(1)
            .execute()
        )

        if not enrollment.data:
            raise HTTPException(
                status_code=404,
                detail="Enrollment not found or access denied"
            )

        scores = (
            client.table("AssessmentScore")
            .select("ScoreID")
            .eq("StudentCourseID", student_course_id)
            .limit(1)
            .execute()
        )

        if scores.data:
            raise HTTPException(
                status_code=409,
                detail=(
                    "This course has assessment scores. "
                    "Enrollment cannot be deleted."
                )
            )

        result = (
            client.table("StudentCourse")
            .delete()
            .eq("StudentCourseID", student_course_id)
            .eq("StudentID", student_id)
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=404,
                detail="Enrollment not found or access denied"
            )

        return {
            "message": "Enrollment deleted successfully"
        }

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to delete enrollment"
        ) from None
