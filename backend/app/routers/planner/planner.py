

from datetime import datetime, date, timedelta, timezone
from typing import Annotated, Any

from fastapi import APIRouter, Depends, HTTPException
from postgrest.exceptions import APIError
from pydantic import BaseModel, Field, model_validator
from supabase import Client

from app.auth import get_authenticated_supabase
from app.routers.academic.academic import get_student_id
from app.routers.assessments.automatic_assessment import (
    calculate_assessments,
)
from app.services.planner_algorithms import (
    calculate_priority,
    calculate_risk,
    classify_early_risk,
    recommend_study_hours,
    calculate_gpa,
    calculate_target_grade,
    generate_timetable_preview,
    initial_study_plan,
    suggest_rescheduled_slot,
)

from app.services.goal_adjustments import (
    calculate_goal_adjustments,
    apply_goal_adjustments,
)

from app.services.rule_based_recommendations import (
    generate_study_recommendations,
)

router = APIRouter(prefix="/planner", tags=["Study Planner"])

AuthClient = Annotated[
    Client,
    Depends(get_authenticated_supabase),
]


class RiskRequest(BaseModel):
    quiz_average: float = Field(ge=0, le=100)
    midterm_score: float = Field(ge=0, le=100)
    days_to_exam: int
    total_days: int = Field(gt=0)
    study_hours_logged: float = Field(ge=0)
    recommended_hours: float = Field(gt=0)


class StudyHoursRequest(BaseModel):
    credit_hours: float = Field(gt=0)
    latest_score_average: float = Field(ge=0, le=100)
    days_to_exam: int


class PriorityRequest(BaseModel):
    risk_level: str
    days_to_exam: int
    total_days: int = Field(gt=0)


class GPACourse(BaseModel):
    grade_point: float = Field(ge=0, le=4)
    credit_hours: float = Field(gt=0)


class GPARequest(BaseModel):
    courses: list[GPACourse] = Field(min_length=1)


class AssessmentInput(BaseModel):
    score: float = Field(ge=0, le=100)
    weight: float = Field(ge=0, le=1)


class TargetGradeRequest(BaseModel):
    completed_assessments: list[AssessmentInput]
    target_percentage: float = Field(ge=0, le=100)


class FreeSlot(BaseModel):
    start: datetime
    end: datetime

    @model_validator(mode="after")
    def validate_slot(self):
        if self.end <= self.start:
            raise ValueError("End must be after start")
        if self.start.date() != self.end.date():
            raise ValueError("Slot cannot cross midnight")
        return self


class PlanningSubject(BaseModel):
    student_course_id: int = Field(gt=0)
    risk_level: str
    days_to_exam: int
    total_days: int = Field(gt=0)
    recommended_hours: float = Field(ge=0)


class TimetablePreviewRequest(BaseModel):
    subjects: list[PlanningSubject] = Field(min_length=1)
    free_slots: list[FreeSlot] = Field(min_length=1)

class CGPAGoalRequest(BaseModel):
    previous_cgpa: float = Field(ge=0, le=4)
    previous_credits: float = Field(ge=0)
    target_cgpa: float = Field(ge=0, le=4)
    predicted_grades: dict[int, float] = Field(min_length=1)

class AutomaticTimetableRequest(BaseModel):
    selected_course_ids: list[int] | None = Field(
        default=None, min_length=1
    )

    free_slots: list[FreeSlot] = Field(min_length=1)
    goal: CGPAGoalRequest | None = None
    preferred_duration_minutes: int = Field(default=90)
    break_minutes: int = Field(default=30)
    weekly_capacity_hours: float | None = Field(
        default=None, gt=0, le=80
    )

class RescheduleRequest(BaseModel):
    student_course_id: int = Field(gt=0)
    original_start: datetime
    duration_minutes: int = Field(gt=0)
    exam_date: str
    free_slots: list[FreeSlot]


