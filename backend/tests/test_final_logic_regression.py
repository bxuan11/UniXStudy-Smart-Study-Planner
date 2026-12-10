"""Final logic regression: isolated real source, synthetic DB responses only."""
import ast
import importlib.util
import math
import re
from pathlib import Path
from datetime import date, datetime, time, timedelta, timezone
from collections import defaultdict
from types import SimpleNamespace
import unittest

ROOT = Path(__file__).resolve().parents[2]

def load_algorithms():
    p = ROOT / "backend/app/services/planner_algorithms.py"
    spec = importlib.util.spec_from_file_location("final_algorithms", p)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod

A = load_algorithms()

def extract(relative, names, scope=None):
    path = ROOT / relative
    tree = ast.parse(path.read_text(encoding="utf-8-sig"))
    nodes = []
    for node in tree.body:
        if isinstance(node, ast.FunctionDef) and node.name in names:
            node.decorator_list = []
            nodes.append(node)
    ns = {"math": math, "re": re, "datetime": datetime, "date": date, "time": time,
          "timedelta": timedelta, "timezone": timezone, "defaultdict": defaultdict,
          "Client": object, "AuthClient": object, "RiskRequest": object,
          "TOTAL_PLANNING_DAYS": 30, "calculate_risk": A.calculate_risk,
          "classify_early_risk": A.classify_early_risk,
          "calculate_priority": A.calculate_priority,
          "recommend_study_hours": A.recommend_study_hours,
          "initial_study_plan": A.initial_study_plan,
          **(scope or {})}
    exec(compile(ast.Module(body=nodes, type_ignores=[]), str(path), "exec"), ns)
    return ns

ASS = extract("backend/app/routers/assessments/automatic_assessment.py",
              {"percentage", "assessment_category", "average", "minutes_between", "actual_study_minutes", "calculate_assessments"})

# ADAPTIVE_RISK_REGRESSION_V2
from app.services.adaptive_study_risk import (
    load_history as load_adaptive_history,
    summarise_history as summarise_adaptive_history,
    apply_adjustment as apply_adaptive_adjustment,
)
ASS.update({
    "load_adaptive_history": load_adaptive_history,
    "summarise_adaptive_history": summarise_adaptive_history,
    "apply_adaptive_adjustment": apply_adaptive_adjustment,
})
REC = extract("backend/app/services/study_recovery.py", {"minute", "clock", "planned_seconds", "remaining_minutes", "monday", "candidate_slot", "ranking", "_manual_recovery_search_end"},
              {"now_my": lambda: datetime(2026, 11, 29, 10, tzinfo=timezone(timedelta(hours=8)))})
ALERT = extract("backend/app/services/academic_risk_alerts.py", {"high_rows", "render_message"})
PERSIST = extract("backend/app/services/risk_sync.py", {"risk_component_payload"})
PREVIEW = extract("backend/app/routers/planner/planner.py", {"risk_preview"}, {"get_student_id": lambda client: 1})

class FakeQuery:
    def __init__(self, rows): self.rows = list(rows)
    def select(self, *args): return self
    def eq(self, k, v): self.rows = [r for r in self.rows if r.get(k) == v]; return self
    def in_(self, k, values): self.rows = [r for r in self.rows if r.get(k) in values]; return self
    def gte(self, k, v): self.rows = [r for r in self.rows if r.get(k, '') >= v]; return self
    def lte(self, k, v): self.rows = [r for r in self.rows if r.get(k, '') <= v]; return self
    def order(self, *args, **kwargs): return self
    def range(self, start, end):
        # PostgREST ranges are inclusive at both ends.
        return FakeQuery(self.rows[start:end + 1])
    def execute(self): return SimpleNamespace(data=self.rows)

class FakeDB:
    def __init__(self, rows): self.rows = rows
    def table(self, name): return FakeQuery(self.rows.get(name, []))

