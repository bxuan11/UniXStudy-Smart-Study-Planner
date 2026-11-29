from app.services.academic_risk_alerts import high_rows, render_message
import pytest


def test_high_risk_only():
    rows=[{'StudentCourseID':1,'CourseName':'A','AssessmentStatus':'Ready','RiskLevel':'High'},
          {'StudentCourseID':2,'CourseName':'B','AssessmentStatus':'Ready','RiskLevel':'Low'},
          {'StudentCourseID':3,'CourseName':'C','AssessmentStatus':'Insufficient Data','RiskLevel':'High'}]
    assert high_rows(rows)==[{'StudentCourseID':1,'CourseName':'A'}]


def test_template_real_course_and_level():
    assert render_message({'MessageBody':'{course_name}: {{risk_level}} ({count})'},[{'CourseName':'A'}])=='A: High (1)'


def test_template_plain_text_includes_course():
    assert render_message({'MessageBody':'Review your risk.'},[{'CourseName':'A'}])=='Review your risk.\nCourses: A'


def test_unknown_placeholder_rejected():
    with pytest.raises(ValueError):
        render_message({'MessageBody':'{not_configured}'},[{'CourseName':'A'}])
