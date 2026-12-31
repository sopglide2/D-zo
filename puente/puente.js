#!/usr/bin/env node
// Puente de impresión DŌZO · PayPos
// Corre en la laptop que tiene las impresoras USB (cocina y barra, y caja si quieres).
// Cada 2 segundos pregunta a Supabase si hay comandas, precuentas o facturas para sus áreas,
// las "toma" (para que nadie más las imprima) y las manda a la impresora correspondiente.
// No necesita instalar librerías: solo Node.js 18 o más nuevo.
//
//   node puente.js                 -> inicia el puente
//   node puente.js --listar        -> muestra las impresoras instaladas en Windows
//   node puente.js --prueba cocina -> imprime un ticket de prueba en esa impresora (sin internet)

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import net from 'node:net';
import { execFile } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { renderTicket } from './ticket.js';

const DIR = path.dirname(fileURLToPath(import.meta.url));
const CFG_FILE = path.join(DIR, 'config.json');
const LOG_FILE = path.join(DIR, 'puente.log');

// ---------- registro ----------
function log(...a) {
  const line = `[${new Date().toLocaleString('es-BO', { hour12: false })}] ${a.join(' ')}`;
  console.log(line);
  try {
    fs.appendFileSync(LOG_FILE, line + os.EOL);
    if (fs.statSync(LOG_FILE).size > 2_000_000) fs.renameSync(LOG_FILE, LOG_FILE + '.anterior');
  } catch (_) {}
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// ---------- configuración ----------
function loadConfig() {
  if (!fs.existsSync(CFG_FILE)) {
    console.error('\nFalta el archivo config.json. Copia "config.ejemplo.json" como "config.json" y complétalo.\n');
    process.exit(1);
  }
  let c;
  try { c = JSON.parse(fs.readFileSync(CFG_FILE, 'utf8')); }
  catch (e) { console.error('config.json tiene un error de formato:', e.message); process.exit(1); }
  c.nombre = c.nombre || os.hostname();
  c.intervalo = Math.max(1000, (c.intervaloSegundos || 2) * 1000);
  c.impresoras = c.impresoras || {};
  for (const [k, v] of Object.entries(c.impresoras)) {
    if (!['cocina', 'barra', 'caja'].includes(k)) { console.error(`Área desconocida "${k}". Usa cocina, barra o caja.`); process.exit(1); }
    if (!v || !v.tipo) { console.error(`Falta "tipo" en la impresora de ${k}.`); process.exit(1); }
  }
  return c;
}

// ---------- envío a la impresora ----------
const PS_SCRIPT = path.join(DIR, 'imprimir-raw.ps1');

function runPS(args) {
  return new Promise((resolve, reject) => {
    execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', ...args], { windowsHide: true, timeout: 30000 },
      (err, stdout, stderr) => err ? reject(new Error((stderr || err.message).trim())) : resolve(stdout));
  });
}

async function sendToPrinter(p, bytes, docName) {
  if (p.tipo === 'windows') {
    // impresora instalada en Windows (USB): se manda en modo RAW por la cola de impresión
    if (process.platform !== 'win32') throw new Error('El tipo "windows" solo funciona en Windows');
    const tmp = path.join(os.tmpdir(), `dozo-${process.pid}-${Date.now()}.bin`);
    fs.writeFileSync(tmp, bytes);
    try { await runPS(['-File', PS_SCRIPT, '-Printer', p.nombre, '-Path', tmp, '-Doc', docName]); }
    finally { try { fs.unlinkSync(tmp); } catch (_) {} }
    return;
  }
  if (p.tipo === 'red') {
    // impresora con cable de red o WiFi, puerto 9100
    await new Promise((resolve, reject) => {
      const s = net.createConnection({ host: p.ip, port: p.puerto || 9100, ...(p.origen ? { localAddress: p.origen } : {}) });
      s.setTimeout(10000, () => { s.destroy(); reject(new Error('La impresora no responde en ' + p.ip)); });
      s.on('error', reject);
      s.on('connect', () => s.end(bytes));
      s.on('close', (hadErr) => { if (!hadErr) resolve(); });
    });
    return;
  }
  if (p.tipo === 'archivo') {
    // Linux/Mac: /dev/usb/lp0 · Windows: impresora compartida \\localhost\COCINA
    fs.writeFileSync(p.ruta, bytes);
    return;
  }
  if (p.tipo === 'cups') {
    await new Promise((resolve, reject) => {
      const ch = execFile('lp', ['-d', p.nombre, '-o', 'raw'], (err, _o, se) => err ? reject(new Error(se || err.message)) : resolve());
      ch.stdin.end(bytes);
    });
    return;
  }
  throw new Error('Tipo de impresora no válido: ' + p.tipo);
}

// ---------- Supabase (REST, sin librerías) ----------
function api(cfg) {
  const base = cfg.supabaseUrl.replace(/\/+$/, '');
  const headers = { apikey: cfg.supabaseKey, Authorization: `Bearer ${cfg.supabaseKey}`, 'Content-Type': 'application/json' };
  const go = async (url, opt = {}) => {
    const ctl = new AbortController(); const t = setTimeout(() => ctl.abort(), 15000);
    try {
      const r = await fetch(base + url, { ...opt, headers, signal: ctl.signal });
      const txt = await r.text();
      if (!r.ok) throw new Error(`HTTP ${r.status}: ${txt.slice(0, 200)}`);
      return txt ? JSON.parse(txt) : null;
    } finally { clearTimeout(t); }
  };
  return {
    pending(targets) {
      const since = new Date(Date.now() - 6 * 3600e3).toISOString();
      return go(`/rest/v1/pos_print_jobs?select=*&printed_at=is.null&target=in.(${targets.join(',')})&created_at=gte.${encodeURIComponent(since)}&order=id.asc&limit=20`);
    },
    rpc: (fn, args) => go(`/rest/v1/rpc/${fn}`, { method: 'POST', body: JSON.stringify(args) }),
  };
}

