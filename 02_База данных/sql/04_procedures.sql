/*
    Проект: «Аренда музыкальных инструментов»
    Файл:   04_procedures.sql
    Назначение: хранимые процедуры CRUD, оформления аренды,
                платежей, возвратов, обслуживания и отчётности.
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
   Табличный тип для передачи позиций аренды
   ------------------------------------------------------------ */
IF TYPE_ID(N'dbo.RentalItemInput') IS NULL
    EXEC(N'
        CREATE TYPE dbo.RentalItemInput AS TABLE
        (
            InstrumentID INT NOT NULL PRIMARY KEY,
            RentalDays   INT NOT NULL CHECK (RentalDays > 0)
        );
    ');
GO

/* ============================================================
   КЛИЕНТЫ
   ============================================================ */

CREATE OR ALTER PROCEDURE dbo.sp_Clients_Insert
    @LastName       NVARCHAR(50),
    @FirstName      NVARCHAR(50),
    @MiddleName     NVARCHAR(50)  = NULL,
    @BirthDate      DATE          = NULL,
    @Phone          NVARCHAR(20),
    @Email          NVARCHAR(100) = NULL,
    @PassportSeries CHAR(4)       = NULL,
    @PassportNumber CHAR(6)       = NULL,
    @Address        NVARCHAR(200) = NULL,
    @ClientID       INT           OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF LTRIM(RTRIM(@LastName)) = N'' OR LTRIM(RTRIM(@FirstName)) = N''
        THROW 51001, N'Фамилия и имя клиента обязательны.', 1;

    IF @Phone NOT LIKE N'+%' OR LEN(@Phone) < 10
        THROW 51002, N'Телефон должен начинаться с + и содержать не менее 10 цифр.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Clients WHERE Phone = @Phone AND IsDeleted = 0)
        THROW 51004, N'Клиент с таким телефоном уже существует.', 1;

    IF @Email IS NOT NULL
       AND EXISTS (SELECT 1 FROM dbo.Clients WHERE Email = @Email AND IsDeleted = 0)
        THROW 51005, N'Клиент с таким e-mail уже существует.', 1;

    IF @PassportSeries IS NOT NULL AND @PassportNumber IS NOT NULL
       AND EXISTS
       (
           SELECT 1
           FROM dbo.Clients
           WHERE PassportSeries = @PassportSeries
             AND PassportNumber = @PassportNumber
             AND IsDeleted = 0
       )
        THROW 51003, N'Клиент с таким паспортом уже существует.', 1;

    INSERT INTO dbo.Clients
        (LastName, FirstName, MiddleName, BirthDate, Phone, Email,
         PassportSeries, PassportNumber, Address, RegistrationDate, IsDeleted)
    VALUES
        (@LastName, @FirstName, @MiddleName, @BirthDate, @Phone, @Email,
         @PassportSeries, @PassportNumber, @Address, CAST(GETDATE() AS DATE), 0);

    SET @ClientID = SCOPE_IDENTITY();
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Clients_Update
    @ClientID       INT,
    @LastName       NVARCHAR(50),
    @FirstName      NVARCHAR(50),
    @MiddleName     NVARCHAR(50)  = NULL,
    @BirthDate      DATE          = NULL,
    @Phone          NVARCHAR(20),
    @Email          NVARCHAR(100) = NULL,
    @PassportSeries CHAR(4)       = NULL,
    @PassportNumber CHAR(6)       = NULL,
    @Address        NVARCHAR(200) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Clients WHERE ClientID = @ClientID AND IsDeleted = 0)
        THROW 51001, N'Клиент не найден или удалён.', 1;

    IF LTRIM(RTRIM(@LastName)) = N'' OR LTRIM(RTRIM(@FirstName)) = N''
        THROW 51001, N'Фамилия и имя клиента обязательны.', 1;

    IF @Phone NOT LIKE N'+%' OR LEN(@Phone) < 10
        THROW 51002, N'Телефон должен начинаться с + и содержать не менее 10 цифр.', 1;

    IF EXISTS
    (
        SELECT 1 FROM dbo.Clients
        WHERE Phone = @Phone AND ClientID <> @ClientID AND IsDeleted = 0
    )
        THROW 51004, N'Клиент с таким телефоном уже существует.', 1;

    IF @Email IS NOT NULL
       AND EXISTS
       (
           SELECT 1 FROM dbo.Clients
           WHERE Email = @Email AND ClientID <> @ClientID AND IsDeleted = 0
       )
        THROW 51005, N'Клиент с таким e-mail уже существует.', 1;

    IF @PassportSeries IS NOT NULL AND @PassportNumber IS NOT NULL
       AND EXISTS
       (
           SELECT 1 FROM dbo.Clients
           WHERE PassportSeries = @PassportSeries
             AND PassportNumber = @PassportNumber
             AND ClientID <> @ClientID
             AND IsDeleted = 0
       )
        THROW 51003, N'Клиент с таким паспортом уже существует.', 1;

    UPDATE dbo.Clients
    SET LastName = @LastName,
        FirstName = @FirstName,
        MiddleName = @MiddleName,
        BirthDate = @BirthDate,
        Phone = @Phone,
        Email = @Email,
        PassportSeries = @PassportSeries,
        PassportNumber = @PassportNumber,
        Address = @Address
    WHERE ClientID = @ClientID;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Clients_Delete
    @ClientID INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Clients WHERE ClientID = @ClientID AND IsDeleted = 0)
        THROW 51001, N'Клиент не найден или уже удалён.', 1;

    IF dbo.fn_ClientActiveRentalsCount(@ClientID) > 0
        THROW 51020, N'Нельзя удалить клиента, у которого есть активные аренды.', 1;

    UPDATE dbo.Clients SET IsDeleted = 1 WHERE ClientID = @ClientID;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Clients_Search
    @SearchText     NVARCHAR(100) = NULL,
    @IncludeDeleted BIT           = 0
