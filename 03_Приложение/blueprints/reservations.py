# -*- coding: utf-8 -*-
from __future__ import annotations

import json
import math
from datetime import date

from flask import Blueprint, flash, g, redirect, render_template, request, url_for

from db import call_proc, call_proc_output, query, query_one, scalar
from errors import parse_sql_error
from security import audit, permission_required, validate_csrf
from services.notification_client import create_notification


bp = Blueprint("reservations", __name__, url_prefix="/reservations")


def _pagination(total: int, page: int, per_page: int) -> dict:
    pages = max(1, math.ceil(total / per_page))
    return {
        "total": total,
        "page": min(page, pages),
        "pages": pages,
        "per_page": per_page,
        "has_prev": page > 1,
        "has_next": page < pages,
    }


@bp.get("/")
@permission_required("reservations.manage")
def index():
    try:
        page = max(1, int(request.args.get("page", 1)))
    except ValueError:
        page = 1
    per_page = min(max(int(g.settings.get("PageSize") or 20), 5), 100)
    search = (request.args.get("q") or "").strip()
    status = (request.args.get("status") or "").strip()

    conditions = ["1 = 1"]
    params: list[object] = []
    if search:
        conditions.append("(ClientName LIKE ? OR InstrumentName LIKE ? OR InventoryNumber LIKE ?)")
        like = f"%{search}%"
        params.extend([like, like, like])
    if status:
        conditions.append("Status = ?")
        params.append(status)
    where = " AND ".join(conditions)

    total = scalar(f"SELECT COUNT(*) FROM dbo.vw_ReservationCalendar WHERE {where}", params) or 0
    pagination = _pagination(total, page, per_page)
    rows = query(
        f"""
        SELECT * FROM dbo.vw_ReservationCalendar
        WHERE {where}
        ORDER BY CASE WHEN Status IN (N'Новая', N'Подтверждена') THEN 0 ELSE 1 END,
                 StartDate
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY
        """,
        [*params, (pagination["page"] - 1) * per_page, per_page],
    )
    return render_template(
        "reservations/list.html",
        rows=rows,
        pagination=pagination,
        search=search,
        status=status,
    )


@bp.route("/new", methods=["GET", "POST"])
@permission_required("reservations.manage")
def create():
    clients = query(
        "SELECT ClientID, dbo.fn_ClientFullName(ClientID) AS ClientName, Phone FROM dbo.Clients WHERE IsDeleted = 0 ORDER BY LastName, FirstName"
    )
    instruments = query(
        """
        SELECT InstrumentID, InventoryNumber, InstrumentName, RentalPricePerDay
        FROM dbo.vw_InstrumentCatalog
        WHERE Status <> N'Списан'
        ORDER BY InstrumentName
        """
    )
    form = {
        "ClientID": request.args.get("client_id") or "",
        "InstrumentID": request.args.get("instrument_id") or "",
        "StartDate": date.today().isoformat(),
        "EndDate": "",
        "Comment": "",
    }
    if request.method == "POST":
        validate_csrf()
        form = {
            "ClientID": request.form.get("client_id") or "",
            "InstrumentID": request.form.get("instrument_id") or "",
            "StartDate": request.form.get("start_date") or "",
            "EndDate": request.form.get("end_date") or "",
            "Comment": request.form.get("comment") or "",
        }
        try:
            if not form["ClientID"] or not form["InstrumentID"]:
                raise ValueError("Выберите клиента и инструмент.")
            reservation_id = call_proc_output(
                "sp_App_Reservations_Create",
                [
                    ("ClientID", int(form["ClientID"])),
                    ("InstrumentID", int(form["InstrumentID"])),
                    ("StartDate", form["StartDate"]),
                    ("EndDate", form["EndDate"]),
                    ("Comment", form["Comment"] or None),
                    ("CreatedByUserID", g.user["UserID"]),
                ],
                "ReservationID",
            )
            audit("INSERT", "Reservations", reservation_id, None, form)
            client_user = query_one(
                "SELECT UserID FROM dbo.Users WHERE ClientID = ? AND IsActive = 1",
                (int(form["ClientID"]),),
            )
            if client_user:
                create_notification(
                    client_user["UserID"],
                    "Бронирование создано",
                    f"Бронь №{reservation_id}: {form['StartDate']} — {form['EndDate']}.",
                    "SUCCESS",
                    "/portal/reservations",
                )
            flash("Бронирование создано.", "success")
            return redirect(url_for("reservations.index"))
        except ValueError as exc:
            flash(str(exc), "error")
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")

    return render_template(
        "reservations/form.html",
        clients=clients,
        instruments=instruments,
        form=form,
    )


