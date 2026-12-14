# -*- coding: utf-8 -*-
from __future__ import annotations

from datetime import datetime

from flask import Blueprint, flash, g, redirect, render_template, request, session, url_for

from db import call_proc, query_one
from errors import AppError, parse_sql_error
from security import (
    audit,
    check_login_rate_limit,
    hash_password,
    login_required,
    login_user,
    logout_user,
    record_login_failure,
    reset_login_failures,
    validate_csrf,
    verify_password,
)


bp = Blueprint("auth", __name__)


def _safe_next(target: str | None) -> str:
    if target and target.startswith("/") and not target.startswith("//"):
        return target
    return url_for("main.dashboard")


@bp.route("/login", methods=["GET", "POST"])
def login():
    if g.get("user"):
        return redirect(url_for("main.dashboard"))

    next_url = request.args.get("next") or request.form.get("next")
    if request.method == "POST":
        validate_csrf()
        username = (request.form.get("username") or "").strip()
        password = request.form.get("password") or ""

        try:
            check_login_rate_limit(username)
        except AppError as exc:
            flash(exc.message, "error")
            return render_template("auth/login.html", next_url=next_url, username=username)

        user = query_one(
            """
            SELECT UserID, Username, PasswordHash, PasswordSalt, PasswordAlgorithm,
                   IsActive, LockedUntil, RoleID
            FROM dbo.Users WHERE Username = ?
            """,
            (username,),
        )
        if not user or not user.get("IsActive"):
            record_login_failure(username)
            flash("Неверный логин или пароль.", "error")
            return render_template("auth/login.html", next_url=next_url, username=username)

        if user.get("LockedUntil") and user["LockedUntil"] > datetime.now():
            flash("Учётная запись временно заблокирована после неудачных попыток входа.", "error")
            return render_template("auth/login.html", next_url=next_url, username=username)

        if not verify_password(
            password,
            user.get("PasswordHash"),
            user.get("PasswordSalt"),
            user.get("PasswordAlgorithm"),
        ):
            record_login_failure(username, int(user["UserID"]))
            flash("Неверный логин или пароль.", "error")
            return render_template("auth/login.html", next_url=next_url, username=username)

        from security import get_user_by_id

        full_user = get_user_by_id(int(user["UserID"]))
        reset_login_failures(username, int(user["UserID"]))
        login_user(full_user)
        audit("LOGIN", "Users", full_user["UserID"], None, {"username": full_user["Username"]})
        flash(f"Добро пожаловать, {full_user['DisplayName']}!", "success")
        return redirect(_safe_next(next_url))

    return render_template("auth/login.html", next_url=next_url, username="")


@bp.post("/logout")
@login_required
def logout():
    validate_csrf()
    user = g.get("user")
    if user:
        audit("LOGOUT", "Users", user["UserID"], {"username": user["Username"]}, None)
    logout_user()
    flash("Вы вышли из системы.", "success")
    return redirect(url_for("auth.login"))


@bp.route("/profile", methods=["GET", "POST"])
@login_required
def profile():
    if request.method == "POST":
        validate_csrf()
        old_password = request.form.get("old_password") or ""
        new_password = request.form.get("new_password") or ""
        repeat_password = request.form.get("repeat_password") or ""

        if new_password != repeat_password:
            flash("Новый пароль и повтор не совпадают.", "error")
            return render_template("auth/profile.html")

        if len(new_password) < 8:
            flash("Пароль должен содержать не менее 8 символов.", "error")
            return render_template("auth/profile.html")

        if not verify_password(
            old_password,
            g.user.get("PasswordHash"),
            g.user.get("PasswordSalt"),
            g.user.get("PasswordAlgorithm"),
        ):
            flash("Старый пароль указан неверно.", "error")
            return render_template("auth/profile.html")

        password_hash, salt, algorithm, iterations = hash_password(new_password)
        try:
            call_proc(
                "sp_App_Users_SetPassword",
                [
                    ("UserID", g.user["UserID"]),
                    ("PasswordHash", password_hash),
                    ("PasswordSalt", salt),
                    ("PasswordAlgorithm", algorithm),
                    ("PasswordIterations", iterations),
                ],
            )
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")
            return render_template("auth/profile.html")

        audit("PASSWORD", "Users", g.user["UserID"], None, {"algorithm": algorithm})
        flash("Пароль изменён. Используйте новый пароль при следующем входе.", "success")
        return redirect(url_for("auth.profile"))

    return render_template("auth/profile.html")


@bp.route("/settings", methods=["GET", "POST"])
@login_required
def settings():
    if request.method == "POST":
        validate_csrf()
        theme = request.form.get("theme") or "light"
        language = request.form.get("language") or "ru"
        date_format = request.form.get("date_format") or "dd.MM.yyyy"
        currency = request.form.get("currency") or "RUB"
        try:
            page_size = int(request.form.get("page_size") or 20)
        except ValueError:
            page_size = 20

        try:
            call_proc(
                "sp_App_UserSettings_Save",
                [
                    ("UserID", g.user["UserID"]),
                    ("Theme", theme),
                    ("Language", language),
                    ("DateFormat", date_format),
                    ("Currency", currency),
                    ("PageSize", page_size),
                    ("DefaultFilters", g.settings.get("DefaultFilters")),
                    ("VisibleColumns", g.settings.get("VisibleColumns")),
                ],
            )
        except Exception as exc:
            _, message = parse_sql_error(exc)
            flash(message, "error")
            return redirect(url_for("auth.settings"))

        audit("SETTINGS", "UserSettings", g.user["UserID"], g.settings, {
            "Theme": theme, "Language": language, "PageSize": page_size
        })
        flash("Настройки сохранены.", "success")
        return redirect(url_for("auth.settings"))

    return render_template("auth/settings.html")
