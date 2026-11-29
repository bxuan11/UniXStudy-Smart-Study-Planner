
from __future__ import annotations

from typing import Any
import math


def _valid_number(value: Any) -> float:
    number = float(value)
    if not math.isfinite(number):
        raise ValueError("A finite number is required.")
    return number


def calculate_goal_adjustments(
    assessments: list[dict[str, Any]],
    previous_cgpa: float,
    previous_credits: float,
    target_cgpa: float,
    predicted_grades: dict[int, float],
) -> dict[str, Any]:
    """
    Additional rule-based CGPA goal adjustment.

    Does NOT change:
    - GPA/CGPA original formula
    - Academic risk scoring
    - Base recommended study hours
    - Priority scoring
    - Supabase academic results

    All predicted grades are simulations.
    """

    previous_cgpa = _valid_number(previous_cgpa)
    previous_credits = _valid_number(previous_credits)
    target_cgpa = _valid_number(target_cgpa)

    if not 0 <= previous_cgpa <= 4:
        raise ValueError("Previous CGPA must be 0–4.")

    if not 0 <= target_cgpa <= 4:
        raise ValueError("Target CGPA must be 0–4.")

    if previous_credits < 0:
        raise ValueError("Previous credits cannot be negative.")

    assessment_map = {
        int(item["StudentCourseID"]): item
        for item in assessments
    }

    selected = []
    total_credits = 0.0
    predicted_points = 0.0

    for raw_id, raw_grade in predicted_grades.items():
        course_id = int(raw_id)

        if course_id not in assessment_map:
            raise ValueError(
                "A selected course is not enrolled."
            )

        grade = _valid_number(raw_grade)

        if not 0 <= grade <= 4:
            raise ValueError(
                "Predicted grade point must be 0–4."
            )

        assessment = assessment_map[course_id]

        credits = _valid_number(
            assessment.get("CreditHours")
        )

        if credits <= 0:
            raise ValueError(
                "Selected course has invalid credits."
            )

        selected.append({
            "StudentCourseID": course_id,
            "CourseName": assessment.get("CourseName"),
            "CreditHours": credits,
            "PredictedGradePoint": grade,
        })

        total_credits += credits
        predicted_points += credits * grade

    if total_credits <= 0:
        raise ValueError(
            "Select at least one enrolled course."
        )

    # Original weighted GPA/CGPA mathematics.
    projected_gpa = predicted_points / total_credits

    combined_credits = (
        previous_credits + total_credits
    )

    projected_cgpa = (
        previous_cgpa * previous_credits
        + predicted_points
    ) / combined_credits

    required_gpa = (
        target_cgpa * combined_credits
        - previous_cgpa * previous_credits
    ) / total_credits

    maximum_cgpa = (
        previous_cgpa * previous_credits
        + 4.0 * total_credits
    ) / combined_credits

    achievable = required_gpa <= 4.0

    # Never imply extra studying guarantees an
    # impossible CGPA target.
    if not achievable:
        return {
            "TargetCGPA": target_cgpa,
            "RequiredGPA": round(required_gpa, 3),
            "ProjectedGPA": round(projected_gpa, 3),
            "ProjectedCGPA": round(projected_cgpa, 3),
            "MaximumCGPA": round(maximum_cgpa, 3),
            "TargetAchievable": False,
            "CourseAdjustments": [],
            "Message": (
                "The target cannot be reached within "
                "the selected courses. Revise the goal "
                "or plan across future semesters."
            ),
        }


    # UX_CGPA_GOAL_PERFORMANCE_V2
    # Additional study time based on academic goal,
    # predicted GPA, actual performance and risk.
    # Original GPA, CGPA and risk formulas are unchanged.

    required_level = max(0.0, min(4.0, required_gpa))

    overall_gap = max(
        0.0,
        required_level - projected_gpa,
    )

    risk_multipliers = {
        "Low": 1.0,
        "Medium": 1.2,
        "High": 1.5,
    }

    adjustments = []

    for course in selected:

        course_id = course["StudentCourseID"]
        assessment = assessment_map[course_id]

        base_hours = 0.0
        actual_average = None
        performance_gap = 0.0
        extra = 0.0
        raw_extra = 0.0

        risk = assessment.get("RiskLevel")

        multiplier = risk_multipliers.get(risk, 1.0)

        grade_gap = max(
            0.0,
            required_level - course["PredictedGradePoint"],
        )

        ready = (
            assessment.get("AssessmentStatus") == "Ready"
            and assessment.get("RecommendedHours") is not None
            and assessment.get("LatestScoreAverage") is not None
            and risk in risk_multipliers
        )

        if ready:

            base_hours = _valid_number(
                assessment["RecommendedHours"]
            )

            actual_average = _valid_number(
                assessment["LatestScoreAverage"]
            )

            ready = (
                base_hours >= 0
                and 0 <= actual_average <= 100
            )

        if ready:

            performance_gap = max(
                0.0,
                required_level / 4.0
                - actual_average / 100.0,
            )

            raw_extra = (
                base_hours
                * (
                    0.5 * overall_gap / 4.0
                    + 0.5 * performance_gap
                )
                * multiplier
            )

            # Maximum three additional hours per course.
            extra = round(
                min(3.0, max(0.0, raw_extra)),
                2,
            )

            reason = (
                f"Required semester GPA: {required_level:.2f}\n"
                f"Projected semester GPA: {projected_gpa:.2f}\n"
                f"Actual assessment average: {actual_average:.2f}%\n"
                f"GPA gap: {overall_gap:.3f}\n"
                f"Performance gap: {performance_gap:.3f}\n"
                f"Risk multiplier: {multiplier:.2f}\n\n"
                "Goal adjustment formula:\n"
                f"min(3, {base_hours:.2f} x "
                f"(0.5 x {overall_gap:.3f}/4 + "
                f"0.5 x {performance_gap:.3f}) x "
                f"{multiplier:.2f})\n"
                f"= {extra:.2f} hours per week.\n\n"
                + (
                    "Additional revision is recommended "
                    "to support your CGPA goal."
                    if extra > 0
                    else
                    "No additional goal-based revision "
                    "time is required by this rule."
                )
            )

        else:

            reason = (
                "Complete the required academic information "
                "before calculating goal-based study time."
            )

        adjustments.append({
            **course,
            "GoalAdditionalHours": extra,
            "GradeGap": round(grade_gap, 3),
            "GoalBreakdown": {
                "BaseHours": base_hours,
                "RequiredGPA": required_level,
                "ProjectedGPA": projected_gpa,
                "ActualAssessmentAverage": actual_average,
                "GPAGap": overall_gap,
                "PerformanceGap": performance_gap,
                "RiskMultiplier": multiplier,
                "RawExtraHours": raw_extra,
                "MaximumExtraHours": 3.0,
                "AdditionalHours": extra,
                "AcademicDataReady": ready,
            },
            "Reason": reason,
        })

    import re


    # UX_GOAL_WORKLOAD_CAP_V3
    # Preserve the existing goal-demand calculation.
    # Maximum 90 minutes per course and 180 minutes
    # across all selected courses per week.

    max_course_minutes = 90
    max_week_minutes = 180

    capped_minutes = []

    for item in adjustments:

        breakdown = item.get("GoalBreakdown") or {}

        raw_hours = max(
            0.0,
            float(breakdown.get(
                "RawExtraHours",
                item.get("GoalAdditionalHours", 0)
            ))
        )

        capped_minutes.append(
            min(
                max_course_minutes,
                round(raw_hours * 60)
            )
        )

    total_demand = sum(capped_minutes)

    scale = (
        min(1.0, max_week_minutes / total_demand)
        if total_demand > 0
        else 1.0
    )

    scaled = [
        minutes * scale
        for minutes in capped_minutes
    ]

    allocated = [
        int(value)
        for value in scaled
    ]

    remaining = (
        min(max_week_minutes, total_demand)
        - sum(allocated)
    )

    order = sorted(
        range(len(scaled)),
        key=lambda i: (
            -(scaled[i] - allocated[i]),
            i
        )
    )

    for i in order[:remaining]:
        allocated[i] += 1

    for i, item in enumerate(adjustments):

        extra_minutes = allocated[i]

        extra_hours = round(
            extra_minutes / 60.0,
            2
        )

        item["GoalAdditionalHours"] = extra_hours

        breakdown = item.get("GoalBreakdown") or {}

        breakdown.update({
            "MaximumExtraHours": 1.5,
            "MaximumWeeklyGoalHours": 3.0,
            "CourseCappedMinutes": capped_minutes[i],
            "WeeklyDemandMinutes": total_demand,
            "WorkloadScalingFactor": scale,
            "AllocatedMinutes": extra_minutes,
            "AdditionalHours": extra_hours,
        })

        item["GoalBreakdown"] = breakdown

        previous_reason = item.get("Reason", "")

        # Replace the previous formula result text
        # so the displayed calculation is consistent.

        previous_reason = re.sub(
            r"min\(3,",
            "min(1.5,",
            previous_reason
        )

        previous_reason = re.sub(
            r"= [0-9.]+ hours per week\.",
            (
                f"Course limit: "
                f"{capped_minutes[i]} min.\n"
                f"Weekly workload factor: "
                f"{scale:.3f}.\n"
                f"Final goal adjustment: "
                f"{extra_minutes} min per week."
            ),
            previous_reason
        )

        item["Reason"] = previous_reason


    return {
        "TargetCGPA": target_cgpa,
        "RequiredGPA": round(required_gpa, 3),
        "ProjectedGPA": round(projected_gpa, 3),
        "ProjectedCGPA": round(projected_cgpa, 3),
        "MaximumCGPA": round(maximum_cgpa, 3),
        "TargetAchievable": True,
        "CourseAdjustments": adjustments,
        "Message": (
            "CGPA goal adjustments calculated "
            "from selected course simulations."
        ),
    }


