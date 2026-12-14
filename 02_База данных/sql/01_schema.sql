/*
    Проект: «Аренда музыкальных инструментов»
    Файл:   01_schema.sql
    Назначение: создание таблиц, ограничений, индексов и связей (3НФ).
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
   Справочники: роли, должности, категории, производители
   ============================================================ */

CREATE TABLE dbo.Roles
(
    RoleID       INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Roles PRIMARY KEY,
    RoleCode     NVARCHAR(40)      NOT NULL
        CONSTRAINT UQ_Roles_RoleCode UNIQUE,
    RoleName     NVARCHAR(50)      NOT NULL
        CONSTRAINT UQ_Roles_RoleName UNIQUE,
    Description  NVARCHAR(200)     NULL
);
GO

CREATE TABLE dbo.Positions
(
    PositionID   INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Positions PRIMARY KEY,
    Title        NVARCHAR(100)     NOT NULL
        CONSTRAINT UQ_Positions_Title UNIQUE,
    BaseSalary   DECIMAL(12,2)     NOT NULL
        CONSTRAINT CK_Positions_BaseSalary CHECK (BaseSalary >= 0)
);
GO

CREATE TABLE dbo.InstrumentCategories
(
    CategoryID    INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_InstrumentCategories PRIMARY KEY,
    CategoryName  NVARCHAR(100)     NOT NULL
        CONSTRAINT UQ_InstrumentCategories_Name UNIQUE,
    Description   NVARCHAR(300)     NULL
);
GO

CREATE TABLE dbo.Manufacturers
(
    ManufacturerID    INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Manufacturers PRIMARY KEY,
    ManufacturerName  NVARCHAR(100)     NOT NULL
        CONSTRAINT UQ_Manufacturers_Name UNIQUE,
    Country           NVARCHAR(60)      NULL
);
GO

/* ============================================================
   Сотрудники и пользователи системы
   ============================================================ */

CREATE TABLE dbo.Employees
(
    EmployeeID    INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Employees PRIMARY KEY,
    LastName      NVARCHAR(50)      NOT NULL,
    FirstName     NVARCHAR(50)      NOT NULL,
    MiddleName    NVARCHAR(50)      NULL,
    PositionID    INT               NOT NULL,
    Phone         NVARCHAR(20)      NOT NULL
        CONSTRAINT UQ_Employees_Phone UNIQUE,
    Email         NVARCHAR(100)     NULL,
    BirthDate     DATE              NULL,
    HireDate      DATE              NOT NULL,
    Salary        DECIMAL(12,2)     NOT NULL
        CONSTRAINT CK_Employees_Salary CHECK (Salary >= 0),
    Status        NVARCHAR(20)      NOT NULL
        CONSTRAINT DF_Employees_Status DEFAULT N'Работает'
        CONSTRAINT CK_Employees_Status CHECK (Status IN (N'Работает', N'Отпуск', N'Уволен')),
    CreatedAt     DATETIME2(0)      NOT NULL
        CONSTRAINT DF_Employees_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT FK_Employees_Positions FOREIGN KEY (PositionID)
        REFERENCES dbo.Positions (PositionID),
    CONSTRAINT CK_Employees_BirthDate CHECK (BirthDate IS NULL OR BirthDate < HireDate)
);
GO

CREATE UNIQUE INDEX UX_Employees_Email
    ON dbo.Employees (Email)
    WHERE Email IS NOT NULL;
GO

CREATE TABLE dbo.Users
(
    UserID        INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Users PRIMARY KEY,
    Username      NVARCHAR(50)      NOT NULL
        CONSTRAINT UQ_Users_Username UNIQUE,
    PasswordHash  VARBINARY(64)     NOT NULL,
    PasswordSalt  VARBINARY(32)     NOT NULL,
    RoleID        INT               NOT NULL,
    EmployeeID    INT               NULL,
    IsActive      BIT               NOT NULL
        CONSTRAINT DF_Users_IsActive DEFAULT 1,
    CreatedAt     DATETIME2(0)      NOT NULL
        CONSTRAINT DF_Users_CreatedAt DEFAULT SYSDATETIME(),
    LastLoginAt   DATETIME2(0)      NULL,
    CONSTRAINT FK_Users_Roles FOREIGN KEY (RoleID)
        REFERENCES dbo.Roles (RoleID),
    CONSTRAINT FK_Users_Employees FOREIGN KEY (EmployeeID)
        REFERENCES dbo.Employees (EmployeeID)
);
GO

