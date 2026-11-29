
import os
import re
import time
import sqlite3
import hashlib

from pathlib import Path
from contextlib import contextmanager
from fastapi import HTTPException
from supabase import create_client, ClientOptions
from app.config import get_settings

MAX_ATTEMPTS = 5
LOCK_SECONDS = 60
ATTEMPT_WINDOW_SECONDS = 900
IDLE_SECONDS = 1800

STATE_DIR = Path.home() / ".unixstudy"
STATE_DIR.mkdir(parents=True, exist_ok=True)

STATE_FILE = STATE_DIR / "admin_security.sqlite3"


@contextmanager
def storage():

    conn = sqlite3.connect(STATE_FILE, timeout=15)

    conn.row_factory = sqlite3.Row

    try:

        conn.executescript("""
            CREATE TABLE IF NOT EXISTS login_attempts (
                account_key TEXT PRIMARY KEY,
                attempts INTEGER NOT NULL,
                started_at REAL NOT NULL,
                locked_until REAL NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS admin_security (
                auth_id TEXT PRIMARY KEY,
                must_change INTEGER NOT NULL DEFAULT 0,
                last_login REAL,
                previous_login REAL
            );

            CREATE TABLE IF NOT EXISTS login_events (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_key TEXT NOT NULL,
                action TEXT NOT NULL,
                timestamp REAL NOT NULL
            );
        """)

        yield conn

        conn.commit()

    finally:

        conn.close()


def service_client():

    key = (
        os.environ.get("UNIXSTUDY_RECOVERY_SERVICE_KEY")
        or os.environ.get("SUPABASE_SERVICE_ROLE_KEY")
    )

    if not key:

        raise HTTPException(
            503,
            "Administrator security service unavailable."
        )

    return create_client(
        get_settings().supabase_url,
        key,
        options=ClientOptions(
            persist_session=False,
            auto_refresh_token=False
        )
    )


def validate_email(value):

    email = (value or "").strip()

    if not email:
        return "Email address is required."

    if re.search(r"\s", email):
        return "Remove spaces from email address."

    if email.count("@") == 0:
        return "Missing '@' symbol."

    if email.count("@") > 1:
        return "Use only one '@' symbol."

    username, domain = email.split("@")

    if not username:
        return "Enter a username before '@'."

    if not domain:
        return "Enter a domain after '@'."

    if domain.startswith("."):
        return "Enter a domain name before the dot."

    if "." not in domain:
        return "Add a domain extension (e.g. .com)."

    if domain.endswith("."):
        return "Enter an extension after '.'."

    pattern = (
        r"[A-Za-z0-9.!#$%&'*+/=?^_\x60\x7B\x7C\x7D~-]+"
        r"@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+"
    )

    if not re.fullmatch(pattern, email):
        return "Check your email address format."

    if len(email) > 254:
        return "Email address is too long."

    return None


def account_key(email):

    return hashlib.sha256(
        email.strip().lower().encode("utf-8")
    ).hexdigest()


def check_attempts(email):

    seconds = remaining_lock_seconds(email)

    if seconds > 0:

        raise HTTPException(
            429,
            "Too many failed login attempts. Please wait.",
            headers={"Retry-After": str(seconds)}
        )


def record_failure(email):

    key = account_key(email)
    now = time.time()

    with storage() as conn:

        conn.execute("BEGIN IMMEDIATE")

        row = conn.execute(
            "SELECT * FROM login_attempts WHERE account_key=?",
            (key,)
        ).fetchone()

        count = 1
        started = now

        if row and row["locked_until"] > now:
            return 0

        if row and not row["locked_until"] and now-row["started_at"] < ATTEMPT_WINDOW_SECONDS:

            count = row["attempts"] + 1
            started = row["started_at"]

        locked = (
            now + LOCK_SECONDS
            if count >= MAX_ATTEMPTS else 0
        )

        conn.execute("""
            INSERT INTO login_attempts
            VALUES (?, ?, ?, ?)
            ON CONFLICT(account_key) DO UPDATE SET
                attempts=excluded.attempts,
                started_at=excluded.started_at,
                locked_until=excluded.locked_until
        """, (key, count, started, locked))

    return max(0, MAX_ATTEMPTS-count)


def mark_new_admin(auth_id):

    with storage() as conn:

        conn.execute("""
            INSERT INTO admin_security(auth_id,must_change)
            VALUES (?,1)
            ON CONFLICT(auth_id) DO UPDATE SET
                must_change=1
        """, (str(auth_id),))


def must_change_password(auth_id):

    with storage() as conn:

        row = conn.execute("""
            SELECT must_change FROM admin_security
            WHERE auth_id=?
        """, (str(auth_id),)).fetchone()

    return bool(row and row["must_change"])


def password_changed(auth_id):

    with storage() as conn:

        conn.execute("""
            UPDATE admin_security
            SET must_change=0
            WHERE auth_id=?
        """, (str(auth_id),))


def record_success(email, auth_id):

    with storage() as conn:

        conn.execute(
            "DELETE FROM login_attempts WHERE account_key=?",
            (account_key(email),)
        )

        conn.execute("""
            INSERT INTO admin_security(auth_id,last_login)
            VALUES (?,?)
            ON CONFLICT(auth_id) DO UPDATE SET
                previous_login=admin_security.last_login,
                last_login=excluded.last_login
        """, (str(auth_id),time.time()))


def login_information(auth_id):

    with storage() as conn:

        row = conn.execute("""
            SELECT last_login,previous_login
            FROM admin_security
            WHERE auth_id=?
        """, (str(auth_id),)).fetchone()

    return dict(row) if row else {
        "last_login":None,
        "previous_login":None
    }


def audit_login(email, action, admin=None):

    # No passwords, tokens or service keys in logs.

    with storage() as conn:

        conn.execute("""
            INSERT INTO login_events(
                account_key,action,timestamp
            )
            VALUES (?,?,?)
        """, (account_key(email),action,time.time()))

    if admin is None:
        return

    try:

        service_client().table("AuditLog").insert({
            "AdminID":admin["AdminID"],
            "AdminName":admin["FullName"],
            "ActionType":action,
            "AffectedRecord":"Administrator Authentication",
            "Details":{"message":action}
        }).execute()

    except Exception as exc:

        print(
            "[ADMIN SECURITY] Remote audit unavailable:",
            type(exc).__name__,
            flush=True
        )


def verify_live_admin(token):

    from app.database import get_supabase_client

    user = (
        get_supabase_client()
        .auth.get_user(token)
        .user
    )

    if not user:

        raise HTTPException(
            401,"Session expired."
        )

    client = get_supabase_client(token)

    rows = (
        client.table("Admin")
        .select(
            "AdminID,AuthUserID,FullName,Email,RoleID,IsActive"
        )
        .eq("AuthUserID",str(user.id))
        .limit(1)
        .execute().data or []
    )

    if not rows or not rows[0]["IsActive"]:

        raise HTTPException(
            403,"Administrator access is unavailable."
        )

    admin = rows[0]

    roles = (
        client.table("Role")
        .select("RoleName,PermittedModules")
        .eq("RoleID",admin["RoleID"])
        .limit(1)
        .execute().data or []
    )

    if not roles:

        raise HTTPException(
            403,"Administrator role unavailable."
        )

    return admin,roles[0]


def remaining_lock_seconds(email):

    import math

    with storage() as conn:

        row = conn.execute(
            "SELECT locked_until FROM login_attempts "
            "WHERE account_key=?",
            (account_key(email),)
        ).fetchone()

    if not row:
        return 0

    return max(
        0,
        math.ceil(row["locked_until"] - time.time())
    )
