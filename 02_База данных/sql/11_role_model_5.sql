/* ============================================================
   Модель доступа курсового проекта: ровно 5 ролей и 5 учётных записей.

   Роли:
     DB_ADMIN          — Админ БД
     RENTAL_MANAGER    — Менеджер по работе с арендатором
     EQUIPMENT_MANAGER — Менеджер по оборудованию
     TECHNICIAN        — Техник
     RENTER            — Арендатор

   Учётные записи:
     admin, manager, equipment, tech, client1

   Скрипт идемпотентен: его можно запускать повторно.
   ============================================================ */

USE MusicRentalDB;
GO

SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;

BEGIN TRANSACTION;

DECLARE @AdminID INT = (SELECT UserID FROM dbo.Users WHERE Username = N'admin');
DECLARE @ManagerID INT = (SELECT UserID FROM dbo.Users WHERE Username = N'manager');
DECLARE @EquipmentID INT = (SELECT UserID FROM dbo.Users WHERE Username = N'equipment');
DECLARE @TechID INT = (SELECT UserID FROM dbo.Users WHERE Username = N'tech');
DECLARE @RenterID INT = (SELECT UserID FROM dbo.Users WHERE Username = N'client1');

IF @AdminID IS NULL OR @ManagerID IS NULL OR @EquipmentID IS NULL
   OR @TechID IS NULL OR @RenterID IS NULL
    THROW 51050, N'Не найдены все пять учётных записей: admin, manager, equipment, tech, client1.', 1;

DECLARE @RoleAdmin INT = (SELECT RoleID FROM dbo.Roles WHERE RoleCode = N'DB_ADMIN');
DECLARE @RoleRental INT = (SELECT RoleID FROM dbo.Roles WHERE RoleCode = N'RENTAL_MANAGER');
DECLARE @RoleEquipment INT = (SELECT RoleID FROM dbo.Roles WHERE RoleCode = N'EQUIPMENT_MANAGER');
DECLARE @RoleTech INT = (SELECT RoleID FROM dbo.Roles WHERE RoleCode = N'TECHNICIAN');
DECLARE @RoleRenter INT = (SELECT RoleID FROM dbo.Roles WHERE RoleCode = N'RENTER');

IF @RoleAdmin IS NULL OR @RoleRental IS NULL OR @RoleEquipment IS NULL
   OR @RoleTech IS NULL OR @RoleRenter IS NULL
    THROW 51050, N'Не найдены все пять ролей модели доступа.', 1;

/* Приводим названия ролей к терминам предметной области. */
UPDATE dbo.Roles SET RoleName = N'Админ БД',
    Description = N'Администрирование базы данных и учётных записей'
WHERE RoleCode = N'DB_ADMIN';

UPDATE dbo.Roles SET RoleName = N'Менеджер по работе с арендатором',
    Description = N'Клиенты, договоры, платежи, бронирования и возвраты'
WHERE RoleCode = N'RENTAL_MANAGER';

UPDATE dbo.Roles SET RoleName = N'Менеджер по оборудованию',
    Description = N'Инструменты, поставщики, поставки и обслуживание'
WHERE RoleCode = N'EQUIPMENT_MANAGER';

UPDATE dbo.Roles SET RoleName = N'Техник',
    Description = N'Обслуживание и состояние инструментов'
WHERE RoleCode = N'TECHNICIAN';

UPDATE dbo.Roles SET RoleName = N'Арендатор',
    Description = N'Личный кабинет: свои аренды, платежи и бронирования'
WHERE RoleCode = N'RENTER';

/* Закрепляем роли за пятью учётными записями. */
UPDATE dbo.Users SET RoleID = @RoleAdmin, ClientID = NULL, SupplierID = NULL
WHERE UserID = @AdminID;

UPDATE dbo.Users SET RoleID = @RoleRental, ClientID = NULL, SupplierID = NULL
WHERE UserID = @ManagerID;