AS
BEGIN
    SET NOCOUNT ON;

    SET @SearchText = NULLIF(LTRIM(RTRIM(@SearchText)), N'');

    SELECT
        c.ClientID,
        dbo.fn_ClientFullName(c.ClientID) AS ClientName,
        c.Phone,
        c.Email,
        c.PassportSeries,
        c.PassportNumber,
        c.RegistrationDate,
        c.IsDeleted,
        dbo.fn_ClientActiveRentalsCount(c.ClientID) AS ActiveRentals
    FROM dbo.Clients AS c
    WHERE (@IncludeDeleted = 1 OR c.IsDeleted = 0)
      AND
      (
          @SearchText IS NULL
          OR c.LastName LIKE N'%' + @SearchText + N'%'
          OR c.FirstName LIKE N'%' + @SearchText + N'%'
          OR c.Phone LIKE N'%' + @SearchText + N'%'
          OR c.Email LIKE N'%' + @SearchText + N'%'
      )
    ORDER BY c.LastName, c.FirstName;
END;
GO

/* ============================================================
   ИНСТРУМЕНТЫ
   ============================================================ */

CREATE OR ALTER PROCEDURE dbo.sp_Instruments_Insert
    @InventoryNumber   NVARCHAR(20),
    @CategoryID        INT,
    @ManufacturerID    INT,
    @ModelName         NVARCHAR(100),
    @SerialNumber      NVARCHAR(50)  = NULL,
    @PurchaseDate      DATE,
    @PurchasePrice     DECIMAL(12,2),
    @RentalPricePerDay DECIMAL(10,2),
    @DepositAmount     DECIMAL(10,2) = 0,
    @ConditionStatus   NVARCHAR(30)  = N'Отличное',
    @Description       NVARCHAR(500) = NULL,
    @InstrumentID      INT           OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF LTRIM(RTRIM(@InventoryNumber)) = N''
        THROW 51010, N'Инвентарный номер обязателен.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Instruments WHERE InventoryNumber = @InventoryNumber)
        THROW 51051, N'Инструмент с таким инвентарным номером уже существует.', 1;

    IF @SerialNumber IS NOT NULL
       AND EXISTS (SELECT 1 FROM dbo.Instruments WHERE SerialNumber = @SerialNumber)
        THROW 51050, N'Инструмент с таким серийным номером уже существует.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.InstrumentCategories WHERE CategoryID = @CategoryID)
        THROW 51011, N'Категория инструмента не найдена.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Manufacturers WHERE ManufacturerID = @ManufacturerID)
        THROW 51011, N'Производитель не найден.', 1;

    IF @PurchasePrice <= 0 OR @RentalPricePerDay <= 0 OR @DepositAmount < 0
        THROW 51036, N'Стоимость, ставка аренды и залог должны быть неотрицательными.', 1;

    IF @ConditionStatus NOT IN
       (N'Отличное', N'Хорошее', N'Удовлетворительное', N'Требует ремонта')
        THROW 51038, N'Недопустимое состояние инструмента.', 1;

    INSERT INTO dbo.Instruments
        (InventoryNumber, CategoryID, ManufacturerID, ModelName, SerialNumber,
         PurchaseDate, PurchasePrice, RentalPricePerDay, DepositAmount,
         ConditionStatus, Status, Description)
    VALUES
        (@InventoryNumber, @CategoryID, @ManufacturerID, @ModelName, @SerialNumber,
         @PurchaseDate, @PurchasePrice, @RentalPricePerDay, @DepositAmount,
         @ConditionStatus, N'Доступен', @Description);

    SET @InstrumentID = SCOPE_IDENTITY();
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Instruments_Update
    @InstrumentID      INT,
    @InventoryNumber   NVARCHAR(20),
    @CategoryID        INT,
    @ManufacturerID    INT,
    @ModelName         NVARCHAR(100),
    @SerialNumber      NVARCHAR(50)  = NULL,
    @PurchaseDate      DATE,
    @PurchasePrice     DECIMAL(12,2),
    @RentalPricePerDay DECIMAL(10,2),
    @DepositAmount     DECIMAL(10,2) = 0,
    @ConditionStatus   NVARCHAR(30)  = N'Отличное',
    @Description       NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Instruments WHERE InstrumentID = @InstrumentID)
        THROW 51011, N'Инструмент не найден.', 1;

    IF EXISTS
    (
        SELECT 1 FROM dbo.Instruments
        WHERE InventoryNumber = @InventoryNumber AND InstrumentID <> @InstrumentID
    )
        THROW 51051, N'Инструмент с таким инвентарным номером уже существует.', 1;

    IF @SerialNumber IS NOT NULL
       AND EXISTS
       (
           SELECT 1 FROM dbo.Instruments
           WHERE SerialNumber = @SerialNumber AND InstrumentID <> @InstrumentID
       )
        THROW 51050, N'Инструмент с таким серийным номером уже существует.', 1;

    IF @PurchasePrice <= 0 OR @RentalPricePerDay <= 0 OR @DepositAmount < 0
        THROW 51036, N'Стоимость, ставка аренды и залог должны быть неотрицательными.', 1;

    UPDATE dbo.Instruments
    SET InventoryNumber = @InventoryNumber,
        CategoryID = @CategoryID,
        ManufacturerID = @ManufacturerID,
        ModelName = @ModelName,
        SerialNumber = @SerialNumber,
        PurchaseDate = @PurchaseDate,
        PurchasePrice = @PurchasePrice,
        RentalPricePerDay = @RentalPricePerDay,
        DepositAmount = @DepositAmount,
        ConditionStatus = @ConditionStatus,
        Description = @Description
    WHERE InstrumentID = @InstrumentID;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Instruments_SetStatus
    @InstrumentID INT,
    @Status       NVARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Instruments WHERE InstrumentID = @InstrumentID)
        THROW 51011, N'Инструмент не найден.', 1;

    IF @Status NOT IN (N'Доступен', N'На обслуживании', N'Списан')
        THROW 51038, N'Недопустимый статус инструмента. Статус «Арендован» устанавливается автоматически.', 1;

    IF @Status = N'Списан' AND dbo.fn_InstrumentActiveRentalCount(@InstrumentID) > 0
        THROW 51013, N'Нельзя списать инструмент, который находится в аренде.', 1;

    UPDATE dbo.Instruments SET Status = @Status WHERE InstrumentID = @InstrumentID;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Instruments_Search
    @CategoryID     INT           = NULL,
    @ManufacturerID INT           = NULL,
    @Status         NVARCHAR(20)  = NULL,
    @MinPrice       DECIMAL(10,2) = NULL,
    @MaxPrice       DECIMAL(10,2) = NULL,
    @SearchText     NVARCHAR(100) = NULL,
    @SortBy         NVARCHAR(20)  = N'price',
    @SortDirection  NVARCHAR(4)   = N'ASC'
