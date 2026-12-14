# -*- coding: utf-8 -*-
from __future__ import annotations

import math
from datetime import date

from flask import Blueprint, flash, g, redirect, render_template, request, url_for

from db import call_proc, call_proc_output, execute, query, query_one, scalar
from errors import parse_sql_error
from security import (
    audit,
    mask_client_pii,
    permission_required,
    validate_csrf,
)


bp = Blueprint("clients", __name__, url_prefix="/clients")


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


def _client_form() -> dict:
    def value(name: str, default: str = "") -> str:
        return (request.form.get(name) or default).strip()

    return {
        "LastName": value("last_name"),
        "FirstName": value("first_name"),
        "MiddleName": value("middle_name"),
        "BirthDate": value("birth_date"),
        "Phone": value("phone"),
        "Email": value("email"),
        "PassportSeries": value("passport_series").upper(),
        "PassportNumber": value("passport_number"),
        "Address": value("address"),
        "ClientType": value("client_type", "Физлицо"),
        "CompanyName": value("company_name"),
        "INN": value("inn"),
    }


@bp.get("/")
@permission_required("clients.view")
def index():
    page, per_page = _page()
    search = (request.args.get("q") or "").strip()
    include_deleted = request.args.get("deleted") == "1"

    conditions = ["1 = 1"]
    params: list[object] = []
    if not include_deleted:
        conditions.append("c.IsDeleted = 0")
    if search:
        conditions.append(
            "(c.LastName LIKE ? OR c.FirstName LIKE ? OR c.Phone LIKE ? OR c.Email LIKE ? OR c.CompanyName LIKE ?)"
        )
        like = f"%{search}%"
        params.extend([like, like, like, like, like])
    where = " AND ".join(conditions)

    total = scalar(f"SELECT COUNT(*) FROM dbo.Clients AS c WHERE {where}", params) or 0
    pagination = _pagination(total, page, per_page)
    rows = query(
        f"""
        SELECT c.ClientID, dbo.fn_ClientFullName(c.ClientID) AS ClientName,
               c.LastName, c.FirstName, c.MiddleName, c.Phone, c.Email,
               c.PassportSeries, c.PassportNumber, c.ClientType, c.CompanyName,
               c.INN, c.RegistrationDate, c.IsDeleted,
               dbo.fn_ClientActiveRentalsCount(c.ClientID) AS ActiveRentals
        FROM dbo.Clients AS c
        WHERE {where}
        ORDER BY c.LastName, c.FirstName
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY
        """,
        [*params, (pagination["page"] - 1) * per_page, per_page],
    )
    if not g.get("permissions") or "clients.pii" not in g.permissions:
        rows = [mask_client_pii(row) for row in rows]

    return render_template(
        "clients/list.html",
        rows=rows,
        pagination=pagination,
        search=search,
        include_deleted=include_deleted,
    )


@bp.route("/new", methods=["GET", "POST"])
@permission_required("clients.create")
def create():
    form = {
        "ClientType": "Физлицо",
        "BirthDate": date.today().isoformat(),
    }
    if request.method == "POST":
        validate_csrf()
        form = _client_form()
        if form["INN"]:
            duplicate = query_one(
                "SELECT ClientID FROM dbo.Clients WHERE INN = ? AND IsDeleted = 0",
                (form["INN"],),
            )
            if duplicate:
                flash("Клиент с таким ИНН уже существует.", "error")
                return render_template("clients/form.html", form=form, mode="create")

        try:
            client_id = call_proc_output(
                "sp_Clients_Insert",
                [
                    ("LastName", form["LastName"]),
                    ("FirstName", form["FirstName"]),
                    ("MiddleName", form["MiddleName"] or None),
                    ("BirthDate", form["BirthDate"] or None),
                    ("Phone", form["Phone"]),
                    ("Email", form["Email"] or None),
                    ("PassportSeries", form["PassportSeries"] or None),
                    ("PassportNumber", form["PassportNumber"] or None),
                    ("Address", form["Address"] or None),
                ],
                "ClientID",
            )
            execute(
                "UPDATE dbo.Clients SET ClientType = ?, CompanyName = ?, INN = ? WHERE ClientID = ?",
                (
                    form["ClientType"] or "Физлицо",
                    form["CompanyName"] or None,
                    form["INN"] or None,
                    client_id,
                ),
            )
            audit("INSERT", "Clients", client_id, None, form)
            flash("Клиент создан.", "success")
            return redirect(url_for("clients.view", client_id=client_id))
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")

    return render_template("clients/form.html", form=form, mode="create")


