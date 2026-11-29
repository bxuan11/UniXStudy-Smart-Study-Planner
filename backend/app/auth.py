
"""Dependencies for protected routes."""

from typing import Annotated
import time
import httpx

from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from supabase import Client
from supabase_auth.errors import AuthApiError

from app.database import get_supabase_client


bearer = HTTPBearer(auto_error=False)


def get_verified_token(
    credentials: Annotated[
        HTTPAuthorizationCredentials | None,
        Depends(bearer),
    ],
) -> str:

    started = time.perf_counter()

    if credentials is None:
        raise HTTPException(
            401,
            "Bearer token required",
            headers={"WWW-Authenticate": "Bearer"},
        )

    client = get_supabase_client()

    try:
        # Keep Supabase JWT verification unchanged.
        response = client.auth.get_user(credentials.credentials)

    except AuthApiError as exc:
        if exc.status in (400, 401, 403, 422):
            raise HTTPException(
                401,
                "Invalid or expired token",
                headers={"WWW-Authenticate": "Bearer"},
            ) from None

        raise HTTPException(
            503,
            "Authentication service unavailable",
        ) from None

    except httpx.HTTPError:
        raise HTTPException(
            503,
            "Authentication service unavailable",
        ) from None

    if response is None or response.user is None:
        raise HTTPException(
            401,
            "Invalid or expired token",
            headers={"WWW-Authenticate": "Bearer"},
        )

    elapsed = (time.perf_counter() - started) * 1000

    print(
        f"[PERFORMANCE] Authentication: {elapsed:.1f} ms",
        flush=True,
    )

    check_student_account_status(
        credentials.credentials,
        response.user.id
    )

    return credentials.credentials


def get_authenticated_supabase(
    token: Annotated[str, Depends(get_verified_token)],
) -> Client:
    return get_supabase_client(token)


# STUDENT_DEACTIVATION_V1

STUDENT_DEACTIVATED_MESSAGE = (
    "Your account is currently inactive. "
    "Login access has been restricted."
)


def check_student_account_status(token, auth_user_id):

    client = get_supabase_client(token)

    try:

        result = (
            client.table("Student")
            .select("StudentID,IsActive")
            .eq("AuthUserID", str(auth_user_id))
            .limit(1)
            .execute()
        )

    except Exception:

        raise HTTPException(
            status_code=503,
            detail="Unable to verify account status."
        ) from None

    records = result.data or []

    if records and records[0].get("IsActive") is False:

        raise HTTPException(
            status_code=403,
            detail=STUDENT_DEACTIVATED_MESSAGE
        )