AS
BEGIN
    SET NOCOUNT ON;

    SET @SearchText = NULLIF(LTRIM(RTRIM(@SearchText)), N'');
    SET @SortBy = LOWER(ISNULL(@SortBy, N'price'));
    SET @SortDirection = UPPER(ISNULL(@SortDirection, N'ASC'));

    IF @SortBy NOT IN (N'price', N'inventory', N'model', N'category')
        SET @SortBy = N'price';

    IF @SortDirection NOT IN (N'ASC', N'DESC')
        SET @SortDirection = N'ASC';

    DECLARE @OrderColumn NVARCHAR(50) =
        CASE @SortBy
            WHEN N'inventory' THEN N'i.InventoryNumber'
            WHEN N'model'     THEN N'i.ModelName'
            WHEN N'category'  THEN N'c.CategoryName'
            ELSE N'i.RentalPricePerDay'
        END;

    DECLARE @Sql NVARCHAR(MAX) = N'
        SELECT
            i.InstrumentID,
            i.InventoryNumber,
            dbo.fn_InstrumentFullName(i.InstrumentID) AS InstrumentName,
            c.CategoryName,
            m.ManufacturerName,
            i.ModelName,
            i.RentalPricePerDay,
            i.DepositAmount,
            i.ConditionStatus,
            i.Status
        FROM dbo.Instruments AS i
            INNER JOIN dbo.InstrumentCategories AS c ON c.CategoryID = i.CategoryID
            INNER JOIN dbo.Manufacturers AS m ON m.ManufacturerID = i.ManufacturerID
        WHERE 1 = 1';

    IF @CategoryID IS NOT NULL
        SET @Sql += N' AND i.CategoryID = @CategoryID';
    IF @ManufacturerID IS NOT NULL
        SET @Sql += N' AND i.ManufacturerID = @ManufacturerID';
    IF @Status IS NOT NULL
        SET @Sql += N' AND i.Status = @Status';
    IF @MinPrice IS NOT NULL
        SET @Sql += N' AND i.RentalPricePerDay >= @MinPrice';
    IF @MaxPrice IS NOT NULL
        SET @Sql += N' AND i.RentalPricePerDay <= @MaxPrice';
    IF @SearchText IS NOT NULL
        SET @Sql += N' AND (i.InventoryNumber LIKE N''%'' + @SearchText + N''%''
                        OR i.ModelName LIKE N''%'' + @SearchText + N''%''
                        OR i.SerialNumber LIKE N''%'' + @SearchText + N''%''
                        OR m.ManufacturerName LIKE N''%'' + @SearchText + N''%'')';

    SET @Sql += N' ORDER BY ' + @OrderColumn + N' ' + @SortDirection;

    EXEC sys.sp_executesql
        @Sql,
        N'@CategoryID INT, @ManufacturerID INT, @Status NVARCHAR(20),
          @MinPrice DECIMAL(10,2), @MaxPrice DECIMAL(10,2), @SearchText NVARCHAR(100)',
        @CategoryID = @CategoryID,
        @ManufacturerID = @ManufacturerID,
        @Status = @Status,
        @MinPrice = @MinPrice,
        @MaxPrice = @MaxPrice,
        @SearchText = @SearchText;
END;
GO

/* ============================================================
   СОТРУДНИКИ
   ============================================================ */

CREATE OR ALTER PROCEDURE dbo.sp_Employees_Insert
    @LastName    NVARCHAR(50),
    @FirstName   NVARCHAR(50),
    @MiddleName  NVARCHAR(50)  = NULL,
    @PositionID  INT,
    @Phone       NVARCHAR(20),
    @Email       NVARCHAR(100) = NULL,
    @BirthDate   DATE          = NULL,
    @HireDate    DATE,
    @Salary      DECIMAL(12,2),
    @EmployeeID  INT           OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF LTRIM(RTRIM(@LastName)) = N'' OR LTRIM(RTRIM(@FirstName)) = N''
        THROW 51034, N'Фамилия и имя сотрудника обязательны.', 1;

    DECLARE @BaseSalary DECIMAL(12,2);
    SELECT @BaseSalary = BaseSalary FROM dbo.Positions WHERE PositionID = @PositionID;

    IF @BaseSalary IS NULL
        THROW 51034, N'Должность не найдена.', 1;

    IF @Salary < @BaseSalary
        THROW 51019, N'Оклад не может быть ниже базового оклада должности.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Employees WHERE Phone = @Phone)
        THROW 51004, N'Сотрудник с таким телефоном уже существует.', 1;

    IF @Email IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.Employees WHERE Email = @Email)
        THROW 51005, N'Сотрудник с таким e-mail уже существует.', 1;

    INSERT INTO dbo.Employees
        (LastName, FirstName, MiddleName, PositionID, Phone, Email,
         BirthDate, HireDate, Salary, Status)
    VALUES
        (@LastName, @FirstName, @MiddleName, @PositionID, @Phone, @Email,
         @BirthDate, @HireDate, @Salary, N'Работает');

    SET @EmployeeID = SCOPE_IDENTITY();
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Employees_UpdateSalary
    @EmployeeID INT,
    @NewSalary  DECIMAL(12,2)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @BaseSalary DECIMAL(12,2);

    SELECT @BaseSalary = p.BaseSalary
    FROM dbo.Employees AS e
        INNER JOIN dbo.Positions AS p ON p.PositionID = e.PositionID
    WHERE e.EmployeeID = @EmployeeID;

    IF @BaseSalary IS NULL
        THROW 51034, N'Сотрудник не найден.', 1;

    IF @NewSalary < @BaseSalary
        THROW 51019, N'Оклад не может быть ниже базового оклада должности.', 1;

    UPDATE dbo.Employees SET Salary = @NewSalary WHERE EmployeeID = @EmployeeID;
