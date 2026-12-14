# -*- coding: utf-8 -*-
from __future__ import annotations

import logging
import uuid
from datetime import date, datetime
from decimal import Decimal

from flask import Flask, g, redirect, render_template, request, url_for
from werkzeug.exceptions import HTTPException

from config import Config, ensure_directories
from db import close_db, query, query_one, scalar
from errors import register_error_handlers
from security import (
    cors_headers,
    csrf_token,
    has_permission,
    load_logged_in_user,
    security_headers,
)


DEFAULT_SETTINGS = {
    "Theme": "light",
    "Language": "ru",
    "DateFormat": "dd.MM.yyyy",
    "Currency": "RUB",
    "PageSize": 20,
}


def fmt_money(value) -> str:
    if value is None:
        return "—"
    try:
        number = float(value)
    except (TypeError, ValueError):
        return str(value)
    formatted = f"{number:,.2f}".replace(",", " ").replace(".", ",")
    return f"{formatted} ₽"


def _as_date(value):
    if value is None:
        return None
    if isinstance(value, datetime):
        return value.date()
    if isinstance(value, date):
        return value
    try:
        return datetime.fromisoformat(str(value)[:10]).date()
    except ValueError:
        return None


def fmt_date(value) -> str:
    parsed = _as_date(value)
    return parsed.strftime("%d.%m.%Y") if parsed else "—"


def fmt_datetime(value) -> str:
    if value is None:
        return "—"
    if isinstance(value, str):
        try:
            value = datetime.fromisoformat(value)
        except ValueError:
            return value
    if isinstance(value, datetime):
        return value.strftime("%d.%m.%Y %H:%M")
    return str(value)


def status_class(value: str | None) -> str:
    text = (value or "").strip().lower()
    if text in {
        "активна",
        "доступен",
        "завершён",
        "завершен",
        "подтверждена",
        "оплачен",
        "success",
        "работает",
        "отличное",
    }:
        return "badge badge-success"
    if text in {"просрочена", "отменена", "списан", "требует ремонта", "error", "уволен"}:
        return "badge badge-danger"
    if text in {"на обслуживании", "новая", "черновик", "warning", "удовлетворительное"}:
        return "badge badge-warning"
    if text in {"возвращена", "преобразована", "архив", "info", "хорошее"}:
        return "badge badge-neutral"
    return "badge badge-neutral"


def initials(name: str | None) -> str:
    if not name:
        return "?"
    parts = [part for part in name.split() if part]
    return "".join(part[0] for part in parts[:2]).upper() or "?"


def build_nav() -> list[dict]:
    user = g.get("user")
    if not user:
        return []

    role = user.get("RoleCode")
    if role == "RENTER":
        return [
            {
                "section": "Личный кабинет",
                "items": [
                    {"label": "Обзор", "endpoint": "portal.index"},
                    {"label": "Мои аренды", "endpoint": "portal.rentals"},
                    {"label": "Мои бронирования", "endpoint": "portal.reservations"},
                    {"label": "Новое бронирование", "endpoint": "portal.reservation_new"},
                ],
            },
            {
                "section": "Аккаунт",
                "items": [
                    {"label": "Настройки", "endpoint": "auth.settings"},
                    {"label": "Безопасность", "endpoint": "auth.profile"},
                ],
            },
        ]

    sections: list[dict] = [
        {
            "section": "Обзор",
            "items": [
                {"label": "Панель управления", "endpoint": "main.dashboard", "permission": "dashboard.view"},
            ],
        },
        {
            "section": "Аренда",
            "items": [
                {"label": "Договоры", "endpoint": "rentals.index", "permission": "rentals.view"},
                {"label": "Бронирования", "endpoint": "reservations.index", "permission": "reservations.view"},
                {"label": "Клиенты", "endpoint": "clients.index", "permission": "clients.view"},
                {"label": "Инструменты", "endpoint": "instruments.index", "permission": "instruments.view"},
            ],
        },
        {
            "section": "Склад и сервис",
            "items": [
                {"label": "Обслуживание", "endpoint": "maintenance.index", "permission": "maintenance.view"},
                {"label": "Поставщики", "endpoint": "suppliers.index", "permission": "suppliers.view"},
                {"label": "Поставки", "endpoint": "supplies.index", "permission": "supplies.view"},
            ],
        },
        {
            "section": "Аналитика",
            "items": [
                {"label": "Отчёты", "endpoint": "reports.index", "permission": "reports.view"},
            ],
        },
        {
            "section": "Администрирование",
            "items": [
                {"label": "Пользователи", "endpoint": "admin.users", "permission": "users.view"},
                {"label": "Роли и права", "endpoint": "admin.roles", "permission": "roles.manage"},
                {"label": "Аудит", "endpoint": "admin.audit_log", "permission": "audit.view"},
                {"label": "Резервное копирование", "endpoint": "admin.backup", "permission": "settings.manage"},
                {"label": "Настройки", "endpoint": "auth.settings"},
            ],
        },
    ]

    result = []
    for section in sections:
        items = [
            item
            for item in section["items"]
            if not item.get("permission") or has_permission(item["permission"])
        ]
        if items:
            result.append({"section": section["section"], "items": items})
    return result


