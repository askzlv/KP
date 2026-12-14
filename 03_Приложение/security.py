# -*- coding: utf-8 -*-
from __future__ import annotations

import hashlib
import hmac
import logging
import secrets
import threading
import time
import uuid
from datetime import datetime, timedelta, timezone
from functools import wraps
from typing import Any, Callable, Iterable

import bcrypt
import jwt
from flask import g, jsonify, redirect, request, session, url_for

from db import execute, json_dumps, query, query_one
from errors import AppError, is_api

logger = logging.getLogger(__name__)

_LOGIN_ATTEMPTS: dict[str, list[float]] = {}
_LOGIN_LOCK = threading.Lock()


# ---------------------------------------------------------------------------
# Пароли
# ---------------------------------------------------------------------------

def hash_password(password: str) -> tuple[bytes, bytes, str, int | None]:
    if len(password) < 8:
        raise AppError("Пароль должен содержать не менее 8 символов.", 400, "WEAK_PASSWORD")
    password_hash = bcrypt.hashpw(password.encode("utf-8"), bcrypt.gensalt(rounds=12))
    return password_hash, b"", "bcrypt", None


def verify_password(
    password: str,
    password_hash: bytes | None,
    password_salt: bytes | None,
    algorithm: str | None,
) -> bool:
    if not password_hash:
        return False
    algorithm = (algorithm or "SHA2_256").lower()
    try:
        if algorithm == "bcrypt":
            return bcrypt.checkpw(password.encode("utf-8"), bytes(password_hash))
        if algorithm in {"sha2_256", "sha256"}:
            salt = bytes(password_salt or b"")
            digest = hashlib.sha256(password.encode("utf-16-le") + salt).digest()
            return hmac.compare_digest(digest, bytes(password_hash))
    except (ValueError, TypeError):
        return False
    return False


# ---------------------------------------------------------------------------
# Пользователи и права
# ---------------------------------------------------------------------------

USER_SELECT = """
    SELECT
        u.UserID, u.Username, u.RoleID, r.RoleCode, r.RoleName, u.EmployeeID,
        u.ClientID, u.IsActive, u.CreatedAt, u.LastLoginAt,
        u.PasswordHash, u.PasswordSalt, u.PasswordAlgorithm, u.PasswordIterations,
        u.FailedLoginCount, u.LockedUntil,
        dbo.fn_EmployeeFullName(u.EmployeeID) AS EmployeeName,
        c.LastName AS ClientLastName, c.FirstName AS ClientFirstName,
        c.MiddleName AS ClientMiddleName, c.Phone AS ClientPhone,
        c.Email AS ClientEmail
    FROM dbo.Users AS u
        INNER JOIN dbo.Roles AS r ON r.RoleID = u.RoleID
        LEFT JOIN dbo.Employees AS e ON e.EmployeeID = u.EmployeeID
        LEFT JOIN dbo.Clients AS c ON c.ClientID = u.ClientID
"""


def _decorate_user(row: dict[str, Any] | None) -> dict[str, Any] | None:
    if not row:
        return None
    if row.get("EmployeeName"):
        display_name = row["EmployeeName"]
    elif row.get("ClientLastName"):
        display_name = " ".join(
            part for part in (row.get("ClientLastName"), row.get("ClientFirstName"), row.get("ClientMiddleName")) if part
        )
    else:
        display_name = row.get("Username") or "Пользователь"
    row["DisplayName"] = display_name
    row["Initials"] = "".join(part[0] for part in display_name.split()[:2]).upper()
    return row


def get_user_by_id(user_id: int) -> dict[str, Any] | None:
    return _decorate_user(query_one(USER_SELECT + " WHERE u.UserID = ?", (user_id,)))


def get_user_by_username(username: str) -> dict[str, Any] | None:
    return _decorate_user(query_one(USER_SELECT + " WHERE u.Username = ?", (username,)))


def get_permissions(role_id: int) -> set[str]:
    rows = query(
        """
        SELECT p.Code
        FROM dbo.RolePermissions AS rp
            INNER JOIN dbo.Permissions AS p ON p.PermissionID = rp.PermissionID
        WHERE rp.RoleID = ?
        """,
        (role_id,),
    )
    return {row["Code"] for row in rows}


def ensure_permissions(user: dict[str, Any] | None = None) -> set[str]:
    user = user or g.get("user")
    if not user:
        return set()
    permissions = getattr(g, "permissions", None)
    if permissions is None:
        permissions = get_permissions(user["RoleID"])
        g.permissions = permissions
    return permissions