CREATE UNIQUE INDEX UX_Users_EmployeeID
    ON dbo.Users (EmployeeID)
    WHERE EmployeeID IS NOT NULL;
GO

/* ============================================================
   Клиенты
   ============================================================ */

CREATE TABLE dbo.Clients
(
    ClientID          INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Clients PRIMARY KEY,
    LastName          NVARCHAR(50)      NOT NULL,
    FirstName         NVARCHAR(50)      NOT NULL,
    MiddleName        NVARCHAR(50)      NULL,
    BirthDate         DATE              NULL,
    Phone             NVARCHAR(20)      NOT NULL
        CONSTRAINT UQ_Clients_Phone UNIQUE,
    Email             NVARCHAR(100)     NULL,
    PassportSeries    CHAR(4)           NULL,
    PassportNumber    CHAR(6)           NULL,
    Address           NVARCHAR(200)     NULL,
    RegistrationDate  DATE              NOT NULL
        CONSTRAINT DF_Clients_RegistrationDate DEFAULT CAST(GETDATE() AS DATE),
    IsDeleted         BIT               NOT NULL
        CONSTRAINT DF_Clients_IsDeleted DEFAULT 0,
    CONSTRAINT CK_Clients_Phone CHECK (Phone LIKE N'+%' AND LEN(Phone) >= 10),
    CONSTRAINT CK_Clients_Passport CHECK
    (
        (PassportSeries IS NULL AND PassportNumber IS NULL)
        OR
        (PassportSeries IS NOT NULL AND PassportNumber IS NOT NULL)
    )
);
GO

CREATE UNIQUE INDEX UX_Clients_Passport
    ON dbo.Clients (PassportSeries, PassportNumber)
    WHERE PassportSeries IS NOT NULL
      AND PassportNumber IS NOT NULL
      AND IsDeleted = 0;
GO

CREATE UNIQUE INDEX UX_Clients_Email
    ON dbo.Clients (Email)
    WHERE Email IS NOT NULL AND IsDeleted = 0;
GO

CREATE INDEX IX_Clients_LastName_FirstName
    ON dbo.Clients (LastName, FirstName);
GO

/* ============================================================
   Музыкальные инструменты
   ============================================================ */

CREATE TABLE dbo.Instruments
(
    InstrumentID       INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Instruments PRIMARY KEY,
    InventoryNumber    NVARCHAR(20)      NOT NULL
        CONSTRAINT UQ_Instruments_InventoryNumber UNIQUE,
    CategoryID         INT               NOT NULL,
    ManufacturerID     INT               NOT NULL,
    ModelName          NVARCHAR(100)     NOT NULL,
    SerialNumber       NVARCHAR(50)      NULL,
    PurchaseDate       DATE              NOT NULL,
    PurchasePrice      DECIMAL(12,2)     NOT NULL
        CONSTRAINT CK_Instruments_PurchasePrice CHECK (PurchasePrice > 0),
    RentalPricePerDay  DECIMAL(10,2)     NOT NULL
        CONSTRAINT CK_Instruments_RentalPrice CHECK (RentalPricePerDay > 0),
    DepositAmount      DECIMAL(10,2)     NOT NULL
        CONSTRAINT DF_Instruments_Deposit DEFAULT 0
        CONSTRAINT CK_Instruments_Deposit CHECK (DepositAmount >= 0),
    ConditionStatus    NVARCHAR(30)      NOT NULL
        CONSTRAINT DF_Instruments_Condition DEFAULT N'Отличное'
        CONSTRAINT CK_Instruments_Condition CHECK
        (
            ConditionStatus IN
            (N'Отличное', N'Хорошее', N'Удовлетворительное', N'Требует ремонта')
        ),
    Status             NVARCHAR(20)      NOT NULL
        CONSTRAINT DF_Instruments_Status DEFAULT N'Доступен'
        CONSTRAINT CK_Instruments_Status CHECK
        (
            Status IN (N'Доступен', N'Арендован', N'На обслуживании', N'Списан')
        ),
    Description        NVARCHAR(500)     NULL,
    CreatedAt          DATETIME2(0)      NOT NULL
        CONSTRAINT DF_Instruments_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT FK_Instruments_Categories FOREIGN KEY (CategoryID)
        REFERENCES dbo.InstrumentCategories (CategoryID),
    CONSTRAINT FK_Instruments_Manufacturers FOREIGN KEY (ManufacturerID)
        REFERENCES dbo.Manufacturers (ManufacturerID)
);
GO