// ---------- ciclo principal ----------
const KIND = { comanda: 'Comanda', precuenta: 'Precuenta', factura: 'Nota de venta', cierre: 'Cierre de caja', prueba: 'Prueba', cambio: 'Cambio' };
const busy = new Set();     // trabajos en proceso
const failCount = new Map(); // reintentos por trabajo

async function printJob(cfg, db, job) {
  // "rutas" en config.json permite mandar un tipo de papel a otra impresora, ej. { "precuenta": "caja" }
  const dest = (cfg.rutas && cfg.rutas[job.kind] && cfg.impresoras[cfg.rutas[job.kind]]) ? cfg.rutas[job.kind] : job.target;
  const p = cfg.impresoras[dest];
  const claim = await db.rpc('pos_claim_job', { p_id: job.id, p_device: cfg.nombre });
  const row = Array.isArray(claim) ? claim[0] : claim;
  if (!row || !row.id) return; // otro equipo ya lo tomó
  const label = `${KIND[job.kind] || job.kind} #${job.id} -> ${dest.toUpperCase()}${job.payload?.table ? ' (Mesa ' + job.payload.table + ')' : ''}`;
  try {
    const bytes = renderTicket(row, { columnas: p.columnas || cfg.columnas, acentos: p.acentos ?? cfg.acentos });
    const copias = job.kind === 'comanda' ? Math.max(1, p.copiasComanda || 1) : 1;
    for (let i = 0; i < copias; i++) await sendToPrinter(p, bytes, `DOZO ${label}`);
    failCount.delete(job.id);
    log('OK  ', label);
  } catch (e) {
    const n = (failCount.get(job.id) || 0) + 1; failCount.set(job.id, n);
    log('ERROR', label, '-', e.message, `(intento ${n}, se reintenta)`);
    try { await db.rpc('pos_unclaim_job', { p_id: job.id, p_device: cfg.nombre }); } catch (e2) { log('No se pudo devolver a la cola:', e2.message); }
    await sleep(Math.min(30000, 3000 * n));
  }
}

async function main() {
  const cfg = loadConfig();
  const targets = Object.keys(cfg.impresoras);
  if (!targets.length) { console.error('No hay impresoras en config.json'); process.exit(1); }
  if (!cfg.supabaseUrl || !cfg.supabaseKey) { console.error('Faltan supabaseUrl o supabaseKey en config.json'); process.exit(1); }
  const db = api(cfg);
  log(`Puente "${cfg.nombre}" iniciado. Áreas: ${targets.map((t) => `${t} (${cfg.impresoras[t].nombre || cfg.impresoras[t].ip || cfg.impresoras[t].ruta})`).join(', ')}`);

  let online = null, lastPing = 0;
  const queues = Object.fromEntries(targets.map((t) => [t, Promise.resolve()]));

  for (;;) {
    try {
      if (Date.now() - lastPing > 30000) { await db.rpc('pos_bridge_ping', { p_targets: targets, p_name: cfg.nombre }); lastPing = Date.now(); }
      // cada impresora pide sus propios pendientes: si cocina o barra se traban, caja sigue imprimiendo
      const jobs = (await Promise.all(targets.map((t) => db.pending([t])))).flat();
      if (online !== true) { log('Conectado a Supabase.'); online = true; }
      for (const j of jobs || []) {
        if (busy.has(j.id)) continue;
        busy.add(j.id);
        // una cola por impresora: cocina y barra imprimen al mismo tiempo, pero cada una en orden
        queues[j.target] = queues[j.target].then(() => printJob(cfg, db, j)).catch((e) => log('ERROR', e.message)).finally(() => busy.delete(j.id));
      }
    } catch (e) {
      if (online !== false) log('Sin conexión con Supabase:', e.message, '- reintentando...');
      online = false;
    }
    await sleep(cfg.intervalo);
  }
}

// ---------- comandos ----------
const argv = process.argv.slice(2);
if (argv[0] === '--listar') {
  if (process.platform !== 'win32') { console.log('Usa: lpstat -p   (Linux/Mac)'); process.exit(0); }
  runPS(['-Command', 'Get-Printer | Select-Object Name,PortName,DriverName | Format-Table -AutoSize | Out-String -Width 200'])
    .then((o) => { console.log('\nImpresoras instaladas (copia el "Name" exacto en config.json):\n' + o); })
    .catch((e) => { console.error(e.message); process.exit(1); });
} else if (argv[0] === '--prueba') {
  const cfg = loadConfig(); const t = (argv[1] || '').toLowerCase();
  const p = cfg.impresoras[t];
  if (!p) { console.error('Indica un área configurada: ' + Object.keys(cfg.impresoras).join(', ')); process.exit(1); }
  const job = { id: 0, target: t, kind: 'prueba', payload: { at: Date.now() } };
  sendToPrinter(p, renderTicket(job, { columnas: p.columnas || cfg.columnas, acentos: p.acentos ?? cfg.acentos }), 'DOZO prueba')
    .then(() => console.log(`Listo: se mandó la prueba a ${t}.`))
    .catch((e) => { console.error('No se pudo imprimir:', e.message); process.exit(1); });
} else {
  main();
}
