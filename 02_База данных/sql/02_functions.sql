/*
    Проект: «Аренда музыкальных инструментов»
    Файл:   02_functions.sql
    Назначение: скалярные и табличные функции.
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
   ФИО клиента
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_ClientFullName (@ClientID INT)
RETURNS NVARCHAR(160)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @Result NVARCHAR(160);

    SELECT @Result = LTRIM(RTRIM(
               LastName + N' ' + FirstName + N' ' + ISNULL(MiddleName, N'')
           ))
    FROM dbo.Clients
    WHERE ClientID = @ClientID;

    RETURN ISNULL(@Result, N'');
END;
GO

/* ------------------------------------------------------------
   ФИО сотрудника
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_EmployeeFullName (@EmployeeID INT)
RETURNS NVARCHAR(160)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @Result NVARCHAR(160);

    SELECT @Result = LTRIM(RTRIM(
               LastName + N' ' + FirstName + N' ' + ISNULL(MiddleName, N'')
           ))
    FROM dbo.Employees
    WHERE EmployeeID = @EmployeeID;

    RETURN ISNULL(@Result, N'');
END;
GO

/* ------------------------------------------------------------
   Полное название инструмента: производитель, модель, инвентарный номер
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_InstrumentFullName (@InstrumentID INT)
RETURNS NVARCHAR(220)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @Result NVARCHAR(220);

    SELECT @Result = LTRIM(RTRIM(
               m.ManufacturerName + N' ' + i.ModelName + N' (' + i.InventoryNumber + N')'
           ))
    FROM dbo.Instruments AS i
        INNER JOIN dbo.Manufacturers AS m ON m.ManufacturerID = i.ManufacturerID
    WHERE i.InstrumentID = @InstrumentID;

    RETURN ISNULL(@Result, N'');
END;
GO

/* ------------------------------------------------------------
   Оплачено по договору аренды (без залога и его возврата)
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_RentalPaidAmount (@RentalID INT)
RETURNS DECIMAL(12,2)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @Result DECIMAL(12,2);

    SELECT @Result = ISNULL(SUM(Amount), 0)
    FROM dbo.Payments
    WHERE RentalID = @RentalID
      AND PaymentType IN (N'Аренда', N'Доплата', N'Штраф');

    RETURN ISNULL(@Result, 0);
END;
GO

/* ------------------------------------------------------------
   Задолженность по договору аренды
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_RentalDebt (@RentalID INT)
RETURNS DECIMAL(12,2)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @Total DECIMAL(12,2);
    DECLARE @Paid DECIMAL(12,2);
    DECLARE @Result DECIMAL(12,2);

    SELECT @Total = CASE
                        WHEN Status = N'Отменена' THEN 0
                        ELSE ISNULL(TotalAmount, 0) + ISNULL(PenaltyAmount, 0)
                    END
    FROM dbo.Rentals
    WHERE RentalID = @RentalID;

    SELECT @Paid = ISNULL(SUM(Amount), 0)
    FROM dbo.Payments
    WHERE RentalID = @RentalID
      AND PaymentType IN (N'Аренда', N'Доплата', N'Штраф');

    SET @Result = ISNULL(@Total, 0) - ISNULL(@Paid, 0);
    RETURN CASE WHEN @Result > 0 THEN @Result ELSE 0 END;
END;
GO

/* ------------------------------------------------------------
   Остаток залога по договору аренды
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_RentalDepositBalance (@RentalID INT)
RETURNS DECIMAL(12,2)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @Result DECIMAL(12,2);

    SELECT @Result = ISNULL(SUM(
               CASE
                   WHEN PaymentType = N'Залог' THEN Amount
                   WHEN PaymentType = N'Возврат залога' THEN -Amount
                   WHEN PaymentMethod = N'Зачёт залога' THEN -Amount
                   ELSE 0
               END
           ), 0)
    FROM dbo.Payments
    WHERE RentalID = @RentalID;

    RETURN ISNULL(@Result, 0);
END;
GO

/* ------------------------------------------------------------
   Количество доступных инструментов
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_AvailableInstrumentsCount (@CategoryID INT = NULL)
RETURNS INT
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @Result INT;

    SELECT @Result = COUNT(*)
    FROM dbo.Instruments
    WHERE Status = N'Доступен'
      AND (@CategoryID IS NULL OR CategoryID = @CategoryID);

    RETURN ISNULL(@Result, 0);
END;
GO

/* ------------------------------------------------------------
   Количество аренд инструмента (без отменённых)
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_InstrumentRentalCount (@InstrumentID INT)
RETURNS INT
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @Result INT;

    SELECT @Result = COUNT(*)
    FROM dbo.RentalItems AS ri
        INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
    WHERE ri.InstrumentID = @InstrumentID
      AND r.Status <> N'Отменена';

    RETURN ISNULL(@Result, 0);
END;
GO

/* ------------------------------------------------------------
   Количество активных аренд клиента
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_ClientActiveRentalsCount (@ClientID INT)
RETURNS INT
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @Result INT;

    SELECT @Result = COUNT(*)
    FROM dbo.Rentals
    WHERE ClientID = @ClientID
      AND Status IN (N'Активна', N'Просрочена');

    RETURN ISNULL(@Result, 0);
END;
GO

/* ------------------------------------------------------------
   Количество активных аренд инструмента
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_InstrumentActiveRentalCount (@InstrumentID INT)
RETURNS INT
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @Result INT;

    SELECT @Result = COUNT(*)
    FROM dbo.RentalItems AS ri
        INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
    WHERE ri.InstrumentID = @InstrumentID
      AND r.Status IN (N'Активна', N'Просрочена');

    RETURN ISNULL(@Result, 0);
END;
GO

/* ------------------------------------------------------------
   Пеня за просрочку возврата (1% от дневной ставки за каждый день)
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_CalculateLateFee
(
    @RentalID   INT,
    @ReturnDate DATE
)
RETURNS DECIMAL(10,2)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @Result DECIMAL(10,2);

    IF @ReturnDate IS NULL
        RETURN 0;

    SELECT @Result = ISNULL(SUM(
               ri.DailyRate * DATEDIFF(DAY, r.PlannedReturnDate, @ReturnDate) * 0.01
           ), 0)
    FROM dbo.Rentals AS r
        INNER JOIN dbo.RentalItems AS ri ON ri.RentalID = r.RentalID
    WHERE r.RentalID = @RentalID
      AND @ReturnDate > r.PlannedReturnDate;

    RETURN ISNULL(@Result, 0);
END;
GO

/* ------------------------------------------------------------
   Инструменты выбранной категории (табличная функция)
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_InstrumentsByCategory (@CategoryID INT)
RETURNS TABLE
WITH SCHEMABINDING
AS
RETURN
(
    SELECT
        i.InstrumentID,
        i.InventoryNumber,
        i.ModelName,
        m.ManufacturerName,
        c.CategoryName,
        i.RentalPricePerDay,
        i.DepositAmount,
        i.Status
    FROM dbo.Instruments AS i
        INNER JOIN dbo.Manufacturers AS m ON m.ManufacturerID = i.ManufacturerID
        INNER JOIN dbo.InstrumentCategories AS c ON c.CategoryID = i.CategoryID
    WHERE i.CategoryID = @CategoryID
);
GO

PRINT N'Функции созданы.';
GO
