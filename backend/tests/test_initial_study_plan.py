from app.services.planner_algorithms import initial_study_plan, generate_timetable_preview


def row(**kwargs):
    return dict(AssessmentStatus="Insufficient Data", CreditHours=3, DaysToExam=None,
                LatestScoreAverage=None, **kwargs) if not kwargs else {**row(), **kwargs}


def test_no_scores_no_exam():
    p=initial_study_plan(row())
    assert p["PlanningHours"]==4.5 and p["PlanningStatus"]=="Risk Pending"
    assert "RiskLevel" not in p and "RiskScoreValue" not in p


def test_exam_without_scores():
    assert initial_study_plan(row(DaysToExam=5))["PlanningHours"]==6.8


def test_score_without_exam():
    assert initial_study_plan(row(LatestScoreAverage=40))["PlanningHours"]==6.3


def test_ready_and_invalid_not_initial():
    for item in (row(AssessmentStatus="Ready"), row(CreditHours=0), row(DaysToExam=-1)):
        assert initial_study_plan(item) is None


def test_initial_allocates_without_exam():
    p=initial_study_plan(row())
    subject=dict(StudentCourseID=1, RiskLevel=None, DaysToExam=None, TotalDays=30,
                 RecommendedHours=p["PlanningHours"], **p)
    out=generate_timetable_preview([subject],[{"start":"2026-12-01T09:00:00","end":"2026-12-01T10:00:00"}])
    assert out["TotalPlannedHours"]==1 and out["Sessions"][0]["StudentCourseID"]==1


def test_high_risk_still_first_and_exam_cutoff():
    p=initial_study_plan(row())
    initial=dict(StudentCourseID=1,RiskLevel=None,DaysToExam=None,TotalDays=30,RecommendedHours=4.5,**p)
    high=dict(StudentCourseID=2,RiskLevel="High",DaysToExam=5,TotalDays=30,RecommendedHours=3,ExamDate="2026-12-02")
    slots=[{"start":"2026-12-01T09:00:00","end":"2026-12-01T10:00:00"}]
    assert generate_timetable_preview([initial,high],slots)["Sessions"][0]["StudentCourseID"]==2
    slots=[{"start":"2026-12-02T09:00:00","end":"2026-12-02T10:00:00"}]
    assert generate_timetable_preview([high],slots)["Sessions"]==[]