def _verify_owned_courses(
    client: Client,
    student_id: Any,
    student_course_ids: set[int],
) -> dict[int, dict[str, Any]]:
    if not student_course_ids:
        return {}

    try:
        result = (
            client.table("StudentCourse")
            .select(
                "StudentCourseID,CourseID,Semester,"
                "ExamDate,ReminderSet"
            )
            .eq("StudentID", student_id)
            .in_(
                "StudentCourseID",
                sorted(student_course_ids),
            )
            .execute()
        )
    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to verify enrolled courses",
        ) from None

    owned = {
        int(row["StudentCourseID"]): row
        for row in (result.data or [])
    }

    if set(owned) != student_course_ids:
        raise HTTPException(
            status_code=403,
            detail="One or more courses are not enrolled by you",
        )

    return owned


def _free_slot_payload(slots: list[FreeSlot]):
    return [
        {
            "start": slot.start.isoformat(),
            "end": slot.end.isoformat(),
        }
        for slot in slots
    ]


def _apply_student_goal(
    assessments: list[dict[str, Any]],
    recommendations: list[dict[str, Any]],
    goal: CGPAGoalRequest,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    try:
        goal_result = calculate_goal_adjustments(
            assessments=assessments,
            previous_cgpa=goal.previous_cgpa,
            previous_credits=goal.previous_credits,
            target_cgpa=goal.target_cgpa,
            predicted_grades=goal.predicted_grades,
        )

        adjusted = apply_goal_adjustments(
            recommendations=recommendations,
            goal_result=goal_result,
        )

        return adjusted, goal_result

    except (ValueError, TypeError, OverflowError) as error:
        raise HTTPException(
            status_code=422,
            detail=str(error),
        ) from error


@router.get("/my-courses")
def planner_courses(client: AuthClient):
    student_id = get_student_id(client)

    try:
        enrollments = (
            client.table("StudentCourse")
            .select(
                "StudentCourseID,CourseID,CreditHoursOverride,Semester,"
                "ExamDate,ReminderSet"
            )
            .eq("StudentID", student_id)
            .order("StudentCourseID")
            .execute()
        ).data or []

        if not enrollments:
            return []

        course_ids = sorted({
            int(row["CourseID"])
            for row in enrollments
        })

        courses = (
            client.table("Course")
            .select(
                "CourseID,CourseCode,CourseName,CreditHours"
            )
            .in_("CourseID", course_ids)
            .execute()
        ).data or []

        course_map = {
            int(row["CourseID"]): row
            for row in courses
        }

        return [
            {
                **row,
                "Course": (None if course_map.get(int(row["CourseID"])) is None else {**course_map[int(row["CourseID"])], **({"CreditHours": row["CreditHoursOverride"]} if row.get("CreditHoursOverride") is not None else {})}),
            }
            for row in enrollments
        ]

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to load planning courses",
        ) from None


@router.post("/risk/preview")
def risk_preview(data: RiskRequest, client: AuthClient):
    get_student_id(client)

    try:
        result = calculate_risk(
            quiz_average=data.quiz_average,
            midterm_score=data.midterm_score,
            days_to_exam=data.days_to_exam,
            total_days=data.total_days,
            study_hours_logged=data.study_hours_logged,
            recommended_hours=data.recommended_hours,
        )
        weighted = result["RiskLevel"]
        level, rule = classify_early_risk(weighted, data.quiz_average, data.midterm_score)
        return {**result, "WeightedRiskLevel": weighted, "RiskLevel": level,
                "DecisionRule": rule, "PassMarkAssumption": 50.0}
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc


@router.post("/study-hours/preview")
def study_hours_preview(
    data: StudyHoursRequest,
    client: AuthClient,
):
    get_student_id(client)

    try:
        hours = recommend_study_hours(
            credit_hours=data.credit_hours,
            latest_score_average=data.latest_score_average,
            days_to_exam=data.days_to_exam,
        )
        return {"RecommendedHours": hours}
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc


