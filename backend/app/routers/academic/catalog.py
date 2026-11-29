
from fastapi import APIRouter, HTTPException
from postgrest.exceptions import APIError

from app.database import get_supabase_client

router = APIRouter(prefix="/catalog", tags=["Public Academic Catalog"])


@router.get("/universities")
def universities():
    try:
        result = (
            get_supabase_client()
            .table("University")
            .select("UniversityID,UniversityName")
            .order("UniversityName")
            .execute()
        )
        return result.data
    except APIError:
        raise HTTPException(503, "Unable to load universities") from None


@router.get("/programmes")
def programmes(university_id: int):
    try:
        result = (
            get_supabase_client()
            .table("Programme")
            .select(
                "ProgrammeID,UniversityID,Qualification,ProgrammeName"
            )
            .eq("UniversityID", university_id)
            .order("ProgrammeName")
            .execute()
        )
        return result.data
    except APIError:
        raise HTTPException(503, "Unable to load programmes") from None
