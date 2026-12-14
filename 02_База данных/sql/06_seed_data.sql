/*
    Проект: «Аренда музыкальных инструментов»
    Файл:   06_seed_data.sql
    Назначение: заполнение базы демонстрационными данными.
    Запускать после 00_drop_database.sql, 00_create_database.sql и 01–05.
*/

USE MusicRentalDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;
SET DATEFORMAT ymd;
GO

IF EXISTS (SELECT 1 FROM dbo.Roles)
   OR EXISTS (SELECT 1 FROM dbo.Clients)
   OR EXISTS (SELECT 1 FROM dbo.Instruments)
    THROW 51000, N'База данных уже содержит данные. Сначала пересоздайте её скриптами 00_drop_database.sql и 00_create_database.sql.', 1;
GO

DECLARE @RoleAdmin INT, @RoleManager INT, @RoleEquipment INT, @RoleTech INT;
DECLARE @PosDirector INT, @PosManager INT, @PosEquipment INT, @PosTech INT;
DECLARE @CatStrings INT, @CatKeys INT, @CatWind INT, @CatPerc INT;
DECLARE @CatFolk INT, @CatBow INT, @CatElectro INT;
DECLARE @ManYamaha INT, @ManFender INT, @ManGibson INT, @ManIbanez INT;
DECLARE @ManEpiphone INT, @ManRoland INT, @ManKorg INT, @ManCasio INT;
DECLARE @ManSelmer INT, @ManJupiter INT, @ManBuffet INT, @ManPearl INT;
DECLARE @ManZildjian INT, @ManHohner INT, @ManDoff INT, @ManStagg INT;
DECLARE @Supplier1 INT, @Supplier2 INT, @Supplier3 INT, @Supplier4 INT;

DECLARE @Client1 INT, @Client2 INT, @Client3 INT, @Client4 INT, @Client5 INT;
DECLARE @Client6 INT, @Client7 INT, @Client8 INT, @Client9 INT, @Client10 INT;

DECLARE @EmpDirector INT, @EmpManager1 INT, @EmpManager2 INT;
DECLARE @EmpTech INT;
DECLARE @UserAdmin INT, @UserManager1 INT, @UserEquipment INT, @UserTech INT;

DECLARE @Inst1 INT, @Inst2 INT, @Inst3 INT, @Inst4 INT, @Inst5 INT;
DECLARE @Inst6 INT, @Inst7 INT, @Inst8 INT, @Inst9 INT, @Inst10 INT;
DECLARE @Inst11 INT, @Inst12 INT, @Inst13 INT, @Inst14 INT, @Inst15 INT;
DECLARE @Inst16 INT, @Inst17 INT, @Inst18 INT, @Inst19 INT, @Inst20 INT;
DECLARE @Inst21 INT, @Inst22 INT, @Inst23 INT, @Inst24 INT, @Inst25 INT;

DECLARE @Rent1 INT, @Rent2 INT, @Rent3 INT, @Rent4 INT, @Rent5 INT, @Rent6 INT;
DECLARE @Rent7 INT, @Rent8 INT, @Rent9 INT, @Rent10 INT, @Rent11 INT, @Rent12 INT;

DECLARE @PaymentID INT, @SupplyID INT, @SupplyItemID INT, @MaintenanceID INT;
DECLARE @LateFee DECIMAL(10,2), @DepositUsed DECIMAL(10,2), @DepositRefund DECIMAL(10,2);
DECLARE @Items dbo.RentalItemInput;