CREATE UNIQUE INDEX UX_Instruments_SerialNumber
    ON dbo.Instruments (SerialNumber)
    WHERE SerialNumber IS NOT NULL;
GO

CREATE INDEX IX_Instruments_Category_Status
    ON dbo.Instruments (CategoryID, Status);
GO

CREATE INDEX IX_Instruments_Manufacturer
    ON dbo.Instruments (ManufacturerID);
GO

/* ============================================================
   Аренда: договоры, позиции, платежи, возвраты
   ============================================================ */

CREATE TABLE dbo.Rentals
(
    RentalID          INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Rentals PRIMARY KEY,
    RentalNumber      AS ('R-' + RIGHT('000000' + CAST(RentalID AS VARCHAR(6)), 6)) PERSISTED,
    ClientID          INT               NOT NULL,
    EmployeeID        INT               NOT NULL,
    RentalDate        DATETIME2(0)      NOT NULL
        CONSTRAINT DF_Rentals_RentalDate DEFAULT SYSDATETIME(),
    PlannedReturnDate DATE              NOT NULL,
    ActualReturnDate  DATE              NULL,
    DepositAmount     DECIMAL(10,2)     NOT NULL
        CONSTRAINT DF_Rentals_Deposit DEFAULT 0
        CONSTRAINT CK_Rentals_Deposit CHECK (DepositAmount >= 0),
    PenaltyAmount     DECIMAL(10,2)     NOT NULL
        CONSTRAINT DF_Rentals_Penalty DEFAULT 0
        CONSTRAINT CK_Rentals_Penalty CHECK (PenaltyAmount >= 0),
    TotalAmount       DECIMAL(12,2)     NOT NULL
        CONSTRAINT DF_Rentals_Total DEFAULT 0
        CONSTRAINT CK_Rentals_Total CHECK (TotalAmount >= 0),
    Status            NVARCHAR(20)      NOT NULL
        CONSTRAINT DF_Rentals_Status DEFAULT N'Активна'
        CONSTRAINT CK_Rentals_Status CHECK
        (
            Status IN (N'Активна', N'Возвращена', N'Просрочена', N'Отменена')
        ),
    Comment           NVARCHAR(300)     NULL,
    CreatedAt         DATETIME2(0)      NOT NULL
        CONSTRAINT DF_Rentals_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT FK_Rentals_Clients FOREIGN KEY (ClientID)
        REFERENCES dbo.Clients (ClientID),
    CONSTRAINT FK_Rentals_Employees FOREIGN KEY (EmployeeID)
        REFERENCES dbo.Employees (EmployeeID),
    CONSTRAINT CK_Rentals_PlannedReturn CHECK
        (PlannedReturnDate >= CAST(RentalDate AS DATE)),
    CONSTRAINT CK_Rentals_ActualReturn CHECK
        (ActualReturnDate IS NULL OR ActualReturnDate >= CAST(RentalDate AS DATE))
);
GO

CREATE INDEX IX_Rentals_Client ON dbo.Rentals (ClientID);
CREATE INDEX IX_Rentals_Employee ON dbo.Rentals (EmployeeID);
CREATE INDEX IX_Rentals_Status_Date ON dbo.Rentals (Status, RentalDate);
GO

CREATE TABLE dbo.RentalItems
(
    RentalItemID     INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_RentalItems PRIMARY KEY,
    RentalID         INT               NOT NULL,
    InstrumentID     INT               NOT NULL,
    DailyRate        DECIMAL(10,2)     NOT NULL
        CONSTRAINT CK_RentalItems_DailyRate CHECK (DailyRate > 0),
    RentalDays       INT               NOT NULL
        CONSTRAINT CK_RentalItems_RentalDays CHECK (RentalDays > 0),
    LineAmount       AS (DailyRate * RentalDays) PERSISTED,
    ReturnCondition  NVARCHAR(30)      NULL,
    Comment          NVARCHAR(200)     NULL,
    CONSTRAINT FK_RentalItems_Rentals FOREIGN KEY (RentalID)
        REFERENCES dbo.Rentals (RentalID),
    CONSTRAINT FK_RentalItems_Instruments FOREIGN KEY (InstrumentID)
        REFERENCES dbo.Instruments (InstrumentID),
    CONSTRAINT UQ_RentalItems_Rental_Instrument UNIQUE (RentalID, InstrumentID),
    CONSTRAINT CK_RentalItems_ReturnCondition CHECK
    (
        ReturnCondition IS NULL
        OR ReturnCondition IN
        (N'Отличное', N'Хорошее', N'Удовлетворительное', N'Требует ремонта')
    )
);
GO

