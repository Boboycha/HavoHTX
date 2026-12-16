# Сборка портативного релиза HavoHTX: Release Win64 → dist\HavoHTX-<версия>-win64.zip
# Запуск:  powershell -ExecutionPolicy Bypass -File Packaging\make-release.ps1 [-Version 1.0.0]
param(
  [string]$Version = '1.0.0',
  [string]$Studio = 'D:\Progs\Embarcadero\Studio\37.0'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$name = "HavoHTX-$Version-win64"
$dist = Join-Path $root 'dist'
$stage = Join-Path $dist $name
$zip = Join-Path $dist "$name.zip"

# 1. Полная сборка (пересобирает и .res со сведениями о версии)
& cmd /c "call `"$Studio\bin\rsvars.bat`" && msbuild `"$root\HavoHTX.dproj`" /t:Build /p:Config=Release /p:Platform=Win64 /v:minimal /nologo"
if ($LASTEXITCODE -ne 0) { throw "Сборка не удалась ($LASTEXITCODE)" }

# 2. Состав: программа, Skia (без неё не запустится), README, лицензия
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item (Join-Path $root 'Win64\Release\HavoHTX.exe') $stage
Copy-Item (Join-Path $Studio 'Redist\win64\sk4d.dll') $stage
Copy-Item (Join-Path $PSScriptRoot 'README.txt') $stage
Copy-Item (Join-Path $root 'LICENSE') (Join-Path $stage 'LICENSE.txt')

# 3. Архив: внутри — папка с именем релиза
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path $stage -DestinationPath $zip -CompressionLevel Optimal

$exe = Get-Item (Join-Path $stage 'HavoHTX.exe')
"Готово: $zip ({0:N1} МБ), версия exe {1}" -f ((Get-Item $zip).Length / 1MB), $exe.VersionInfo.FileVersion
