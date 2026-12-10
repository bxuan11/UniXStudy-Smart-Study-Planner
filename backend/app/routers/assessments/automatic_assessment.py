

import logging
from collections import defaultdict
from datetime import date, datetime, timedelta, timezone
import math
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from postgrest.exceptions import APIError
from supabase import Client

from app.auth import get_authenticated_supabase
from app.routers.academic.academic import get_student_id
from app.services.planner_algorithms import (
    calculate_risk,
    classify_early_risk,
    calculate_priority,
    recommend_study_hours,
    initial_study_plan,
)

logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/planner",
    tags=["Automatic Academic Assessment"],
)

AuthClient = Annotated[
    Client,
    Depends(get_authenticated_supabase),
]

TOTAL_PLANNING_DAYS = 30


def percentage(row):
    try:
        maximum = float(row["MaxScore"])
        score = float(row["Score"])
    except (ValueError, TypeError, KeyError):
        return None

    if not math.isfinite(maximum) or not math.isfinite(score) or maximum <= 0 or score < 0 or score > maximum:
        return None

    return score / maximum * 100


def assessment_category(value):
    name = str(value or "").strip().lower()

    if "quiz" in name:
        return "quiz"

    if "midterm" in name or "mid-term" in name:
        return "midterm"

    return "other"


def average(values):
    return sum(values) / len(values) if values else None


def minutes_between(start_value, end_value):
    start = datetime.strptime(
        str(start_value)[:8], "%H:%M:%S"
    )
    end = datetime.strptime(
        str(end_value)[:8], "%H:%M:%S"
    )
    return max(0, int((end - start).total_seconds() / 60))


def actual_study_minutes(session, planned_minutes):
    # Actual recorded time takes precedence over status; historical completed
    # rows without a progress value retain the documented legacy fallback.
    studied = session.get("StudiedSeconds")
    if studied is None:
        return planned_minutes if session.get("Status") == "Completed" else 0.0
    try:
        seconds = float(studied)
    except (TypeError, ValueError):
        return 0.0
    if not math.isfinite(seconds):
        return 0.0
    return min(planned_minutes, max(0.0, seconds) / 60)


from app.services.adaptive_study_risk import (
    load_history as load_adaptive_history,
    summarise_history as summarise_adaptive_history,
    apply_adjustment as apply_adaptive_adjustment,
)

