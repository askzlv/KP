/*
    Проект: «Аренда музыкальных инструментов»
    Файл:   08_demo_queries.sql
    Назначение: демонстрационные запросы для защиты курсового проекта.
    Скрипт не изменяет данные: DML-демонстрации выполняются с откатом.
*/

USE MusicRentalDB;
GO

SET NOCOUNT ON;
GO

PRINT N'=== 1. Справочники и основные таблицы ===';
GO

SELECT * FROM dbo.Roles ORDER BY RoleID;
SELECT * FROM dbo.Positions ORDER BY PositionID;
SELECT * FROM dbo.InstrumentCategories ORDER BY CategoryID;
SELECT * FROM dbo.Manufacturers ORDER BY ManufacturerID;
SELECT * FROM dbo.Clients ORDER BY ClientID;
SELECT * FROM dbo.Employees ORDER BY EmployeeID;
SELECT * FROM dbo.Instruments ORDER BY InstrumentID;
GO

PRINT N'=== 2. Представления ===';
GO

SELECT * FROM dbo.vw_InstrumentCatalog ORDER BY CategoryName, ManufacturerName;
SELECT * FROM dbo.vw_AvailableInstruments ORDER BY RentalPricePerDay;
SELECT * FROM dbo.vw_RentalDetails ORDER BY RentalID;
SELECT * FROM dbo.vw_ActiveRentals ORDER BY RentalID;
SELECT * FROM dbo.vw_OverdueRentals ORDER BY RentalID;
SELECT * FROM dbo.vw_Debtors ORDER BY DebtAmount DESC;
SELECT * FROM dbo.vw_RevenueByMonth ORDER BY RentalMonth;
SELECT TOP (10) * FROM dbo.vw_InstrumentUtilization ORDER BY RentalCount DESC, Revenue DESC;
SELECT * FROM dbo.vw_MaintenanceSchedule ORDER BY StartDate DESC;
SELECT * FROM dbo.vw_SupplyDetails ORDER BY SupplyDate, SupplyID;
SELECT TOP (20) * FROM dbo.vw_AuditLog ORDER BY LogID DESC;
GO

PRINT N'=== 3. Функции ===';
GO

SELECT
    dbo.fn_ClientFullName(1)     AS ClientName,
    dbo.fn_EmployeeFullName(2)   AS EmployeeName,
    dbo.fn_InstrumentFullName(3) AS InstrumentName;

SELECT
    r.RentalID,
    r.RentalNumber,
    r.TotalAmount,
    r.PenaltyAmount,
    dbo.fn_RentalPaidAmount(r.RentalID)       AS PaidAmount,
    dbo.fn_RentalDebt(r.RentalID)             AS DebtAmount,
    dbo.fn_RentalDepositBalance(r.RentalID)   AS DepositBalance
FROM dbo.Rentals AS r
ORDER BY r.RentalID;

SELECT
    dbo.fn_AvailableInstrumentsCount(NULL) AS AvailableTotal,
    dbo.fn_AvailableInstrumentsCount(1)    AS AvailableStrings;

SELECT dbo.fn_CalculateLateFee(4, '2026-09-28') AS LateFeeRental4;

SELECT * FROM dbo.fn_InstrumentsByCategory(1) ORDER BY RentalPricePerDay;
GO

PRINT N'=== 4. Хранимые процедуры ===';
GO

EXEC dbo.sp_Clients_Search @SearchText = N'Иванов';

EXEC dbo.sp_Instruments_Search
    @CategoryID = NULL,
    @ManufacturerID = NULL,
    @Status = N'Доступен',
    @MinPrice = NULL,
    @MaxPrice = NULL,
    @SearchText = NULL,
    @SortBy = N'price',
    @SortDirection = N'ASC';

EXEC dbo.sp_Report_RentalsByPeriod
    @DateFrom = '2026-09-01',
    @DateTo = '2026-11-30',
    @IncludeDetails = 1;
GO

PRINT N'=== 5. Транзакция с откатом: создание аренды ===';
GO

DECLARE @newRental INT, @newPayment INT;
DECLARE @items dbo.RentalItemInput;

BEGIN TRANSACTION;

INSERT INTO @items (InstrumentID, RentalDays) VALUES (25, 2);
EXEC dbo.sp_Rentals_Create
    @ClientID = 1, @EmployeeID = 2,
    @RentalDate = '2026-12-15T10:00:00', @PlannedReturnDate = '2026-12-17',
    @DepositAmount = 4000, @Comment = N'Демонстрационная аренда',
    @Items = @items, @RentalID = @newRental OUTPUT;

SELECT @newRental AS NewRentalID,
       (SELECT COUNT(*) FROM dbo.Rentals WHERE RentalID = @newRental) AS RowsInsideTransaction;

ROLLBACK TRANSACTION;

SELECT @newRental AS NewRentalID,
       (SELECT COUNT(*) FROM dbo.Rentals WHERE RentalID = @newRental) AS RowsAfterRollback;
GO

PRINT N'=== 6. Проверка ограничения: переплата и откат ===';
GO

DECLARE @paymentID INT;
DECLARE @debtBefore DECIMAL(12,2) = dbo.fn_RentalDebt(10);

BEGIN TRANSACTION;
BEGIN TRY
    EXEC dbo.sp_Rentals_AddPayment
        @RentalID = 10, @Amount = 999999,
        @PaymentMethod = N'Карта', @PaymentType = N'Аренда',
        @Comment = N'Демонстрация запрета переплаты',
        @PaymentID = @paymentID OUTPUT;
END TRY
BEGIN CATCH
    SELECT
        ERROR_NUMBER() AS ErrorNumber,
        ERROR_MESSAGE() AS ErrorMessage;
END CATCH;
ROLLBACK TRANSACTION;

SELECT
    @debtBefore AS DebtBefore,
    dbo.fn_RentalDebt(10) AS DebtAfter;
GO

PRINT N'=== 7. Журнал аудита ===';
GO

SELECT
    LogID,
    UserName,
    ActionType,
    TableName,
    RecordID,
    ActionDate
FROM dbo.AuditLog
ORDER BY LogID DESC;
GO

/* ============================================================
   Резервное копирование, восстановление и обмен CSV выполняются
   служебными сценариями в корне проекта:
   09_backup_restore.ps1, 10_csv_export.ps1, 11_csv_import.ps1.
   ============================================================ */
