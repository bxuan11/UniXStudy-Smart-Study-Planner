


from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from postgrest.exceptions import APIError
from pydantic import BaseModel, Field, model_validator
from supabase import Client

from app.auth import get_authenticated_supabase


router = APIRouter(
    prefix="/academic",
    tags=["Academic Setup"]
)

AuthClient = Annotated[
    Client,
    Depends(get_authenticated_supabase)
]


# ============================================================
# REQUEST MODELS
# ============================================================

class AcademicProfileRequest(BaseModel):
    programme_id: int | None = Field(default=None, gt=0)
    custom_university: str | None = Field(
        default=None, max_length=200
    )
    custom_qualification: str | None = Field(
        default=None, max_length=100
    )
    custom_programme: str | None = Field(
        default=None, max_length=200
    )
    curriculum_version: str | None = Field(
        default=None, max_length=100
    )
    year_of_study: int = Field(ge=1, le=8)
    semester: int = Field(ge=1, le=4)

    @model_validator(mode="after")
    def validate_selection(self):
        if self.programme_id is None:
            fields = (
                self.custom_university,
                self.custom_qualification,
                self.custom_programme
            )
            if not all(
                isinstance(value, str) and value.strip()
                for value in fields
            ):
                raise ValueError(
                    "Custom university, qualification "
                    "and programme are required"
                )
        return self


class CustomCourseRequest(BaseModel):
    course_code: str = Field(min_length=1, max_length=50)
    course_name: str = Field(min_length=1, max_length=200)
    credit_hours: int = Field(ge=1, le=30)
    year_of_study: int = Field(ge=1, le=8)
    semester: int = Field(ge=1, le=4)
    course_type: str | None = Field(default=None, pattern=r"^(Core|Elective)$")
    study_type: str | None = Field(default=None, pattern=r"^(Normal|Resit|Repeat)$")

    @model_validator(mode="after")
    def validate_course(self):
        if not self.course_code.strip():
            raise ValueError("Course code cannot be empty")
        if not self.course_name.strip():
            raise ValueError("Course name cannot be empty")
        return self


# ============================================================
# HELPER: GET LOGGED-IN STUDENT ID
# ============================================================

def get_student_id(client: Client) -> int:
    """
    The authenticated Supabase client uses the student's
    JWT, so the existing Student RLS policy must only
    expose that student's own row.
    """
    try:
        result = (
            client.table("Student")
            .select("StudentID")
            .limit(1)
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=404,
                detail="Student profile not found"
            )

        return result.data[0]["StudentID"]

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to retrieve student identity"
        ) from None


# ============================================================
# 1. GET UNIVERSITIES
# GET /academic/universities
# ============================================================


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
def get_universities(client: AuthClient):
    try:
        return _read_catalogue_pages(client, "University", "UniversityID,UniversityName", "UniversityID", "UniversityName")

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to load universities"
        ) from None


# ============================================================
# 2. GET PROGRAMMES BY UNIVERSITY
# GET /academic/programmes?university_id=1
# ============================================================

@router.get("/programmes")
def get_programmes(
    university_id: int,
    client: AuthClient
):
    try:
        return _read_catalogue_pages(client, "Programme", "ProgrammeID,UniversityID,Qualification,ProgrammeName", "ProgrammeID", "ProgrammeName", university_id)

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to load programmes"
        ) from None


# ============================================================
# 3. GET CURRICULUM VERSIONS
# GET /academic/curriculum-versions?programme_id=1
# ============================================================

@router.get("/curriculum-versions")
def get_curriculum_versions(
    programme_id: int,
    client: AuthClient
):
    try:
        result = (
            client.table("ProgrammeStructure")
            .select("CurriculumVersion")
            .eq("ProgrammeID", programme_id)
            .execute()
        )

        return sorted({
            row["CurriculumVersion"]
            for row in result.data
        })

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to load curriculum versions"
        ) from None


