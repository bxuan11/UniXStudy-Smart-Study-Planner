
import logging

from fastapi import HTTPException
from postgrest.exceptions import APIError
from supabase import Client

from app.routers.assessments.automatic_assessment import (
    calculate_assessments,
)
from app.routers.academic.academic import get_student_id

logger = logging.getLogger(__name__)


RISK_COMPONENT_COLUMNS = "UrgencyComponent,EffortComponent,WeightedRiskLevel,DecisionRule"


def risk_component_columns_available(client):
    # Older databases are supported, but missing columns are reported, never
    # misrepresented as complete. The optional additive S39 SQL enables them.
    try:
        client.table("RiskScore").select(RISK_COMPONENT_COLUMNS).limit(1).execute()
        return True
    except APIError as error:
        if str(getattr(error, "code", "")) in ("42703", "PGRST204"):
            return False
        raise


def risk_component_payload(risk):
    return {
        "UrgencyComponent": risk["UrgencyRisk"],
        "EffortComponent": risk["EffortRisk"],
        "WeightedRiskLevel": risk["WeightedRiskLevel"],
        "DecisionRule": risk["DecisionRule"],
    }


def sync_student_risk(client: Client) -> dict:
    """
    Recalculate and save risk for the authenticated student.

    Uses the existing Chapter 4 algorithms and RiskScore schema.
    Does not modify any confirmed timetable.
    """
    student_id = get_student_id(client)
    assessments = calculate_assessments(client, student_id)
    try:
        from app.services.academic_risk_alerts import sync_for_student
        sync_for_student(student_id, assessments)
    except Exception:
        logger.exception('Risk notification sync failed; existing score update preserved')


    ready = [
        item
        for item in assessments
        if item.get("AssessmentStatus") == "Ready"
    ]

    if not ready:
        return {
            "Saved": 0,
            "Skipped": len(assessments),
            "FailedStudentCourseIDs": [],
        }

    components_available = risk_component_columns_available(client)

    course_ids = [
        item["StudentCourseID"] for item in ready
    ]

    existing = (
        client.table("RiskScore")
        .select("RiskScoreID,StudentCourseID")
        .in_("StudentCourseID", course_ids)
        .order("CalculatedDate", desc=True)
        .execute()
    ).data or []

    latest = {}
    for row in existing:
        course_id = int(row["StudentCourseID"])
        if course_id not in latest:
            latest[course_id] = row

    from datetime import datetime, timezone

    saved = 0
    failed = []

    for item in ready:
        course_id = item["StudentCourseID"]
        risk = item["RiskBreakdown"]

        payload = {
            "StudentCourseID": course_id,
            "RiskScoreValue": item["RiskScoreValue"],
            "RiskLevel": item["RiskLevel"],
            "QuizComponent": risk["QuizRisk"],
            "MidtermComponent": risk["MidtermRisk"],
            "CalculatedDate": datetime.now(
                timezone.utc
            ).isoformat(),
        }

        if components_available:
            payload.update(risk_component_payload(risk))

        try:
            previous = latest.get(course_id)

            if previous:
                response = (
                    client.table("RiskScore")
                    .update(payload)
                    .eq(
                        "RiskScoreID",
                        previous["RiskScoreID"],
                    )
                    .eq("StudentCourseID", course_id)
                    .execute()
                )
            else:
                response = (
                    client.table("RiskScore")
                    .insert(payload)
                    .execute()
                )

            if response.data:
                saved += 1
            else:
                failed.append(course_id)

        except APIError:
            logger.exception(
                "Risk synchronization failed for %s",
                course_id,
            )
            failed.append(course_id)

    return {
        "Saved": saved,
        "Skipped": len(assessments) - len(ready),
        "FailedStudentCourseIDs": failed,
        "AllRiskComponentsPersisted": components_available and not failed,
    }


def sync_risk_safely(client: Client) -> dict:
    """
    Return synchronization status without masking
    an already successful score or exam update.
    """
    try:
        result = sync_student_risk(client)

        if result["FailedStudentCourseIDs"]:
            return {
                "RiskSynced": False,
                "RiskSync": result,
                "RiskSyncWarning": (
                    "Data saved, but some risk scores "
                    "could not be synchronized. "
                    "Check RiskScore RLS policies."
                ),
            }

        return {
            "RiskSynced": True,
            "RiskSync": result,
            **({"RiskSyncWarning": "Apply the S39 additive migration to store all four risk components."}
               if result.get("Saved", 0) and not result.get("AllRiskComponentsPersisted") else {}),
        }

    except (APIError, HTTPException, ValueError) as exc:
        logger.exception(
            "Risk synchronization unavailable: %s",
            exc,
        )
        return {
            "RiskSynced": False,
            "RiskSyncWarning": (
                "Data saved, but automatic risk "
                "synchronization is unavailable."
            ),
        }
