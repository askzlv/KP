# -*- coding: utf-8 -*-
from __future__ import annotations

import logging
import re
from dataclasses import dataclass
from typing import Any

import pyodbc
from flask import Flask, jsonify, render_template, request

logger = logging.getLogger(__name__)


SQL_MESSAGES: dict[int, str] = {
    51001: "Клиент не найден или удалён.",
    51002: "Некорректный телефон.",
    51003: "Паспорт уже зарегистрирован.",
    51004: "Клиент с таким телефоном уже существует.",
    51005: "Клиент с таким e-mail уже существует.",
    51010: "Инвентарный номер обязателен.",
    51011: "Инструмент, категория или производитель не найдены.",
    51012: "Инструмент недоступен для аренды.",
    51013: "Нельзя списать инструмент, который находится в аренде.",
    51014: "Договор не найден.",
    51016: "Платёж превышает остаток задолженности.",
    51017: "Недопустимый способ или тип платежа.",
    51018: "Нельзя отменить договор, по которому уже поступила оплата.",
    51019: "Оклад ниже базового.",
    51020: "Нельзя удалить клиента с активной арендой.",
    51021: "Инструмент уже включён в поставку.",
    51022: "Поставщик или поставка не найдены.",
    51023: "Некорректные даты договора.",
    51024: "Неверный логин или пароль.",
    51026: "Не указаны инструменты.",
    51027: "Инструмент уже включён в договор.",
    51028: "Инструмент забронирован на выбранный период.",
    51029: "Инструмент находится в аренде.",
    51031: "Дата возврата раньше даты аренды.",
    51032: "Повторный возврат или отмена.",
    51033: "Запись об обслуживании не найдена.",
    51034: "Сотрудник или должность не найдены; сотрудник уволен.",
    51035: "Ошибка учётной записи.",
    51036: "Отрицательная или нулевая сумма или стоимость.",
    51038: "Недопустимое состояние инструмента.",
    51040: "Инструмент уже на обслуживании или обслуживание завершено.",
    51042: "Некорректный период отчёта.",
    51044: "Старый пароль указан неверно.",
    51045: "Пароль должен содержать не менее 8 символов.",
    51048: "Нельзя изменить завершённый договор.",
    51050: "Инструмент с таким серийным номером уже существует.",
    51051: "Инструмент с таким инвентарным номером уже существует.",
    51052: "Количество дней аренды должно быть больше нуля.",
    51053: "Нельзя добавить платёж по отменённому договору.",
    51054: "Сумма превышает остаток залога.",
    51060: "Бронирование не найдено.",
    51061: "Некорректные даты или статус бронирования.",
    51062: "Инструмент уже забронирован на выбранный период.",
    51063: "Завершённое бронирование нельзя изменить.",
    51064: "Некорректные настройки пользователя.",
    51065: "Не указаны позиции поставки.",
    2601: "Нарушено ограничение уникальности.",
    2627: "Нарушено ограничение уникальности.",
    547: "Нарушено ограничение ссылочной целостности.",
    8152: "Слишком длинное значение поля.",
    8114: "Некорректный формат значения.",
}


@dataclass
class AppError(Exception):
    message: str
    status: int = 400
    code: str = "BAD_REQUEST"
    details: Any = None

    def __str__(self) -> str:
        return self.message


def parse_sql_error(error: BaseException) -> tuple[int | None, str]:
    text = str(error)
    match = re.search(r"\((\d+)\)", text)
    code = int(match.group(1)) if match else None
    if code in SQL_MESSAGES:
        return code, SQL_MESSAGES[code]
    match = re.search(r"\[SQL Server\](.*?)(?:\(|$)", text, re.S)
    message = match.group(1).strip() if match else text
    return code, message


def is_api() -> bool:
    return request.path.startswith("/api/") or request.accept_mimetypes.best == "application/json"


def register_error_handlers(app: Flask) -> None:
    @app.errorhandler(AppError)
    def handle_app_error(error: AppError):
        if is_api():
            payload = {
                "error": {
                    "code": error.code,
                    "message": error.message,
                    "details": error.details,
                }
            }
            return jsonify(payload), error.status
        return (
            render_template(
                "errors/error.html",
                title="Ошибка",
                status=error.status,
                message=error.message,
            ),
            error.status,
        )

    @app.errorhandler(400)
    def handle_400(error):
        if is_api():
            return jsonify({"error": {"code": "BAD_REQUEST", "message": "Некорректный запрос."}}), 400
        return render_template("errors/error.html", title="Некорректный запрос", status=400, message="Проверьте введённые данные."), 400

    @app.errorhandler(401)
    def handle_401(error):
        if is_api():
            return jsonify({"error": {"code": "UNAUTHORIZED", "message": "Требуется авторизация."}}), 401
        return render_template("errors/error.html", title="Требуется вход", status=401, message="Войдите в систему."), 401

    @app.errorhandler(403)
    def handle_403(error):
        if is_api():
            return jsonify({"error": {"code": "FORBIDDEN", "message": "Недостаточно прав."}}), 403
        return render_template("errors/error.html", title="Доступ запрещён", status=403, message="У вашей роли нет доступа к этому разделу."), 403

    @app.errorhandler(404)
    def handle_404(error):
        if is_api():
            return jsonify({"error": {"code": "NOT_FOUND", "message": "Объект не найден."}}), 404
        return render_template("errors/error.html", title="Страница не найдена", status=404, message="Проверьте адрес или вернитесь на dashboard."), 404

    @app.errorhandler(413)
    def handle_413(error):
        if is_api():
            return jsonify({"error": {"code": "PAYLOAD_TOO_LARGE", "message": "Файл слишком большой."}}), 413
        return render_template("errors/error.html", title="Файл слишком большой", status=413, message="Максимальный размер файла — 16 МБ."), 413

    @app.errorhandler(pyodbc.Error)
    def handle_database_error(error):
        logger.exception("Database error")
        if is_api():
            return (
                jsonify(
                    {
                        "error": {
                            "code": "DATABASE_UNAVAILABLE",
                            "message": "База данных временно недоступна.",
                        }
                    }
                ),
                503,
            )
        return (
            render_template(
                "errors/error.html",
                title="База данных недоступна",
                status=503,
                message="Сервис временно недоступен. Повторите попытку позже.",
            ),
            503,
        )

    @app.errorhandler(500)
    def handle_500(error):
        logger.exception("Unhandled application error")
        if is_api():
            return jsonify({"error": {"code": "INTERNAL", "message": "Внутренняя ошибка сервера."}}), 500
        return render_template("errors/error.html", title="Внутренняя ошибка", status=500, message="Ошибка записана в журнал. Попробуйте ещё раз."), 500
