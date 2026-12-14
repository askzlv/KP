param(
    [ValidateSet("debug", "release")]
    [string]$Mode = "debug"
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [Text.Encoding]::UTF8

$project = $PSScriptRoot
$tempRoot = Join-Path $env:LOCALAPPDATA "Temp\musicrental_mobile_build"
$flutter = "C:\flutter\bin\flutter.bat"
if (-not (Test-Path -LiteralPath $flutter)) {
    $flutter = "flutter"
}
$apkName = if ($Mode -eq "release") { "app-release.apk" } else { "app-debug.apk" }

Write-Host "Flutter не умеет собирать APK из пути с кириллицей." -ForegroundColor Yellow
Write-Host "Копирую проект во временную папку: $tempRoot" -ForegroundColor Yellow

if (Test-Path -LiteralPath $tempRoot) {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}

robocopy $project $tempRoot /E /XD build .dart_tool .gradle /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -gt 7) {
    throw "Не удалось скопировать проект (robocopy exit code $LASTEXITCODE)."
}

Push-Location $tempRoot
try {
    & $flutter pub get
    if ($LASTEXITCODE -ne 0) { throw "flutter pub get завершился с ошибкой." }

    & $flutter build apk "--$Mode"
    if ($LASTEXITCODE -ne 0) { throw "flutter build apk завершился с ошибкой." }

    $builtApk = Join-Path $tempRoot "build\app\outputs\flutter-apk\$apkName"
    if (-not (Test-Path -LiteralPath $builtApk)) {
        throw "APK не найден: $builtApk"
    }

    $outDir = Join-Path $project "build\app\outputs\flutter-apk"
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
    Copy-Item -LiteralPath $builtApk -Destination (Join-Path $outDir $apkName) -Force
    Write-Host "Готово: $(Join-Path $outDir $apkName)" -ForegroundColor Green
}
finally {
    Pop-Location
}
