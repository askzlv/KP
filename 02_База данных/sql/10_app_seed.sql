/*
    Проект: «Аренда музыкальных инструментов»
    Файл:   10_app_seed.sql
    Назначение: роли, разрешения, матрица RBAC, демонстрационные
                учётная запись арендатора, настройки,
                бронирования, прайс-лист и уведомления.
*/

USE MusicRentalDB;
GO

SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================
   1. Роль арендатора
   ============================================================ */

IF NOT EXISTS (SELECT 1 FROM dbo.Roles WHERE RoleCode = N'RENTER')
    INSERT INTO dbo.Roles (RoleCode, RoleName, Description)
    VALUES (N'RENTER', N'Арендатор', N'Личный кабинет: свои аренды, платежи и бронирования');

/* ============================================================
   2. Разрешения
   ============================================================ */

DECLARE @Permissions TABLE
(
    Code         NVARCHAR(60)  NOT NULL PRIMARY KEY,
    Module       NVARCHAR(40)  NOT NULL,
    Description  NVARCHAR(200) NULL
);

INSERT INTO @Permissions (Code, Module, Description) VALUES
    (N'dashboard.view',       N'Общие',        N'Просмотр dashboard'),
    (N'clients.view',         N'Клиенты',      N'Просмотр клиентов'),
    (N'clients.create',       N'Клиенты',      N'Создание клиентов'),
    (N'clients.edit',         N'Клиенты',      N'Изменение клиентов'),
    (N'clients.delete',       N'Клиенты',      N'Мягкое удаление клиентов'),
    (N'clients.pii',          N'Клиенты',      N'Просмотр полных персональных данных'),
    (N'instruments.view',     N'Инструменты',  N'Просмотр каталога инструментов'),
    (N'instruments.create',   N'Инструменты',  N'Добавление инструментов'),
    (N'instruments.edit',     N'Инструменты',  N'Изменение инструментов'),
    (N'instruments.status',   N'Инструменты',  N'Смена состояния и статуса инструмента'),
    (N'rentals.view',         N'Аренда',       N'Просмотр договоров аренды'),
    (N'rentals.create',       N'Аренда',       N'Оформление договоров аренды'),
    (N'rentals.edit',         N'Аренда',       N'Изменение договоров до возврата'),
    (N'rentals.cancel',       N'Аренда',       N'Отмена договоров'),
    (N'rentals.return',       N'Аренда',       N'Оформление возврата'),
    (N'payments.view',        N'Финансы',      N'Просмотр платежей'),
    (N'payments.create',      N'Финансы',      N'Регистрация платежей и зачётов'),
    (N'reservations.view',    N'Бронирования', N'Просмотр календаря бронирований'),
    (N'reservations.create',  N'Бронирования', N'Создание бронирований'),
    (N'reservations.manage',  N'Бронирования', N'Подтверждение, отмена и преобразование брони'),
    (N'maintenance.view',     N'Обслуживание', N'Просмотр обслуживания'),
    (N'maintenance.create',   N'Обслуживание', N'Постановка инструмента на обслуживание'),
    (N'maintenance.complete', N'Обслуживание', N'Завершение обслуживания'),
    (N'suppliers.view',       N'Поставщики',   N'Просмотр поставщиков'),
    (N'suppliers.edit',       N'Поставщики',   N'Изменение поставщиков'),
    (N'supplies.view',        N'Поставки',     N'Просмотр поставок'),
    (N'supplies.create',      N'Поставки',     N'Создание поставок'),
    (N'reports.view',         N'Отчёты',       N'Просмотр отчётов и диаграмм'),
    (N'reports.export',       N'Отчёты',       N'Экспорт отчётов в CSV, Excel и PDF'),
    (N'imports.manage',       N'Интеграции',   N'Импорт CSV/Excel и журнал интеграций'),
    (N'users.view',           N'Админка',      N'Просмотр пользователей'),
    (N'users.manage',         N'Админка',      N'Создание и изменение пользователей'),
    (N'roles.manage',         N'Админка',      N'Управление матрицей ролей и прав'),
    (N'settings.manage',      N'Админка',      N'Системные настройки и брендбук'),
    (N'audit.view',           N'Админка',      N'Просмотр журнала аудита'),
    (N'portal.client',        N'Портал',       N'Личный кабинет арендатора');

