/*
    Проект: «Аренда музыкальных инструментов»
    Файл:   07_tests.sql
    Назначение: автоматизированные функциональные тесты SQL.
    Тесты выполняются на демонстрационных данных из 06_seed_data.sql.
    Каждый тест, изменяющий данные, выполняется в транзакции и откатывается.
*/

USE MusicRentalDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET NOCOUNT ON;
SET XACT_ABORT OFF;
GO

IF OBJECT_ID(N'tempdb..#TestResults') IS NOT NULL
    DROP TABLE #TestResults;

CREATE TABLE #TestResults
(
    TestID    VARCHAR(10)    NOT NULL,
    TestName  NVARCHAR(200)  NOT NULL,
    Expected  NVARCHAR(200)  NOT NULL,
    Actual    NVARCHAR(400)  NULL,
    Status    VARCHAR(10)    NOT NULL
);

PRINT N'Запуск автоматизированных тестов...';
GO

/* ============================================================
   TC-01. Добавление клиента (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @id INT = NULL;
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Clients_Insert
        @LastName = N'Тестов', @FirstName = N'Тест', @MiddleName = N'Тестович',
        @Phone = N'+79009990001', @Email = N'test.client@example.com',
        @PassportSeries = '9999', @PassportNumber = '999999',
        @Address = N'г. Москва, тестовая улица, 1', @ClientID = @id OUTPUT;
    IF @id IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.Clients WHERE ClientID = @id)
        SET @ok = 1;
    ELSE
        SET @actual = N'Клиент не создан';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-01', N'Добавление клиента', N'Клиент создан', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-02. Повторный паспорт клиента (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0, @id INT;
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Clients_Insert
        @LastName = N'Дубль', @FirstName = N'Паспорт', @Phone = N'+79009990002',
        @PassportSeries = '4510', @PassportNumber = '123456', @ClientID = @id OUTPUT;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51003 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-02', N'Повторный паспорт клиента', N'Ошибка 51003', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-03. Некорректный телефон клиента (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0, @id INT;
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Clients_Insert
        @LastName = N'Телефон', @FirstName = N'Плохой', @Phone = N'12345', @ClientID = @id OUTPUT;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51002 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-03', N'Некорректный телефон клиента', N'Ошибка 51002', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-04. Добавление инструмента (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @id INT = NULL;
DECLARE @cat INT, @man INT;
SELECT @cat = CategoryID FROM dbo.InstrumentCategories WHERE CategoryName = N'Струнные';
SELECT @man = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Yamaha';
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-TEST-01', @CategoryID = @cat, @ManufacturerID = @man,
        @ModelName = N'Test Model', @SerialNumber = N'TEST-SN-01',
        @PurchaseDate = '2026-01-01', @PurchasePrice = 10000,
        @RentalPricePerDay = 100, @DepositAmount = 1000,
        @ConditionStatus = N'Отличное', @InstrumentID = @id OUTPUT;
    IF @id IS NOT NULL
       AND EXISTS (SELECT 1 FROM dbo.Instruments WHERE InstrumentID = @id AND Status = N'Доступен')
        SET @ok = 1;
    ELSE
        SET @actual = N'Инструмент не создан или статус не «Доступен»';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-04', N'Добавление инструмента', N'Инструмент создан, статус «Доступен»', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-05. Повторный инвентарный номер (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0, @id INT;
DECLARE @cat INT, @man INT;
SELECT @cat = CategoryID FROM dbo.InstrumentCategories WHERE CategoryName = N'Струнные';
SELECT @man = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Yamaha';
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-001', @CategoryID = @cat, @ManufacturerID = @man,
        @ModelName = N'Duplicate', @PurchaseDate = '2026-01-01', @PurchasePrice = 10000,
        @RentalPricePerDay = 100, @DepositAmount = 1000, @InstrumentID = @id OUTPUT;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51051 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-05', N'Повторный инвентарный номер', N'Ошибка 51051', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-06. Оформление аренды доступного инструмента (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @rentalId INT = NULL;
DECLARE @total DECIMAL(12,2), @instStatus NVARCHAR(20), @inst INT;
DECLARE @items dbo.RentalItemInput;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-005';
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO @items (InstrumentID, RentalDays) VALUES (@inst, 4);
    EXEC dbo.sp_Rentals_Create
        @ClientID = 1, @EmployeeID = 2,
        @RentalDate = '2026-12-01T10:00:00', @PlannedReturnDate = '2026-12-05',
        @DepositAmount = 4000, @Comment = N'Тестовая аренда',
        @Items = @items, @RentalID = @rentalId OUTPUT;
    SELECT @total = TotalAmount FROM dbo.Rentals WHERE RentalID = @rentalId;
    SELECT @instStatus = Status FROM dbo.Instruments WHERE InstrumentID = @inst;
    IF @rentalId IS NOT NULL AND @total = 1800.00 AND @instStatus = N'Арендован'
        SET @ok = 1;
    ELSE
        SET @actual = CONCAT(N'Сумма=', @total, N', статус инструмента=', @instStatus);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-06', N'Оформление аренды', N'Сумма 1 800, инструмент арендован', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-07. Аренда занятого инструмента (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0, @rentalId INT;
DECLARE @inst INT;
DECLARE @items dbo.RentalItemInput;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-003';
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO @items (InstrumentID, RentalDays) VALUES (@inst, 4);
    EXEC dbo.sp_Rentals_Create
        @ClientID = 1, @EmployeeID = 2,
        @RentalDate = '2026-12-01T10:00:00', @PlannedReturnDate = '2026-12-05',
        @Items = @items, @RentalID = @rentalId OUTPUT;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51012 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-07', N'Аренда занятого инструмента', N'Ошибка 51012', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-08. Некорректные даты договора (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0, @rentalId INT;
DECLARE @inst INT;
DECLARE @items dbo.RentalItemInput;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-005';
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO @items (InstrumentID, RentalDays) VALUES (@inst, 4);
    EXEC dbo.sp_Rentals_Create
        @ClientID = 1, @EmployeeID = 2,
        @RentalDate = '2026-12-05T10:00:00', @PlannedReturnDate = '2026-12-01',
        @Items = @items, @RentalID = @rentalId OUTPUT;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51023 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-08', N'Некорректные даты договора', N'Ошибка 51023', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-09. Повторное добавление инструмента в договор (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0, @rentalId INT;
DECLARE @inst INT;
DECLARE @items dbo.RentalItemInput;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-005';
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO @items (InstrumentID, RentalDays) VALUES (@inst, 4);
    EXEC dbo.sp_Rentals_Create
        @ClientID = 1, @EmployeeID = 2,
        @RentalDate = '2026-12-01T10:00:00', @PlannedReturnDate = '2026-12-05',
        @Items = @items, @RentalID = @rentalId OUTPUT;
    EXEC dbo.sp_Rentals_AddItem @RentalID = @rentalId, @InstrumentID = @inst, @RentalDays = 2;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51027 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-09', N'Повторный инструмент в договоре', N'Ошибка 51027', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-10. Внесение оплаты аренды (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @rentalId INT, @paymentId INT;
DECLARE @debt DECIMAL(12,2);
DECLARE @inst INT;
DECLARE @items dbo.RentalItemInput;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-005';
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO @items (InstrumentID, RentalDays) VALUES (@inst, 4);
    EXEC dbo.sp_Rentals_Create
        @ClientID = 1, @EmployeeID = 2,
        @RentalDate = '2026-12-01T10:00:00', @PlannedReturnDate = '2026-12-05',
        @DepositAmount = 4000, @Items = @items, @RentalID = @rentalId OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @rentalId, @Amount = 1000,
        @PaymentMethod = N'Карта', @PaymentType = N'Аренда', @PaymentID = @paymentId OUTPUT;
    SET @debt = dbo.fn_RentalDebt(@rentalId);
    IF @paymentId IS NOT NULL AND @debt = 800.00 SET @ok = 1;
    ELSE SET @actual = CONCAT(N'Платёж=', @paymentId, N', долг=', @debt);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-10', N'Оплата аренды', N'Платёж создан, долг 800', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-11. Переплата по договору (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0, @rentalId INT, @paymentId INT;
DECLARE @inst INT;
DECLARE @items dbo.RentalItemInput;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-005';
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO @items (InstrumentID, RentalDays) VALUES (@inst, 4);
    EXEC dbo.sp_Rentals_Create
        @ClientID = 1, @EmployeeID = 2,
        @RentalDate = '2026-12-01T10:00:00', @PlannedReturnDate = '2026-12-05',
        @Items = @items, @RentalID = @rentalId OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @rentalId, @Amount = 2000,
        @PaymentMethod = N'Карта', @PaymentType = N'Аренда', @PaymentID = @paymentId OUTPUT;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51016 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-11', N'Переплата по договору', N'Ошибка 51016', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-12. Внесение залога (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @rentalId INT, @paymentId INT;
DECLARE @balance DECIMAL(12,2);
DECLARE @inst INT;
DECLARE @items dbo.RentalItemInput;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-005';
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO @items (InstrumentID, RentalDays) VALUES (@inst, 4);
    EXEC dbo.sp_Rentals_Create
        @ClientID = 1, @EmployeeID = 2,
        @RentalDate = '2026-12-01T10:00:00', @PlannedReturnDate = '2026-12-05',
        @DepositAmount = 4000, @Items = @items, @RentalID = @rentalId OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @rentalId, @Amount = 4000,
        @PaymentMethod = N'Карта', @PaymentType = N'Залог', @PaymentID = @paymentId OUTPUT;
    SET @balance = dbo.fn_RentalDepositBalance(@rentalId);
    IF @paymentId IS NOT NULL AND @balance = 4000.00 SET @ok = 1;
    ELSE SET @actual = CONCAT(N'Остаток залога=', @balance);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-12', N'Внесение залога', N'Остаток залога 4 000', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-13. Залог больше требуемого (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0, @rentalId INT, @paymentId INT;
DECLARE @inst INT;
DECLARE @items dbo.RentalItemInput;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-005';
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO @items (InstrumentID, RentalDays) VALUES (@inst, 4);
    EXEC dbo.sp_Rentals_Create
        @ClientID = 1, @EmployeeID = 2,
        @RentalDate = '2026-12-01T10:00:00', @PlannedReturnDate = '2026-12-05',
        @DepositAmount = 4000, @Items = @items, @RentalID = @rentalId OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @rentalId, @Amount = 5000,
        @PaymentMethod = N'Карта', @PaymentType = N'Залог', @PaymentID = @paymentId OUTPUT;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51054 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-13', N'Залог больше требуемого', N'Ошибка 51054', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-14. Возврат инструмента в срок (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @rentalId INT, @paymentId INT;
DECLARE @lateFee DECIMAL(10,2), @depositUsed DECIMAL(10,2), @depositRefund DECIMAL(10,2);
DECLARE @status NVARCHAR(20), @instStatus NVARCHAR(20);
DECLARE @inst INT;
DECLARE @items dbo.RentalItemInput;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-005';
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO @items (InstrumentID, RentalDays) VALUES (@inst, 4);
    EXEC dbo.sp_Rentals_Create
        @ClientID = 1, @EmployeeID = 2,
        @RentalDate = '2026-10-01T10:00:00', @PlannedReturnDate = '2026-10-05',
        @DepositAmount = 4000, @Items = @items, @RentalID = @rentalId OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @rentalId, @Amount = 1800,
        @PaymentMethod = N'Карта', @PaymentType = N'Аренда', @PaymentID = @paymentId OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @rentalId, @Amount = 4000,
        @PaymentMethod = N'Карта', @PaymentType = N'Залог', @PaymentID = @paymentId OUTPUT;
    EXEC dbo.sp_Rentals_Return
        @RentalID = @rentalId, @ReturnDate = '2026-10-05', @EmployeeID = 2,
        @ReturnCondition = N'Отличное', @RefundMethod = N'Карта',
        @LateFee = @lateFee OUTPUT, @DepositUsed = @depositUsed OUTPUT, @DepositRefund = @depositRefund OUTPUT;
    SELECT @status = Status FROM dbo.Rentals WHERE RentalID = @rentalId;
    SELECT @instStatus = Status FROM dbo.Instruments WHERE InstrumentID = @inst;
    IF @status = N'Возвращена' AND @lateFee = 0 AND @depositUsed = 0
       AND @depositRefund = 4000.00 AND @instStatus = N'Доступен'
        SET @ok = 1;
    ELSE
        SET @actual = CONCAT(N'Статус=', @status, N', пеня=', @lateFee,
                             N', зачёт=', @depositUsed, N', возврат=', @depositRefund,
                             N', инструмент=', @instStatus);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-14', N'Возврат в срок', N'Возврат 4 000, инструмент доступен', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-15. Просроченный возврат с удержанием из залога (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @rentalId INT, @paymentId INT;
DECLARE @lateFee DECIMAL(10,2), @depositUsed DECIMAL(10,2), @depositRefund DECIMAL(10,2);
DECLARE @penalty DECIMAL(12,2), @debt DECIMAL(12,2), @balance DECIMAL(12,2);
DECLARE @inst INT;
DECLARE @items dbo.RentalItemInput;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-005';
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO @items (InstrumentID, RentalDays) VALUES (@inst, 4);
    EXEC dbo.sp_Rentals_Create
        @ClientID = 1, @EmployeeID = 2,
        @RentalDate = '2026-10-01T10:00:00', @PlannedReturnDate = '2026-10-05',
        @DepositAmount = 4000, @Items = @items, @RentalID = @rentalId OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @rentalId, @Amount = 1800,
        @PaymentMethod = N'Карта', @PaymentType = N'Аренда', @PaymentID = @paymentId OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @rentalId, @Amount = 4000,
        @PaymentMethod = N'Карта', @PaymentType = N'Залог', @PaymentID = @paymentId OUTPUT;
    EXEC dbo.sp_Rentals_Return
        @RentalID = @rentalId, @ReturnDate = '2026-10-08', @EmployeeID = 2,
        @ReturnCondition = N'Хорошее', @RefundMethod = N'Карта',
        @LateFee = @lateFee OUTPUT, @DepositUsed = @depositUsed OUTPUT, @DepositRefund = @depositRefund OUTPUT;
    SELECT @penalty = PenaltyAmount FROM dbo.Rentals WHERE RentalID = @rentalId;
    SET @debt = dbo.fn_RentalDebt(@rentalId);
    SET @balance = dbo.fn_RentalDepositBalance(@rentalId);
    IF @lateFee = 13.50 AND @depositUsed = 13.50 AND @depositRefund = 3986.50
       AND @penalty = 13.50 AND @debt = 0 AND @balance = 0
        SET @ok = 1;
    ELSE
        SET @actual = CONCAT(N'Пеня=', @lateFee, N', зачёт=', @depositUsed,
                             N', возврат=', @depositRefund, N', штраф=', @penalty,
                             N', долг=', @debt, N', залог=', @balance);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-15', N'Просрочка с зачётом залога', N'Пеня 13,50, возврат 3 986,50, долг 0', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-16. Повторный возврат договора (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0;
DECLARE @lateFee DECIMAL(10,2), @depositUsed DECIMAL(10,2), @depositRefund DECIMAL(10,2);
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Rentals_Return
        @RentalID = 1, @ReturnDate = '2026-09-10', @EmployeeID = 2,
        @ReturnCondition = N'Отличное', @RefundMethod = N'Карта',
        @LateFee = @lateFee OUTPUT, @DepositUsed = @depositUsed OUTPUT, @DepositRefund = @depositRefund OUTPUT;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51032 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-16', N'Повторный возврат договора', N'Ошибка 51032', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-17. Отмена договора без платежей (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @rentalId INT;
DECLARE @status NVARCHAR(20), @instStatus NVARCHAR(20);
DECLARE @inst INT;
DECLARE @items dbo.RentalItemInput;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-008';
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO @items (InstrumentID, RentalDays) VALUES (@inst, 3);
    EXEC dbo.sp_Rentals_Create
        @ClientID = 1, @EmployeeID = 2,
        @RentalDate = '2026-12-10T10:00:00', @PlannedReturnDate = '2026-12-13',
        @DepositAmount = 8000, @Items = @items, @RentalID = @rentalId OUTPUT;
    EXEC dbo.sp_Rentals_Cancel @RentalID = @rentalId, @Reason = N'Тестовая отмена';
    SELECT @status = Status FROM dbo.Rentals WHERE RentalID = @rentalId;
    SELECT @instStatus = Status FROM dbo.Instruments WHERE InstrumentID = @inst;
    IF @status = N'Отменена' AND @instStatus = N'Доступен' SET @ok = 1;
    ELSE SET @actual = CONCAT(N'Статус договора=', @status, N', инструмент=', @instStatus);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-17', N'Отмена договора без платежей', N'Договор отменён, инструмент доступен', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-18. Отмена договора с платежами (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Rentals_Cancel @RentalID = 10, @Reason = N'Тестовая отмена';
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51018 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-18', N'Отмена договора с платежами', N'Ошибка 51018', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-19. Постановка инструмента на обслуживание (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @maintId INT = NULL;
DECLARE @instStatus NVARCHAR(20), @maintStatus NVARCHAR(20);
DECLARE @inst INT;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-015';
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Maintenance_Create
        @InstrumentID = @inst, @StartDate = '2026-11-01',
        @Description = N'Тестовое обслуживание', @Cost = 1000,
        @EmployeeID = 4, @MaintenanceID = @maintId OUTPUT;
    SELECT @instStatus = Status FROM dbo.Instruments WHERE InstrumentID = @inst;
    SELECT @maintStatus = Status FROM dbo.Maintenance WHERE MaintenanceID = @maintId;
    IF @maintId IS NOT NULL AND @instStatus = N'На обслуживании' AND @maintStatus = N'В работе'
        SET @ok = 1;
    ELSE
        SET @actual = CONCAT(N'Запись=', @maintId, N', инструмент=', @instStatus, N', обслуживание=', @maintStatus);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-19', N'Постановка на обслуживание', N'Инструмент на обслуживании, запись «В работе»', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-20. Повторное обслуживание того же инструмента (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0, @maintId INT;
DECLARE @inst INT;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-015';
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Maintenance_Create
        @InstrumentID = @inst, @StartDate = '2026-11-01',
        @Description = N'Первое обслуживание', @Cost = 1000,
        @EmployeeID = 4, @MaintenanceID = @maintId OUTPUT;
    EXEC dbo.sp_Maintenance_Create
        @InstrumentID = @inst, @StartDate = '2026-11-02',
        @Description = N'Второе обслуживание', @Cost = 1000,
        @EmployeeID = 4, @MaintenanceID = @maintId OUTPUT;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51040 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-20', N'Повторное обслуживание инструмента', N'Ошибка 51040', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-21. Завершение обслуживания (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @maintId INT = NULL;
DECLARE @instStatus NVARCHAR(20), @maintStatus NVARCHAR(20);
DECLARE @inst INT;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-016';
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Maintenance_Create
        @InstrumentID = @inst, @StartDate = '2026-11-01',
        @Description = N'Тестовое обслуживание', @Cost = 1500,
        @EmployeeID = 4, @MaintenanceID = @maintId OUTPUT;
    EXEC dbo.sp_Maintenance_Complete
        @MaintenanceID = @maintId, @EndDate = '2026-11-03',
        @Cost = 1500, @NewCondition = N'Хорошее';
    SELECT @instStatus = Status FROM dbo.Instruments WHERE InstrumentID = @inst;
    SELECT @maintStatus = Status FROM dbo.Maintenance WHERE MaintenanceID = @maintId;
    IF @instStatus = N'Доступен' AND @maintStatus = N'Завершён' SET @ok = 1;
    ELSE SET @actual = CONCAT(N'Инструмент=', @instStatus, N', обслуживание=', @maintStatus);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-21', N'Завершение обслуживания', N'Инструмент доступен, обслуживание завершено', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-22. Создание поставки и добавление позиции (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @supplyId INT = NULL, @itemId INT;
DECLARE @total DECIMAL(12,2), @cnt INT, @inst INT;
SELECT @inst = InstrumentID FROM dbo.Instruments WHERE InventoryNumber = N'INV-005';
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Supplies_Create
        @SupplierID = 1, @EmployeeID = 1, @SupplyDate = '2026-01-10',
        @Comment = N'Тестовая поставка', @SupplyID = @supplyId OUTPUT;
    EXEC dbo.sp_Supplies_AddItem @SupplyID = @supplyId, @InstrumentID = @inst,
        @PurchasePrice = 20000, @SupplyItemID = @itemId OUTPUT;
    SELECT @total = TotalAmount FROM dbo.Supplies WHERE SupplyID = @supplyId;
    SELECT @cnt = COUNT(*) FROM dbo.SupplyItems WHERE SupplyID = @supplyId;
    IF @supplyId IS NOT NULL AND @itemId IS NOT NULL AND @total = 20000.00 AND @cnt = 1
        SET @ok = 1;
    ELSE SET @actual = CONCAT(N'Сумма=', @total, N', позиций=', @cnt);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-22', N'Создание поставки', N'Сумма 20 000, одна позиция', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-23. Аутентификация пользователя (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'';
DECLARE @userId INT, @role NVARCHAR(50), @employee NVARCHAR(160);
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Users_Authenticate
        @Username = N'admin', @Password = N'Admin123!',
        @UserID = @userId OUTPUT, @RoleName = @role OUTPUT, @EmployeeName = @employee OUTPUT;
    IF @userId IS NOT NULL AND @role = N'Админ БД' AND @employee LIKE N'%Петров%'
        SET @ok = 1;
    ELSE SET @actual = CONCAT(N'Пользователь=', @userId, N', роль=', @role, N', сотрудник=', @employee);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-23', N'Аутентификация пользователя', N'Админ БД Петров', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-24. Неверный пароль (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0;
DECLARE @userId INT, @role NVARCHAR(50), @employee NVARCHAR(160);
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Users_Authenticate
        @Username = N'admin', @Password = N'WrongPassword',
        @UserID = @userId OUTPUT, @RoleName = @role OUTPUT, @EmployeeName = @employee OUTPUT;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51024 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-24', N'Неверный пароль', N'Ошибка 51024', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-25. Отчёт по аренде за период (позитивный)
   ============================================================ */
