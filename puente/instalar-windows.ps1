# Instala el puente de impresión DŌZO en una laptop Windows nueva (reemplazo de la Surface de caja).
# Uso: abrir PowerShell COMO ADMINISTRADOR y pegar:
#   irm https://raw.githubusercontent.com/sopglide2/d-zo/claude/project-thread-9rslck/puente/instalar-windows.ps1 | iex
# - Equipo con nombre propio "Laptop caja (Windows)" (la Surface no se toca).
# - Node.js propio en C:\DOZO\node (no hace falta instalar nada más).
# - Caja: Epson por USB. Cocina y barra: impresoras de red (puerto 9100), se buscan solas.
# - Arranca solo y escondido al prender la laptop.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'

$NOMBRE = 'Laptop caja (Windows)'
$RAMA   = 'claude/project-thread-9rslck'
$BASE   = 'C:\DOZO'
$DIR    = "$BASE\puente"
$NODEV  = 'v22.12.0'
$RAW    = "https://raw.githubusercontent.com/sopglide2/d-zo/$RAMA/puente"

Write-Host "== Puente DOZO para Windows ==" -ForegroundColor Cyan

# 1) Node.js propio
New-Item -ItemType Directory -Force -Path $DIR | Out-Null
$NODE = "$BASE\node\node.exe"
if (-not (Test-Path $NODE)) {
  Write-Host "Bajando Node.js..."
  $zip = "$env:TEMP\dozo-node.zip"
  Invoke-WebRequest "https://nodejs.org/dist/$NODEV/node-$NODEV-win-x64.zip" -OutFile $zip -UseBasicParsing
  Expand-Archive $zip -DestinationPath "$env:TEMP\dozo-node" -Force
  if (Test-Path "$BASE\node") { Remove-Item "$BASE\node" -Recurse -Force }
  Move-Item "$env:TEMP\dozo-node\node-$NODEV-win-x64" "$BASE\node"
  Remove-Item $zip -Force; Remove-Item "$env:TEMP\dozo-node" -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ("Node.js: " + (& $NODE -v))

# 2) Parar puentes viejos de esta laptop
Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like '*puente.js*' } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

# 3) Archivos del puente
foreach ($f in 'puente.js','ticket.js','package.json','config.ejemplo.json','imprimir-raw.ps1') {
  Invoke-WebRequest "$RAW/$f" -OutFile "$DIR\$f" -UseBasicParsing
}
Write-Host "Archivos listos en $DIR"

# 4) Impresora de caja (Epson USB)
# 1ro la cola del driver de Epson (cualquier puerto, ej. TMUSB001); si no hay, la DOZO_CAJA propia
$caja = Get-Printer | Where-Object { $_.Name -match 'EPSON|TM-T' } | Select-Object -First 1
if (-not $caja) {
  # puerto USB que Windows describe como Epson (USB001 puede ser de otra impresora)
  $port = Get-PrinterPort | Where-Object { $_.Name -like 'USB*' -and $_.Description -match 'EPSON|TM-T' } | Select-Object -Last 1
  if (-not $port) {
    Write-Host ""
    Write-Host "!! No encuentro la Epson por USB. Conectala, prendela, espera 1 minuto y vuelve a pegar el comando." -ForegroundColor Red
    return
  }
  Write-Host "Usando la Epson en $($port.Name)..."
  try { Add-PrinterDriver -Name 'Generic / Text Only' } catch {}
  if (Get-Printer -Name 'DOZO_CAJA' -ErrorAction SilentlyContinue) { Set-Printer -Name 'DOZO_CAJA' -PortName $port.Name }
  else { Add-Printer -Name 'DOZO_CAJA' -DriverName 'Generic / Text Only' -PortName $port.Name }
  $caja = Get-Printer -Name 'DOZO_CAJA'
}
Write-Host "Caja: $($caja.Name) ($($caja.PortName))"
Get-PrintJob -PrinterName $caja.Name -ErrorAction SilentlyContinue | Remove-PrintJob -ErrorAction SilentlyContinue

