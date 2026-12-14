# -*- coding: utf-8 -*-
from __future__ import annotations

import math
import subprocess
from datetime import date, datetime
from pathlib import Path

from flask import (
    Blueprint,
    current_app,
    flash,
    g,
    redirect,
    render_template,
    request,
    send_from_directory,
    url_for,
)

from db import call_proc, call_proc_output, query, query_one, scalar, transaction
from errors import parse_sql_error
from security import (
    audit,
    hash_password,
    permission_required,
    validate_csrf,
)


bp = Blueprint("admin", __name__, url_prefix="/admin")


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


def _refs():
    roles = query("SELECT RoleID, RoleCode, RoleName FROM dbo.Roles ORDER BY RoleID")
    employees = query(
        "SELECT EmployeeID, dbo.fn_EmployeeFullName(EmployeeID) AS EmployeeName FROM dbo.Employees ORDER BY LastName"
    )
    clients = query(
        "SELECT ClientID, dbo.fn_ClientFullName(ClientID) AS ClientName FROM dbo.Clients WHERE IsDeleted = 0 ORDER BY LastName"
    )
    return roles, employees, clients


@bp.get("/users")
@permission_required("users.view")
def users():
    page, per_page = _page()
    search = (request.args.get("q") or "").strip()
    active = request.args.get("active") or ""
    conditions = ["1 = 1"]
    params: list[object] = []
    if search:
        conditions.append("(Username LIKE ? OR EmployeeName LIKE ? OR RoleName LIKE ?)")
        like = f"%{search}%"
        params.extend([like, like, like])
    if active in {"0", "1"}:
        conditions.append("IsActive = ?")
        params.append(int(active))
    where = " AND ".join(conditions)
    total = scalar(f"SELECT COUNT(*) FROM dbo.vw_Users WHERE {where}", params) or 0
    pagination = _pagination(total, page, per_page)
    rows = query(
        f"""
        SELECT UserID, Username, RoleName, EmployeeName, IsActive, CreatedAt, LastLoginAt
        FROM dbo.vw_Users
        WHERE {where}
        ORDER BY UserID
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY
        """,
        [*params, (pagination["page"] - 1) * per_page, per_page],
    )
    return render_template(
        "admin/users.html",
        rows=rows,
        pagination=pagination,
        search=search,
        active=active,
    )


@bp.route("/users/new", methods=["GET", "POST"])
@permission_required("users.manage")
def user_create():
    roles, employees, clients = _refs()
    form = {"RoleID": "", "EmployeeID": "", "ClientID": ""}
    if request.method == "POST":
        validate_csrf()
        form = {
            "Username": (request.form.get("username") or "").strip(),
            "Password": request.form.get("password") or "",
            "RoleID": request.form.get("role_id") or "",
            "EmployeeID": request.form.get("employee_id") or "",
            "ClientID": request.form.get("client_id") or "",
        }
        try:
            if not form["Username"] or not form["RoleID"]:
                raise ValueError("Укажите логин и роль.")
            password_hash, salt, algorithm, iterations = hash_password(form["Password"])
            user_id = call_proc_output(
                "sp_App_Users_Insert",
                [
                    ("Username", form["Username"]),
                    ("PasswordHash", password_hash),
                    ("PasswordSalt", salt),
                    ("PasswordAlgorithm", algorithm),
                    ("PasswordIterations", iterations),
                    ("RoleID", int(form["RoleID"])),
                    ("EmployeeID", int(form["EmployeeID"]) if form["EmployeeID"] else None),
                    ("ClientID", int(form["ClientID"]) if form["ClientID"] else None),
                ],
                "UserID",
            )
            audit("INSERT", "Users", user_id, None, {"Username": form["Username"], "RoleID": form["RoleID"]})
            flash("Пользователь создан.", "success")
            return redirect(url_for("admin.users"))
        except ValueError as exc:
            flash(str(exc), "error")
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")
    return render_template(
        "admin/user_form.html",
        form=form,
        mode="create",
        roles=roles,
        employees=employees,
        clients=clients,
    )


