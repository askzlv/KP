param(
    [switch]$RunTests,
    [switch]$NoPause,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$sqlDir      = Join-Path $projectRoot '02_База данных\sql'
$reportDir   = Join-Path $projectRoot '05_Отчёты'
$logPath     = Join-Path $reportDir 'install_log.txt'
$instance    = '.\SQLEXPRESS'

if (-not (Test-Path -LiteralPath $sqlDir)) {
    throw "Не найдена папка со SQL-скриптами: $sqlDir"
}

if (-not (Test-Path -LiteralPath $reportDir)) {
    New-Item -ItemType Directory -Path $reportDir | Out-Null
}

if (-not (Get-Command sqlcmd -ErrorAction SilentlyContinue)) {
    throw 'Не найден sqlcmd. Установите Microsoft SQL Server Command Line Utilities.'
}

$scripts = @(
    '00_drop_database.sql',
    '00_create_database.sql',
    '01_schema.sql',
    '02_functions.sql',
    '03_views.sql',
    '04_procedures.sql',
    '05_triggers.sql',
    '06_seed_data.sql',
    '09_app_schema.sql',
    '10_app_seed.sql',
    '11_role_model_5.sql'
)

if ($RunTests) {
    $scripts += '07_tests.sql'
}

Set-Content -LiteralPath $logPath -Value ("Установка MusicRentalDB — " + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -Encoding UTF8

function Write-Log {
    param([string]$Text)
    Add-Content -LiteralPath $logPath -Value $Text -Encoding UTF8
}

function Invoke-SqlScript {
    param(
        [string]$FileName,
        [switch]$PipeSeparated
    )

    $path = Join-Path $sqlDir $FileName
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Не найден скрипт: $path"
    }

    $scriptLog = Join-Path $env:TEMP ('musicrental_' + [IO.Path]::GetFileNameWithoutExtension($FileName) + '.log')
    $arguments = @(
        '-S', $instance,
        '-E',
        '-b',
        '-I',
        '-f', '65001',
        '-i', $path,
        '-o', $scriptLog
    )
    if ($PipeSeparated) {
        $arguments += @('-W', '-s', '|')
    }

    Write-Host ("  -> " + $FileName)
    & sqlcmd @arguments
    $exitCode = $LASTEXITCODE

    if (Test-Path -LiteralPath $scriptLog) {
        Get-Content -LiteralPath $scriptLog -Encoding UTF8 | ForEach-Object { Write-Log $_ }
    }

    if ($exitCode -ne 0) {
        throw "Ошибка при выполнении $FileName (код $exitCode). Подробности: $logPath"
    }
}

try {
    Write-Host 'Установка базы данных MusicRentalDB...'
    Write-Log ("Сервер: " + $instance)
    Write-Log ("Папка скриптов: " + $sqlDir)
    Write-Log ''

    $dbCheck = & sqlcmd -S $instance -E -h -1 -W -Q "SET NOCOUNT ON; SELECT DB_ID(N'MusicRentalDB');"
    $dbExists = ($dbCheck -join '').Trim() -notin @('', 'NULL')

    if ($dbExists) {
        if (-not $Force) {
            $answer = Read-Host 'База MusicRentalDB будет удалена и создана заново. Продолжить? (y/N)'
            if ($answer -notin @('y', 'Y', 'yes', 'YES', 'да', 'Да')) {
                throw 'Установка отменена пользователем.'
            }
        }

        $backupDir = Join-Path $reportDir 'backup'
        if (-not (Test-Path -LiteralPath $backupDir)) {
            New-Item -ItemType Directory -Path $backupDir | Out-Null
        }
        $backupPath = Join-Path $backupDir ('MusicRentalDB_before_install_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.bak')
        $backupSqlPath = $backupPath.Replace("'", "''")
        Write-Host ("  -> backup: " + $backupPath)
        & sqlcmd -S $instance -E -b -Q "BACKUP DATABASE MusicRentalDB TO DISK = N'$backupSqlPath' WITH INIT, COPY_ONLY, CHECKSUM;"
        if ($LASTEXITCODE -ne 0) {
            throw "Не удалось создать резервную копию базы: $backupPath"
        }
        Write-Log ("Резервная копия: " + $backupPath)
    }

    foreach ($script in $scripts) {
        $pipe = ($script -eq '07_tests.sql')
        Invoke-SqlScript -FileName $script -PipeSeparated:$pipe
    }

    if ($RunTests) {
        $testLog = Join-Path $env:TEMP 'musicrental_07_tests.log'
        $summaryLine = Get-Content -LiteralPath $testLog -Encoding UTF8 |
            Where-Object { $_ -match '^\d+\|\d+\|\d+$' } |
            Select-Object -Last 1

        if ($summaryLine) {
            $parts = $summaryLine.Split('|')
            $total = [int]$parts[0]
            $passed = [int]$parts[1]
            $failed = [int]$parts[2]
            Write-Log ''
            Write-Log ("Тесты: всего $total, успешно $passed, ошибок $failed")
            Write-Host ("Тесты: всего $total, успешно $passed, ошибок $failed")
            if ($failed -gt 0) {
                throw "Не пройдено тестов: $failed. Подробности: $logPath"
            }
        }
        else {
            throw "Не удалось прочитать итоги тестов. Подробности: $logPath"
        }
    }

    Write-Log ''
    Write-Log 'Установка завершена успешно.'
    Write-Host ''
    Write-Host 'Установка завершена успешно.'
    exit 0
}
catch {
    Write-Log ''
    Write-Log ('ОШИБКА: ' + $_.Exception.Message)
    Write-Host ''
    Write-Host ('ОШИБКА: ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