IF OBJECT_ID(N'tempdb..#Report') IS NOT NULL DROP TABLE #Report;
CREATE TABLE #Report
(
    RentalsCount   INT,
    RentalRevenue  DECIMAL(12,2),
    PenaltyRevenue DECIMAL(12,2),
    TotalRevenue   DECIMAL(12,2),
    PaidAmount     DECIMAL(12,2),
    DebtAmount     DECIMAL(12,2),
    AvgRental      DECIMAL(12,2)
);
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'';
DECLARE @cnt INT, @revenue DECIMAL(12,2), @penalty DECIMAL(12,2);
DECLARE @total DECIMAL(12,2), @paid DECIMAL(12,2), @debt DECIMAL(12,2), @avg DECIMAL(12,2);
BEGIN TRY
    INSERT INTO #Report
    EXEC dbo.sp_Report_RentalsByPeriod
        @DateFrom = '2026-09-01', @DateTo = '2026-11-30', @IncludeDetails = 0;
    SELECT @cnt = RentalsCount, @revenue = RentalRevenue, @penalty = PenaltyRevenue,
           @total = TotalRevenue, @paid = PaidAmount, @debt = DebtAmount, @avg = AvgRental
    FROM #Report;
    IF @cnt = 11 AND @revenue = 115750.00 AND @penalty = 2051.00
       AND @total = 117801.00 AND @paid = 97901.00 AND @debt = 19900.00
       AND @avg = 10522.73
        SET @ok = 1;
    ELSE
        SET @actual = CONCAT(N'Аренд=', @cnt, N', выручка=', @revenue, N', пеня=', @penalty,
                             N', итого=', @total, N', оплачено=', @paid,
                             N', долг=', @debt, N', средняя=', @avg);
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
END CATCH;
INSERT INTO #TestResults VALUES ('TC-25', N'Отчёт по аренде за период', N'11 аренд, выручка 117 801, долг 19 900', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-26. Представление должников (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'';
DECLARE @cnt INT, @debt DECIMAL(12,2);
BEGIN TRY
    SELECT @cnt = COUNT(*), @debt = ISNULL(SUM(DebtAmount), 0) FROM dbo.vw_Debtors;
    IF @cnt = 3 AND @debt = 19900.00 SET @ok = 1;
    ELSE SET @actual = CONCAT(N'Должников=', @cnt, N', сумма=', @debt);
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
END CATCH;
INSERT INTO #TestResults VALUES ('TC-26', N'Представление должников', N'3 должника, сумма 19 900', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-27. Количество доступных инструментов (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'';
DECLARE @cnt INT;
BEGIN TRY
    SET @cnt = dbo.fn_AvailableInstrumentsCount(NULL);
    IF @cnt = 18 SET @ok = 1;
    ELSE SET @actual = CONCAT(N'Доступных инструментов=', @cnt);
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
END CATCH;
INSERT INTO #TestResults VALUES ('TC-27', N'Количество доступных инструментов', N'18 инструментов', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-28. Расчёт пени за просрочку (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'';
DECLARE @fee DECIMAL(10,2);
BEGIN TRY
    SET @fee = dbo.fn_CalculateLateFee(2, '2026-09-16');
    IF @fee = 21.00 SET @ok = 1;
    ELSE SET @actual = CONCAT(N'Пеня=', @fee);
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
END CATCH;
INSERT INTO #TestResults VALUES ('TC-28', N'Расчёт пени за просрочку', N'Пеня 21,00', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-29. Задолженность по отменённому договору (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'';
DECLARE @debt DECIMAL(12,2);
BEGIN TRY
    SET @debt = dbo.fn_RentalDebt(12);
    IF @debt = 0 SET @ok = 1;
    ELSE SET @actual = CONCAT(N'Долг по отменённому договору=', @debt);
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
END CATCH;
INSERT INTO #TestResults VALUES ('TC-29', N'Долг по отменённому договору', N'Долг 0', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-30. Поиск и сортировка инструментов (позитивный)
   ============================================================ */
