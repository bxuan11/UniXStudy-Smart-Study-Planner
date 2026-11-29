"""UniXStudy isolated backend algorithm regression tests.

Place at UniXStudy/backend/tests/test_unixstudy_algorithms.py.
Run from UniXStudy project root:
  .\backend\.venv\Scripts\python.exe -m unittest discover -s backend/tests -p "test_unixstudy_algorithms.py" -v
Uses the project's EXISTING algorithms; makes no network requests or database writes.
No third-party test package required.
"""
from __future__ import annotations

import importlib.util
import math
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


def load_python(relative_path, module_name):
    path = ROOT / relative_path
    if not path.exists():
        raise FileNotFoundError(str(path))
    spec = importlib.util.spec_from_file_location(module_name, path)
    module = importlib.util.module_from_spec(spec)
    assert spec and spec.loader
    spec.loader.exec_module(module)
    return module


alg = load_python('backend/app/services/planner_algorithms.py', '_unixstudy_original_algorithms')


class RiskTests(unittest.TestCase):
    def risk(self, **kwargs):
        params = dict(quiz_average=40, midterm_score=50, days_to_exam=14,
                      total_days=30, study_hours_logged=2, recommended_hours=6)
        params.update(kwargs)
        return alg.calculate_risk(**params)

    def test_r01_score_range_and_allowed_level(self):
        result = self.risk()
        self.assertGreaterEqual(result['RiskScoreValue'], 0)
        self.assertLessEqual(result['RiskScoreValue'], 100)
        self.assertIn(result['RiskLevel'], {'Low', 'Medium', 'High'})

    def test_r02_strong_performance_lower_risk(self):
        bad = self.risk(quiz_average=30, midterm_score=30)
        good = self.risk(quiz_average=90, midterm_score=90)
        self.assertGreater(bad['RiskScoreValue'], good['RiskScoreValue'])

    def test_r03_approaching_exam_increases_risk(self):
        later = self.risk(days_to_exam=25)
        soon = self.risk(days_to_exam=3)
        self.assertGreater(soon['RiskScoreValue'], later['RiskScoreValue'])

    def test_r04_more_completed_study_time_reduces_risk(self):
        none = self.risk(study_hours_logged=0)
        complete = self.risk(study_hours_logged=6)
        self.assertGreater(none['RiskScoreValue'], complete['RiskScoreValue'])

    def test_r05_reject_invalid_score(self):
        with self.assertRaises(ValueError):
            self.risk(quiz_average=101)
        with self.assertRaises(ValueError):
            self.risk(midterm_score=-1)


class HoursPriorityGpaTests(unittest.TestCase):
    def test_h01_credit_hours_five_allowed(self):
        self.assertGreater(alg.recommend_study_hours(5, 80, 31), 0)

    def test_h02_lower_performance_increases_hours(self):
        self.assertGreater(alg.recommend_study_hours(3, 50, 20),
                           alg.recommend_study_hours(3, 90, 20))

    def test_h03_approaching_exam_increases_hours(self):
        self.assertGreater(alg.recommend_study_hours(3, 70, 5),
                           alg.recommend_study_hours(3, 70, 40))

    def test_h04_invalid_credit_rejected(self):
        with self.assertRaises(ValueError):
            alg.recommend_study_hours(0, 70, 20)

    def test_p01_high_risk_has_higher_priority(self):
        self.assertGreater(alg.calculate_priority('High', 10, 30),
                           alg.calculate_priority('Low', 10, 30))

    def test_p02_soon_exam_higher_priority(self):
        self.assertGreater(alg.calculate_priority('Medium', 3, 30),
                           alg.calculate_priority('Medium', 20, 30))

    def test_g01_weighted_gpa(self):
        courses = [dict(credit_hours=3, grade_point=4),
                   dict(credit_hours=3, grade_point=3),
                   dict(credit_hours=3, grade_point=2)]
        self.assertAlmostEqual(alg.calculate_gpa(courses), 3.0)

    def test_g02_weighted_gpa_with_five_credit_course(self):
        courses = [dict(credit_hours=5, grade_point=4),
                   dict(credit_hours=3, grade_point=2)]
        self.assertAlmostEqual(alg.calculate_gpa(courses), 3.25)

    def test_g03_grade_point_outside_4_rejected(self):
        with self.assertRaises(ValueError):
            alg.calculate_gpa([dict(credit_hours=5, grade_point=5)])

    def test_g04_unachievable_target_grade(self):
        result = alg.calculate_target_grade(
            [dict(score=20, weight=0.8)], 80)
        self.assertFalse(result['IsAchievable'])


