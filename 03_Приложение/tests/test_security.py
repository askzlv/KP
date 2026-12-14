import re

from security import get_permissions, get_user_by_username, verify_password


def _csrf(client) -> str:
    response = client.get("/login")
    match = re.search(r'name="csrf_token"\s+value="([^"]+)"', response.get_data(as_text=True))
    assert match
    return match.group(1)


def test_legacy_sha2_user_password():
    user = get_user_by_username("admin")
    assert user is not None
    assert user["PasswordAlgorithm"] == "SHA2_256"
    assert verify_password("Admin123!", user["PasswordHash"], user["PasswordSalt"], "SHA2_256")


def test_bcrypt_portal_user_password():
    user = get_user_by_username("client1")
    assert user is not None
    assert user["PasswordAlgorithm"] == "bcrypt"
    assert user["ClientID"] == 1
    assert verify_password("Client123!", user["PasswordHash"], user["PasswordSalt"], "bcrypt")
    assert not verify_password("wrong", user["PasswordHash"], user["PasswordSalt"], "bcrypt")


def test_role_permission_sets_are_hierarchical(db):
    admin = get_permissions(1)
    manager = get_permissions(2)
    client = get_permissions(5)
    assert len(admin) == 36
    assert manager < admin
    assert client < admin
    assert client == {"portal.client", "reservations.view", "reservations.create"}


def test_csrf_is_required_on_login(client):
    response = client.post("/login", data={"username": "admin", "password": "Admin123!"})
    assert response.status_code == 403


def test_api_token_and_refresh_flow(client):
    response = client.post("/api/auth/token", json={"username": "manager", "password": "Manager123!"})
    assert response.status_code == 200
    payload = response.get_json()
    assert payload["token_type"] == "Bearer"
    assert payload["user"]["role"] == "Менеджер по работе с арендатором"
    assert payload["user"]["role_code"] == "RENTAL_MANAGER"
    headers = {"Authorization": f"Bearer {payload['access_token']}"}
    assert client.get("/api/me", headers=headers).status_code == 200

    refresh = client.post("/api/auth/refresh", json={"refresh_token": payload["refresh_token"]})
    assert refresh.status_code == 200
    assert refresh.get_json()["access_token"] != payload["access_token"]


def test_api_logout_revokes_refresh_token(client):
    payload = client.post(
        "/api/auth/token", json={"username": "manager", "password": "Manager123!"}
    ).get_json()
    logout = client.post("/api/auth/logout", json={"refresh_token": payload["refresh_token"]})
    assert logout.status_code == 200
    reused = client.post("/api/auth/refresh", json={"refresh_token": payload["refresh_token"]})
    assert reused.status_code == 401
    assert reused.get_json()["error"]["code"] == "INVALID_REFRESH_TOKEN"


def test_api_logout_accepts_empty_body(client):
    assert client.post("/api/auth/logout").status_code == 200


def test_api_rejects_bad_credentials(client):
    response = client.post("/api/auth/token", json={"username": "admin", "password": "definitely-wrong"})
    assert response.status_code == 401
    assert response.get_json()["error"]["code"] == "INVALID_CREDENTIALS"


def test_security_headers_are_present(client):
    response = client.get("/login")
    assert response.status_code == 200
    assert response.headers["X-Content-Type-Options"] == "nosniff"
    assert response.headers["X-Frame-Options"] == "DENY"
    assert "Content-Security-Policy" in response.headers
    assert response.headers["Referrer-Policy"] == "strict-origin-when-cross-origin"


def test_login_rejects_sql_injection(client):
    token = _csrf(client)
    response = client.post(
        "/login",
        data={"username": "' OR 1=1 --", "password": "x", "csrf_token": token},
    )
    assert response.status_code == 200
    assert "Неверный логин или пароль" in response.get_data(as_text=True)


def test_login_escapes_reflected_username(client):
    token = _csrf(client)
    response = client.post(
        "/login",
        data={"username": "<script>alert(1)</script>", "password": "x", "csrf_token": token},
    )
    text = response.get_data(as_text=True)
    assert "<script>alert(1)</script>" not in text
    assert "&lt;script&gt;" in text


def test_manager_cannot_manage_roles(client, login_as):
    login_as("manager", "Manager123!")
    assert client.get("/admin/roles").status_code == 403


def test_technician_cannot_open_finance(client, login_as):
    login_as("tech", "Technician123!")
    assert client.get("/rentals/").status_code == 403
    assert client.get("/reports/").status_code == 403


def test_api_requires_token(client):
    response = client.get("/api/me")
    assert response.status_code == 401
    assert response.get_json()["error"]["code"] == "UNAUTHORIZED"


def test_api_rejects_tampered_token(client):
    token = client.post(
        "/api/auth/token", json={"username": "manager", "password": "Manager123!"}
    ).get_json()["access_token"]
    response = client.get("/api/me", headers={"Authorization": f"Bearer {token[:-2]}xx"})
    assert response.status_code == 401
    assert response.get_json()["error"]["code"] == "TOKEN_INVALID"


def test_api_write_requires_csrf_for_session(client, login_as):
    login_as("manager", "Manager123!")
    response = client.post("/api/clients", json={"LastName": "Тест"})
    assert response.status_code == 403
    assert response.get_json()["error"]["code"] == "CSRF"


def test_renter_cannot_open_database_backup(client, login_as):
    login_as("client1", "Client123!")
    assert client.get("/admin/backup").status_code == 403


def test_login_rate_limit_blocks_after_five_failures(client):
    token = _csrf(client)
    username = "rate_limit_probe_user"
    for _ in range(5):
        response = client.post(
            "/login",
            data={"username": username, "password": "wrong", "csrf_token": token},
        )
        assert response.status_code == 200
    response = client.post(
        "/login",
        data={"username": username, "password": "wrong", "csrf_token": token},
    )
    assert response.status_code == 200
    assert "Слишком много неудачных попыток" in response.get_data(as_text=True)