CREATE INDEX IX_RentalItems_Instrument ON dbo.RentalItems (InstrumentID);
GO

CREATE TABLE dbo.Payments
(
    PaymentID      INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Payments PRIMARY KEY,
    RentalID       INT               NOT NULL,
    PaymentDate    DATETIME2(0)      NOT NULL
        CONSTRAINT DF_Payments_PaymentDate DEFAULT SYSDATETIME(),
    Amount         DECIMAL(12,2)     NOT NULL
        CONSTRAINT CK_Payments_Amount CHECK (Amount > 0),
    PaymentMethod  NVARCHAR(20)      NOT NULL
        CONSTRAINT CK_Payments_Method CHECK
        (
            PaymentMethod IN (N'Наличные', N'Карта', N'Перевод', N'Зачёт залога')
        ),
    PaymentType    NVARCHAR(20)      NOT NULL
        CONSTRAINT CK_Payments_Type CHECK
        (
            PaymentType IN
            (N'Аренда', N'Залог', N'Доплата', N'Возврат залога', N'Штраф')
        ),
    Comment        NVARCHAR(300)     NULL,
    CONSTRAINT FK_Payments_Rentals FOREIGN KEY (RentalID)
        REFERENCES dbo.Rentals (RentalID)
);
GO

CREATE INDEX IX_Payments_Rental_Date
    ON dbo.Payments (RentalID, PaymentDate);
GO

CREATE TABLE dbo.Returns
(
    ReturnID       INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Returns PRIMARY KEY,
    RentalID       INT               NOT NULL
        CONSTRAINT UQ_Returns_Rental UNIQUE,
    ReturnDate     DATE              NOT NULL,
    EmployeeID     INT               NOT NULL,
    LateDays       INT               NOT NULL
        CONSTRAINT DF_Returns_LateDays DEFAULT 0
        CONSTRAINT CK_Returns_LateDays CHECK (LateDays >= 0),
    LateFee        DECIMAL(10,2)     NOT NULL
        CONSTRAINT DF_Returns_LateFee DEFAULT 0
        CONSTRAINT CK_Returns_LateFee CHECK (LateFee >= 0),
    DamageFee      DECIMAL(10,2)     NOT NULL
        CONSTRAINT DF_Returns_DamageFee DEFAULT 0
        CONSTRAINT CK_Returns_DamageFee CHECK (DamageFee >= 0),
    DepositUsed    DECIMAL(10,2)     NOT NULL
        CONSTRAINT DF_Returns_DepositUsed DEFAULT 0
        CONSTRAINT CK_Returns_DepositUsed CHECK (DepositUsed >= 0),
    DepositRefund  DECIMAL(10,2)     NOT NULL
        CONSTRAINT DF_Returns_DepositRefund DEFAULT 0
        CONSTRAINT CK_Returns_DepositRefund CHECK (DepositRefund >= 0),
    Notes          NVARCHAR(300)     NULL,
    CreatedAt      DATETIME2(0)      NOT NULL
        CONSTRAINT DF_Returns_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT FK_Returns_Rentals FOREIGN KEY (RentalID)
        REFERENCES dbo.Rentals (RentalID),
    CONSTRAINT FK_Returns_Employees FOREIGN KEY (EmployeeID)
        REFERENCES dbo.Employees (EmployeeID)
);
GO

/* ============================================================
   Обслуживание инструментов
   ============================================================ */

CREATE TABLE dbo.Maintenance
(
    MaintenanceID  INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Maintenance PRIMARY KEY,
    InstrumentID   INT               NOT NULL,
    StartDate      DATE              NOT NULL,
    EndDate        DATE              NULL,
    Description    NVARCHAR(300)     NOT NULL,
    Cost           DECIMAL(10,2)     NOT NULL
        CONSTRAINT DF_Maintenance_Cost DEFAULT 0
        CONSTRAINT CK_Maintenance_Cost CHECK (Cost >= 0),
    Status         NVARCHAR(20)      NOT NULL
        CONSTRAINT DF_Maintenance_Status DEFAULT N'В работе'
        CONSTRAINT CK_Maintenance_Status CHECK
        (
            Status IN (N'В работе', N'Завершён', N'Отменён')
        ),
    EmployeeID     INT               NULL,
    CreatedAt      DATETIME2(0)      NOT NULL
        CONSTRAINT DF_Maintenance_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT FK_Maintenance_Instruments FOREIGN KEY (InstrumentID)
        REFERENCES dbo.Instruments (InstrumentID),
    CONSTRAINT FK_Maintenance_Employees FOREIGN KEY (EmployeeID)
        REFERENCES dbo.Employees (EmployeeID),
    CONSTRAINT CK_Maintenance_Dates CHECK
        (EndDate IS NULL OR EndDate >= StartDate)
);
GO