@bp.post("/<int:reservation_id>/status")
@permission_required("reservations.manage")
def set_status(reservation_id: int):
    validate_csrf()
    status = request.form.get("status") or ""
    try:
        call_proc(
            "sp_App_Reservations_SetStatus",
            [
                ("ReservationID", reservation_id),
                ("Status", status),
                ("UserID", g.user["UserID"]),
            ],
        )
        audit("STATUS", "Reservations", reservation_id, None, {"Status": status})
        reservation = query_one(
            "SELECT ClientID FROM dbo.Reservations WHERE ReservationID = ?",
            (reservation_id,),
        )
        if reservation:
            client_user = query_one(
                "SELECT UserID FROM dbo.Users WHERE ClientID = ? AND IsActive = 1",
                (reservation["ClientID"],),
            )
            if client_user:
                create_notification(
                    client_user["UserID"],
                    "Статус бронирования изменён",
                    f"Бронь №{reservation_id}: {status}.",
                    "INFO",
                    "/portal/reservations",
                )
        flash("Статус бронирования изменён.", "success")
    except Exception as exc:
        _, message = parse_sql_error(exc)
        flash(message, "error")
    return redirect(url_for("reservations.index"))


@bp.post("/<int:reservation_id>/convert")
@permission_required("reservations.manage")
def convert(reservation_id: int):
    validate_csrf()
    reservation = query_one(
        "SELECT * FROM dbo.Reservations WHERE ReservationID = ?",
        (reservation_id,),
    )
    if not reservation:
        flash("Бронирование не найдено.", "error")
        return redirect(url_for("reservations.index"))
    if reservation["Status"] != "Подтверждена":
        flash("Преобразовать в аренду можно только подтверждённое бронирование.", "error")
        return redirect(url_for("reservations.index"))

    employee_id = g.user.get("EmployeeID")
    if not employee_id:
        row = query_one(
            "SELECT TOP (1) EmployeeID FROM dbo.Employees WHERE Status <> N'Уволен' ORDER BY EmployeeID"
        )
        employee_id = row["EmployeeID"] if row else None
    if not employee_id:
        flash("Не найден сотрудник для оформления договора.", "error")
        return redirect(url_for("reservations.index"))

    days = (reservation["EndDate"] - reservation["StartDate"]).days + 1
    items = [{"instrument_id": reservation["InstrumentID"], "days": days}]
    try:
        rental_id = call_proc_output(
            "sp_App_Rentals_CreateFromJson",
            [
                ("ClientID", reservation["ClientID"]),
                ("EmployeeID", employee_id),
                ("RentalDate", f"{reservation['StartDate']}T00:00:00"),
                ("PlannedReturnDate", reservation["EndDate"]),
                ("DepositAmount", None),
                ("Comment", f"Создано из бронирования №{reservation_id}"),
                ("ItemsJson", json.dumps(items, ensure_ascii=False)),
                ("CreatedByUserID", g.user["UserID"]),
            ],
            "RentalID",
        )
        call_proc(
            "sp_App_Reservations_SetStatus",
            [
                ("ReservationID", reservation_id),
                ("Status", "Преобразована"),
                ("UserID", g.user["UserID"]),
                ("ConvertedRentalID", rental_id),
            ],
        )
        audit("CONVERT", "Reservations", reservation_id, reservation, {"RentalID": rental_id})
        client_user = query_one(
            "SELECT UserID FROM dbo.Users WHERE ClientID = ? AND IsActive = 1",
            (reservation["ClientID"],),
        )
        if client_user:
            create_notification(
                client_user["UserID"],
                "Бронирование преобразовано в аренду",
                f"Бронь №{reservation_id} преобразована в договор №{rental_id}.",
                "SUCCESS",
                f"/portal/rentals/{rental_id}",
            )
        flash("Бронирование преобразовано в договор аренды.", "success")
        return redirect(url_for("rentals.view", rental_id=rental_id))
    except Exception as exc:
        _, message = parse_sql_error(exc)
        flash(message, "error")
    return redirect(url_for("reservations.index"))