IF OBJECT_ID(N'tempdb..#Search') IS NOT NULL DROP TABLE #Search;
CREATE TABLE #Search
(
    InstrumentID      INT,
    InventoryNumber   NVARCHAR(20),
    InstrumentName    NVARCHAR(220),
    CategoryName      NVARCHAR(100),
    ManufacturerName  NVARCHAR(100),
    ModelName         NVARCHAR(100),
    RentalPricePerDay DECIMAL(10,2),
    DepositAmount     DECIMAL(10,2),
    ConditionStatus   NVARCHAR(30),
    Status            NVARCHAR(20)
);
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'';
DECLARE @cnt INT, @first DECIMAL(10,2), @last DECIMAL(10,2);
BEGIN TRY
    INSERT INTO #Search
    EXEC dbo.sp_Instruments_Search
        @SearchText = N'Yamaha', @SortBy = N'price', @SortDirection = N'ASC';
    SELECT @cnt = COUNT(*) FROM #Search;
    SELECT @first = MIN(RentalPricePerDay), @last = MAX(RentalPricePerDay) FROM #Search;
    IF @cnt = 6 AND @first <= @last SET @ok = 1;
    ELSE SET @actual = CONCAT(N'Найдено=', @cnt, N', минимальная=', @first, N', максимальная=', @last);
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
END CATCH;
INSERT INTO #TestResults VALUES ('TC-30', N'Поиск и сортировка инструментов', N'6 инструментов Yamaha', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-31. Аудит вставки инструмента (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @id INT = NULL;
DECLARE @cnt INT;
DECLARE @cat INT, @man INT;
SELECT @cat = CategoryID FROM dbo.InstrumentCategories WHERE CategoryName = N'Струнные';
SELECT @man = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Yamaha';
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-TEST-02', @CategoryID = @cat, @ManufacturerID = @man,
        @ModelName = N'Audit Test', @SerialNumber = N'TEST-SN-02',
        @PurchaseDate = '2026-01-01', @PurchasePrice = 10000,
        @RentalPricePerDay = 100, @DepositAmount = 1000, @InstrumentID = @id OUTPUT;
    SELECT @cnt = COUNT(*)
    FROM dbo.AuditLog
    WHERE TableName = N'Instruments'
      AND RecordID = CAST(@id AS NVARCHAR(50))
      AND ActionType = N'INSERT';
    IF @cnt > 0 SET @ok = 1;
    ELSE SET @actual = N'Запись аудита не найдена';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-31', N'Аудит вставки инструмента', N'Запись аудита создана', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-32. Оклад ниже базового (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0, @empId INT;