def apply_goal_adjustments(
    recommendations: list[dict[str, Any]],
    goal_result: dict[str, Any],
) -> list[dict[str, Any]]:
    """
    Merge goal adjustments into existing recommendations,
    preserving original portfolio outputs.
    """

    adjustments = {
        int(item["StudentCourseID"]): item
        for item in goal_result.get(
            "CourseAdjustments", []
        )
    }

    updated = []

    for original in recommendations:
        item = dict(original)

        if item.get("Status") != "Ready":
            updated.append(item)
            continue

        course_id = int(item["StudentCourseID"])
        goal = adjustments.get(course_id)

        if goal is None:
            updated.append(item)
            continue

        base = float(
            item.get("RecommendedHours") or 0
        )

        recovery = float(
            item.get("AdditionalRecoveryHours") or 0
        )

        goal_extra = float(
            goal["GoalAdditionalHours"]
        )

        # Preserve the original base calculation.
        item["RecommendedHours"] = base

        item["GoalAdditionalHours"] = goal_extra
        item["GoalBreakdown"] = goal.get("GoalBreakdown")

        item["SuggestedStudyHours"] = round(
            base + recovery + goal_extra, 2
        )

        item["TargetCGPA"] = goal_result["TargetCGPA"]

        item["RequiredGPA"] = goal_result["RequiredGPA"]

        if goal_extra > 0:
            reasons = list(item.get("Reasons") or [])
            rules = list(
                item.get("TriggeredRules") or []
            )

            reasons.append(goal["Reason"])
            rules.append("CGPA_TARGET_GRADE_GAP")

            item["Reasons"] = reasons
            item["TriggeredRules"] = rules

        updated.append(item)

    return updated