class TestFinalLogic(unittest.TestCase):
    def subject(self, i=1, risk="High", hours=3):
        return {"StudentCourseID": i, "RiskLevel": risk, "DaysToExam": 12, "TotalDays": 30,
                "RecommendedHours": hours, "ExamDate": "2026-12-31"}
    def slot(self, start="2026-12-01T09:00:00", end="2026-12-01T12:00:00"):
        return {"start": start, "end": end}
    def existing(self, course=1, day="2026-12-01", status="Planned"):
        return {"StudentCourseID": course, "ScheduledDate": day, "StartTime": "08:00", "EndTime": "09:00", "Status": status}
    def test_remaining_weekly_target(self):
        r=A.generate_timetable_preview([self.subject()], [self.slot()], existing_sessions=[self.existing()], account_for_existing_hours=True)
        self.assertEqual(r["TotalPlannedHours"], 2)
    def test_full_target_does_not_duplicate(self):
        r=A.generate_timetable_preview([self.subject(hours=1)], [self.slot()], existing_sessions=[self.existing()], account_for_existing_hours=True)
        self.assertEqual(r["Sessions"], [])
        self.assertEqual(r["UnallocatedHours"], {})
    def test_other_course_not_deducted(self):
        r=A.generate_timetable_preview([self.subject()], [self.slot()], existing_sessions=[self.existing(course=2)], account_for_existing_hours=True)
        self.assertEqual(r["TotalPlannedHours"], 3)
    def test_other_week_not_deducted(self):
        r=A.generate_timetable_preview([self.subject()], [self.slot()], existing_sessions=[self.existing(day="2026-11-24")], account_for_existing_hours=True)
        self.assertEqual(r["TotalPlannedHours"], 3)
    def test_missed_not_counted_as_planned(self):
        r=A.generate_timetable_preview([self.subject()], [self.slot()], existing_sessions=[self.existing(status="Missed")], account_for_existing_hours=True)
        self.assertEqual(r["TotalPlannedHours"], 3)
    def test_partial_missed_time_counts_without_occupying_old_slot(self):
        old={**self.existing(status="Missed"), "StudiedSeconds":1800}
        r=A.generate_timetable_preview([self.subject(hours=1)], [self.slot()], existing_sessions=[old], account_for_existing_hours=True)
        self.assertEqual(r["TotalPlannedHours"], .5)
    def test_recovered_child_counts_as_planned(self):
        r=A.generate_timetable_preview([self.subject()], [self.slot()], existing_sessions=[self.existing(status="Rescheduled")], account_for_existing_hours=True)
        self.assertEqual(r["TotalPlannedHours"], 2)
    def test_capacity_accounts_for_existing(self):
        r=A.generate_timetable_preview([self.subject()], [self.slot()], existing_sessions=[self.existing(course=2)], weekly_capacity_hours=2, account_for_existing_hours=True)
        self.assertEqual(r["TotalPlannedHours"], 1)
    def test_reject_nonfinite(self):
        for value in (float("nan"), float("inf"), -float("inf")):
            with self.assertRaises(ValueError): A.calculate_risk(40,40,3,4,value,6)
            with self.assertRaises(ValueError): A.calculate_gpa([{"grade_point":3,"credit_hours":value}])
            with self.assertRaises(ValueError): A.recommend_study_hours(value, 50, 10)
    def test_rounded_boundary_consistent(self):
        for target, level in ((39.999, "Medium"), (69.999, "High")):
            score=100-(target-35)/.65
            r=A.calculate_risk(score,score,0,100,0,5)
            self.assertEqual(r["RiskLevel"],level)
    def test_recorded_time_not_planned_time(self):
        self.assertEqual(ASS["actual_study_minutes"]({"Status":"Completed","StudiedSeconds":180},60),3)
        self.assertEqual(ASS["actual_study_minutes"]({"Status":"Missed","StudiedSeconds":180},60),3)
        self.assertEqual(ASS["actual_study_minutes"]({"Status":"Planned","StudiedSeconds":4000},60),60)
        self.assertEqual(ASS["actual_study_minutes"]({"Status":"Completed","StudiedSeconds":None},60),60)
    def test_invalid_score_not_used(self):
        self.assertIsNone(ASS["percentage"]({"Score":float("nan"),"MaxScore":100}))
    def test_preview_moderator(self):
        r=PREVIEW["risk_preview"](SimpleNamespace(quiz_average=40,midterm_score=40,days_to_exam=3,total_days=4,study_hours_logged=6,recommended_hours=6),None)
        self.assertEqual((r["RiskScoreValue"],r["WeightedRiskLevel"],r["RiskLevel"]),(44,"Medium","High"))
    def test_real_assessment_pipeline_mock_db(self):
        today=datetime.now(timezone(timedelta(hours=8))).date(); week=today-timedelta(days=today.weekday()); exam=today+timedelta(days=23)
        data={"StudentCourse":[{"StudentID":1,"StudentCourseID":1,"CourseID":1,"ExamDate":exam.isoformat()},{"StudentID":2,"StudentCourseID":2,"CourseID":2,"ExamDate":exam.isoformat()}],
              "Course":[{"CourseID":1,"CourseCode":"C1","CourseName":"Course A","CreditHours":3}],
              "AssessmentScore":[{"StudentCourseID":1,"AssessmentType":"Quiz","Score":40,"MaxScore":100},{"StudentCourseID":1,"AssessmentType":"Midterm","Score":40,"MaxScore":100}],
              "StudyTimetable":[{"TimetableID":1,"StudentID":1,"WeekStartDate":week.isoformat()}],
              "StudySession":[{"TimetableID":1,"StudentCourseID":1,"ScheduledDate":today.isoformat(),"StartTime":"09:00:00","EndTime":"10:00:00","Status":"Completed","StudiedSeconds":180}]}
        rows=ASS["calculate_assessments"](FakeDB(data),1)
        self.assertEqual(len(rows),1); r=rows[0]
        self.assertEqual(r["StudyHoursLogged"],.05); self.assertEqual(r["RiskLevel"],"High")
        self.assertEqual(r["RiskBreakdown"]["DecisionRule"],"DUAL_ASSESSMENT_BELOW_PASS_MARK")
        fields=PERSIST["risk_component_payload"](r["RiskBreakdown"])
        self.assertEqual(set(fields),{"UrgencyComponent","EffortComponent","WeightedRiskLevel","DecisionRule"})
        self.assertEqual(ALERT["high_rows"](rows),[{"StudentCourseID":1,"CourseName":"Course A"}])
        self.assertEqual(ALERT["render_message"]({"MessageBody":"Review {course_name}: {risk_level}"},ALERT["high_rows"](rows)),"Review Course A: High")
    def test_initial_assessment_pipeline_mock_db(self):
        data={"StudentCourse":[{"StudentID":1,"StudentCourseID":1,"CourseID":1,"ExamDate":None}],
              "Course":[{"CourseID":1,"CourseCode":"C1","CourseName":"Course A","CreditHours":3}]}
        rows=ASS["calculate_assessments"](FakeDB(data),1)
        self.assertEqual(len(rows),1)
        r=rows[0]
        self.assertEqual(r["PlanningMode"],"Initial")
        self.assertEqual(r["PlanningHours"],4.5)
        self.assertIsNone(r["RiskLevel"])
        self.assertIsNone(r["RiskScoreValue"])
    def test_cross_week_remaining_recovery(self):
        row={"SessionID":1,"StudentCourseID":1,"ScheduledDate":"2026-11-27","StartTime":"09:00","EndTime":"10:00","Status":"Missed","StudiedSeconds":180}
        academic={1:{"AssessmentStatus":"Ready","ExamDate":"2026-12-10","RiskLevel":"High","PriorityScore":80}}
        availability=[{"WeekStartDate":"2026-11-23","Slots":[self.slot("2026-11-23T09:00:00","2026-11-23T11:00:00")],"BreakMinutes":0,"CapacityHours":3}]
        slot,reason=REC["candidate_slot"](None,1,row,[row],academic,availability_cache=availability)
        self.assertIsNone(reason); self.assertEqual(slot["ScheduledDate"],"2026-11-30"); self.assertEqual(slot["RemainingMinutes"],57)
    def test_recovery_avoids_conflict(self):
        row={"SessionID":1,"StudentCourseID":1,"ScheduledDate":"2026-11-27","StartTime":"09:00","EndTime":"10:00","Status":"Missed","StudiedSeconds":180}
        academic={1:{"AssessmentStatus":"Ready","ExamDate":"2026-12-10","RiskLevel":"High","PriorityScore":80}}
        occupied={**self.existing(day="2026-11-30"),"StartTime":"09:00","EndTime":"10:00"}
        availability=[{"WeekStartDate":"2026-11-30","Slots":[self.slot("2026-11-30T09:00:00","2026-11-30T12:00:00")],"BreakMinutes":15,"CapacityHours":3}]
        slot,reason=REC["candidate_slot"](None,1,row,[row,occupied],academic,availability_cache=availability)
        self.assertIsNone(reason); self.assertEqual(slot["StartTime"],"10:15:00")
    def test_no_availability_never_invents_slot(self):
        row={"SessionID":1,"StudentCourseID":1,"StartTime":"09:00","EndTime":"10:00","StudiedSeconds":180}
        academic={1:{"AssessmentStatus":"Ready","ExamDate":"2026-12-10","RiskLevel":"High","PriorityScore":80}}
        slot,reason=REC["candidate_slot"](None,1,row,[],academic,availability_cache=[])
        self.assertIsNone(slot); self.assertIn("No saved",reason)

    def test_adaptive_missed_penalty_pipeline(self):
        today = datetime.now(timezone(timedelta(hours=8))).date()
        week = today - timedelta(days=today.weekday())
        previous_week = week - timedelta(days=7)
        exam = today + timedelta(days=23)
        data = {
            "StudentCourse": [
                {"StudentID": 1, "StudentCourseID": 1, "CourseID": 1,
                 "ExamDate": exam.isoformat()},
            ],
            "Course": [{"CourseID": 1, "CourseCode": "C1",
                        "CourseName": "Course A", "CreditHours": 3}],
            "AssessmentScore": [
                {"StudentCourseID": 1, "AssessmentType": kind,
                 "Score": 70, "MaxScore": 100}
                for kind in ("Quiz", "Midterm")
            ],
            "StudyTimetable": [
                {"TimetableID": 1, "StudentID": 1,
                 "WeekStartDate": previous_week.isoformat()},
                {"TimetableID": 2, "StudentID": 2,
                 "WeekStartDate": previous_week.isoformat()},
            ],
            "StudySession": [],
        }
        def evaluate():
            rows = ASS["calculate_assessments"](FakeDB(data), 1)
            self.assertEqual(len(rows), 1)
            return rows[0]
        def session(sid, status="Missed", parent=None, studied=0, table=1):
            return {"SessionID": sid, "TimetableID": table,
                    "StudentCourseID": 1, "Status": status,
                    "ScheduledDate": previous_week.isoformat(),
                    "StartTime": "09:00:00", "EndTime": "10:00:00",
                    "StudiedSeconds": studied, "RescheduledFromID": parent}
        base = evaluate()["RiskScoreValue"]
        data["StudySession"] = [session(1), session(99, table=2)]
        missed = evaluate()
        self.assertEqual(missed["RiskBreakdown"]["MissedPenalty"], 2)
        self.assertAlmostEqual(missed["RiskScoreValue"], min(100, base + 2))
        self.assertEqual(evaluate()["RiskScoreValue"], missed["RiskScoreValue"])
        data["StudySession"].append(session(2, "Rescheduled", parent=1))
        self.assertEqual(evaluate()["RiskBreakdown"]["MissedPenalty"], 2)
        data["StudySession"][-1] = session(2, "Missed", parent=1)
        self.assertEqual(evaluate()["RiskBreakdown"]["MissedPenalty"], 4)
        data["StudySession"].append(session(3, "Completed", parent=2, studied=3600))
        recovered = evaluate()
        self.assertEqual(recovered["RiskBreakdown"]["MissedPenalty"], 0)
        self.assertAlmostEqual(recovered["RiskScoreValue"], base)

    def test_adaptive_history_mock_pagination(self):
        rows = [{"TimetableID": i} for i in range(1001)]
        from app.services.adaptive_study_risk import _paged
        self.assertEqual(_paged(FakeQuery(rows)), rows)