@router.post("/priority/preview")
def priority_preview(
    data: PriorityRequest,
    client: AuthClient,
):
    get_student_id(client)

    try:
        priority = calculate_priority(
            risk_level=data.risk_level,
            days_to_exam=data.days_to_exam,
            total_days=data.total_days,
        )
        return {"PriorityScore": priority}
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc


@router.post("/gpa/preview")
def gpa_preview(data: GPARequest, client: AuthClient):
    get_student_id(client)

    try:
        value = calculate_gpa([
            course.model_dump()
            for course in data.courses
        ])
        return {"GPA": value}
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc


@router.post("/target-grade/preview")
def target_grade_preview(
    data: TargetGradeRequest,
    client: AuthClient,
):
    get_student_id(client)

    try:
        return calculate_target_grade(
            completed_assessments=[
                item.model_dump()
                for item in data.completed_assessments
            ],
            target_percentage=data.target_percentage,
        )
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc


@router.post("/timetable/preview")
def timetable_preview(
    data: TimetablePreviewRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)

    ids = [
        item.student_course_id
        for item in data.subjects
    ]

    if len(ids) != len(set(ids)):
        raise HTTPException(
            status_code=422,
            detail="Duplicate student course IDs",
        )

    _verify_owned_courses(
        client,
        student_id,
        set(ids),
    )

    try:
        result = generate_timetable_preview(
            subjects=[
                {
                    "StudentCourseID": item.student_course_id,
                    "RiskLevel": item.risk_level,
                    "DaysToExam": item.days_to_exam,
                    "TotalDays": item.total_days,
                    "RecommendedHours": item.recommended_hours,
                }
                for item in data.subjects
            ],
            free_slots=_free_slot_payload(data.free_slots),
        )

        return {
            "Confirmed": False,
            "Saved": False,
            **result,
        }

    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc


