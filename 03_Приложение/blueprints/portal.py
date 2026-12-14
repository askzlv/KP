# -*- coding: utf-8 -*-
from __future__ import annotations

from datetime import date

from flask import Blueprint, flash, g, redirect, render_template, request, url_for

from db import call_proc, call_proc_output, query, query_one
from errors import parse_sql_error
from security import audit, login_required, validate_csrf
from services.notification_client import create_notification


bp = Blueprint("portal", __name__, url_prefix="/portal")


def _require_client():
    if g.user.get("RoleCode") != "RENTER" or not g.user.get("ClientID"):
        flash("Раздел доступен только арендаторам.", "error")
        return False
    return True


@bp.get("/")
@login_required
def index():
    if g.user.get("RoleCode") == "RENTER":
        if not _require_client():
            return redirect(url_for("main.dashboard"))
        client_id = g.user["ClientID"]
        stats = query_one(
            """
            SELECT
                COUNT(*) AS RentalsCount,
                SUM(CASE WHEN Status IN (N'Активна', N'Просрочена') THEN 1 ELSE 0 END) AS ActiveCount,
                ISNULL(SUM(DebtAmount), 0) AS DebtAmount,
                ISNULL(SUM(TotalAmount), 0) AS TotalAmount
            FROM dbo.vw_ClientPortalRentals WHERE ClientID = ?
            """,
            (client_id,),
        ) or {}
        rentals = query(
            """
            SELECT TOP (6) * FROM dbo.vw_ClientPortalRentals
            WHERE ClientID = ? ORDER BY RentalDate DESC
            """,
            (client_id,),
        )
        reservations = query(
            """
            SELECT TOP (6) * FROM dbo.vw_ReservationCalendar
            WHERE ClientID = ? ORDER BY StartDate DESC
            """,
            (client_id,),
        )
        return render_template(
            "portal/client_dashboard.html",
            stats=stats,
            rentals=rentals,
            reservations=reservations,
        )

    return redirect(url_for("main.dashboard"))


@bp.get("/rentals")
@login_required
def rentals():
    if not _require_client():
        return redirect(url_for("main.dashboard"))
    rows = query(
        """
        SELECT * FROM dbo.vw_ClientPortalRentals
        WHERE ClientID = ? ORDER BY RentalDate DESC
        """,
        (g.user["ClientID"],),
    )
    return render_template("portal/client_rentals.html", rows=rows)


@bp.get("/rentals/<int:rental_id>")
@login_required
def rental_view(rental_id: int):
    if not _require_client():
        return redirect(url_for("main.dashboard"))
    rental = query_one(
        """
        SELECT * FROM dbo.vw_ClientPortalRentals
        WHERE RentalID = ? AND ClientID = ?
        """,
        (rental_id, g.user["ClientID"]),
    )
    if not rental:
        flash("Договор не найден.", "error")
        return redirect(url_for("portal.rentals"))
    items = query(
        """
        SELECT ri.RentalDays, ri.LineAmount, i.InventoryNumber,
               dbo.fn_InstrumentFullName(i.InstrumentID) AS InstrumentName
        FROM dbo.RentalItems AS ri
            INNER JOIN dbo.Instruments AS i ON i.InstrumentID = ri.InstrumentID
        WHERE ri.RentalID = ?
        """,
        (rental_id,),
    )
    payments = query(
        """
        SELECT PaymentDate, Amount, PaymentMethod, PaymentType, Comment
        FROM dbo.Payments WHERE RentalID = ? ORDER BY PaymentDate DESC
        """,
        (rental_id,),
    )
    return render_template(
        "portal/client_rental_view.html",
        rental=rental,
        items=items,
        payments=payments,
    )


@bp.get("/reservations")
@login_required
def reservations():
    if not _require_client():
        return redirect(url_for("main.dashboard"))
    rows = query(
        """
        SELECT * FROM dbo.vw_ReservationCalendar
        WHERE ClientID = ? ORDER BY StartDate DESC
        """,
        (g.user["ClientID"],),
    )
    return render_template("portal/client_reservations.html", rows=rows)


@bp.route("/reservations/new", methods=["GET", "POST"])
@login_required
def reservation_new():
    if not _require_client():
        return redirect(url_for("main.dashboard"))
    instruments = query(
        """
        SELECT InstrumentID, InventoryNumber, InstrumentName, RentalPricePerDay
        FROM dbo.vw_InstrumentCatalog
        WHERE Status IN (N'Доступен', N'На обслуживании')
        ORDER BY InstrumentName
        """
    )
    form = {
        "InstrumentID": request.args.get("instrument_id") or "",
        "StartDate": date.today().isoformat(),
        "EndDate": "",
        "Comment": "",
    }
    if request.method == "POST":
        validate_csrf()
        form = {
            "InstrumentID": request.form.get("instrument_id") or "",
            "StartDate": request.form.get("start_date") or "",
            "EndDate": request.form.get("end_date") or "",
            "Comment": request.form.get("comment") or "",
        }
        try:
            if not form["InstrumentID"]:
                raise ValueError("Выберите инструмент.")
            reservation_id = call_proc_output(
                "sp_App_Reservations_Create",
                [
                    ("ClientID", g.user["ClientID"]),
                    ("InstrumentID", int(form["InstrumentID"])),
                    ("StartDate", form["StartDate"]),
                    ("EndDate", form["EndDate"]),
                    ("Comment", form["Comment"] or None),
                    ("CreatedByUserID", g.user["UserID"]),
                ],
                "ReservationID",
            )
            audit("INSERT", "Reservations", reservation_id, None, form)
            create_notification(
                g.user["UserID"],
                "Заявка на бронирование создана",
                f"Бронь №{reservation_id}: {form['StartDate']} — {form['EndDate']}.",
                "SUCCESS",
                "/portal/reservations",
            )
            flash("Заявка на бронирование отправлена.", "success")
            return redirect(url_for("portal.reservations"))
        except ValueError as exc:
            flash(str(exc), "error")
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")
    return render_template(
        "portal/client_reservation_form.html",
        instruments=instruments,
        form=form,
    )


@bp.post("/reservations/<int:reservation_id>/cancel")
@login_required
def reservation_cancel(reservation_id: int):
    if not _require_client():
        return redirect(url_for("main.dashboard"))
    validate_csrf()
    reservation = query_one(
        "SELECT * FROM dbo.Reservations WHERE ReservationID = ? AND ClientID = ?",
        (reservation_id, g.user["ClientID"]),
    )
    if not reservation:
        flash("Бронирование не найдено.", "error")
        return redirect(url_for("portal.reservations"))
    try:
        call_proc(
            "sp_App_Reservations_SetStatus",
            [
                ("ReservationID", reservation_id),
                ("Status", "Отменена"),
                ("UserID", g.user["UserID"]),
            ],
        )
        audit("CANCEL", "Reservations", reservation_id, None, {"source": "client_portal"})
        flash("Бронирование отменено.", "success")
    except Exception as exc:
        _, message = parse_sql_error(exc)
        flash(message, "error")
    return redirect(url_for("portal.reservations"))


@bp.post("/notifications/read")
@login_required
def notifications_read():
    validate_csrf()
    from db import execute

    execute(
        "UPDATE dbo.Notifications SET IsRead = 1 WHERE UserID = ? AND IsRead = 0",
        (g.user["UserID"],),
    )
    flash("Все уведомления прочитаны.", "success")
    return redirect(request.referrer or url_for("main.dashboard"))
