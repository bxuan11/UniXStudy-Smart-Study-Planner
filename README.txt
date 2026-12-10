UniXStudy: Smart Study Planner for University Students

Author: Tan Bee Xuan
Programme: Bachelor of Information Technology (Honours) (Software Systems Development)
Institution: Tunku Abdul Rahman University of Management and Technology (TAR UMT), Johor Branch
Project: Final Year Project II


1. PROJECT OVERVIEW

UniXStudy is a study planning system designed to help university students organize their academic workload, manage study schedules, monitor study progress, and identify courses that require additional attention. The system consists of a student mobile application, an administrator web portal, a FastAPI backend, and a Supabase database.

Study-hour recommendations, timetable generation, academic risk evaluation, and study recovery are based on predefined rules and calculations rather than machine learning or generative AI.

The three main project objectives are to:
- Generate study timetables and support rescheduling of missed study sessions.
- Provide personalized study-hour recommendations based on academic information.
- Evaluate academic risk and provide early warnings for courses requiring attention.


2. SYSTEM FEATURES

Student mobile application:
- Student registration, login, password recovery, and profile management.
- Academic profile setup and programme-specific course selection.
- Assessment score management and examination reminders.
- Study-hour recommendations and academic risk evaluation.
- Automatic timetable generation and manual study session management.
- Daily, weekly, and monthly timetable views.
- Focus timer and study duration tracking.
- Individual and batch Auto Adjust for missed study sessions.
- Study progress, academic insights, GPA What-if analysis, and CGPA goal setting.
- Notifications and reminders.

Administrator web portal:
- Dashboard and system usage statistics.
- University, programme, and course catalogue management.
- Student account management.
- Notification template management.
- Reports and audit logs.
- Administrator roles and permissions.


3. TECHNOLOGIES USED

Mobile application: Flutter and Dart
Administrator web portal: HTML, CSS, and JavaScript
Backend: Python, FastAPI, and Uvicorn
Database: PostgreSQL hosted on Supabase
Authentication: Supabase Auth and JWT
Testing: Pytest, Flutter Test, Flutter Analyze, and Postman
Development tools: Visual Studio Code, Git, and Android SDK


4. PROJECT STRUCTURE

backend/app/            Backend source code and API routes
backend/app/services/   Scheduling, risk evaluation, and recovery logic
backend/app/templates/  Administrator web templates
backend/app/static/     Administrator CSS, JavaScript, and assets
backend/tests/          Backend automated tests
backend/requirements.txt
backend/.env.example    Environment configuration template
frontend/lib/           Flutter application source code
frontend/android/       Android configuration
frontend/assets/        Application assets
frontend/test/          Flutter automated tests
frontend/pubspec.yaml   Flutter dependencies
frontend/pubspec.lock   Resolved Flutter dependencies
Start_UniXStudy.bat     Windows startup launcher
start_unixstudy.ps1     Windows startup script
README.txt              System setup and usage instructions


5. SYSTEM REQUIREMENTS

- Python and pip (a version compatible with backend/requirements.txt).
- Flutter SDK compatible with frontend/pubspec.yaml.
- Android SDK and ADB (Android platform-tools).
- Android phone with USB debugging enabled, or a configured Android emulator.
- Internet connection and authorized access to the UniXStudy Supabase database.
- PowerShell for the Windows commands below.

Extract the submitted source code archive and open the folder containing the backend and frontend directories.


6. BACKEND INSTALLATION AND SETUP

Open PowerShell in the project root and execute:

    cd backend
    python -m venv .venv
    .\.venv\Scripts\python.exe -m pip install -r requirements.txt
    .\.venv\Scripts\python.exe -m pip install jinja2 pytest

If backend/.env does not exist, create it using:

    Copy-Item .env.example .env

Configure the environment variables in backend/.env using the authorized Supabase project settings. Use backend/.env.example and backend/app/config.py for the required configuration.

The main settings include:

    SUPABASE_URL=https://your-project.supabase.co
    SUPABASE_ANON_KEY=your-public-anon-key
    UNIXSTUDY_RECOVERY_SERVICE_KEY=your-server-only-service-role-key
    CORS_ORIGINS=[]

Configure SUPABASE_SERVICE_ROLE_KEY and ADMIN_WEB_SECRET if required by the backend configuration. The values above are placeholders, not working credentials.