@router.post("/timetable/automatic-preview")
def automatic_timetable_preview(
    data: AutomaticTimetableRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)

    try:
        assessments = calculate_assessments(
            client,
            student_id,
        )

        all_assessments = assessments
        if data.selected_course_ids is not None:

            selected = set(data.selected_course_ids)

            owned = {
                int(item["StudentCourseID"])
                for item in assessments
            }

            if not selected.issubset(owned):
                raise HTTPException(
                    403, "Invalid selected courses"
                )

            assessments = [
                item for item in assessments
                if int(item["StudentCourseID"]) in selected
            ]

        subjects = []
        skipped = []
        academic_data = []


        # Always include behaviour-aware recommendations.
        # An applied CGPA goal adds another adjustment layer.
        existing_result = get_study_recommendations(client)
        recommendations = existing_result["Recommendations"]

        goal_result = None

        if data.goal is not None:
            recommendations, goal_result = _apply_student_goal(
                assessments=all_assessments,
                recommendations=recommendations,
                goal=data.goal,
            )

        if data.selected_course_ids is not None:
            recommendations = [
                item for item in recommendations
                if int(item["StudentCourseID"]) in selected
            ]

        recommendation_map = {
            int(item["StudentCourseID"]): item
            for item in recommendations
            if item.get("Status") == "Ready"
        }

        for item in assessments:
            if item.get("AssessmentStatus") != "Ready":
                initial = initial_study_plan(item)
                if initial is not None:
                    subjects.append({
                        "StudentCourseID": int(item["StudentCourseID"]),
                        "RiskLevel": None,
                        "DaysToExam": item.get("DaysToExam"),
                        "TotalDays": 30,
                        "RecommendedHours": initial["PlanningHours"],
                        "ExamDate": item.get("ExamDate"),
                        **initial,
                    })
                    academic_data.append({
                        "StudentCourseID": item["StudentCourseID"],
                        "CourseName": item.get("CourseName"),
                        "RiskLevel": None, "RiskScoreValue": None,
                        "PriorityScore": initial["PlanningPriority"],
                        "RecommendedHours": initial["PlanningHours"],
                        "SuggestedStudyHours": initial["PlanningHours"],
                        "GoalAdditionalHours": 0.0, "AdditionalRecoveryHours": 0.0,
                        **initial,
                    })
                    continue
                skipped.append({
                    "StudentCourseID": item["StudentCourseID"],
                    "CourseName": item.get("CourseName"),
                    "MissingData": item.get("MissingData", []),
                })
                continue

            student_course_id = int(
                item["StudentCourseID"]
            )

            recommendation = recommendation_map.get(
                student_course_id, {}
            )

            planning_hours = recommendation.get(
                "SuggestedStudyHours",
                item["RecommendedHours"],
            )

            if planning_hours is None:
                planning_hours = item["RecommendedHours"]

            subjects.append({
                "StudentCourseID": student_course_id,
                "RiskLevel": item["RiskLevel"],
                "DaysToExam": item["DaysToExam"],
                "TotalDays": 30,
                "RecommendedHours": planning_hours,
                "ExamDate": item.get("ExamDate"),
            })

            academic_data.append({
                "StudentCourseID": item["StudentCourseID"],
                "CourseName": item.get("CourseName"),
                "RiskLevel": item["RiskLevel"],
                "RiskScoreValue": item["RiskScoreValue"],
                "PriorityScore": item["PriorityScore"],
                "RecommendedHours": item["RecommendedHours"],
                "SuggestedStudyHours": planning_hours,
                "GoalAdditionalHours": recommendation.get(
                    "GoalAdditionalHours", 0.0
                ),
                "AdditionalRecoveryHours": recommendation.get(
                    "AdditionalRecoveryHours", 0.0
                ),
            })

        if not subjects:
            return {
                "Confirmed": False,
                "Saved": False,
                "Sessions": [],
                "TotalPlannedHours": 0,
                "SubjectsCovered": 0,
                "SkippedCourses": skipped,
                "AcademicAssessment": [],
                "message": (
                    "No courses have valid planning information "
                    "for automatic timetable generation."
                ),
            }

        from app.services.study_recovery import student_sessions, now_my

        owned_courses = _verify_owned_courses(
            client, student_id, {int(row["StudentCourseID"]) for row in subjects}
        )
        for row in subjects:
            row["ExamDate"] = owned_courses[int(row["StudentCourseID"])].get("ExamDate")
        current = now_my().replace(tzinfo=None)
        subjects = [row for row in subjects if
                    (row.get("PlanningMode") == "Initial" and not row.get("ExamDate")) or
                    (row.get("ExamDate") and date.fromisoformat(str(row["ExamDate"])[:10]) > current.date())]
        if not subjects:
            raise HTTPException(422, "No selected course is eligible for study planning.")
        for slot in data.free_slots:
            if slot.start.tzinfo is not None or slot.end.tzinfo is not None:
                raise HTTPException(422, "Use Malaysian local study times.")
            if slot.start < current:
                raise HTTPException(422, "One or more available study times have passed.")
        result = generate_timetable_preview(
            subjects=subjects,
            free_slots=_free_slot_payload(data.free_slots),
            preferred_duration_minutes=data.preferred_duration_minutes,
            break_minutes=data.break_minutes,
            weekly_capacity_hours=data.weekly_capacity_hours,
            existing_sessions=student_sessions(client, student_id),
            account_for_existing_hours=True,
        )

        return {
            **result,
            "Confirmed": False,
            "Saved": False,
            "AssessmentSource": "Automatic",
            "SkippedCourses": skipped,
            "AcademicAssessment": academic_data,
            **({"message": "Selected courses already meet this week's suggested study hours."}
               if not result["Sessions"] and not result["UnallocatedHours"] else {}),
        }

    except HTTPException:
        raise
    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to generate automatic timetable",
        ) from None
    except ValueError as exc:
        raise HTTPException(
            status_code=422,
            detail=str(exc),
        ) from exc


