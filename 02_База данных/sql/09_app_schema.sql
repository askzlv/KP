/*
    Проект: «Аренда музыкальных инструментов»
    Файл:   09_app_schema.sql
    Назначение: расширение схемы для веб-приложения:
                RBAC, личные кабинеты, бронирования, настройки,
                интеграции, refresh-токены, прайс-листы, история статусов.
    Скрипт идемпотентен и может выполняться после 06_seed_data.sql.
*/

USE MusicRentalDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO

/* ============================================================
   1. Расширение существующих таблиц
   ============================================================ */

IF COL_LENGTH('dbo.Users', 'ClientID') IS NULL
    ALTER TABLE dbo.Users ADD ClientID INT NULL;
GO
IF COL_LENGTH('dbo.Users', 'SupplierID') IS NULL
    ALTER TABLE dbo.Users ADD SupplierID INT NULL;
GO
IF COL_LENGTH('dbo.Users', 'PasswordAlgorithm') IS NULL
    ALTER TABLE dbo.Users ADD PasswordAlgorithm NVARCHAR(20) NOT NULL
        CONSTRAINT DF_Users_PasswordAlgorithm DEFAULT N'SHA2_256' WITH VALUES;
GO
IF COL_LENGTH('dbo.Users', 'PasswordIterations') IS NULL
    ALTER TABLE dbo.Users ADD PasswordIterations INT NULL;
GO
IF COL_LENGTH('dbo.Users', 'PasswordChangedAt') IS NULL
    ALTER TABLE dbo.Users ADD PasswordChangedAt DATETIME2(0) NULL;
GO
IF COL_LENGTH('dbo.Users', 'FailedLoginCount') IS NULL
    ALTER TABLE dbo.Users ADD FailedLoginCount INT NOT NULL
        CONSTRAINT DF_Users_FailedLoginCount DEFAULT 0 WITH VALUES;
GO
IF COL_LENGTH('dbo.Users', 'LockedUntil') IS NULL
    ALTER TABLE dbo.Users ADD LockedUntil DATETIME2(0) NULL;
GO

IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_Users_Clients')
    ALTER TABLE dbo.Users ADD CONSTRAINT FK_Users_Clients
        FOREIGN KEY (ClientID) REFERENCES dbo.Clients (ClientID);
GO
IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_Users_Suppliers')
    ALTER TABLE dbo.Users ADD CONSTRAINT FK_Users_Suppliers
        FOREIGN KEY (SupplierID) REFERENCES dbo.Suppliers (SupplierID);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_Users_ClientID')
    CREATE UNIQUE INDEX UX_Users_ClientID ON dbo.Users (ClientID)
        WHERE ClientID IS NOT NULL;
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_Users_SupplierID')
    CREATE UNIQUE INDEX UX_Users_SupplierID ON dbo.Users (SupplierID)
        WHERE SupplierID IS NOT NULL;
GO

IF COL_LENGTH('dbo.Clients', 'ClientType') IS NULL
    ALTER TABLE dbo.Clients ADD ClientType NVARCHAR(20) NOT NULL
        CONSTRAINT DF_Clients_ClientType DEFAULT N'Физлицо' WITH VALUES;
GO
IF COL_LENGTH('dbo.Clients', 'CompanyName') IS NULL
    ALTER TABLE dbo.Clients ADD CompanyName NVARCHAR(150) NULL;
GO
IF COL_LENGTH('dbo.Clients', 'INN') IS NULL
    ALTER TABLE dbo.Clients ADD INN CHAR(10) NULL;
GO
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'CK_Clients_ClientType')
    ALTER TABLE dbo.Clients ADD CONSTRAINT CK_Clients_ClientType
        CHECK (ClientType IN (N'Физлицо', N'Юрлицо'));
GO
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'CK_Clients_INN')
    ALTER TABLE dbo.Clients ADD CONSTRAINT CK_Clients_INN
        CHECK (INN IS NULL OR (LEN(INN) = 10 AND INN NOT LIKE N'%[^0-9]%'));
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_Clients_INN')
    CREATE UNIQUE INDEX UX_Clients_INN ON dbo.Clients (INN)
        WHERE INN IS NOT NULL AND IsDeleted = 0;
GO

IF COL_LENGTH('dbo.Rentals', 'CreatedByUserID') IS NULL
    ALTER TABLE dbo.Rentals ADD CreatedByUserID INT NULL;
GO
IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_Rentals_CreatedBy')
    ALTER TABLE dbo.Rentals ADD CONSTRAINT FK_Rentals_CreatedBy
        FOREIGN KEY (CreatedByUserID) REFERENCES dbo.Users (UserID);
GO

IF COL_LENGTH('dbo.AuditLog', 'UserAgent') IS NULL
    ALTER TABLE dbo.AuditLog ADD UserAgent NVARCHAR(300) NULL;
GO
IF COL_LENGTH('dbo.AuditLog', 'CorrelationID') IS NULL
    ALTER TABLE dbo.AuditLog ADD CorrelationID NVARCHAR(50) NULL;
GO

/* ============================================================
   2. RBAC: разрешения и матрица «роль × разрешение»
   ============================================================ */

