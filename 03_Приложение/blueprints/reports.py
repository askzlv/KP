# -*- coding: utf-8 -*-
from __future__ import annotations

import csv
import io
import json
from datetime import date
from decimal import Decimal

from flask import Blueprint, Response, g, render_template, request

from db import query, query_one
from security import permission_required


bp = Blueprint("reports", __name__, url_prefix="/reports")


def _period() -> tuple[date, date]:
    today = date.today()
    default_from = today.replace(day=1)
    try:
        date_from = date.fromisoformat(request.args.get("date_from", ""))
    except ValueError:
        date_from = default_from
    try:
        date_to = date.fromisoformat(request.args.get("date_to", ""))
    except ValueError:
        date_to = today
    if date_from > date_to:
        date_from, date_to = date_to, date_from
    return date_from, date_to


def _report_rows(date_from: date, date_to: date) -> dict:
    summary = query_one(
        """
        SELECT COUNT(*) AS RentalsCount,
               ISNULL(SUM(TotalAmount), 0) AS RentalRevenue,
               ISNULL(SUM(PenaltyAmount), 0) AS PenaltyRevenue,
               ISNULL(SUM(TotalAmount + PenaltyAmount), 0) AS TotalRevenue,
               ISNULL(SUM(PaidAmount), 0) AS PaidAmount,
               ISNULL(SUM(DebtAmount), 0) AS DebtAmount,
               CAST(ISNULL(AVG(TotalAmount), 0) AS DECIMAL(12,2)) AS AvgRental
        FROM dbo.vw_RentalDetails
        WHERE RentalDate >= ?
          AND RentalDate < DATEADD(DAY, 1, CAST(? AS DATE))
          AND Status <> N'Отменена'
        """,
        (date_from, date_to),
    ) or {}

    monthly = query(
        """
        SELECT TOP (12) RentalMonth, RentalsCount, RentalRevenue,
               PenaltyRevenue, TotalRevenue
        FROM dbo.vw_RevenueByMonth
        ORDER BY RentalMonth DESC
        """
    )
    monthly = list(reversed(monthly))
    categories = query(
        "SELECT TOP (8) * FROM dbo.vw_Report_RevenueByCategory ORDER BY Revenue DESC"
    )
    utilization = query(
        "SELECT TOP (10) * FROM dbo.vw_InstrumentUtilization ORDER BY Revenue DESC"
    )
    statuses = query(
        "SELECT * FROM dbo.vw_Report_InventoryStatus ORDER BY InstrumentsCount DESC"
    )
    funnel = query(
        "SELECT * FROM dbo.vw_Report_ReservationFunnel ORDER BY ReservationsCount DESC"
    )
    debtors = query(
        "SELECT TOP (10) * FROM dbo.vw_Debtors ORDER BY DebtAmount DESC"
    )
    quality = query(
        """
        SELECT TOP (10) * FROM dbo.vw_Report_Quality
        WHERE DamageReturns > 0 OR MaintenanceCount > 0
        ORDER BY DamageFees DESC, MaintenanceCount DESC
        """
    )
    employees = query(
        "SELECT * FROM dbo.vw_EmployeeRentalStats ORDER BY Revenue DESC"
    )

    return {
        "summary": summary,
        "monthly": monthly,
        "categories": categories,
        "utilization": utilization,
        "statuses": statuses,
        "funnel": funnel,
        "debtors": debtors,
        "quality": quality,
        "employees": employees,
    }