DECLARE @pos INT;
SELECT @pos = PositionID FROM dbo.Positions WHERE Title = N'Техник';
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Employees_Insert
        @LastName = N'Тестов', @FirstName = N'Оклад', @PositionID = @pos,
        @Phone = N'+79009990003', @Email = N'test.salary@example.com',
        @BirthDate = '1990-01-01', @HireDate = '2024-01-01', @Salary = 1000,
        @EmployeeID = @empId OUTPUT;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51019 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-32', N'Оклад ниже базового', N'Ошибка 51019', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-33. Удаление клиента с активной арендой (негативный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @err INT = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Clients_Delete @ClientID = 7;
    SET @actual = N'Ошибка не возникла';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @actual = CONCAT(N'Код ', @err, N': ', ERROR_MESSAGE());
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @err = 51020 SET @ok = 1;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-33', N'Удаление клиента с активной арендой', N'Ошибка 51020', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-34. Мягкое удаление клиента без аренд (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'', @id INT = NULL;
DECLARE @deleted BIT;
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_Clients_Insert
        @LastName = N'Удаляев', @FirstName = N'Тест', @Phone = N'+79009990004',
        @ClientID = @id OUTPUT;
    EXEC dbo.sp_Clients_Delete @ClientID = @id;
    SELECT @deleted = IsDeleted FROM dbo.Clients WHERE ClientID = @id;
    IF @deleted = 1 SET @ok = 1;
    ELSE SET @actual = CONCAT(N'IsDeleted=', @deleted);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT INTO #TestResults VALUES ('TC-34', N'Мягкое удаление клиента', N'IsDeleted = 1', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   TC-35. Просроченные договоры в представлении (позитивный)
   ============================================================ */
