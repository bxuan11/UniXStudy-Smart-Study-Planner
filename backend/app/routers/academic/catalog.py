
from fastapi import APIRouter, HTTPException
from postgrest.exceptions import APIError

from app.database import get_supabase_client

router = APIRouter(prefix="/catalog", tags=["Public Academic Catalog"])



# Read every visible catalogue row, even with a lower PostgREST row limit.
def _read_catalogue_pages(client, table, columns, id_column, name_column, university_id=None):
    rows = []
    offset = 0
    total = None
    while True:
        query = client.table(table).select(columns, count="exact")
        if university_id is not None:
            query = query.eq("UniversityID", university_id)
        response = (
            query.order(id_column)
            .range(offset, offset + 499)
            .execute()
        )
        page = response.data or []
        if total is None:
            total = response.count
        rows.extend(page)
        if not page or (total is not None and len(rows) >= total):
            break
        offset += len(page)
    return sorted(rows, key=lambda row: (str(row[name_column]).casefold(), row[id_column]))


@router.get("/universities")
def universities():
    try:
        return _read_catalogue_pages(get_supabase_client(), "University", "UniversityID,UniversityName", "UniversityID", "UniversityName")
    except APIError:
        raise HTTPException(503, "Unable to load universities") from None


@router.get("/programmes")
def programmes(university_id: int):
    try:
        return _read_catalogue_pages(get_supabase_client(), "Programme", "ProgrammeID,UniversityID,Qualification,ProgrammeName", "ProgrammeID", "ProgrammeName", university_id)
    except APIError:
        raise HTTPException(503, "Unable to load programmes") from None
