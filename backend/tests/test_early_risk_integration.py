from pathlib import Path
import importlib.util

p=Path(__file__).resolve().parents[1]/"app/services/planner_algorithms.py"
spec=importlib.util.spec_from_file_location("early_risk_alg",p)
a=importlib.util.module_from_spec(spec)
spec.loader.exec_module(a)

def test_moderator_scenario():
    r=a.calculate_risk(40,40,3,4,6,6)
    assert r["RiskScoreValue"]==44
    assert a.classify_early_risk(r["RiskLevel"],40,40)[0]=="High"

def test_missing_scores_not_dual_failure():
    assert a.classify_early_risk("Medium",40,None)[0]=="Medium"

def test_pass_boundary():
    assert a.classify_early_risk("Medium",49,50)[0]=="Medium"

def test_improvement():
    assert a.classify_early_risk("Low",80,80)[0]=="Low"

def test_priority_uses_final_risk():
    assert a.calculate_priority("High",20,30)>a.calculate_priority("Medium",20,30)
