param(
    [string]$Server = '.\SQLEXPRESS',
    [string]$Database = 'MusicRentalDB',
    [string]$OutputDir
)

$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $OutputDir) {
    $OutputDir = Join-Path $projectRoot '05_Отчёты\csv'
}

if ($Database -notmatch '^[A-Za-z0-9_]+$') {
    throw "Недопустимое имя базы данных: $Database"
}

if (-not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir | Out-Null
}

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$exportDir = Join-Path $OutputDir ("export_" + $stamp)
New-Item -ItemType Directory -Path $exportDir | Out-Null

$logPath = Join-Path $exportDir 'export_log.txt'
$manifestPath = Join-Path $exportDir 'manifest.csv'

function Write-Log {
    param([string]$Text)
    $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $Text
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
    Write-Host $Text
}

function ConvertTo-CsvValue {
    param($Value)

    if ($null -eq $Value -or $Value -is [DBNull]) {
        return $null
    }
    if ($Value -is [byte[]]) {
        return '0x' + [BitConverter]::ToString($Value).Replace('-', '')
    }
    if ($Value -is [datetime]) {
        return $Value.ToString('yyyy-MM-dd HH:mm:ss')
    }
    return $Value
}

function Get-SafeFileName {
    param([string]$Name)
    return ($Name -replace '[\\/:*?"<>|]', '_')
}

Write-Log ("Экспорт " + $Database + " на " + $Server)
Write-Log ("Каталог экспорта: " + $exportDir)
Write-Log 'Служебные таблицы Users и AuditLog экспортируются через представления vw_Users и vw_AuditLog.'

$connectionString = "Data Source=$Server;Initial Catalog=$Database;Integrated Security=True;Application Name=MusicRentalDB CSV Export;"
$connection = New-Object System.Data.SqlClient.SqlConnection($connectionString)
$connection.Open()

try {
    $objectsCommand = $connection.CreateCommand()
    $objectsCommand.CommandText = @"
SELECT
    s.name AS SchemaName,
    o.name AS ObjectName,
    CASE WHEN o.type = 'U' THEN 'TABLE' ELSE 'VIEW' END AS ObjectType
FROM sys.objects AS o
INNER JOIN sys.schemas AS s ON s.schema_id = o.schema_id
WHERE o.type IN ('U', 'V')
  AND o.is_ms_shipped = 0
  AND NOT (o.type = 'U' AND o.name IN (N'Users', N'AuditLog'))
ORDER BY
    CASE WHEN o.type = 'U' THEN 0 ELSE 1 END,
    s.name,
    o.name;
"@
    $objectsCommand.CommandTimeout = 0
    $reader = $objectsCommand.ExecuteReader()
    $objects = @()
    while ($reader.Read()) {
        $objects += [pscustomobject]@{
            SchemaName = $reader.GetString(0)
            ObjectName = $reader.GetString(1)
            ObjectType = $reader.GetString(2)
        }
    }
    $reader.Close()
    $objectsCommand.Dispose()

    $manifest = @()
    $totalRows = 0

    foreach ($object in $objects) {
        $fullName = '[' + $object.SchemaName + '].[' + $object.ObjectName + ']'
        $fileName = Get-SafeFileName ($object.SchemaName + '.' + $object.ObjectName + '.csv')
        $filePath = Join-Path $exportDir $fileName

        $dataCommand = $connection.CreateCommand()
        $dataCommand.CommandText = "SELECT * FROM $fullName;"
        $dataCommand.CommandTimeout = 0

        $adapter = New-Object System.Data.SqlClient.SqlDataAdapter($dataCommand)
        $table = New-Object System.Data.DataTable
        [void]$adapter.Fill($table)
        $adapter.Dispose()
        $dataCommand.Dispose()

        if ($table.Rows.Count -eq 0) {
            $header = ($table.Columns | ForEach-Object {
                '"' + $_.ColumnName.Replace('"', '""') + '"'
            }) -join ','
            Set-Content -LiteralPath $filePath -Value $header -Encoding UTF8
        }
        else {
            $rows = foreach ($row in $table.Rows) {
                $values = [ordered]@{}
                foreach ($column in $table.Columns) {
                    $values[$column.ColumnName] = ConvertTo-CsvValue $row[$column]
                }
                [pscustomobject]$values
            }
            $rows | Export-Csv -LiteralPath $filePath -NoTypeInformation -Encoding UTF8
        }

        $fileInfo = Get-Item -LiteralPath $filePath
        $manifest += [pscustomobject]@{
            ObjectType = $object.ObjectType
            SchemaName = $object.SchemaName
            ObjectName = $object.ObjectName
            RowCount   = $table.Rows.Count
            FileName   = $fileName
            SizeBytes  = $fileInfo.Length
        }
        $totalRows += $table.Rows.Count
        Write-Log ("  " + $object.ObjectType + " " + $object.SchemaName + "." + $object.ObjectName + ": " + $table.Rows.Count + " строк")
    }

    $manifest | Export-Csv -LiteralPath $manifestPath -NoTypeInformation -Encoding UTF8

    Write-Log ("Экспортировано объектов: " + $objects.Count)
    Write-Log ("Экспортировано строк: " + $totalRows)
    Write-Log ("Манифест: " + $manifestPath)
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
