# -*- coding: utf-8 -*-
from __future__ import annotations

import json
import math
from datetime import date, datetime

from flask import Blueprint, flash, g, redirect, render_template, request, url_for

from db import call_proc, call_proc_output, call_proc_outputs, query, query_one, scalar
from errors import AppError, parse_sql_error
from security import audit, permission_required, validate_csrf


bp = Blueprint("rentals", __name__, url_prefix="/rentals")


def _page() -> tuple[int, int]:
    try:
        page = max(1, int(request.args.get("page", 1)))
    except ValueError:
        page = 1
    per_page = min(max(int(g.settings.get("PageSize") or 20), 5), 100)
    return page, per_page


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


def _employees():
    return query(
        """
        SELECT EmployeeID, dbo.fn_EmployeeFullName(EmployeeID) AS EmployeeName
        FROM dbo.Employees
        WHERE Status <> N'Уволен'
        ORDER BY LastName, FirstName
        """
    )


def _available_instruments():
    return query(
        """
        SELECT InstrumentID, InventoryNumber, InstrumentName, RentalPricePerDay, DepositAmount
        FROM dbo.vw_AvailableInstruments
        ORDER BY InstrumentName
        """
    )


def _reservation_conflict(
    instrument_id: int,
    rental_date: date,
    planned_return: date,
    exclude_id: int | None = None,
) -> bool:
    sql = """
        SELECT COUNT(*) FROM dbo.Reservations
        WHERE InstrumentID = ?
          AND Status IN (N'Новая', N'Подтверждена')
          AND StartDate <= ?
          AND EndDate >= ?
    """
    params: list[object] = [instrument_id, planned_return, rental_date]
    if exclude_id:
        sql += " AND ReservationID <> ?"
        params.append(exclude_id)
    return bool(scalar(sql, params))


@bp.get("/")
@permission_required("rentals.view")
def index():
    page, per_page = _page()
    search = (request.args.get("q") or "").strip()
    status = (request.args.get("status") or "").strip()
    date_from = (request.args.get("date_from") or "").strip()
    date_to = (request.args.get("date_to") or "").strip()

    conditions = ["1 = 1"]
    params: list[object] = []
    if search:
        conditions.append("(RentalNumber LIKE ? OR ClientName LIKE ? OR EmployeeName LIKE ?)")
        like = f"%{search}%"
        params.extend([like, like, like])
    if status:
        conditions.append("Status = ?")
        params.append(status)
    if date_from:
        conditions.append("RentalDate >= ?")
        params.append(date_from)
    if date_to:
        conditions.append("RentalDate < DATEADD(DAY, 1, CAST(? AS DATE))")
        params.append(date_to)
    where = " AND ".join(conditions)

    total = scalar(f"SELECT COUNT(*) FROM dbo.vw_RentalDetails WHERE {where}", params) or 0
    pagination = _pagination(total, page, per_page)
    rows = query(
        f"""
        SELECT RentalID, RentalNumber, RentalDate, PlannedReturnDate, ActualReturnDate,
               ClientID, ClientName, EmployeeName, TotalAmount, PaidAmount, DebtAmount,
               DepositAmount, PenaltyAmount, Status, ItemsCount
        FROM dbo.vw_RentalDetails
        WHERE {where}
        ORDER BY RentalDate DESC
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY
        """,
        [*params, (pagination["page"] - 1) * per_page, per_page],
    )
    summary = query_one(
        """
        SELECT
            (SELECT COUNT(*) FROM dbo.Rentals WHERE Status IN (N'Активна', N'Просрочена')) AS ActiveCount,
            (SELECT COUNT(*) FROM dbo.vw_OverdueRentals) AS OverdueCount,
            (SELECT ISNULL(SUM(DebtAmount), 0) FROM dbo.vw_RentalDetails
             WHERE Status IN (N'Активна', N'Просрочена')) AS DebtAmount,
            (SELECT ISNULL(SUM(TotalAmount), 0) FROM dbo.Rentals
             WHERE Status <> N'Отменена') AS TotalRevenue
        """
    ) or {}
    return render_template(
        "rentals/list.html",
        rows=rows,
        pagination=pagination,
        search=search,
        status=status,
        date_from=date_from,
        date_to=date_to,
        summary=summary,
    )