def _month_label(value) -> str:
    months = ["янв", "фев", "мар", "апр", "май", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"]
    text = str(value)
    try:
        year, month = text[:7].split("-")
        return f"{months[int(month) - 1]} {year[2:]}"
    except (ValueError, IndexError):
        return text


@bp.get("/")
@permission_required("reports.view")
def index():
    date_from, date_to = _period()
    data = _report_rows(date_from, date_to)

    charts = {
        "monthly": {
            "labels": [_month_label(row["RentalMonth"]) for row in data["monthly"]],
            "revenue": [float(row["RentalRevenue"] or 0) for row in data["monthly"]],
            "penalty": [float(row["PenaltyRevenue"] or 0) for row in data["monthly"]],
        },
        "categories": {
            "labels": [row["CategoryName"] for row in data["categories"]],
            "values": [float(row["Revenue"] or 0) for row in data["categories"]],
        },
        "statuses": {
            "labels": [row["Status"] for row in data["statuses"]],
            "values": [int(row["InstrumentsCount"] or 0) for row in data["statuses"]],
        },
        "funnel": {
            "labels": [row["Status"] for row in data["funnel"]],
            "values": [int(row["ReservationsCount"] or 0) for row in data["funnel"]],
        },
        "utilization": {
            "labels": [row["InstrumentName"] for row in data["utilization"]],
            "values": [float(row["UtilizationPercent"] or 0) for row in data["utilization"]],
        },
    }

    return render_template(
        "reports/index.html",
        date_from=date_from.isoformat(),
        date_to=date_to.isoformat(),
        data=data,
        charts_json=json.dumps(charts, ensure_ascii=False),
    )


def _csv_response(filename: str, headers: list[str], rows: list[list]) -> Response:
    stream = io.StringIO()
    stream.write("\ufeff")
    writer = csv.writer(stream, delimiter=";", lineterminator="\r\n")
    writer.writerow(headers)
    for row in rows:
        writer.writerow(["" if value is None else value for value in row])
    return Response(
        stream.getvalue(),
        mimetype="text/csv; charset=utf-8",
        headers={"Content-Disposition": f'attachment; filename="{filename}"'},
    )


@bp.get("/export/<report_name>.csv")
@permission_required("reports.export")
def export_csv(report_name: str):
    date_from, date_to = _period()
    data = _report_rows(date_from, date_to)

    if report_name == "revenue_by_month":
        return _csv_response(
            "revenue_by_month.csv",
            ["Месяц", "Аренд", "Доход от аренды", "Пени", "Итого"],
            [
                [row["RentalMonth"], row["RentalsCount"], row["RentalRevenue"],
                 row["PenaltyRevenue"], row["TotalRevenue"]]
                for row in data["monthly"]
            ],
        )
    if report_name == "category_revenue":
        return _csv_response(
            "category_revenue.csv",
            ["Категория", "Аренд", "Дней", "Доход", "Средний чек"],
            [
                [row["CategoryName"], row["RentalsCount"], row["RentalDays"],
                 row["Revenue"], row["AvgLineAmount"]]
                for row in data["categories"]
            ],
        )
    if report_name == "instrument_utilization":
        return _csv_response(
            "instrument_utilization.csv",
            ["Инструмент", "Категория", "Аренд", "Дней", "Доход", "Загрузка, %"],
            [
                [row["InstrumentName"], row["CategoryName"], row["RentalCount"],
                 row["TotalRentalDays"], row["Revenue"], row["UtilizationPercent"]]
                for row in data["utilization"]
            ],
        )
    if report_name == "debtors":
        return _csv_response(
            "debtors.csv",
            ["Договор", "Клиент", "Дата", "План возврата", "Долг", "Статус"],
            [
                [row["RentalNumber"], row["ClientName"], row["RentalDate"],
                 row["PlannedReturnDate"], row["DebtAmount"], row["Status"]]
                for row in data["debtors"]
            ],
        )
    if report_name == "inventory_status":
        return _csv_response(
            "inventory_status.csv",
            ["Статус", "Инструментов", "Сумма дневных ставок"],
            [
                [row["Status"], row["InstrumentsCount"], row["DailyRateSum"]]
                for row in data["statuses"]
            ],
        )
    if report_name == "reservations":
        return _csv_response(
            "reservations.csv",
            ["Статус", "Количество", "Средняя длительность, дней"],
            [
                [row["Status"], row["ReservationsCount"], row["AvgDays"]]
                for row in data["funnel"]
            ],
        )
    return _csv_response("report.csv", ["Сообщение"], [["Неизвестный отчёт"]])
