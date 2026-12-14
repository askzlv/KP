param(
    [string]$Server = '.\SQLEXPRESS',
    [string]$Database = 'MusicRentalDB',
    [string]$BackupDir,
    [switch]$VerifyRestore
)

$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $BackupDir) {
    $BackupDir = Join-Path $projectRoot '05_Отчёты\backup'
}

if (-not (Test-Path -LiteralPath $BackupDir)) {
    New-Item -ItemType Directory -Path $BackupDir | Out-Null
}

if ($Database -notmatch '^[A-Za-z0-9_]+$') {
    throw "Недопустимое имя базы данных: $Database"
}

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$backupPath = Join-Path $BackupDir ("{0}_{1}.bak" -f $Database, $stamp)
$logPath = Join-Path $BackupDir ("backup_{0}.log" -f $stamp)
$restoreDatabase = $Database + '_RestoreTest'
$restoreMdf = Join-Path $BackupDir ($restoreDatabase + '.mdf')
$restoreLdf = Join-Path $BackupDir ($restoreDatabase + '_log.ldf')

function Write-Log {
    param([string]$Text)
    $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $Text
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
    Write-Host $Text
}

function New-MasterConnection {
    $connectionString = "Data Source=$Server;Initial Catalog=master;Integrated Security=True;Application Name=MusicRentalDB Backup;"
    $connection = New-Object System.Data.SqlClient.SqlConnection($connectionString)
    $connection.Open()
    return $connection
}

function Invoke-NonQuery {
    param(
        [System.Data.SqlClient.SqlConnection]$Connection,
        [string]$Query,
        [string]$Description
    )

    try {
        $command = $Connection.CreateCommand()
        $command.CommandText = $Query
        $command.CommandTimeout = 0
        [void]$command.ExecuteNonQuery()
        $command.Dispose()
        Write-Log ("OK: " + $Description)
    }
    catch {
        throw ("{0}: {1}" -f $Description, $_.Exception.Message)
    }
}

function Get-Scalar {
    param(
        [string]$DatabaseName,
        [string]$Query
    )

    $connectionString = "Data Source=$Server;Initial Catalog=$DatabaseName;Integrated Security=True;Application Name=MusicRentalDB Backup;"
    $connection = New-Object System.Data.SqlClient.SqlConnection($connectionString)
    $connection.Open()
    try {
        $command = $connection.CreateCommand()
        $command.CommandText = $Query
        $command.CommandTimeout = 0
        $value = $command.ExecuteScalar()
        $command.Dispose()
        return $value
    }
    finally {
        $connection.Close()
        $connection.Dispose()
    }
}

function Remove-RestoreDatabase {
    param([System.Data.SqlClient.SqlConnection]$Connection)

    $dropQuery = @"
IF DB_ID(N'$restoreDatabase') IS NOT NULL
BEGIN
    ALTER DATABASE [$restoreDatabase] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE [$restoreDatabase];
END;
"@
    try {
        Invoke-NonQuery -Connection $Connection -Query $dropQuery -Description ("Удаление тестовой БД " + $restoreDatabase)
    }
    catch {
        Write-Log ("ПРЕДУПРЕЖДЕНИЕ: " + $_.Exception.Message)
    }
}

Write-Log ("Резервное копирование " + $Database + " на " + $Server)
Write-Log ("Каталог резервных копий: " + $BackupDir)

$connection = New-MasterConnection

try {
    $escapedBackup = $backupPath.Replace("'", "''")
    $backupQuery = @"
BACKUP DATABASE [$Database]
TO DISK = N'$escapedBackup'
WITH INIT, CHECKSUM, STATS = 10;
"@
    Invoke-NonQuery -Connection $connection -Query $backupQuery -Description 'BACKUP DATABASE'

    if (-not (Test-Path -LiteralPath $backupPath)) {
        throw "Файл резервной копии не создан: $backupPath"
    }

    $backupFile = Get-Item -LiteralPath $backupPath
    Write-Log ("Файл: " + $backupFile.FullName)
    Write-Log ("Размер: " + [math]::Round($backupFile.Length / 1MB, 2) + " МБ")

    $verifyQuery = @"
RESTORE VERIFYONLY
FROM DISK = N'$escapedBackup'
WITH CHECKSUM;
"@
    Invoke-NonQuery -Connection $connection -Query $verifyQuery -Description 'RESTORE VERIFYONLY'

    if ($VerifyRestore) {
        Write-Log ("Проверка восстановления в " + $restoreDatabase)

        Remove-RestoreDatabase -Connection $connection
        Remove-Item -LiteralPath $restoreMdf, $restoreLdf -Force -ErrorAction SilentlyContinue

        $fileListQuery = @"
RESTORE FILELISTONLY
FROM DISK = N'$escapedBackup';
"@
        $command = $connection.CreateCommand()
        $command.CommandText = $fileListQuery
        $command.CommandTimeout = 0
        $reader = $command.ExecuteReader()
        $files = @()
        while ($reader.Read()) {
            $files += [pscustomobject]@{
                LogicalName = $reader.GetString(0)
                FileType    = $reader.GetString(2)
            }
        }
        $reader.Close()
        $command.Dispose()

        $dataFile = $files | Where-Object { $_.FileType -eq 'D' } | Select-Object -First 1
        $logFile = $files | Where-Object { $_.FileType -eq 'L' } | Select-Object -First 1
        if (-not $dataFile -or -not $logFile) {
            throw 'Не удалось определить логические файлы резервной копии.'
        }

        $escapedMdf = $restoreMdf.Replace("'", "''")
        $escapedLdf = $restoreLdf.Replace("'", "''")
        $restoreQuery = @"
RESTORE DATABASE [$restoreDatabase]
FROM DISK = N'$escapedBackup'
WITH
    MOVE N'$($dataFile.LogicalName)' TO N'$escapedMdf',
    MOVE N'$($logFile.LogicalName)' TO N'$escapedLdf',
    REPLACE,
    RECOVERY;
"@
        Invoke-NonQuery -Connection $connection -Query $restoreQuery -Description ('RESTORE DATABASE ' + $restoreDatabase)

        $tablesCount = Get-Scalar -DatabaseName $restoreDatabase -Query 'SELECT COUNT(*) FROM sys.tables;'
        $rentalsCount = Get-Scalar -DatabaseName $restoreDatabase -Query 'SELECT COUNT(*) FROM dbo.Rentals;'
        Write-Log ("Восстановлено таблиц: " + $tablesCount)
        Write-Log ("Восстановлено договоров: " + $rentalsCount)

        Remove-RestoreDatabase -Connection $connection
        Remove-Item -LiteralPath $restoreMdf, $restoreLdf -Force -ErrorAction SilentlyContinue
    }

    Write-Log 'Резервное копирование завершено успешно.'
    Write-Log ("Журнал: " + $logPath)
    exit 0
}
catch {
    Write-Log ('ОШИБКА: ' + $_.Exception.Message)
    exit 1
}
finally {
    if ($connection) {
        $connection.Close()
        $connection.Dispose()
    }
}