END;
GO

/* ============================================================
   АРЕНДА: ОФОРМЛЕНИЕ, ПЛАТЕЖИ, ВОЗВРАТ, ОТМЕНА
   ============================================================ */

CREATE OR ALTER PROCEDURE dbo.sp_Rentals_Create
    @ClientID          INT,
    @EmployeeID        INT,
    @RentalDate        DATETIME2(0) = NULL,
    @PlannedReturnDate DATE,
    @DepositAmount     DECIMAL(10,2) = NULL,
    @Comment           NVARCHAR(300) = NULL,
    @Items             dbo.RentalItemInput READONLY,
    @RentalID          INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @RentalDate IS NULL
        SET @RentalDate = SYSDATETIME();

    IF @PlannedReturnDate IS NULL OR @PlannedReturnDate < CAST(@RentalDate AS DATE)
        THROW 51023, N'Планируемая дата возврата не может быть раньше даты аренды.', 1;

    IF NOT EXISTS
       (SELECT 1 FROM dbo.Clients WHERE ClientID = @ClientID AND IsDeleted = 0)
        THROW 51001, N'Клиент не найден или удалён.', 1;

    IF NOT EXISTS
       (SELECT 1 FROM dbo.Employees WHERE EmployeeID = @EmployeeID AND Status <> N'Уволен')
        THROW 51034, N'Сотрудник не найден или уволен.', 1;

    IF NOT EXISTS (SELECT 1 FROM @Items)
        THROW 51026, N'Не указаны инструменты для аренды.', 1;

    IF EXISTS
    (
        SELECT 1
        FROM @Items AS it
            LEFT JOIN dbo.Instruments AS i ON i.InstrumentID = it.InstrumentID
        WHERE i.InstrumentID IS NULL
           OR i.Status <> N'Доступен'
    )
        THROW 51012, N'Один или несколько инструментов недоступны для аренды.', 1;

    IF EXISTS
    (
        SELECT 1
        FROM @Items AS it
            INNER JOIN dbo.RentalItems AS ri ON ri.InstrumentID = it.InstrumentID
            INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
        WHERE r.Status IN (N'Активна', N'Просрочена')
          AND @RentalDate < DATEADD(DAY, 1, r.PlannedReturnDate)
          AND r.RentalDate < DATEADD(DAY, 1, @PlannedReturnDate)
    )
        THROW 51028, N'Инструмент уже забронирован на выбранный период.', 1;

    DECLARE @TotalAmount DECIMAL(12,2);
    DECLARE @CalculatedDeposit DECIMAL(10,2);

    SELECT
        @TotalAmount = SUM(i.RentalPricePerDay * it.RentalDays),
        @CalculatedDeposit = SUM(i.DepositAmount)
    FROM @Items AS it
        INNER JOIN dbo.Instruments AS i ON i.InstrumentID = it.InstrumentID;

    IF @DepositAmount IS NULL
        SET @DepositAmount = @CalculatedDeposit;

    IF @DepositAmount < 0
        THROW 51036, N'Сумма залога не может быть отрицательной.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        INSERT INTO dbo.Rentals
            (ClientID, EmployeeID, RentalDate, PlannedReturnDate,
             DepositAmount, PenaltyAmount, TotalAmount, Status, Comment)
        VALUES
            (@ClientID, @EmployeeID, @RentalDate, @PlannedReturnDate,
             @DepositAmount, 0, @TotalAmount, N'Активна', @Comment);

        SET @RentalID = SCOPE_IDENTITY();

        INSERT INTO dbo.RentalItems
            (RentalID, InstrumentID, DailyRate, RentalDays)
        SELECT
            @RentalID, it.InstrumentID, i.RentalPricePerDay, it.RentalDays
        FROM @Items AS it
            INNER JOIN dbo.Instruments AS i ON i.InstrumentID = it.InstrumentID;

        UPDATE i
        SET Status = N'Арендован'
        FROM dbo.Instruments AS i
            INNER JOIN @Items AS it ON it.InstrumentID = i.InstrumentID;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Rentals_AddItem
    @RentalID     INT,
    @InstrumentID INT,
    @RentalDays   INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Status NVARCHAR(20), @PlannedReturnDate DATE, @RentalDate DATETIME2(0);

    SELECT
        @Status = Status,
        @PlannedReturnDate = PlannedReturnDate,
        @RentalDate = RentalDate
    FROM dbo.Rentals
    WHERE RentalID = @RentalID;

    IF @Status IS NULL
        THROW 51014, N'Договор аренды не найден.', 1;

    IF @Status NOT IN (N'Активна', N'Просрочена')
        THROW 51048, N'Нельзя добавить инструмент в возвращённый или отменённый договор.', 1;

    IF @RentalDays <= 0
        THROW 51052, N'Количество дней аренды должно быть больше нуля.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Instruments WHERE InstrumentID = @InstrumentID)
        THROW 51011, N'Инструмент не найден.', 1;

    IF EXISTS
       (SELECT 1 FROM dbo.RentalItems WHERE RentalID = @RentalID AND InstrumentID = @InstrumentID)
        THROW 51027, N'Этот инструмент уже включён в договор.', 1;

    IF EXISTS
       (SELECT 1 FROM dbo.Instruments WHERE InstrumentID = @InstrumentID AND Status <> N'Доступен')
        THROW 51012, N'Инструмент недоступен для аренды.', 1;

    IF EXISTS
    (
        SELECT 1
        FROM dbo.RentalItems AS ri
            INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
        WHERE ri.InstrumentID = @InstrumentID
          AND r.Status IN (N'Активна', N'Просрочена')
          AND @RentalDate < DATEADD(DAY, 1, r.PlannedReturnDate)
          AND r.RentalDate < DATEADD(DAY, 1, @PlannedReturnDate)
    )
        THROW 51028, N'Инструмент уже забронирован на выбранный период.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        INSERT INTO dbo.RentalItems (RentalID, InstrumentID, DailyRate, RentalDays)
        SELECT @RentalID, @InstrumentID, RentalPricePerDay, @RentalDays
        FROM dbo.Instruments
        WHERE InstrumentID = @InstrumentID;

        UPDATE dbo.Instruments
        SET Status = N'Арендован'
        WHERE InstrumentID = @InstrumentID;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Rentals_AddPayment
    @RentalID      INT,
    @Amount        DECIMAL(12,2),
    @PaymentMethod NVARCHAR(20),
    @PaymentType   NVARCHAR(20),
    @Comment       NVARCHAR(300) = NULL,
    @PaymentID     INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Rentals WHERE RentalID = @RentalID)
        THROW 51014, N'Договор аренды не найден.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Rentals WHERE RentalID = @RentalID AND Status = N'Отменена')
        THROW 51053, N'Нельзя добавить платёж по отменённому договору.', 1;

    IF @Amount <= 0
        THROW 51036, N'Сумма платежа должна быть больше нуля.', 1;

    IF @PaymentMethod NOT IN (N'Наличные', N'Карта', N'Перевод', N'Зачёт залога')
        THROW 51017, N'Недопустимый способ оплаты.', 1;

    IF @PaymentType NOT IN (N'Аренда', N'Доплата', N'Залог', N'Возврат залога', N'Штраф')
        THROW 51017, N'Недопустимый тип платежа.', 1;

    IF @PaymentMethod = N'Зачёт залога'
       AND @PaymentType <> N'Штраф'
        THROW 51017, N'Зачёт залога допускается только для штрафа.', 1;

    IF @PaymentMethod = N'Зачёт залога'
       AND @Amount > dbo.fn_RentalDepositBalance(@RentalID)
        THROW 51054, N'Сумма зачёта превышает остаток залога.', 1;

    IF @PaymentType IN (N'Аренда', N'Доплата', N'Штраф')
       AND @Amount > dbo.fn_RentalDebt(@RentalID)
        THROW 51016, N'Сумма платежа превышает остаток задолженности по договору.', 1;

    IF @PaymentType = N'Залог'
       AND dbo.fn_RentalDepositBalance(@RentalID) + @Amount
           > (SELECT DepositAmount FROM dbo.Rentals WHERE RentalID = @RentalID)
        THROW 51054, N'Сумма залога превышает требуемый размер залога.', 1;

    IF @PaymentType = N'Возврат залога'
       AND @Amount > dbo.fn_RentalDepositBalance(@RentalID)
        THROW 51054, N'Сумма возврата залога превышает остаток залога.', 1;

    INSERT INTO dbo.Payments
        (RentalID, PaymentDate, Amount, PaymentMethod, PaymentType, Comment)
    VALUES
        (@RentalID, SYSDATETIME(), @Amount, @PaymentMethod, @PaymentType, @Comment);

    SET @PaymentID = SCOPE_IDENTITY();
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Rentals_Return
    @RentalID       INT,
    @ReturnDate     DATE = NULL,
    @EmployeeID     INT,
    @DamageFee      DECIMAL(10,2) = 0,
    @ReturnCondition NVARCHAR(30) = NULL,
    @RefundMethod   NVARCHAR(20) = N'Перевод',
    @Notes          NVARCHAR(300) = NULL,
    @LateFee        DECIMAL(10,2) OUTPUT,
    @DepositUsed    DECIMAL(10,2) OUTPUT,
    @DepositRefund  DECIMAL(10,2) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @ReturnDate IS NULL
        SET @ReturnDate = CAST(GETDATE() AS DATE);

    DECLARE @Status NVARCHAR(20), @RentalDate DATETIME2(0), @PlannedReturnDate DATE;
    DECLARE @DepositBalance DECIMAL(10,2);
    DECLARE @LateDays INT;

    SELECT
        @Status = Status,
        @RentalDate = RentalDate,
        @PlannedReturnDate = PlannedReturnDate
    FROM dbo.Rentals
    WHERE RentalID = @RentalID;

    IF @Status IS NULL
        THROW 51014, N'Договор аренды не найден.', 1;

    IF @Status NOT IN (N'Активна', N'Просрочена')
        THROW 51032, N'Договор уже возвращён или отменён.', 1;

    IF @ReturnDate < CAST(@RentalDate AS DATE)
        THROW 51031, N'Дата возврата не может быть раньше даты аренды.', 1;

    IF @EmployeeID IS NULL
       OR NOT EXISTS (SELECT 1 FROM dbo.Employees WHERE EmployeeID = @EmployeeID)
        THROW 51034, N'Сотрудник, принимающий возврат, не найден.', 1;

    IF @DamageFee < 0
        THROW 51036, N'Стоимость повреждений не может быть отрицательной.', 1;

    IF @ReturnCondition IS NOT NULL
       AND @ReturnCondition NOT IN
           (N'Отличное', N'Хорошее', N'Удовлетворительное', N'Требует ремонта')
        THROW 51038, N'Недопустимое состояние возвращаемого инструмента.', 1;

    IF @RefundMethod NOT IN (N'Наличные', N'Карта', N'Перевод')
        THROW 51017, N'Недопустимый способ возврата залога.', 1;

    SET @LateDays = CASE
                        WHEN @ReturnDate > @PlannedReturnDate
                        THEN DATEDIFF(DAY, @PlannedReturnDate, @ReturnDate)
                        ELSE 0
                    END;

    SET @LateFee = dbo.fn_CalculateLateFee(@RentalID, @ReturnDate);
    SET @DepositBalance = dbo.fn_RentalDepositBalance(@RentalID);

    SET @DepositUsed = CASE
                           WHEN @LateFee + @DamageFee > @DepositBalance
                           THEN @DepositBalance
                           ELSE @LateFee + @DamageFee
                       END;

    SET @DepositRefund = @DepositBalance - @DepositUsed;

    BEGIN TRY
        BEGIN TRANSACTION;

        INSERT INTO dbo.Returns
            (RentalID, ReturnDate, EmployeeID, LateDays, LateFee,
             DamageFee, DepositUsed, DepositRefund, Notes)
        VALUES
            (@RentalID, @ReturnDate, @EmployeeID, @LateDays, @LateFee,
             @DamageFee, @DepositUsed, @DepositRefund, @Notes);

        UPDATE dbo.Rentals
        SET ActualReturnDate = @ReturnDate,
            PenaltyAmount = @LateFee + @DamageFee,
            Status = N'Возвращена'
        WHERE RentalID = @RentalID;

        UPDATE dbo.RentalItems
        SET ReturnCondition = ISNULL(@ReturnCondition, ReturnCondition)
        WHERE RentalID = @RentalID;

        UPDATE i
        SET Status = CASE
                         WHEN @ReturnCondition = N'Требует ремонта' THEN N'На обслуживании'
                         ELSE N'Доступен'
                     END,
            ConditionStatus = CASE
                                  WHEN @ReturnCondition IS NOT NULL THEN @ReturnCondition
                                  ELSE i.ConditionStatus
                              END
        FROM dbo.Instruments AS i
            INNER JOIN dbo.RentalItems AS ri ON ri.InstrumentID = i.InstrumentID
        WHERE ri.RentalID = @RentalID
          AND NOT EXISTS
          (
              SELECT 1
              FROM dbo.RentalItems AS ri2
                  INNER JOIN dbo.Rentals AS r2 ON r2.RentalID = ri2.RentalID
              WHERE ri2.InstrumentID = i.InstrumentID
                AND r2.RentalID <> @RentalID
                AND r2.Status IN (N'Активна', N'Просрочена')
          );

        INSERT INTO dbo.Maintenance
            (InstrumentID, StartDate, Description, Cost, Status, EmployeeID)
        SELECT
            ri.InstrumentID,
            @ReturnDate,
            N'Требуется ремонт после возврата из аренды',
            0,
            N'В работе',
            @EmployeeID
        FROM dbo.RentalItems AS ri
        WHERE ri.RentalID = @RentalID
          AND @ReturnCondition = N'Требует ремонта';

        IF @DepositUsed > 0
        BEGIN
            INSERT INTO dbo.Payments
                (RentalID, PaymentDate, Amount, PaymentMethod, PaymentType, Comment)
            VALUES
                (@RentalID, SYSDATETIME(), @DepositUsed, N'Зачёт залога',
                 N'Штраф', N'Удержано из залога при возврате инструмента');
        END;

        IF @DepositRefund > 0
        BEGIN
            INSERT INTO dbo.Payments
                (RentalID, PaymentDate, Amount, PaymentMethod, PaymentType, Comment)
            VALUES
                (@RentalID, SYSDATETIME(), @DepositRefund, @RefundMethod,
                 N'Возврат залога', N'Возврат залога при возврате инструмента');
        END;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Rentals_Cancel
    @RentalID INT,
    @Reason   NVARCHAR(300) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Status NVARCHAR(20);

    SELECT @Status = Status FROM dbo.Rentals WHERE RentalID = @RentalID;

    IF @Status IS NULL
        THROW 51014, N'Договор аренды не найден.', 1;

    IF @Status NOT IN (N'Активна', N'Просрочена')
        THROW 51032, N'Договор уже возвращён или отменён.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Payments WHERE RentalID = @RentalID)
        THROW 51018, N'Нельзя отменить договор, по которому уже поступила оплата. Оформите возврат платежей.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        UPDATE dbo.Rentals
        SET Status = N'Отменена',
            Comment = ISNULL(@Reason, Comment)
        WHERE RentalID = @RentalID;

        UPDATE i
        SET Status = N'Доступен'
        FROM dbo.Instruments AS i
            INNER JOIN dbo.RentalItems AS ri ON ri.InstrumentID = i.InstrumentID
        WHERE ri.RentalID = @RentalID
          AND NOT EXISTS
          (
              SELECT 1
              FROM dbo.RentalItems AS ri2
                  INNER JOIN dbo.Rentals AS r2 ON r2.RentalID = ri2.RentalID
              WHERE ri2.InstrumentID = i.InstrumentID
                AND r2.RentalID <> @RentalID
                AND r2.Status IN (N'Активна', N'Просрочена')
          );

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

