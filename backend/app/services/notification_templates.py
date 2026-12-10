"""Shared notification template renderer and authenticated read-only plans."""
import html
import logging
import re
from datetime import date, datetime, time, timedelta, timezone
from typing import Annotated, Literal
from fastapi import APIRouter, Depends, HTTPException
from supabase import Client
from app.auth import get_authenticated_supabase
from app.routers.academic.academic import get_student_id

router = APIRouter(prefix='/notification-templates', tags=['Notification templates'])
AuthClient = Annotated[Client, Depends(get_authenticated_supabase)]
MY = timezone(timedelta(hours=8))
log = logging.getLogger(__name__)


def key(value):
    return re.sub(r'[^a-z0-9]', '', str(value or '').lower())


ALIASES = {'highacademicrisk': 'riskalert', 'highrisk': 'riskalert',
           'riskhigh': 'riskalert', 'risklevelhigh': 'riskalert'}
COMMON = {'coursename', 'course', 'courses'}
FIELDS = {
    'examcountdown': {'examdate', 'date', 'daysleft', 'daysremaining', 'daystoexam', 'days', 'countdown', 'remainingdays', 'count'},
    'riskalert': {'risklevel', 'count'},
    'assessmentreminder': {'assessmenttype', 'assessmentname', 'dueat', 'minutesbefore'},
    'studyreminder': {'starttime', 'endtime', 'scheduleddate'},
    'studyreminder10min': {'starttime', 'endtime', 'scheduleddate'},
    'studyreminder5min': {'starttime', 'endtime', 'scheduleddate'},
    'studysessionstart': {'starttime', 'endtime', 'scheduleddate'},
    'recovered': {'originaldate', 'originalstarttime', 'newdate', 'newstarttime', 'newendtime'},
    'reminder24h': set(), 'pendingrecovery': {'reason'},
    'focusinprogress': {'remainingtime'}, 'focuspaused': {'remainingtime'}, 'focusfinished': {'remainingtime'},
}
PLACEHOLDER = re.compile(r'\{\{\s*(\w+)\s*\}\}|\{\s*(\w+)\s*\}')


def rule(value):
    k = key(value)
    return ALIASES.get(k, k)


def plain(value):
    # The Admin editor stores HTML line breaks. Native notifications are plain text.
    value = str(value or '')
    value = re.sub(r'<\s*br\s*/?\s*>', '\n', value, flags=re.I)
    value = re.sub(r'</\s*(?:p|div|li)\s*>', '\n', value, flags=re.I)
    value = re.sub(r'<[^>]*>', '', value)
    return html.unescape(value).strip()


def valid_name(value, code=None):
    name = str(value or '').strip()
    if not name or name.casefold() in {'null', 'none', 'unknown course', 'course unavailable', 'your course', 'your study session', 'study session'}:
        return None
    if re.fullmatch(r'(?:course\s+)?\d+', name, flags=re.I):
        return None
    if code and name.casefold() == str(code).strip().casefold():
        return None
    return name


def validate_template(trigger, title, message):
    kind = rule(trigger)
    if kind not in FIELDS:
        raise ValueError('Unsupported TriggerRule. Select an implemented notification event.')
    for value in (title, message):
        if not plain(value):
            raise ValueError('Template title and message must not be empty.')
        value = plain(value)
        for m in PLACEHOLDER.finditer(value):
            if key(m.group(1) or m.group(2)) not in COMMON | FIELDS[kind]:
                raise ValueError('Unsupported placeholder: ' + (m.group(1) or m.group(2)))
        if re.search(r'[{}]', PLACEHOLDER.sub('', value)):
            raise ValueError('Invalid template placeholder syntax.')


def select_template(rows, trigger):
    matches = [r for r in rows if r.get('IsActive') is True and rule(r.get('TriggerRule')) == rule(trigger)]
    # Edits and newly added templates supersede the older active version.
    def order(row):
        try:
            stamp = datetime.fromisoformat(str(row.get('ModifiedDate') or '').replace('Z', '+00:00'))
            if stamp.tzinfo is None:
                stamp = stamp.replace(tzinfo=timezone.utc)
        except ValueError:
            stamp = datetime.min.replace(tzinfo=timezone.utc)
        return stamp, int(row['TemplateID'])
    return max(matches, key=order) if matches else None