INSERT INTO dbo.Permissions (Code, Module, Description)
SELECT p.Code, p.Module, p.Description
FROM @Permissions AS p
WHERE NOT EXISTS (SELECT 1 FROM dbo.Permissions AS x WHERE x.Code = p.Code);

/* ============================================================
   3. Матрица «роль × разрешение»
   ============================================================ */

DECLARE @RoleAdmin INT = (SELECT RoleID FROM dbo.Roles WHERE RoleCode = N'DB_ADMIN');
DECLARE @RoleRental INT = (SELECT RoleID FROM dbo.Roles WHERE RoleCode = N'RENTAL_MANAGER');
DECLARE @RoleEquipment INT = (SELECT RoleID FROM dbo.Roles WHERE RoleCode = N'EQUIPMENT_MANAGER');
DECLARE @RoleTech INT = (SELECT RoleID FROM dbo.Roles WHERE RoleCode = N'TECHNICIAN');
DECLARE @RoleRenter INT = (SELECT RoleID FROM dbo.Roles WHERE RoleCode = N'RENTER');

/* Админ БД получает все разрешения, включая будущие. */
INSERT INTO dbo.RolePermissions (RoleID, PermissionID)
SELECT @RoleAdmin, p.PermissionID
FROM dbo.Permissions AS p
WHERE NOT EXISTS
(
    SELECT 1 FROM dbo.RolePermissions AS rp
    WHERE rp.RoleID = @RoleAdmin AND rp.PermissionID = p.PermissionID
);

DECLARE @RoleGrants TABLE
(
    RoleCode       NVARCHAR(40) NOT NULL,
    PermissionCode NVARCHAR(60) NOT NULL
);

INSERT INTO @RoleGrants (RoleCode, PermissionCode) VALUES
    /* Менеджер по работе с арендатором */
    (N'RENTAL_MANAGER', N'dashboard.view'),
    (N'RENTAL_MANAGER', N'clients.view'), (N'RENTAL_MANAGER', N'clients.create'),
    (N'RENTAL_MANAGER', N'clients.edit'), (N'RENTAL_MANAGER', N'clients.delete'),
    (N'RENTAL_MANAGER', N'clients.pii'),
    (N'RENTAL_MANAGER', N'instruments.view'),
    (N'RENTAL_MANAGER', N'rentals.view'), (N'RENTAL_MANAGER', N'rentals.create'),
    (N'RENTAL_MANAGER', N'rentals.edit'), (N'RENTAL_MANAGER', N'rentals.cancel'),
    (N'RENTAL_MANAGER', N'rentals.return'),
    (N'RENTAL_MANAGER', N'payments.view'), (N'RENTAL_MANAGER', N'payments.create'),
    (N'RENTAL_MANAGER', N'reservations.view'), (N'RENTAL_MANAGER', N'reservations.create'),
    (N'RENTAL_MANAGER', N'reservations.manage'),
    (N'RENTAL_MANAGER', N'maintenance.view'),
    (N'RENTAL_MANAGER', N'reports.view'), (N'RENTAL_MANAGER', N'reports.export'),
    (N'RENTAL_MANAGER', N'imports.manage'),
    /* Менеджер по оборудованию */
    (N'EQUIPMENT_MANAGER', N'dashboard.view'),
    (N'EQUIPMENT_MANAGER', N'instruments.view'), (N'EQUIPMENT_MANAGER', N'instruments.create'),
    (N'EQUIPMENT_MANAGER', N'instruments.edit'), (N'EQUIPMENT_MANAGER', N'instruments.status'),
    (N'EQUIPMENT_MANAGER', N'suppliers.view'), (N'EQUIPMENT_MANAGER', N'suppliers.edit'),
    (N'EQUIPMENT_MANAGER', N'supplies.view'), (N'EQUIPMENT_MANAGER', N'supplies.create'),
    (N'EQUIPMENT_MANAGER', N'maintenance.view'), (N'EQUIPMENT_MANAGER', N'maintenance.create'),
    (N'EQUIPMENT_MANAGER', N'reports.view'), (N'EQUIPMENT_MANAGER', N'reports.export'),
    /* Техник */
    (N'TECHNICIAN', N'dashboard.view'),
    (N'TECHNICIAN', N'instruments.view'), (N'TECHNICIAN', N'instruments.edit'),
    (N'TECHNICIAN', N'instruments.status'),
    (N'TECHNICIAN', N'maintenance.view'), (N'TECHNICIAN', N'maintenance.create'),
    (N'TECHNICIAN', N'maintenance.complete'),
    (N'TECHNICIAN', N'supplies.view'),
    /* Арендатор */
    (N'RENTER', N'portal.client'),
    (N'RENTER', N'reservations.view'), (N'RENTER', N'reservations.create');

