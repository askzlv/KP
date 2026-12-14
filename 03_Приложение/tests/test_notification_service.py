import uuid

import pytest

from microservices.notification_service.app import create_app


@pytest.fixture
def notification_app():
    app = create_app()
    app.config.update(TESTING=True)
    return app


@pytest.fixture
def notification_client(notification_app):
    return notification_app.test_client()


def _client_user_id(db):
    user_id = db["scalar"]("SELECT UserID FROM dbo.Users WHERE ClientID = 1")
    assert user_id
    return int(user_id)


def test_notification_service_health(notification_client):
    response = notification_client.get("/health")
    assert response.status_code == 200
    payload = response.get_json()
    assert payload["status"] == "ok"
    assert payload["service"] == "notification-service"
    assert payload["database"] == "ok"


def test_notification_service_crud(notification_client, db):
    user_id = _client_user_id(db)
    title = f"pytest-notification-{uuid.uuid4().hex}"
    notification_id = None
    try:
        response = notification_client.post(
            "/notifications",
            json={
                "user_id": user_id,
                "title": title,
                "message": "Проверка микросервиса уведомлений.",
                "kind": "INFO",
                "link": "/portal/reservations",
            },
        )
        assert response.status_code == 201, response.get_data(as_text=True)
        notification_id = response.get_json()["notification"]["NotificationID"]
        assert notification_id

        response = notification_client.get(f"/notifications?user_id={user_id}&limit=100")
        assert response.status_code == 200
        assert any(item["NotificationID"] == notification_id for item in response.get_json()["items"])

        response = notification_client.post(
            f"/notifications/{notification_id}/read",
            json={"user_id": user_id},
        )
        assert response.status_code == 200
        assert response.get_json()["notification"]["IsRead"] is True

        response = notification_client.get(f"/notifications/unread-count?user_id={user_id}")
        assert response.status_code == 200
        assert isinstance(response.get_json()["unread_count"], int)
    finally:
        if notification_id:
            notification_client.delete(f"/notifications/{notification_id}?user_id={user_id}")


def test_notification_service_validation(notification_client, db):
    user_id = _client_user_id(db)
    response = notification_client.post("/notifications", json={"user_id": user_id, "title": ""})
    assert response.status_code == 400
    assert response.get_json()["error"]["code"] == "VALIDATION"

    response = notification_client.post(
        "/notifications",
        json={"user_id": 999999999, "title": "Нет пользователя"},
    )
    assert response.status_code == 404
    assert response.get_json()["error"]["code"] == "USER_NOT_FOUND"


def test_notification_service_key(notification_app, notification_client, db):
    notification_app.config["SERVICE_API_KEY"] = "test-secret"
    user_id = _client_user_id(db)
    response = notification_client.post(
        "/notifications",
        json={"user_id": user_id, "title": "Без ключа"},
    )
    assert response.status_code == 401
    response = notification_client.post(
        "/notifications",
        headers={"X-Service-Key": "test-secret"},
        json={"user_id": user_id, "title": ""},
    )
    assert response.status_code == 400
