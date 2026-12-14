# -*- coding: utf-8 -*-
from __future__ import annotations

import os
import secrets
from datetime import date, datetime, time
from decimal import Decimal
from functools import wraps
from typing import Any, Callable, Sequence

import pyodbc
from flask import Flask, current_app, g, jsonify, request

DEFAULT_DB_CONNECTION_STRING = (
    "DRIVER={ODBC Driver 17 for SQL Server};"
    "SERVER=.\\SQLEXPRESS;"
    "DATABASE=MusicRentalDB;"
    "Trusted_Connection=yes;"
    "TrustServerCertificate=yes;"
    "MARS_Connection=yes;"
)
VALID_KINDS = {"INFO", "SUCCESS", "WARNING", "ERROR"}


def _jsonable(value: Any) -> Any:
    if isinstance(value, dict):
        return {str(key): _jsonable(item) for key, item in value.items()}
    if isinstance(value, (list, tuple)):
        return [_jsonable(item) for item in value]
    if isinstance(value, Decimal):
        return float(value)
    if isinstance(value, (datetime, date, time)):
        return value.isoformat()
    if isinstance(value, bytes):
        return value.hex()
    return value


def _get_db() -> pyodbc.Connection:
    if "db" not in g:
        connection = pyodbc.connect(
            current_app.config["DB_CONNECTION_STRING"],
            timeout=current_app.config["DB_TIMEOUT"],
            autocommit=False,
        )
        connection.timeout = current_app.config["DB_TIMEOUT"]
        g.db = connection
    return g.db


def _close_db(exception: BaseException | None = None) -> None:
    connection = g.pop("db", None)
    if connection is None:
        return
    try:
        if exception is not None:
            connection.rollback()
    except Exception:
        pass
    finally:
        try:
            connection.close()
        except Exception:
            pass


def _rows(cursor: pyodbc.Cursor) -> list[dict[str, Any]]:
    if cursor.description is None:
        return []
    columns = [column[0] for column in cursor.description]
    return [dict(zip(columns, row)) for row in cursor.fetchall()]


def _query(sql: str, params: Sequence[Any] = ()) -> list[dict[str, Any]]:
    cursor = _get_db().cursor()
    try:
        cursor.execute(sql, params)
        return _rows(cursor)
    finally:
        cursor.close()


def _query_one(sql: str, params: Sequence[Any] = ()) -> dict[str, Any] | None:
    rows = _query(sql, params)
    return rows[0] if rows else None


def _execute(sql: str, params: Sequence[Any] = ()) -> int:
    connection = _get_db()
    cursor = connection.cursor()
    try:
        cursor.execute(sql, params)
        rowcount = cursor.rowcount
        connection.commit()
        return rowcount
    except Exception:
        connection.rollback()
        raise
    finally:
        cursor.close()


def _body() -> dict[str, Any]:
    data = request.get_json(silent=True)
    return data if isinstance(data, dict) else {}


def _error(message: str, status: int, code: str) -> tuple[Any, int]:
    return jsonify({"error": {"code": code, "message": message}}), status


def _parse_int(value: Any, field: str) -> int:
    try:
        return int(value)
    except (TypeError, ValueError) as exc:
        raise ValueError(f"Поле {field} должно быть целым числом.") from exc


def service_key_required(view: Callable[..., Any]) -> Callable[..., Any]:
    @wraps(view)
    def wrapped(*args: Any, **kwargs: Any) -> Any:
        expected = current_app.config.get("SERVICE_API_KEY") or ""
        if expected:
            provided = request.headers.get("X-Service-Key", "")
            if not secrets.compare_digest(expected, provided):
                return _error("Неверный сервисный ключ.", 401, "UNAUTHORIZED")
        return view(*args, **kwargs)

    return wrapped


def _user_exists(user_id: int) -> bool:
    return _query_one("SELECT UserID FROM dbo.Users WHERE UserID = ?", (user_id,)) is not None


def _insert_notification(
    user_id: int,
    title: str,
    message: str | None,
    kind: str,
    link: str | None,
) -> dict[str, Any]:
    connection = _get_db()
    cursor = connection.cursor()
    try:
        cursor.execute(
            """
            SET NOCOUNT ON;
            INSERT INTO dbo.Notifications (UserID, Title, Message, Kind, Link)
            OUTPUT INSERTED.NotificationID, INSERTED.UserID, INSERTED.Title,
                   INSERTED.Message, INSERTED.Kind, INSERTED.Link,
                   INSERTED.IsRead, INSERTED.CreatedAt
            VALUES (?, ?, ?, ?, ?);
            """,
            (user_id, title, message, kind, link),
        )
        row = cursor.fetchone()
        columns = [column[0] for column in cursor.description]
        connection.commit()
        return dict(zip(columns, row))
    except Exception:
        connection.rollback()
        raise
    finally:
        cursor.close()


