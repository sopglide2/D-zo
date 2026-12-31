# Actualiza el puente de la laptop de caja (Windows) sin tocar config.json, red ni impresoras.
# PowerShell como administrador:
#   irm https://raw.githubusercontent.com/sopglide2/d-zo/main/puente/actualizar-windows.ps1 | iex
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$RAMA = if ($env:DOZO_RAMA) { $env:DOZO_RAMA } else { 'main' }
$RAW  = "https://raw.githubusercontent.com/sopglide2/d-zo/$RAMA/puente"
$DIR  = 'C:\DOZO\puente'
if (-not (Test-Path "$DIR\config.json")) { Write-Host "No encuentro $DIR\config.json" -ForegroundColor Red; return }

foreach ($f in 'puente.js','ticket.js') {
  Invoke-WebRequest "$RAW/$f" -OutFile "$DIR\$f.nuevo" -UseBasicParsing
  Move-Item "$DIR\$f.nuevo" "$DIR\$f" -Force
}
# el arranque escondido (Puente DOZO.vbs) vuelve a abrir el puente solo en unos segundos
Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like '*puente.js*' } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep 10
if (Test-Path "$DIR\puente.log") { Get-Content "$DIR\puente.log" -Tail 3 }
Write-Host "Listo: puente actualizado." -ForegroundColor Green