def has_permission(code: str, user: dict[str, Any] | None = None) -> bool:
    user = user or g.get("user")
    if not user:
        return False
    if user.get("RoleCode") == "DB_ADMIN":
        return True
    return code in ensure_permissions(user)


def load_logged_in_user() -> None:
    user_id = session.get("user_id")
    if not user_id:
        return
    user = get_user_by_id(int(user_id))
    if not user or not user.get("IsActive"):
        session.clear()
        return
    g.user = user
    g.permissions = get_permissions(user["RoleID"])


def login_user(user: dict[str, Any]) -> None:
    session.clear()
    session["user_id"] = user["UserID"]
    session["role"] = user["RoleName"]
    session["role_code"] = user["RoleCode"]
    session["display_name"] = user["DisplayName"]
    session["client_id"] = user.get("ClientID")
    session.permanent = True
    session["_csrf_token"] = secrets.token_urlsafe(32)
    g.user = user
    g.permissions = get_permissions(user["RoleID"])


def logout_user() -> None:
    session.clear()


def login_required(view: Callable[..., Any]) -> Callable[..., Any]:
    @wraps(view)
    def wrapped(*args: Any, **kwargs: Any) -> Any:
        if not g.get("user"):
            if is_api():
                raise AppError("Требуется авторизация.", 401, "UNAUTHORIZED")
            return redirect(url_for("auth.login", next=request.full_path))
        return view(*args, **kwargs)

    return wrapped


def permission_required(permission: str) -> Callable[[Callable[..., Any]], Callable[..., Any]]:
    def decorator(view: Callable[..., Any]) -> Callable[..., Any]:
        @wraps(view)
        def wrapped(*args: Any, **kwargs: Any) -> Any:
            if not g.get("user"):
                if is_api():
                    raise AppError("Требуется авторизация.", 401, "UNAUTHORIZED")
                return redirect(url_for("auth.login", next=request.full_path))
            if not has_permission(permission):
                raise AppError("Недостаточно прав для этой операции.", 403, "FORBIDDEN")
            return view(*args, **kwargs)

        return wrapped

    return decorator


# ---------------------------------------------------------------------------
# CSRF
# ---------------------------------------------------------------------------

def csrf_token() -> str:
    token = session.get("_csrf_token")
    if not token:
        token = secrets.token_urlsafe(32)
        session["_csrf_token"] = token
    return token


def validate_csrf(*, header: bool = False) -> None:
    expected = session.get("_csrf_token")
    if not expected:
        raise AppError("Сессия устарела. Обновите страницу.", 403, "CSRF")
    supplied = request.headers.get("X-CSRF-Token") if header else request.form.get("csrf_token")
    if not supplied or not hmac.compare_digest(str(expected), str(supplied)):
        raise AppError("Неверный CSRF-токен. Обновите страницу.", 403, "CSRF")


# ---------------------------------------------------------------------------
# JWT и refresh-токены
# ---------------------------------------------------------------------------

def _secret() -> str:
    from flask import current_app

    return current_app.config["JWT_SECRET"]


def create_access_token(user: dict[str, Any]) -> tuple[str, datetime]:
    from flask import current_app

    now = datetime.now(timezone.utc)
    expires = now + timedelta(minutes=current_app.config["JWT_ACCESS_MINUTES"])
    payload = {
        "sub": str(user["UserID"]),
        "username": user["Username"],
        "role": user["RoleName"],
        "role_code": user["RoleCode"],
        "client_id": user.get("ClientID"),
        "type": "access",
        "iat": now,
        "exp": expires,
        "jti": uuid.uuid4().hex,
    }
    token = jwt.encode(payload, _secret(), algorithm=current_app.config["JWT_ALGORITHM"])
    return token, expires


def _hash_token(token: str) -> bytes:
    return hashlib.sha256(token.encode("utf-8")).digest()


def create_refresh_token(user: dict[str, Any]) -> tuple[str, datetime]:
    from flask import current_app

    raw = secrets.token_urlsafe(48)
    expires = datetime.now(timezone.utc) + timedelta(days=current_app.config["JWT_REFRESH_DAYS"])
    execute(
        """
        INSERT INTO dbo.RefreshTokens
            (UserID, TokenHash, ExpiresAt, CreatedAt, IPAddress, UserAgent)
        VALUES (?, ?, ?, SYSDATETIME(), ?, ?)
        """,
        (
            user["UserID"],
            _hash_token(raw),
            expires.replace(tzinfo=None),
            request_ip(),
            request_user_agent(),
        ),
    )
    return raw, expires


