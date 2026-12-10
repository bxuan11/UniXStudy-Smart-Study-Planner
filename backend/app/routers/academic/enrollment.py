

from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException
from postgrest.exceptions import APIError
from pydantic import BaseModel, Field
from supabase import Client

from app.auth import get_authenticated_supabase
from app.routers.academic.academic import get_student_id
from app.routers.academic.official_course_outlines import normalise, outline_courses


router = APIRouter(
    prefix="/enrollment",
    tags=["Course Enrollment"]
)

AuthClient = Annotated[
    Client,
    Depends(get_authenticated_supabase)
]


class EnrollmentRequest(BaseModel):
    course_id: int = Field(gt=0)
    semester: str = Field(min_length=1, max_length=50)
    enrollment_type: str = Field(
        default="Core",
        min_length=1,
        max_length=50
    )
    study_type: str | None = Field(default=None, max_length=20)


def is_mpu_course(course):
    return str(course.get("CourseCode") or "").strip().upper().startswith("MPU")


def enrollment_classification(enrollment_type, study_type=None):
    # Keep legacy Resit/Repeat clients working; their course category is unknown.
    kind = enrollment_type.strip().title()
    if kind in ("Core", "Elective"):
        attempt = "Normal" if study_type is None else study_type.strip().title()
        if attempt in ("Normal", "Resit", "Repeat"):
            return kind, kind, attempt
    elif kind in ("Resit", "Repeat") and study_type is None:
        return kind, None, kind
    raise HTTPException(422, "Choose Core or Elective and Normal, Resit or Repeat")



# Scope all selectable master courses to the authenticated student's programme.
# Read every mapped year/semester and version; do not fall back to Course.
def _pages(client, table, columns, order, filters=None, in_filter=None):
    offset = 0
    rows = []
    while True:
        q = client.table(table).select(columns, count="exact")
        for key, value in (filters or {}).items():
            q = q.eq(key, value)
        if in_filter is not None:
            q = q.in_(in_filter[0], in_filter[1])
        q = q.order(order)
        if table == "ProgrammeCourse":
            q = q.order("StructureID")
        result = q.range(offset, offset + 199).execute()
        page = result.data or []
        rows.extend(page)
        if not page or (result.count is not None and len(rows) >= result.count):
            return rows
        offset += len(page)


def _chunks(values, size=100):
    for i in range(0, len(values), size):
        yield values[i:i + size]


def _programme_courses(client, student_id):
    profile = (client.table("StudentAcademicProfile")
               .select("ProgrammeID,CurriculumVersion")
               .eq("StudentID", student_id).limit(1).execute().data or [])
    if not profile or not profile[0].get("ProgrammeID"):
        return [], None
    programme_id = profile[0]["ProgrammeID"]
    structures = _pages(client, "ProgrammeStructure", "StructureID,CurriculumVersion",
                        "StructureID", {"ProgrammeID": programme_id})
    # Prefer the saved curriculum if it has mappings; otherwise use the same
    # programme's other structures. Never mix in another programme.
    preferred = profile[0].get("CurriculumVersion")
    selected = [r for r in structures if r.get("CurriculumVersion") == preferred] if preferred else []
    def collect(items):
        types = {}
        ids = sorted({r["StructureID"] for r in items})
        for batch in _chunks(ids):
            for row in _pages(client, "ProgrammeCourse", "StructureID,CourseID,CourseType",
                              "CourseID", in_filter=("StructureID", batch)):
                types.setdefault(row["CourseID"], set()).add(row.get("CourseType"))
        return types
    types = collect(selected)
    # User requests the complete programme catalogue, not a semester list.
    # Include all versions, without duplicates; prefer saved version categories.
    all_types = collect(structures) if len(selected) != len(structures) else types
    for course_id, categories in all_types.items():
        types.setdefault(course_id, categories)
    rows = []
    for batch in _chunks(sorted(types)):
        for course in _pages(client, "Course", "CourseID,CourseCode,CourseName,CreditHours",
                             "CourseID", {"Trash": False}, ("CourseID", batch)):
            categories = types[course["CourseID"]]
            category = next(iter(categories)) if len(categories) == 1 else None
            # Retain the existing MPU exclusion policy in the uploaded source.
            if is_mpu_course(course) or categories == {"MPU"}:
                continue
            rows.append({**course, "CourseType": category})
    return rows, programme_id