BEGIN TRY
    BEGIN TRANSACTION;

    /* ========================================================
       СПРАВОЧНИКИ
       ======================================================== */

    INSERT INTO dbo.Roles (RoleCode, RoleName, Description) VALUES
        (N'DB_ADMIN', N'Админ БД', N'Администрирование базы данных и учётных записей'),
        (N'RENTAL_MANAGER', N'Менеджер по работе с арендатором', N'Клиенты, договоры, платежи, бронирования и возвраты'),
        (N'EQUIPMENT_MANAGER', N'Менеджер по оборудованию', N'Инструменты, поставщики, поставки и обслуживание'),
        (N'TECHNICIAN', N'Техник', N'Обслуживание и состояние инструментов');

    SELECT @RoleAdmin = RoleID FROM dbo.Roles WHERE RoleCode = N'DB_ADMIN';
    SELECT @RoleManager = RoleID FROM dbo.Roles WHERE RoleCode = N'RENTAL_MANAGER';
    SELECT @RoleEquipment = RoleID FROM dbo.Roles WHERE RoleCode = N'EQUIPMENT_MANAGER';
    SELECT @RoleTech = RoleID FROM dbo.Roles WHERE RoleCode = N'TECHNICIAN';

    INSERT INTO dbo.Positions (Title, BaseSalary) VALUES
        (N'Директор', 70000),
        (N'Менеджер по работе с арендатором', 40000),
        (N'Менеджер по оборудованию', 40000),
        (N'Техник', 35000);

    SELECT @PosDirector = PositionID FROM dbo.Positions WHERE Title = N'Директор';
    SELECT @PosManager = PositionID FROM dbo.Positions WHERE Title = N'Менеджер по работе с арендатором';
    SELECT @PosEquipment = PositionID FROM dbo.Positions WHERE Title = N'Менеджер по оборудованию';
    SELECT @PosTech = PositionID FROM dbo.Positions WHERE Title = N'Техник';

    INSERT INTO dbo.InstrumentCategories (CategoryName, Description) VALUES
        (N'Струнные', N'Гитары, бас-гитары и другие струнные инструменты'),
        (N'Клавишные', N'Пианино и цифровые пиано'),
        (N'Духовые', N'Трубы, флейты, саксофоны, кларнеты'),
        (N'Ударные', N'Ударные установки и отдельные барабаны'),
        (N'Народные', N'Аккордеоны, балалайки, домры'),
        (N'Смычковые', N'Скрипки и виолончели'),
        (N'Электронные', N'Синтезаторы и электронные клавишные');

    SELECT @CatStrings = CategoryID FROM dbo.InstrumentCategories WHERE CategoryName = N'Струнные';
    SELECT @CatKeys = CategoryID FROM dbo.InstrumentCategories WHERE CategoryName = N'Клавишные';
    SELECT @CatWind = CategoryID FROM dbo.InstrumentCategories WHERE CategoryName = N'Духовые';
    SELECT @CatPerc = CategoryID FROM dbo.InstrumentCategories WHERE CategoryName = N'Ударные';
    SELECT @CatFolk = CategoryID FROM dbo.InstrumentCategories WHERE CategoryName = N'Народные';
    SELECT @CatBow = CategoryID FROM dbo.InstrumentCategories WHERE CategoryName = N'Смычковые';
    SELECT @CatElectro = CategoryID FROM dbo.InstrumentCategories WHERE CategoryName = N'Электронные';

    INSERT INTO dbo.Manufacturers (ManufacturerName, Country) VALUES
        (N'Yamaha', N'Япония'),
        (N'Fender', N'США'),
        (N'Gibson', N'США'),
        (N'Ibanez', N'Япония'),
        (N'Epiphone', N'США'),
        (N'Roland', N'Япония'),
        (N'Korg', N'Япония'),
        (N'Casio', N'Япония'),
        (N'Selmer', N'США'),
        (N'Jupiter', N'США'),
        (N'Buffet Crampon', N'Франция'),
        (N'Pearl', N'США'),
        (N'Zildjian', N'США'),
        (N'Hohner', N'Германия'),
        (N'Doff', N'Россия'),
        (N'Stagg', N'Бельгия');

    SELECT @ManYamaha = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Yamaha';
    SELECT @ManFender = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Fender';
    SELECT @ManGibson = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Gibson';
    SELECT @ManIbanez = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Ibanez';
    SELECT @ManEpiphone = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Epiphone';
    SELECT @ManRoland = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Roland';
    SELECT @ManKorg = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Korg';
    SELECT @ManCasio = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Casio';
    SELECT @ManSelmer = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Selmer';
    SELECT @ManJupiter = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Jupiter';
    SELECT @ManBuffet = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Buffet Crampon';
    SELECT @ManPearl = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Pearl';
    SELECT @ManZildjian = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Zildjian';
    SELECT @ManHohner = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Hohner';
    SELECT @ManDoff = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Doff';
    SELECT @ManStagg = ManufacturerID FROM dbo.Manufacturers WHERE ManufacturerName = N'Stagg';

    INSERT INTO dbo.Suppliers
        (SupplierName, INN, ContactPerson, Phone, Email, Address, IsActive)
    VALUES
        (N'ООО «Музыкальный мир»', '7701234567', N'Сидоров Алексей', N'+74951234501',
         N'sales@musicworld.ru', N'г. Москва, ул. Музыкальная, 1', 1),
        (N'ООО «Синтез-Про»', '7702345678', N'Егорова Наталья', N'+74951234502',
         N'info@syntez-pro.ru', N'г. Москва, ул. Электронная, 7', 1),
        (N'ООО «Аккорд»', '7703456789', N'Максимов Игорь', N'+74951234503',
         N'supply@akkord.ru', N'г. Москва, ул. Духовая, 12', 1),
        (N'ИП Смирнов', '7704567890', N'Смирнов Павел', N'+74951234504',
         N'Smirnov@example.com', N'г. Москва, ул. Народная, 5', 1);

    SELECT @Supplier1 = SupplierID FROM dbo.Suppliers WHERE SupplierName = N'ООО «Музыкальный мир»';
    SELECT @Supplier2 = SupplierID FROM dbo.Suppliers WHERE SupplierName = N'ООО «Синтез-Про»';
    SELECT @Supplier3 = SupplierID FROM dbo.Suppliers WHERE SupplierName = N'ООО «Аккорд»';
    SELECT @Supplier4 = SupplierID FROM dbo.Suppliers WHERE SupplierName = N'ИП Смирнов';

    /* ========================================================
       СОТРУДНИКИ
       ======================================================== */

    EXEC dbo.sp_Employees_Insert
        @LastName = N'Петров', @FirstName = N'Игорь', @MiddleName = N'Викторович',
        @PositionID = @PosDirector, @Phone = N'+79002000001', @Email = N'petrov@musicrent.ru',
        @BirthDate = '1978-02-14', @HireDate = '2024-01-10', @Salary = 90000,
        @EmployeeID = @EmpDirector OUTPUT;

    EXEC dbo.sp_Employees_Insert
        @LastName = N'Орлова', @FirstName = N'Светлана', @MiddleName = N'Дмитриевна',
        @PositionID = @PosManager, @Phone = N'+79002000002', @Email = N'orlova@musicrent.ru',
        @BirthDate = '1985-06-05', @HireDate = '2024-02-01', @Salary = 55000,
        @EmployeeID = @EmpManager1 OUTPUT;

    EXEC dbo.sp_Employees_Insert
        @LastName = N'Захаров', @FirstName = N'Павел', @MiddleName = N'Андреевич',
        @PositionID = @PosEquipment, @Phone = N'+79002000003', @Email = N'zakharov@musicrent.ru',
        @BirthDate = '1990-10-12', @HireDate = '2024-03-15', @Salary = 50000,
        @EmployeeID = @EmpManager2 OUTPUT;

    EXEC dbo.sp_Employees_Insert
        @LastName = N'Кузьмин', @FirstName = N'Андрей', @MiddleName = N'Сергеевич',
        @PositionID = @PosTech, @Phone = N'+79002000004', @Email = N'kuzmin@musicrent.ru',
        @BirthDate = '1983-12-20', @HireDate = '2024-04-01', @Salary = 42000,
        @EmployeeID = @EmpTech OUTPUT;

    /* ========================================================
       ПОЛЬЗОВАТЕЛИ
       ======================================================== */

    EXEC dbo.sp_Users_Insert
        @Username = N'admin', @Password = N'Admin123!', @RoleID = @RoleAdmin,
        @EmployeeID = @EmpDirector, @UserID = @UserAdmin OUTPUT;

    EXEC dbo.sp_Users_Insert
        @Username = N'manager', @Password = N'Manager123!', @RoleID = @RoleManager,
        @EmployeeID = @EmpManager1, @UserID = @UserManager1 OUTPUT;

    EXEC dbo.sp_Users_Insert
        @Username = N'equipment', @Password = N'Equipment123!', @RoleID = @RoleEquipment,
        @EmployeeID = @EmpManager2, @UserID = @UserEquipment OUTPUT;

    EXEC dbo.sp_Users_Insert
        @Username = N'tech', @Password = N'Technician123!', @RoleID = @RoleTech,
        @EmployeeID = @EmpTech, @UserID = @UserTech OUTPUT;

    /* ========================================================
       КЛИЕНТЫ
       ======================================================== */

    EXEC dbo.sp_Clients_Insert
        @LastName = N'Иванов', @FirstName = N'Алексей', @MiddleName = N'Петрович',
        @BirthDate = '1990-05-12', @Phone = N'+79001234501', @Email = N'ivanov@example.com',
        @PassportSeries = '4510', @PassportNumber = '123456',
        @Address = N'г. Москва, ул. Ленина, 10', @ClientID = @Client1 OUTPUT;

    EXEC dbo.sp_Clients_Insert
        @LastName = N'Смирнова', @FirstName = N'Мария', @MiddleName = N'Сергеевна',
        @BirthDate = '1995-08-23', @Phone = N'+79001234502', @Email = N'smirnova@example.com',
        @PassportSeries = '4511', @PassportNumber = '234567',
        @Address = N'г. Москва, ул. Мира, 25', @ClientID = @Client2 OUTPUT;

    EXEC dbo.sp_Clients_Insert
        @LastName = N'Кузнецов', @FirstName = N'Дмитрий', @MiddleName = N'Олегович',
        @BirthDate = '1988-11-02', @Phone = N'+79001234503', @Email = N'kuznetsov@example.com',
        @PassportSeries = '4512', @PassportNumber = '345678',
        @Address = N'г. Москва, ул. Гагарина, 7', @ClientID = @Client3 OUTPUT;

    EXEC dbo.sp_Clients_Insert
        @LastName = N'Попова', @FirstName = N'Екатерина', @MiddleName = N'Андреевна',
        @BirthDate = '1998-04-18', @Phone = N'+79001234504', @Email = N'popova@example.com',
        @PassportSeries = '4513', @PassportNumber = '456789',
        @Address = N'г. Москва, ул. Пушкина, 15', @ClientID = @Client4 OUTPUT;

    EXEC dbo.sp_Clients_Insert
        @LastName = N'Васильев', @FirstName = N'Никита', @MiddleName = N'Владимирович',
        @BirthDate = '1992-07-30', @Phone = N'+79001234505', @Email = N'vasiliev@example.com',
        @PassportSeries = '4514', @PassportNumber = '567890',
        @Address = N'г. Москва, ул. Чехова, 3', @ClientID = @Client5 OUTPUT;

    EXEC dbo.sp_Clients_Insert
        @LastName = N'Соколова', @FirstName = N'Анна', @MiddleName = N'Игоревна',
        @BirthDate = '2000-01-25', @Phone = N'+79001234506', @Email = N'sokolova@example.com',
        @PassportSeries = '4515', @PassportNumber = '678901',
        @Address = N'г. Москва, ул. Тверская, 8', @ClientID = @Client6 OUTPUT;

    EXEC dbo.sp_Clients_Insert
        @LastName = N'Морозов', @FirstName = N'Артём', @MiddleName = N'Денисович',
        @BirthDate = '1985-09-14', @Phone = N'+79001234507', @Email = N'morozov@example.com',
        @PassportSeries = '4516', @PassportNumber = '789012',
        @Address = N'г. Москва, ул. Садовая, 12', @ClientID = @Client7 OUTPUT;

    EXEC dbo.sp_Clients_Insert
        @LastName = N'Волкова', @FirstName = N'Ольга', @MiddleName = N'Михайловна',
        @BirthDate = '1993-12-07', @Phone = N'+79001234508', @Email = N'volkova@example.com',
        @PassportSeries = '4517', @PassportNumber = '890123',
        @Address = N'г. Москва, ул. Арбат, 20', @ClientID = @Client8 OUTPUT;

    EXEC dbo.sp_Clients_Insert
        @LastName = N'Лебедев', @FirstName = N'Сергей', @MiddleName = N'Николаевич',
        @BirthDate = '1991-03-21', @Phone = N'+79001234509', @Email = N'lebedev@example.com',
        @PassportSeries = '4518', @PassportNumber = '901234',
        @Address = N'г. Москва, ул. Парковая, 5', @ClientID = @Client9 OUTPUT;

    EXEC dbo.sp_Clients_Insert
        @LastName = N'Новикова', @FirstName = N'Виктория', @MiddleName = N'Павловна',
        @BirthDate = '1997-06-11', @Phone = N'+79001234510', @Email = N'novikova@example.com',
        @PassportSeries = '4519', @PassportNumber = '012345',
        @Address = N'г. Москва, ул. Школьная, 14', @ClientID = @Client10 OUTPUT;

    /* ========================================================
       ИНСТРУМЕНТЫ
       ======================================================== */

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-001', @CategoryID = @CatStrings, @ManufacturerID = @ManYamaha,
        @ModelName = N'FG800', @SerialNumber = N'YAM-FG800-001', @PurchaseDate = '2024-03-15',
        @PurchasePrice = 25000, @RentalPricePerDay = 500, @DepositAmount = 5000,
        @ConditionStatus = N'Отличное', @Description = N'Акустическая гитара',
        @InstrumentID = @Inst1 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-002', @CategoryID = @CatStrings, @ManufacturerID = @ManFender,
        @ModelName = N'Player Stratocaster', @SerialNumber = N'FEN-STR-002',
        @PurchaseDate = '2024-03-15', @PurchasePrice = 75000,
        @RentalPricePerDay = 700, @DepositAmount = 6000,
        @ConditionStatus = N'Отличное', @Description = N'Электрогитара',
        @InstrumentID = @Inst2 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-003', @CategoryID = @CatStrings, @ManufacturerID = @ManGibson,
        @ModelName = N'Les Paul Studio', @SerialNumber = N'GIB-LP-003',
        @PurchaseDate = '2024-04-10', @PurchasePrice = 120000,
        @RentalPricePerDay = 700, @DepositAmount = 6000,
        @ConditionStatus = N'Хорошее', @Description = N'Электрогитара',
        @InstrumentID = @Inst3 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-004', @CategoryID = @CatStrings, @ManufacturerID = @ManIbanez,
        @ModelName = N'SR300E', @SerialNumber = N'IBA-SR300-004',
        @PurchaseDate = '2024-05-20', @PurchasePrice = 45000,
        @RentalPricePerDay = 800, @DepositAmount = 7000,
        @ConditionStatus = N'Отличное', @Description = N'Бас-гитара',
        @InstrumentID = @Inst4 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-005', @CategoryID = @CatStrings, @ManufacturerID = @ManEpiphone,
        @ModelName = N'DR-100', @SerialNumber = N'EPI-DR100-005',
        @PurchaseDate = '2024-03-15', @PurchasePrice = 18000,
        @RentalPricePerDay = 450, @DepositAmount = 4000,
        @ConditionStatus = N'Хорошее', @Description = N'Акустическая гитара',
        @InstrumentID = @Inst5 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-006', @CategoryID = @CatKeys, @ManufacturerID = @ManYamaha,
        @ModelName = N'P-125', @SerialNumber = N'YAM-P125-006',
        @PurchaseDate = '2024-09-12', @PurchasePrice = 65000,
        @RentalPricePerDay = 1200, @DepositAmount = 10000,
        @ConditionStatus = N'Отличное', @Description = N'Цифровое пиано',
        @InstrumentID = @Inst6 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-007', @CategoryID = @CatElectro, @ManufacturerID = @ManRoland,
        @ModelName = N'Juno-DS61', @SerialNumber = N'ROL-JUNO-007',
        @PurchaseDate = '2024-09-12', @PurchasePrice = 70000,
        @RentalPricePerDay = 1000, @DepositAmount = 8000,
        @ConditionStatus = N'Отличное', @Description = N'Синтезатор',
        @InstrumentID = @Inst7 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-008', @CategoryID = @CatElectro, @ManufacturerID = @ManKorg,
        @ModelName = N'KROSS 2', @SerialNumber = N'KOR-KROSS-008',
        @PurchaseDate = '2024-09-12', @PurchasePrice = 60000,
        @RentalPricePerDay = 950, @DepositAmount = 8000,
        @ConditionStatus = N'Хорошее', @Description = N'Синтезатор',
        @InstrumentID = @Inst8 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-009', @CategoryID = @CatKeys, @ManufacturerID = @ManCasio,
        @ModelName = N'CDP-S160', @SerialNumber = N'CAS-CDP160-009',
        @PurchaseDate = '2024-10-01', @PurchasePrice = 40000,
        @RentalPricePerDay = 800, @DepositAmount = 7000,
        @ConditionStatus = N'Отличное', @Description = N'Цифровое пиано',
        @InstrumentID = @Inst9 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-010', @CategoryID = @CatElectro, @ManufacturerID = @ManYamaha,
        @ModelName = N'MODX6', @SerialNumber = N'YAM-MODX6-010',
        @PurchaseDate = '2025-02-10', @PurchasePrice = 95000,
        @RentalPricePerDay = 1200, @DepositAmount = 9000,
        @ConditionStatus = N'Отличное', @Description = N'Синтезатор',
        @InstrumentID = @Inst10 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-011', @CategoryID = @CatWind, @ManufacturerID = @ManYamaha,
        @ModelName = N'YTR-2330', @SerialNumber = N'YAM-YTR2330-011',
        @PurchaseDate = '2025-02-20', @PurchasePrice = 35000,
        @RentalPricePerDay = 600, @DepositAmount = 4000,
        @ConditionStatus = N'Удовлетворительное', @Description = N'Труба',
        @InstrumentID = @Inst11 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-012', @CategoryID = @CatWind, @ManufacturerID = @ManJupiter,
        @ModelName = N'JTR700', @SerialNumber = N'JUP-JTR700-012',
        @PurchaseDate = '2025-02-20', @PurchasePrice = 30000,
        @RentalPricePerDay = 600, @DepositAmount = 4000,
        @ConditionStatus = N'Отличное', @Description = N'Труба',
        @InstrumentID = @Inst12 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-013', @CategoryID = @CatWind, @ManufacturerID = @ManYamaha,
        @ModelName = N'YFL-212', @SerialNumber = N'YAM-YFL212-013',
        @PurchaseDate = '2025-02-20', @PurchasePrice = 28000,
        @RentalPricePerDay = 450, @DepositAmount = 3000,
        @ConditionStatus = N'Отличное', @Description = N'Флейта',
        @InstrumentID = @Inst13 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-014', @CategoryID = @CatWind, @ManufacturerID = @ManSelmer,
        @ModelName = N'AS500', @SerialNumber = N'SEL-AS500-014',
        @PurchaseDate = '2025-02-20', @PurchasePrice = 55000,
        @RentalPricePerDay = 700, @DepositAmount = 6000,
        @ConditionStatus = N'Хорошее', @Description = N'Альт-саксофон',
        @InstrumentID = @Inst14 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-015', @CategoryID = @CatWind, @ManufacturerID = @ManBuffet,
        @ModelName = N'E11', @SerialNumber = N'BUF-E11-015',
        @PurchaseDate = '2025-03-05', @PurchasePrice = 48000,
        @RentalPricePerDay = 550, @DepositAmount = 5000,
        @ConditionStatus = N'Отличное', @Description = N'Кларнет',
        @InstrumentID = @Inst15 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-016', @CategoryID = @CatPerc, @ManufacturerID = @ManPearl,
        @ModelName = N'Export EXX', @SerialNumber = N'PEA-EXX-016',
        @PurchaseDate = '2024-11-15', @PurchasePrice = 90000,
        @RentalPricePerDay = 1100, @DepositAmount = 12000,
        @ConditionStatus = N'Хорошее', @Description = N'Акустическая ударная установка',
        @InstrumentID = @Inst16 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-017', @CategoryID = @CatPerc, @ManufacturerID = @ManRoland,
        @ModelName = N'TD-17KVX', @SerialNumber = N'ROL-TD17-017',
        @PurchaseDate = '2025-04-01', @PurchasePrice = 110000,
        @RentalPricePerDay = 1100, @DepositAmount = 12000,
        @ConditionStatus = N'Отличное', @Description = N'Электронная ударная установка',
        @InstrumentID = @Inst17 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-018', @CategoryID = @CatPerc, @ManufacturerID = @ManPearl,
        @ModelName = N'Sensitone', @SerialNumber = N'PEA-SEN-018',
        @PurchaseDate = '2024-11-15', @PurchasePrice = 20000,
        @RentalPricePerDay = 350, @DepositAmount = 3000,
        @ConditionStatus = N'Отличное', @Description = N'Малый барабан',
        @InstrumentID = @Inst18 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-019', @CategoryID = @CatPerc, @ManufacturerID = @ManZildjian,
        @ModelName = N'A Custom 20', @SerialNumber = N'ZIL-AC20-019',
        @PurchaseDate = '2024-11-15', @PurchasePrice = 25000,
        @RentalPricePerDay = 300, @DepositAmount = 3000,
        @ConditionStatus = N'Отличное', @Description = N'Тарелка',
        @InstrumentID = @Inst19 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-020', @CategoryID = @CatFolk, @ManufacturerID = @ManHohner,
        @ModelName = N'Bravo III 72', @SerialNumber = N'HOH-BRAVO-020',
        @PurchaseDate = '2024-07-01', @PurchasePrice = 55000,
        @RentalPricePerDay = 700, @DepositAmount = 6000,
        @ConditionStatus = N'Хорошее', @Description = N'Аккордеон',
        @InstrumentID = @Inst20 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-021', @CategoryID = @CatFolk, @ManufacturerID = @ManDoff,
        @ModelName = N'Балалайка', @SerialNumber = N'DOF-BAL-021',
        @PurchaseDate = '2024-07-01', @PurchasePrice = 15000,
        @RentalPricePerDay = 400, @DepositAmount = 3500,
        @ConditionStatus = N'Хорошее', @Description = N'Балалайка',
        @InstrumentID = @Inst21 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-022', @CategoryID = @CatBow, @ManufacturerID = @ManStagg,
        @ModelName = N'VN-4/4', @SerialNumber = N'STA-VN44-022',
        @PurchaseDate = '2025-05-10', @PurchasePrice = 30000,
        @RentalPricePerDay = 900, @DepositAmount = 8000,
        @ConditionStatus = N'Отличное', @Description = N'Скрипка',
        @InstrumentID = @Inst22 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-023', @CategoryID = @CatBow, @ManufacturerID = @ManStagg,
        @ModelName = N'VNC-4/4', @SerialNumber = N'STA-VNC44-023',
        @PurchaseDate = '2025-05-10', @PurchasePrice = 45000,
        @RentalPricePerDay = 1000, @DepositAmount = 10000,
        @ConditionStatus = N'Отличное', @Description = N'Виолончель',
        @InstrumentID = @Inst23 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-024', @CategoryID = @CatKeys, @ManufacturerID = @ManCasio,
        @ModelName = N'PX-S1100', @SerialNumber = N'CAS-PXS1100-024',
        @PurchaseDate = '2025-06-15', @PurchasePrice = 50000,
        @RentalPricePerDay = 900, @DepositAmount = 8000,
        @ConditionStatus = N'Отличное', @Description = N'Цифровое пиано',
        @InstrumentID = @Inst24 OUTPUT;

    EXEC dbo.sp_Instruments_Insert
        @InventoryNumber = N'INV-025', @CategoryID = @CatStrings, @ManufacturerID = @ManYamaha,
        @ModelName = N'C40', @SerialNumber = N'YAM-C40-025',
        @PurchaseDate = '2024-03-15', @PurchasePrice = 15000,
        @RentalPricePerDay = 400, @DepositAmount = 4000,
        @ConditionStatus = N'Отличное', @Description = N'Классическая гитара',
        @InstrumentID = @Inst25 OUTPUT;

    /* ========================================================
       АРЕНДА 1–6: ВОЗВРАЩЁННЫЕ ДОГОВОРЫ
       ======================================================== */

    DELETE FROM @Items;
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst1, 7);
    EXEC dbo.sp_Rentals_Create
        @ClientID = @Client1, @EmployeeID = @EmpManager1,
        @RentalDate = '2026-09-03T10:00:00', @PlannedReturnDate = '2026-09-10',
        @DepositAmount = 5000, @Comment = N'Аренда акустической гитары',
        @Items = @Items, @RentalID = @Rent1 OUTPUT;

    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent1, @Amount = 3500,
        @PaymentMethod = N'Карта', @PaymentType = N'Аренда', @Comment = N'Оплата аренды', @PaymentID = @PaymentID OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent1, @Amount = 5000,
        @PaymentMethod = N'Карта', @PaymentType = N'Залог', @Comment = N'Внесение залога', @PaymentID = @PaymentID OUTPUT;

    EXEC dbo.sp_Rentals_Return
        @RentalID = @Rent1, @ReturnDate = '2026-09-10', @EmployeeID = @EmpManager1,
        @DamageFee = 0, @ReturnCondition = N'Отличное', @RefundMethod = N'Карта',
        @Notes = N'Возврат в срок, инструмент без повреждений',
        @LateFee = @LateFee OUTPUT, @DepositUsed = @DepositUsed OUTPUT, @DepositRefund = @DepositRefund OUTPUT;

    DELETE FROM @Items;
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst2, 7);
    EXEC dbo.sp_Rentals_Create
        @ClientID = @Client2, @EmployeeID = @EmpManager1,
        @RentalDate = '2026-09-06T11:00:00', @PlannedReturnDate = '2026-09-13',
        @DepositAmount = 6000, @Comment = N'Аренда электрогитары',
        @Items = @Items, @RentalID = @Rent2 OUTPUT;

    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent2, @Amount = 4900,
        @PaymentMethod = N'Перевод', @PaymentType = N'Аренда', @Comment = N'Оплата аренды', @PaymentID = @PaymentID OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent2, @Amount = 6000,
        @PaymentMethod = N'Перевод', @PaymentType = N'Залог', @Comment = N'Внесение залога', @PaymentID = @PaymentID OUTPUT;

    EXEC dbo.sp_Rentals_Return
        @RentalID = @Rent2, @ReturnDate = '2026-09-16', @EmployeeID = @EmpManager1,
        @DamageFee = 0, @ReturnCondition = N'Хорошее', @RefundMethod = N'Перевод',
        @Notes = N'Возврат с просрочкой 3 дня, удержана пеня из залога',
        @LateFee = @LateFee OUTPUT, @DepositUsed = @DepositUsed OUTPUT, @DepositRefund = @DepositRefund OUTPUT;

    DELETE FROM @Items;
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst6, 7);
    EXEC dbo.sp_Rentals_Create
        @ClientID = @Client3, @EmployeeID = @EmpManager2,
        @RentalDate = '2026-09-12T09:30:00', @PlannedReturnDate = '2026-09-19',
        @DepositAmount = 10000, @Comment = N'Аренда цифрового пиано',
        @Items = @Items, @RentalID = @Rent3 OUTPUT;

    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent3, @Amount = 8400,
        @PaymentMethod = N'Наличные', @PaymentType = N'Аренда', @Comment = N'Оплата аренды', @PaymentID = @PaymentID OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent3, @Amount = 10000,
        @PaymentMethod = N'Наличные', @PaymentType = N'Залог', @Comment = N'Внесение залога', @PaymentID = @PaymentID OUTPUT;

    EXEC dbo.sp_Rentals_Return
        @RentalID = @Rent3, @ReturnDate = '2026-09-19', @EmployeeID = @EmpManager2,
        @DamageFee = 0, @ReturnCondition = N'Отличное', @RefundMethod = N'Наличные',
        @Notes = N'Возврат в срок',
        @LateFee = @LateFee OUTPUT, @DepositUsed = @DepositUsed OUTPUT, @DepositRefund = @DepositRefund OUTPUT;

    DELETE FROM @Items;
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst7, 7);
    EXEC dbo.sp_Rentals_Create
        @ClientID = @Client4, @EmployeeID = @EmpManager1,
        @RentalDate = '2026-09-18T14:00:00', @PlannedReturnDate = '2026-09-25',
        @DepositAmount = 8000, @Comment = N'Аренда синтезатора',
        @Items = @Items, @RentalID = @Rent4 OUTPUT;

    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent4, @Amount = 7000,
        @PaymentMethod = N'Карта', @PaymentType = N'Аренда', @Comment = N'Оплата аренды', @PaymentID = @PaymentID OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent4, @Amount = 8000,
        @PaymentMethod = N'Карта', @PaymentType = N'Залог', @Comment = N'Внесение залога', @PaymentID = @PaymentID OUTPUT;

    EXEC dbo.sp_Rentals_Return
        @RentalID = @Rent4, @ReturnDate = '2026-09-28', @EmployeeID = @EmpManager1,
        @DamageFee = 2000, @ReturnCondition = N'Хорошее', @RefundMethod = N'Карта',
        @Notes = N'Просрочка 3 дня, повреждение корпуса, удержано из залога',
        @LateFee = @LateFee OUTPUT, @DepositUsed = @DepositUsed OUTPUT, @DepositRefund = @DepositRefund OUTPUT;

    DELETE FROM @Items;
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst12, 7);
    EXEC dbo.sp_Rentals_Create
        @ClientID = @Client5, @EmployeeID = @EmpManager2,
        @RentalDate = '2026-10-01T10:00:00', @PlannedReturnDate = '2026-10-08',
        @DepositAmount = 4000, @Comment = N'Аренда трубы',
        @Items = @Items, @RentalID = @Rent5 OUTPUT;

    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent5, @Amount = 4200,
        @PaymentMethod = N'Перевод', @PaymentType = N'Аренда', @Comment = N'Оплата аренды', @PaymentID = @PaymentID OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent5, @Amount = 4000,
        @PaymentMethod = N'Перевод', @PaymentType = N'Залог', @Comment = N'Внесение залога', @PaymentID = @PaymentID OUTPUT;

    EXEC dbo.sp_Rentals_Return
        @RentalID = @Rent5, @ReturnDate = '2026-10-08', @EmployeeID = @EmpManager2,
        @DamageFee = 0, @ReturnCondition = N'Отличное', @RefundMethod = N'Перевод',
        @Notes = N'Возврат в срок',
        @LateFee = @LateFee OUTPUT, @DepositUsed = @DepositUsed OUTPUT, @DepositRefund = @DepositRefund OUTPUT;

    DELETE FROM @Items;
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst13, 7);
    EXEC dbo.sp_Rentals_Create
        @ClientID = @Client6, @EmployeeID = @EmpManager1,
        @RentalDate = '2026-10-10T12:00:00', @PlannedReturnDate = '2026-10-17',
        @DepositAmount = 3000, @Comment = N'Аренда флейты',
        @Items = @Items, @RentalID = @Rent6 OUTPUT;

    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent6, @Amount = 3150,
        @PaymentMethod = N'Карта', @PaymentType = N'Аренда', @Comment = N'Оплата аренды', @PaymentID = @PaymentID OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent6, @Amount = 3000,
        @PaymentMethod = N'Карта', @PaymentType = N'Залог', @Comment = N'Внесение залога', @PaymentID = @PaymentID OUTPUT;

    EXEC dbo.sp_Rentals_Return
        @RentalID = @Rent6, @ReturnDate = '2026-10-17', @EmployeeID = @EmpManager1,
        @DamageFee = 0, @ReturnCondition = N'Хорошее', @RefundMethod = N'Карта',
        @Notes = N'Возврат в срок',
        @LateFee = @LateFee OUTPUT, @DepositUsed = @DepositUsed OUTPUT, @DepositRefund = @DepositRefund OUTPUT;

    /* ========================================================
       АРЕНДА 7–11: АКТИВНЫЕ И ПРОСРОЧЕННЫЕ ДОГОВОРЫ
       ======================================================== */

    DELETE FROM @Items;
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst3, 16);
    EXEC dbo.sp_Rentals_Create
        @ClientID = @Client7, @EmployeeID = @EmpManager1,
        @RentalDate = '2026-10-20T10:00:00', @PlannedReturnDate = '2026-11-05',
        @DepositAmount = 6000, @Comment = N'Аренда электрогитары',
        @Items = @Items, @RentalID = @Rent7 OUTPUT;

    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent7, @Amount = 3000,
        @PaymentMethod = N'Наличные', @PaymentType = N'Аренда', @Comment = N'Частичная оплата аренды', @PaymentID = @PaymentID OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent7, @Amount = 6000,
        @PaymentMethod = N'Наличные', @PaymentType = N'Залог', @Comment = N'Внесение залога', @PaymentID = @PaymentID OUTPUT;

    DELETE FROM @Items;
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst4, 18);
    EXEC dbo.sp_Rentals_Create
        @ClientID = @Client8, @EmployeeID = @EmpManager2,
        @RentalDate = '2026-10-25T11:30:00', @PlannedReturnDate = '2026-11-10',
        @DepositAmount = 7000, @Comment = N'Аренда бас-гитары',
        @Items = @Items, @RentalID = @Rent8 OUTPUT;

    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent8, @Amount = 6000,
        @PaymentMethod = N'Перевод', @PaymentType = N'Аренда', @Comment = N'Частичная оплата аренды', @PaymentID = @PaymentID OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent8, @Amount = 7000,
        @PaymentMethod = N'Перевод', @PaymentType = N'Залог', @Comment = N'Внесение залога', @PaymentID = @PaymentID OUTPUT;

    DELETE FROM @Items;
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst10, 10);
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst14, 10);
    EXEC dbo.sp_Rentals_Create
        @ClientID = @Client9, @EmployeeID = @EmpManager1,
        @RentalDate = '2026-11-07T09:00:00', @PlannedReturnDate = '2026-11-17',
        @DepositAmount = 15000, @Comment = N'Аренда синтезатора и саксофона',
        @Items = @Items, @RentalID = @Rent9 OUTPUT;

    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent9, @Amount = 19000,
        @PaymentMethod = N'Карта', @PaymentType = N'Аренда', @Comment = N'Оплата аренды', @PaymentID = @PaymentID OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent9, @Amount = 15000,
        @PaymentMethod = N'Карта', @PaymentType = N'Залог', @Comment = N'Внесение залога', @PaymentID = @PaymentID OUTPUT;

    DELETE FROM @Items;
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst17, 20);
    EXEC dbo.sp_Rentals_Create
        @ClientID = @Client10, @EmployeeID = @EmpManager2,
        @RentalDate = '2026-11-05T15:00:00', @PlannedReturnDate = '2026-11-25',
        @DepositAmount = 12000, @Comment = N'Аренда электронной ударной установки',
        @Items = @Items, @RentalID = @Rent10 OUTPUT;

    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent10, @Amount = 18700,
        @PaymentMethod = N'Наличные', @PaymentType = N'Аренда', @Comment = N'Частичная оплата аренды', @PaymentID = @PaymentID OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent10, @Amount = 12000,
        @PaymentMethod = N'Наличные', @PaymentType = N'Залог', @Comment = N'Внесение залога', @PaymentID = @PaymentID OUTPUT;

    DELETE FROM @Items;
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst22, 20);
    EXEC dbo.sp_Rentals_Create
        @ClientID = @Client1, @EmployeeID = @EmpManager1,
        @RentalDate = '2026-11-10T10:00:00', @PlannedReturnDate = '2026-11-30',
        @DepositAmount = 8000, @Comment = N'Аренда скрипки',
        @Items = @Items, @RentalID = @Rent11 OUTPUT;

    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent11, @Amount = 18000,
        @PaymentMethod = N'Перевод', @PaymentType = N'Аренда', @Comment = N'Оплата аренды', @PaymentID = @PaymentID OUTPUT;
    EXEC dbo.sp_Rentals_AddPayment @RentalID = @Rent11, @Amount = 8000,
        @PaymentMethod = N'Перевод', @PaymentType = N'Залог', @Comment = N'Внесение залога', @PaymentID = @PaymentID OUTPUT;

    /* ========================================================
       АРЕНДА 12: ОТМЕНЁННЫЙ ДОГОВОР
       ======================================================== */

    DELETE FROM @Items;
    INSERT INTO @Items (InstrumentID, RentalDays) VALUES (@Inst23, 7);
    EXEC dbo.sp_Rentals_Create
        @ClientID = @Client2, @EmployeeID = @EmpManager2,
        @RentalDate = '2026-11-12T13:00:00', @PlannedReturnDate = '2026-11-19',
        @DepositAmount = 10000, @Comment = N'Предварительный заказ виолончели',
        @Items = @Items, @RentalID = @Rent12 OUTPUT;

    EXEC dbo.sp_Rentals_Cancel @RentalID = @Rent12, @Reason = N'Клиент отказался от аренды';

    /* ========================================================
       ПРОСРОЧЕННЫЕ ДОГОВОРЫ
       ======================================================== */

    UPDATE dbo.Rentals
    SET Status = N'Просрочена'
    WHERE RentalID IN (@Rent7, @Rent8);

    /* ========================================================
       ОБСЛУЖИВАНИЕ
       ======================================================== */

    EXEC dbo.sp_Maintenance_Create
        @InstrumentID = @Inst20, @StartDate = '2026-10-05',
        @Description = N'Регулировка клапанов и настройка',
        @Cost = 2000, @EmployeeID = @EmpTech, @MaintenanceID = @MaintenanceID OUTPUT;

    EXEC dbo.sp_Maintenance_Complete
        @MaintenanceID = @MaintenanceID, @EndDate = '2026-10-08',
        @Cost = 2000, @NewCondition = N'Хорошее';

    EXEC dbo.sp_Maintenance_Create
        @InstrumentID = @Inst11, @StartDate = '2026-11-12',
        @Description = N'Замена прокладки и чистка',
        @Cost = 1500, @EmployeeID = @EmpTech, @MaintenanceID = @MaintenanceID OUTPUT;

    /* ========================================================
       ПОСТАВКИ
       ======================================================== */

    EXEC dbo.sp_Supplies_Create
        @SupplierID = @Supplier1, @EmployeeID = @EmpDirector,
        @SupplyDate = '2024-03-15', @Comment = N'Поставка струнных инструментов',
        @SupplyID = @SupplyID OUTPUT;

    EXEC dbo.sp_Supplies_AddItem @SupplyID = @SupplyID, @InstrumentID = @Inst1,
        @PurchasePrice = 25000, @SupplyItemID = @SupplyItemID OUTPUT;
    EXEC dbo.sp_Supplies_AddItem @SupplyID = @SupplyID, @InstrumentID = @Inst2,
        @PurchasePrice = 75000, @SupplyItemID = @SupplyItemID OUTPUT;
    EXEC dbo.sp_Supplies_AddItem @SupplyID = @SupplyID, @InstrumentID = @Inst5,
        @PurchasePrice = 18000, @SupplyItemID = @SupplyItemID OUTPUT;

    EXEC dbo.sp_Supplies_Create
        @SupplierID = @Supplier2, @EmployeeID = @EmpDirector,
        @SupplyDate = '2024-09-12', @Comment = N'Поставка клавишных инструментов',
        @SupplyID = @SupplyID OUTPUT;

    EXEC dbo.sp_Supplies_AddItem @SupplyID = @SupplyID, @InstrumentID = @Inst6,
        @PurchasePrice = 65000, @SupplyItemID = @SupplyItemID OUTPUT;
    EXEC dbo.sp_Supplies_AddItem @SupplyID = @SupplyID, @InstrumentID = @Inst7,
        @PurchasePrice = 70000, @SupplyItemID = @SupplyItemID OUTPUT;
    EXEC dbo.sp_Supplies_AddItem @SupplyID = @SupplyID, @InstrumentID = @Inst8,
        @PurchasePrice = 60000, @SupplyItemID = @SupplyItemID OUTPUT;

    EXEC dbo.sp_Supplies_Create
        @SupplierID = @Supplier3, @EmployeeID = @EmpDirector,
        @SupplyDate = '2025-02-20', @Comment = N'Поставка духовых инструментов',
        @SupplyID = @SupplyID OUTPUT;

    EXEC dbo.sp_Supplies_AddItem @SupplyID = @SupplyID, @InstrumentID = @Inst12,
        @PurchasePrice = 30000, @SupplyItemID = @SupplyItemID OUTPUT;
    EXEC dbo.sp_Supplies_AddItem @SupplyID = @SupplyID, @InstrumentID = @Inst13,
        @PurchasePrice = 28000, @SupplyItemID = @SupplyItemID OUTPUT;
    EXEC dbo.sp_Supplies_AddItem @SupplyID = @SupplyID, @InstrumentID = @Inst14,
        @PurchasePrice = 55000, @SupplyItemID = @SupplyItemID OUTPUT;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

PRINT N'Демонстрационные данные загружены.';
GO
