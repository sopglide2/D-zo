#!/bin/bash
# Instala el puente de impresión DŌZO en una Mac (reemplazo de la Surface de caja).
# Uso (Terminal):  curl -fsSL https://raw.githubusercontent.com/sopglide2/d-zo/main/puente/instalar-mac.sh | bash
# - Equipo nuevo con nombre propio: "Laptop caja (Mac)" (no toca la laptop de barra).
# - Node.js propio dentro de ~/DOZO (no instala nada en el sistema).
# - Caja: la Epson USB de esta Mac. Cocina/barra: impresoras de red (puerto 9100).
# - Arranca solo al encender la Mac y corre escondido.
set -e

NOMBRE="${DOZO_NOMBRE:-Laptop caja (Mac)}"
IP_COCINA="${DOZO_IP_COCINA:-}"
IP_BARRA="${DOZO_IP_BARRA:-}"
RAMA="${DOZO_RAMA:-main}"
DIR="$HOME/DOZO/puente"
NODEV="v22.12.0"
RAW="https://raw.githubusercontent.com/sopglide2/d-zo/$RAMA/puente"
PLIST="$HOME/Library/LaunchAgents/bo.dozo.puente.plist"

echo "== Puente DŌZO para Mac =="

# 1) Node.js propio
mkdir -p "$HOME/DOZO"
if [ ! -x "$HOME/DOZO/node/bin/node" ]; then
  ARQ=$(uname -m); [ "$ARQ" = "arm64" ] || ARQ="x64"
  echo "Bajando Node.js ($ARQ)..."
  curl -fsSL "https://nodejs.org/dist/$NODEV/node-$NODEV-darwin-$ARQ.tar.gz" -o /tmp/dozo-node.tgz
  rm -rf "$HOME/DOZO/node"; mkdir -p "$HOME/DOZO/node"
  tar -xzf /tmp/dozo-node.tgz -C "$HOME/DOZO/node" --strip-components=1
  rm -f /tmp/dozo-node.tgz
fi
NODE="$HOME/DOZO/node/bin/node"
echo "Node.js: $("$NODE" -v)"

# 2) Archivos del puente
mkdir -p "$DIR"
for f in puente.js ticket.js package.json config.ejemplo.json; do
  curl -fsSL "$RAW/$f" -o "$DIR/$f"
done
echo "Archivos del puente listos en $DIR"

# 3) Impresora de caja (Epson USB) en CUPS, modo directo
COLA="DOZO_CAJA"
if ! lpstat -p "$COLA" >/dev/null 2>&1; then
  URI=$(lpinfo -v 2>/dev/null | awk '/usb:\/\/EPSON/ {print $2; exit}')
  if [ -z "$URI" ]; then
    echo ""
    echo "!! No encuentro la Epson por USB. Conéctala, préndela y vuelve a correr este instalador."
    exit 1
  fi
  echo "Agregando la Epson ($URI). Si pide contraseña, es la de esta Mac."
  sudo lpadmin -p "$COLA" -E -v "$URI" -m raw -o printer-is-shared=false 2>/dev/null \
    || sudo lpadmin -p "$COLA" -E -v "$URI" -o printer-is-shared=false
  sudo cupsenable "$COLA" || true
  sudo cupsaccept "$COLA" || true
fi

# 3b) Impresoras de red (cocina y barra): busca equipos con el puerto 9100 en la red local
if [ -z "$IP_COCINA" ] || [ -z "$IP_BARRA" ]; then
  MIIP=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)
  if [ -n "$MIIP" ]; then
    echo "Buscando impresoras de red ($MIIP)..."
    HALLADAS=$("$NODE" -e '
      const net = require("net"); const base = process.argv[1].split(".").slice(0,3).join(".");
      const t = (ip) => new Promise((r) => { const s = net.connect({ host: ip, port: 9100 });
        s.setTimeout(1500, () => { s.destroy(); r(null); }); s.on("connect", () => { s.destroy(); r(ip); }); s.on("error", () => r(null)); });
      Promise.all(Array.from({ length: 254 }, (_, i) => t(base + "." + (i + 1))))
        .then((a) => console.log(a.filter(Boolean).join(" ")));
    ' "$MIIP")
    echo "Encontradas: ${HALLADAS:-ninguna}"
    for ip in $HALLADAS; do
      if [ -z "$IP_BARRA" ] && [ "$ip" = "192.168.3.200" ]; then IP_BARRA="$ip"; fi
    done
    for ip in $HALLADAS; do
      if [ "$ip" != "$IP_BARRA" ] && [ -z "$IP_COCINA" ]; then IP_COCINA="$ip"; fi
    done
  fi
fi
echo "Cocina: ${IP_COCINA:-NO ENCONTRADA} · Barra: ${IP_BARRA:-NO ENCONTRADA}"

# 4) config.json (se rehace en cada instalación)
if true; then
  "$NODE" -e '
    const fs = require("fs");
    const [dir, nombre, ipC, ipB] = process.argv.slice(1);
    const c = JSON.parse(fs.readFileSync(dir + "/config.ejemplo.json", "utf8"));
    c.nombre = nombre;
    c.impresoras = { caja: { tipo: "cups", nombre: "DOZO_CAJA" } };
    if (ipC) c.impresoras.cocina = { tipo: "red", ip: ipC, copiasComanda: 1 };
    if (ipB) c.impresoras.barra = { tipo: "red", ip: ipB };
    fs.writeFileSync(dir + "/config.json", JSON.stringify(c, null, 2));
  ' "$DIR" "$NOMBRE" "$IP_COCINA" "$IP_BARRA"
fi
echo "Equipo: $NOMBRE"

# 5) Pruebas: sale un ticket en cada impresora
for a in caja cocina barra; do
  ( cd "$DIR" && "$NODE" puente.js --prueba $a ) || echo "!! La prueba de $a no salió."
done

# 6) Un solo puente, escondido y con arranque automático
pkill -f "DOZO/puente/puente.js" 2>/dev/null || true
launchctl unload "$PLIST" 2>/dev/null || true
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>bo.dozo.puente</string>
  <key>ProgramArguments</key><array><string>$NODE</string><string>$DIR/puente.js</string></array>
  <key>WorkingDirectory</key><string>$DIR</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$DIR/salida.log</string>
  <key>StandardErrorPath</key><string>$DIR/salida.log</string>
</dict></plist>
EOF
launchctl load "$PLIST"
sleep 4
tail -n 3 "$DIR/puente.log" 2>/dev/null || true
echo ""
echo "Listo. El puente trabaja escondido y arranca solo al prender la Mac."
echo "No dejes que la Mac se duerma: Ajustes > Batería/Energía > evitar reposo con la pantalla apagada."
