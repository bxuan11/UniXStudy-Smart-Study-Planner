
from __future__ import annotations

from datetime import datetime
from typing import Any
import math


# UniXStudy Rule-Based Intelligent Recommendation Engine
#
# Original Portfolio calculations remain in planner_algorithms.py.
# This module explains results and applies additional
# performance, workload and behaviour rules.
#
# No database writes are performed.


def _number(value: Any, default: float = 0.0) -> float:
    try:
        result = float(value)
        return result if math.isfinite(result) else default
    except (TypeError, ValueError):
        return default


def _field(data: dict, *names: str) -> Any:
    for name in names:
        if data.get(name) is not None:
            return data[name]
    return None


def _duration_minutes(session: dict) -> int:
    try:
        start = str(_field(session, "StartTime", "start_time"))
        end = str(_field(session, "EndTime", "end_time"))

        start_minutes = (
            int(start[:2]) * 60 + int(start[3:5])
        )
        end_minutes = (
            int(end[:2]) * 60 + int(end[3:5])
        )

        return max(0, end_minutes - start_minutes)
    except (ValueError, TypeError):
        return 0


def _session_statistics(
    sessions: list[dict[str, Any]],
) -> dict[int, dict[str, float]]:
    # UX_RECOVERY_ACCOUNTING_V1
    # Only the unresolved leaf of a replacement chain is a missed debt.
    # All links, including future replacements, must be supplied by the caller.
    replaced = {
        str(parent) for row in sessions
        if (parent := _field(row, "RescheduledFromID", "rescheduled_from_id")) is not None
    }
    statistics = {}
    seen = set()
    for session in sessions:
        raw_id = _field(session, "StudentCourseID", "student_course_id")
        try:
            course_id = int(raw_id)
        except (ValueError, TypeError):
            continue
        sid = _field(session, "SessionID", "session_id")
        if sid is not None:
            if str(sid) in seen:
                continue
            seen.add(str(sid))
        stats = statistics.setdefault(course_id, {
            "missed_count": 0, "missed_minutes": 0,
            "completed_minutes": 0, "planned_minutes": 0,
            "unknown_progress_count": 0,
        })
        status = str(_field(session, "Status", "status") or "").lower()
        duration = _duration_minutes(session)
        if status == "missed":
            if sid is not None and str(sid) in replaced:
                continue
            studied = _field(session, "StudiedSeconds", "studied_seconds")
            if studied is None:
                # Legacy callers without session IDs/progress fields supplied
                # duration-only synthetic records. Keep their original contract.
                if sid is None and not any(k in session for k in ("StudiedSeconds", "studied_seconds")):
                    studied = 0
                else:
                    stats["unknown_progress_count"] += 1
                    continue
            try:
                seconds = float(studied)
                if not math.isfinite(seconds) or seconds < 0:
                    raise ValueError("Invalid progress")
            except (ValueError, TypeError):
                stats["unknown_progress_count"] += 1
                continue
            remaining = max(0, duration * 60 - seconds)
            if remaining > 0:
                stats["missed_count"] += 1
                stats["missed_minutes"] += remaining / 60
        elif session.get("_RecommendationCountWeekly", True):
            if status == "completed":
                stats["completed_minutes"] += duration
            elif status in ("planned", "rescheduled"):
                stats["planned_minutes"] += duration
    return statistics