/* ============================================================
   ОБСЛУЖИВАНИЕ
   ============================================================ */

CREATE OR ALTER PROCEDURE dbo.sp_Maintenance_Create
    @InstrumentID INT,
    @StartDate    DATE,
    @Description  NVARCHAR(300),
    @Cost         DECIMAL(10,2) = 0,
    @EmployeeID   INT = NULL,
    @MaintenanceID INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Instruments WHERE InstrumentID = @InstrumentID)
        THROW 51011, N'Инструмент не найден.', 1;

    IF dbo.fn_InstrumentActiveRentalCount(@InstrumentID) > 0
        THROW 51029, N'Нельзя начать обслуживание инструмента, который находится в аренде.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Instruments WHERE InstrumentID = @InstrumentID AND Status = N'Списан')
        THROW 51038, N'Списанный инструмент нельзя отправить на обслуживание.', 1;

    IF EXISTS
    (
        SELECT 1
        FROM dbo.Maintenance
        WHERE InstrumentID = @InstrumentID
          AND Status = N'В работе'
    )
        THROW 51040, N'Инструмент уже находится на обслуживании.', 1;

    IF @EmployeeID IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM dbo.Employees WHERE EmployeeID = @EmployeeID)
        THROW 51034, N'Сотрудник не найден.', 1;

    IF @Cost < 0
        THROW 51036, N'Стоимость обслуживания не может быть отрицательной.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        INSERT INTO dbo.Maintenance
            (InstrumentID, StartDate, Description, Cost, Status, EmployeeID)
        VALUES
            (@InstrumentID, @StartDate, @Description, @Cost, N'В работе', @EmployeeID);

        SET @MaintenanceID = SCOPE_IDENTITY();

        UPDATE dbo.Instruments
        SET Status = N'На обслуживании'
        WHERE InstrumentID = @InstrumentID;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Maintenance_Complete
    @MaintenanceID INT,
    @EndDate       DATE = NULL,
    @Cost          DECIMAL(10,2) = NULL,
    @NewCondition  NVARCHAR(30) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @InstrumentID INT, @Status NVARCHAR(20);

    SELECT
        @InstrumentID = InstrumentID,
        @Status = Status
    FROM dbo.Maintenance
    WHERE MaintenanceID = @MaintenanceID;

    IF @InstrumentID IS NULL
        THROW 51033, N'Запись об обслуживании не найдена.', 1;

    IF @Status <> N'В работе'
        THROW 51040, N'Обслуживание уже завершено или отменено.', 1;

    IF @EndDate IS NULL
        SET @EndDate = CAST(GETDATE() AS DATE);

    IF @Cost < 0
        THROW 51036, N'Стоимость обслуживания не может быть отрицательной.', 1;

    IF @NewCondition IS NOT NULL
       AND @NewCondition NOT IN
           (N'Отличное', N'Хорошее', N'Удовлетворительное', N'Требует ремонта')
        THROW 51038, N'Недопустимое состояние инструмента.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        UPDATE dbo.Maintenance
        SET Status = N'Завершён',
            EndDate = @EndDate,
            Cost = ISNULL(@Cost, Cost)
        WHERE MaintenanceID = @MaintenanceID;

        IF dbo.fn_InstrumentActiveRentalCount(@InstrumentID) = 0
        BEGIN
            UPDATE dbo.Instruments
            SET Status = N'Доступен',
                ConditionStatus = ISNULL(@NewCondition, ConditionStatus)
            WHERE InstrumentID = @InstrumentID;
        END;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