def create_app() -> Flask:
    app = Flask(__name__)
    app.config.update(
        DB_CONNECTION_STRING=(
            os.environ.get("NOTIFICATION_DB_CONNECTION_STRING")
            or os.environ.get("DB_CONNECTION_STRING")
            or DEFAULT_DB_CONNECTION_STRING
        ),
        DB_TIMEOUT=int(os.environ.get("DB_TIMEOUT", "5")),
        SERVICE_API_KEY=os.environ.get("NOTIFICATION_API_KEY", ""),
    )
    app.teardown_appcontext(_close_db)

    @app.get("/health")
    def health():
        try:
            row = _query_one("SELECT DB_NAME() AS DatabaseName")
            return jsonify(
                {
                    "status": "ok",
                    "service": "notification-service",
                    "database": "ok",
                    "database_name": row["DatabaseName"] if row else None,
                    "time": datetime.now().isoformat(),
                }
            )
        except Exception as exc:
            current_app.logger.exception("notification service database health check failed")
            return (
                jsonify(
                    {
                        "status": "error",
                        "service": "notification-service",
                        "database": "error",
                        "message": str(exc),
                        "time": datetime.now().isoformat(),
                    }
                ),
                503,
            )

    @app.get("/notifications")
    @service_key_required
    def list_notifications():
        try:
            user_id = _parse_int(request.args.get("user_id"), "user_id")
            limit = min(max(int(request.args.get("limit", "50")), 1), 100)
        except (TypeError, ValueError) as exc:
            return _error(str(exc), 400, "VALIDATION")
        unread_only = (request.args.get("unread_only") or "").lower() in {"1", "true", "yes"}
        sql = (
            "SELECT NotificationID, UserID, Title, Message, Kind, Link, IsRead, CreatedAt "
            "FROM dbo.Notifications WHERE UserID = ?"
        )
        params: list[Any] = [user_id]
        if unread_only:
            sql += " AND IsRead = 0"
        sql += " ORDER BY CreatedAt DESC, NotificationID DESC OFFSET 0 ROWS FETCH NEXT ? ROWS ONLY"
        params.append(limit)
        rows = _query(sql, params)
        return jsonify({"items": _jsonable(rows), "count": len(rows)})

    @app.get("/notifications/unread-count")
    @service_key_required
    def unread_count():
        try:
            user_id = _parse_int(request.args.get("user_id"), "user_id")
        except ValueError as exc:
            return _error(str(exc), 400, "VALIDATION")
        row = _query_one(
            "SELECT COUNT(*) AS UnreadCount FROM dbo.Notifications WHERE UserID = ? AND IsRead = 0",
            (user_id,),
        )
        return jsonify({"user_id": user_id, "unread_count": row["UnreadCount"] if row else 0})

    @app.post("/notifications")
    @service_key_required
    def create_notification():
        data = _body()
        try:
            user_id = _parse_int(data.get("user_id"), "user_id")
        except ValueError as exc:
            return _error(str(exc), 400, "VALIDATION")
        title = (data.get("title") or "").strip()
        message = (data.get("message") or "").strip() or None
        kind = (data.get("kind") or "INFO").strip().upper()
        link = (data.get("link") or "").strip() or None
        if not title:
            return _error("Поле title обязательно.", 400, "VALIDATION")
        if len(title) > 150:
            return _error("Поле title длиннее 150 символов.", 400, "VALIDATION")
        if message and len(message) > 500:
            return _error("Поле message длиннее 500 символов.", 400, "VALIDATION")
        if link and len(link) > 300:
            return _error("Поле link длиннее 300 символов.", 400, "VALIDATION")
        if kind not in VALID_KINDS:
            return _error("Поле kind должно быть INFO, SUCCESS, WARNING или ERROR.", 400, "VALIDATION")
        if not _user_exists(user_id):
            return _error("Пользователь не найден.", 404, "USER_NOT_FOUND")
        row = _insert_notification(user_id, title, message, kind, link)
        return jsonify({"notification": _jsonable(row)}), 201

    @app.post("/notifications/<int:notification_id>/read")
    @service_key_required
    def mark_read(notification_id: int):
        data = _body()
        raw_user_id = data.get("user_id", request.args.get("user_id"))
        try:
            user_id = _parse_int(raw_user_id, "user_id") if raw_user_id is not None else None
        except ValueError as exc:
            return _error(str(exc), 400, "VALIDATION")
        row = _query_one(
            "SELECT NotificationID, UserID, Title, Message, Kind, Link, IsRead, CreatedAt "
            "FROM dbo.Notifications WHERE NotificationID = ?",
            (notification_id,),
        )
        if not row or (user_id is not None and int(row["UserID"]) != user_id):
            return _error("Уведомление не найдено.", 404, "NOT_FOUND")
        _execute("UPDATE dbo.Notifications SET IsRead = 1 WHERE NotificationID = ?", (notification_id,))
        row["IsRead"] = True
        return jsonify({"notification": _jsonable(row)})

    @app.post("/notifications/read-all")
    @service_key_required
    def mark_all_read():
        data = _body()
        try:
            user_id = _parse_int(data.get("user_id"), "user_id")
        except ValueError as exc:
            return _error(str(exc), 400, "VALIDATION")
        updated = _execute(
            "UPDATE dbo.Notifications SET IsRead = 1 WHERE UserID = ? AND IsRead = 0",
            (user_id,),
        )
        return jsonify({"user_id": user_id, "updated": max(updated, 0)})

    @app.delete("/notifications/<int:notification_id>")
    @service_key_required
    def delete_notification(notification_id: int):
        raw_user_id = request.args.get("user_id")
        try:
            user_id = _parse_int(raw_user_id, "user_id") if raw_user_id is not None else None
        except ValueError as exc:
            return _error(str(exc), 400, "VALIDATION")
        if user_id is None:
            deleted = _execute("DELETE FROM dbo.Notifications WHERE NotificationID = ?", (notification_id,))
        else:
            deleted = _execute(
                "DELETE FROM dbo.Notifications WHERE NotificationID = ? AND UserID = ?",
                (notification_id, user_id),
            )
        if deleted <= 0:
            return _error("Уведомление не найдено.", 404, "NOT_FOUND")
        return jsonify({"deleted": True, "notification_id": notification_id})

    return app


app = create_app()


if __name__ == "__main__":
    app.run(
        host=os.environ.get("NOTIFICATION_HOST", "127.0.0.1"),
        port=int(os.environ.get("NOTIFICATION_PORT", "5001")),
        debug=False,
    )