def create_app(config_object: type[Config] = Config) -> Flask:
    app = Flask(__name__, instance_relative_config=False)
    app.config.from_object(config_object)
    ensure_directories()

    handler = logging.FileHandler(app.config["LOG_DIR"] / "app.log", encoding="utf-8")
    handler.setFormatter(
        logging.Formatter("%(asctime)s %(levelname)s %(name)s %(message)s")
    )
    handler.setLevel(logging.INFO)
    app.logger.addHandler(handler)
    app.logger.setLevel(logging.INFO)

    app.teardown_appcontext(close_db)

    @app.before_request
    def load_context() -> None:
        g.correlation_id = request.headers.get("X-Request-ID") or uuid.uuid4().hex
        if request.endpoint == "static":
            return
        load_logged_in_user()
        if g.get("user"):
            settings = query_one(
                """
                SELECT Theme, Language, DateFormat, Currency, PageSize,
                       DefaultFilters, VisibleColumns
                FROM dbo.UserSettings WHERE UserID = ?
                """,
                (g.user["UserID"],),
            )
            g.settings = settings or dict(DEFAULT_SETTINGS)
            g.unread_count = scalar(
                "SELECT COUNT(*) FROM dbo.Notifications WHERE UserID = ? AND IsRead = 0",
                (g.user["UserID"],),
            ) or 0

    @app.after_request
    def apply_headers(response):
        response = cors_headers(response)
        response = security_headers(response)
        response.headers.setdefault("X-Request-ID", g.get("correlation_id", ""))
        return response

    def page_url(page: int) -> str:
        args = request.args.to_dict(flat=True)
        args["page"] = page
        if request.view_args:
            args.update(request.view_args)
        return url_for(request.endpoint, **args)

    @app.context_processor
    def inject_layout():
        return {
            "page_url": page_url,
            "current_user": g.get("user"),
            "settings": g.get("settings") or dict(DEFAULT_SETTINGS),
            "unread_count": g.get("unread_count", 0),
            "can": has_permission,
            "csrf_token": csrf_token,
            "nav": build_nav(),
            "app_name": app.config["APP_NAME"],
            "app_version": app.config["APP_VERSION"],
            "fmt_money": fmt_money,
            "fmt_date": fmt_date,
            "fmt_datetime": fmt_datetime,
            "status_class": status_class,
            "initials": initials,
            "today": date.today(),
        }

    from blueprints.admin import bp as admin_bp
    from blueprints.api import bp as api_bp
    from blueprints.auth import bp as auth_bp
    from blueprints.catalog import bp as catalog_bp, instruments_bp
    from blueprints.main import bp as main_bp
    from blueprints.operations import (
        maintenance_bp,
        supplies_bp,
        suppliers_bp,
    )
    from blueprints.portal import bp as portal_bp
    from blueprints.reservations import bp as reservations_bp
    from blueprints.rentals import bp as rentals_bp
    from blueprints.reports import bp as reports_bp

    app.register_blueprint(auth_bp)
    app.register_blueprint(main_bp)
    app.register_blueprint(catalog_bp)
    app.register_blueprint(instruments_bp)
    app.register_blueprint(rentals_bp)
    app.register_blueprint(reservations_bp)
    app.register_blueprint(maintenance_bp)
    app.register_blueprint(suppliers_bp)
    app.register_blueprint(supplies_bp)
    app.register_blueprint(reports_bp)
    app.register_blueprint(admin_bp)
    app.register_blueprint(portal_bp)
    app.register_blueprint(api_bp)

    register_error_handlers(app)

    @app.route("/")
    def home():
        if not g.get("user"):
            return redirect(url_for("auth.login"))
        return redirect(url_for("main.dashboard"))

    @app.errorhandler(HTTPException)
    def handle_http_error(error: HTTPException):
        if request.path.startswith("/api/"):
            return (
                {
                    "error": {
                        "code": error.name.upper().replace(" ", "_"),
                        "message": error.description,
                    }
                },
                error.code,
            )
        return (
            render_template(
                "errors/error.html",
                title=error.name,
                status=error.code,
                message=error.description,
            ),
            error.code,
        )

    return app


app = create_app()


if __name__ == "__main__":
    app.run(
        host=app.config.get("HOST", "127.0.0.1"),
        port=app.config.get("PORT", 5000),
        debug=app.config.get("DEBUG", False),
    )
