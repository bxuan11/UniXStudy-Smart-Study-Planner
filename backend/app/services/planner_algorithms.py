
from __future__ import annotations

from datetime import datetime, timedelta, date
from typing import Any
import math


# ============================================================
# UniXStudy - Core Planning Algorithms
# Project I Portfolio Chapter 4, Section 4.7
# ============================================================


def clamp(value: float, minimum: float, maximum: float) -> float:
    return max(minimum, min(maximum, value))


def urgency_value(days_to_exam: int, total_days: int) -> float:
    if not math.isfinite(total_days) or not math.isfinite(days_to_exam) or total_days <= 0:
        raise ValueError(
            "Total planning days must be greater than zero."
        )

    return clamp(
        1 - days_to_exam / total_days,
        0,
        1,
    )


# ============================================================
# 4.7.1 Weighted Academic Risk Scoring
# ============================================================

def calculate_risk(
    quiz_average: float,
    midterm_score: float,
    days_to_exam: int,
    total_days: int,
    study_hours_logged: float,
    recommended_hours: float,
) -> dict[str, Any]:

    for score in (quiz_average, midterm_score):
        if not 0 <= score <= 100:
            raise ValueError(
                "Assessment scores must be between 0 and 100."
            )

    if (not math.isfinite(study_hours_logged) or not math.isfinite(recommended_hours)
            or study_hours_logged < 0 or recommended_hours <= 0):
        raise ValueError("Study hours must be valid.")

    quiz_risk = (100 - quiz_average) * 0.30
    midterm_risk = (100 - midterm_score) * 0.35

    urgency_risk = (
        urgency_value(days_to_exam, total_days)
        * 100
        * 0.20
    )

    effort_risk = (
        1 - min(study_hours_logged / recommended_hours, 1)
    ) * 100 * 0.15

    risk_score = clamp(
        quiz_risk + midterm_risk + urgency_risk + effort_risk,
        0,
        100,
    )

    # Classify the same two-decimal value returned to the user.
    risk_score = round(risk_score, 2)
    if risk_score < 40:
        risk_level = "Low"
    elif risk_score < 70:
        risk_level = "Medium"
    else:
        risk_level = "High"

    return {
        "RiskScoreValue": round(risk_score, 2),
        "RiskLevel": risk_level,
        "QuizRisk": round(quiz_risk, 2),
        "MidtermRisk": round(midterm_risk, 2),
        "UrgencyRisk": round(urgency_risk, 2),
        "EffortRisk": round(effort_risk, 2),
    }


# ============================================================
# 4.7.2 Study-Hour Recommendation
# ============================================================

def recommend_study_hours(
    credit_hours: float,
    latest_score_average: float,
    days_to_exam: int,
) -> float:

    if not math.isfinite(credit_hours) or credit_hours <= 0:
        raise ValueError(
            "Credit hours must be greater than zero."
        )

    if not 0 <= latest_score_average <= 100:
        raise ValueError(
            "Score average must be between 0 and 100."
        )

    base_hours = credit_hours * 1.5

    if latest_score_average < 60:
        performance_multiplier = 1.4
    elif latest_score_average < 80:
        performance_multiplier = 1.2
    else:
        performance_multiplier = 1.0

    if days_to_exam <= 7:
        urgency_multiplier = 1.5
    elif days_to_exam <= 14:
        urgency_multiplier = 1.3
    elif days_to_exam <= 30:
        urgency_multiplier = 1.1
    else:
        urgency_multiplier = 1.0

    recommended = (
        base_hours
        * performance_multiplier
        * urgency_multiplier
    )

    # Decimal ROUND_HALF_UP matches Chapter 4.7.2 rounding.
    from decimal import Decimal, ROUND_HALF_UP

    precise = (
        Decimal(str(credit_hours))
        * Decimal("1.5")
        * Decimal(str(performance_multiplier))
        * Decimal(str(urgency_multiplier))
    )

    return float(
        precise.quantize(
            Decimal("0.1"),
            rounding=ROUND_HALF_UP,
        )
    )


# ============================================================
# 4.7.3 Rescheduling Priority
# Also used by 4.7.5 Timetable Generation
# ============================================================

def calculate_priority(
    risk_level: str,
    days_to_exam: int,
    total_days: int,
) -> float:

    risk_values = {
        "Low": 1,
        "Medium": 2,
        "High": 3,
    }

    if risk_level not in risk_values:
        raise ValueError(
            "Risk level must be Low, Medium or High."
        )

    risk_value = risk_values[risk_level]
    urgency = urgency_value(days_to_exam, total_days)

    priority = (
        0.60 * risk_value / 3
        + 0.40 * urgency
    ) * 100

    return round(priority, 2)


