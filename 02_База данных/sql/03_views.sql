/*
    Проект: «Аренда музыкальных инструментов»
    Файл:   03_views.sql
    Назначение: представления для каталога, аренды, отчётности и контроля.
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

/* ------------------------------------------------------------
   Каталог инструментов
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_InstrumentCatalog
AS
SELECT
    i.InstrumentID,
    i.InventoryNumber,
    c.CategoryName,
    m.ManufacturerName,
    i.ModelName,
    dbo.fn_InstrumentFullName(i.InstrumentID) AS InstrumentName,
    i.SerialNumber,
    i.PurchaseDate,
    i.PurchasePrice,
    i.RentalPricePerDay,
    i.DepositAmount,
    i.ConditionStatus,
    i.Status,
    i.Description
FROM dbo.Instruments AS i
    INNER JOIN dbo.InstrumentCategories AS c ON c.CategoryID = i.CategoryID
    INNER JOIN dbo.Manufacturers AS m ON m.ManufacturerID = i.ManufacturerID;
GO

/* ------------------------------------------------------------
   Доступные для аренды инструменты
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_AvailableInstruments
AS
SELECT *
FROM dbo.vw_InstrumentCatalog
WHERE Status = N'Доступен';
GO

/* ------------------------------------------------------------
   Подробная информация о договоре аренды
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_RentalDetails
AS
SELECT
    r.RentalID,
    r.RentalNumber,
    r.RentalDate,
    r.PlannedReturnDate,
    r.ActualReturnDate,
    r.ClientID,
    dbo.fn_ClientFullName(r.ClientID) AS ClientName,
    r.EmployeeID,
    dbo.fn_EmployeeFullName(r.EmployeeID) AS EmployeeName,
    r.DepositAmount,
    r.PenaltyAmount,
    r.TotalAmount,
    dbo.fn_RentalPaidAmount(r.RentalID) AS PaidAmount,
    dbo.fn_RentalDebt(r.RentalID) AS DebtAmount,
    dbo.fn_RentalDepositBalance(r.RentalID) AS DepositBalance,
    r.Status,
    r.Comment,
    (
        SELECT COUNT(*)
        FROM dbo.RentalItems AS ri
        WHERE ri.RentalID = r.RentalID
    ) AS ItemsCount
FROM dbo.Rentals AS r;
GO

/* ------------------------------------------------------------
   Активные и просроченные аренды
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_ActiveRentals
AS
SELECT *
FROM dbo.vw_RentalDetails
WHERE Status IN (N'Активна', N'Просрочена');
GO

/* ------------------------------------------------------------
   Просроченные возвраты
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_OverdueRentals
AS
SELECT
    RentalID,
    RentalNumber,
    ClientName,
    EmployeeName,
    RentalDate,
    PlannedReturnDate,
    DATEDIFF(DAY, PlannedReturnDate, CAST(GETDATE() AS DATE)) AS OverdueDays,
    dbo.fn_CalculateLateFee(RentalID, CAST(GETDATE() AS DATE)) AS EstimatedLateFee,
    TotalAmount,
    PaidAmount,
    DebtAmount,
    Status
FROM dbo.vw_RentalDetails
WHERE Status IN (N'Активна', N'Просрочена')
  AND ActualReturnDate IS NULL
  AND PlannedReturnDate < CAST(GETDATE() AS DATE);
GO

/* ------------------------------------------------------------
   История аренды клиента
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_ClientRentalHistory
AS
WITH ClientStats AS
(
    SELECT
        ClientID,
        COUNT(*)          AS RentalsCount,
        SUM(TotalAmount)  AS TotalAmount,
        MAX(RentalDate)   AS LastRentalDate
    FROM dbo.Rentals
    WHERE Status <> N'Отменена'
    GROUP BY ClientID
)
SELECT
    c.ClientID,
    dbo.fn_ClientFullName(c.ClientID) AS ClientName,
    c.Phone,
    c.Email,
    ISNULL(cs.RentalsCount, 0) AS RentalsCount,
    ISNULL(cs.TotalAmount, 0)  AS TotalAmount,
    cs.LastRentalDate,
    c.IsDeleted
FROM dbo.Clients AS c
    LEFT JOIN ClientStats AS cs ON cs.ClientID = c.ClientID;
GO

/* ------------------------------------------------------------
   Статистика по сотрудникам
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_EmployeeRentalStats
AS
SELECT
    e.EmployeeID,
    dbo.fn_EmployeeFullName(e.EmployeeID) AS EmployeeName,
    p.Title AS PositionName,
    COUNT(r.RentalID) AS RentalsCount,
    ISNULL(SUM(r.TotalAmount), 0) AS Revenue,
    CAST(ISNULL(AVG(r.TotalAmount), 0) AS DECIMAL(12,2)) AS AvgRental
FROM dbo.Employees AS e
    INNER JOIN dbo.Positions AS p ON p.PositionID = e.PositionID
    LEFT JOIN dbo.Rentals AS r
        ON r.EmployeeID = e.EmployeeID
       AND r.Status <> N'Отменена'
GROUP BY e.EmployeeID, p.Title;
GO

/* ------------------------------------------------------------
   История аренды инструмента
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_InstrumentRentalHistory
AS
SELECT
    i.InstrumentID,
    i.InventoryNumber,
    dbo.fn_InstrumentFullName(i.InstrumentID) AS InstrumentName,
    r.RentalID,
    r.RentalNumber,
    r.RentalDate,
    r.PlannedReturnDate,
    r.ActualReturnDate,
    r.Status AS RentalStatus,
    dbo.fn_ClientFullName(r.ClientID) AS ClientName,
    ri.DailyRate,
    ri.RentalDays,
    ri.LineAmount,
    ri.ReturnCondition
FROM dbo.Instruments AS i
    LEFT JOIN dbo.RentalItems AS ri ON ri.InstrumentID = i.InstrumentID
    LEFT JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID;
GO

/* ------------------------------------------------------------
   Выручка по месяцам
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_RevenueByMonth
AS
SELECT
    FORMAT(RentalDate, 'yyyy-MM') AS RentalMonth,
    COUNT(*)                      AS RentalsCount,
    SUM(TotalAmount)              AS RentalRevenue,
    SUM(PenaltyAmount)            AS PenaltyRevenue,
    SUM(TotalAmount + PenaltyAmount) AS TotalRevenue
FROM dbo.Rentals
WHERE Status <> N'Отменена'
GROUP BY FORMAT(RentalDate, 'yyyy-MM');
GO

/* ------------------------------------------------------------
   Загрузка инструментов
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_InstrumentUtilization
AS
SELECT
    i.InstrumentID,
    dbo.fn_InstrumentFullName(i.InstrumentID) AS InstrumentName,
    c.CategoryName,
    i.Status,
    ISNULL(st.RentalCount, 0)    AS RentalCount,
    ISNULL(st.TotalRentalDays, 0) AS TotalRentalDays,
    ISNULL(st.Revenue, 0)         AS Revenue,
    DATEDIFF(DAY, i.PurchaseDate, CAST(GETDATE() AS DATE)) AS DaysInService,
    CAST(
        ISNULL(st.TotalRentalDays, 0) * 100.0
        / NULLIF(DATEDIFF(DAY, i.PurchaseDate, CAST(GETDATE() AS DATE)), 0)
        AS DECIMAL(5,2)
    ) AS UtilizationPercent
FROM dbo.Instruments AS i
    INNER JOIN dbo.InstrumentCategories AS c ON c.CategoryID = i.CategoryID
    LEFT JOIN
    (
        SELECT
            ri.InstrumentID,
            COUNT(*)            AS RentalCount,
            SUM(ri.RentalDays)  AS TotalRentalDays,
            SUM(ri.LineAmount)  AS Revenue
        FROM dbo.RentalItems AS ri
            INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
        WHERE r.Status <> N'Отменена'
        GROUP BY ri.InstrumentID
    ) AS st ON st.InstrumentID = i.InstrumentID;
GO

/* ------------------------------------------------------------
   График обслуживания
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_MaintenanceSchedule
AS
SELECT
    m.MaintenanceID,
    m.InstrumentID,
    dbo.fn_InstrumentFullName(m.InstrumentID) AS InstrumentName,
    m.StartDate,
    m.EndDate,
    m.Description,
    m.Cost,
    m.Status,
    dbo.fn_EmployeeFullName(m.EmployeeID) AS EmployeeName
FROM dbo.Maintenance AS m;
GO

/* ------------------------------------------------------------
   Должники по аренде
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_Debtors
AS
SELECT
    RentalID,
    RentalNumber,
    ClientID,
    ClientName,
    EmployeeName,
    RentalDate,
    PlannedReturnDate,
    TotalAmount,
    PenaltyAmount,
    PaidAmount,
    DebtAmount,
    Status
FROM dbo.vw_RentalDetails
WHERE DebtAmount > 0
  AND Status <> N'Отменена';
GO

/* ------------------------------------------------------------
   Пользователи системы (без хэшей паролей)
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_Users
AS
SELECT
    u.UserID,
    u.Username,
    r.RoleCode,
    r.RoleName,
    dbo.fn_EmployeeFullName(u.EmployeeID) AS EmployeeName,
    u.IsActive,
    u.CreatedAt,
    u.LastLoginAt
FROM dbo.Users AS u
    INNER JOIN dbo.Roles AS r ON r.RoleID = u.RoleID;
GO

/* ------------------------------------------------------------
   Журнал аудита
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_AuditLog
AS
SELECT
    LogID,
    UserName,
    ActionType,
    TableName,
    RecordID,
    LEFT(OldValue, 200) AS OldValuePreview,
    LEFT(NewValue, 200) AS NewValuePreview,
    ActionDate,
    IPAddress
FROM dbo.AuditLog;
GO

/* ------------------------------------------------------------
   Поставки: сводная информация
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.vw_SupplyDetails
AS
SELECT
    s.SupplyID,
    s.SupplyDate,
    sup.SupplierName,
    dbo.fn_EmployeeFullName(s.EmployeeID) AS EmployeeName,
    COUNT(si.SupplyItemID) AS ItemsCount,
    ISNULL(SUM(si.PurchasePrice), 0) AS ItemsTotal,
    s.TotalAmount,
    s.Comment
FROM dbo.Supplies AS s
    INNER JOIN dbo.Suppliers AS sup ON sup.SupplierID = s.SupplierID
    LEFT JOIN dbo.SupplyItems AS si ON si.SupplyID = s.SupplyID
GROUP BY
    s.SupplyID,
    s.SupplyDate,
    sup.SupplierName,
    s.EmployeeID,
    s.TotalAmount,
    s.Comment;
GO

PRINT N'Представления созданы.';
GO