IF OBJECT_ID(N'dbo.Permissions', N'U') IS NULL
CREATE TABLE dbo.Permissions
(
    PermissionID  INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Permissions PRIMARY KEY,
    Code          NVARCHAR(60)      NOT NULL
        CONSTRAINT UQ_Permissions_Code UNIQUE,
    Module        NVARCHAR(40)      NOT NULL,
    Description   NVARCHAR(200)     NULL
);
GO

IF OBJECT_ID(N'dbo.RolePermissions', N'U') IS NULL
CREATE TABLE dbo.RolePermissions
(
    RoleID        INT NOT NULL,
    PermissionID  INT NOT NULL,
    CONSTRAINT PK_RolePermissions PRIMARY KEY (RoleID, PermissionID),
    CONSTRAINT FK_RolePermissions_Roles FOREIGN KEY (RoleID)
        REFERENCES dbo.Roles (RoleID),
    CONSTRAINT FK_RolePermissions_Permissions FOREIGN KEY (PermissionID)
        REFERENCES dbo.Permissions (PermissionID)
);
GO

/* ============================================================
   3. Настройки пользователей (хранятся на сервере)
   ============================================================ */

IF OBJECT_ID(N'dbo.UserSettings', N'U') IS NULL
CREATE TABLE dbo.UserSettings
(
    UserID          INT           NOT NULL
        CONSTRAINT PK_UserSettings PRIMARY KEY,
    Theme           NVARCHAR(10)  NOT NULL
        CONSTRAINT DF_UserSettings_Theme DEFAULT N'light'
        CONSTRAINT CK_UserSettings_Theme CHECK (Theme IN (N'light', N'dark', N'system')),
    Language        NVARCHAR(5)   NOT NULL
        CONSTRAINT DF_UserSettings_Language DEFAULT N'ru',
    DateFormat      NVARCHAR(20)  NOT NULL
        CONSTRAINT DF_UserSettings_DateFormat DEFAULT N'dd.MM.yyyy',
    Currency        NVARCHAR(3)   NOT NULL
        CONSTRAINT DF_UserSettings_Currency DEFAULT N'RUB',
    PageSize        INT           NOT NULL
        CONSTRAINT DF_UserSettings_PageSize DEFAULT 20
        CONSTRAINT CK_UserSettings_PageSize CHECK (PageSize BETWEEN 5 AND 100),
    DefaultFilters  NVARCHAR(MAX) NULL,
    VisibleColumns  NVARCHAR(MAX) NULL,
    UpdatedAt       DATETIME2(0)  NOT NULL
        CONSTRAINT DF_UserSettings_UpdatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT FK_UserSettings_Users FOREIGN KEY (UserID)
        REFERENCES dbo.Users (UserID)
);
GO

/* ============================================================
   4. Бронирования (календарь и заявки из ЛК)
   ============================================================ */

IF OBJECT_ID(N'dbo.Reservations', N'U') IS NULL
CREATE TABLE dbo.Reservations
(
    ReservationID     INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Reservations PRIMARY KEY,
    ClientID          INT               NOT NULL,
    InstrumentID      INT               NOT NULL,
    StartDate         DATE              NOT NULL,
    EndDate           DATE              NOT NULL,
    Status            NVARCHAR(20)      NOT NULL
        CONSTRAINT DF_Reservations_Status DEFAULT N'Новая'
        CONSTRAINT CK_Reservations_Status CHECK
        (
            Status IN (N'Новая', N'Подтверждена', N'Отменена', N'Преобразована')
        ),
    Comment           NVARCHAR(300)     NULL,
    CreatedByUserID   INT               NULL,
    CreatedAt         DATETIME2(0)      NOT NULL
        CONSTRAINT DF_Reservations_CreatedAt DEFAULT SYSDATETIME(),
    ConvertedRentalID INT               NULL,
    CONSTRAINT FK_Reservations_Clients FOREIGN KEY (ClientID)
        REFERENCES dbo.Clients (ClientID),
    CONSTRAINT FK_Reservations_Instruments FOREIGN KEY (InstrumentID)
        REFERENCES dbo.Instruments (InstrumentID),
    CONSTRAINT FK_Reservations_Users FOREIGN KEY (CreatedByUserID)
        REFERENCES dbo.Users (UserID),
    CONSTRAINT FK_Reservations_Rentals FOREIGN KEY (ConvertedRentalID)
        REFERENCES dbo.Rentals (RentalID),
    CONSTRAINT CK_Reservations_Dates CHECK (EndDate >= StartDate)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Reservations_Instrument_Dates')
    CREATE INDEX IX_Reservations_Instrument_Dates
        ON dbo.Reservations (InstrumentID, StartDate, EndDate);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Reservations_Client_Status')
    CREATE INDEX IX_Reservations_Client_Status
        ON dbo.Reservations (ClientID, Status);
GO

/* Пересечение бронирований и действующих аренд */
CREATE OR ALTER TRIGGER dbo.trg_Reservations_CheckOverlap
ON dbo.Reservations
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
            INNER JOIN dbo.Reservations AS r
                ON r.InstrumentID = i.InstrumentID
               AND r.ReservationID <> i.ReservationID
               AND r.Status IN (N'Новая', N'Подтверждена')
               AND i.StartDate <= r.EndDate
               AND r.StartDate <= i.EndDate
        WHERE i.Status IN (N'Новая', N'Подтверждена')
    )
        THROW 51062, N'Инструмент уже забронирован на выбранный период.', 1;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
            INNER JOIN dbo.RentalItems AS ri ON ri.InstrumentID = i.InstrumentID
            INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
        WHERE i.Status IN (N'Новая', N'Подтверждена')
          AND r.Status IN (N'Активна', N'Просрочена')
          AND i.StartDate <= r.PlannedReturnDate
          AND CAST(r.RentalDate AS DATE) <= i.EndDate
    )
        THROW 51062, N'Инструмент уже занят действующей арендой на выбранный период.', 1;