if __name__ == "__main__": unittest.main(verbosity=2)


# UX_OPTIONAL_EXAM_REGRESSION

def test_optional_exam_search_boundary():
    result = REC["_manual_recovery_search_end"](None)
    expected = REC["now_my"]().date() + timedelta(days=14)
    assert result == expected


def test_existing_exam_search_boundary():
    assert REC["_manual_recovery_search_end"](
        "2026-12-10"
    ) == date(2026, 12, 10)


def test_manual_recovery_without_exam_or_scores():
    row = {
        "SessionID": 1,
        "StudentCourseID": 1,
        "ScheduledDate": "2026-11-27",
        "StartTime": "09:00",
        "EndTime": "10:00",
        "Status": "Missed",
        "StudiedSeconds": 1200,
    }

    academic = {
        1: {
            "AssessmentStatus": "Insufficient Data",
            "ExamDate": None,
            "RiskLevel": None,
            "PriorityScore": None,
        }
    }

    availability = [{
        "WeekStartDate": "2026-11-30",
        "Slots": [{
            "start": "2026-11-30T09:00:00",
            "end": "2026-11-30T12:00:00",
        }],
        "BreakMinutes": 15,
        "CapacityHours": 3,
    }]

    slot, reason = REC["candidate_slot"](
        None, 1, row, [row], academic,
        availability_cache=availability,
        allow_unassessed_manual=True,
    )

    assert reason is None
    assert slot is not None
    assert slot["RemainingMinutes"] == 40

    slot, reason = REC["candidate_slot"](
        None, 1, row, [row], academic,
        availability_cache=availability,
    )

    assert slot is None
    assert reason == "Complete academic risk assessment first"
