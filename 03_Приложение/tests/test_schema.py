import pytest


@pytest.mark.parametrize(
    "object_type,name",
    [
        ("TABLE", "Users"),
        ("TABLE", "Permissions"),
        ("TABLE", "RolePermissions"),
        ("TABLE", "Reservations"),
        ("TABLE", "SupplierPriceLists"),
        ("TABLE", "Notifications"),
        ("VIEW", "vw_UserPermissions"),
        ("VIEW", "vw_ClientPortalRentals"),
        ("VIEW", "vw_ReservationCalendar"),
        ("VIEW", "vw_SupplierPriceCatalog"),
        ("VIEW", "vw_Report_RevenueByCategory"),
        ("VIEW", "vw_Report_InventoryStatus"),
    ],
)
def test_schema_objects_exist(db, object_type, name):
    count = db["scalar"](
        """
        SELECT COUNT(*) FROM INFORMATION_SCHEMA.ROUTINES
        WHERE ROUTINE_TYPE = ? AND ROUTINE_NAME = ?
        """,
        (object_type, name),
    )
    if object_type == "VIEW":
        count = db["scalar"](
            "SELECT COUNT(*) FROM INFORMATION_SCHEMA.VIEWS WHERE TABLE_NAME = ?", (name,)
        )
    else:
        count = db["scalar"](
            "SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_NAME = ? AND TABLE_TYPE = ?",
            (name, "BASE TABLE"),
        )
    assert count == 1


@pytest.mark.parametrize(
    "procedure",
    [
        "sp_App_Users_Insert",
        "sp_App_Users_Update",
        "sp_App_Users_SetPassword",
        "sp_App_Reservations_Create",
        "sp_App_Reservations_SetStatus",
        "sp_App_Rentals_CreateFromJson",
        "sp_App_Supplies_CreateFromJson",
    ],
)
def test_app_procedures_exist(db, procedure):
    count = db["scalar"](
        "SELECT COUNT(*) FROM INFORMATION_SCHEMA.ROUTINES WHERE ROUTINE_TYPE = 'PROCEDURE' AND ROUTINE_NAME = ?",
        (procedure,),
    )
    assert count == 1


def test_rbac_seed_loaded(db):
    assert db["scalar"]("SELECT COUNT(*) FROM dbo.Roles") == 5
    assert db["scalar"]("SELECT COUNT(*) FROM dbo.Permissions") == 36
    assert db["scalar"]("SELECT COUNT(*) FROM dbo.Users") == 5
    assert db["scalar"]("SELECT COUNT(*) FROM dbo.RolePermissions WHERE RoleID = 1") == 36


def test_portal_data_is_partitioned(db):
    client_id = db["scalar"]("SELECT ClientID FROM dbo.Users WHERE Username = 'client1'")
    other_count = db["scalar"](
        """
        SELECT COUNT(*) FROM dbo.vw_ClientPortalRentals
        WHERE ClientID <> ?
        """,
        (client_id,),
    )
    assert other_count > 0
    assert db["scalar"](
        """
        SELECT COUNT(*) FROM dbo.vw_ClientPortalRentals
        WHERE ClientID = ?
        """,
        (client_id,),
    ) > 0


def test_reservation_overlap_trigger_exists(db):
    name = db["scalar"](
        """
        SELECT TOP (1) tr.name FROM sys.triggers AS tr
            INNER JOIN sys.tables AS t ON t.object_id = tr.parent_id
        WHERE t.name = 'Reservations' AND tr.name = 'trg_Reservations_CheckOverlap'
        """
    )
    assert name == "trg_Reservations_CheckOverlap"
