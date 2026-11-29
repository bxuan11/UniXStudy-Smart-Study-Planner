from app.auth import check_student_account_status

from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from supabase_auth.errors import AuthApiError

from app.auth import get_verified_token
from app.database import get_supabase_client
from app.schemas.auth import LoginRequest, RegisterRequest

router = APIRouter(
    prefix="/auth",
    tags=["Authentication"],
)


@router.post("/login")
def login(data: LoginRequest):
    client = get_supabase_client()

    try:
        response = client.auth.sign_in_with_password({
            "email": data.email,
            "password": data.password,
        })
    except AuthApiError:
        raise HTTPException(
            status_code=401,
            detail="Invalid email or password",
        ) from None

    if response.session is None or response.user is None:
        raise HTTPException(
            status_code=401,
            detail="Login session unavailable",
        )

    # STUDENT_LOGIN_STATUS_CHECK_V1
    check_student_account_status(
        response.session.access_token,
        response.user.id
    )

    return {
        "access_token": response.session.access_token,
        "refresh_token": response.session.refresh_token,
        "token_type": "bearer",
        "user_id": response.user.id,
        "academic_registration": (
            response.user.user_metadata or {}
        ),
    }


@router.get("/me")
def get_current_user(
    token: Annotated[str, Depends(get_verified_token)]
):
    client = get_supabase_client()
    response = client.auth.get_user(token)

    return {
        "user_id": response.user.id,
        "email": response.user.email,
    }


@router.post("/register", status_code=201)
def register(data: RegisterRequest):
    client = get_supabase_client()

    year_text = data.year_of_study.strip()

    try:
        year = int(year_text.lower().replace("year", "").strip())
    except ValueError:
        raise HTTPException(
            status_code=422,
            detail="Invalid year of study",
        ) from None

    if not 1 <= year <= 8:
        raise HTTPException(
            status_code=422,
            detail="Year must be between 1 and 8",
        )

    try:
        response = client.auth.sign_up({
            "email": str(data.email).strip().lower(),
            "password": data.password,
            "options": {
                "data": {
                    "unixstudy_role": "student",
                    "full_name": data.full_name.strip(),
                    "programme": data.programme.strip(),
                    "year_of_study": f"Year {year}",

                    "academic_university":
                        data.university.strip(),

                    "academic_qualification":
                        data.qualification.strip(),

                    "academic_programme":
                        data.programme.strip(),

                    # New: save selected preset ProgrammeID
                    "academic_programme_id":
                        data.programme_id,

                    "academic_curriculum_version":
                        (data.curriculum_version or "").strip(),

                    "academic_year": year,
                    "academic_semester": data.semester,
                }
            },
        })

    except AuthApiError as exc:
        raise HTTPException(
            status_code=400,
            detail=(
                "Registration failed. "
                "Check your details or email."
            ),
        ) from exc

    if response.user is None:
        raise HTTPException(
            status_code=400,
            detail="Unable to create account",
        )

    # UX_REGISTRATION_ONBOARDING_V2
    if response.session is not None:
        return {
            "message": "Registration successful."
        }

    return {
        "message": (
            "Account submitted, but email confirmation "
            "is still required by Supabase."
        )
    }