def verify_refresh_token(raw: str) -> dict[str, Any] | None:
    row = query_one(
        """
        SELECT rt.TokenID, rt.UserID, rt.ExpiresAt, rt.RevokedAt
        FROM dbo.RefreshTokens AS rt
        WHERE rt.TokenHash = ?
        """,
        (_hash_token(raw),),
    )
    if not row or row["RevokedAt"] is not None or row["ExpiresAt"] < datetime.now():
        return None
    return get_user_by_id(int(row["UserID"]))


def revoke_refresh_token(raw: str) -> None:
    execute(
        "UPDATE dbo.RefreshTokens SET RevokedAt = SYSDATETIME() WHERE TokenHash = ? AND RevokedAt IS NULL",
        (_hash_token(raw),),
    )


def get_api_user() -> dict[str, Any]:
    authorization = request.headers.get("Authorization", "")
    if authorization.lower().startswith("bearer "):
        token = authorization.split(" ", 1)[1].strip()
        try:
            from flask import current_app

            payload = jwt.decode(
                token,
                _secret(),
                algorithms=[current_app.config["JWT_ALGORITHM"]],
            )
        except jwt.ExpiredSignatureError as exc:
            raise AppError("Срок действия токена истёк.", 401, "TOKEN_EXPIRED") from exc
        except jwt.InvalidTokenError as exc:
            raise AppError("Неверный токен.", 401, "TOKEN_INVALID") from exc
        if payload.get("type") != "access":
            raise AppError("Неверный тип токена.", 401, "TOKEN_INVALID")
        user = get_user_by_id(int(payload["sub"]))
        if not user or not user.get("IsActive"):
            raise AppError("Пользователь не найден или отключён.", 401, "USER_INACTIVE")
        g.permissions = get_permissions(user["RoleID"])
        return user
    user = g.get("user")
    if not user:
        raise AppError("Требуется авторизация.", 401, "UNAUTHORIZED")
    if request.method not in {"GET", "HEAD", "OPTIONS"}:
        validate_csrf(header=True)
    return user


def api_auth_required(permission: str | None = None) -> Callable[[Callable[..., Any]], Callable[..., Any]]:
    def decorator(view: Callable[..., Any]) -> Callable[..., Any]:
        @wraps(view)
        def wrapped(*args: Any, **kwargs: Any) -> Any:
            user = get_api_user()
            g.api_user = user
            g.user = user
            if permission and not has_permission(permission, user):
                raise AppError("Недостаточно прав для этой операции.", 403, "FORBIDDEN")
            return view(*args, **kwargs)

        return wrapped

    return decorator


# ---------------------------------------------------------------------------
# Ограничение попыток входа
# ---------------------------------------------------------------------------

def _attempt_key(username: str) -> str:
    return f"{request_ip()}|{username.strip().lower()}"


def check_login_rate_limit(username: str) -> None:
    from flask import current_app

    key = _attempt_key(username)
    window = current_app.config["LOGIN_LOCK_MINUTES"] * 60
    now = time.time()
    with _LOGIN_LOCK:
        attempts = [value for value in _LOGIN_ATTEMPTS.get(key, []) if now - value < window]
        _LOGIN_ATTEMPTS[key] = attempts
    if len(attempts) >= current_app.config["LOGIN_MAX_ATTEMPTS"]:
        raise AppError(
            "Слишком много неудачных попыток входа. Повторите позже.",
            429,
            "RATE_LIMITED",
        )


def record_login_failure(username: str, user_id: int | None = None) -> None:
    from flask import current_app

    key = _attempt_key(username)
    with _LOGIN_LOCK:
        _LOGIN_ATTEMPTS.setdefault(key, []).append(time.time())
    if user_id:
        row = query_one("SELECT FailedLoginCount FROM dbo.Users WHERE UserID = ?", (user_id,))
        count = int(row["FailedLoginCount"] or 0) + 1 if row else 1
        locked_until = None
        if count >= current_app.config["LOGIN_MAX_ATTEMPTS"]:
            locked_until = datetime.now() + timedelta(minutes=current_app.config["LOGIN_LOCK_MINUTES"])
        execute(
            "UPDATE dbo.Users SET FailedLoginCount = ?, LockedUntil = ? WHERE UserID = ?",
            (count, locked_until, user_id),
        )