END;
GO

/* ============================================================
   5. Интеграции, импорт/экспорт
   ============================================================ */

IF OBJECT_ID(N'dbo.IntegrationLog', N'U') IS NULL
CREATE TABLE dbo.IntegrationLog
(
    LogID             BIGINT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_IntegrationLog PRIMARY KEY,
    IntegrationType   NVARCHAR(30)      NOT NULL,
    Direction         NVARCHAR(10)      NOT NULL
        CONSTRAINT CK_IntegrationLog_Direction CHECK (Direction IN (N'IN', N'OUT')),
    FileName          NVARCHAR(255)     NULL,
    RowsTotal         INT               NOT NULL
        CONSTRAINT DF_IntegrationLog_RowsTotal DEFAULT 0,
    RowsSuccess       INT               NOT NULL
        CONSTRAINT DF_IntegrationLog_RowsSuccess DEFAULT 0,
    RowsFailed        INT               NOT NULL
        CONSTRAINT DF_IntegrationLog_RowsFailed DEFAULT 0,
    Status            NVARCHAR(20)      NOT NULL
        CONSTRAINT CK_IntegrationLog_Status CHECK (Status IN (N'SUCCESS', N'PARTIAL', N'ERROR')),
    Message           NVARCHAR(MAX)     NULL,
    UserName          NVARCHAR(128)     NULL,
    CorrelationID     NVARCHAR(50)      NULL,
    CreatedAt         DATETIME2(0)      NOT NULL
        CONSTRAINT DF_IntegrationLog_CreatedAt DEFAULT SYSDATETIME()
);
GO

/* ============================================================
   6. Refresh-токены для REST API
   ============================================================ */

