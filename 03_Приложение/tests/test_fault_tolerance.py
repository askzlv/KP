from urllib import error

import blueprints.api as api_module
from services import notification_client


def test_api_health_returns_503_when_database_unavailable(client, monkeypatch):
    def fail(*args, **kwargs):
        raise RuntimeError("database is down")

    monkeypatch.setattr(api_module, "scalar", fail)
    response = client.get("/api/health")
    assert response.status_code == 503
    payload = response.get_json()
    assert payload["status"] == "error"
    assert payload["database"] == "error"


def test_notification_client_does_not_break_business_flow(monkeypatch):
    def fail(*args, **kwargs):
        raise error.URLError("notification service is down")

    monkeypatch.setattr(notification_client.request, "urlopen", fail)
    result = notification_client.create_notification(
        user_id=1,
        title="Проверка отказоустойчивости",
        message="Сервис недоступен.",
        timeout=0.1,
    )
    assert result is None
