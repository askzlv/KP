/*
    Проект: «Аренда музыкальных инструментов»
    Файл:   00_drop_database.sql
    Назначение: полное удаление учебной базы данных MusicRentalDB.
    ВНИМАНИЕ: все данные базы будут потеряны.
*/
USE master;
GO

IF DB_ID(N'MusicRentalDB') IS NOT NULL
BEGIN
    ALTER DATABASE MusicRentalDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE MusicRentalDB;
    PRINT N'База данных MusicRentalDB удалена.';
END
ELSE
    PRINT N'База данных MusicRentalDB не существует.';
GO