@bp.get("/<int:client_id>")
@permission_required("clients.view")
def view(client_id: int):
    client = query_one(
        """
        SELECT c.*, dbo.fn_ClientFullName(c.ClientID) AS ClientName
        FROM dbo.Clients AS c WHERE c.ClientID = ?
        """,
        (client_id,),
    )
    if not client:
        flash("Клиент не найден.", "error")
        return redirect(url_for("clients.index"))

    if not g.get("permissions") or "clients.pii" not in g.permissions:
        client = mask_client_pii(client)

    rentals = query(
        """
        SELECT TOP (10) RentalID, RentalNumber, RentalDate, PlannedReturnDate,
               ActualReturnDate, TotalAmount, DebtAmount, Status
        FROM dbo.vw_RentalDetails
        WHERE ClientID = ?
        ORDER BY RentalDate DESC
        """,
        (client_id,),
    )
    reservations = query(
        """
        SELECT TOP (10) ReservationID, InstrumentName, StartDate, EndDate, Status
        FROM dbo.vw_ReservationCalendar
        WHERE ClientID = ?
        ORDER BY StartDate DESC
        """,
        (client_id,),
    )
    payments = query(
        """
        SELECT TOP (10) p.PaymentID, p.PaymentDate, p.Amount, p.PaymentMethod,
               p.PaymentType, r.RentalNumber
        FROM dbo.Payments AS p
            INNER JOIN dbo.Rentals AS r ON r.RentalID = p.RentalID
        WHERE r.ClientID = ?
        ORDER BY p.PaymentDate DESC
        """,
        (client_id,),
    )
    totals = query_one(
        """
        SELECT COUNT(*) AS RentalsCount,
               ISNULL(SUM(r.TotalAmount), 0) AS TotalRentals,
               ISNULL(SUM(r.PenaltyAmount), 0) AS TotalPenalties
        FROM dbo.Rentals AS r WHERE r.ClientID = ?
        """,
        (client_id,),
    ) or {}
    return render_template(
        "clients/view.html",
        client=client,
        rentals=rentals,
        reservations=reservations,
        payments=payments,
        totals=totals,
    )


@bp.route("/<int:client_id>/edit", methods=["GET", "POST"])
@permission_required("clients.edit")
def edit(client_id: int):
    client = query_one("SELECT * FROM dbo.Clients WHERE ClientID = ?", (client_id,))
    if not client:
        flash("Клиент не найден.", "error")
        return redirect(url_for("clients.index"))

    if request.method == "POST":
        validate_csrf()
        form = _client_form()
        if form["INN"]:
            duplicate = query_one(
                "SELECT ClientID FROM dbo.Clients WHERE INN = ? AND IsDeleted = 0 AND ClientID <> ?",
                (form["INN"], client_id),
            )
            if duplicate:
                flash("Клиент с таким ИНН уже существует.", "error")
                return render_template("clients/form.html", form=form, mode="edit", client=client)

        try:
            call_proc(
                "sp_Clients_Update",
                [
                    ("ClientID", client_id),
                    ("LastName", form["LastName"]),
                    ("FirstName", form["FirstName"]),
                    ("MiddleName", form["MiddleName"] or None),
                    ("BirthDate", form["BirthDate"] or None),
                    ("Phone", form["Phone"]),
                    ("Email", form["Email"] or None),
                    ("PassportSeries", form["PassportSeries"] or None),
                    ("PassportNumber", form["PassportNumber"] or None),
                    ("Address", form["Address"] or None),
                ],
            )
            execute(
                "UPDATE dbo.Clients SET ClientType = ?, CompanyName = ?, INN = ? WHERE ClientID = ?",
                (
                    form["ClientType"] or "Физлицо",
                    form["CompanyName"] or None,
                    form["INN"] or None,
                    client_id,
                ),
            )
            audit("UPDATE", "Clients", client_id, client, form)
            flash("Данные клиента обновлены.", "success")
            return redirect(url_for("clients.view", client_id=client_id))
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")
            form["ClientID"] = client_id
            return render_template("clients/form.html", form=form, mode="edit", client=client)

    form = {
        "ClientID": client["ClientID"],
        "LastName": client["LastName"],
        "FirstName": client["FirstName"],
        "MiddleName": client["MiddleName"] or "",
        "BirthDate": client["BirthDate"].isoformat() if client["BirthDate"] else "",
        "Phone": client["Phone"],
        "Email": client["Email"] or "",
        "PassportSeries": client["PassportSeries"] or "",
        "PassportNumber": client["PassportNumber"] or "",
        "Address": client["Address"] or "",
        "ClientType": client["ClientType"] or "Физлицо",
        "CompanyName": client["CompanyName"] or "",
        "INN": client["INN"] or "",
    }
    return render_template("clients/form.html", form=form, mode="edit", client=client)