@bp.route("/new", methods=["GET", "POST"])
@permission_required("rentals.create")
def create():
    clients = query(
        "SELECT ClientID, dbo.fn_ClientFullName(ClientID) AS ClientName, Phone FROM dbo.Clients WHERE IsDeleted = 0 ORDER BY LastName, FirstName"
    )
    employees = _employees()
    instruments = _available_instruments()
    form = {
        "ClientID": request.args.get("client_id") or "",
        "EmployeeID": str(g.user.get("EmployeeID") or ""),
        "RentalDate": date.today().isoformat(),
        "PlannedReturnDate": "",
        "DepositAmount": "",
        "Comment": "",
    }
    lines = [{"InstrumentID": "", "Days": "1"}]

    if request.method == "POST":
        validate_csrf()
        form = {
            "ClientID": request.form.get("client_id") or "",
            "EmployeeID": request.form.get("employee_id") or "",
            "RentalDate": request.form.get("rental_date") or date.today().isoformat(),
            "PlannedReturnDate": request.form.get("planned_return_date") or "",
            "DepositAmount": request.form.get("deposit_amount") or "",
            "Comment": request.form.get("comment") or "",
        }
        instrument_ids = request.form.getlist("instrument_id")
        days_values = request.form.getlist("days")
        lines = [
            {"InstrumentID": instrument_id, "Days": days_values[index] if index < len(days_values) else "1"}
            for index, instrument_id in enumerate(instrument_ids)
            if instrument_id
        ]

        if not form["ClientID"] or not form["EmployeeID"] or not form["PlannedReturnDate"]:
            flash("Заполните клиента, сотрудника и планируемую дату возврата.", "error")
        elif not lines:
            flash("Добавьте хотя бы один инструмент.", "error")
        else:
            try:
                rental_date = date.fromisoformat(form["RentalDate"])
                planned_return = date.fromisoformat(form["PlannedReturnDate"])
                if planned_return < rental_date:
                    raise AppError("Дата возврата не может быть раньше даты аренды.", 400, "BAD_DATES")
                for line in lines:
                    if _reservation_conflict(int(line["InstrumentID"]), rental_date, planned_return):
                        raise AppError(
                            "Один из инструментов забронирован на выбранный период. Сначала снимите бронь.",
                            409,
                            "RESERVATION_CONFLICT",
                        )
                items = [
                    {"instrument_id": int(line["InstrumentID"]), "days": int(line["Days"] or 1)}
                    for line in lines
                ]
                rental_id = call_proc_output(
                    "sp_App_Rentals_CreateFromJson",
                    [
                        ("ClientID", int(form["ClientID"])),
                        ("EmployeeID", int(form["EmployeeID"])),
                        ("RentalDate", f"{form['RentalDate']}T00:00:00" if form["RentalDate"] else None),
                        ("PlannedReturnDate", form["PlannedReturnDate"]),
                        ("DepositAmount", form["DepositAmount"] or None),
                        ("Comment", form["Comment"] or None),
                        ("ItemsJson", json.dumps(items, ensure_ascii=False)),
                        ("CreatedByUserID", g.user["UserID"]),
                    ],
                    "RentalID",
                )
                audit("INSERT", "Rentals", rental_id, None, {
                    "ClientID": form["ClientID"], "Items": items,
                    "PlannedReturnDate": form["PlannedReturnDate"],
                })
                flash("Договор аренды оформлен.", "success")
                return redirect(url_for("rentals.view", rental_id=rental_id))
            except AppError as exc:
                flash(exc.message, "error")
            except Exception as exc:
                _, message = parse_sql_error(exc)
                flash(message, "error")

    return render_template(
        "rentals/form.html",
        clients=clients,
        employees=employees,
        instruments=instruments,
        form=form,
        lines=lines,
    )


@bp.get("/<int:rental_id>")
@permission_required("rentals.view")
def view(rental_id: int):
    rental = query_one(
        """
        SELECT RentalID, RentalNumber, RentalDate, PlannedReturnDate, ActualReturnDate,
               ClientID, ClientName, EmployeeID, EmployeeName, DepositAmount,
               PenaltyAmount, TotalAmount, PaidAmount, DebtAmount, DepositBalance,
               Status, Comment, ItemsCount
        FROM dbo.vw_RentalDetails WHERE RentalID = ?
        """,
        (rental_id,),
    )
    if not rental:
        flash("Договор не найден.", "error")
        return redirect(url_for("rentals.index"))

    items = query(
        """
        SELECT ri.RentalItemID, ri.InstrumentID, ri.DailyRate, ri.RentalDays,
               ri.LineAmount, ri.ReturnCondition, ri.Comment,
               i.InventoryNumber, dbo.fn_InstrumentFullName(i.InstrumentID) AS InstrumentName
        FROM dbo.RentalItems AS ri
            INNER JOIN dbo.Instruments AS i ON i.InstrumentID = ri.InstrumentID
        WHERE ri.RentalID = ?
        ORDER BY ri.RentalItemID
        """,
        (rental_id,),
    )
    payments = query(
        """
        SELECT PaymentID, PaymentDate, Amount, PaymentMethod, PaymentType, Comment
        FROM dbo.Payments WHERE RentalID = ? ORDER BY PaymentDate DESC
        """,
        (rental_id,),
    )
    returned = query_one(
        "SELECT * FROM dbo.Returns WHERE RentalID = ? ORDER BY ReturnID DESC",
        (rental_id,),
    )
    history = query(
        """
        SELECT HistoryID, OldStatus, NewStatus, ChangedAt, Comment
        FROM dbo.RentalStatusHistory WHERE RentalID = ? ORDER BY ChangedAt DESC
        """,
        (rental_id,),
    )
    employees = _employees()
    return render_template(
        "rentals/view.html",
        rental=rental,
        items=items,
        payments=payments,
        returned=returned,
        history=history,
        employees=employees,
        today=date.today(),
    )


