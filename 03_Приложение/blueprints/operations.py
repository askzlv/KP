# -*- coding: utf-8 -*-
from __future__ import annotations

import json
import math
from datetime import date

from flask import Blueprint, flash, g, redirect, render_template, request, url_for

from db import call_proc, call_proc_output, execute, query, query_one, scalar
from errors import parse_sql_error
from security import audit, permission_required, validate_csrf


maintenance_bp = Blueprint("maintenance", __name__, url_prefix="/maintenance")
suppliers_bp = Blueprint("suppliers", __name__, url_prefix="/suppliers")
supplies_bp = Blueprint("supplies", __name__, url_prefix="/supplies")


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


def _page() -> tuple[int, int]:
    try:
        page = max(1, int(request.args.get("page", 1)))
    except ValueError:
        page = 1
    return page, min(max(int(g.settings.get("PageSize") or 20), 5), 100)


def _employees():
    return query(
        """
        SELECT EmployeeID, dbo.fn_EmployeeFullName(EmployeeID) AS EmployeeName
        FROM dbo.Employees WHERE Status <> N'Уволен' ORDER BY LastName, FirstName
        """
    )


# ---------------------------------------------------------------------------
# Обслуживание
# ---------------------------------------------------------------------------

@maintenance_bp.get("/")
@permission_required("maintenance.view")
def index():
    page, per_page = _page()
    status = (request.args.get("status") or "").strip()
    search = (request.args.get("q") or "").strip()
    conditions = ["1 = 1"]
    params: list[object] = []
    if status:
        conditions.append("Status = ?")
        params.append(status)
    if search:
        conditions.append("(InstrumentName LIKE ? OR Description LIKE ?)")
        like = f"%{search}%"
        params.extend([like, like])
    where = " AND ".join(conditions)
    total = scalar(f"SELECT COUNT(*) FROM dbo.vw_MaintenanceSchedule WHERE {where}", params) or 0
    pagination = _pagination(total, page, per_page)
    rows = query(
        f"""
        SELECT * FROM dbo.vw_MaintenanceSchedule
        WHERE {where}
        ORDER BY CASE WHEN Status = N'В работе' THEN 0 ELSE 1 END, StartDate DESC
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY
        """,
        [*params, (pagination["page"] - 1) * per_page, per_page],
    )
    return render_template(
        "maintenance/list.html",
        rows=rows,
        pagination=pagination,
        status=status,
        search=search,
    )


@maintenance_bp.route("/new", methods=["GET", "POST"])
@permission_required("maintenance.create")
def create():
    instruments = query(
        """
        SELECT InstrumentID, InventoryNumber, InstrumentName, Status
        FROM dbo.vw_InstrumentCatalog
        WHERE Status <> N'Списан'
        ORDER BY InstrumentName
        """
    )
    employees = _employees()
    form = {
        "InstrumentID": request.args.get("instrument_id") or "",
        "StartDate": date.today().isoformat(),
        "Description": "",
        "Cost": "0",
        "EmployeeID": str(g.user.get("EmployeeID") or ""),
    }
    if request.method == "POST":
        validate_csrf()
        form = {
            "InstrumentID": request.form.get("instrument_id") or "",
            "StartDate": request.form.get("start_date") or "",
            "Description": request.form.get("description") or "",
            "Cost": request.form.get("cost") or "0",
            "EmployeeID": request.form.get("employee_id") or "",
        }
        try:
            maintenance_id = call_proc_output(
                "sp_Maintenance_Create",
                [
                    ("InstrumentID", int(form["InstrumentID"])),
                    ("StartDate", form["StartDate"]),
                    ("Description", form["Description"]),
                    ("Cost", form["Cost"] or "0"),
                    ("EmployeeID", int(form["EmployeeID"]) if form["EmployeeID"] else None),
                ],
                "MaintenanceID",
            )
            audit("INSERT", "Maintenance", maintenance_id, None, form)
            flash("Инструмент поставлен на обслуживание.", "success")
            return redirect(url_for("maintenance.index"))
        except ValueError:
            flash("Выберите инструмент и укажите дату.", "error")
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")
    return render_template(
        "maintenance/form.html",
        instruments=instruments,
        employees=employees,
        form=form,
    )