@router.get("/available-courses")
def get_available_courses(client: AuthClient, include_outline: bool = False):
    student_id = get_student_id(client)
    try:
        rows, programme_id = _programme_courses(client, student_id)
        if programme_id is None:
            return []
        
        # Public academic catalogue, scoped to the authenticated student's exact ProgrammeID.
        # Unknown code/credit/semester stays unknown; no unrelated CourseID is assigned.
        if include_outline:
            verified = _pages(client, "OfficialProgrammeCourse",
                              "OfficialProgrammeCourseID,CourseName,CourseCode,CreditHours,CourseType,SourceURL,YearOfStudy,Semester",
                              "OfficialProgrammeCourseID", {"ProgrammeID": programme_id})
            existing_names = {normalise(row.get("CourseName")) for row in rows}
            for item in verified:
                if item.get("CourseType") == "MPU" or is_mpu_course(item):
                    continue
                name = normalise(item.get("CourseName"))
                if not name or name in existing_names:
                    continue
                rows.append({**item, "CourseID": None, "RequiresCourseDetails": True})
                existing_names.add(name)
        programme = (client.table("Programme").select("ProgrammeName,UniversityID")
                     .eq("ProgrammeID", programme_id).limit(1).execute().data or []) if include_outline else []
        if programme:
            university = (client.table("University").select("UniversityName")
                          .eq("UniversityID", programme[0]["UniversityID"])
                          .limit(1).execute().data or [])
            if university:
                existing = {normalise(row.get("CourseName")) for row in rows}
                rows.extend(row for row in outline_courses(university[0]["UniversityName"],
                                                            programme[0]["ProgrammeName"])
                            if normalise(row["CourseName"]) not in existing)
        return sorted(rows, key=lambda row: (str(row.get("CourseName") or "").casefold(),
                                             str(row.get("CourseCode") or "")))
    except APIError:
        raise HTTPException(503, "Unable to load programme courses") from None



class OutlineEnrollmentRequest(BaseModel):
    course_name: str = Field(min_length=1, max_length=200)
    course_code: str | None = Field(default=None, max_length=50)
    credit_hours: int | None = Field(default=None, ge=0, le=30)
    enrollment_type: str = Field(min_length=1, max_length=50)
    study_type: str = Field(default="Normal", max_length=20)


@router.post("/official-outline-enrollment", status_code=201)
def enroll_official_outline(data: OutlineEnrollmentRequest, client: AuthClient):
    get_student_id(client)
    _, category, attempt = enrollment_classification(data.enrollment_type, data.study_type)
    if category is None:
        raise HTTPException(422, "Choose Core or Elective")
    # RPC checks auth.uid(), current programme, official course and duplicates,
    # and creates the master record + enrolment in a single database transaction.
    try:
        result = client.rpc("enrol_official_outline_v1", {
            "p_name": data.course_name.strip(),
            "p_code": data.course_code,
            "p_credits": data.credit_hours,
            "p_category": category,
            "p_attempt": attempt,
        }).execute()
    except APIError as exc:
        if str(getattr(exc, "code", "")) == "P0001":
            raise HTTPException(422, str(exc.message)) from None
        if str(getattr(exc, "code", "")) == "23505":
            raise HTTPException(409, "Course already exists; refresh your courses") from None
        raise HTTPException(503, "Unable to enrol official course. Check catalogue setup") from None
    if not isinstance(result.data, dict) or not result.data.get("StudentCourseID"):
        raise HTTPException(503, "Enrolment response could not be verified; refresh My Courses")
    return result.data


@router.get("/my-courses")
def get_enrolled_courses(client: AuthClient):
    student_id = get_student_id(client)

    try:
        enrollment_result = (
            client.table("StudentCourse")
            .select(
                "StudentCourseID,StudentID,CourseID,CreditHoursOverride,"
                "Semester,EnrollmentType,CourseType,StudyType,ExamDate,"
                "ReminderSet"
            )
            .eq("StudentID", student_id)
            .order("StudentCourseID")
            .execute()
        )

        enrollments = enrollment_result.data or []

        if not enrollments:
            return []

        course_ids = list({
            row["CourseID"]
            for row in enrollments
        })

        course_result = (
            client.table("Course")
            .select(
                "CourseID,CourseCode,"
                "CourseName,CreditHours"
            )
            .in_("CourseID", course_ids)
            .execute()
        )

        course_map = {
            row["CourseID"]: row
            for row in (course_result.data or [])
        }

        return [
            {
                **row,
                "Course": (None if course_map.get(row["CourseID"]) is None else {**course_map[row["CourseID"]], **({"CreditHours": row["CreditHoursOverride"]} if row.get("CreditHoursOverride") is not None else {})})
            }
            for row in enrollments
        ]

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to load enrolled courses"
        ) from None