# ============================================================
# 4.7.4 GPA / CGPA
# ============================================================

def calculate_gpa(
    courses: list[dict[str, float]],
) -> float:

    total_weighted_points = 0.0
    total_credits = 0.0

    for course in courses:
        grade_point = float(course["grade_point"])
        credit_hours = float(course["credit_hours"])

        if not 0 <= grade_point <= 4:
            raise ValueError(
                "Grade point must be between 0 and 4."
            )

        if not math.isfinite(credit_hours) or credit_hours <= 0:
            raise ValueError(
                "Credit hours must be greater than zero."
            )

        total_weighted_points += grade_point * credit_hours
        total_credits += credit_hours

    if total_credits == 0:
        raise ValueError("No completed courses available.")

    return round(total_weighted_points / total_credits, 2)


def calculate_target_grade(
    completed_assessments: list[dict[str, float]],
    target_percentage: float,
) -> dict[str, Any]:

    if not 0 <= target_percentage <= 100:
        raise ValueError(
            "Target percentage must be between 0 and 100."
        )

    completed_weight = 0.0
    current_weighted_score = 0.0

    for assessment in completed_assessments:
        score = float(assessment["score"])
        weight = float(assessment["weight"])

        if not 0 <= score <= 100:
            raise ValueError(
                "Assessment score must be 0 to 100."
            )

        if not 0 <= weight <= 1:
            raise ValueError(
                "Assessment weight must be 0 to 1."
            )

        completed_weight += weight
        current_weighted_score += score * weight

    if completed_weight > 1 + 1e-9:
        raise ValueError(
            "Total assessment weight exceeds 100%."
        )

    remaining_weight = max(0.0, 1 - completed_weight)
    required_points = target_percentage - current_weighted_score

    if remaining_weight == 0:
        return {
            "CompletedWeight": round(completed_weight, 4),
            "CurrentWeightedScore": round(
                current_weighted_score, 2
            ),
            "RemainingWeight": 0,
            "MinRequiredScore": None,
            "IsAchievable": (
                current_weighted_score >= target_percentage
            ),
        }

    minimum_required = required_points / remaining_weight

    return {
        "CompletedWeight": round(completed_weight, 4),
        "CurrentWeightedScore": round(
            current_weighted_score, 2
        ),
        "RemainingWeight": round(remaining_weight, 4),
        "MinRequiredScore": round(
            max(0, minimum_required), 2
        ),
        "IsAchievable": minimum_required <= 100,
    }


# ============================================================
# 4.7.5 Automatic Timetable Allocation
#
# Portfolio requirements:
# - Calculate risk-based subject priority.
# - Allocate recommended study hours.
# - Use available free slots.
# - Avoid overlapping sessions.
#
# Implementation refinement:
# - Distribute study sessions across available days.
# - Limit individual sessions to 120 minutes.
#
# PREVIEW ONLY: No database writes.
# ============================================================



def initial_study_plan(item):
    """Provisional planning only: missing inputs are not academic risk scores."""
    from decimal import Decimal, ROUND_HALF_UP
    if item.get("AssessmentStatus") == "Ready":
        return None
    try:
        credits = float(item.get("CreditHours"))
    except (TypeError, ValueError):
        return None
    if not math.isfinite(credits) or credits <= 0:
        return None
    days = item.get("DaysToExam")
    if days is not None and days <= 0:
        return None  # Existing policy: do not plan for a past or same-day exam.
    score = item.get("LatestScoreAverage")
    performance = 1.0 if score is None else (1.4 if score < 60 else 1.2 if score < 80 else 1.0)
    urgency = (1.0 if days is None else 1.5 if days <= 7 else
               1.3 if days <= 14 else 1.1 if days <= 30 else 1.0)
    hours = float((Decimal(str(credits))*Decimal('1.5')*Decimal(str(performance))*
                   Decimal(str(urgency))).quantize(Decimal('0.1'), rounding=ROUND_HALF_UP))
    # Separate scheduling priority, never classify an unassessed course as Low/Medium/High.
    priority = 10.0 if days is None else round(10 + 20 * urgency_value(days, 30), 2)
    return {"PlanningMode": "Initial", "PlanningHours": hours,
            "PlanningPriority": priority, "PlanningStatus": "Risk Pending"}


