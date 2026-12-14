/*
    Проект: «Аренда музыкальных инструментов»
    Файл:   00_create_database.sql
    Назначение: создание учебной базы данных и настройка параметров.
*/
USE master;
GO

IF DB_ID(N'MusicRentalDB') IS NULL
BEGIN
    CREATE DATABASE MusicRentalDB;
    PRINT N'База данных MusicRentalDB создана.';
END
ELSE
    PRINT N'База данных MusicRentalDB уже существует.';
GO

ALTER DATABASE MusicRentalDB SET RECOVERY FULL;
ALTER DATABASE MusicRentalDB SET AUTO_CREATE_STATISTICS ON;
ALTER DATABASE MusicRentalDB SET AUTO_UPDATE_STATISTICS ON;
GO

ALTER DATABASE MusicRentalDB SET COMPATIBILITY_LEVEL = 160;
GO

USE MusicRentalDB;
GO

PRINT N'Текущая база данных: ' + DB_NAME();
PRINT N'Уровень совместимости: ' + CAST(DATABASEPROPERTYEX(DB_NAME(), 'CompatibilityLevel') AS NVARCHAR(10));
GO
