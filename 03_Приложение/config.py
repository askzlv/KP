# -*- coding: utf-8 -*-
from __future__ import annotations

import os
from datetime import timedelta
from pathlib import Path


def load_dotenv(path: Path) -> None:
    if not path.exists():
        return
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip().strip('"').strip("'")
        os.environ.setdefault(key, value)


BASE_DIR = Path(__file__).resolve().parent
load_dotenv(BASE_DIR / ".env")


def _bool(name: str, default: bool = False) -> bool:
    return os.environ.get(name, str(default)).lower() in {"1", "true", "yes", "on"}


def _int(name: str, default: int) -> int:
    try:
        return int(os.environ.get(name, default))
    except (TypeError, ValueError):
        return default


def _secret_key() -> str:
    value = os.environ.get("SECRET_KEY")
    if value:
        return value
    key_file = BASE_DIR / "instance" / "secret_key"
    if key_file.exists():
        stored = key_file.read_text(encoding="utf-8").strip()
        if stored:
            return stored
    import secrets

    generated = secrets.token_urlsafe(48)
    key_file.parent.mkdir(parents=True, exist_ok=True)
    key_file.write_text(generated, encoding="utf-8")
    return generated


class Config:
    APP_NAME = "MusicRental"
    APP_VERSION = "2.0.0"
    DEBUG = _bool("FLASK_DEBUG", False)
    HOST = os.environ.get("FLASK_HOST", "127.0.0.1")
    PORT = _int("FLASK_PORT", 5000)
    SECRET_KEY = _secret_key()
    JWT_SECRET = os.environ.get("JWT_SECRET", SECRET_KEY)
    JWT_ALGORITHM = "HS256"
    JWT_ACCESS_MINUTES = _int("JWT_ACCESS_MINUTES", 20)
    JWT_REFRESH_DAYS = _int("JWT_REFRESH_DAYS", 7)

    DB_CONNECTION_STRING = os.environ.get(
        "DB_CONNECTION_STRING",
        (
            "DRIVER={ODBC Driver 17 for SQL Server};"
            "SERVER=.\\SQLEXPRESS;"
            "DATABASE=MusicRentalDB;"
            "Trusted_Connection=yes;"
            "TrustServerCertificate=yes;"
            "MARS_Connection=yes;"
        ),
    )
    DB_TIMEOUT = _int("DB_TIMEOUT", 10)

    SESSION_COOKIE_HTTPONLY = True
    SESSION_COOKIE_SAMESITE = "Lax"
    SESSION_COOKIE_SECURE = _bool("SESSION_COOKIE_SECURE", False)
    PERMANENT_SESSION_LIFETIME = timedelta(minutes=_int("SESSION_MINUTES", 30))
    MAX_CONTENT_LENGTH = _int("MAX_CONTENT_LENGTH_MB", 16) * 1024 * 1024

    ALLOWED_ORIGINS = [
        item.strip()
        for item in os.environ.get(
            "ALLOWED_ORIGINS", "http://127.0.0.1:5000,http://localhost:5000"
        ).split(",")
        if item.strip()
    ]
    TRUST_PROXY = _bool("TRUST_PROXY", False)

    UPLOAD_DIR = Path(os.environ.get("UPLOAD_DIR", BASE_DIR / "uploads"))
    LOG_DIR = Path(os.environ.get("LOG_DIR", BASE_DIR.parent / "05_Отчёты" / "logs"))
    BACKUP_DIR = Path(os.environ.get("BACKUP_DIR", BASE_DIR.parent / "05_Отчёты" / "backup"))

    DEFAULT_PAGE_SIZE = _int("DEFAULT_PAGE_SIZE", 20)
    MAX_PAGE_SIZE = _int("MAX_PAGE_SIZE", 100)
    CURRENCY = os.environ.get("CURRENCY", "RUB")
    CURRENCY_SYMBOL = os.environ.get("CURRENCY_SYMBOL", "₽")
    DEFAULT_LOCALE = os.environ.get("DEFAULT_LOCALE", "ru")

    LOGIN_MAX_ATTEMPTS = _int("LOGIN_MAX_ATTEMPTS", 5)
    LOGIN_LOCK_MINUTES = _int("LOGIN_LOCK_MINUTES", 15)
    DEMO_MODE = _bool("DEMO_MODE", True)
    ENABLE_SCHEDULER = _bool("ENABLE_SCHEDULER", False)


def ensure_directories() -> None:
    for path in (Config.UPLOAD_DIR, Config.LOG_DIR, Config.BACKUP_DIR):
        path.mkdir(parents=True, exist_ok=True)
