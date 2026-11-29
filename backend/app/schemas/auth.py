
from pydantic import BaseModel, EmailStr, Field


class LoginRequest(BaseModel):
    email: EmailStr
    password: str


class RegisterRequest(BaseModel):
    full_name: str = Field(min_length=1, max_length=100)
    email: EmailStr
    password: str = Field(min_length=8)

    # Original Chapter 4 fields
    programme: str = Field(min_length=1, max_length=100)
    year_of_study: str = Field(min_length=1, max_length=10)

    # Academic Setup extensions
    university: str = Field(min_length=1, max_length=200)
    qualification: str = Field(min_length=1, max_length=100)
    curriculum_version: str | None = Field(
        default=None, max_length=100
    )
    semester: int = Field(ge=1, le=4)

    # New: selected preset ProgrammeID
    # None = Other / Enter My Own
    programme_id: int | None = Field(default=None, gt=0)