INSERT INTO dbo.RolePermissions (RoleID, PermissionID)
SELECT r.RoleID, p.PermissionID
FROM @RoleGrants AS g
    INNER JOIN dbo.Roles AS r ON r.RoleCode = g.RoleCode
    INNER JOIN dbo.Permissions AS p ON p.Code = g.PermissionCode
WHERE NOT EXISTS
(
    SELECT 1 FROM dbo.RolePermissions AS rp
    WHERE rp.RoleID = r.RoleID AND rp.PermissionID = p.PermissionID
);

/* ============================================================
   4. Демонстрационная учётная запись арендатора
   ============================================================ */

DECLARE @Client1 INT = (SELECT TOP (1) ClientID FROM dbo.Clients ORDER BY ClientID);
DECLARE @NewUserID INT;

DECLARE @ClientHash VARBINARY(64) =
    CONVERT(VARBINARY(64), '$2b$12$gUHHj233x99y630oTEeiFukf8OLnbmHsBK37/bNWeRbxf7r84dSD6');

IF @Client1 IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Users WHERE Username = N'client1')
BEGIN
    EXEC dbo.sp_App_Users_Insert
        @Username = N'client1',
        @PasswordHash = @ClientHash,
        @PasswordSalt = 0x,
        @PasswordAlgorithm = N'bcrypt',
        @PasswordIterations = 12,
        @RoleID = @RoleRenter,
        @ClientID = @Client1,
        @UserID = @NewUserID OUTPUT;
END

/* ============================================================
   5. Настройки пользователей по умолчанию
   ============================================================ */

INSERT INTO dbo.UserSettings
    (UserID, Theme, Language, DateFormat, Currency, PageSize, DefaultFilters, VisibleColumns)
SELECT
    u.UserID,
    CASE WHEN u.Username IN (N'admin') THEN N'dark' ELSE N'light' END,
    N'ru', N'dd.MM.yyyy', N'RUB', 20,
    N'{}', N'{}'
FROM dbo.Users AS u
WHERE NOT EXISTS (SELECT 1 FROM dbo.UserSettings AS s WHERE s.UserID = u.UserID);

/* ============================================================
   6. Демонстрационные бронирования
   ============================================================ */

IF NOT EXISTS (SELECT 1 FROM dbo.Reservations)
BEGIN
    DECLARE @AdminUserID INT = (SELECT UserID FROM dbo.Users WHERE Username = N'admin');
    DECLARE @ReservationID INT;

    DECLARE @ClientA INT = (SELECT TOP (1) ClientID FROM dbo.Clients WHERE IsDeleted = 0 ORDER BY ClientID);
    DECLARE @ClientB INT = (SELECT ClientID FROM dbo.Clients WHERE IsDeleted = 0 ORDER BY ClientID OFFSET 1 ROWS FETCH NEXT 1 ROW ONLY);
    DECLARE @InstrumentA INT = (SELECT TOP (1) InstrumentID FROM dbo.Instruments WHERE Status = N'Доступен' ORDER BY InstrumentID);
    DECLARE @InstrumentB INT = (SELECT InstrumentID FROM dbo.Instruments WHERE Status = N'Доступен' ORDER BY InstrumentID OFFSET 1 ROWS FETCH NEXT 1 ROW ONLY);
    DECLARE @InstrumentC INT = (SELECT InstrumentID FROM dbo.Instruments WHERE Status = N'Доступен' ORDER BY InstrumentID OFFSET 2 ROWS FETCH NEXT 1 ROW ONLY);

    IF @ClientA IS NOT NULL AND @InstrumentA IS NOT NULL
    BEGIN
        EXEC dbo.sp_App_Reservations_Create
            @ClientID = @ClientA, @InstrumentID = @InstrumentA,
            @StartDate = '2028-03-01', @EndDate = '2028-03-05',
            @Comment = N'Пробное бронирование из демо-данных',
            @CreatedByUserID = @AdminUserID, @ReservationID = @ReservationID OUTPUT;

        EXEC dbo.sp_App_Reservations_SetStatus
            @ReservationID = @ReservationID, @Status = N'Подтверждена', @UserID = @AdminUserID;
    END

    IF @ClientB IS NOT NULL AND @InstrumentB IS NOT NULL
    BEGIN
        EXEC dbo.sp_App_Reservations_Create
            @ClientID = @ClientB, @InstrumentID = @InstrumentB,
            @StartDate = '2028-03-10', @EndDate = '2028-03-12',
            @Comment = N'Заявка ожидает подтверждения',
            @CreatedByUserID = @AdminUserID, @ReservationID = @ReservationID OUTPUT;
    END

    IF @ClientA IS NOT NULL AND @InstrumentC IS NOT NULL
    BEGIN
        EXEC dbo.sp_App_Reservations_Create
            @ClientID = @ClientA, @InstrumentID = @InstrumentC,
            @StartDate = '2028-04-01', @EndDate = '2028-04-03',
            @Comment = N'Отменённая заявка',
            @CreatedByUserID = @AdminUserID, @ReservationID = @ReservationID OUTPUT;

        EXEC dbo.sp_App_Reservations_SetStatus
            @ReservationID = @ReservationID, @Status = N'Отменена', @UserID = @AdminUserID;
    END