DECLARE @ok BIT = 0, @actual NVARCHAR(400) = N'';
DECLARE @cnt INT;
BEGIN TRY
    SELECT @cnt = COUNT(*) FROM dbo.vw_OverdueRentals WHERE RentalID IN (7, 8);
    IF @cnt = 2 SET @ok = 1;
    ELSE SET @actual = CONCAT(N'Найдено просроченных договоров 7 и 8: ', @cnt);
END TRY
BEGIN CATCH
    SET @actual = ERROR_MESSAGE();
END CATCH;
INSERT INTO #TestResults VALUES ('TC-35', N'Просроченные договоры', N'Договоры 7 и 8 в представлении', @actual, CASE WHEN @ok = 1 THEN 'PASS' ELSE 'FAIL' END);
GO

/* ============================================================
   Итоги тестирования
   ============================================================ */
SELECT
    TestID,
    TestName,
    Expected,
    Actual,
    Status
FROM #TestResults
ORDER BY TestID;

SELECT
    COUNT(*) AS TotalTests,
    SUM(CASE WHEN Status = 'PASS' THEN 1 ELSE 0 END) AS Passed,
    SUM(CASE WHEN Status = 'FAIL' THEN 1 ELSE 0 END) AS Failed
FROM #TestResults;

DROP TABLE #TestResults;
IF OBJECT_ID(N'tempdb..#Search') IS NOT NULL DROP TABLE #Search;
IF OBJECT_ID(N'tempdb..#Report') IS NOT NULL DROP TABLE #Report;
GO
