import pytest


def test_no_negative_financial_values(db):
    assert db["scalar"]("SELECT COUNT(*) FROM dbo.Rentals WHERE TotalAmount < 0") == 0
    assert db["scalar"]("SELECT COUNT(*) FROM dbo.Payments WHERE Amount <= 0") == 0
    assert db["scalar"]("SELECT COUNT(*) FROM dbo.Returns WHERE DamageFee < 0 OR LateFee < 0") == 0


def test_rental_lines_are_consistent(db):
    count = db["scalar"](
        """
        SELECT COUNT(*) FROM dbo.RentalItems
        WHERE DailyRate <= 0 OR RentalDays <= 0
        """
    )
    assert count == 0


def test_reservation_dates_are_valid(db):
    assert db["scalar"]("SELECT COUNT(*) FROM dbo.Reservations WHERE EndDate < StartDate") == 0


def test_reservation_statuses_are_valid(db):
    count = db["scalar"](
        """
        SELECT COUNT(*) FROM dbo.Reservations
        WHERE Status NOT IN (N'Новая', N'Подтверждена', N'Отменена', N'Преобразована')
        """
    )
    assert count == 0


def test_user_settings_seeded(db):
    assert db["scalar"]("SELECT COUNT(*) FROM dbo.Users") == db["scalar"](
        "SELECT COUNT(*) FROM dbo.UserSettings"
    )


def test_price_catalog_has_seed_items(db):
    assert db["scalar"]("SELECT COUNT(*) FROM dbo.SupplierPriceItems") == 6


@pytest.mark.parametrize("username", ["admin", "manager", "equipment", "tech", "client1"])
def test_demo_user_is_active(db, username):
    assert db["scalar"]("SELECT IsActive FROM dbo.Users WHERE Username = ?", (username,)) == 1