/* ============================================================
   ПОСТАВКИ
   ============================================================ */

CREATE OR ALTER PROCEDURE dbo.sp_Supplies_Create
    @SupplierID INT,
    @EmployeeID INT,
    @SupplyDate DATE,
    @Comment    NVARCHAR(300) = NULL,
    @SupplyID   INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierID = @SupplierID AND IsActive = 1)
        THROW 51022, N'Поставщик не найден или неактивен.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Employees WHERE EmployeeID = @EmployeeID)
        THROW 51034, N'Сотрудник не найден.', 1;

    INSERT INTO dbo.Supplies
        (SupplierID, EmployeeID, SupplyDate, TotalAmount, Comment)
    VALUES
        (@SupplierID, @EmployeeID, @SupplyDate, 0, @Comment);

    SET @SupplyID = SCOPE_IDENTITY();
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Supplies_AddItem
    @SupplyID      INT,
    @InstrumentID  INT,
    @PurchasePrice DECIMAL(12,2),
    @SupplyItemID  INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Supplies WHERE SupplyID = @SupplyID)
        THROW 51022, N'Поставка не найдена.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Instruments WHERE InstrumentID = @InstrumentID)
        THROW 51011, N'Инструмент не найден.', 1;

    IF @PurchasePrice <= 0
        THROW 51036, N'Закупочная цена должна быть больше нуля.', 1;

    IF EXISTS
       (SELECT 1 FROM dbo.SupplyItems WHERE SupplyID = @SupplyID AND InstrumentID = @InstrumentID)
        THROW 51021, N'Этот инструмент уже включён в поставку.', 1;

    INSERT INTO dbo.SupplyItems (SupplyID, InstrumentID, PurchasePrice)
    VALUES (@SupplyID, @InstrumentID, @PurchasePrice);

    SET @SupplyItemID = SCOPE_IDENTITY();