@router.post("/my-courses", status_code=201)
def enroll_course(
    data: EnrollmentRequest,
    client: AuthClient
):
    student_id = get_student_id(client)

    semester = data.semester.strip()
    enrollment_type = data.enrollment_type.strip()

    if not semester or not enrollment_type:
        raise HTTPException(
            status_code=422,
            detail="Semester and enrollment type are required"
        )

    enrollment_type, course_type, study_type = enrollment_classification(
        enrollment_type, data.study_type
    )

    try:
        course_result = (
            client.table("Course")
            .select("CourseID,CourseCode")
            .eq("CourseID", data.course_id)
            .eq("Trash", False)
            .limit(1)
            .execute()
        )

        if not course_result.data:
            raise HTTPException(
                status_code=404,
                detail="Active course not found"
            )

        if is_mpu_course(course_result.data[0]):
            raise HTTPException(422, "MPU courses are excluded from new study-plan enrollments")

        allowed, _ = _programme_courses(client, student_id)
        if not any(row["CourseID"] == data.course_id for row in allowed):
            raise HTTPException(422, "Course is not available for your programme. Add a custom course instead.")

        existing = (
            client.table("StudentCourse")
            .select("StudentCourseID")
            .eq("StudentID", student_id)
            .eq("CourseID", data.course_id)
            .eq("Semester", semester)
            .limit(1)
            .execute()
        )

        if existing.data:
            raise HTTPException(
                status_code=409,
                detail="Course already enrolled for this semester"
            )

        result = (
            client.table("StudentCourse")
            .insert({
                "StudentID": student_id,
                "CourseID": data.course_id,
                "Semester": semester,
                "EnrollmentType": enrollment_type,
                "CourseType": course_type,
                "StudyType": study_type
            })
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=403,
                detail="Unable to enroll in course"
            )

        return result.data[0]

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to enroll in course"
        ) from None


@router.delete("/my-courses/{student_course_id}")
def delete_enrollment(
    student_course_id: int,
    client: AuthClient
):
    student_id = get_student_id(client)

    try:
        enrollment = (
            client.table("StudentCourse")
            .select("StudentCourseID")
            .eq("StudentCourseID", student_course_id)
            .eq("StudentID", student_id)
            .limit(1)
            .execute()
        )

        if not enrollment.data:
            raise HTTPException(
                status_code=404,
                detail="Enrollment not found or access denied"
            )

        scores = (
            client.table("AssessmentScore")
            .select("ScoreID")
            .eq("StudentCourseID", student_course_id)
            .limit(1)
            .execute()
        )

        if scores.data:
            raise HTTPException(
                status_code=409,
                detail=(
                    "This course has assessment scores. "
                    "Enrollment cannot be deleted."
                )
            )

        result = (
            client.table("StudentCourse")
            .delete()
            .eq("StudentCourseID", student_course_id)
            .eq("StudentID", student_id)
            .execute()
        )

        if not result.data:
            raise HTTPException(
                status_code=404,
                detail="Enrollment not found or access denied"
            )

        return {
            "message": "Enrollment deleted successfully"
        }

    except APIError:
        raise HTTPException(
            status_code=503,
            detail="Unable to delete enrollment"
        ) from None



class EnrolledDetailsUpdate(BaseModel):
    credit_hours: int = Field(ge=1, le=30)
    course_type: str
    study_type: str


@router.patch("/my-courses/{student_course_id}/details")
def update_enrolled_details(student_course_id: int, data: EnrolledDetailsUpdate, client: AuthClient):
    student_id = get_student_id(client)
    if data.course_type not in ("Core", "Elective") or data.study_type not in ("Normal", "Resit", "Repeat"):
        raise HTTPException(422, "Choose a valid course and study type")
    try:
        custom = (client.table("StudentCustomCourse").select("CustomCourseID")
                  .eq("StudentID", student_id).eq("StudentCourseID", student_course_id).limit(1).execute()).data or []
        if custom:
            raise HTTPException(409, "Edit this course through Custom Courses")
        result = (client.table("StudentCourse").update({
            "CreditHoursOverride": data.credit_hours,
            "CourseType": data.course_type,
            "StudyType": data.study_type,
            "EnrollmentType": data.course_type,
        }).eq("StudentID", student_id).eq("StudentCourseID", student_course_id).execute())
        if not result.data:
            raise HTTPException(404, "Enrolment not found or access denied")
        return result.data[0]
    except APIError:
        raise HTTPException(503, "Unable to update course details") from None
