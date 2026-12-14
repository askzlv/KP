# -*- coding: utf-8 -*-
from __future__ import annotations

import json
from datetime import date, datetime
from decimal import Decimal

from flask import Blueprint, g, jsonify, request

from db import call_proc_output, jsonable, query, query_one, scalar
from errors import AppError, parse_sql_error
from security import (
    api_auth_required,
    audit,
    check_login_rate_limit,
    create_access_token,
    create_refresh_token,
    get_user_by_id,
    get_user_by_username,
    mask_client_pii,
    record_login_failure,
    reset_login_failures,
    revoke_refresh_token,
    validate_csrf,
    verify_password,
    verify_refresh_token,
)
from services.notification_client import create_notification


bp = Blueprint("api", __name__, url_prefix="/api")


def _body() -> dict:
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        raise AppError("Ожидается JSON-объект.", 400, "BAD_JSON")
    return data


def _user_payload(user: dict) -> dict:
    return {
        "user_id": user["UserID"],
        "username": user["Username"],
        "role": user["RoleName"],
        "role_code": user["RoleCode"],
        "display_name": user["DisplayName"],
        "client_id": user.get("ClientID"),
    }


@bp.get("/health")
def health():
    try:
        scalar("SELECT 1")
    except Exception:
        return (
            jsonify(
                {
                    "status": "error",
                    "database": "error",
                    "time": datetime.now().isoformat(),
                }
            ),
            503,
        )
    return jsonify({"status": "ok", "database": "ok", "time": datetime.now().isoformat()})


@bp.post("/auth/token")
def token():
    data = _body()
    username = (data.get("username") or "").strip()
    password = data.get("password") or ""
    check_login_rate_limit(username)
    user = get_user_by_username(username)
    if not user or not user.get("IsActive"):
        record_login_failure(username)
        raise AppError("Неверный логин или пароль.", 401, "INVALID_CREDENTIALS")
    if user.get("LockedUntil") and user["LockedUntil"] > datetime.now():
        raise AppError("Учётная запись временно заблокирована.", 423, "ACCOUNT_LOCKED")
    if not verify_password(
        password,
        user.get("PasswordHash"),
        user.get("PasswordSalt"),
        user.get("PasswordAlgorithm"),
    ):
        record_login_failure(username, int(user["UserID"]))
        raise AppError("Неверный логин или пароль.", 401, "INVALID_CREDENTIALS")
    reset_login_failures(username, int(user["UserID"]))
    access_token, expires = create_access_token(user)
    refresh_token, refresh_expires = create_refresh_token(user)
    audit("LOGIN", "Users", user["UserID"], None, {"source": "api"})
    return jsonify(
        {
            "access_token": access_token,
            "token_type": "Bearer",
            "expires_at": expires.isoformat(),
            "refresh_token": refresh_token,
            "refresh_expires_at": refresh_expires.isoformat(),
            "user": _user_payload(user),
        }
    )


@bp.post("/auth/refresh")
def refresh():
    data = _body()
    raw = data.get("refresh_token") or ""
    user = verify_refresh_token(raw)
    if not user:
        raise AppError("Refresh-токен недействителен или истёк.", 401, "INVALID_REFRESH_TOKEN")
    revoke_refresh_token(raw)
    access_token, expires = create_access_token(user)
    new_refresh, refresh_expires = create_refresh_token(user)
    return jsonify(
        {
            "access_token": access_token,
            "token_type": "Bearer",
            "expires_at": expires.isoformat(),
            "refresh_token": new_refresh,
            "refresh_expires_at": refresh_expires.isoformat(),
        }
    )


@bp.post("/auth/logout")
def logout():
    data = request.get_json(silent=True) or {}
    raw = data.get("refresh_token") if isinstance(data, dict) else None
    if raw:
        revoke_refresh_token(raw)
    return jsonify({"status": "ok"})


@bp.get("/me")
@api_auth_required()
def me():
    return jsonify({"user": _user_payload(g.api_user)})