@maintenance_bp.post("/<int:maintenance_id>/complete")
@permission_required("maintenance.complete")
def complete(maintenance_id: int):
    validate_csrf()
    try:
        call_proc(
            "sp_Maintenance_Complete",
            [
                ("MaintenanceID", maintenance_id),
                ("EndDate", request.form.get("end_date") or date.today().isoformat()),
                ("Cost", request.form.get("cost") or None),
                ("NewCondition", request.form.get("new_condition") or None),
            ],
        )
        audit("COMPLETE", "Maintenance", maintenance_id, None, {"status": "Завершён"})
        flash("Обслуживание завершено, инструмент возвращён в каталог.", "success")
    except Exception as exc:
        _, message = parse_sql_error(exc)
        flash(message, "error")
    return redirect(url_for("maintenance.index"))


# ---------------------------------------------------------------------------
# Поставщики
# ---------------------------------------------------------------------------

@suppliers_bp.get("/", endpoint="index")
@permission_required("suppliers.view")
def suppliers_index():
    page, per_page = _page()
    search = (request.args.get("q") or "").strip()
    conditions = ["1 = 1"]
    params: list[object] = []
    if search:
        conditions.append("(SupplierName LIKE ? OR INN LIKE ? OR ContactPerson LIKE ?)")
        like = f"%{search}%"
        params.extend([like, like, like])
    where = " AND ".join(conditions)
    total = scalar(f"SELECT COUNT(*) FROM dbo.Suppliers WHERE {where}", params) or 0
    pagination = _pagination(total, page, per_page)
    rows = query(
        f"""
        SELECT s.*,
               (SELECT COUNT(*) FROM dbo.Supplies WHERE SupplierID = s.SupplierID) AS SuppliesCount,
               (SELECT COUNT(*) FROM dbo.SupplierPriceLists WHERE SupplierID = s.SupplierID) AS PriceListsCount
        FROM dbo.Suppliers AS s
        WHERE {where}
        ORDER BY s.SupplierName
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY
        """,
        [*params, (pagination["page"] - 1) * per_page, per_page],
    )
    return render_template(
        "suppliers/list.html",
        rows=rows,
        pagination=pagination,
        search=search,
    )