UPDATE dbo.Users SET RoleID = @RoleEquipment, ClientID = NULL, SupplierID = NULL
WHERE UserID = @EquipmentID;

UPDATE dbo.Users SET RoleID = @RoleTech, ClientID = NULL, SupplierID = NULL
WHERE UserID = @TechID;

UPDATE dbo.Users SET RoleID = @RoleRenter, SupplierID = NULL
WHERE UserID = @RenterID;

/* Собираем лишние учётные записи и переносим их ссылки на админа БД. */
DECLARE @LegacyUsers TABLE (UserID INT PRIMARY KEY);

INSERT INTO @LegacyUsers (UserID)
SELECT UserID
FROM dbo.Users
WHERE Username NOT IN (N'admin', N'manager', N'equipment', N'tech', N'client1');

UPDATE dbo.Rentals
SET CreatedByUserID = @AdminID
WHERE CreatedByUserID IN (SELECT UserID FROM @LegacyUsers);

UPDATE dbo.RentalStatusHistory
SET ChangedByUserID = @AdminID
WHERE ChangedByUserID IN (SELECT UserID FROM @LegacyUsers);

UPDATE dbo.Reservations
SET CreatedByUserID = @AdminID
WHERE CreatedByUserID IN (SELECT UserID FROM @LegacyUsers);

UPDATE dbo.SupplierPriceLists
SET UploadedByUserID = @AdminID
WHERE UploadedByUserID IN (SELECT UserID FROM @LegacyUsers);

DELETE FROM dbo.Notifications
WHERE UserID IN (SELECT UserID FROM @LegacyUsers);

DELETE FROM dbo.RefreshTokens
WHERE UserID IN (SELECT UserID FROM @LegacyUsers);

DELETE FROM dbo.UserSettings
WHERE UserID IN (SELECT UserID FROM @LegacyUsers);

DELETE FROM dbo.Users
WHERE UserID IN (SELECT UserID FROM @LegacyUsers);

/* Удаляем роли вне целевой модели вместе с их матрицей прав. */
DECLARE @LegacyRoles TABLE (RoleID INT PRIMARY KEY);

INSERT INTO @LegacyRoles (RoleID)
SELECT RoleID
FROM dbo.Roles
WHERE RoleCode NOT IN (N'DB_ADMIN', N'RENTAL_MANAGER', N'EQUIPMENT_MANAGER',
                       N'TECHNICIAN', N'RENTER');

DELETE FROM dbo.RolePermissions
WHERE RoleID IN (SELECT RoleID FROM @LegacyRoles);

DELETE FROM dbo.Roles
WHERE RoleID IN (SELECT RoleID FROM @LegacyRoles);

/* Инварианты курсовой работы. */
IF (SELECT COUNT(*) FROM dbo.Roles) <> 5
    THROW 51051, N'Нарушение модели доступа: ролей должно быть ровно 5.', 1;

IF (SELECT COUNT(*) FROM dbo.Users) <> 5
    THROW 51052, N'Нарушение модели доступа: учётных записей должно быть ровно 5.', 1;

IF (SELECT COUNT(*) FROM dbo.Permissions) <> 36
    THROW 51053, N'Нарушение модели доступа: разрешений должно быть ровно 36.', 1;

IF EXISTS
(
    SELECT 1
    FROM dbo.Roles
    WHERE RoleCode NOT IN (N'DB_ADMIN', N'RENTAL_MANAGER', N'EQUIPMENT_MANAGER',
                           N'TECHNICIAN', N'RENTER')
)
    THROW 51054, N'Обнаружены роли вне утверждённой модели доступа.', 1;

COMMIT TRANSACTION;

SELECT
    (SELECT COUNT(*) FROM dbo.Roles) AS RolesCount,
    (SELECT COUNT(*) FROM dbo.Users) AS UsersCount,
    (SELECT COUNT(*) FROM dbo.Permissions) AS PermissionsCount;
GO