The Supabase project must have the required tables, relationships, Row-Level Security policies, triggers, database functions, and authorized accounts configured. For a new database, restore the corresponding database setup before running the application. The source code does not automatically create the complete database.

Start the backend from the backend folder:

    .\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000

Keep this terminal running while using the system.

Backend health check: http://127.0.0.1:8000/health
API documentation:    http://127.0.0.1:8000/docs

A successful health response indicates that the API is running. Database operations and login should be checked separately.


7. STUDENT MOBILE APPLICATION SETUP

Connect an Android phone to the computer using a USB cable. Enable USB debugging and authorize the connection when prompted.

Open a second PowerShell terminal in the project root and execute:

    cd frontend
    flutter pub get
    adb devices
    adb reverse tcp:8000 tcp:8000
    flutter run

The application uses the local backend at http://127.0.0.1:8000 through ADB reverse. For multiple connected devices, select the appropriate device using adb -s <device-id> and flutter run -d <device-id>.

For an emulator without ADB reverse, the backend address may need to be changed to http://10.0.2.2:8000. Check the API URL in frontend/lib/services/auth_service.dart and any other service-specific URLs. The public Supabase configuration in frontend/lib/main.dart must correspond to the authorized database project.

The Windows launcher can also be used with the original development setup. Its ADB path and device ID may need to be adjusted on another computer.


8. ADMINISTRATOR WEB PORTAL SETUP

With the backend running, open the following URL in a browser:

    http://127.0.0.1:8000/admin/login

Sign in using an authorized administrator account. The dashboard and available management functions depend on the assigned role and permissions.

The administrator portal is served by FastAPI and does not require a separate frontend server.


9. SYSTEM USAGE

Student workflow:
1. Register or log in to the mobile application.
2. Complete the academic profile and select courses.
3. Enter assessment scores and examination dates where available.
4. Review study-hour recommendations and academic risk information.
5. Select available study time, generate a timetable, and confirm it.
6. Start study sessions using the focus timer and review recorded progress.
7. Use Auto Adjust for missed sessions when required.

Study recovery:
The system is designed to provide a 48-hour grace period after a session is missed. During this period, the student can use Auto Adjust and confirm a suggested replacement slot. After the grace period, the backend worker attempts automatic recovery. Only the remaining study duration is recovered. Scheduling conflicts and known examination deadlines are considered. If a suitable slot cannot be found, the recovery remains pending.

After successful recovery, the original missed record is retained for study history and risk evaluation. The active timetable is intended to display the replacement session rather than the recovered original slot. The backend must remain running with the required recovery configuration for automatic recovery to operate. Verify this workflow against the configured database.


10. TESTING

The following results were recorded locally after the final source-comment cleanup:

    Backend automated tests: 68 passed
    Flutter automated tests: 8 passed
    Flutter Analyze: No issues found

To repeat the backend tests from the project root:

    cd backend
    .\.venv\Scripts\python.exe -m pytest -q

To repeat the frontend checks from the project root:

    cd frontend
    flutter analyze --no-pub
    flutter test --no-pub

Automated tests do not replace end-to-end checks of the mobile application, administrator portal, database policies, and background recovery.


11. DATABASE AND CONFIGURATION NOTES

The system uses Supabase Auth, Row-Level Security, authenticated API requests, and role-based administrator access. Real environment credentials, service-role keys, passwords, and personal student records must not be included in the source code archive or public repository. Obtain authorized database access separately if needed for assessment.

The course catalogue includes university-sourced information and internally generated development course options. Generated options are not verified official university curricula. Students should verify course codes, credit hours, and requirements with their institution. Seeded account activity is test data.


12. TROUBLESHOOTING

Backend fails to start:
Check the Python environment, installed dependencies, and backend/.env.

Mobile application cannot connect:
Check the backend health URL, USB debugging, ADB reverse, and API address.

Login fails:
Check the Supabase project configuration, account status, and permissions.

Automatic recovery does not run:
Check the recovery worker logs, service-role configuration, database recovery function, and available study slots.


13. SOURCE CODE REPOSITORY

https://github.com/bxuan11/UniXStudy-Smart-Study-Planner

The submitted archive contains the source code for Project II assessment. Use the submitted version as the reference for evaluation.