# ============================================================
# 4. GET OFFICIAL SEMESTER COURSES
# GET /academic/semester-courses
# ============================================================

@router.get("/semester-courses")
def get_semester_courses(
    programme_id: int,
    curriculum_version: str,
    year: int,
    semester: int,
    client: AuthClient
):
    if not 1 <= year <= 8 or not 1 <= semester <= 4:
        raise HTTPException(
            status_code=400,
            detail="Invalid year or semester"
        )

    try:
        structures = (
            client.table("ProgrammeStructure")
            .select("StructureID")
            .eq("ProgrammeID", programme_id)
            .eq("CurriculumVersion", curriculum_version)
            .eq("YearOfStudy", year)
            .eq("Semester", semester)
            .execute()
        )

        if not structures.data:
            return []

        structure_id = structures.data[0]["StructureID"]

        assignments = (
            client.table("ProgrammeCourse")
            .select("CourseID,CourseType")
            .eq("StructureID", structure_id)
            .execute()
        )

        if not assignments.data:
            return []

        course_ids = [
            item["CourseID"]
            for item in assignments.data
        ]

        courses = (
            client.table("Course")
            .select(
                "CourseID,CourseCode,"
                "CourseName,CreditHours"
            )
            .in_("CourseID", course_ids)
            .eq("Trash", False)
            .execute()
        )

        course_map = {
            course["CourseID"]: course
            for course in courses.data
        }

        return [
            {
                **course_map[item["CourseID"]],
                "CourseType": item["CourseType"]
            }
            for item in assignments.data
            if item["CourseID"] in course_map
        ]

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to load semester courses"
        ) from None


# ============================================================
# 5. GET MY ACADEMIC PROFILE
# GET /academic/me
# ============================================================

@router.get("/me")
def get_my_academic_profile(client: AuthClient):
    student_id = get_student_id(client)

    try:
        result = (
            client.table("StudentAcademicProfile")
            .select("*")
            .eq("StudentID", student_id)
            .limit(1)
            .execute()
        )

        if not result.data:
            return None
        profile = dict(result.data[0])
        if profile.get("ProgrammeID"):
            programme = (client.table("Programme").select("ProgrammeName,UniversityID")
                         .eq("ProgrammeID", profile["ProgrammeID"]).limit(1).execute().data or [])
            if programme:
                profile["ProgrammeName"] = programme[0]["ProgrammeName"]
                university = (client.table("University").select("UniversityName")
                              .eq("UniversityID", programme[0]["UniversityID"])
                              .limit(1).execute().data or [])
                if university:
                    profile["UniversityName"] = university[0]["UniversityName"]
        return profile

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to retrieve academic profile"
        ) from None


# ============================================================
# 6. SAVE / UPDATE MY ACADEMIC PROFILE
# PUT /academic/me
# ============================================================

@router.put("/me")
def save_my_academic_profile(
    data: AcademicProfileRequest,
    client: AuthClient
):
    student_id = get_student_id(client)

    if data.programme_id is not None:
        try:
            programme = (
                client.table("Programme")
                .select("ProgrammeID")
                .eq("ProgrammeID", data.programme_id)
                .limit(1)
                .execute()
            )

            if not programme.data:
                raise HTTPException(
                    status_code=400,
                    detail="Selected programme does not exist"
                )

        except APIError:
            raise HTTPException(
                status_code=503,
                detail="Unable to validate programme"
            ) from None

    payload = {
        "StudentID": student_id,
        "ProgrammeID": data.programme_id,
        "CustomUniversity": (
            data.custom_university.strip()
            if data.programme_id is None
            else None
        ),
        "CustomQualification": (
            data.custom_qualification.strip()
            if data.programme_id is None
            else None
        ),
        "CustomProgramme": (
            data.custom_programme.strip()
            if data.programme_id is None
            else None
        ),
        "CurriculumVersion": data.curriculum_version,
        "YearOfStudy": data.year_of_study,
        "Semester": data.semester,
    }

    try:
        existing = (
            client.table("StudentAcademicProfile")
            .select("AcademicProfileID")
            .eq("StudentID", student_id)
            .limit(1)
            .execute()
        )

        if existing.data:
            result = (
                client.table("StudentAcademicProfile")
                .update(payload)
                .eq("StudentID", student_id)
                .execute()
            )
        else:
            result = (
                client.table("StudentAcademicProfile")
                .insert(payload)
                .execute()
            )

        if not result.data:
            raise HTTPException(
                status_code=403,
                detail="Academic profile could not be saved"
            )

        return result.data[0]

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to save academic profile"
        ) from None