@bp.get("/clients")
@api_auth_required("clients.view")
def clients():
    try:
        page = max(1, int(request.args.get("page", 1)))
        per_page = min(max(int(request.args.get("per_page", 20)), 1), 100)
    except ValueError:
        page, per_page = 1, 20
    search = (request.args.get("q") or "").strip()
    conditions = ["c.IsDeleted = 0"]
    params: list[object] = []
    if search:
        conditions.append("(c.LastName LIKE ? OR c.FirstName LIKE ? OR c.Phone LIKE ?)")
        like = f"%{search}%"
        params.extend([like, like, like])
    where = " AND ".join(conditions)
    total = scalar(f"SELECT COUNT(*) FROM dbo.Clients AS c WHERE {where}", params) or 0
    rows = query(
        f"""
        SELECT c.ClientID, dbo.fn_ClientFullName(c.ClientID) AS ClientName,
               c.Phone, c.Email, c.ClientType, c.CompanyName, c.INN,
               c.RegistrationDate,
               dbo.fn_ClientActiveRentalsCount(c.ClientID) AS ActiveRentals
        FROM dbo.Clients AS c
        WHERE {where}
        ORDER BY c.LastName, c.FirstName
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY
        """,
        [*params, (page - 1) * per_page, per_page],
    )
    if "clients.pii" not in g.permissions:
        rows = [mask_client_pii(row) for row in rows]
    return jsonify({"items": jsonable(rows), "total": total, "page": page, "per_page": per_page})


@bp.post("/clients")
@api_auth_required("clients.create")
def create_client():
    data = _body()
    required = ("last_name", "first_name", "phone")
    if any(not data.get(key) for key in required):
        raise AppError("Обязательны поля last_name, first_name, phone.", 400, "VALIDATION")
    try:
        client_id = call_proc_output(
            "sp_Clients_Insert",
            [
                ("LastName", data.get("last_name")),
                ("FirstName", data.get("first_name")),
                ("MiddleName", data.get("middle_name")),
                ("BirthDate", data.get("birth_date")),
                ("Phone", data.get("phone")),
                ("Email", data.get("email")),
                ("PassportSeries", data.get("passport_series")),
                ("PassportNumber", data.get("passport_number")),
                ("Address", data.get("address")),
            ],
            "ClientID",
        )
        from db import execute

        execute(
            "UPDATE dbo.Clients SET ClientType=?, CompanyName=?, INN=? WHERE ClientID=?",
            (
                data.get("client_type") or "Физлицо",
                data.get("company_name"),
                data.get("inn"),
                client_id,
            ),
        )
        audit("INSERT", "Clients", client_id, None, data)
        return jsonify({"client_id": client_id}), 201
    except Exception as exc:
        _, message = parse_sql_error(exc)
        raise AppError(message, 400, "SQL_ERROR") from exc


@bp.get("/instruments")
@api_auth_required("instruments.view")
def instruments():
    try:
        page = max(1, int(request.args.get("page", 1)))
        per_page = min(max(int(request.args.get("per_page", 20)), 1), 100)
    except ValueError:
        page, per_page = 1, 20
    status = (request.args.get("status") or "").strip()
    conditions = ["1 = 1"]
    params: list[object] = []
    if status:
        conditions.append("Status = ?")
        params.append(status)
    where = " AND ".join(conditions)
    total = scalar(f"SELECT COUNT(*) FROM dbo.vw_InstrumentCatalog WHERE {where}", params) or 0
    rows = query(
        f"""
        SELECT * FROM dbo.vw_InstrumentCatalog
        WHERE {where}
        ORDER BY InventoryNumber
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY
        """,
        [*params, (page - 1) * per_page, per_page],
    )
    return jsonify({"items": jsonable(rows), "total": total, "page": page, "per_page": per_page})


@bp.get("/rentals")
@api_auth_required("rentals.view")
def rentals():
    try:
        page = max(1, int(request.args.get("page", 1)))
        per_page = min(max(int(request.args.get("per_page", 20)), 1), 100)
    except ValueError:
        page, per_page = 1, 20
    status = (request.args.get("status") or "").strip()
    conditions = ["1 = 1"]
    params: list[object] = []
    if status:
        conditions.append("Status = ?")
        params.append(status)
    where = " AND ".join(conditions)
    total = scalar(f"SELECT COUNT(*) FROM dbo.vw_RentalDetails WHERE {where}", params) or 0
    rows = query(
        f"""
        SELECT RentalID, RentalNumber, RentalDate, PlannedReturnDate, ActualReturnDate,
               ClientName, EmployeeName, TotalAmount, PaidAmount, DebtAmount, Status
        FROM dbo.vw_RentalDetails
        WHERE {where}
        ORDER BY RentalDate DESC
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY
        """,
        [*params, (page - 1) * per_page, per_page],
    )
    return jsonify({"items": jsonable(rows), "total": total, "page": page, "per_page": per_page})