def generate_timetable_preview(
    subjects: list[dict[str, Any]],
    free_slots: list[dict[str, str]],
    *,
    preferred_duration_minutes: int = 120,
    break_minutes: int = 0,
    weekly_capacity_hours: float | None = None,
    existing_sessions: list[dict] | None = None,
    account_for_existing_hours: bool = False,
) -> dict[str, Any]:
    """Risk-prioritised preview. Flexible duration, strict availability and rest."""
    if preferred_duration_minutes not in (30, 60, 90, 120):
        raise ValueError("Session duration must be 30, 60, 90 or 120 minutes.")
    if break_minutes not in (0, 15, 30):
        raise ValueError("Break must be 0, 15 or 30 minutes.")
    if weekly_capacity_hours is not None and (
        not math.isfinite(weekly_capacity_hours) or weekly_capacity_hours <= 0
    ):
        raise ValueError("Invalid weekly study capacity.")

    def week_of(day):
        return day - timedelta(days=day.weekday())

    ranked = []
    for item in subjects:
        hours = float(item["RecommendedHours"])
        if not math.isfinite(hours) or hours < 0:
            raise ValueError("Invalid recommended study hours.")
        if item.get("PlanningMode") == "Initial":
            priority = float(item["PlanningPriority"])
            if not math.isfinite(priority) or not 0 <= priority <= 30:
                raise ValueError("Invalid initial planning priority.")
        else:
            priority = calculate_priority(
                risk_level=item["RiskLevel"],
                days_to_exam=int(item["DaysToExam"]),
                total_days=int(item["TotalDays"]),
            )
        ranked.append({**item, "PriorityScore": priority,
                       "RemainingMinutes": round(hours * 60)})
    ranked.sort(key=lambda row: row["PriorityScore"], reverse=True)

    windows = []
    for item in free_slots:
        start = datetime.fromisoformat(item["start"])
        end = datetime.fromisoformat(item["end"])
        if end <= start or start.date() != end.date():
            raise ValueError("Invalid study availability slot.")
        windows.append((start, end))
    windows.sort(key=lambda pair: pair[0])
    for i in range(1, len(windows)):
        if windows[i][0] < windows[i-1][1]:
            raise ValueError("Available time slots overlap.")

    # Only occupied saved sessions constrain capacity; missed history does not.
    # Clip availability by the existing session and its required break.
    used = {}
    used_by_course = {}
    busy = {}
    rest = timedelta(minutes=break_minutes)
    for row in existing_sessions or []:
        status = row.get("Status")
        if status not in ("Planned", "Rescheduled", "Completed") and not (account_for_existing_hours and status == "Missed" and row.get("StudiedSeconds") is not None):
            continue
        day = date.fromisoformat(str(row["ScheduledDate"])[:10])
        start = datetime.fromisoformat(f"{day}T{row['StartTime']}")
        end = datetime.fromisoformat(f"{day}T{row['EndTime']}")
        if end <= start:
            continue
        week = week_of(day)
        minutes = int((end-start).total_seconds()//60)
        if account_for_existing_hours and status in ("Missed", "Completed") and row.get("StudiedSeconds") is not None:
            seconds = float(row["StudiedSeconds"])
            if not math.isfinite(seconds):
                raise ValueError("Invalid stored study progress")
            minutes = min(minutes, math.ceil(max(0, seconds) / 60))
        used[week] = used.get(week, 0) + minutes
        course_id = row.get("StudentCourseID")
        if course_id is not None:
            key = (week, int(course_id))
            used_by_course[key] = used_by_course.get(key, 0) + minutes
        if status != "Missed":
            busy.setdefault(day, []).append((start-rest,end+rest))

    if account_for_existing_hours and windows:
        selected_weeks = {week_of(start.date()) for start, _ in windows}
        if len(selected_weeks) != 1:
            raise ValueError("Generate a weekly study plan for one week at a time.")
        selected_week = next(iter(selected_weeks))
        for row in ranked:
            already = used_by_course.get((selected_week, int(row["StudentCourseID"])), 0)
            row["RemainingMinutes"] = max(0, row["RemainingMinutes"] - already)

    by_day = {}
    for start, end in windows:
        pieces = [(start,end)]
        for left,right in busy.get(start.date(), []):
            next_pieces = []
            for x,y in pieces:
                if y <= left or x >= right:
                    next_pieces.append((x,y))
                else:
                    if x < left: next_pieces.append((x,min(y,left)))
                    if y > right: next_pieces.append((max(x,right),y))
            pieces = next_pieces
        by_day.setdefault(start.date(), []).extend([x,y] for x,y in pieces if y>x)
    days = sorted(by_day)
    for day in days: by_day[day].sort(key=lambda pair: pair[0])
    sessions = []
    next_day = {i:0 for i in range(len(ranked))}
    capacity_limit = (int(weekly_capacity_hours*60) if weekly_capacity_hours is not None else 10**9)

    def choose_duration(available, remaining, capacity):
        # Choose a preferred length when it achieves the same utilisation.
        # Otherwise extend up to 120 min or use a shorter valid block.
        choices = [n for n in (30,60,90,120) if n <= min(available,remaining,capacity)]
        if not choices: return 0
        # Tiny dynamic program for a single window. No forced excess over
        # recommendations, availability or study limit.
        budget = min(remaining, capacity)
        memo = {}
        def fill(window, minutes):
            key=(window,minutes)
            if key in memo: return memo[key]
            vals=[n+fill(window-n-break_minutes,minutes-n)
                  for n in (30,60,90,120) if n<=window and n<=minutes]
            memo[key]=max(vals,default=0)
            return memo[key]
        return max(choices,key=lambda n:(n+fill(available-n-break_minutes,budget-n),
                                         -abs(n-preferred_duration_minutes),n))

    while True:
        made_progress = False
        for i,subject in enumerate(ranked):
            remaining=subject["RemainingMinutes"]
            if remaining<30 or not days: continue
            exam = date.fromisoformat(str(subject["ExamDate"])[:10]) if subject.get("ExamDate") else None
            scheduled=False
            for offset in range(len(days)):
                di=(next_day[i]+offset)%len(days)
                day=days[di]
                if exam is not None and day>=exam: continue
                week=week_of(day)
                capacity=capacity_limit-used.get(week,0)
                if capacity<30: continue
                for window in by_day[day]:
                    start,end=window
                    available=int((end-start).total_seconds()//60)
                    duration=choose_duration(available,remaining,capacity)
                    if not duration: continue
                    finish=start+timedelta(minutes=duration)
                    sessions.append({
                        "StudentCourseID":subject["StudentCourseID"],
                        "ScheduledDate":day.isoformat(),
                        "StartTime":start.strftime("%H:%M"),
                        "EndTime":finish.strftime("%H:%M"),
                        "Status":"Planned",
                        "PriorityScore":subject["PriorityScore"],
                        "AllocatedMinutes":duration,
                    })
                    # Enforce rest between every newly generated session,
                    # including separate availability windows on this day.
                    rest_until=finish+rest
                    for other in by_day[day]:
                        other[0]=max(other[0],rest_until)
                    subject["RemainingMinutes"]-=duration
                    used[week]=used.get(week,0)+duration
                    next_day[i]=(di+1)%len(days)
                    made_progress=scheduled=True
                    break
                if scheduled: break
        if not made_progress: break
    sessions.sort(key=lambda item:(item["ScheduledDate"],item["StartTime"]))
    total=sum(item["AllocatedMinutes"] for item in sessions)
    return {
        "Sessions":sessions,
        "TotalPlannedHours":round(total/60,2),
        "SubjectsCovered":len({item["StudentCourseID"] for item in sessions}),
        "UnallocatedHours":{str(item["StudentCourseID"]):round(item["RemainingMinutes"]/60,2)
                            for item in ranked if item["RemainingMinutes"]>0},
    }


def suggest_rescheduled_slot(
    original_start: str,
    duration_minutes: int,
    exam_date: str,
    free_slots: list[dict[str, str]],
) -> dict[str, str] | None:

    original = datetime.fromisoformat(original_start)
    exam = date.fromisoformat(exam_date)

    if duration_minutes <= 0:
        raise ValueError(
            "Duration must be greater than zero."
        )

    candidates = []

    for slot in free_slots:
        start = datetime.fromisoformat(slot["start"])
        end = datetime.fromisoformat(slot["end"])

        if start.date() > exam:
            continue

        if start <= original:
            continue

        proposed_end = start + timedelta(
            minutes=duration_minutes
        )

        if proposed_end > end:
            continue

        if proposed_end.date() > exam:
            continue

        candidates.append((start, proposed_end))

    if not candidates:
        return None

    candidates.sort(
        key=lambda item: (
            abs((item[0] - original).total_seconds()),
            item[0],
        )
    )

    selected_start, selected_end = candidates[0]

    return {
        "ScheduledDate": selected_start.date().isoformat(),
        "StartTime": selected_start.strftime("%H:%M"),
        "EndTime": selected_end.strftime("%H:%M"),
        "Status": "Planned",
    }


# EARLY_RISK_RULE_V1: provisional pass threshold, pending validation.
def classify_early_risk(weighted_level, quiz_average, midterm_average, pass_mark=50.0):
    if quiz_average is not None and midterm_average is not None:
        if quiz_average < pass_mark and midterm_average < pass_mark:
            return "High", "DUAL_ASSESSMENT_BELOW_PASS_MARK"
    return weighted_level, "WEIGHTED_SCORE"