@bp.post("/<int:rental_id>/payment")
@permission_required("payments.create")
def add_payment(rental_id: int):
    validate_csrf()
    try:
        amount = request.form.get("amount") or ""
        method = request.form.get("payment_method") or ""
        payment_type = request.form.get("payment_type") or ""
        payment_id = call_proc_output(
            "sp_Rentals_AddPayment",
            [
                ("RentalID", rental_id),
                ("Amount", amount),
                ("PaymentMethod", method),
                ("PaymentType", payment_type),
                ("Comment", request.form.get("comment") or None),
            ],
            "PaymentID",
        )
        audit("INSERT", "Payments", payment_id, None, {
            "RentalID": rental_id, "Amount": amount,
            "PaymentMethod": method, "PaymentType": payment_type,
        })
        flash("Платёж зарегистрирован.", "success")
    except Exception as exc:
        _, message = parse_sql_error(exc)
        flash(message, "error")
    return redirect(url_for("rentals.view", rental_id=rental_id))


@bp.post("/<int:rental_id>/return")
@permission_required("rentals.return")
def return_rental(rental_id: int):
    validate_csrf()
    try:
        result = call_proc_outputs(
            "sp_Rentals_Return",
            [
                ("RentalID", rental_id),
                ("ReturnDate", request.form.get("return_date") or date.today().isoformat()),
                ("EmployeeID", int(request.form.get("employee_id") or 0)),
                ("DamageFee", request.form.get("damage_fee") or "0"),
                ("ReturnCondition", request.form.get("return_condition") or None),
                ("RefundMethod", request.form.get("refund_method") or "Перевод"),
                ("Notes", request.form.get("notes") or None),
            ],
            [
                ("LateFee", "DECIMAL(10,2)"),
                ("DepositUsed", "DECIMAL(10,2)"),
                ("DepositRefund", "DECIMAL(10,2)"),
            ],
        )
        audit("RETURN", "Rentals", rental_id, None, result)
        flash(
            "Возврат оформлен. Пеня: {}; удержано из залога: {}; возвращено залога: {}.".format(
                result.get("LateFee", 0),
                result.get("DepositUsed", 0),
                result.get("DepositRefund", 0),
            ),
            "success",
        )
    except Exception as exc:
        _, message = parse_sql_error(exc)
        flash(message, "error")
    return redirect(url_for("rentals.view", rental_id=rental_id))


@bp.post("/<int:rental_id>/cancel")
@permission_required("rentals.cancel")
def cancel(rental_id: int):
    validate_csrf()
    try:
        call_proc(
            "sp_Rentals_Cancel",
            [("RentalID", rental_id), ("Reason", request.form.get("reason") or None)],
        )
        audit("CANCEL", "Rentals", rental_id, None, {"reason": request.form.get("reason")})
        flash("Договор отменён.", "success")
    except Exception as exc:
        _, message = parse_sql_error(exc)
        flash(message, "error")
    return redirect(url_for("rentals.view", rental_id=rental_id))


@bp.post("/<int:rental_id>/notify")
@permission_required("rentals.view")
def notify_client(rental_id: int):
    validate_csrf()
    rental = query_one(
        "SELECT r.RentalID, r.ClientID, r.RentalNumber FROM dbo.Rentals AS r WHERE r.RentalID = ?",
        (rental_id,),
    )
    if not rental:
        flash("Договор не найден.", "error")
        return redirect(url_for("rentals.index"))
    from db import execute

    execute(
        """
        INSERT INTO dbo.Notifications (UserID, Title, Message, Kind, Link)
        SELECT u.UserID, N'Напоминание об аренде',
               N'Договор ' + ? + N': проверьте срок возврата и задолженность.',
               N'INFO', ?
        FROM dbo.Users AS u WHERE u.ClientID = ?
        """,
        (rental["RentalNumber"], f"/portal/rentals/{rental_id}", rental["ClientID"]),
    )
    flash("Уведомление клиенту отправлено (если у него есть ЛК).", "success")
    return redirect(url_for("rentals.view", rental_id=rental_id))