END;
GO

/* ============================================================
   ПОЛЬЗОВАТЕЛИ И АУТЕНТИФИКАЦИЯ
   ============================================================ */

CREATE OR ALTER PROCEDURE dbo.sp_Users_Insert
    @Username   NVARCHAR(50),
    @Password   NVARCHAR(100),
    @RoleID     INT,
    @EmployeeID INT = NULL,
    @UserID     INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF LTRIM(RTRIM(@Username)) = N''
        THROW 51035, N'Имя пользователя обязательно.', 1;

    IF LEN(@Password) < 8
        THROW 51045, N'Пароль должен содержать не менее 8 символов.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Users WHERE Username = @Username)
        THROW 51035, N'Пользователь с таким именем уже существует.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Roles WHERE RoleID = @RoleID)
        THROW 51035, N'Роль не найдена.', 1;

    IF @EmployeeID IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM dbo.Employees WHERE EmployeeID = @EmployeeID)
        THROW 51034, N'Сотрудник не найден.', 1;

    DECLARE @Salt VARBINARY(32) = CRYPT_GEN_RANDOM(32);
    DECLARE @Hash VARBINARY(32) = HASHBYTES('SHA2_256', CONVERT(VARBINARY(MAX), @Password) + @Salt);

    INSERT INTO dbo.Users
        (Username, PasswordHash, PasswordSalt, RoleID, EmployeeID, IsActive)
    VALUES
        (@Username, @Hash, @Salt, @RoleID, @EmployeeID, 1);

    SET @UserID = SCOPE_IDENTITY();
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Users_Authenticate
    @Username     NVARCHAR(50),
    @Password     NVARCHAR(100),
    @UserID       INT OUTPUT,
    @RoleName     NVARCHAR(50) OUTPUT,
    @EmployeeName NVARCHAR(160) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @StoredHash VARBINARY(64);
    DECLARE @Salt VARBINARY(32);

    SELECT
        @UserID = u.UserID,
        @StoredHash = u.PasswordHash,
        @Salt = u.PasswordSalt,
        @RoleName = r.RoleName,
        @EmployeeName = dbo.fn_EmployeeFullName(u.EmployeeID)
    FROM dbo.Users AS u
        INNER JOIN dbo.Roles AS r ON r.RoleID = u.RoleID
    WHERE u.Username = @Username
      AND u.IsActive = 1;

    IF @UserID IS NULL
        THROW 51024, N'Неверное имя пользователя или пароль.', 1;

    IF @StoredHash <> HASHBYTES('SHA2_256', CONVERT(VARBINARY(MAX), @Password) + @Salt)
        THROW 51024, N'Неверное имя пользователя или пароль.', 1;

    UPDATE dbo.Users SET LastLoginAt = SYSDATETIME() WHERE UserID = @UserID;

    INSERT INTO dbo.AuditLog
        (UserName, ActionType, TableName, RecordID, OldValue, NewValue)
    VALUES
        (@Username, N'LOGIN', N'Users', CAST(@UserID AS NVARCHAR(50)), NULL, N'Успешный вход');
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_Users_ChangePassword
    @UserID      INT,
    @OldPassword NVARCHAR(100),
    @NewPassword NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @StoredHash VARBINARY(64);
    DECLARE @Salt VARBINARY(32);

    SELECT @StoredHash = PasswordHash, @Salt = PasswordSalt
    FROM dbo.Users
    WHERE UserID = @UserID;

    IF @StoredHash IS NULL
        THROW 51035, N'Пользователь не найден.', 1;

    IF @StoredHash <> HASHBYTES('SHA2_256', CONVERT(VARBINARY(MAX), @OldPassword) + @Salt)
        THROW 51044, N'Старый пароль указан неверно.', 1;

    IF LEN(@NewPassword) < 8
        THROW 51045, N'Пароль должен содержать не менее 8 символов.', 1;

    DECLARE @NewSalt VARBINARY(32) = CRYPT_GEN_RANDOM(32);
    DECLARE @NewHash VARBINARY(32) = HASHBYTES('SHA2_256', CONVERT(VARBINARY(MAX), @NewPassword) + @NewSalt);

    UPDATE dbo.Users
    SET PasswordHash = @NewHash,
        PasswordSalt = @NewSalt
    WHERE UserID = @UserID;

    INSERT INTO dbo.AuditLog
        (UserName, ActionType, TableName, RecordID, OldValue, NewValue)
    VALUES
        (SUSER_SNAME(), N'PASSWORD', N'Users', CAST(@UserID AS NVARCHAR(50)), NULL, N'Пароль изменён');
