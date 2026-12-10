"""Rule-based missed-study adjustment; derived, never incremented in storage."""
from collections import defaultdict
from datetime import time, date, timedelta

POINTS_PER_MISS = 2
MAX_MISSED_PENALTY = 20


def duration_seconds(row):
    a, b = (time.fromisoformat(str(row[k])) for k in ("StartTime", "EndTime"))
    sec = lambda t: t.hour*3600 + t.minute*60 + t.second
    return max(0, sec(b)-sec(a))


def recorded_seconds(row):
    duration = duration_seconds(row)
    raw = row.get("StudiedSeconds")
    if raw is None:
        # The existing Completed status is authoritative for legacy completed rows.
        return duration if row.get("Status") == "Completed" else 0
    return min(duration, max(0, int(raw)))


def _paged(query):
    result = []
    offset = 0
    while True:
        page = query.range(offset, offset+999).execute().data or []
        result.extend(page)
        if len(page) < 1000:
            return result
        offset += 1000


def load_history(client, student_id, enrollment_ids):
    if not enrollment_ids:
        return []
    tables = _paged(client.table("StudyTimetable").select("TimetableID")
                    .eq("StudentID", student_id).order("TimetableID"))
    table_ids = [r["TimetableID"] for r in tables]
    owned = {int(i) for i in enrollment_ids}
    result = []
    for i in range(0, len(table_ids), 100):
        rows = _paged(client.table("StudySession").select(
            "SessionID,StudentCourseID,ScheduledDate,StartTime,EndTime,Status,StudiedSeconds,RescheduledFromID")
            .in_("TimetableID", table_ids[i:i+100]).order("SessionID"))
        result.extend(r for r in rows if int(r["StudentCourseID"]) in owned)
    return result


def summarise_history(rows, today):
    """Per-course missed penalties + observed study-period performance.
    Original and recovery rows are kept; each distinct missed attempt counts once.
    A fully recovered chain clears all its missed attempts, not merely on reschedule.
    """
    unique = {int(r["SessionID"]): r for r in rows if r.get("SessionID") is not None}
    by_course = defaultdict(dict)
    for sid, row in unique.items():
        by_course[int(row["StudentCourseID"])][sid] = row
    summaries = {}
    for course_id, items in by_course.items():
        groups = defaultdict(list)
        uncertain = set()
        for sid in items:
            root = sid
            seen = set()
            while items[root].get("RescheduledFromID") is not None:
                parent = int(items[root]["RescheduledFromID"])
                if parent not in items or parent in seen or parent == root:
                    uncertain.add(sid)
                    break
                seen.add(root)
                root = parent
            groups[root].append(sid)
        unresolved = resolved = outstanding = 0
        for root, ids in groups.items():
            attempts = [items[i] for i in ids]
            misses = sum(r.get("Status") == "Missed" for r in attempts)
            if not misses:
                continue
            planned = duration_seconds(items[root])
            earned = sum(recorded_seconds(r) for r in attempts)
            remaining = max(0, planned-earned)
            # An incomplete/missing chain must not silently remove penalties.
            if planned > 0 and remaining == 0 and not any(i in uncertain for i in ids):
                resolved += misses
            else:
                unresolved += misses
                outstanding += remaining
        stats = {p: {"Completed":0,"Missed":0} for p in ("Morning","Afternoon","Evening")}
        lengths = defaultdict(lambda: {"Completed":0,"Missed":0})
        recent_missed = 0
        for row in items.values():
            status = row.get("Status")
            if status not in ("Completed", "Missed"):
                continue
            day = date.fromisoformat(str(row["ScheduledDate"])[:10])
            if not today-timedelta(days=28) <= day <= today:
                continue
            h = time.fromisoformat(str(row["StartTime"])).hour
            period = "Morning" if h < 12 else "Afternoon" if h < 18 else "Evening"
            stats[period][status] += 1
            minutes = duration_seconds(row)//60
            bucket = "30 min or less" if minutes <= 30 else "31–60 min" if minutes <= 60 else "Over 60 min"
            lengths[bucket][status] += 1
            recent_missed += status == "Missed"
        def rates(groups):
            return {p:{**n,"Samples":n["Completed"]+n["Missed"],
                       "CompletionRate":round(n["Completed"]/(n["Completed"]+n["Missed"]),4)
                       if n["Completed"]+n["Missed"] else None} for p,n in groups.items()}
        periods = rates(stats)
        durations = rates(lengths)
        reliable = [p for p,n in periods.items() if n["Samples"] >= 5]
        # Evidence requirement: two adequately observed periods, repeated misses,
        # and at least a 20 percentage-point difference. Never infer from one miss.
        preferred = None
        if recent_missed >= 5 and len(reliable) >= 2:
            reliable.sort(key=lambda p: (-periods[p]["CompletionRate"],p))
            if periods[reliable[0]]["CompletionRate"]-periods[reliable[-1]]["CompletionRate"] >= .2:
                preferred = reliable[0]
        summaries[course_id] = {"UnresolvedMissedCount":unresolved,
            "ResolvedMissedCount":resolved, "MissedPenalty":min(MAX_MISSED_PENALTY,POINTS_PER_MISS*unresolved),
            "OutstandingRecoverySeconds":outstanding, "RecentMissedCount":recent_missed,
            "PreferredStudyPeriod":preferred,"StudyPeriodPerformance":periods,
            "StudyDurationPerformance":durations,
            "RecoveryStage":3 if unresolved>=5 else 2 if unresolved>=3 else 1 if unresolved else 0}
    return summaries


def apply_adjustment(risk, summary):
    """Preserve existing components and early-warning overrides."""
    base = float(risk["RiskScoreValue"])
    original_level = risk["RiskLevel"]
    penalty = int(summary.get("MissedPenalty",0))
    adjusted = round(min(100,base+penalty),2)
    level = "Low" if adjusted<40 else "Medium" if adjusted<70 else "High"
    order = {"Low":0,"Medium":1,"High":2}
    final = max((original_level,level), key=order.__getitem__)
    risk.update({"UnresolvedMissedCount":0,"ResolvedMissedCount":0,"MissedPenalty":0,
                 "OutstandingRecoverySeconds":0,"RecentMissedCount":0,"RecoveryStage":0,
                 "PreferredStudyPeriod":None,"StudyPeriodPerformance":{},"StudyDurationPerformance":{}})
    risk.update(summary)
    risk.update({"BaseRiskScore":base,"BaseRiskLevel":original_level,
        "AppliedMissedPenalty":round(adjusted-base,2),"AdjustedRiskLevel":level,
        "RiskScoreValue":adjusted,"RiskLevel":final})
    # Keep DecisionRule unchanged for existing early-risk UI/alerts.
    return risk