def calculate_assessments(client: Client, student_id: int):
    today = datetime.now(timezone(timedelta(hours=8))).date()
    week_start = today - timedelta(days=today.weekday())
    week_end = week_start + timedelta(days=6)

    enrollments = (
        client.table("StudentCourse")
        .select("StudentCourseID,CourseID,CreditHoursOverride,Semester,ExamDate")
        .eq("StudentID", student_id)
        .order("StudentCourseID")
        .execute()
    ).data or []

    if not enrollments:
        return []

    enrollment_ids = [
        int(row["StudentCourseID"]) for row in enrollments
    ]

    adaptive_history = summarise_adaptive_history(
        load_adaptive_history(client, student_id, enrollment_ids), today
    )
    course_ids = sorted({
        int(row["CourseID"]) for row in enrollments
    })

    courses = (
        client.table("Course")
        .select("CourseID,CourseCode,CourseName,CreditHours")
        .in_("CourseID", course_ids)
        .execute()
    ).data or []

    course_map = {
        int(row["CourseID"]): row for row in courses
    }

    scores = (
        client.table("AssessmentScore")
        .select(
            "StudentCourseID,AssessmentType,"
            "Score,MaxScore,RecordedDate"
        )
        .in_("StudentCourseID", enrollment_ids)
        .execute()
    ).data or []

    score_map = defaultdict(list)

    for score in scores:
        score_map[int(score["StudentCourseID"])].append(score)

    # Only this student's current-week timetable is relevant
    # to the weekly study-effort component.
    timetables = (
        client.table("StudyTimetable")
        .select("TimetableID")
        .eq("StudentID", student_id)
        .eq("WeekStartDate", week_start.isoformat())
        .execute()
    ).data or []

    timetable_ids = [
        int(row["TimetableID"]) for row in timetables
    ]

    completed_minutes = defaultdict(int)

    if timetable_ids:
        sessions = (
            client.table("StudySession")
            .select(
                "StudentCourseID,ScheduledDate,"
                "StartTime,EndTime,Status,StudiedSeconds"
            )
            .in_("TimetableID", timetable_ids)
            .in_("StudentCourseID", enrollment_ids)
            .gte("ScheduledDate", week_start.isoformat())
            .lte("ScheduledDate", week_end.isoformat())
            .execute()
        ).data or []

        
        for session in sessions:
            planned_minutes = minutes_between(
                session["StartTime"], session["EndTime"]
            )

            actual_minutes = actual_study_minutes(session, planned_minutes)

            completed_minutes[
                int(session["StudentCourseID"])
            ] += actual_minutes

    results = []

    for enrollment in enrollments:
        student_course_id = int(
            enrollment["StudentCourseID"]
        )
        course = course_map.get(
            int(enrollment["CourseID"]), {}
        )
        course_scores = score_map[student_course_id]

        quiz_values = []
        midterm_values = []
        all_values = []

        for score in course_scores:
            value = percentage(score)

            if value is None:
                continue

            all_values.append(value)
            category = assessment_category(
                score["AssessmentType"]
            )

            if category == "quiz":
                quiz_values.append(value)
            elif category == "midterm":
                midterm_values.append(value)

        quiz_average = average(quiz_values)
        midterm_average = average(midterm_values)
        latest_average = average(all_values)

        exam_raw = enrollment.get("ExamDate")
        exam_date = None

        if exam_raw:
            try:
                exam_date = date.fromisoformat(
                    str(exam_raw)[:10]
                )
            except ValueError:
                pass

        days_to_exam = (
            (exam_date - today).days
            if exam_date is not None
            else None
        )

        credit_raw = enrollment.get("CreditHoursOverride")
        if credit_raw is None:
            credit_raw = course.get("CreditHours")
        credit_hours = None

        try:
            if credit_raw is not None:
                credit_hours = float(credit_raw)
        except (ValueError, TypeError):
            pass

        study_hours_logged = round(
            completed_minutes[student_course_id] / 60, 2
        )

        result = {
            "StudentCourseID": student_course_id,
            "CourseID": enrollment["CourseID"],
            "CourseCode": course.get("CourseCode"),
            "CourseName": course.get("CourseName"),
            "CreditHours": credit_raw,
            "ExamDate": exam_raw,
            "DaysToExam": days_to_exam,
            "QuizAverage": quiz_average,
            "MidtermAverage": midterm_average,
            "LatestScoreAverage": latest_average,
            "StudyHoursLogged": study_hours_logged,
            "StudyWeekStart": week_start.isoformat(),
            "RecommendedHours": None,
            "RiskScoreValue": None,
            "RiskLevel": None,
            "PriorityScore": None,
            "AssessmentStatus": "Insufficient Data",
            "MissingData": [],
        }

        missing = []

        if days_to_exam is None:
            missing.append("ExamDate")
        elif days_to_exam <= 0:
            missing.append("Future ExamDate")

        if latest_average is None:
            missing.append("Assessment Scores")

        if credit_hours is None or not math.isfinite(credit_hours) or credit_hours <= 0:
            missing.append("Valid CreditHours")

        can_recommend = (
            days_to_exam is not None
            and days_to_exam > 0
            and latest_average is not None
            and credit_hours is not None
            and math.isfinite(credit_hours)
            and credit_hours > 0
        )

        if can_recommend:
            recommended = recommend_study_hours(
                credit_hours=credit_hours,
                latest_score_average=latest_average,
                days_to_exam=days_to_exam,
            )
            result["RecommendedHours"] = recommended
            result["RecommendationBreakdown"] = {
                "BaseHours": credit_hours * 1.5,
                "PerformanceMultiplier": 1.4 if latest_average < 60 else 1.2 if latest_average < 80 else 1.0,
                "UrgencyMultiplier": 1.5 if days_to_exam <= 7 else 1.3 if days_to_exam <= 14 else 1.1 if days_to_exam <= 30 else 1.0,
                "RecommendedHours": recommended,
            }

            # Missing components use the available score average.
            if latest_average is not None:
                risk = calculate_risk(
                    quiz_average=(
                        quiz_average
                        if quiz_average is not None
                        else latest_average
                    ),
                    midterm_score=(
                        midterm_average
                        if midterm_average is not None
                        else latest_average
                    ),
                    days_to_exam=days_to_exam,
                    total_days=TOTAL_PLANNING_DAYS,
                    study_hours_logged=study_hours_logged,
                    recommended_hours=recommended,
                )

                weighted_level = risk["RiskLevel"]
                final_level, decision_rule = classify_early_risk(
                    weighted_level, quiz_average, midterm_average
                )
                risk["WeightedRiskLevel"] = weighted_level
                risk["RiskLevel"] = final_level
                risk["DecisionRule"] = decision_rule
                risk["PassMarkAssumption"] = 50.0
                
                apply_adaptive_adjustment(risk, adaptive_history.get(student_course_id, {}))
                priority = calculate_priority(
                    risk_level=risk["RiskLevel"],
                    days_to_exam=days_to_exam,
                    total_days=TOTAL_PLANNING_DAYS,
                )

                result.update({
                    "RiskScoreValue": risk["RiskScoreValue"],
                    "RiskLevel": risk["RiskLevel"],
                    "PriorityScore": priority,
                    "AssessmentStatus": "Ready",
                    "RiskBreakdown": risk,
                    
                    "ValidAssessmentCount": len(all_values),
                    "EstimatedRiskInputs": [
                        label
                        for label, value in (
                            ("Quiz", quiz_average),
                            ("Midterm", midterm_average),
                        )
                        if value is None
                    ],
                })
            else:
                result["AssessmentStatus"] = (
                    "Study Hours Available"
                )

        result["MissingData"] = missing
        initial = initial_study_plan(result)
        if initial is not None:
            result.update(initial)
        results.append(result)

    return results


