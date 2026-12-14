# -*- coding: utf-8 -*-
from __future__ import annotations

import json
import logging
import os
from typing import Any
from urllib import error, request

logger = logging.getLogger(__name__)

DEFAULT_SERVICE_URL = "http://127.0.0.1:5001"


def _base_url() -> str:
    return (os.environ.get("NOTIFICATION_SERVICE_URL") or DEFAULT_SERVICE_URL).rstrip("/")


def _headers() -> dict[str, str]:
    headers = {"Content-Type": "application/json"}
    api_key = os.environ.get("NOTIFICATION_API_KEY") or ""
    if api_key:
        headers["X-Service-Key"] = api_key
    return headers


def create_notification(
    user_id: int,
    title: str,
    message: str | None = None,
    kind: str = "INFO",
    link: str | None = None,
    timeout: float = 1.0,
) -> dict[str, Any] | None:
    payload = {
        "user_id": int(user_id),
        "title": title,
        "message": message,
        "kind": kind,
        "link": link,
    }
    body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    http_request = request.Request(
        f"{_base_url()}/notifications",
        data=body,
        headers=_headers(),
        method="POST",
    )
    try:
        with request.urlopen(http_request, timeout=timeout) as response:
            data = response.read().decode("utf-8")
            return json.loads(data) if data else None
    except (error.URLError, TimeoutError, OSError, ValueError) as exc:
        logger.warning("notification service unavailable: %s", exc)
        return None
    except Exception as exc:
        logger.warning("notification service call failed: %s", exc)
        return None


def unread_count(user_id: int, timeout: float = 1.0) -> int | None:
    http_request = request.Request(
        f"{_base_url()}/notifications/unread-count?user_id={int(user_id)}",
        headers=_headers(),
        method="GET",
    )
    try:
        with request.urlopen(http_request, timeout=timeout) as response:
            data = json.loads(response.read().decode("utf-8"))
            return int(data.get("unread_count", 0))
    except Exception as exc:
        logger.warning("notification service unavailable: %s", exc)
        return None