CREATE INDEX IX_Maintenance_Instrument_Status
    ON dbo.Maintenance (InstrumentID, Status);
GO

/* ============================================================
   Поставщики и поставки
   ============================================================ */

CREATE TABLE dbo.Suppliers
(
    SupplierID     INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Suppliers PRIMARY KEY,
    SupplierName   NVARCHAR(100)     NOT NULL
        CONSTRAINT UQ_Suppliers_Name UNIQUE,
    INN            CHAR(10)          NULL,
    ContactPerson  NVARCHAR(100)     NULL,
    Phone          NVARCHAR(20)      NULL,
    Email          NVARCHAR(100)     NULL,
    Address        NVARCHAR(200)     NULL,
    IsActive       BIT               NOT NULL
        CONSTRAINT DF_Suppliers_IsActive DEFAULT 1,
    CreatedAt      DATETIME2(0)      NOT NULL
        CONSTRAINT DF_Suppliers_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT CK_Suppliers_INN CHECK
    (
        INN IS NULL OR (LEN(INN) = 10 AND INN NOT LIKE '%[^0-9]%')
    )
);
GO

CREATE UNIQUE INDEX UX_Suppliers_INN
    ON dbo.Suppliers (INN)
    WHERE INN IS NOT NULL;
GO

CREATE TABLE dbo.Supplies
(
    SupplyID     INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_Supplies PRIMARY KEY,
    SupplierID   INT               NOT NULL,
    EmployeeID   INT               NOT NULL,
    SupplyDate   DATE              NOT NULL,
    TotalAmount  DECIMAL(12,2)     NOT NULL
        CONSTRAINT DF_Supplies_Total DEFAULT 0
        CONSTRAINT CK_Supplies_Total CHECK (TotalAmount >= 0),
    Comment      NVARCHAR(300)     NULL,
    CreatedAt    DATETIME2(0)      NOT NULL
        CONSTRAINT DF_Supplies_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT FK_Supplies_Suppliers FOREIGN KEY (SupplierID)
        REFERENCES dbo.Suppliers (SupplierID),
    CONSTRAINT FK_Supplies_Employees FOREIGN KEY (EmployeeID)
        REFERENCES dbo.Employees (EmployeeID)
);
GO

CREATE TABLE dbo.SupplyItems
(
    SupplyItemID   INT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_SupplyItems PRIMARY KEY,
    SupplyID       INT               NOT NULL,
    InstrumentID   INT               NOT NULL,
    PurchasePrice  DECIMAL(12,2)     NOT NULL
        CONSTRAINT CK_SupplyItems_Price CHECK (PurchasePrice > 0),
    CONSTRAINT FK_SupplyItems_Supplies FOREIGN KEY (SupplyID)
        REFERENCES dbo.Supplies (SupplyID),
    CONSTRAINT FK_SupplyItems_Instruments FOREIGN KEY (InstrumentID)
        REFERENCES dbo.Instruments (InstrumentID),
    CONSTRAINT UQ_SupplyItems_Supply_Instrument UNIQUE (SupplyID, InstrumentID)
);
GO

/* ============================================================
   Журнал аудита
   ============================================================ */

CREATE TABLE dbo.AuditLog
(
    LogID        BIGINT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_AuditLog PRIMARY KEY,
    UserName     NVARCHAR(128)     NOT NULL
        CONSTRAINT DF_AuditLog_UserName DEFAULT SUSER_SNAME(),
    ActionType   NVARCHAR(20)      NOT NULL,
    TableName    NVARCHAR(50)      NOT NULL,
    RecordID     NVARCHAR(50)      NOT NULL,
    OldValue     NVARCHAR(MAX)     NULL,
    NewValue     NVARCHAR(MAX)     NULL,
    ActionDate   DATETIME2(0)      NOT NULL
        CONSTRAINT DF_AuditLog_ActionDate DEFAULT SYSDATETIME(),
    IPAddress    NVARCHAR(45)      NULL
);
GO

CREATE INDEX IX_AuditLog_ActionDate ON dbo.AuditLog (ActionDate);
CREATE INDEX IX_AuditLog_TableName ON dbo.AuditLog (TableName);
GO

PRINT N'Схема базы данных MusicRentalDB создана.';
GO
