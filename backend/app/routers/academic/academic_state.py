"""Account-owned academic simulation and confirmed goal; no privileged key."""
from datetime import datetime, timezone
from typing import Annotated, Literal, Any
import json
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, ValidationError
from postgrest.exceptions import APIError
from supabase import Client
from app.auth import get_authenticated_supabase
from app.routers.academic.academic import get_student_id
from app.routers.assessments.automatic_assessment import calculate_assessments
from app.routers.planner.planner import CGPAGoalRequest
from app.services.goal_adjustments import calculate_goal_adjustments

router = APIRouter(prefix='/academic-state', tags=['Academic Cloud State'])
AuthClient = Annotated[Client, Depends(get_authenticated_supabase)]
Kind = Literal['goal', 'simulation']
TABLE = 'StudentAcademicState'

class StatePayload(BaseModel):
    payload: dict[str, Any] | None = None


def _validate(client, sid, kind, payload):
    if payload is None:
        return
    try:
        if len(json.dumps(payload, allow_nan=False).encode('utf-8')) > 65536:
            raise ValueError('Academic settings are too large.')
        if kind == 'goal':
            goal = CGPAGoalRequest.model_validate(payload)
            if goal.previous_credits == 0 and goal.previous_cgpa != 0:
                raise ValueError('Zero completed credits require zero historical GPA for calculation.')
            result = calculate_goal_adjustments(
                calculate_assessments(client, sid), goal.previous_cgpa,
                goal.previous_credits, goal.target_cgpa, goal.predicted_grades,
            )
            if result['TargetAchievable'] is not True:
                raise ValueError('Target is not achievable.')
    except (ValidationError, ValueError, TypeError, OverflowError) as exc:
        raise HTTPException(422, 'Invalid academic settings or target. Check your academic inputs.') from exc


def _read(client, sid, kind):
    rows = client.table(TABLE).select('Payload,UpdatedAt').eq('StudentID', sid).eq('Kind', kind).limit(1).execute().data or []
    return rows[0] if rows else None


@router.post('/{kind}/read')
def read_state(kind: Kind, body: StatePayload, client: AuthClient):
    """First device migration only; existing cloud values (including reset) win."""
    sid = get_student_id(client)
    try:
        existing = _read(client, sid, kind)
        if existing is None and body.payload is None:
            return {'payload': None}
        if existing is None:
            _validate(client, sid, kind, body.payload)
            client.table(TABLE).upsert({'StudentID': sid, 'Kind': kind, 'Payload': body.payload}, on_conflict='StudentID,Kind', ignore_duplicates=True).execute()
            existing = _read(client, sid, kind)
        if existing is None:
            raise HTTPException(503, 'Academic cloud state could not be read.')
        return {'payload': existing['Payload']}
    except APIError as exc:
        raise HTTPException(503, 'Academic cloud storage unavailable.') from exc


@router.put('/{kind}')
def write_state(kind: Kind, body: StatePayload, client: AuthClient):
    sid = get_student_id(client)
    try:
        _validate(client, sid, kind, body.payload)
        client.table(TABLE).upsert({'StudentID': sid, 'Kind': kind, 'Payload': body.payload, 'UpdatedAt': datetime.now(timezone.utc).isoformat()}, on_conflict='StudentID,Kind').execute()
        existing = _read(client, sid, kind)
        if existing is None or existing['Payload'] != body.payload:
            raise HTTPException(409, 'Academic settings changed. Reload and try again.')
        return {'payload': existing['Payload']}
    except APIError as exc:
        raise HTTPException(503, 'Academic cloud storage unavailable.') from exc