END

/* ============================================================
   7. Демонстрационный прайс-лист поставщика
   ============================================================ */

DECLARE @Supplier1 INT = (SELECT TOP (1) SupplierID FROM dbo.Suppliers ORDER BY SupplierID);

IF @Supplier1 IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.SupplierPriceLists)
BEGIN
    DECLARE @AdminID INT = (SELECT UserID FROM dbo.Users WHERE Username = N'admin');
    DECLARE @PriceListID INT;

    INSERT INTO dbo.SupplierPriceLists
        (SupplierID, ValidFrom, ValidTo, FileName, Status, UploadedByUserID)
    VALUES
        (@Supplier1, '2026-01-01', '2027-12-31', N'demo_pricelist.csv', N'Загружен', @AdminID);

    SET @PriceListID = SCOPE_IDENTITY();

    INSERT INTO dbo.SupplierPriceItems
        (PriceListID, CategoryID, ManufacturerID, Article, ModelName, PurchasePrice, LeadDays)
    SELECT @PriceListID, c.CategoryID, m.ManufacturerID, v.Article, v.ModelName, v.PurchasePrice, v.LeadDays
    FROM (VALUES
        (N'Струнные', N'Yamaha', N'F310', N'Yamaha F310', 12000.00, 14),
        (N'Струнные', N'Fender', N'CD-60S', N'Fender CD-60S', 18000.00, 21),
        (N'Клавишные', N'Roland', N'FP-10', N'Roland FP-10', 55000.00, 30),
        (N'Клавишные', N'Casio', N'CDP-S110', N'Casio CDP-S110', 42000.00, 30),
        (N'Духовые', N'Selmer', N'AS-42', N'Selmer AS42', 95000.00, 45),
        (N'Ударные', N'Pearl', N'EXX725', N'Pearl Export EXX725', 70000.00, 30)
    ) AS v(CategoryName, ManufacturerName, Article, ModelName, PurchasePrice, LeadDays)
        INNER JOIN dbo.InstrumentCategories AS c ON c.CategoryName = v.CategoryName
        INNER JOIN dbo.Manufacturers AS m ON m.ManufacturerName = v.ManufacturerName;
END

/* ============================================================
   8. Начальная история статусов и уведомления
   ============================================================ */

INSERT INTO dbo.RentalStatusHistory (RentalID, OldStatus, NewStatus, Comment)
SELECT r.RentalID, NULL, r.Status, N'Начальное состояние (миграция)'
FROM dbo.Rentals AS r
WHERE NOT EXISTS
(
    SELECT 1 FROM dbo.RentalStatusHistory AS h WHERE h.RentalID = r.RentalID
);

INSERT INTO dbo.Notifications (UserID, Title, Message, Kind, Link)
SELECT
    u.UserID,
    N'Добро пожаловать в MusicRental',
    N'Система готова к работе. Начните с dashboard или раздела «Аренда».',
    N'INFO',
    N'/dashboard'
FROM dbo.Users AS u
WHERE NOT EXISTS
(
    SELECT 1 FROM dbo.Notifications AS n
    WHERE n.UserID = u.UserID AND n.Title = N'Добро пожаловать в MusicRental'
);

PRINT N'Демонстрационные данные веб-приложения загружены.';
GO

