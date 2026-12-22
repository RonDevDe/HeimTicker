# Baut HeimTicker für Windows und erzeugt den Installer (Inno Setup 6 muss installiert sein).
# Aufruf in PowerShell im Projektordner:  packaging\windows\build_windows.ps1
param([string]$InnoCompiler, [switch]$NoPub)

$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..\..")
$version = (Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value
if (-not (Test-Path windows)) { throw "windows\ fehlt - zuerst tool\bootstrap.ps1 ausführen" }

if (-not $InnoCompiler) {
  $InnoCompiler = @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe") |
    Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}
if (-not $InnoCompiler -or -not (Test-Path -LiteralPath $InnoCompiler -PathType Leaf)) {
  throw "Inno Setup 6 nicht gefunden. Installieren oder den Pfad zu ISCC.exe mit -InnoCompiler angeben."
}
$setup = Join-Path $PWD "dist\heimticker-$version-setup.exe"
if (Test-Path -LiteralPath $setup) { throw "Setup existiert bereits; vorhandene Datei vor neuem Build sichern." }
$buildArgs = @('build', 'windows', '--release')
if ($NoPub) { $buildArgs += '--no-pub' }
flutter @buildArgs
if ($LASTEXITCODE -ne 0) { throw "Flutter Windows: Exit $LASTEXITCODE" }
$app = 'build\windows\x64\runner\Release\tvlight.exe'
if (-not (Test-Path -LiteralPath $app -PathType Leaf)) { throw "Kompilierte x64-App fehlt: $app" }
New-Item -ItemType Directory -Force dist | Out-Null
& $InnoCompiler "/DAppVersion=$version" packaging\windows\heimticker.iss
if ($LASTEXITCODE -ne 0) { throw "Inno Setup: Exit $LASTEXITCODE" }
if (-not (Test-Path -LiteralPath $setup -PathType Leaf)) { throw "Setup fehlt: $setup" }
Get-FileHash -LiteralPath $setup -Algorithm SHA256
Write-Host ""
Write-Host "Installer: dist\heimticker-$version-setup.exe"
Write-Host "Installieren:   dist\heimticker-$version-setup.exe /SILENT"
Write-Host "Deinstallieren: & `"`$env:ProgramFiles\HeimTicker\unins000.exe`" /SILENT"