@bp.post("/rentals")
@api_auth_required("rentals.create")
def create_rental():
    data = _body()
    items = data.get("items") or []
    if not data.get("client_id") or not data.get("employee_id") or not data.get("planned_return_date"):
        raise AppError("Обязательны client_id, employee_id, planned_return_date.", 400, "VALIDATION")
    if not items:
        raise AppError("Обязателен непустой список items.", 400, "VALIDATION")
    normalized = [
        {"instrument_id": int(item["instrument_id"]), "days": int(item["days"])}
        for item in items
    ]
    try:
        rental_id = call_proc_output(
            "sp_App_Rentals_CreateFromJson",
            [
                ("ClientID", int(data["client_id"])),
                ("EmployeeID", int(data["employee_id"])),
                ("RentalDate", data.get("rental_date")),
                ("PlannedReturnDate", data["planned_return_date"]),
                ("DepositAmount", data.get("deposit_amount")),
                ("Comment", data.get("comment")),
                ("ItemsJson", json.dumps(normalized, ensure_ascii=False)),
                ("CreatedByUserID", g.api_user["UserID"]),
            ],
            "RentalID",
        )
        audit("INSERT", "Rentals", rental_id, None, data)
        return jsonify({"rental_id": rental_id}), 201
    except Exception as exc:
        _, message = parse_sql_error(exc)
        raise AppError(message, 400, "SQL_ERROR") from exc


@bp.post("/rentals/<int:rental_id>/payments")
@api_auth_required("payments.create")
def add_payment(rental_id: int):
    data = _body()
    try:
        payment_id = call_proc_output(
            "sp_Rentals_AddPayment",
            [
                ("RentalID", rental_id),
                ("Amount", data.get("amount")),
                ("PaymentMethod", data.get("payment_method")),
                ("PaymentType", data.get("payment_type")),
                ("Comment", data.get("comment")),
            ],
            "PaymentID",
        )
        audit("INSERT", "Payments", payment_id, None, data)
        return jsonify({"payment_id": payment_id}), 201
    except Exception as exc:
        _, message = parse_sql_error(exc)
        raise AppError(message, 400, "SQL_ERROR") from exc


@bp.get("/reports/summary")
@api_auth_required("reports.view")
def report_summary():
    date_from = request.args.get("date_from") or date.today().replace(day=1).isoformat()
    date_to = request.args.get("date_to") or date.today().isoformat()
    summary = query_one(
        """
        SELECT COUNT(*) AS RentalsCount,
               ISNULL(SUM(TotalAmount), 0) AS RentalRevenue,
               ISNULL(SUM(PenaltyAmount), 0) AS PenaltyRevenue,
               ISNULL(SUM(PaidAmount), 0) AS PaidAmount,
               ISNULL(SUM(DebtAmount), 0) AS DebtAmount
        FROM dbo.vw_RentalDetails
        WHERE RentalDate >= ?
          AND RentalDate < DATEADD(DAY, 1, CAST(? AS DATE))
          AND Status <> N'Отменена'
        """,
        (date_from, date_to),
    ) or {}
    return jsonify({"period": {"from": date_from, "to": date_to}, "summary": jsonable(summary)})


def _require_renter() -> dict:
    user = g.api_user
    if user.get("RoleCode") != "RENTER" or not user.get("ClientID"):
        raise AppError("Раздел доступен только арендаторам.", 403, "FORBIDDEN")
    return user


@bp.get("/portal/summary")
@api_auth_required()
def portal_summary():
    user = _require_renter()
    summary = query_one(
        """
        SELECT COUNT(*) AS RentalsCount,
               ISNULL(SUM(CASE WHEN Status IN (N'Активна', N'Просрочена') THEN 1 ELSE 0 END), 0) AS ActiveCount,
               ISNULL(SUM(DebtAmount), 0) AS DebtAmount,
               ISNULL(SUM(TotalAmount), 0) AS TotalAmount
        FROM dbo.vw_ClientPortalRentals
        WHERE ClientID = ?
        """,
        (user["ClientID"],),
    ) or {}
    reservations = scalar(
        "SELECT COUNT(*) FROM dbo.Reservations WHERE ClientID = ? AND Status = N'Новая'",
        (user["ClientID"],),
    ) or 0
    summary["NewReservations"] = reservations
    return jsonify({"summary": jsonable(summary)})


@bp.get("/portal/rentals")
@api_auth_required()
def portal_rentals():
    user = _require_renter()
    rows = query(
        """
        SELECT RentalID, RentalNumber, RentalDate, PlannedReturnDate, ActualReturnDate,
               TotalAmount, PaidAmount, DebtAmount, Status
        FROM dbo.vw_ClientPortalRentals
        WHERE ClientID = ?
        ORDER BY RentalDate DESC
        """,
        (user["ClientID"],),
    )
    return jsonify({"items": jsonable(rows)})


