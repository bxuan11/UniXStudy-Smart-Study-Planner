"""Template-backed risk inbox, using the existing academic engine."""
import asyncio
import logging
import os
import re
from datetime import datetime, timedelta, timezone
from threading import RLock
from supabase import ClientOptions, create_client
from app.config import get_settings

log = logging.getLogger(__name__)
MY = timezone(timedelta(hours=8))
LOCK = RLock()
RULES = {'riskalert', 'highacademicrisk', 'highrisk', 'riskhigh', 'risklevelhigh'}


def privileged_client():
    key = (os.environ.get('UNIXSTUDY_RECOVERY_SERVICE_KEY') or os.environ.get('SUPABASE_SERVICE_ROLE_KEY'))
    if not key:
        return None
    return create_client(get_settings().supabase_url, key, options=ClientOptions(
        persist_session=False, auto_refresh_token=False))



from app.services.notification_templates import templates, select_template, render


def active_template(db):
    return select_template(templates(db), 'RiskAlert')


def high_rows(assessments):
    rows = []
    for row in assessments:
        if row.get('AssessmentStatus') != 'Ready' or row.get('RiskLevel') != 'High':
            continue
        name = str(row.get('CourseName') or '').strip()
        code = str(row.get('CourseCode') or '').strip()
        if (not name or name.casefold() in {'none', 'null', 'unknown course', 'course unavailable', 'your course', 'study session'}
                or re.fullmatch(r'(?:course\s+)?\d+', name, re.I)
                or (code and name.casefold() == code.casefold())):
            continue
        rows.append({'StudentCourseID': row['StudentCourseID'], 'CourseName': name})
    return sorted(rows, key=lambda row: int(row['StudentCourseID']))


def render_message(template, courses):
    names = ', '.join(x['CourseName'] for x in courses)
    body = str(template.get('MessageBody') or '').strip()
    if not body:
        raise ValueError('Risk template message is empty.')
    values = {'coursename': names, 'course_name': names, 'course': names,
              'courses': names, 'risklevel': 'High', 'risk_level': 'High',
              'count': str(len(courses))}
    used_course = False
    def substitute(match):
        nonlocal used_course
        key = (match.group(1) or match.group(2)).lower()
        if key not in values:
            raise ValueError('Unsupported risk template placeholder: '+key)
        if key in ('coursename','course_name','course','courses'):
            used_course = True
        return values[key]
    body = re.sub(r'\{\{\s*(\w+)\s*\}\}|\{\s*(\w+)\s*\}',
                  substitute, body)
    if not used_course:
        body += '\nCourses: '+names
    return body


def sync_alert(db, student_id, assessments, now=None):
    courses = high_rows(assessments)
    with LOCK:
        template = active_template(db)
        result = {'Enabled': template is not None, 'Courses': courses, 'Notification': None}
        if not template or not courses:
            return result
        now = now or datetime.now(MY)
        day = now.astimezone(MY).replace(hour=0, minute=0, second=0, microsecond=0)
        start = day.astimezone(timezone.utc).isoformat()
        end = (day+timedelta(days=1)).astimezone(timezone.utc).isoformat()
        rendered = render(template, ', '.join(row['CourseName'] for row in courses), risk_level='High', count=len(courses))
        message = rendered['Body']
        existing = db.table('Notification').select(
            'NotificationID,TemplateID,Message,ScheduledTime,ReadStatus,SentStatus'
        ).eq('StudentID',student_id).eq('Type','RiskAlert').eq(
            'TemplateID',template['TemplateID']).gte('ScheduledTime',start).lt(
            'ScheduledTime',end).order('NotificationID',desc=True).limit(1).execute().data or []
        if existing:
            row = existing[0]
            if row['Message'] != message or row['SentStatus'] != 'Sent':
                rows = db.table('Notification').update({'Message':message,'ReadStatus':False,'SentStatus':'Sent'}).eq(
                    'NotificationID',row['NotificationID']).eq('StudentID',student_id).execute().data or []
                if not rows:
                    raise RuntimeError('Risk inbox update returned no row.')
                row = rows[0]
        else:
            rows = db.table('Notification').insert({'StudentID':student_id,
                'TemplateID':template['TemplateID'],'Type':'RiskAlert','Message':message,
                'ScheduledTime':now.astimezone(timezone.utc).isoformat(),
                'SentStatus':'Sent','ReadStatus':False}).execute().data or []
            if not rows:
                raise RuntimeError('Risk inbox insert returned no row.')
            row=rows[0]
        result['Notification'] = row
        result['Title'] = rendered['Title']
        return result


def sync_for_student(student_id, assessments):
    db = privileged_client()
    if db is None:
        return {'Enabled':False,'Configured':False,'Courses':high_rows(assessments), 'Notification':None}
    result = sync_alert(db, student_id, assessments)
    result['Configured'] = True
    return result


def refresh_all():
    from app.routers.assessments.automatic_assessment import calculate_assessments
    db=privileged_client()
    if db is None or active_template(db) is None:
        return
    last=0
    while True:
        students=db.table('Student').select('StudentID').eq('IsActive',True).gt(
            'StudentID',last).order('StudentID').limit(100).execute().data or []
        if not students: break
        for student in students:
            sid=student['StudentID']
            try:
                sync_alert(db,sid,calculate_assessments(db,sid))
            except Exception:
                log.exception('Risk inbox refresh failed for student %s',sid)
        last=students[-1]['StudentID']


async def risk_alert_worker():
    if not (os.environ.get('UNIXSTUDY_RECOVERY_SERVICE_KEY') or os.environ.get('SUPABASE_SERVICE_ROLE_KEY')):
        log.warning('[RISK ALERT] Scheduler disabled: existing backend service key missing')
        return
    log.warning('[RISK ALERT] Inbox scheduler enabled; interval=300s')
    while True:
        try:
            await asyncio.to_thread(refresh_all)
        except Exception:
            log.exception('Risk alert scheduler cycle failed')
        await asyncio.sleep(300)