@bp.post("/<int:client_id>/delete")
@permission_required("clients.delete")
def delete(client_id: int):
    validate_csrf()
    client = query_one("SELECT * FROM dbo.Clients WHERE ClientID = ?", (client_id,))
    if not client:
        flash("Клиент не найден.", "error")
        return redirect(url_for("clients.index"))
    try:
        call_proc("sp_Clients_Delete", [("ClientID", client_id)])
        audit("DELETE", "Clients", client_id, client, {"IsDeleted": True})
        flash("Клиент перемещён в архив.", "success")
    except Exception as exc:
        _, message = parse_sql_error(exc)
        flash(message, "error")
    return redirect(url_for("clients.index"))


# ---------------------------------------------------------------------------
# Инструменты
# ---------------------------------------------------------------------------

instruments_bp = Blueprint("instruments", __name__, url_prefix="/instruments")


def _instrument_page() -> tuple[int, int]:
    return _page()


def _instrument_refs() -> tuple[list[dict], list[dict]]:
    categories = query(
        "SELECT CategoryID, CategoryName FROM dbo.InstrumentCategories ORDER BY CategoryName"
    )
    manufacturers = query(
        "SELECT ManufacturerID, ManufacturerName FROM dbo.Manufacturers ORDER BY ManufacturerName"
    )
    return categories, manufacturers


def _instrument_form() -> dict:
    def value(name: str, default: str = "") -> str:
        return (request.form.get(name) or default).strip()

    return {
        "InventoryNumber": value("inventory_number"),
        "CategoryID": value("category_id"),
        "ManufacturerID": value("manufacturer_id"),
        "ModelName": value("model_name"),
        "SerialNumber": value("serial_number"),
        "PurchaseDate": value("purchase_date", date.today().isoformat()),
        "PurchasePrice": value("purchase_price"),
        "RentalPricePerDay": value("rental_price_per_day"),
        "DepositAmount": value("deposit_amount", "0"),
        "ConditionStatus": value("condition_status", "Отличное"),
        "Description": value("description"),
    }