# 5) Cocina y barra: impresoras de red (puerto 9100), cada una en su red
#    Barra 192.168.3.200 · Cocina 192.168.1.100 (se pueden cambiar con $env:DOZO_BARRA / $env:DOZO_COCINA)
$barra  = if ($env:DOZO_BARRA)  { $env:DOZO_BARRA }  else { '192.168.3.200' }
$cocina = if ($env:DOZO_COCINA) { $env:DOZO_COCINA } else { '192.168.1.100' }
# La laptop recibe una direccion extra en cada red de impresora (sin tocar su internet).
# Deshacer: Get-NetIPAddress -IPAddress 192.168.*.237 | Remove-NetIPAddress -Confirm:$false
# Prefiere el CABLE (si esta enchufado); si no, la red que tiene internet.
$cable = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -match '802\.3' } | Select-Object -First 1
$ruta = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1
$origen = @{}
$ifx = if ($cable) { $cable.ifIndex } elseif ($ruta) { $ruta.InterfaceIndex } else { $null }
if ($ifx) {
  $alias = (Get-NetAdapter -InterfaceIndex $ifx).Name
  Write-Host "Red de la laptop: $alias"
  if ((Get-NetIPInterface -InterfaceIndex $ifx -AddressFamily IPv4).Dhcp -eq 'Enabled') {
    netsh interface ipv4 set interface "$alias" dhcpstaticipcoexistence=enabled | Out-Null
  }
  foreach ($ip in @($barra, $cocina)) {
    $net = ($ip -split '\.')[0..2] -join '.'
    $mia = Get-NetIPAddress -InterfaceIndex $ifx -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -like "$net.*" } | Select-Object -First 1
    if ($mia -and -not $mia.SkipAsSource) { continue }   # ya esta en esa red: nada que hacer
    $extra = "$net.237"
    if (-not $mia) {
      try { New-NetIPAddress -InterfaceIndex $ifx -IPAddress $extra -PrefixLength 24 -SkipAsSource $true -ErrorAction Stop | Out-Null; Write-Host "Agregada $extra" }
      catch { Write-Host "!! No se pudo agregar $extra : $($_.Exception.Message)" -ForegroundColor Red; continue }
      Start-Sleep 3
    } else { $extra = $mia.IPAddress }
    $origen[$ip] = $extra
  }
}
Write-Host "Cocina: $cocina · Barra: $barra"

# 6) config.json
$cfg = Get-Content "$DIR\config.ejemplo.json" -Raw | ConvertFrom-Json
$cfg.nombre = $NOMBRE
$imp = [ordered]@{ caja = [ordered]@{ tipo = 'windows'; nombre = $caja.Name } }
if ($cocina) { $imp.cocina = [ordered]@{ tipo = 'red'; ip = $cocina; copiasComanda = 1 }; if ($origen[$cocina]) { $imp.cocina.origen = $origen[$cocina] } }
if ($barra)  { $imp.barra  = [ordered]@{ tipo = 'red'; ip = $barra }; if ($origen[$barra]) { $imp.barra.origen = $origen[$barra] } }
$cfg.impresoras = $imp
[IO.File]::WriteAllText("$DIR\config.json", ($cfg | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))

# 7) Pruebas: un ticket en cada impresora
Push-Location $DIR
foreach ($a in 'caja','cocina','barra') {
  & $NODE puente.js --prueba $a
  if ($LASTEXITCODE -ne 0) { Write-Host "!! La prueba de $a no salio." -ForegroundColor Red }
}
Pop-Location

# 8) Un solo puente, escondido, con arranque automatico
$bat = "$DIR\iniciar-dozo.bat"
@"
@echo off
cd /d "$DIR"
:loop
"$NODE" puente.js
timeout /t 5 /nobreak >nul
goto loop
"@ | Set-Content -Path $bat -Encoding ASCII
$startup = [Environment]::GetFolderPath('Startup')
Remove-Item "$startup\Puente DOZO.bat" -ErrorAction SilentlyContinue
$vbs = "$startup\Puente DOZO.vbs"
@"
Set sh = CreateObject("WScript.Shell")
sh.Run "cmd /c ""$bat""", 0, False
"@ | Set-Content -Path $vbs -Encoding ASCII
Start-Process wscript.exe -ArgumentList "`"$vbs`""
Start-Sleep 6
if (Test-Path "$DIR\puente.log") { Get-Content "$DIR\puente.log" -Tail 3 }
Write-Host ""
Write-Host "Listo. El puente trabaja escondido y arranca solo al prender la laptop." -ForegroundColor Green
Write-Host "Que no se suspenda: Configuracion > Sistema > Energia > Suspender: Nunca (enchufada)."
