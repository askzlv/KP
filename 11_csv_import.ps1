param(
    [string]$Server = '.\SQLEXPRESS',
    [string]$Database = 'MusicRentalDB',
    [string]$CsvPath,
    [switch]$Commit
)

$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $CsvPath) {
    $CsvPath = Join-Path $projectRoot '02_База данных\csv\clients_import.csv'
}

if ($Database -notmatch '^[A-Za-z0-9_]+$') {
    throw "Недопустимое имя базы данных: $Database"
}
if (-not (Test-Path -LiteralPath $CsvPath)) {
    throw "Не найден CSV-файл: $CsvPath"
}

$reportDir = Join-Path $projectRoot '05_Отчёты\csv'
if (-not (Test-Path -LiteralPath $reportDir)) {
    New-Item -ItemType Directory -Path $reportDir | Out-Null
}
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$logPath = Join-Path $reportDir ("import_" + $stamp + ".log")

function Write-Log {
    param([string]$Text)
    $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $Text
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
    Write-Host $Text
}

function Get-CsvValue {
    param(
        $Row,
        [string]$Column
    )

    $value = $Row.$Column
    if ($null -eq $value) {
        return [DBNull]::Value
    }
    if ([string]::IsNullOrWhiteSpace([string]$value)) {
        return [DBNull]::Value
    }
    return ([string]$value).Trim()
}

Write-Log ("Импорт клиентов из " + $CsvPath)
Write-Log ("База данных: " + $Database + " на " + $Server)

$rows = @(Import-Csv -LiteralPath $CsvPath -Encoding UTF8)
if ($rows.Count -eq 0) {
    throw 'CSV-файл не содержит строк для импорта.'
}

$connectionString = "Data Source=$Server;Initial Catalog=$Database;Integrated Security=True;Application Name=MusicRentalDB CSV Import;"
$connection = New-Object System.Data.SqlClient.SqlConnection($connectionString)
$connection.Open()
$transaction = $connection.BeginTransaction()

try {
    $imported = @()

    foreach ($row in $rows) {
        $lastName = Get-CsvValue -Row $row -Column 'LastName'
        $firstName = Get-CsvValue -Row $row -Column 'FirstName'
        $middleName = Get-CsvValue -Row $row -Column 'MiddleName'
        $birthDate = Get-CsvValue -Row $row -Column 'BirthDate'
        $phone = Get-CsvValue -Row $row -Column 'Phone'
        $email = Get-CsvValue -Row $row -Column 'Email'
        $passportSeries = Get-CsvValue -Row $row -Column 'PassportSeries'
        $passportNumber = Get-CsvValue -Row $row -Column 'PassportNumber'
        $address = Get-CsvValue -Row $row -Column 'Address'

        $command = $connection.CreateCommand()
        $command.Transaction = $transaction
        $command.CommandType = [System.Data.CommandType]::StoredProcedure
        $command.CommandText = 'dbo.sp_Clients_Insert'
        $command.CommandTimeout = 0

        [void]$command.Parameters.Add('@LastName', [System.Data.SqlDbType]::NVarChar, 50)
        [void]$command.Parameters.Add('@FirstName', [System.Data.SqlDbType]::NVarChar, 50)
        [void]$command.Parameters.Add('@MiddleName', [System.Data.SqlDbType]::NVarChar, 50)
        [void]$command.Parameters.Add('@BirthDate', [System.Data.SqlDbType]::Date)
        [void]$command.Parameters.Add('@Phone', [System.Data.SqlDbType]::NVarChar, 20)
        [void]$command.Parameters.Add('@Email', [System.Data.SqlDbType]::NVarChar, 100)
        [void]$command.Parameters.Add('@PassportSeries', [System.Data.SqlDbType]::Char, 4)
        [void]$command.Parameters.Add('@PassportNumber', [System.Data.SqlDbType]::Char, 6)
        [void]$command.Parameters.Add('@Address', [System.Data.SqlDbType]::NVarChar, 200)
        $clientIdParameter = $command.Parameters.Add('@ClientID', [System.Data.SqlDbType]::Int)
        $clientIdParameter.Direction = [System.Data.ParameterDirection]::Output

        $command.Parameters['@LastName'].Value = $lastName
        $command.Parameters['@FirstName'].Value = $firstName
        $command.Parameters['@MiddleName'].Value = $middleName
        $command.Parameters['@BirthDate'].Value = $birthDate
        $command.Parameters['@Phone'].Value = $phone
        $command.Parameters['@Email'].Value = $email
        $command.Parameters['@PassportSeries'].Value = $passportSeries
        $command.Parameters['@PassportNumber'].Value = $passportNumber
        $command.Parameters['@Address'].Value = $address

        [void]$command.ExecuteNonQuery()
        $newId = [int]$clientIdParameter.Value
        $imported += $newId
        Write-Log ("  Строка добавлена: ClientID=" + $newId + ", " + $lastName + " " + $firstName)
        $command.Dispose()
    }

    $idList = $imported -join ','
    $checkCommand = $connection.CreateCommand()
    $checkCommand.Transaction = $transaction
    $checkCommand.CommandText = "SELECT ClientID, LastName, FirstName, Phone, Email FROM dbo.Clients WHERE ClientID IN (" + $idList + ") ORDER BY ClientID;"
    $reader = $checkCommand.ExecuteReader()
    $verified = @()
    while ($reader.Read()) {
        $verified += [pscustomobject]@{
            ClientID  = $reader.GetInt32(0)
            LastName  = $reader.GetString(1)
            FirstName = $reader.GetString(2)
            Phone     = $reader.GetString(3)
            Email     = if ($reader.IsDBNull(4)) { '' } else { $reader.GetString(4) }
        }
    }
    $reader.Close()
    $checkCommand.Dispose()

    $verified | Format-Table -AutoSize | Out-String | ForEach-Object { Write-Log $_ }
    Write-Log ("Добавлено строк: " + $imported.Count)

    if ($Commit) {
        $transaction.Commit()
        Write-Log 'Транзакция зафиксирована. Данные сохранены в базе.'
    }
    else {
        $transaction.Rollback()
        Write-Log 'Транзакция откатана. Данные в базе не изменены (используйте -Commit для сохранения).'
    }

    Write-Log ("Журнал: " + $logPath)
    exit 0
}
catch {
    try {
        if ($transaction.Connection) {
            $transaction.Rollback()
        }
    }
    catch {
        Write-Log ('ОШИБКА отката: ' + $_.Exception.Message)
    }
    Write-Log ('ОШИБКА импорта: ' + $_.Exception.Message)
    exit 1
}
finally {
    if ($connection) {
        $connection.Close()
        $connection.Dispose()
    }
}