@instruments_bp.get("/", endpoint="index")
@permission_required("instruments.view")
def instruments_index():
    page, per_page = _instrument_page()
    search = (request.args.get("q") or "").strip()
    status = (request.args.get("status") or "").strip()
    category_id = request.args.get("category_id") or ""
    manufacturer_id = request.args.get("manufacturer_id") or ""
    sort = request.args.get("sort") or "inventory"

    conditions = ["1 = 1"]
    params: list[object] = []
    if search:
        conditions.append(
            "(v.InventoryNumber LIKE ? OR v.ModelName LIKE ? OR v.SerialNumber LIKE ? OR v.ManufacturerName LIKE ?)"
        )
        like = f"%{search}%"
        params.extend([like, like, like, like])
    if status:
        conditions.append("i.Status = ?")
        params.append(status)
    if category_id:
        conditions.append("i.CategoryID = ?")
        params.append(category_id)
    if manufacturer_id:
        conditions.append("i.ManufacturerID = ?")
        params.append(manufacturer_id)
    where = " AND ".join(conditions)

    order = {
        "inventory": "v.InventoryNumber ASC",
        "price_asc": "i.RentalPricePerDay ASC",
        "price_desc": "i.RentalPricePerDay DESC",
        "model": "v.ModelName ASC",
        "status": "i.Status ASC",
    }.get(sort, "v.InventoryNumber ASC")

    total = scalar(
        f"""
        SELECT COUNT(*) FROM dbo.Instruments AS i
            INNER JOIN dbo.InstrumentCategories AS c ON c.CategoryID = i.CategoryID
            INNER JOIN dbo.Manufacturers AS m ON m.ManufacturerID = i.ManufacturerID
            INNER JOIN dbo.vw_InstrumentCatalog AS v ON v.InstrumentID = i.InstrumentID
        WHERE {where}
        """,
        params,
    ) or 0
    pagination = _pagination(total, page, per_page)
    rows = query(
        f"""
        SELECT v.*, i.CategoryID, i.ManufacturerID
        FROM dbo.Instruments AS i
            INNER JOIN dbo.InstrumentCategories AS c ON c.CategoryID = i.CategoryID
            INNER JOIN dbo.Manufacturers AS m ON m.ManufacturerID = i.ManufacturerID
            INNER JOIN dbo.vw_InstrumentCatalog AS v ON v.InstrumentID = i.InstrumentID
        WHERE {where}
        ORDER BY {order}
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY
        """,
        [*params, (pagination["page"] - 1) * per_page, per_page],
    )
    categories, manufacturers = _instrument_refs()
    return render_template(
        "instruments/list.html",
        rows=rows,
        pagination=pagination,
        search=search,
        status=status,
        category_id=category_id,
        manufacturer_id=manufacturer_id,
        sort=sort,
        categories=categories,
        manufacturers=manufacturers,
    )


@instruments_bp.route("/new", methods=["GET", "POST"], endpoint="create")
@permission_required("instruments.create")
def instruments_create():
    categories, manufacturers = _instrument_refs()
    form = {"PurchaseDate": date.today().isoformat(), "ConditionStatus": "Отличное", "DepositAmount": "0"}
    if request.method == "POST":
        validate_csrf()
        form = _instrument_form()
        try:
            instrument_id = call_proc_output(
                "sp_Instruments_Insert",
                [
                    ("InventoryNumber", form["InventoryNumber"]),
                    ("CategoryID", int(form["CategoryID"])),
                    ("ManufacturerID", int(form["ManufacturerID"])),
                    ("ModelName", form["ModelName"]),
                    ("SerialNumber", form["SerialNumber"] or None),
                    ("PurchaseDate", form["PurchaseDate"]),
                    ("PurchasePrice", form["PurchasePrice"]),
                    ("RentalPricePerDay", form["RentalPricePerDay"]),
                    ("DepositAmount", form["DepositAmount"] or "0"),
                    ("ConditionStatus", form["ConditionStatus"]),
                    ("Description", form["Description"] or None),
                ],
                "InstrumentID",
            )
            audit("INSERT", "Instruments", instrument_id, None, form)
            flash("Инструмент добавлен в каталог.", "success")
            return redirect(url_for("instruments.view", instrument_id=instrument_id))
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")

    return render_template(
        "instruments/form.html",
        form=form,
        mode="create",
        categories=categories,
        manufacturers=manufacturers,
    )


