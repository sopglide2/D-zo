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
$RAMA   = 'main'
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
$caja = Get-Printer | Where-Object { ($_.Name -match 'EPSON|TM-T20|DOZO_CAJA') -and ($_.PortName -like 'USB*') } | Select-Object -First 1
if (-not $caja) {
  $port = Get-PrinterPort | Where-Object { $_.Name -like 'USB*' } | Select-Object -First 1
  if (-not $port) {
    Write-Host ""
    Write-Host "!! No encuentro la Epson por USB. Conectala, prendela, espera 1 minuto y vuelve a pegar el comando." -ForegroundColor Red
    return
  }
  Write-Host "Agregando la Epson en $($port.Name)..."
  try { Add-PrinterDriver -Name 'Generic / Text Only' } catch {}
  Add-Printer -Name 'DOZO_CAJA' -DriverName 'Generic / Text Only' -PortName $port.Name
  $caja = Get-Printer -Name 'DOZO_CAJA'
}
Write-Host "Caja: $($caja.Name) ($($caja.PortName))"

# 5) Cocina y barra en la red (puerto 9100)
$buscar = "$DIR\buscar.cjs"
@'
const net = require("net"), os = require("os");
const mine = Object.values(os.networkInterfaces()).flat().filter(i => i && i.family === "IPv4" && !i.internal).map(i => i.address);
const bases = [...new Set(mine.map(a => a.split(".").slice(0,3).join(".")).concat(["192.168.3"]))];
const t = ip => new Promise(r => { const s = net.connect({ host: ip, port: 9100 });
  s.setTimeout(2500, () => { s.destroy(); r(null); }); s.on("connect", () => { s.destroy(); r(ip); }); s.on("error", () => r(null)); });
const all = bases.flatMap(b => Array.from({ length: 254 }, (_, i) => b + "." + (i + 1)));
const found = []; let k = 0;
const worker = async () => { while (k < all.length) { const ip = all[k++]; if (await t(ip)) found.push(ip); } };
Promise.all(Array.from({ length: 64 }, worker)).then(() => console.log(found.join(" ")));
'@ | Set-Content -Path $buscar -Encoding ASCII
Write-Host "Buscando cocina y barra en la red..."
$ips = & $NODE $buscar
$ips = "$ips".Trim() -split '\s+' | Where-Object { $_ }
Write-Host ("Impresoras de red encontradas: " + ($(if ($ips) { $ips -join ', ' } else { 'ninguna' })))
$barra = $ips | Where-Object { $_ -eq '192.168.3.200' } | Select-Object -First 1
$cocina = $ips | Where-Object { $_ -ne $barra } | Select-Object -First 1
# IP a mano (si la busqueda no las encuentra): $env:DOZO_COCINA="192.168.x.x"; $env:DOZO_BARRA="192.168.x.x"
if ($env:DOZO_COCINA) { $cocina = $env:DOZO_COCINA }
if ($env:DOZO_BARRA)  { $barra  = $env:DOZO_BARRA }
Write-Host "Cocina: $(if ($cocina) { $cocina } else { 'NO ENCONTRADA' }) · Barra: $(if ($barra) { $barra } else { 'NO ENCONTRADA' })"

# 6) config.json
$cfg = Get-Content "$DIR\config.ejemplo.json" -Raw | ConvertFrom-Json
$cfg.nombre = $NOMBRE
$imp = [ordered]@{ caja = [ordered]@{ tipo = 'windows'; nombre = $caja.Name } }
if ($cocina) { $imp.cocina = [ordered]@{ tipo = 'red'; ip = $cocina; copiasComanda = 1 } }
if ($barra)  { $imp.barra  = [ordered]@{ tipo = 'red'; ip = $barra } }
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