@router.post("/automatic-assessment/sync-risk")
def sync_risk_scores(client: AuthClient):
    """
    Recalculate and persist current risk scores.

    Uses only courses owned by the authenticated student.
    Existing rows are updated; missing rows are inserted.
    Does not change the timetable or assessment scores.
    """
    student_id = get_student_id(client)

    try:
        assessments = calculate_assessments(
            client, student_id
        )

        ready = [
            item for item in assessments
            if item["AssessmentStatus"] == "Ready"
        ]

        if not ready:
            return {
                "Saved": 0,
                "Skipped": len(assessments),
                "message": "No courses have complete risk inputs",
            }

        from app.services.risk_sync import risk_component_columns_available, risk_component_payload
        components_available = risk_component_columns_available(client)
        ids = [
            item["StudentCourseID"] for item in ready
        ]

        existing = (
            client.table("RiskScore")
            .select("RiskScoreID,StudentCourseID")
            .in_("StudentCourseID", ids)
            .order("CalculatedDate", desc=True)
            .execute()
        ).data or []

        latest_by_course = {}

        for row in existing:
            course_id = int(row["StudentCourseID"])
            if course_id not in latest_by_course:
                latest_by_course[course_id] = row

        saved = 0
        failures = []

        for item in ready:
            course_id = item["StudentCourseID"]
            risk = item["RiskBreakdown"]

            payload = {
                "StudentCourseID": course_id,
                "RiskScoreValue": item["RiskScoreValue"],
                "RiskLevel": item["RiskLevel"],
                "QuizComponent": risk["QuizRisk"],
                "MidtermComponent": risk["MidtermRisk"],
                "CalculatedDate": datetime.now().astimezone().isoformat(),
            }

            if components_available:
                payload.update(risk_component_payload(risk))

            try:
                previous = latest_by_course.get(course_id)

                if previous:
                    response = (
                        client.table("RiskScore")
                        .update(payload)
                        .eq("RiskScoreID", previous["RiskScoreID"])
                        .eq("StudentCourseID", course_id)
                        .execute()
                    )
                else:
                    response = (
                        client.table("RiskScore")
                        .insert(payload)
                        .execute()
                    )

                if not response.data:
                    failures.append(course_id)
                else:
                    saved += 1

            except APIError:
                logger.exception(
                    "RiskScore save failed for course %s",
                    course_id,
                )
                failures.append(course_id)

        if failures:
            raise HTTPException(
                status_code=503,
                detail={
                    "message": (
                        "Some risk scores could not be saved. "
                        "Check RiskScore RLS policies."
                    ),
                    "Saved": saved,
                    "FailedStudentCourseIDs": failures,
                },
            )

        return {
            "Saved": saved,
            "Skipped": len(assessments) - len(ready),
            "message": "Risk scores synchronized successfully",
            "AllRiskComponentsPersisted": components_available,
        }

    except HTTPException:
        raise
    except APIError:
        logger.exception("RiskScore synchronization failed")
        raise HTTPException(
            status_code=503,
            detail="Unable to synchronize risk scores",
        ) from None
    except ValueError as exc:
        raise HTTPException(
            status_code=422,
            detail=str(exc),
        ) from exc

@router.get("/automatic-assessment")
def automatic_assessment(client: AuthClient):
    student_id = get_student_id(client)
    return calculate_assessments(client, student_id)