IF OBJECT_ID(N'dbo.RefreshTokens', N'U') IS NULL
CREATE TABLE dbo.RefreshTokens
(
    TokenID       BIGINT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_RefreshTokens PRIMARY KEY,
    UserID        INT               NOT NULL,
    TokenHash     VARBINARY(64)     NOT NULL
        CONSTRAINT UQ_RefreshTokens_Hash UNIQUE,
    ExpiresAt     DATETIME2(0)      NOT NULL,
    RevokedAt     DATETIME2(0)      NULL,
    CreatedAt     DATETIME2(0)      NOT NULL
        CONSTRAINT DF_RefreshTokens_CreatedAt DEFAULT SYSDATETIME(),
    IPAddress     NVARCHAR(45)      NULL,
    UserAgent     NVARCHAR(300)     NULL,
    CONSTRAINT FK_RefreshTokens_Users FOREIGN KEY (UserID)
        REFERENCES dbo.Users (UserID)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_RefreshTokens_User')
    CREATE INDEX IX_RefreshTokens_User ON dbo.RefreshTokens (UserID, ExpiresAt);
GO

/* ============================================================
   7. Прайс-листы поставщиков
   ============================================================ */

IF OBJECT_ID(N'dbo.SupplierPriceLists', N'U') IS NULL
CREATE TABLE dbo.SupplierPriceLists
(
    PriceListID       INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_SupplierPriceLists PRIMARY KEY,
    SupplierID        INT               NOT NULL,
    ValidFrom         DATE              NOT NULL,
    ValidTo           DATE              NULL,
    FileName          NVARCHAR(255)     NULL,
    Status            NVARCHAR(20)      NOT NULL
        CONSTRAINT DF_SupplierPriceLists_Status DEFAULT N'Загружен'
        CONSTRAINT CK_SupplierPriceLists_Status CHECK (Status IN (N'Черновик', N'Загружен', N'Архив')),
    UploadedByUserID  INT               NULL,
    CreatedAt         DATETIME2(0)      NOT NULL
        CONSTRAINT DF_SupplierPriceLists_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT FK_SupplierPriceLists_Suppliers FOREIGN KEY (SupplierID)
        REFERENCES dbo.Suppliers (SupplierID),
    CONSTRAINT FK_SupplierPriceLists_Users FOREIGN KEY (UploadedByUserID)
        REFERENCES dbo.Users (UserID),
    CONSTRAINT CK_SupplierPriceLists_Dates CHECK (ValidTo IS NULL OR ValidTo >= ValidFrom)
);
GO

IF OBJECT_ID(N'dbo.SupplierPriceItems', N'U') IS NULL
CREATE TABLE dbo.SupplierPriceItems
(
    PriceItemID       INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_SupplierPriceItems PRIMARY KEY,
    PriceListID       INT               NOT NULL,
    CategoryID        INT               NULL,
    ManufacturerID    INT               NULL,
    Article           NVARCHAR(50)      NULL,
    ModelName         NVARCHAR(150)     NOT NULL,
    PurchasePrice     DECIMAL(12,2)     NOT NULL
        CONSTRAINT CK_SupplierPriceItems_Price CHECK (PurchasePrice > 0),
    LeadDays          INT               NOT NULL
        CONSTRAINT DF_SupplierPriceItems_LeadDays DEFAULT 0
        CONSTRAINT CK_SupplierPriceItems_LeadDays CHECK (LeadDays >= 0),
    CONSTRAINT FK_SupplierPriceItems_Lists FOREIGN KEY (PriceListID)
        REFERENCES dbo.SupplierPriceLists (PriceListID),
    CONSTRAINT FK_SupplierPriceItems_Categories FOREIGN KEY (CategoryID)
        REFERENCES dbo.InstrumentCategories (CategoryID),
    CONSTRAINT FK_SupplierPriceItems_Manufacturers FOREIGN KEY (ManufacturerID)
        REFERENCES dbo.Manufacturers (ManufacturerID),
    CONSTRAINT UQ_SupplierPriceItems UNIQUE (PriceListID, ModelName, Article)
);
GO

/* ============================================================
   8. Уведомления и история статусов аренды
   ============================================================ */

IF OBJECT_ID(N'dbo.Notifications', N'U') IS NULL
CREATE TABLE dbo.Notifications
(
    NotificationID  BIGINT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Notifications PRIMARY KEY,
    UserID          INT               NOT NULL,
    Title           NVARCHAR(150)     NOT NULL,
    Message         NVARCHAR(500)     NULL,
    Kind            NVARCHAR(20)      NOT NULL
        CONSTRAINT DF_Notifications_Kind DEFAULT N'INFO'
        CONSTRAINT CK_Notifications_Kind CHECK (Kind IN (N'INFO', N'SUCCESS', N'WARNING', N'ERROR')),
    Link            NVARCHAR(300)     NULL,
    IsRead          BIT               NOT NULL
        CONSTRAINT DF_Notifications_IsRead DEFAULT 0,
    CreatedAt       DATETIME2(0)      NOT NULL
        CONSTRAINT DF_Notifications_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT FK_Notifications_Users FOREIGN KEY (UserID)
        REFERENCES dbo.Users (UserID)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Notifications_User_Read')
    CREATE INDEX IX_Notifications_User_Read
        ON dbo.Notifications (UserID, IsRead, CreatedAt DESC);
GO

IF OBJECT_ID(N'dbo.RentalStatusHistory', N'U') IS NULL
CREATE TABLE dbo.RentalStatusHistory
(
    HistoryID       BIGINT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_RentalStatusHistory PRIMARY KEY,
    RentalID        INT               NOT NULL,
    OldStatus       NVARCHAR(20)      NULL,
    NewStatus       NVARCHAR(20)      NOT NULL,
    ChangedByUserID INT               NULL,
    ChangedAt       DATETIME2(0)      NOT NULL
        CONSTRAINT DF_RentalStatusHistory_ChangedAt DEFAULT SYSDATETIME(),
    Comment         NVARCHAR(300)     NULL,
    CONSTRAINT FK_RentalStatusHistory_Rentals FOREIGN KEY (RentalID)
        REFERENCES dbo.Rentals (RentalID),
    CONSTRAINT FK_RentalStatusHistory_Users FOREIGN KEY (ChangedByUserID)
        REFERENCES dbo.Users (UserID)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_RentalStatusHistory_Rental')
    CREATE INDEX IX_RentalStatusHistory_Rental
        ON dbo.RentalStatusHistory (RentalID, ChangedAt);
GO

CREATE OR ALTER TRIGGER dbo.trg_Rentals_StatusHistory
ON dbo.Rentals
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    INSERT INTO dbo.RentalStatusHistory
        (RentalID, OldStatus, NewStatus, ChangedAt, Comment)
    SELECT
        i.RentalID,
        CASE WHEN d.RentalID IS NULL THEN NULL ELSE d.Status END,
        i.Status,
        SYSDATETIME(),
        N'Автоматическая запись триггера'
    FROM inserted AS i
        LEFT JOIN deleted AS d ON d.RentalID = i.RentalID
    WHERE d.RentalID IS NULL OR d.Status <> i.Status;
END;
GO

/* ============================================================
   9. Представления для приложения и отчётов
   ============================================================ */

CREATE OR ALTER VIEW dbo.vw_UserPermissions
AS
SELECT
    u.UserID,
    u.Username,
    r.RoleCode,
    r.RoleName,
    p.Code AS PermissionCode,
    p.Module
FROM dbo.Users AS u
    INNER JOIN dbo.Roles AS r ON r.RoleID = u.RoleID
    INNER JOIN dbo.RolePermissions AS rp ON rp.RoleID = r.RoleID
    INNER JOIN dbo.Permissions AS p ON p.PermissionID = rp.PermissionID;
GO

CREATE OR ALTER VIEW dbo.vw_ClientPortalRentals
AS
SELECT
    r.RentalID,
    r.RentalNumber,
    r.ClientID,
    r.RentalDate,
    r.PlannedReturnDate,
    r.ActualReturnDate,
    r.Status,
    r.TotalAmount,
    r.DepositAmount,
    r.PenaltyAmount,
    dbo.fn_RentalPaidAmount(r.RentalID) AS PaidAmount,
    dbo.fn_RentalDebt(r.RentalID) AS DebtAmount,
    (SELECT COUNT(*) FROM dbo.RentalItems AS ri WHERE ri.RentalID = r.RentalID) AS ItemsCount,
    (SELECT STRING_AGG(i.ModelName, N', ')
     FROM dbo.RentalItems AS ri
         INNER JOIN dbo.Instruments AS i ON i.InstrumentID = ri.InstrumentID
     WHERE ri.RentalID = r.RentalID) AS Instruments
FROM dbo.Rentals AS r;
GO

CREATE OR ALTER VIEW dbo.vw_ReservationCalendar
AS
SELECT
    res.ReservationID,
    res.ClientID,
    dbo.fn_ClientFullName(res.ClientID) AS ClientName,
    res.InstrumentID,
    i.InventoryNumber,
    dbo.fn_InstrumentFullName(res.InstrumentID) AS InstrumentName,
    c.CategoryName,
    res.StartDate,
    res.EndDate,
    res.Status,
    res.Comment,
    res.CreatedAt,
    res.ConvertedRentalID
FROM dbo.Reservations AS res
    INNER JOIN dbo.Instruments AS i ON i.InstrumentID = res.InstrumentID
    INNER JOIN dbo.InstrumentCategories AS c ON c.CategoryID = i.CategoryID;
GO

CREATE OR ALTER VIEW dbo.vw_SupplierPriceCatalog
AS
SELECT
    pl.PriceListID,
    pl.SupplierID,
    s.SupplierName,
    pl.ValidFrom,
    pl.ValidTo,
    pl.Status,
    pl.FileName,
    pi.PriceItemID,
    pi.Article,
    pi.ModelName,
    pi.PurchasePrice,
    pi.LeadDays,
    c.CategoryName,
    m.ManufacturerName
FROM dbo.SupplierPriceLists AS pl
    INNER JOIN dbo.Suppliers AS s ON s.SupplierID = pl.SupplierID
    INNER JOIN dbo.SupplierPriceItems AS pi ON pi.PriceListID = pl.PriceListID
    LEFT JOIN dbo.InstrumentCategories AS c ON c.CategoryID = pi.CategoryID
    LEFT JOIN dbo.Manufacturers AS m ON m.ManufacturerID = pi.ManufacturerID;
GO

CREATE OR ALTER VIEW dbo.vw_Report_RevenueByCategory
AS
SELECT
    c.CategoryID,
    c.CategoryName,
    COUNT(DISTINCT r.RentalID) AS RentalsCount,
    ISNULL(SUM(ri.RentalDays), 0) AS RentalDays,
    ISNULL(SUM(ri.LineAmount), 0) AS Revenue,
    CAST(ISNULL(AVG(ri.LineAmount), 0) AS DECIMAL(12,2)) AS AvgLineAmount
FROM dbo.RentalItems AS ri
    INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
    INNER JOIN dbo.Instruments AS i ON i.InstrumentID = ri.InstrumentID
    INNER JOIN dbo.InstrumentCategories AS c ON c.CategoryID = i.CategoryID
WHERE r.Status <> N'Отменена'
GROUP BY c.CategoryID, c.CategoryName;
GO

CREATE OR ALTER VIEW dbo.vw_Report_InstrumentUtilization
AS
SELECT
    i.InstrumentID,
    i.InventoryNumber,
    dbo.fn_InstrumentFullName(i.InstrumentID) AS InstrumentName,
    c.CategoryName,
    i.Status,
    i.RentalPricePerDay,
    COUNT(CASE WHEN r.RentalID IS NOT NULL THEN ri.RentalItemID END) AS RentalsCount,
    ISNULL(SUM(CASE WHEN r.RentalID IS NOT NULL THEN ri.RentalDays ELSE 0 END), 0) AS RentalDays,
    ISNULL(SUM(CASE WHEN r.RentalID IS NOT NULL THEN ri.LineAmount ELSE 0 END), 0) AS Revenue,
    CAST(
        CASE WHEN COUNT(CASE WHEN r.RentalID IS NOT NULL THEN ri.RentalItemID END) = 0 THEN 0
             ELSE SUM(CASE WHEN r.RentalID IS NOT NULL THEN ri.RentalDays ELSE 0 END) * 1.0
                  / COUNT(CASE WHEN r.RentalID IS NOT NULL THEN ri.RentalItemID END)
        END AS DECIMAL(10,2)
    ) AS AvgRentalDays
FROM dbo.Instruments AS i
    INNER JOIN dbo.InstrumentCategories AS c ON c.CategoryID = i.CategoryID
    LEFT JOIN dbo.RentalItems AS ri ON ri.InstrumentID = i.InstrumentID
    LEFT JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID AND r.Status <> N'Отменена'
GROUP BY
    i.InstrumentID, i.InventoryNumber, i.Status, i.RentalPricePerDay,
    c.CategoryName;
GO

CREATE OR ALTER VIEW dbo.vw_Report_Quality
AS
SELECT
    i.InstrumentID,
    i.InventoryNumber,
    dbo.fn_InstrumentFullName(i.InstrumentID) AS InstrumentName,
    c.CategoryName,
    (SELECT COUNT(*)
     FROM dbo.RentalItems AS ri
         INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
         INNER JOIN dbo.Returns AS ret ON ret.RentalID = r.RentalID
     WHERE ri.InstrumentID = i.InstrumentID) AS ReturnsCount,
    (SELECT COUNT(*)
     FROM dbo.RentalItems AS ri
         INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
         INNER JOIN dbo.Returns AS ret ON ret.RentalID = r.RentalID
     WHERE ri.InstrumentID = i.InstrumentID AND ret.DamageFee > 0) AS DamageReturns,
    (SELECT COUNT(*) FROM dbo.Maintenance AS m WHERE m.InstrumentID = i.InstrumentID) AS MaintenanceCount,
    (SELECT ISNULL(SUM(ret.DamageFee), 0)
     FROM dbo.RentalItems AS ri
         INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
         INNER JOIN dbo.Returns AS ret ON ret.RentalID = r.RentalID
     WHERE ri.InstrumentID = i.InstrumentID) AS DamageFees
FROM dbo.Instruments AS i
    INNER JOIN dbo.InstrumentCategories AS c ON c.CategoryID = i.CategoryID;
GO

CREATE OR ALTER VIEW dbo.vw_Report_ReservationFunnel
AS
SELECT
    Status,
    COUNT(*) AS ReservationsCount,
    CAST(AVG(DATEDIFF(DAY, StartDate, EndDate) + 1) AS DECIMAL(10,2)) AS AvgDays
FROM dbo.Reservations
GROUP BY Status;
GO

CREATE OR ALTER VIEW dbo.vw_Report_InventoryStatus
AS
SELECT
    Status,
    COUNT(*) AS InstrumentsCount,
    ISNULL(SUM(RentalPricePerDay), 0) AS DailyRateSum
FROM dbo.Instruments
GROUP BY Status;
GO

/* ============================================================
   10. Процедуры приложения
   ============================================================ */

CREATE OR ALTER PROCEDURE dbo.sp_App_Users_Insert
    @Username           NVARCHAR(50),
    @PasswordHash       VARBINARY(64),
    @PasswordSalt       VARBINARY(32) = NULL,
    @PasswordAlgorithm  NVARCHAR(20) = N'bcrypt',
    @PasswordIterations INT = NULL,
    @RoleID             INT,
    @EmployeeID         INT = NULL,
    @ClientID           INT = NULL,
    @SupplierID         INT = NULL,
    @UserID             INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF LTRIM(RTRIM(@Username)) = N''
        THROW 51035, N'Имя пользователя обязательно.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Users WHERE Username = @Username)
        THROW 51035, N'Пользователь с таким именем уже существует.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Roles WHERE RoleID = @RoleID)
        THROW 51035, N'Роль не найдена.', 1;

    IF @EmployeeID IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM dbo.Employees WHERE EmployeeID = @EmployeeID)
        THROW 51034, N'Сотрудник не найден.', 1;

    IF @SupplierID IS NOT NULL
        THROW 51035, N'Учётные записи поставщиков не поддерживаются.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Roles WHERE RoleID = @RoleID AND RoleCode = N'RENTER')
    BEGIN
        IF @ClientID IS NULL
            THROW 51035, N'Для роли «Арендатор» обязателен клиент.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.Clients WHERE ClientID = @ClientID AND IsDeleted = 0)
            THROW 51001, N'Клиент не найден или удалён.', 1;
        IF EXISTS (SELECT 1 FROM dbo.Users WHERE ClientID = @ClientID)
            THROW 51035, N'Для этого клиента уже создана учётная запись.', 1;
    END
    ELSE
    BEGIN
        IF @ClientID IS NOT NULL
            THROW 51035, N'Привязка к клиенту допустима только для роли «Арендатор».', 1;
        IF @EmployeeID IS NULL
            THROW 51034, N'Для роли сотрудника обязателен сотрудник.', 1;
    END

    INSERT INTO dbo.Users
        (Username, PasswordHash, PasswordSalt, PasswordAlgorithm, PasswordIterations,
         RoleID, EmployeeID, ClientID, SupplierID, IsActive, PasswordChangedAt)
    VALUES
        (@Username, @PasswordHash, ISNULL(@PasswordSalt, 0x),
         @PasswordAlgorithm, @PasswordIterations,
         @RoleID, @EmployeeID, @ClientID, @SupplierID, 1, SYSDATETIME());

    SET @UserID = SCOPE_IDENTITY();

    INSERT INTO dbo.AuditLog
        (UserName, ActionType, TableName, RecordID, OldValue, NewValue)
    VALUES
        (SUSER_SNAME(), N'INSERT', N'Users', CAST(@UserID AS NVARCHAR(50)), NULL,
         N'Создана учётная запись ' + @Username);
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_App_Users_Update
    @UserID      INT,
    @RoleID      INT,
    @IsActive    BIT,
    @EmployeeID  INT = NULL,
    @ClientID    INT = NULL,
    @SupplierID  INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Users WHERE UserID = @UserID)
        THROW 51035, N'Пользователь не найден.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Roles WHERE RoleID = @RoleID)
        THROW 51035, N'Роль не найдена.', 1;

    IF @SupplierID IS NOT NULL
        THROW 51035, N'Учётные записи поставщиков не поддерживаются.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Roles WHERE RoleID = @RoleID AND RoleCode = N'RENTER')
    BEGIN
        IF @ClientID IS NULL
            THROW 51035, N'Для роли «Арендатор» обязателен клиент.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.Clients WHERE ClientID = @ClientID AND IsDeleted = 0)
            THROW 51001, N'Клиент не найден или удалён.', 1;
        IF EXISTS (SELECT 1 FROM dbo.Users WHERE ClientID = @ClientID AND UserID <> @UserID)
            THROW 51035, N'Для этого клиента уже создана учётная запись.', 1;
    END
    ELSE
    BEGIN
        IF @ClientID IS NOT NULL
            THROW 51035, N'Привязка к клиенту допустима только для роли «Арендатор».', 1;
        IF @EmployeeID IS NULL
            THROW 51034, N'Для роли сотрудника обязателен сотрудник.', 1;
    END

    UPDATE dbo.Users
    SET RoleID = @RoleID,
        IsActive = @IsActive,
        EmployeeID = @EmployeeID,
        ClientID = @ClientID,
        SupplierID = NULL
    WHERE UserID = @UserID;

    INSERT INTO dbo.AuditLog
        (UserName, ActionType, TableName, RecordID, OldValue, NewValue)
    VALUES
        (SUSER_SNAME(), N'UPDATE', N'Users', CAST(@UserID AS NVARCHAR(50)), NULL,
         N'Изменена учётная запись');
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_App_Users_SetPassword
    @UserID             INT,
    @PasswordHash       VARBINARY(64),
    @PasswordSalt       VARBINARY(32) = NULL,
    @PasswordAlgorithm  NVARCHAR(20) = N'bcrypt',
    @PasswordIterations INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Users WHERE UserID = @UserID)
        THROW 51035, N'Пользователь не найден.', 1;

    UPDATE dbo.Users
    SET PasswordHash = @PasswordHash,
        PasswordSalt = ISNULL(@PasswordSalt, 0x),
        PasswordAlgorithm = @PasswordAlgorithm,
        PasswordIterations = @PasswordIterations,
        PasswordChangedAt = SYSDATETIME(),
        FailedLoginCount = 0,
        LockedUntil = NULL
    WHERE UserID = @UserID;

    INSERT INTO dbo.AuditLog
        (UserName, ActionType, TableName, RecordID, OldValue, NewValue)
    VALUES
        (SUSER_SNAME(), N'PASSWORD', N'Users', CAST(@UserID AS NVARCHAR(50)), NULL,
         N'Пароль изменён');
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_App_UserSettings_Save
    @UserID          INT,
    @Theme           NVARCHAR(10),
    @Language        NVARCHAR(5),
    @DateFormat      NVARCHAR(20),
    @Currency        NVARCHAR(3),
    @PageSize        INT,
    @DefaultFilters  NVARCHAR(MAX) = NULL,
    @VisibleColumns  NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Theme NOT IN (N'light', N'dark', N'system')
        THROW 51064, N'Недопустимая тема оформления.', 1;
    IF @PageSize < 5 OR @PageSize > 100
        THROW 51064, N'Размер страницы должен быть от 5 до 100.', 1;

    MERGE dbo.UserSettings AS target
    USING (SELECT @UserID AS UserID) AS source
        ON target.UserID = source.UserID
    WHEN MATCHED THEN
        UPDATE SET
            Theme = @Theme,
            Language = @Language,
            DateFormat = @DateFormat,
            Currency = @Currency,
            PageSize = @PageSize,
            DefaultFilters = @DefaultFilters,
            VisibleColumns = @VisibleColumns,
            UpdatedAt = SYSDATETIME()
    WHEN NOT MATCHED THEN
        INSERT (UserID, Theme, Language, DateFormat, Currency, PageSize,
                DefaultFilters, VisibleColumns)
        VALUES (@UserID, @Theme, @Language, @DateFormat, @Currency, @PageSize,
                @DefaultFilters, @VisibleColumns);
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_App_Reservations_Create
    @ClientID        INT,
    @InstrumentID    INT,
    @StartDate       DATE,
    @EndDate         DATE,
    @Comment         NVARCHAR(300) = NULL,
    @CreatedByUserID INT = NULL,
    @ReservationID   INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @EndDate < @StartDate
        THROW 51061, N'Дата окончания бронирования не может быть раньше даты начала.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Clients WHERE ClientID = @ClientID AND IsDeleted = 0)
        THROW 51001, N'Клиент не найден или удалён.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Instruments WHERE InstrumentID = @InstrumentID)
        THROW 51011, N'Инструмент не найден.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Instruments WHERE InstrumentID = @InstrumentID AND Status = N'Списан')
        THROW 51012, N'Списанный инструмент нельзя забронировать.', 1;

    INSERT INTO dbo.Reservations
        (ClientID, InstrumentID, StartDate, EndDate, Status, Comment, CreatedByUserID)
    VALUES
        (@ClientID, @InstrumentID, @StartDate, @EndDate, N'Новая', @Comment, @CreatedByUserID);

    SET @ReservationID = SCOPE_IDENTITY();

    INSERT INTO dbo.AuditLog
        (UserName, ActionType, TableName, RecordID, OldValue, NewValue)
    VALUES
        (SUSER_SNAME(), N'INSERT', N'Reservations', CAST(@ReservationID AS NVARCHAR(50)), NULL,
         N'Создано бронирование');
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_App_Reservations_SetStatus
    @ReservationID     INT,
    @Status            NVARCHAR(20),
    @UserID            INT = NULL,
    @ConvertedRentalID INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @CurrentStatus NVARCHAR(20);

    SELECT @CurrentStatus = Status
    FROM dbo.Reservations
    WHERE ReservationID = @ReservationID;

    IF @CurrentStatus IS NULL
        THROW 51060, N'Бронирование не найдено.', 1;

    IF @Status NOT IN (N'Новая', N'Подтверждена', N'Отменена', N'Преобразована')
        THROW 51061, N'Недопустимый статус бронирования.', 1;

    IF @CurrentStatus = N'Отменена' OR @CurrentStatus = N'Преобразована'
        THROW 51063, N'Завершённое бронирование нельзя изменить.', 1;

    IF @CurrentStatus = N'Новая' AND @Status NOT IN (N'Подтверждена', N'Отменена')
        THROW 51063, N'Новое бронирование можно подтвердить или отменить.', 1;

    IF @CurrentStatus = N'Подтверждена' AND @Status NOT IN (N'Отменена', N'Преобразована')
        THROW 51063, N'Подтверждённое бронирование можно отменить или преобразовать в аренду.', 1;

    UPDATE dbo.Reservations
    SET Status = @Status,
        ConvertedRentalID = CASE
            WHEN @Status = N'Преобразована' THEN @ConvertedRentalID
            ELSE ConvertedRentalID
        END
    WHERE ReservationID = @ReservationID;

    INSERT INTO dbo.AuditLog
        (UserName, ActionType, TableName, RecordID, OldValue, NewValue)
    VALUES
        (SUSER_SNAME(), N'UPDATE', N'Reservations', CAST(@ReservationID AS NVARCHAR(50)),
         @CurrentStatus, @Status);
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_App_Rentals_CreateFromJson
    @ClientID          INT,
    @EmployeeID        INT,
    @RentalDate        DATETIME2(0) = NULL,
    @PlannedReturnDate DATE,
    @DepositAmount     DECIMAL(10,2) = NULL,
    @Comment           NVARCHAR(300) = NULL,
    @ItemsJson         NVARCHAR(MAX),
    @CreatedByUserID   INT = NULL,
    @RentalID          INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Items dbo.RentalItemInput;

    INSERT INTO @Items (InstrumentID, RentalDays)
    SELECT InstrumentID, RentalDays
    FROM OPENJSON(@ItemsJson)
    WITH
    (
        InstrumentID INT '$.instrument_id',
        RentalDays   INT '$.days'
    )
    WHERE InstrumentID IS NOT NULL AND RentalDays IS NOT NULL;

    IF NOT EXISTS (SELECT 1 FROM @Items)
        THROW 51026, N'Не указаны инструменты для аренды.', 1;

    EXEC dbo.sp_Rentals_Create
        @ClientID = @ClientID,
        @EmployeeID = @EmployeeID,
        @RentalDate = @RentalDate,
        @PlannedReturnDate = @PlannedReturnDate,
        @DepositAmount = @DepositAmount,
        @Comment = @Comment,
        @Items = @Items,
        @RentalID = @RentalID OUTPUT;

    UPDATE dbo.Rentals
    SET CreatedByUserID = @CreatedByUserID
    WHERE RentalID = @RentalID;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_App_Supplies_CreateFromJson
    @SupplierID  INT,
    @EmployeeID  INT,
    @SupplyDate  DATE,
    @Comment     NVARCHAR(300) = NULL,
    @ItemsJson   NVARCHAR(MAX),
    @SupplyID    INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Items TABLE
    (
        InstrumentID  INT NOT NULL PRIMARY KEY,
        PurchasePrice DECIMAL(12,2) NOT NULL
    );

    INSERT INTO @Items (InstrumentID, PurchasePrice)
    SELECT InstrumentID, PurchasePrice
    FROM OPENJSON(@ItemsJson)
    WITH
    (
        InstrumentID  INT '$.instrument_id',
        PurchasePrice DECIMAL(12,2) '$.purchase_price'
    )
    WHERE InstrumentID IS NOT NULL AND PurchasePrice IS NOT NULL;

    IF NOT EXISTS (SELECT 1 FROM @Items)
        THROW 51065, N'Не указаны позиции поставки.', 1;

    IF EXISTS (SELECT 1 FROM @Items WHERE PurchasePrice <= 0)
        THROW 51036, N'Закупочная цена должна быть больше нуля.', 1;

    IF EXISTS
    (
        SELECT 1
        FROM @Items AS it
            LEFT JOIN dbo.Instruments AS i ON i.InstrumentID = it.InstrumentID
        WHERE i.InstrumentID IS NULL
    )
        THROW 51011, N'Один или несколько инструментов не найдены.', 1;

    EXEC dbo.sp_Supplies_Create
        @SupplierID = @SupplierID,
        @EmployeeID = @EmployeeID,
        @SupplyDate = @SupplyDate,
        @Comment = @Comment,
        @SupplyID = @SupplyID OUTPUT;

    INSERT INTO dbo.SupplyItems (SupplyID, InstrumentID, PurchasePrice)
    SELECT @SupplyID, InstrumentID, PurchasePrice
    FROM @Items;
END;
GO

PRINT N'Расширение схемы для веб-приложения создано.';
GO