def generate_study_recommendations(
    assessments: list[dict[str, Any]],
    sessions: list[dict[str, Any]] | None = None,
    weekly_available_hours: float | None = None,
) -> list[dict[str, Any]]:
    """
    Generate explainable study recommendations.

    assessments:
        Existing automatic academic assessment output.

    sessions:
        Student-owned session records in the relevant
        planning period, preferably the same study week.

    weekly_available_hours:
        Actual available hours for that week, if known.

    All recommended extra hours are suggestions only.
    They are not automatically inserted into Supabase.
    """

    behaviour_available = sessions is not None

    stats_by_course = _session_statistics(sessions or [])

    recommendations = []

    for item in assessments:
        course_id = _field(
            item, "StudentCourseID", "student_course_id"
        )

        course_name = _field(
            item, "CourseName", "course_name"
        ) or f"Course {course_id}"

        status = str(
            _field(
                item, "AssessmentStatus", "assessment_status"
            ) or ""
        ).lower()

        if status not in ("ready", "completed", "success"):
            recommendations.append({
                "StudentCourseID": course_id,
                "CourseName": course_name,
                "Status": "Insufficient Data",
                "PriorityLabel": "Assessment Required",
                "FocusAction": (
                    "Complete the missing academic information "
                    "before generating a study recommendation."
                ),
                "MissingData": (
                    _field(item, "MissingData", "missing_data")
                    or []
                ),
                "Reasons": [],
                "Actions": [],
                "TriggeredRules": ["INSUFFICIENT_DATA"],
                "BehaviourDataAvailable": behaviour_available,
            })
            continue

        risk = str(
            _field(item, "RiskLevel", "risk_level")
            or ""
        )

        if risk not in ("Low", "Medium", "High"):
            raise ValueError("Invalid academic risk level.")

        risk_score = _number(
            _field(item, "RiskScoreValue", "risk_score_value")
        )

        priority = _number(
            _field(item, "PriorityScore", "priority_score")
        )

        base_hours = _number(
            _field(
                item, "RecommendedHours", "recommended_hours"
            )
        )

        if base_hours < 0:
            raise ValueError("Invalid recommended study hours.")

        days_raw = _field(
            item, "DaysToExam", "days_to_exam"
        )

        days_to_exam = (
            int(days_raw)
            if days_raw is not None
            else None
        )

        stats = stats_by_course.get(
            int(course_id),
            {
                "missed_count": 0,
                "missed_minutes": 0,
                "completed_minutes": 0,
                "planned_minutes": 0,
            },
        )

        missed_count = int(stats["missed_count"])
        missed_hours = stats["missed_minutes"] / 60
        planned_hours = stats["planned_minutes"] / 60
        completed_hours = stats["completed_minutes"] / 60

        reasons = []
        actions = []
        rules = []

        # Rule A: Academic performance
        if risk == "High":
            reasons.append(
                "Academic assessment indicates high risk."
            )
            actions.append(
                "Review weak topics and prioritise revision."
            )
            rules.append("HIGH_ACADEMIC_RISK")

        elif risk == "Medium":
            reasons.append(
                "Academic assessment indicates moderate risk."
            )
            actions.append(
                "Maintain regular revision and monitor progress."
            )
            rules.append("MEDIUM_ACADEMIC_RISK")

        else:
            reasons.append(
                "Academic assessment indicates low risk."
            )
            actions.append(
                "Maintain consistent learning progress."
            )
            rules.append("LOW_ACADEMIC_RISK")

        # Optional raw score explanations.
        # Only use scores if already included in
        # the existing assessment response.
        quiz = _field(
            item, "QuizAverage", "quiz_average"
        )
        midterm = _field(
            item, "MidtermScore", "midterm_score"
        )

        if quiz is not None and _number(quiz, 101) < 60:
            reasons.append(
                "The quiz average is below 60%."
            )
            actions.append(
                "Revise the topics assessed in quizzes."
            )
            rules.append("LOW_QUIZ_PERFORMANCE")

        if (
            midterm is not None
            and _number(midterm, 101) < 60
        ):
            reasons.append(
                "The midterm score is below 60%."
            )
            actions.append(
                "Review midterm mistakes and difficult topics."
            )
            rules.append("LOW_MIDTERM_PERFORMANCE")

        # Rule B: Examination urgency
        if days_to_exam is not None:
            if days_to_exam < 0:
                reasons.append(
                    "The examination date has passed."
                )
                actions.append(
                    "Update the examination date."
                )
                rules.append("EXAM_PASSED")

            elif days_to_exam <= 7:
                reasons.append(
                    f"The examination is in {days_to_exam} day(s)."
                )
                actions.append(
                    "Prioritise examination preparation."
                )
                rules.append("EXAM_VERY_SOON")

            elif days_to_exam <= 14:
                reasons.append(
                    f"The examination is in {days_to_exam} days."
                )
                actions.append(
                    "Increase revision frequency."
                )
                rules.append("EXAM_APPROACHING")

        # Rule C: Behaviour-aware recommendation
        # Additional recommendation, NOT a modification
        # to the Portfolio base-hour formula.
        extra_hours = 0.0

        if behaviour_available and missed_count > 0 and (days_to_exam is None or days_to_exam > 0):
            reasons.append(
                f"{missed_count} study session(s) were missed "
                "during the selected planning period."
            )

            # Suggested recovery time:
            # 50% of missed hours, capped at 3 hours/week.
            extra_hours = min(3.0, missed_hours * 0.5)

            if missed_count >= 3:
                actions.append(
                    "Repeated missed sessions detected. "
                    "Review your availability and use "
                    "automatic rescheduling."
                )
                rules.append("REPEATED_MISSED_SESSIONS")
            else:
                actions.append(
                    "Reschedule missed study sessions "
                    "before the examination."
                )
                rules.append("MISSED_SESSION_RECOVERY")

        suggested_hours = round(
            base_hours + extra_hours, 2
        )

        # Rule D: Planned workload
        if behaviour_available:
            if planned_hours < suggested_hours:
                actions.append(
                    "Check whether enough study time "
                    "has been scheduled for this course."
                )
                rules.append("STUDY_TIME_GAP")

        if priority >= 80:
            priority_label = "High Priority"
        elif priority >= 50:
            priority_label = "Medium Priority"
        else:
            priority_label = "Low Priority"

        # The priority score remains unchanged.
        if days_to_exam is not None and days_to_exam < 0:
            focus_action = (
                "Update your examination date before planning."
            )
        elif behaviour_available and missed_count >= 3:
            focus_action = (
                f"You missed {missed_count} sessions. "
                f"Review your availability and consider "
                f"{suggested_hours:.1f} hours of study "
                "this week, subject to available time."
            )
        elif risk == "High":
            focus_action = (
                "Prioritise weaker topics and follow "
                "your recommended study schedule."
            )
        elif (
            days_to_exam is not None
            and days_to_exam <= 7
        ):
            focus_action = (
                "Prepare for the upcoming examination "
                "and revise important topics."
            )
        else:
            focus_action = (
                "Continue planned revision and monitor "
                "your academic progress."
            )

        recommendations.append({
            "StudentCourseID": course_id,
            "CourseName": course_name,
            "Status": "Ready",
            "RiskLevel": risk,
            "RiskScoreValue": risk_score,
            "RiskBreakdown": item.get("RiskBreakdown"),
            "RecommendationBreakdown": item.get("RecommendationBreakdown"),
            "CreditHours": item.get("CreditHours"),
            "LatestScoreAverage": item.get("LatestScoreAverage"),
            "QuizAverage": item.get("QuizAverage"),
            "MidtermAverage": item.get("MidtermAverage"),
            "StudyHoursLogged": item.get("StudyHoursLogged"),
            "ExamDate": item.get("ExamDate"),
            "EstimatedRiskInputs": item.get("EstimatedRiskInputs", []),
            "PriorityScore": priority,
            "PriorityLabel": priority_label,
            "RecommendedHours": base_hours,
            "SuggestedStudyHours": suggested_hours,
            "AdditionalRecoveryHours": round(
                extra_hours, 2
            ),
            "MissedSessionCount": missed_count,
            "MissedHours": round(missed_hours, 2),
            "UnknownRecoveryProgressCount": stats.get("unknown_progress_count", 0),
            "PlannedHours": round(planned_hours, 2),
            "CompletedHours": round(completed_hours, 2),
            "BehaviourDataAvailable": behaviour_available,
            "DaysToExam": days_to_exam,
            "FocusAction": focus_action,
            "Reasons": reasons,
            "Actions": actions,
            "TriggeredRules": rules,
        })

    # Shared recommendation budget across all courses. Keep the original
    # 50% recovery suggestion; this is not the outstanding debt itself.
    remaining_budget = 300  # hundredths of an hour (3 hours)
    ready_rows = sorted(
        (row for row in recommendations if row["Status"] == "Ready"),
        key=lambda row: (
            {"High": 3, "Medium": 2, "Low": 1}.get(row.get("RiskLevel"), 0),
            row.get("PriorityScore", 0),
            -(row.get("DaysToExam") if row.get("DaysToExam") is not None else 99999),
            -int(row["StudentCourseID"]),
        ), reverse=True,
    )
    for row in ready_rows:
        demand = int(round(row.get("AdditionalRecoveryHours", 0) * 100))
        given = min(demand, remaining_budget)
        remaining_budget -= given
        row["AdditionalRecoveryHours"] = given / 100
        row["SuggestedStudyHours"] = round(row["RecommendedHours"] + given / 100, 2)
        row["RecoveryRecommendationDeferredHours"] = (demand - given) / 100
        if given < demand:
            row["Reasons"].append("Weekly recovery recommendation limit reached. Outstanding missed time is retained.")
            row["TriggeredRules"].append("RECOVERY_WEEKLY_LIMIT")
        if row.get("MissedSessionCount", 0) >= 3:
            row["FocusAction"] = (
                "Review your availability and use automatic rescheduling. "
                "Outstanding missed time is retained."
            )

    # Workload capacity check
    if weekly_available_hours is not None:
        capacity = max(
            0.0, _number(weekly_available_hours)
        )

        total_suggested = sum(
            item.get("SuggestedStudyHours", 0)
            for item in recommendations
            if item["Status"] == "Ready"
        )

        if total_suggested > capacity:
            for item in recommendations:
                if item["Status"] != "Ready":
                    continue

                item["WorkloadWarning"] = (
                    "Suggested study hours exceed total "
                    "weekly availability. Adjust your "
                    "availability or review the study plan."
                )
                item["TriggeredRules"].append(
                    "INSUFFICIENT_WEEKLY_AVAILABILITY"
                )

    recommendations.sort(
        key=lambda item: (
            item["Status"] == "Ready",
            item.get("PriorityScore", 0),
        ),
        reverse=True,
    )

    return recommendations