END;
GO

/* ============================================================
   ОТЧЁТНОСТЬ
   ============================================================ */

CREATE OR ALTER PROCEDURE dbo.sp_Report_RentalsByPeriod
    @DateFrom       DATE,
    @DateTo         DATE,
    @IncludeDetails BIT = 1
AS
BEGIN
    SET NOCOUNT ON;

    IF @DateFrom IS NULL OR @DateTo IS NULL OR @DateFrom > @DateTo
        THROW 51042, N'Некорректный период отчёта.', 1;

    /* 1. Итоги периода */
    SELECT
        COUNT(*)                                        AS RentalsCount,
        ISNULL(SUM(TotalAmount), 0)                     AS RentalRevenue,
        ISNULL(SUM(PenaltyAmount), 0)                   AS PenaltyRevenue,
        ISNULL(SUM(TotalAmount + PenaltyAmount), 0)     AS TotalRevenue,
        ISNULL(SUM(PaidAmount), 0)                      AS PaidAmount,
        ISNULL(SUM(DebtAmount), 0)                      AS DebtAmount,
        CAST(ISNULL(AVG(TotalAmount), 0) AS DECIMAL(12,2)) AS AvgRental
    FROM dbo.vw_RentalDetails
    WHERE RentalDate >= @DateFrom
      AND RentalDate < DATEADD(DAY, 1, @DateTo)
      AND Status <> N'Отменена';

    IF @IncludeDetails = 1
    BEGIN
        /* 2. Аренда по сотрудникам */
        SELECT
            EmployeeID,
            EmployeeName,
            COUNT(*)                            AS RentalsCount,
            ISNULL(SUM(TotalAmount), 0)         AS RentalRevenue,
            ISNULL(SUM(PenaltyAmount), 0)       AS PenaltyRevenue,
            ISNULL(SUM(DebtAmount), 0)          AS DebtAmount
        FROM dbo.vw_RentalDetails
        WHERE RentalDate >= @DateFrom
          AND RentalDate < DATEADD(DAY, 1, @DateTo)
          AND Status <> N'Отменена'
        GROUP BY EmployeeID, EmployeeName
        ORDER BY RentalRevenue DESC;

        /* 3. Аренда по категориям инструментов */
        SELECT
            c.CategoryName,
            COUNT(*)                    AS RentalsCount,
            SUM(ri.RentalDays)          AS TotalRentalDays,
            SUM(ri.LineAmount)          AS Revenue
        FROM dbo.RentalItems AS ri
            INNER JOIN dbo.Rentals AS r ON r.RentalID = ri.RentalID
            INNER JOIN dbo.Instruments AS i ON i.InstrumentID = ri.InstrumentID
            INNER JOIN dbo.InstrumentCategories AS c ON c.CategoryID = i.CategoryID
        WHERE r.RentalDate >= @DateFrom
          AND r.RentalDate < DATEADD(DAY, 1, @DateTo)
          AND r.Status <> N'Отменена'
        GROUP BY c.CategoryName
        ORDER BY Revenue DESC;
    END;
END;
GO

PRINT N'Хранимые процедуры созданы.';
GO