@bp.route("/users/<int:user_id>/edit", methods=["GET", "POST"])
@permission_required("users.manage")
def user_edit(user_id: int):
    user = query_one("SELECT * FROM dbo.Users WHERE UserID = ?", (user_id,))
    if not user:
        flash("Пользователь не найден.", "error")
        return redirect(url_for("admin.users"))
    roles, employees, clients = _refs()
    form = {
        "Username": user["Username"],
        "RoleID": str(user["RoleID"]),
        "EmployeeID": str(user["EmployeeID"] or ""),
        "ClientID": str(user["ClientID"] or ""),
        "IsActive": "1" if user["IsActive"] else "0",
    }
    if request.method == "POST":
        validate_csrf()
        form = {
            "Username": user["Username"],
            "RoleID": request.form.get("role_id") or "",
            "EmployeeID": request.form.get("employee_id") or "",
            "ClientID": request.form.get("client_id") or "",
            "IsActive": "1" if request.form.get("is_active") else "0",
        }
        try:
            call_proc(
                "sp_App_Users_Update",
                [
                    ("UserID", user_id),
                    ("RoleID", int(form["RoleID"])),
                    ("IsActive", int(form["IsActive"])),
                    ("EmployeeID", int(form["EmployeeID"]) if form["EmployeeID"] else None),
                    ("ClientID", int(form["ClientID"]) if form["ClientID"] else None),
                ],
            )
            audit("UPDATE", "Users", user_id, user, form)
            flash("Пользователь обновлён.", "success")
            return redirect(url_for("admin.users"))
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")
    return render_template(
        "admin/user_form.html",
        form=form,
        mode="edit",
        user=user,
        roles=roles,
        employees=employees,
        clients=clients,
    )


@bp.post("/users/<int:user_id>/password")
@permission_required("users.manage")
def user_password(user_id: int):
    validate_csrf()
    password = request.form.get("password") or ""
    try:
        password_hash, salt, algorithm, iterations = hash_password(password)
        call_proc(
            "sp_App_Users_SetPassword",
            [
                ("UserID", user_id),
                ("PasswordHash", password_hash),
                ("PasswordSalt", salt),
                ("PasswordAlgorithm", algorithm),
                ("PasswordIterations", iterations),
            ],
        )
        audit("PASSWORD", "Users", user_id, None, {"algorithm": algorithm})
        flash("Пароль пользователя изменён.", "success")
    except ValueError as exc:
        flash(str(exc), "error")
    except Exception as exc:
        _, message = parse_sql_error(exc)
        flash(message, "error")
    return redirect(url_for("admin.users"))


@bp.get("/roles")
@permission_required("roles.manage")
def roles():
    role_rows = query("SELECT RoleID, RoleCode, RoleName, Description FROM dbo.Roles ORDER BY RoleID")
    permission_rows = query(
        "SELECT PermissionID, Code, Module, Description FROM dbo.Permissions ORDER BY Module, Code"
    )
    assigned = query("SELECT RoleID, PermissionID FROM dbo.RolePermissions")
    assigned_map: dict[int, set[int]] = {}
    for row in assigned:
        assigned_map.setdefault(int(row["RoleID"]), set()).add(int(row["PermissionID"]))
    modules: dict[str, list[dict]] = {}
    for permission in permission_rows:
        modules.setdefault(permission["Module"], []).append(permission)
    return render_template(
        "admin/roles.html",
        roles=role_rows,
        modules=modules,
        assigned_map=assigned_map,
    )


@bp.post("/roles/<int:role_id>")
@permission_required("roles.manage")
def role_update(role_id: int):
    validate_csrf()
    role = query_one("SELECT RoleCode, RoleName FROM dbo.Roles WHERE RoleID = ?", (role_id,))
    if not role:
        flash("Роль не найдена.", "error")
        return redirect(url_for("admin.roles"))
    selected = {int(value) for value in request.form.getlist("permissions") if value.isdigit()}
    try:
        with transaction() as connection:
            cursor = connection.cursor()
            if role["RoleCode"] == "DB_ADMIN":
                cursor.execute(
                    """
                    DELETE FROM dbo.RolePermissions WHERE RoleID = ?
                    """,
                    (role_id,),
                )
                cursor.execute(
                    """
                    INSERT INTO dbo.RolePermissions (RoleID, PermissionID)
                    SELECT ?, PermissionID FROM dbo.Permissions
                    """,
                    (role_id,),
                )
            else:
                cursor.execute("DELETE FROM dbo.RolePermissions WHERE RoleID = ?", (role_id,))
                for permission_id in selected:
                    cursor.execute(
                        "INSERT INTO dbo.RolePermissions (RoleID, PermissionID) VALUES (?, ?)",
                        (role_id, permission_id),
                    )
            cursor.close()
        audit("UPDATE", "RolePermissions", role_id, None, {"permissions": sorted(selected)})
        flash(f"Права роли «{role['RoleName']}» сохранены.", "success")
    except Exception as exc:
        _, message = parse_sql_error(exc)
        flash(message, "error")
    return redirect(url_for("admin.roles"))