@router.post("/reschedule/preview")
def reschedule_preview(
    data: RescheduleRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)

    _verify_owned_courses(
        client,
        student_id,
        {data.student_course_id},
    )

    try:
        suggestion = suggest_rescheduled_slot(
            original_start=data.original_start.isoformat(),
            duration_minutes=data.duration_minutes,
            exam_date=data.exam_date,
            free_slots=_free_slot_payload(data.free_slots),
        )

        return {
            "StudentCourseID": data.student_course_id,
            "Suggestion": suggestion,
            "Saved": False,
        }

    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc

# ============================================================
# Rule-Based Intelligent Study Recommendations
# Project I Portfolio Objective 1.2.2
# ============================================================


@router.get("/recommendations")
def get_study_recommendations(
    client: AuthClient,
):


    # ========================================================
    # 1. Identify the authenticated student
    # ========================================================

    student_id = get_student_id(client)

    # ========================================================
    # 2. Calculate existing academic assessments
    #    Portfolio Chapter 4.7
    # ========================================================

    assessments = calculate_assessments(
        client,
        student_id,
    )

    # ========================================================
    # 3. Define the behaviour analysis period
    #
    # Missed sessions:
    #   Current week and previous three weeks
    #
    # Planned / completed sessions:
    #   Current week only
    # ========================================================

    today = datetime.now(timezone(timedelta(hours=8))).date()

    week_start = today - timedelta(
        days=today.weekday()
    )

    week_end = week_start + timedelta(days=6)

    history_start = week_start - timedelta(
        weeks=3
    )

    # ========================================================
    # 4. Find timetables owned by the authenticated student
    # ========================================================

    
    # Reuse the existing student-owned, paginated recovery reader so links
    # across historical and future weeks are not lost. No database writes.
    try:
        from app.services.study_recovery import student_sessions as load_recovery_sessions
        all_sessions = load_recovery_sessions(client, student_id)
        student_sessions = []
        for session in all_sessions:
            day = str(session.get("ScheduledDate") or "")[:10]
            student_sessions.append({
                **session,
                "_RecommendationCountWeekly": week_start.isoformat() <= day <= week_end.isoformat(),
            })
    except APIError as error:
        raise HTTPException(
            status_code=503,
            detail="Unable to load student study sessions for recommendations.",
        ) from error

    recommendations = generate_study_recommendations(
        assessments=assessments,
        sessions=student_sessions,
        weekly_available_hours=None,
    )

    # ========================================================
    # 7. Return recommendations to Flutter
    # ========================================================

    return {
        "Method": "Rule-Based AI",
        "StudentCourseCount": len(assessments),
        "BehaviourDataAvailable": True,
        "BehaviourPeriodStart": (
            history_start.isoformat()
        ),
        "BehaviourPeriodEnd": week_end.isoformat(),
        "RecoveryHistoryScope": "All student-owned sessions",
        "Recommendations": recommendations,
    }

# ============================================================
# GOAL-AWARE RECOMMENDATIONS
# Uses the existing performance and behaviour calculations.
# ============================================================

@router.post("/recommendations/goal-preview")
def goal_study_recommendations(
    goal: CGPAGoalRequest,
    client: AuthClient,
):
    student_id = get_student_id(client)

    assessments = calculate_assessments(
        client, student_id
    )

    existing_result = get_study_recommendations(client)

    adjusted, goal_result = _apply_student_goal(
        assessments=assessments,
        recommendations=existing_result["Recommendations"],
        goal=goal,
    )

    return {
        **existing_result,
        "GoalApplied": True,
        "GoalAnalysis": goal_result,
        "Recommendations": adjusted,
    }




@router.post('/risk-alert/sync')
def sync_risk_alert_endpoint(client: AuthClient):
    from app.services.academic_risk_alerts import sync_for_student
    student_id = get_student_id(client)
    assessments = calculate_assessments(client, student_id)
    try:
        return sync_for_student(student_id, assessments)
    except ValueError as exc:
        raise HTTPException(409, str(exc)) from None
    except Exception:
        import logging
        logging.getLogger(__name__).exception('Risk alert sync failed')
        raise HTTPException(503, 'Risk notification synchronization unavailable') from None
