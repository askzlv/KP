import pytest


ADMIN_PAGES = [
    "/dashboard",
    "/clients/",
    "/clients/1",
    "/clients/new",
    "/instruments/",
    "/instruments/1",
    "/instruments/new",
    "/rentals/",
    "/rentals/1",
    "/rentals/new",
    "/reservations/",
    "/reservations/new",
    "/maintenance/",
    "/maintenance/new",
    "/suppliers/",
    "/suppliers/1",
    "/suppliers/new",
    "/supplies/",
    "/supplies/1",
    "/supplies/new",
    "/reports/",
    "/admin/users",
    "/admin/users/new",
    "/admin/roles",
    "/admin/audit",
    "/admin/backup",
    "/profile",
    "/settings",
]


def test_login_page_has_demo_accounts(client):
    response = client.get("/login")
    assert response.status_code == 200
    text = response.get_data(as_text=True)
    assert 'name="csrf_token"' in text
    assert "data-demo-user=\"admin\"" in text
    assert "data-demo-user=\"client1\"" in text


@pytest.mark.parametrize("path", ADMIN_PAGES)
def test_admin_pages_render(client, login_as, path):
    login_as("admin", "Admin123!")
    response = client.get(path)
    assert response.status_code == 200, path
    assert b"</html>" in response.data


def test_home_redirects_to_login(client):
    response = client.get("/")
    assert response.status_code == 302
    assert "/login" in response.headers["Location"]


def test_client_is_redirected_from_staff_dashboard(client, login_as):
    login_as("client1", "Client123!")
    response = client.get("/dashboard")
    assert response.status_code == 302
    assert "/portal/" in response.headers["Location"]


@pytest.mark.parametrize(
    "path",
    ["/clients/", "/rentals/", "/reservations/", "/reservations/new", "/reports/", "/admin/users"],
)
def test_client_cannot_open_staff_pages(client, login_as, path):
    login_as("client1", "Client123!")
    assert client.get(path).status_code == 403


@pytest.mark.parametrize("path", ["/clients/", "/rentals/", "/admin/users"])
def test_equipment_manager_cannot_open_client_pages(client, login_as, path):
    login_as("equipment", "Equipment123!")
    assert client.get(path).status_code == 403


def test_portal_rental_is_limited_to_owner(client, login_as, db):
    login_as("client1", "Client123!")
    own_id = db["scalar"]("SELECT TOP (1) RentalID FROM dbo.Rentals WHERE ClientID = 1")
    other_id = db["scalar"]("SELECT TOP (1) RentalID FROM dbo.Rentals WHERE ClientID <> 1")
    assert own_id and other_id
    assert client.get(f"/portal/rentals/{own_id}").status_code == 200
    assert client.get(f"/portal/rentals/{other_id}").status_code == 302


@pytest.mark.parametrize(
    "report",
    ["revenue_by_month", "category_revenue", "instrument_utilization", "debtors", "inventory_status", "reservations"],
)
def test_csv_exports(client, login_as, report):
    login_as("admin", "Admin123!")
    response = client.get(f"/reports/export/{report}.csv")
    assert response.status_code == 200
    assert response.mimetype == "text/csv"
    assert response.data.startswith(b"\xef\xbb\xbf")


def test_error_page_renders(client):
    response = client.get("/no-such-page")
    assert response.status_code == 404
    assert "404" in response.get_data(as_text=True)


def test_api_read_endpoints(client):
    token = client.post(
        "/api/auth/token", json={"username": "admin", "password": "Admin123!"}
    ).get_json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}
    for path in ("/api/me", "/api/clients", "/api/instruments", "/api/rentals", "/api/reports/summary", "/api/notifications"):
        assert client.get(path, headers=headers).status_code == 200, path


def test_api_portal_endpoints_for_renter(client):
    token = client.post(
        "/api/auth/token", json={"username": "client1", "password": "Client123!"}
    ).get_json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}
    for path in ("/api/portal/summary", "/api/portal/rentals", "/api/portal/reservations", "/api/portal/instruments"):
        response = client.get(path, headers=headers)
        assert response.status_code == 200, path
        assert "items" in response.get_json() or "summary" in response.get_json()