# ============================================================
# 7. GET MY CUSTOM COURSES
# GET /academic/my-courses
# ============================================================

@router.get("/my-courses")
def get_my_custom_courses(
    client: AuthClient,
    year: int | None = None,
    semester: int | None = None
):
    student_id = get_student_id(client)

    try:
        query = (
            client.table("StudentCustomCourse")
            .select("*")
            .eq("StudentID", student_id)
        )

        if year is not None:
            query = query.eq("YearOfStudy", year)

        if semester is not None:
            query = query.eq("Semester", semester)

        result = (
            query
            .order("YearOfStudy")
            .order("Semester")
            .execute()
        )

        return result.data

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to load custom courses"
        ) from None


# ============================================================
# 8. ADD CUSTOM COURSE
# POST /academic/my-courses
# ============================================================

@router.post("/my-courses", status_code=201)
def add_my_custom_course(
    data: CustomCourseRequest,
    client: AuthClient
):
    student_id = get_student_id(client)

    payload = {
        "StudentID": student_id,
        "CourseCode": data.course_code.strip(),
        "CourseName": data.course_name.strip(),
        "CreditHours": data.credit_hours,
        "YearOfStudy": data.year_of_study,
        "Semester": data.semester,
    }
    if data.course_type is not None:
        payload["CourseType"] = data.course_type
    if data.study_type is not None:
        payload["StudyType"] = data.study_type


    try:
        result = (
            client.table("StudentCustomCourse")
            .insert(payload)
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=403,
                detail="Unable to add custom course"
            )

        return result.data[0]

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to add custom course"
        ) from None


# ============================================================
# 9. UPDATE CUSTOM COURSE
# PUT /academic/my-courses/{course_id}
# ============================================================

@router.put("/my-courses/{course_id}")
def update_my_custom_course(
    course_id: int,
    data: CustomCourseRequest,
    client: AuthClient
):
    student_id = get_student_id(client)

    payload = {
        "CourseCode": data.course_code.strip(),
        "CourseName": data.course_name.strip(),
        "CreditHours": data.credit_hours,
        "YearOfStudy": data.year_of_study,
        "Semester": data.semester,
    }
    if data.course_type is not None:
        payload["CourseType"] = data.course_type
    if data.study_type is not None:
        payload["StudyType"] = data.study_type


    try:
        result = (
            client.table("StudentCustomCourse")
            .update(payload)
            .eq("CustomCourseID", course_id)
            .eq("StudentID", student_id)
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=404,
                detail="Course not found or access denied"
            )

        return result.data[0]

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to update custom course"
        ) from None


# ============================================================
# 10. DELETE CUSTOM COURSE
# DELETE /academic/my-courses/{course_id}
# ============================================================

@router.delete("/my-courses/{course_id}")
def delete_my_custom_course(
    course_id: int,
    client: AuthClient
):
    student_id = get_student_id(client)

    try:
        result = (
            client.table("StudentCustomCourse")
            .delete()
            .eq("CustomCourseID", course_id)
            .eq("StudentID", student_id)
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=404,
                detail="Course not found or access denied"
            )

        return {
            "message": "Course deleted successfully"
        }

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to delete custom course"
        ) from None
