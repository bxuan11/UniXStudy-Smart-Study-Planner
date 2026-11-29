
import logging
from datetime import date
from decimal import Decimal
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from postgrest.exceptions import APIError
from pydantic import (
    BaseModel,
    Field,
    field_validator,
    model_validator,
)
from supabase import Client

from app.auth import get_authenticated_supabase
from app.routers.academic.academic import get_student_id
from app.services.risk_sync import sync_risk_safely

logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/scores",
    tags=["Assessment Scores"],
)

AuthClient = Annotated[
    Client,
    Depends(get_authenticated_supabase),
]


class AssessmentScoreRequest(BaseModel):
    student_course_id: int = Field(gt=0)
    assessment_type: str = Field(
        min_length=1,
        max_length=100,
    )
    score: Decimal = Field(ge=0, le=100)
    max_score: Decimal = Field(gt=0, le=100)
    recorded_date: date = Field(default_factory=date.today)

    @field_validator("assessment_type")
    @classmethod
    def clean_assessment_type(cls, value: str) -> str:
        cleaned = value.strip()

        if not cleaned:
            raise ValueError(
                "Assessment type cannot be empty"
            )

        if len(cleaned) > 100:
            raise ValueError("Maximum 100 characters")

        return cleaned

    @model_validator(mode="after")
    def validate_score(self):
        if not self.score.is_finite():
            raise ValueError("Score must be finite")

        if not self.max_score.is_finite():
            raise ValueError("Maximum score must be finite")

        if self.score > self.max_score:
            raise ValueError(
                "Score cannot exceed maximum score"
            )

        return self


def verify_student_course(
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
            detail=(
                "Enrolled course not found "
                "or access denied"
            ),
        )


def build_score_payload(data: AssessmentScoreRequest):
    return {
        "StudentCourseID": data.student_course_id,
        "AssessmentType": data.assessment_type,
        "Score": str(data.score),
        "MaxScore": str(data.max_score),
        "RecordedDate": data.recorded_date.isoformat(),
    }


def database_error(action: str, exc: APIError):
    logger.error(
        "Assessment score database error during %s: %s",
        action,
        exc,
    )
    raise HTTPException(
        status_code=503,
        detail=(
            f"Unable to {action} assessment score. "
            "Please check the backend logs."
        ),
    ) from None


@router.get("/my-scores")
def get_my_scores(
    client: AuthClient,
    student_course_id: int | None = None,
):
    student_id = get_student_id(client)

    try:
        query = (
            client.table("StudentCourse")
            .select(
                "StudentCourseID,CourseID,Semester"
            )
            .eq("StudentID", student_id)
        )

        if student_course_id is not None:
            query = query.eq(
                "StudentCourseID",
                student_course_id,
            )

        enrollments = query.execute().data or []

        if not enrollments:
            return []

        enrollment_map = {
            row["StudentCourseID"]: row
            for row in enrollments
        }

        result = (
            client.table("AssessmentScore")
            .select(
                "ScoreID,StudentCourseID,"
                "AssessmentType,Score,MaxScore,"
                "RecordedDate,ModifiedDate"
            )
            .in_(
                "StudentCourseID",
                list(enrollment_map.keys()),
            )
            .order("RecordedDate", desc=True)
            .execute()
        )

        return [
            {
                **row,
                "CourseID": enrollment_map[
                    row["StudentCourseID"]
                ]["CourseID"],
                "Semester": enrollment_map[
                    row["StudentCourseID"]
                ]["Semester"],
            }
            for row in (result.data or [])
        ]

    except APIError as exc:
        database_error("load", exc)


@router.post("/my-scores", status_code=201)
def add_score(
    data: AssessmentScoreRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)

    try:
        verify_student_course(
            client,
            student_id,
            data.student_course_id,
        )

        result = (
            client.table("AssessmentScore")
            .insert(build_score_payload(data))
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=403,
                detail="Unable to add assessment score",
            )

    except APIError as exc:
        database_error("add", exc)

    saved = result.data[0]

    return {
        **saved,
        **sync_risk_safely(client),
    }


@router.put("/my-scores/{score_id}")
def update_score(
    score_id: int,
    data: AssessmentScoreRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)

    try:
        existing = (
            client.table("AssessmentScore")
            .select("ScoreID,StudentCourseID")
            .eq("ScoreID", score_id)
            .limit(1)
            .execute()
        )

        if not existing.data:
            raise HTTPException(
                status_code=404,
                detail="Assessment score not found",
            )

        original_course_id = (
            existing.data[0]["StudentCourseID"]
        )

        verify_student_course(
            client,
            student_id,
            original_course_id,
        )

        verify_student_course(
            client,
            student_id,
            data.student_course_id,
        )

        result = (
            client.table("AssessmentScore")
            .update(build_score_payload(data))
            .eq("ScoreID", score_id)
            .eq(
                "StudentCourseID",
                original_course_id,
            )
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=404,
                detail="Score not found or access denied",
            )

    except APIError as exc:
        database_error("update", exc)

    saved = result.data[0]

    return {
        **saved,
        **sync_risk_safely(client),
    }


@router.delete("/my-scores/{score_id}")
def delete_score(
    score_id: int,
    client: AuthClient,
):
    student_id = get_student_id(client)

    try:
        existing = (
            client.table("AssessmentScore")
            .select("ScoreID,StudentCourseID")
            .eq("ScoreID", score_id)
            .limit(1)
            .execute()
        )

        if not existing.data:
            raise HTTPException(
                status_code=404,
                detail="Assessment score not found",
            )

        original_course_id = (
            existing.data[0]["StudentCourseID"]
        )

        verify_student_course(
            client,
            student_id,
            original_course_id,
        )

        result = (
            client.table("AssessmentScore")
            .delete()
            .eq("ScoreID", score_id)
            .eq(
                "StudentCourseID",
                original_course_id,
            )
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=404,
                detail="Score not found or access denied",
            )

    except APIError as exc:
        database_error("delete", exc)

    return {
        "message": (
            "Assessment score deleted successfully"
        ),
        **sync_risk_safely(client),
    }
