
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from supabase import Client
from postgrest.exceptions import APIError

from app.auth import get_authenticated_supabase

router = APIRouter(
    prefix="/students",
    tags=["Students"]
)


@router.get("/me")
def get_my_profile(
    client: Annotated[
        Client,
        Depends(get_authenticated_supabase)
    ]
):
    try:
        response = (
            client.table("Student")
            .select(
                "StudentID,AuthUserID,FullName,"
                "Email,Programme,YearOfStudy,"
                "IsActive,CreatedDate,ModifiedDate"
            )
            .limit(1)
            .execute()
        )

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to retrieve student profile"
        ) from None

    if not response.data:
        raise HTTPException(
            status_code=404,
            detail="Student profile not found"
        )

    return response.data[0]



from pydantic import BaseModel, Field
from datetime import datetime, timezone
from app.auth import get_verified_token
from app.database import get_supabase_client


class StudentNameUpdate(BaseModel):
    full_name: str = Field(min_length=1, max_length=100)


@router.patch("/me/name")
def update_my_student_name(
    data: StudentNameUpdate,
    token: Annotated[str, Depends(get_verified_token)],
    client: Annotated[Client, Depends(get_authenticated_supabase)],
):
    name = data.full_name.strip()
    if not name:
        raise HTTPException(422, "Full name is required")
    # Use the authenticated user's identity, never a client-supplied student ID.
    try:
        user = get_supabase_client().auth.get_user(token).user
        if user is None:
            raise HTTPException(401, "Invalid session")
        result = (
            client.table("Student")
            .update({"FullName": name, "ModifiedDate": datetime.now(timezone.utc).isoformat()})
            .eq("AuthUserID", str(user.id))
            .execute()
        )
    except HTTPException:
        raise
    except APIError:
        raise HTTPException(403, "Unable to update your profile. Check permissions.") from None
    except Exception:
        raise HTTPException(503, "Unable to update profile") from None
    if not result.data:
        raise HTTPException(403, "Profile update not permitted")
    return {"FullName": result.data[0]["FullName"]}