@instruments_bp.get("/<int:instrument_id>", endpoint="view")
@permission_required("instruments.view")
def instruments_view(instrument_id: int):
    instrument = query_one(
        """
        SELECT v.*, i.CategoryID, i.ManufacturerID
        FROM dbo.vw_InstrumentCatalog AS v
            INNER JOIN dbo.Instruments AS i ON i.InstrumentID = v.InstrumentID
        WHERE v.InstrumentID = ?
        """,
        (instrument_id,),
    )
    if not instrument:
        flash("Инструмент не найден.", "error")
        return redirect(url_for("instruments.index"))

    history = query(
        """
        SELECT TOP (15) RentalID, RentalNumber, RentalDate, PlannedReturnDate,
               ActualReturnDate, RentalStatus, ClientName, DailyRate, RentalDays,
               LineAmount, ReturnCondition
        FROM dbo.vw_InstrumentRentalHistory
        WHERE InstrumentID = ?
        ORDER BY RentalDate DESC
        """,
        (instrument_id,),
    )
    maintenance = query(
        """
        SELECT TOP (10) MaintenanceID, StartDate, EndDate, Description, Cost, Status, EmployeeName
        FROM dbo.vw_MaintenanceSchedule
        WHERE InstrumentID = ?
        ORDER BY StartDate DESC
        """,
        (instrument_id,),
    )
    return render_template(
        "instruments/view.html",
        instrument=instrument,
        history=history,
        maintenance=maintenance,
    )


@instruments_bp.route("/<int:instrument_id>/edit", methods=["GET", "POST"], endpoint="edit")
@permission_required("instruments.edit")
def instruments_edit(instrument_id: int):
    instrument = query_one("SELECT * FROM dbo.Instruments WHERE InstrumentID = ?", (instrument_id,))
    if not instrument:
        flash("Инструмент не найден.", "error")
        return redirect(url_for("instruments.index"))
    categories, manufacturers = _instrument_refs()

    if request.method == "POST":
        validate_csrf()
        form = _instrument_form()
        try:
            call_proc(
                "sp_Instruments_Update",
                [
                    ("InstrumentID", instrument_id),
                    ("InventoryNumber", form["InventoryNumber"]),
                    ("CategoryID", int(form["CategoryID"])),
                    ("ManufacturerID", int(form["ManufacturerID"])),
                    ("ModelName", form["ModelName"]),
                    ("SerialNumber", form["SerialNumber"] or None),
                    ("PurchaseDate", form["PurchaseDate"]),
                    ("PurchasePrice", form["PurchasePrice"]),
                    ("RentalPricePerDay", form["RentalPricePerDay"]),
                    ("DepositAmount", form["DepositAmount"] or "0"),
                    ("ConditionStatus", form["ConditionStatus"]),
                    ("Description", form["Description"] or None),
                ],
            )
            audit("UPDATE", "Instruments", instrument_id, instrument, form)
            flash("Инструмент обновлён.", "success")
            return redirect(url_for("instruments.view", instrument_id=instrument_id))
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")
            return render_template(
                "instruments/form.html",
                form=form,
                mode="edit",
                instrument=instrument,
                categories=categories,
                manufacturers=manufacturers,
            )

    form = {
        "InstrumentID": instrument["InstrumentID"],
        "InventoryNumber": instrument["InventoryNumber"],
        "CategoryID": str(instrument["CategoryID"]),
        "ManufacturerID": str(instrument["ManufacturerID"]),
        "ModelName": instrument["ModelName"],
        "SerialNumber": instrument["SerialNumber"] or "",
        "PurchaseDate": instrument["PurchaseDate"].isoformat(),
        "PurchasePrice": str(instrument["PurchasePrice"]),
        "RentalPricePerDay": str(instrument["RentalPricePerDay"]),
        "DepositAmount": str(instrument["DepositAmount"]),
        "ConditionStatus": instrument["ConditionStatus"],
        "Description": instrument["Description"] or "",
    }
    return render_template(
        "instruments/form.html",
        form=form,
        mode="edit",
        instrument=instrument,
        categories=categories,
        manufacturers=manufacturers,
    )


@instruments_bp.post("/<int:instrument_id>/status", endpoint="status")
@permission_required("instruments.status")
def instruments_status(instrument_id: int):
    validate_csrf()
    status = request.form.get("status") or ""
    try:
        call_proc(
            "sp_Instruments_SetStatus",
            [("InstrumentID", instrument_id), ("Status", status)],
        )
        audit("STATUS", "Instruments", instrument_id, None, {"Status": status})
        flash("Статус инструмента изменён.", "success")
    except Exception as exc:
        _, message = parse_sql_error(exc)
        flash(message, "error")
    return redirect(url_for("instruments.view", instrument_id=instrument_id))


