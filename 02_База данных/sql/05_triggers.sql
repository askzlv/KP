/*
    Проект: «Аренда музыкальных инструментов»
    Файл:   05_triggers.sql
    Назначение: триггеры аудита, валидации, пересчёта сумм
                и поддержания целостности статусов.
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
   АУДИТ КЛИЕНТОВ
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_Clients_Audit
ON dbo.Clients
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Action NVARCHAR(20);

    IF EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
        SET @Action = N'UPDATE';
    ELSE IF EXISTS (SELECT 1 FROM inserted)
        SET @Action = N'INSERT';
    ELSE
        SET @Action = N'DELETE';

    INSERT INTO dbo.AuditLog
        (ActionType, TableName, RecordID, OldValue, NewValue)
    SELECT
        @Action,
        N'Clients',
        CAST(COALESCE(i.ClientID, d.ClientID) AS NVARCHAR(50)),
        (
            SELECT d2.LastName, d2.FirstName, d2.MiddleName, d2.Phone,
                   d2.Email, d2.PassportSeries, d2.PassportNumber,
                   d2.Address, d2.IsDeleted
            FROM deleted AS d2
            WHERE d2.ClientID = COALESCE(i.ClientID, d.ClientID)
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ),
        (
            SELECT i2.LastName, i2.FirstName, i2.MiddleName, i2.Phone,
                   i2.Email, i2.PassportSeries, i2.PassportNumber,
                   i2.Address, i2.IsDeleted
            FROM inserted AS i2
            WHERE i2.ClientID = COALESCE(i.ClientID, d.ClientID)
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        )
    FROM inserted AS i
        FULL OUTER JOIN deleted AS d ON d.ClientID = i.ClientID;
END;
GO

/* ============================================================
   МЯГКОЕ УДАЛЕНИЕ КЛИЕНТА
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_Clients_SoftDelete
ON dbo.Clients
INSTEAD OF DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT 1
        FROM deleted AS d
        WHERE dbo.fn_ClientActiveRentalsCount(d.ClientID) > 0
    )
        THROW 51020, N'Нельзя удалить клиента, у которого есть активные аренды.', 1;

    UPDATE c
    SET IsDeleted = 1
    FROM dbo.Clients AS c
        INNER JOIN deleted AS d ON d.ClientID = c.ClientID;
END;
GO

/* ============================================================
   АУДИТ ИНСТРУМЕНТОВ
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_Instruments_Audit
ON dbo.Instruments
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Action NVARCHAR(20);

    IF EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
        SET @Action = N'UPDATE';
    ELSE IF EXISTS (SELECT 1 FROM inserted)
        SET @Action = N'INSERT';
    ELSE
        SET @Action = N'DELETE';

    INSERT INTO dbo.AuditLog
        (ActionType, TableName, RecordID, OldValue, NewValue)
    SELECT
        @Action,
        N'Instruments',
        CAST(COALESCE(i.InstrumentID, d.InstrumentID) AS NVARCHAR(50)),
        (
            SELECT d2.InventoryNumber, d2.ModelName, d2.PurchasePrice,
                   d2.RentalPricePerDay, d2.DepositAmount,
                   d2.ConditionStatus, d2.Status
            FROM deleted AS d2
            WHERE d2.InstrumentID = COALESCE(i.InstrumentID, d.InstrumentID)
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ),
        (
            SELECT i2.InventoryNumber, i2.ModelName, i2.PurchasePrice,
                   i2.RentalPricePerDay, i2.DepositAmount,
                   i2.ConditionStatus, i2.Status
            FROM inserted AS i2
            WHERE i2.InstrumentID = COALESCE(i.InstrumentID, d.InstrumentID)
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        )
    FROM inserted AS i
        FULL OUTER JOIN deleted AS d ON d.InstrumentID = i.InstrumentID;
END;
GO

/* ============================================================
   ВАЛИДАЦИЯ ОКЛАДА
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_Employees_ValidateSalary
ON dbo.Employees
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
            INNER JOIN dbo.Positions AS p ON p.PositionID = i.PositionID
        WHERE i.Salary < p.BaseSalary
    )
        THROW 51019, N'Оклад сотрудника не может быть ниже базового оклада должности.', 1;
END;
GO

/* ============================================================
   ПРОВЕРКА ДОСТУПНОСТИ ИНСТРУМЕНТА ПРИ ДОБАВЛЕНИИ В АРЕНДУ
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_RentalItems_CheckAvailability
ON dbo.RentalItems
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
            INNER JOIN dbo.Instruments AS ins ON ins.InstrumentID = i.InstrumentID
        WHERE ins.Status IN (N'На обслуживании', N'Списан')
    )
        THROW 51012, N'Инструмент находится на обслуживании или списан.', 1;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
            INNER JOIN dbo.Rentals AS nr ON nr.RentalID = i.RentalID
            INNER JOIN dbo.RentalItems AS ri
                ON ri.InstrumentID = i.InstrumentID
               AND ri.RentalID <> i.RentalID
            INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
        WHERE nr.Status IN (N'Активна', N'Просрочена')
          AND r.Status IN (N'Активна', N'Просрочена')
          AND nr.RentalDate < DATEADD(DAY, 1, r.PlannedReturnDate)
          AND r.RentalDate < DATEADD(DAY, 1, nr.PlannedReturnDate)
    )
        THROW 51028, N'Инструмент уже забронирован на выбранный период.', 1;
END;
GO

/* ============================================================
   ПЕРЕСЧЁТ СУММЫ ДОГОВОРА ПО ПОЗИЦИЯМ
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_RentalItems_RecalcTotal
ON dbo.RentalItems
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE r
    SET TotalAmount = ISNULL(
        (
            SELECT SUM(ri.LineAmount)
            FROM dbo.RentalItems AS ri
            WHERE ri.RentalID = r.RentalID
        ), 0)
    FROM dbo.Rentals AS r
    WHERE r.RentalID IN
    (
        SELECT RentalID FROM inserted
        UNION
        SELECT RentalID FROM deleted
    );
END;
GO

/* ============================================================
   ПОДДЕРЖАНИЕ СТАТУСА ИНСТРУМЕНТА ПРИ ИЗМЕНЕНИИ ПОЗИЦИЙ
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_RentalItems_UpdateInstrumentStatus
ON dbo.RentalItems
AFTER INSERT, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE i
    SET Status = N'Арендован'
    FROM dbo.Instruments AS i
        INNER JOIN inserted AS ins ON ins.InstrumentID = i.InstrumentID
    WHERE i.Status = N'Доступен';

    UPDATE i
    SET Status = N'Доступен'
    FROM dbo.Instruments AS i
        INNER JOIN deleted AS del ON del.InstrumentID = i.InstrumentID
    WHERE i.Status = N'Арендован'
      AND NOT EXISTS
      (
          SELECT 1
          FROM dbo.RentalItems AS ri
              INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
          WHERE ri.InstrumentID = i.InstrumentID
            AND r.Status IN (N'Активна', N'Просрочена')
      );
END;
GO

/* ============================================================
   ВАЛИДАЦИЯ ДАТ ДОГОВОРА
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_Rentals_ValidateDates
ON dbo.Rentals
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT 1
        FROM inserted
        WHERE PlannedReturnDate < CAST(RentalDate AS DATE)
           OR (ActualReturnDate IS NOT NULL AND ActualReturnDate < CAST(RentalDate AS DATE))
    )
        THROW 51023, N'Даты договора аренды некорректны.', 1;
END;
GO

/* ============================================================
   АУДИТ ИЗМЕНЕНИЯ СТАТУСА ДОГОВОРА
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_Rentals_Audit
ON dbo.Rentals
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Action NVARCHAR(20);

    IF EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF NOT UPDATE(Status)
            RETURN;
        SET @Action = N'UPDATE';
    END
    ELSE IF EXISTS (SELECT 1 FROM inserted)
        SET @Action = N'INSERT';
    ELSE
        SET @Action = N'DELETE';

    INSERT INTO dbo.AuditLog
        (ActionType, TableName, RecordID, OldValue, NewValue)
    SELECT
        @Action,
        N'Rentals',
        CAST(COALESCE(i.RentalID, d.RentalID) AS NVARCHAR(50)),
        (
            SELECT d2.RentalNumber, d2.ClientID, d2.EmployeeID,
                   d2.TotalAmount, d2.PenaltyAmount, d2.Status
            FROM deleted AS d2
            WHERE d2.RentalID = COALESCE(i.RentalID, d.RentalID)
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ),
        (
            SELECT i2.RentalNumber, i2.ClientID, i2.EmployeeID,
                   i2.TotalAmount, i2.PenaltyAmount, i2.Status
            FROM inserted AS i2
            WHERE i2.RentalID = COALESCE(i.RentalID, d.RentalID)
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        )
    FROM inserted AS i
        FULL OUTER JOIN deleted AS d ON d.RentalID = i.RentalID;
END;
GO

/* ============================================================
   АУДИТ ПЛАТЕЖЕЙ
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_Payments_Audit
ON dbo.Payments
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Action NVARCHAR(20);

    IF EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
        SET @Action = N'UPDATE';
    ELSE IF EXISTS (SELECT 1 FROM inserted)
        SET @Action = N'INSERT';
    ELSE
        SET @Action = N'DELETE';

    INSERT INTO dbo.AuditLog
        (ActionType, TableName, RecordID, OldValue, NewValue)
    SELECT
        @Action,
        N'Payments',
        CAST(COALESCE(i.PaymentID, d.PaymentID) AS NVARCHAR(50)),
        (
            SELECT d2.RentalID, d2.Amount, d2.PaymentMethod, d2.PaymentType, d2.Comment
            FROM deleted AS d2
            WHERE d2.PaymentID = COALESCE(i.PaymentID, d.PaymentID)
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ),
        (
            SELECT i2.RentalID, i2.Amount, i2.PaymentMethod, i2.PaymentType, i2.Comment
            FROM inserted AS i2
            WHERE i2.PaymentID = COALESCE(i.PaymentID, d.PaymentID)
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        )
    FROM inserted AS i
        FULL OUTER JOIN deleted AS d ON d.PaymentID = i.PaymentID;
END;
GO

/* ============================================================
   ПРОВЕРКА ПЛАТЕЖЕЙ
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_Payments_Validate
ON dbo.Payments
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
            INNER JOIN dbo.Rentals AS r ON r.RentalID = i.RentalID
        WHERE i.PaymentType IN (N'Аренда', N'Доплата', N'Штраф')
          AND dbo.fn_RentalPaidAmount(r.RentalID) > r.TotalAmount + r.PenaltyAmount
    )
        THROW 51016, N'Сумма платежей превышает сумму договора аренды.', 1;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
        WHERE i.PaymentType = N'Возврат залога'
          AND dbo.fn_RentalDepositBalance(i.RentalID) < 0
    )
        THROW 51054, N'Возврат залога превышает остаток залога.', 1;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
        WHERE i.PaymentMethod = N'Зачёт залога'
          AND i.PaymentType <> N'Штраф'
    )
        THROW 51017, N'Зачёт залога допускается только для штрафа.', 1;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
        WHERE i.PaymentMethod = N'Зачёт залога'
          AND dbo.fn_RentalDepositBalance(i.RentalID) < 0
    )
        THROW 51054, N'Сумма зачёта превышает остаток залога.', 1;
END;
GO

/* ============================================================
   ПЕРЕСЧЁТ СУММЫ ПОСТАВКИ
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_SupplyItems_RecalcTotal
ON dbo.SupplyItems
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE s
    SET TotalAmount = ISNULL(
        (
            SELECT SUM(si.PurchasePrice)
            FROM dbo.SupplyItems AS si
            WHERE si.SupplyID = s.SupplyID
        ), 0)
    FROM dbo.Supplies AS s
    WHERE s.SupplyID IN
    (
        SELECT SupplyID FROM inserted
        UNION
        SELECT SupplyID FROM deleted
    );
END;
GO

/* ============================================================
   СТАТУС ИНСТРУМЕНТА ПРИ ОБСЛУЖИВАНИИ
   ============================================================ */
CREATE OR ALTER TRIGGER dbo.trg_Maintenance_UpdateInstrumentStatus
ON dbo.Maintenance
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE i
    SET Status = N'На обслуживании'
    FROM dbo.Instruments AS i
        INNER JOIN inserted AS ins ON ins.InstrumentID = i.InstrumentID
    WHERE ins.Status = N'В работе'
      AND dbo.fn_InstrumentActiveRentalCount(i.InstrumentID) = 0
      AND i.Status <> N'Списан';

    UPDATE i
    SET Status = N'Доступен'
    FROM dbo.Instruments AS i
        INNER JOIN inserted AS ins ON ins.InstrumentID = i.InstrumentID
    WHERE ins.Status IN (N'Завершён', N'Отменён')
      AND dbo.fn_InstrumentActiveRentalCount(i.InstrumentID) = 0
      AND i.Status <> N'Списан';
END;
GO

PRINT N'Триггеры созданы.';
GO
