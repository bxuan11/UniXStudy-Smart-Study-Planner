# UniXStudy

**Smart Study Planner for University Students**

UniXStudy is a rule-based academic planning and decision-support system that helps university students manage their courses, organize study schedules, track study progress, and identify subjects requiring additional attention. It combines a student mobile application with a web-based administrator portal and a shared cloud database.

Developed by Tan Bee Xuan as a Final Year Project II at Tunku Abdul Rahman University of Management and Technology (TAR UMT), Johor Branch. For the plain-text setup guide included with the source-code submission, see [README.txt](README.txt).

## Contents

- [Project objectives](#project-objectives)
- [Key features](#key-features)
- [System architecture](#system-architecture)
- [Technology stack](#technology-stack)
- [Project structure](#project-structure)
- [Getting started](#getting-started)
- [System workflow](#system-workflow)
- [Database and security](#database-and-security)
- [Testing](#testing)
- [Troubleshooting](#troubleshooting)
- [Limitations and future improvements](#limitations-and-future-improvements)
- [Author](#author)

## Project objectives

| Objective | Description |
| --- | --- |
| 1. Study planning and scheduling | Generate structured study timetables and support automatic rescheduling of missed study tasks. |
| 2. Personalized study recommendations | Provide study guidance based on academic performance, credit hours, examination urgency, and workload. |
| 3. Academic risk evaluation | Monitor academic performance and identify high-risk subjects for early intervention. |

## Key features

### Student mobile application

| Module | Features |
| --- | --- |
| Authentication | Registration, login, session management, and logout. |
| Academic profile | University, qualification, programme, year of study, and semester selection. |
| Course selection | Programme-specific course catalogue, course search, enrolled courses, and custom courses. |
| Assessment management | Assessment scores, examination dates, and assessment reminders. |
| Academic risk | Weighted risk evaluation, Low/Medium/High classifications, early-risk rules, and insufficient-data handling. |
| Study recommendations | Personalized study-hour targets, study priorities, and adjustments based on recorded progress and missed study time. |
| Timetable | Automatic timetable preview and confirmation, manual session creation and editing, and day/week/month calendar views. |
| Focus timer | Start, pause, resume, end early, and record actual study duration. |
| Study recovery | Individual and batch Auto Adjust, suggested-slot confirmation, remaining-duration recovery, cross-week scheduling, and background recovery after the grace period. |
| Study progress | Study history, weekly progress, and course-level study insights. |
| Academic planning | GPA What-if calculator, CGPA goal, and target-grade calculation. |
| Notifications | In-app academic risk alerts, recovery notices, and read/unread status. |
| Profile | Personal and academic profile management, and appearance preferences. |

### Administrator web portal

| Module | Features |
| --- | --- |
| Dashboard | System-level overview and usage statistics. |
| Course management | University, programme, course, and programme-course association management. |
| Catalogue search | University name and supported abbreviation search, programme filtering, and course lookup. |
| Notification rules | Manage notification templates and academic alert rules. |
| User management | View and manage student account status. |
| Reports | Registration statistics, active/inactive accounts, and system usage reporting. |
| Audit log | Review recorded administrative actions. |
| Roles and permissions | Role-based access for administrators and super administrators. |

The student application is intended for personal academic planning. The administrator portal maintains system-level data and authorized administrative operations; it is not a learning management system for lecturers to enter students' grades.

## System architecture

UniXStudy uses a three-tier architecture: presentation, application, and data.

```text
Presentation layer
  Student mobile application (Flutter / Dart)
  Administrator web portal (HTML / CSS / JavaScript)
                     |
                     v
Application layer
  FastAPI REST API, authentication, and server-rendered pages
  Rule-based scheduling, study-hour recommendations, and risk evaluation
  Background study recovery and academic risk alerts
                     |
                     v
Data layer
  Supabase Auth and PostgreSQL
  Row-Level Security policies, database functions, and triggers
```

The administrator portal is served by FastAPI; it does not require a separate Node.js frontend server. The backend also runs background workers for study recovery and academic risk alerts when the required server-side configuration is available.

## Technology stack

| Layer | Technology |
| --- | --- |
| Mobile frontend | Flutter, Dart, Material Design |
| Administrator frontend | HTML, CSS, JavaScript, server-rendered web pages, AJAX |
| Backend | Python, FastAPI, Uvicorn, Pydantic |
| Database | Supabase-hosted PostgreSQL |
| Authentication | Supabase Auth, JWT bearer tokens |
| Data access | Supabase Python and Flutter clients, PostgREST, PostgreSQL RPC functions |
| Testing | Pytest, Flutter Test, Flutter Analyze, Swagger UI, Postman |
| Development | Visual Studio Code, Git, GitHub, Android SDK and ADB |

## Project structure

The following is a simplified view of the repository's main components.

```text
UniXStudy/
├── backend/
│   ├── app/
│   │   ├── main.py
│   │   ├── config.py
│   │   ├── auth.py
│   │   ├── database.py
│   │   ├── routers/
│   │   │   ├── authentication/
│   │   │   ├── academic/
│   │   │   ├── assessments/
│   │   │   ├── planner/
│   │   │   ├── reminders/
│   │   │   └── admin/
│   │   ├── services/
│   │   │   ├── planner_algorithms.py
│   │   │   ├── study_recovery.py
│   │   │   ├── academic_risk_alerts.py
│   │   │   ├── adaptive_study_risk.py
│   │   │   ├── goal_adjustments.py
│   │   │   ├── notification_templates.py
│   │   │   └── risk_sync.py
│   │   ├── templates/
│   │   └── static/
│   ├── tests/
│   ├── requirements.txt
│   └── .env.example
├── frontend/
│   ├── lib/
│   │   ├── main.dart
│   │   ├── screens/
│   │   ├── services/
│   │   ├── theme/
│   │   └── widgets/
│   ├── android/
│   ├── assets/
│   ├── test/
│   ├── pubspec.yaml
│   └── pubspec.lock
├── Start_UniXStudy.bat
├── start_unixstudy.ps1
├── README.txt
└── README.md
```

## Getting started

### 1. Prerequisites

- Python 3.10 or a compatible version supported by the installed dependencies. Git is optional when using the submitted ZIP.
- Flutter SDK compatible with the Dart SDK constraint in `frontend/pubspec.yaml`, and Android SDK/platform-tools installed and configured.
- An Android phone with USB debugging enabled, or an Android emulator.
- Access to an authorized Supabase project with the UniXStudy schema, RLS policies, required RPC functions, and account configuration already prepared.

Check the local tools:

```powershell
python --version
flutter --version
flutter doctor
adb devices
```

### 2. Clone the repository

```powershell
git clone https://github.com/bxuan11/UniXStudy-Smart-Study-Planner.git
cd UniXStudy-Smart-Study-Planner
```

For the submitted Project II ZIP, extract the archive and open the folder containing `backend/` and `frontend/` instead. The submitted source is the reference version for assessment.

### 3. Set up the backend

Run the following commands in PowerShell from the project root:

```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -m pip install pytest
# If the final requirements file omits Jinja2, install it for the web portal.
.\.venv\Scripts\python.exe -m pip install jinja2

if (-not (Test-Path .env)) {
    Copy-Item .env.example .env
}
```

Configure `backend/.env` locally. Use the existing environment template and current backend settings as the source of truth. Example variable names:

```dotenv
SUPABASE_URL=https://YOUR_PROJECT.supabase.co
SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_KEY
UNIXSTUDY_RECOVERY_SERVICE_KEY=YOUR_SERVER_ONLY_SERVICE_ROLE_KEY
CORS_ORIGINS=[]
```

Configure `SUPABASE_SERVICE_ROLE_KEY` and `ADMIN_WEB_SECRET` if required by the current backend configuration.

> Never commit a real `.env`, service-role key, admin secret, password, or JWT. The recovery service key must remain on the backend. If it is missing, the background recovery worker may be disabled.

The repository configuration alone does not provision a fresh Supabase database. For a new project, restore the authorized UniXStudy schema, policies, RPCs, and appropriate catalogue data before using the application. Do not run historical data-seeding or repair scripts blindly against an existing database.

### 4. Start the backend

From the `backend` folder:

```powershell
.\.venv\Scripts\python.exe -m uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

Keep this terminal running. Open the following URLs in your browser:

| Service | Local URL |
| --- | --- |
| Backend health | http://127.0.0.1:8000/health |
| Swagger API documentation | http://127.0.0.1:8000/docs |
| OpenAPI specification | http://127.0.0.1:8000/openapi.json |
| Administrator login | http://127.0.0.1:8000/admin/login |
| Administrator dashboard | http://127.0.0.1:8000/admin/dashboard |

Expected health response:

```json
{"status":"ok","system":"UniXStudy"}
```

The health endpoint confirms that the API is running; it does not prove database connectivity or all authenticated operations.

### 5. Start the student application

Open a second terminal in the repository root:

```powershell
cd frontend
flutter pub get
adb devices
adb reverse tcp:8000 tcp:8000
flutter run
```

For multiple connected devices, use `adb -s <device-id> reverse tcp:8000 tcp:8000` and `flutter run -d <device-id>`.

The existing physical Android development setup uses `http://127.0.0.1:8000` with ADB reverse. For an Android emulator without reverse forwarding, configure the API host as `http://10.0.2.2:8000` and ensure the backend is reachable from the emulator. Check `frontend/lib/services/auth_service.dart` and any other service-specific base URLs when changing environments. The Supabase project settings in `frontend/lib/main.dart` must match the backend project. Only a public publishable or anon key belongs in the mobile client.

### 6. Open the administrator portal

Visit [http://127.0.0.1:8000/admin/login](http://127.0.0.1:8000/admin/login) and sign in with an authorized administrator account. Admin and SuperAdmin permissions depend on the role and permission records in Supabase. Student credentials do not grant administrative privileges.

### Optional: one-click Windows launcher

The repository includes `Start_UniXStudy.bat` and `start_unixstudy.ps1`. These scripts support the original Windows/USB development setup. Before using them on another computer, check the configured ADB path and Android device ID. The manual instructions above are the portable alternative.

## System workflow

1. Set up the academic profile and select courses.
2. Record available assessment scores and examination dates.
3. Review academic risk and recommended study hours.
4. Select availability, generate a timetable preview, and confirm the plan.
5. Use the focus timer and review recorded study progress.
6. Recover unfinished study time through Auto Adjust or the background recovery worker.
7. Review study history and updated academic insights.

### Rule-based academic evaluation

The system evaluates academic risk using weighted assessment performance, examination urgency, and actual study effort. Early-risk rules can identify weak assessment performance even when the weighted risk classification alone is lower. Missing or invalid input is handled separately rather than inventing marks or examination dates.

Study-hour recommendations use course credit hours, academic performance, examination urgency, and relevant recorded study progress. Study priority helps the timetable generator allocate available time to courses requiring more attention. An updated recommendation does not automatically overwrite every confirmed timetable.

UniXStudy uses explainable rules and calculations, not a trained machine-learning or generative AI model.

### Missed-session recovery

| Situation | Intended behavior |
| --- | --- |
| Session ends with unfinished study time | Mark it as Missed and retain recorded progress. |
| Within the 48-hour grace period | Student can select Auto Adjust, review the suggested slot, and confirm. |
| Grace period expires | The backend worker attempts to find and save a suitable replacement automatically. |
| Partial study completion | Recover the remaining duration, not the original full duration. |
| No examination date or assessment score | Recovery should still be possible using available time and the bounded search rules. |
| No suitable slot | Keep recovery pending rather than inventing availability or creating conflicts. |
| Recovery succeeds | Retain the original Missed record for history, link the replacement through `RescheduledFromID`, and display the replacement in the active timetable. |

Recovery respects recorded availability, scheduling conflicts, study limits, and known examination deadlines. The backend must be running for periodic recovery; it is not an independently hosted scheduler in the local development setup. The intended active-timetable behavior is to hide the original recovered Missed slot, while retaining its database record and study history. The final automatic recovery and timetable visibility behavior must be verified against the running app and database.

## Database and security

Selected database entities:

| Area | Tables |
| --- | --- |
| Accounts and academic profiles | `Student`, `StudentAcademicProfile`, `Admin`, `Role` |
| Course catalogue | `University`, `Programme`, `Course`, `ProgrammeCourseLink`, `ProgrammeStructure`, `ProgrammeCourse`, `OfficialProgrammeCourse` |
| Academic records | `StudentCourse`, `AssessmentScore`, `RiskScore` |
| Scheduling | `StudyTimetable`, `StudySession`, `StudyRecoveryAvailability` |
| Notifications | `Notification`, `AssessmentReminder`, `StudyRecoveryNotice` |

Security mechanisms include Supabase Auth, bearer-token validation, authenticated database access, Row-Level Security (RLS), role-based administrator permissions, and server-side validation. The recovery RPC uses ownership checks and transaction-level protection against duplicate recovery. Production deployments require HTTPS, appropriate secret management, and independent verification of RLS policies and privileged operations.

### Database setup for assessment

The system requires an authorized Supabase environment. Source code alone is not a database backup. For a reproducible submission, provide the final application schema, database functions (including the current `commit_study_recovery` definition), RLS policies, triggers, and a sanitized catalogue or separate test dataset, if available. A new database also requires the corresponding Auth and administrator setup. Do not import a historical repair script as a complete schema or run seed scripts against a live database without reviewing them.

If the original hosted environment is used for assessment, provide access arrangements privately to the authorized examiner. Do not include privileged keys, real passwords, live Auth exports, or personal student records in this README or the submission archive. The environment template should contain placeholders only.

### Catalogue data provenance

The catalogue can contain university-sourced course information as well as internally generated development course options. Generated options are not verified official university curricula; internal codes and curriculum metadata distinguish their origin. Students should confirm actual subject codes, credit hours, and course requirements with their institution. Seeded account activity is test data, not evidence of real student adoption.

## Testing

Recorded local automated test results on December 11, 2026, after source-comment cleanup, before the final source-code commit (`72b7139`):

| Check | Recorded result |
| --- | --- |
| Backend Pytest | 68 passed |
| Flutter Test | 8 passed |
| Flutter Analyze | No issues found |

These results were recorded in the local terminal. They are not a live CI status; rerun the checks after changing the source code.

Run backend checks:

```powershell
cd backend
.\.venv\Scripts\python.exe -m compileall -q app
.\.venv\Scripts\python.exe -m pytest -q
```

Run frontend checks from the repository root:

```powershell
cd frontend
flutter analyze --no-pub
flutter test --no-pub
```

The automated tests cover academic risk, early-risk rules, study-hour recommendations, timetable constraints, GPA calculations, remaining-duration recovery, optional exam dates, and student goal isolation. They do not independently prove all Android screens, live database writes, RLS policies, notification delivery, or administrator browser interactions. Perform separate end-to-end checks using authorized test accounts before release.

## Troubleshooting

| Issue | What to check |
| --- | --- |
| Backend does not start | Python environment, installed requirements, and local `.env` configuration. |
| App cannot connect to API | Backend health, USB debugging, `adb devices`, ADB reverse, and API base URL. |
| Login or database operations fail | Matching Supabase project settings, account status, JWT session, and RLS policies. |
| Automatic recovery remains pending | Worker startup logs, server-only recovery key, saved availability, examination deadlines, and recovery RPC configuration. |
| Recovered session still appears in the old calendar slot | Confirm the replacement's `RescheduledFromID`, refresh the timetable, and verify the active-schedule filtering across weeks. |
| Admin login fails | Authorized admin account, active status, role assignment, and server-side secret configuration. |

## Limitations and future improvements

- Expand and verify programme-specific course catalogues using official university sources.
- Extend end-to-end testing for mobile and administrator web workflows.
- Strengthen deployment monitoring and background worker reliability.
- Evaluate recommendation and risk-assessment effectiveness with real user studies.
- Extend platform compatibility and accessibility testing.

## Submission contents

The system archive should contain the backend and Flutter source, administrator templates and static assets, dependency manifests, test files, startup scripts, and `README.txt`. This Markdown README provides the extended repository documentation. Include a sanitized database setup or separate setup instructions if available. Generated build caches, Python virtual environments, local secrets, patch backups, and personal data are not required for source-code assessment. The Project II portfolio, A1 poster, and Form 4 are separate assessment deliverables.

## Author

**Tan Bee Xuan**  
Bachelor of Information Technology (Honours) (Software Systems Development)  
Tunku Abdul Rahman University of Management and Technology (TAR UMT)  
Final Year Project — UniXStudy: Smart Study Planner for University Students

GitHub: [bxuan11](https://github.com/bxuan11)

## License

Refer to the repository license, if present, and applicable university project requirements before redistributing the source or data.