@bp.get("/portal/reservations")
@api_auth_required()
def portal_reservations():
    user = _require_renter()
    rows = query(
        """
        SELECT ReservationID, InstrumentID, InstrumentName, InventoryNumber,
               CategoryName, StartDate, EndDate, Status, Comment, CreatedAt
        FROM dbo.vw_ReservationCalendar
        WHERE ClientID = ?
        ORDER BY StartDate DESC
        """,
        (user["ClientID"],),
    )
    return jsonify({"items": jsonable(rows)})


@bp.get("/portal/instruments")
@api_auth_required()
def portal_instruments():
    _require_renter()
    rows = query(
        """
        SELECT InstrumentID, InventoryNumber, InstrumentName, CategoryName,
               RentalPricePerDay, Status
        FROM dbo.vw_InstrumentCatalog
        WHERE Status IN (N'Доступен', N'На обслуживании')
        ORDER BY InstrumentName
        """
    )
    return jsonify({"items": jsonable(rows)})


@bp.post("/portal/reservations")
@api_auth_required()
def portal_create_reservation():
    user = _require_renter()
    data = _body()
    if not data.get("instrument_id") or not data.get("start_date") or not data.get("end_date"):
        raise AppError("Обязательны instrument_id, start_date, end_date.", 400, "VALIDATION")
    try:
        reservation_id = call_proc_output(
            "sp_App_Reservations_Create",
            [
                ("ClientID", user["ClientID"]),
                ("InstrumentID", int(data["instrument_id"])),
                ("StartDate", data["start_date"]),
                ("EndDate", data["end_date"]),
                ("Comment", data.get("comment")),
                ("CreatedByUserID", user["UserID"]),
            ],
            "ReservationID",
        )
        audit("INSERT", "Reservations", reservation_id, None, data)
        create_notification(
            user["UserID"],
            "Заявка на бронирование создана",
            f"Бронь №{reservation_id}: {data['start_date']} — {data['end_date']}.",
            "SUCCESS",
            "/portal/reservations",
        )
        return jsonify({"reservation_id": reservation_id}), 201
    except Exception as exc:
        _, message = parse_sql_error(exc)
        raise AppError(message, 400, "SQL_ERROR") from exc


@bp.get("/notifications")
@api_auth_required()
def notifications():
    rows = query(
        """
        SELECT TOP (50) NotificationID, Title, Message, Kind, Link, IsRead, CreatedAt
        FROM dbo.Notifications WHERE UserID = ? ORDER BY CreatedAt DESC
        """,
        (g.api_user["UserID"],),
    )
    return jsonify({"items": jsonable(rows)})


@bp.get("/openapi.json")
def openapi():
    return jsonify(
        {
            "openapi": "3.0.3",
            "info": {"title": "MusicRental API", "version": "2.0.0"},
            "servers": [{"url": "/api"}],
            "paths": {
                "/health": {"get": {"summary": "Health check"}},
                "/auth/token": {"post": {"summary": "JWT access + refresh token"}},
                "/auth/refresh": {"post": {"summary": "Rotate refresh token"}},
                "/me": {"get": {"summary": "Current user", "security": [{"bearerAuth": []}]}},
                "/clients": {
                    "get": {"summary": "List clients", "security": [{"bearerAuth": []}]},
                    "post": {"summary": "Create client", "security": [{"bearerAuth": []}]},
                },
                "/instruments": {"get": {"summary": "List instruments", "security": [{"bearerAuth": []}]}},
                "/rentals": {
                    "get": {"summary": "List rentals", "security": [{"bearerAuth": []}]},
                    "post": {"summary": "Create rental", "security": [{"bearerAuth": []}]},
                },
                "/rentals/{id}/payments": {
                    "post": {"summary": "Add payment", "security": [{"bearerAuth": []}]}
                },
                "/reports/summary": {"get": {"summary": "Summary report", "security": [{"bearerAuth": []}]}},
                "/notifications": {"get": {"summary": "Notifications", "security": [{"bearerAuth": []}]}},
                "/portal/summary": {"get": {"summary": "Renter summary", "security": [{"bearerAuth": []}]}},
                "/portal/rentals": {"get": {"summary": "Renter rentals", "security": [{"bearerAuth": []}]}},
                "/portal/instruments": {"get": {"summary": "Renter instrument catalog", "security": [{"bearerAuth": []}]}},
                "/portal/reservations": {
                    "get": {"summary": "Renter reservations", "security": [{"bearerAuth": []}]},
                    "post": {"summary": "Create reservation", "security": [{"bearerAuth": []}]},
                },
            },
            "components": {
                "securitySchemes": {
                    "bearerAuth": {"type": "http", "scheme": "bearer", "bearerFormat": "JWT"}
                }
            },
        }
    )