class TimetableTests(unittest.TestCase):
    subject = dict(StudentCourseID=101, RiskLevel='Medium',
                   DaysToExam=10, TotalDays=30, RecommendedHours=2)
    slots = [dict(start='2026-12-07T09:00:00', end='2026-12-07T11:00:00')]

    def test_t01_preview_contains_course_and_does_not_save(self):
        result = alg.generate_timetable_preview([self.subject], self.slots)
        self.assertEqual(len(result['Sessions']), 1)
        self.assertEqual(result['Sessions'][0]['StudentCourseID'], 101)
        self.assertAlmostEqual(result['TotalPlannedHours'], 2.0)

    def test_t02_reject_overlapping_slots(self):
        overlapping = [
            dict(start='2026-12-07T09:00:00', end='2026-12-07T11:00:00'),
            dict(start='2026-12-07T10:00:00', end='2026-12-07T12:00:00'),
        ]
        with self.assertRaises(ValueError):
            alg.generate_timetable_preview([self.subject], overlapping)

    def test_t03_capacity_limit_not_overbooked(self):
        large = dict(self.subject, RecommendedHours=6)
        result = alg.generate_timetable_preview([large], self.slots)
        self.assertAlmostEqual(result['TotalPlannedHours'], 2.0)
        self.assertAlmostEqual(result['UnallocatedHours']['101'], 4.0)

    def test_t04_priority_order_allocates_urgent_first(self):
        low = dict(self.subject, StudentCourseID=101,
                   RiskLevel='Low', RecommendedHours=2)
        high = dict(self.subject, StudentCourseID=102,
                    RiskLevel='High', RecommendedHours=2)
        result = alg.generate_timetable_preview([low, high], self.slots)
        self.assertEqual(result['Sessions'][0]['StudentCourseID'], 102)

    def test_t05_reject_cross_midnight(self):
        midnight = [dict(start='2026-12-07T23:00:00',
                         end='2026-12-08T00:30:00')]
        with self.assertRaises(ValueError):
            alg.generate_timetable_preview([self.subject], midnight)


class RescheduleTests(unittest.TestCase):
    def test_s01_suggest_future_slot_before_exam(self):
        result = alg.suggest_rescheduled_slot(
            original_start='2026-12-07T09:00:00', duration_minutes=60,
            exam_date='2026-12-11', free_slots=[
                dict(start='2026-12-08T10:00:00', end='2026-12-08T11:00:00')])
        self.assertEqual(result['ScheduledDate'], '2026-12-08')
        self.assertEqual(result['StartTime'], '10:00')

    def test_s02_no_valid_slot_returns_none(self):
        result = alg.suggest_rescheduled_slot(
            original_start='2026-12-07T09:00:00', duration_minutes=60,
            exam_date='2026-12-08', free_slots=[
                dict(start='2026-12-09T10:00:00', end='2026-12-09T11:00:00')])
        self.assertIsNone(result)

    def test_s03_reject_zero_session_duration(self):
        with self.assertRaises(ValueError):
            alg.suggest_rescheduled_slot(
                original_start='2026-12-07T09:00:00', duration_minutes=0,
                exam_date='2026-12-11', free_slots=[])


class RecommendationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        try:
            cls.recs = load_python(
                'backend/app/services/rule_based_recommendations.py',
                '_unixstudy_recommendation_rules')
        except FileNotFoundError:
            raise unittest.SkipTest('Current recommendation engine file missing')

    @staticmethod
    def assessment(**updates):
        a = dict(StudentCourseID=101, CourseName='Test Course',
                 AssessmentStatus='Ready', RiskLevel='Medium',
                 RiskScoreValue=55, PriorityScore=60,
                 RecommendedHours=6.0, DaysToExam=10)
        a.update(updates)
        return a

    @staticmethod
    def session(status, start='09:00', end='11:00'):
        return dict(StudentCourseID=101, Status=status,
                    StartTime=start, EndTime=end)

    def recommend(self, assessment=None, sessions=None):
        return self.recs.generate_study_recommendations(
            assessments=[assessment or self.assessment()],
            sessions=sessions,
            weekly_available_hours=None,
        )[0]

    def test_b01_base_hours_unchanged_with_zero_missed(self):
        r=self.recommend(sessions=[])
        self.assertEqual(r['RecommendedHours'], 6.0)
        self.assertEqual(r['AdditionalRecoveryHours'], 0)
        self.assertEqual(r['SuggestedStudyHours'], 6.0)

    def test_b02_four_missed_hours_add_two_recovery_hours(self):
        r=self.recommend(sessions=[self.session('Missed'),self.session('Missed')])
        self.assertEqual(r['MissedSessionCount'], 2)
        self.assertEqual(r['AdditionalRecoveryHours'], 2.0)
        self.assertEqual(r['SuggestedStudyHours'], 8.0)

    def test_b03_recovery_capped_at_three_hours(self):
        r=self.recommend(sessions=[self.session('Missed')]*5)
        self.assertEqual(r['AdditionalRecoveryHours'], 3.0)
        self.assertEqual(r['SuggestedStudyHours'], 9.0)

    def test_b04_completed_sessions_do_not_count_as_missed(self):
        r=self.recommend(sessions=[self.session('Completed')])
        self.assertEqual(r['MissedSessionCount'], 0)
        self.assertEqual(r['AdditionalRecoveryHours'], 0.0)
        self.assertEqual(r['CompletedHours'], 2.0)

    def test_b05_missing_academic_data_does_not_fabricate_result(self):
        r=self.recommend(assessment=self.assessment(AssessmentStatus='Insufficient Data'),sessions=[])
        self.assertNotEqual(r['Status'], 'Ready')
        self.assertNotIn('SuggestedStudyHours',r)

    def test_b06_repeat_calls_do_not_mutate_base(self):
        a=self.assessment()
        before=dict(a)
        first=self.recommend(assessment=a,sessions=[self.session('Missed')])
        second=self.recommend(assessment=a,sessions=[self.session('Missed')])
        self.assertEqual(first['SuggestedStudyHours'],second['SuggestedStudyHours'])
        self.assertEqual(a,before)

    def test_b07_unknown_capacity_does_not_invent_warning(self):
        r=self.recommend(sessions=[])
        self.assertNotIn('WorkloadWarning',r)


if __name__ == '__main__':
    unittest.main(verbosity=2)