def templates(db=None):
    if db is None:
        from app.services.academic_risk_alerts import privileged_client
        db = privileged_client()
    if db is None:
        raise HTTPException(503, 'Notification template service unavailable')
    result = []
    offset = 0
    while True:
        rows = db.table('NotificationTemplate').select('TemplateID,TemplateName,MessageBody,TriggerRule,IsActive,ModifiedDate').order('TemplateID').range(offset, offset+499).execute().data or []
        result.extend(rows)
        if len(rows) < 500:
            return result
        offset += 500


def render(template, course_name, **context):
    name = valid_name(course_name)
    if name is None:
        raise ValueError('Actual course name unavailable')
    validate_template(template['TriggerRule'], template['TemplateName'], template['MessageBody'])
    values = {key(k): str(v) for k, v in context.items() if v is not None}
    values.update({k: name for k in COMMON})
    def fill(value):
        def substitute(m):
            field = key(m.group(1) or m.group(2))
            if field not in values or not values[field].strip():
                raise ValueError('Missing notification value: ' + field)
            return values[field]
        return PLACEHOLDER.sub(substitute, plain(value))
    title = fill(template['TemplateName'])
    body = fill(template['MessageBody'])
    # Even older generic templates must identify the actual course.
    if not any(key(m.group(1) or m.group(2)) in COMMON for m in PLACEHOLDER.finditer(plain(template['MessageBody']))):
        body = name + '\n\n' + body
    return {'TemplateID': template['TemplateID'], 'Title': title, 'Body': body}


def try_render(template, name, **values):
    if template is None or name is None:
        return None
    try:
        return render(template, name, **values)
    except ValueError as exc:
        log.warning('Template %s skipped: %s', template.get('TemplateID'), exc)
        return None


def course_names(client, student_id):
    from app.services.study_recovery import all_rows
    rows = all_rows(client.table('StudentCourse').select('StudentCourseID,CourseID').eq('StudentID', student_id).order('StudentCourseID'))
    ids = sorted({r['CourseID'] for r in rows})
    courses = {}
    for i in range(0, len(ids), 100):
        for r in all_rows(client.table('Course').select('CourseID,CourseName,CourseCode').in_('CourseID', ids[i:i+100]).order('CourseID')):
            courses[r['CourseID']] = valid_name(r.get('CourseName'), r.get('CourseCode'))
    return {r['StudentCourseID']: courses.get(r['CourseID']) for r in rows}


def session_time(row, field):
    return datetime.combine(date.fromisoformat(str(row['ScheduledDate'])[:10]), time.fromisoformat(str(row[field])), tzinfo=MY)


def mobile_items(rows, reminders, names, rules, now, started_ids=()):
    items = []
    previous_end = None
    started_ids = set(started_ids)
    def append(template, name, when, id_, payload, channel, **values):
        if when <= now:
            return
        rendered = try_render(template, name, **values)
        if rendered is not None:
            items.append({**rendered, 'ID': id_, 'NotifyAt': when.isoformat(), 'Payload': payload, 'Channel': channel})
    for row in sorted(rows, key=lambda r: (str(r['ScheduledDate']), str(r['StartTime']), r['SessionID'])):
        sid = row['SessionID']
        if row.get('Status') not in ('Planned', 'Rescheduled') or row.get('FocusStarted') is True or sid in started_ids:
            continue
        start, end = session_time(row, 'StartTime'), session_time(row, 'EndTime')
        if start <= now or end <= start or start > now + timedelta(days=31):
            continue
        name = names.get(row['StudentCourseID'])
        if not name:
            continue
        values = dict(start_time=start.strftime('%H:%M'), end_time=end.strftime('%H:%M'), scheduled_date=start.date().isoformat())
        close = previous_end is not None and (start - previous_end).total_seconds() < 600
        if not close:
            for i, mins, trigger in [(0, 10, 'StudyReminder10Min'), (1, 5, 'StudyReminder5Min')]:
                append(select_template(rules, trigger), name, start-timedelta(minutes=mins), 100000+sid*3+i, f'session:{sid}', 'study', **values)
        template = select_template(rules, 'StudySessionStart') or select_template(rules, 'StudyReminder')
        append(template, name, start, 100000+sid*3+2, f'session:{sid}', 'study', **values)
        if previous_end is None or end > previous_end:
            previous_end = end
    assessment = select_template(rules, 'AssessmentReminder')
    for row in reminders:
        if row.get('ReminderEnabled') is not True:
            continue
        due = datetime.fromisoformat(str(row['DueAt']).replace('Z', '+00:00')).astimezone(MY)
        mins = int(row['MinutesBefore'])
        rid = row['ReminderID']
        append(assessment, names.get(row['StudentCourseID']), due-timedelta(minutes=mins), rid, f'reminder:{rid}', 'assessment', assessment_type=row['AssessmentType'], assessment_name=row['AssessmentName'], due_at=due.strftime('%d %b %Y, %I:%M %p'), minutes_before=mins)
    if len({r['ID'] for r in items}) != len(items):
        raise ValueError('Notification IDs overlap. Scheduling stopped to avoid replacing another alert.')
    return sorted(items, key=lambda r: r['NotifyAt'])