def reset_login_failures(username: str, user_id: int) -> None:
    key = _attempt_key(username)
    with _LOGIN_LOCK:
        _LOGIN_ATTEMPTS.pop(key, None)
    execute(
        "UPDATE dbo.Users SET FailedLoginCount = 0, LockedUntil = NULL WHERE UserID = ?",
        (user_id,),
    )


# ---------------------------------------------------------------------------
# Контекст запроса, аудит, PII
# ---------------------------------------------------------------------------

def request_ip() -> str:
    forwarded = request.headers.get("X-Forwarded-For")
    if forwarded:
        return forwarded.split(",")[0].strip()[:45]
    return (request.remote_addr or "")[:45]


def request_user_agent() -> str:
    return (request.user_agent.string or "")[:300]


def audit(
    action_type: str,
    table_name: str,
    record_id: Any,
    old_value: Any = None,
    new_value: Any = None,
    *,
    user_name: str | None = None,
) -> None:
    user_name = user_name or (g.get("user") or {}).get("Username") or "system"
    execute(
        """
        INSERT INTO dbo.AuditLog
            (UserName, ActionType, TableName, RecordID, OldValue, NewValue,
             IPAddress, UserAgent, CorrelationID)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
        (
            user_name,
            action_type,
            table_name,
            str(record_id),
            json_dumps(old_value) if old_value is not None else None,
            json_dumps(new_value) if new_value is not None else None,
            request_ip(),
            request_user_agent(),
            g.get("correlation_id"),
        ),
    )


def mask_email(value: str | None) -> str | None:
    if not value or "@" not in value:
        return value
    local, domain = value.split("@", 1)
    return f"{local[:1]}***@{domain}"


def mask_phone(value: str | None) -> str | None:
    if not value:
        return value
    digits = "".join(ch for ch in value if ch.isdigit())
    if len(digits) <= 4:
        return "***"
    return f"{value[:2]}***{digits[-4:]}"


def mask_passport(series: str | None, number: str | None) -> str | None:
    if not series and not number:
        return None
    return f"**** {('*' * max(0, len(number or '') - 2)) + (number or '')[-2:]}"


def mask_client_pii(row: dict[str, Any]) -> dict[str, Any]:
    masked = dict(row)
    for key in ("Phone", "ClientPhone"):
        if key in masked:
            masked[key] = mask_phone(masked[key])
    for key in ("Email", "ClientEmail"):
        if key in masked:
            masked[key] = mask_email(masked[key])
    if "PassportSeries" in masked or "PassportNumber" in masked:
        masked["Passport"] = mask_passport(masked.pop("PassportSeries", None), masked.pop("PassportNumber", None))
    return masked


def security_headers(response: Any) -> Any:
    response.headers.setdefault("X-Content-Type-Options", "nosniff")
    response.headers.setdefault("X-Frame-Options", "DENY")
    response.headers.setdefault("Referrer-Policy", "strict-origin-when-cross-origin")
    response.headers.setdefault("Permissions-Policy", "camera=(), microphone=(), geolocation=()")
    response.headers.setdefault(
        "Content-Security-Policy",
        "default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; "
        "script-src 'self' 'unsafe-inline'; font-src 'self' data:; connect-src 'self'; "
        "frame-ancestors 'none'; base-uri 'self'; form-action 'self'",
    )
    return response


def cors_headers(response: Any) -> Any:
    from flask import current_app

    if not request.path.startswith("/api/"):
        return response
    origin = request.headers.get("Origin")
    if origin and origin in current_app.config["ALLOWED_ORIGINS"]:
        response.headers["Access-Control-Allow-Origin"] = origin
        response.headers["Vary"] = "Origin"
        response.headers["Access-Control-Allow-Credentials"] = "true"
        response.headers["Access-Control-Allow-Methods"] = "GET, POST, PUT, PATCH, DELETE, OPTIONS"
        response.headers["Access-Control-Allow-Headers"] = (
            "Authorization, Content-Type, X-CSRF-Token, X-Request-ID"
        )
        response.headers["Access-Control-Max-Age"] = "600"
    return response


def json_error(message: str, status: int, code: str) -> tuple[Any, int]:
    return jsonify({"error": {"code": code, "message": message}}), status