@suppliers_bp.route("/new", methods=["GET", "POST"], endpoint="create")
@permission_required("suppliers.edit")
def suppliers_create():
    form = {"IsActive": "1"}
    if request.method == "POST":
        validate_csrf()
        form = {
            "SupplierName": (request.form.get("supplier_name") or "").strip(),
            "INN": (request.form.get("inn") or "").strip(),
            "ContactPerson": (request.form.get("contact_person") or "").strip(),
            "Phone": (request.form.get("phone") or "").strip(),
            "Email": (request.form.get("email") or "").strip(),
            "Address": (request.form.get("address") or "").strip(),
            "IsActive": "1" if request.form.get("is_active") else "0",
        }
        if not form["SupplierName"]:
            flash("Укажите наименование поставщика.", "error")
        else:
            try:
                execute(
                    """
                    INSERT INTO dbo.Suppliers
                        (SupplierName, INN, ContactPerson, Phone, Email, Address, IsActive)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        form["SupplierName"], form["INN"] or None,
                        form["ContactPerson"] or None, form["Phone"] or None,
                        form["Email"] or None, form["Address"] or None,
                        int(form["IsActive"]),
                    ),
                )
                supplier = query_one(
                    "SELECT TOP (1) SupplierID FROM dbo.Suppliers ORDER BY SupplierID DESC"
                )
                audit("INSERT", "Suppliers", supplier["SupplierID"], None, form)
                flash("Поставщик добавлен.", "success")
                return redirect(url_for("suppliers.index"))
            except Exception as exc:
                _, message = parse_sql_error(exc)
                flash(message, "error")
    return render_template("suppliers/form.html", form=form, mode="create")


@suppliers_bp.get("/<int:supplier_id>", endpoint="view")
@permission_required("suppliers.view")
def suppliers_view(supplier_id: int):
    supplier = query_one("SELECT * FROM dbo.Suppliers WHERE SupplierID = ?", (supplier_id,))
    if not supplier:
        flash("Поставщик не найден.", "error")
        return redirect(url_for("suppliers.index"))
    price_lists = query(
        """
        SELECT PriceListID, ValidFrom, ValidTo, Status, FileName, CreatedAt,
               (SELECT COUNT(*) FROM dbo.SupplierPriceItems WHERE PriceListID = pl.PriceListID) AS ItemsCount
        FROM dbo.SupplierPriceLists AS pl
        WHERE SupplierID = ?
        ORDER BY ValidFrom DESC
        """,
        (supplier_id,),
    )
    supplies = query(
        """
        SELECT SupplyID, SupplyDate, TotalAmount, Comment
        FROM dbo.Supplies WHERE SupplierID = ? ORDER BY SupplyDate DESC
        """,
        (supplier_id,),
    )
    return render_template(
        "suppliers/view.html",
        supplier=supplier,
        price_lists=price_lists,
        supplies=supplies,
    )


@suppliers_bp.route("/<int:supplier_id>/edit", methods=["GET", "POST"], endpoint="edit")
@permission_required("suppliers.edit")
def suppliers_edit(supplier_id: int):
    supplier = query_one("SELECT * FROM dbo.Suppliers WHERE SupplierID = ?", (supplier_id,))
    if not supplier:
        flash("Поставщик не найден.", "error")
        return redirect(url_for("suppliers.index"))
    form = {
        "SupplierName": supplier["SupplierName"],
        "INN": supplier["INN"] or "",
        "ContactPerson": supplier["ContactPerson"] or "",
        "Phone": supplier["Phone"] or "",
        "Email": supplier["Email"] or "",
        "Address": supplier["Address"] or "",
        "IsActive": "1" if supplier["IsActive"] else "0",
    }
    if request.method == "POST":
        validate_csrf()
        form = {
            "SupplierName": (request.form.get("supplier_name") or "").strip(),
            "INN": (request.form.get("inn") or "").strip(),
            "ContactPerson": (request.form.get("contact_person") or "").strip(),
            "Phone": (request.form.get("phone") or "").strip(),
            "Email": (request.form.get("email") or "").strip(),
            "Address": (request.form.get("address") or "").strip(),
            "IsActive": "1" if request.form.get("is_active") else "0",
        }
        try:
            execute(
                """
                UPDATE dbo.Suppliers
                SET SupplierName = ?, INN = ?, ContactPerson = ?, Phone = ?,
                    Email = ?, Address = ?, IsActive = ?
                WHERE SupplierID = ?
                """,
                (
                    form["SupplierName"], form["INN"] or None,
                    form["ContactPerson"] or None, form["Phone"] or None,
                    form["Email"] or None, form["Address"] or None,
                    int(form["IsActive"]), supplier_id,
                ),
            )
            audit("UPDATE", "Suppliers", supplier_id, supplier, form)
            flash("Поставщик обновлён.", "success")
            return redirect(url_for("suppliers.view", supplier_id=supplier_id))
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")
    return render_template("suppliers/form.html", form=form, mode="edit", supplier=supplier)


# ---------------------------------------------------------------------------
# Поставки
# ---------------------------------------------------------------------------

@supplies_bp.get("/")
@permission_required("supplies.view")
def index():
    page, per_page = _page()
    search = (request.args.get("q") or "").strip()
    conditions = ["1 = 1"]
    params: list[object] = []
    if search:
        conditions.append("(SupplierName LIKE ? OR Comment LIKE ?)")
        like = f"%{search}%"
        params.extend([like, like])
    where = " AND ".join(conditions)
    total = scalar(f"SELECT COUNT(*) FROM dbo.vw_SupplyDetails WHERE {where}", params) or 0
    pagination = _pagination(total, page, per_page)
    rows = query(
        f"""
        SELECT * FROM dbo.vw_SupplyDetails
        WHERE {where}
        ORDER BY SupplyDate DESC
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY
        """,
        [*params, (pagination["page"] - 1) * per_page, per_page],
    )
    return render_template(
        "supplies/list.html",
        rows=rows,
        pagination=pagination,
        search=search,
    )


@supplies_bp.route("/new", methods=["GET", "POST"])
@permission_required("supplies.create")
def create():
    suppliers = query(
        "SELECT SupplierID, SupplierName FROM dbo.Suppliers WHERE IsActive = 1 ORDER BY SupplierName"
    )
    employees = _employees()
    instruments = query(
        "SELECT InstrumentID, InventoryNumber, dbo.fn_InstrumentFullName(InstrumentID) AS InstrumentName FROM dbo.Instruments ORDER BY InventoryNumber"
    )
    form = {
        "SupplierID": request.args.get("supplier_id") or "",
        "EmployeeID": str(g.user.get("EmployeeID") or ""),
        "SupplyDate": date.today().isoformat(),
        "Comment": "",
    }
    lines = [{"InstrumentID": "", "PurchasePrice": ""}]
    if request.method == "POST":
        validate_csrf()
        form = {
            "SupplierID": request.form.get("supplier_id") or "",
            "EmployeeID": request.form.get("employee_id") or "",
            "SupplyDate": request.form.get("supply_date") or "",
            "Comment": request.form.get("comment") or "",
        }
        instrument_ids = request.form.getlist("instrument_id")
        prices = request.form.getlist("purchase_price")
        lines = [
            {
                "InstrumentID": instrument_id,
                "PurchasePrice": prices[index] if index < len(prices) else "",
            }
            for index, instrument_id in enumerate(instrument_ids)
            if instrument_id
        ]
        try:
            if not form["SupplierID"] or not form["EmployeeID"] or not lines:
                raise ValueError("Укажите поставщика, сотрудника и хотя бы одну позицию.")
            items = [
                {"instrument_id": int(line["InstrumentID"]), "purchase_price": float(line["PurchasePrice"])}
                for line in lines
            ]
            supply_id = call_proc_output(
                "sp_App_Supplies_CreateFromJson",
                [
                    ("SupplierID", int(form["SupplierID"])),
                    ("EmployeeID", int(form["EmployeeID"])),
                    ("SupplyDate", form["SupplyDate"]),
                    ("Comment", form["Comment"] or None),
                    ("ItemsJson", json.dumps(items, ensure_ascii=False)),
                ],
                "SupplyID",
            )
            audit("INSERT", "Supplies", supply_id, None, {**form, "items": items})
            flash("Поставка оформлена.", "success")
            return redirect(url_for("supplies.view", supply_id=supply_id))
        except ValueError as exc:
            flash(str(exc), "error")
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")
    return render_template(
        "supplies/form.html",
        suppliers=suppliers,
        employees=employees,
        instruments=instruments,
        form=form,
        lines=lines,
    )


@supplies_bp.get("/<int:supply_id>")
@permission_required("supplies.view")
def view(supply_id: int):
    supply = query_one("SELECT * FROM dbo.vw_SupplyDetails WHERE SupplyID = ?", (supply_id,))
    if not supply:
        flash("Поставка не найдена.", "error")
        return redirect(url_for("supplies.index"))
    items = query(
        """
        SELECT si.SupplyItemID, si.PurchasePrice, i.InventoryNumber,
               dbo.fn_InstrumentFullName(i.InstrumentID) AS InstrumentName
        FROM dbo.SupplyItems AS si
            INNER JOIN dbo.Instruments AS i ON i.InstrumentID = si.InstrumentID
        WHERE si.SupplyID = ?
        ORDER BY si.SupplyItemID
        """,
        (supply_id,),
    )
    return render_template("supplies/view.html", supply=supply, items=items)