@router.get('/mobile-plan')
def mobile_plan(client: AuthClient):
    from app.services.study_recovery import student_sessions
    from app.routers.reminders.reminders import list_reminders
    sid = get_student_id(client)
    rules = templates()
    try:
        return {'Items': mobile_items(student_sessions(client, sid), list_reminders(client), course_names(client, sid), rules, datetime.now(MY))}
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from None


@router.get('/focus/{session_id}')
def focus_plan(session_id: int, state: Literal['FocusInProgress','FocusPaused','FocusFinished'], remaining_seconds: int, client: AuthClient):
    from app.routers.planner.session_progress import get_owned_session, session_minutes
    sid = get_student_id(client)
    row, _ = get_owned_session(client, sid, session_id)
    if not 0 <= remaining_seconds <= max(0, session_minutes(row)*60):
        raise HTTPException(422, 'Invalid remaining duration')
    name = course_names(client, sid).get(row['StudentCourseID'])
    remaining = f'{remaining_seconds//3600:02d}:{remaining_seconds//60%60:02d}:{remaining_seconds%60:02d}'
    return {'Item': try_render(select_template(templates(), state), name, remaining_time=remaining)}


def recovery_item(rules, notice, original, replacement, name):
    kind = notice.get('Kind')
    values = {}
    if kind == 'Recovered':
        if replacement is None:
            return None
        values = {'original_date': original['ScheduledDate'], 'original_start_time': str(original['StartTime'])[:5],
                  'new_date': replacement['ScheduledDate'], 'new_start_time': str(replacement['StartTime'])[:5],
                  'new_end_time': str(replacement['EndTime'])[:5]}
    elif kind == 'PendingRecovery':
        raw = str(notice.get('Message') or '')
        if raw.startswith('Study recovery pending: '):
            reason = raw[len('Study recovery pending: '):]
        else:
            reason = original.get('RecoveryPendingReason')
        values = {'reason': reason}
    return try_render(select_template(rules, kind), name, **values)


@router.get('/inbox-meta')
def inbox_meta(client: AuthClient):
    from app.services.study_recovery import all_rows, student_sessions
    sid = get_student_id(client)
    rules = templates()
    rows = student_sessions(client, sid)
    originals = {r['SessionID']: r for r in rows}
    children = {r['RescheduledFromID']: r for r in rows if r.get('RescheduledFromID') is not None}
    names = course_names(client, sid)
    notices = all_rows(client.table('StudyRecoveryNotice').select('*').eq('StudentID', sid).order('NoticeID'))
    recovery = []
    for notice in notices:
        original = originals.get(notice['SessionID'])
        if original is None:
            continue
        item = recovery_item(rules, notice, original, children.get(original['SessionID']), names.get(original['StudentCourseID']))
        if item is not None:
            recovery.append({**notice, **item})
    # Titles for existing normal inbox rows, including historical inactive templates.
    return {'Titles': {str(r['TemplateID']): plain(r['TemplateName']) for r in rules}, 'Recovery': recovery}
