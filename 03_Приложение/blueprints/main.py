# -*- coding: utf-8 -*-
from __future__ import annotations

import json
from datetime import date

from flask import Blueprint, g, redirect, render_template, url_for

from db import query, query_one
from security import login_required


bp = Blueprint("main", __name__)


MONTHS = {
    1: "янв", 2: "фев", 3: "мар", 4: "апр", 5: "май", 6: "июн",
    7: "июл", 8: "авг", 9: "сен", 10: "окт", 11: "ноя", 12: "дек",
}


def _month_label(value) -> str:
    if value is None:
        return ""
    if hasattr(value, "year") and hasattr(value, "month"):
        return f"{MONTHS.get(value.month, value.month)} {str(value.year)[2:]}"
    text = str(value)
    try:
        year, month = text[:7].split("-")
        return f"{MONTHS.get(int(month), month)} {year[2:]}"
    except (ValueError, TypeError):
        return text


@bp.get("/dashboard")
@login_required
def dashboard():
    if g.user["RoleCode"] == "RENTER":
        return redirect(url_for("portal.index"))

    stats = query_one(
        """
        SELECT
            (SELECT COUNT(*) FROM dbo.Rentals
             WHERE Status IN (N'Активна', N'Просрочена')) AS ActiveRentals,
            (SELECT COUNT(*) FROM dbo.vw_OverdueRentals) AS OverdueRentals,
            (SELECT COUNT(*) FROM dbo.Instruments
             WHERE Status = N'Доступен') AS AvailableInstruments,
            (SELECT COUNT(*) FROM dbo.Clients WHERE IsDeleted = 0) AS ClientsCount,
            (SELECT COUNT(*) FROM dbo.Reservations WHERE Status = N'Новая') AS NewReservations,
            (SELECT ISNULL(SUM(TotalAmount), 0) FROM dbo.Rentals
             WHERE RentalDate >= DATEFROMPARTS(YEAR(GETDATE()), MONTH(GETDATE()), 1)
               AND Status <> N'Отменена') AS MonthRevenue,
            (SELECT ISNULL(SUM(DebtAmount), 0) FROM dbo.vw_RentalDetails
             WHERE Status IN (N'Активна', N'Просрочена')) AS DebtAmount,
            (SELECT COUNT(*) FROM dbo.Instruments
             WHERE Status = N'На обслуживании') AS MaintenanceCount
        """
    ) or {}

    revenue_rows = query(
        """
        SELECT TOP (6) RentalMonth, TotalRevenue
        FROM dbo.vw_RevenueByMonth
        ORDER BY RentalMonth DESC
        """
    )
    revenue_rows = list(reversed(revenue_rows))

    category_rows = query(
        """
        SELECT TOP (6) CategoryName, Revenue
        FROM dbo.vw_Report_RevenueByCategory
        ORDER BY Revenue DESC
        """
    )

    status_rows = query(
        "SELECT Status, InstrumentsCount FROM dbo.vw_Report_InventoryStatus ORDER BY InstrumentsCount DESC"
    )
    funnel_rows = query(
        "SELECT Status, ReservationsCount FROM dbo.vw_Report_ReservationFunnel ORDER BY ReservationsCount DESC"
    )

    recent_rentals = query(
        """
        SELECT TOP (6) RentalID, RentalNumber, ClientName, RentalDate,
               PlannedReturnDate, TotalAmount, DebtAmount, Status
        FROM dbo.vw_RentalDetails
        ORDER BY RentalDate DESC
        """
    )
    overdue = query(
        """
        SELECT TOP (5) RentalID, RentalNumber, ClientName, PlannedReturnDate,
               OverdueDays, DebtAmount, EstimatedLateFee
        FROM dbo.vw_OverdueRentals
        ORDER BY OverdueDays DESC
        """
    )
    upcoming = query(
        """
        SELECT TOP (5) ReservationID, ClientName, InstrumentName,
               StartDate, EndDate, Status
        FROM dbo.vw_ReservationCalendar
        WHERE Status IN (N'Новая', N'Подтверждена')
          AND EndDate >= CAST(GETDATE() AS DATE)
        ORDER BY StartDate
        """
    )

    charts = {
        "revenue": {
            "labels": [_month_label(row["RentalMonth"]) for row in revenue_rows],
            "values": [float(row["TotalRevenue"] or 0) for row in revenue_rows],
        },
        "categories": {
            "labels": [row["CategoryName"] for row in category_rows],
            "values": [float(row["Revenue"] or 0) for row in category_rows],
        },
        "statuses": {
            "labels": [row["Status"] for row in status_rows],
            "values": [int(row["InstrumentsCount"] or 0) for row in status_rows],
        },
        "funnel": {
            "labels": [row["Status"] for row in funnel_rows],
            "values": [int(row["ReservationsCount"] or 0) for row in funnel_rows],
        },
    }

    return render_template(
        "dashboard.html",
        stats=stats,
        recent_rentals=recent_rentals,
        overdue=overdue,
        upcoming=upcoming,
        charts_json=json.dumps(charts, ensure_ascii=False),
        today=date.today(),
    )