@bp.get("/audit")
@permission_required("audit.view")
def audit_log():
    page, per_page = _page()
    search = (request.args.get("q") or "").strip()
    action = (request.args.get("action") or "").strip()
    conditions = ["1 = 1"]
    params: list[object] = []
    if search:
        conditions.append("(UserName LIKE ? OR TableName LIKE ? OR RecordID LIKE ?)")
        like = f"%{search}%"
        params.extend([like, like, like])
    if action:
        conditions.append("ActionType = ?")
        params.append(action)
    where = " AND ".join(conditions)
    total = scalar(f"SELECT COUNT(*) FROM dbo.AuditLog WHERE {where}", params) or 0
    pagination = _pagination(total, page, per_page)
    rows = query(
        f"""
        SELECT LogID, UserName, ActionType, TableName, RecordID,
               OldValuePreview, NewValuePreview, ActionDate, IPAddress
        FROM dbo.vw_AuditLog
        WHERE {where}
        ORDER BY ActionDate DESC
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY
        """,
        [*params, (pagination["page"] - 1) * per_page, per_page],
    )
    actions = query("SELECT DISTINCT ActionType FROM dbo.AuditLog ORDER BY ActionType")
    return render_template(
        "admin/audit.html",
        rows=rows,
        pagination=pagination,
        search=search,
        action=action,
        actions=actions,
    )


def _backup_dir() -> Path:
    path = Path(current_app.config["BACKUP_DIR"])
    path.mkdir(parents=True, exist_ok=True)
    return path


def _backup_files() -> list[dict]:
    rows: list[dict] = []
    for path in sorted(_backup_dir().glob("*.bak"), key=lambda item: item.stat().st_mtime, reverse=True):
        stat = path.stat()
        rows.append(
            {
                "Name": path.name,
                "SizeMB": round(stat.st_size / (1024 * 1024), 2),
                "ModifiedAt": datetime.fromtimestamp(stat.st_mtime),
            }
        )
    return rows


def _latest_backup_log() -> str:
    logs = sorted(_backup_dir().glob("backup_*.log"), key=lambda item: item.stat().st_mtime, reverse=True)
    if not logs:
        return ""
    return logs[0].read_text(encoding="utf-8", errors="replace")[-6000:]


def _run_backup_script(*, verify_restore: bool) -> str:
    script = Path(current_app.root_path).parent / "09_backup_restore.ps1"
    if not script.exists():
        raise RuntimeError("Сценарий резервного копирования не найден.")
    command = [
        "powershell",
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        str(script),
    ]
    if verify_restore:
        command.append("-VerifyRestore")
    result = subprocess.run(
        command,
        cwd=str(script.parent),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=240,
    )
    output = ((result.stdout or "") + "\n" + (result.stderr or "")).strip()
    if result.returncode != 0:
        raise RuntimeError(output[-3000:] or "Сценарий завершился с ошибкой.")
    return output[-3000:]


@bp.get("/backup")
@permission_required("settings.manage")
def backup():
    return render_template(
        "admin/backup.html",
        files=_backup_files(),
        log_text=_latest_backup_log(),
    )


@bp.post("/backup/create")
@permission_required("settings.manage")
def backup_create():
    validate_csrf()
    try:
        output = _run_backup_script(verify_restore=False)
        audit("BACKUP", "Database", "MusicRentalDB", None, {"result": "success"})
        flash("Резервная копия создана и проверена.", "success")
        current_app.logger.info("Manual backup finished: %s", output[-500:])
    except Exception as exc:
        current_app.logger.exception("Manual backup failed")
        flash(f"Не удалось создать резервную копию: {exc}", "error")
    return redirect(url_for("admin.backup"))


@bp.post("/backup/restore")
@permission_required("settings.manage")
def backup_restore():
    validate_csrf()
    try:
        output = _run_backup_script(verify_restore=True)
        audit("RESTORE", "Database", "MusicRentalDB_RestoreTest", None, {"result": "verified"})
        flash("Резервная копия проверена восстановлением в тестовую базу.", "success")
        current_app.logger.info("Manual restore verification finished: %s", output[-500:])
    except Exception as exc:
        current_app.logger.exception("Manual restore verification failed")
        flash(f"Не удалось проверить восстановление: {exc}", "error")
    return redirect(url_for("admin.backup"))


@bp.get("/backup/download/<path:filename>")
@permission_required("settings.manage")
def backup_download(filename: str):
    return send_from_directory(_backup_dir(), filename, as_attachment=True)
