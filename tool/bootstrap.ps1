# Windows: Plattform-Ordner erzeugen (einmal nach dem Entpacken, in PowerShell im Projektordner).
param([switch]$Offline)
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) { throw "Flutter fehlt - siehe Installationsanleitung, Abschnitt 1." }
# Interne Kennung bleibt tvlight (Updates, Datenordner); angezeigt wird „HeimTicker“.
$lock = [IO.File]::ReadAllBytes((Resolve-Path 'pubspec.lock'))
try {
  flutter create --no-pub --org de.tvlight --project-name tvlight --platforms=windows .
  if ($LASTEXITCODE -ne 0) { throw "Windows-Runner: Exit $LASTEXITCODE" }
} finally {
  [IO.File]::WriteAllBytes((Join-Path $PWD 'pubspec.lock'), $lock)
}
# App-Symbol und Anzeigenamen (Task-Manager, Dateieigenschaften)
Copy-Item -Force platform_overlay\windows\runner\resources\app_icon.ico windows\runner\resources\app_icon.ico
$rc = "windows\runner\Runner.rc"
$utf8 = New-Object System.Text.UTF8Encoding $false   # ohne BOM, wie von flutter create angelegt
[IO.File]::WriteAllText((Resolve-Path $rc), ((Get-Content $rc -Raw) -replace '"FileDescription", "[^"]*"', '"FileDescription", "HeimTicker"'), $utf8)
# ProductName/CompanyName bleiben: daraus bildet Windows den Datenordner (sonst wären bisherige Daten weg).
$main = "windows\runner\main.cpp"
[IO.File]::WriteAllText((Resolve-Path $main), ((Get-Content $main -Raw) -replace 'window.Create\(L"[^"]*"', 'window.Create(L"HeimTicker"'), $utf8)
Remove-Item -ErrorAction SilentlyContinue test\widget_test.dart
if ($Offline) { flutter --no-version-check pub get --offline --enforce-lockfile }
else { flutter pub get --enforce-lockfile }
if ($LASTEXITCODE -ne 0) { throw "Dependency-Auflösung: Exit $LASTEXITCODE" }
Write-Host "Fertig. Weiter mit: packaging\windows\build_windows.ps1"
