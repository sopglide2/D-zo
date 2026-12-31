// Arma el ticket en comandos ESC/POS (Epson TM y compatibles, papel 80 mm).
// Mismo diseño que las tickets de la Edge Function pos-print.

let W = 48;      // columnas por línea (80 mm fuente A = 48; si sale cortado usa 42)
let ACC = true;  // true: imprime acentos y ñ (tabla WPC1252); false: sin acentos

const ascii = (s) => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '');
const plain = (s) => {
  let t = String(s ?? '').replace(/[Ōō]/g, (c) => c === 'Ō' ? 'O' : 'o').replace(/[–—]/g, '-').replace(/[“”]/g, '"').replace(/[‘’]/g, "'")
    .replace(/•/g, '-').replace(/\r/g, '');
  if (!ACC) t = ascii(t).replace(/[«»]/g, '"').replace(/×/g, 'x').replace(/·/g, '-').replace(/°/g, 'o');
  return t.replace(ACC ? /[^\x20-\x7E\n -ÿ]/g : /[^\x20-\x7E\n]/g, '');
};

const money = (n) => 'Bs ' + (Math.round((+n || 0) * 100) / 100).toFixed(2).replace('.', ',').replace(/\B(?=(\d{3})+(?!\d))/g, '.');
const pad2 = (n) => String(n).padStart(2, '0');
const when = (ms, tz = 'America/La_Paz') => {
  const d = new Date(ms || Date.now());
  try {
    return new Intl.DateTimeFormat('es-BO', { timeZone: tz, day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false }).format(d).replace(',', '');
  } catch (_) { return `${pad2(d.getDate())}/${pad2(d.getMonth() + 1)}/${d.getFullYear()} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`; }
};

function wrap(s, w = W) {
  const out = []; let line = '';
  for (const word of plain(s).split(/\s+/).filter(Boolean)) {
    if (!line) line = word;
    else if ((line + ' ' + word).length <= w) line += ' ' + word;
    else { out.push(line); line = word; }
    while (line.length > w) { out.push(line.slice(0, w)); line = line.slice(w); }
  }
  if (line) out.push(line);
  return out.length ? out : [''];
}
function lr(a, b, w = W) {
  b = plain(b); const room = w - b.length - 1;
  const la = wrap(a, Math.max(8, room));
  return la.map((l, i) => i === la.length - 1 ? l + ' '.repeat(Math.max(1, w - l.length - b.length)) + b : l);
}

const ESC = 0x1b, GS = 0x1d;
// Logo oficial DŌZO en mapa de bits (416 x 110 px, 1 bit)
const LOGO_W = 416, LOGO_H = 110;
const LOGO = Buffer.from('AAAAAAAAAAAAAAAAAAAH//////////////4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB//////////////+AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAf//////////////gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAH//////////////4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB//////////////+AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAf//////////////gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAH//////////////4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA//////////////+AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP/////////gAAAAAAAAAAAAAAA//+AAAAAAAP//////////////gAAAAAAAP///gAAAAAD//////////+AAAAAAAAAAAAAH////AAAAAAD//////////////+AAAAAAA/////wAAAAA////////////AAAAAAAAAAAAf////+AAAAAA///////////////wAAAAAD//////gAAAAP///////////+AAAAAAAAAAA//////8AAAAAP//////////////+AAAAAD///n///AAAAD/////AAAB///8AAAAAAAAAA//4AB//wAAAAD/////////gAAB//wAAAAH//gAAf/8AAAA////wAAAAA///wAAAAAAAAA//gAAB//AAAAA///////+AAAAAD/8AAAAH//AAAB//wAAAP///gAAAAAB///gAAAAAAAA//gAAAH/8AAAAP//////AAAAAAAf/AAAAH/+AAAAD//AAAD///gAAAAAAH//8AAAAAAAA//AAAAAf/wAAAD/////wAAAAAAAD/4AAAD/+AAAAAf/4AAA///wAAAAAAAf//wAAAAAAA//gAAAAD/+AAAA////4AAAAAAAAA/+AAAD//AAAAAB//gAAP//4AAAAAAAB///AAAAAAAf/gAAAAAP/4AAAP//+AAAAAAAAAAP/gAAB//AAAAAAP/8AAD//8AAAAAAAAP//4AAAAAAf/wAAAAAB//AAAD//wAAAAAAAAAAD/wAAB//gAAAAAA//gAA//+AAAAAAAAA///AAAAAAP/wAAAAAAP/4AAA/+AAAAAAAAAAAA/8AAA//gAAAAAAH/+AAP//gAAAAAAAAH//8AAAAAH/4AAAAAAB//gAAPwAAAAAAAAAAAAP/AAAf/wAAAAAAA//wAD//4AAAAAAAAA///gAAAAD/8AAAAAAAP/8AACAAAAAAAAAAAAAH/wAAP/4AAAAAAAP/+AA//+AAAAAAAAAH//8AAAAB/+AAAAAAAB//gAAAAAAAAAAAAAAAD/8AAH/8AAAAAAAB//wAP//gAAAAAAAAA///gAAAA//AAAAAAAAP/8AAAAAAAAAAAAAAAA/+AAD/+AAAAAAAAP/+AD//4AAAAAAAAAH//4AAAAf/gAAAAAAAD//gAAAAAAAAAAAAAAAf/gAB//gAAAAAAAB//wA//+AAAAAAAAAA///AAAAP/4AAAAAAAAf/8AAAAAAAAAAAAAAAf/wAA//wAAAAAAAAf/8AP//gAAAAAAAAAH//4AAAH/8AAAAAAAAD//AAAAAAAAAAAAAAAP/8AAf/4AAAAAAAAD//gD//4AAAAAAAAAB///AAAD/+AAAAAAAAA//4AAAAAAAAAAAAAAH/+AAP/8AAAAAAAAAf/8A//8AAAAAAAAAAP//4AAB//gAAAAAAAAH//AAAAAAAAAAAAAAH//AAH//AAAAAAAAAH//gP//AAAAAAAAAAB//+AAA//wAAAAAAAAA//4AAAAAAAAAAAAAD//wAB//gAAAAAAAAA//4D//wAAAAAAAAAAf//wAAP/4AAAAAAAAAP/+AAAAAAAAAAAAAD//4AA//4AAAAAAAAAP//A//8AAAAAAAAAAD//8AAH/+AAAAAAAAAB//wAAAAAAAAAAAAD//8AAf/8AAAAAAAAAB//wP//AAAAAAAAAAA///gAD//AAAAAAAAAAf/8AAAAAAAAAAAAD//+AAH//AAAAAAAAAAf/+D//wAAAAAAAAAAH//4AA//wAAAAAAAAAH//gAAAAAAAAAAAD///AAD//gAAAAAAAAAH//g//8AAAAAAAAAAB///AAf/4AAAAAAAAAA//4AAAAAAAAAAAD///gAA//4AAAAAAAAAA//8P//AAAAAAAAAAAP//wAH/+AAAAAAAAAAP//AAAAAAAAAAAD///wAAf/8AAAAAAAAAAP//D//wAAAAAAAAAAD//+AD//gAAAAAAAAAD//wAAAAAAAAAAH///4AAH//AAAAAAAAAAD//4//8AAAAAAAAAAA///gA//wAAAAAAAAAAf/+AAAAAAAAAAH///4AAD//wAAAAAAAAAAf/+P//AAAAAAAAAAAH//4Af/8AAAAAAAAAAH//gAAAAAAAAAP///8AAA//4AAAAAAAAAAH//z//wAAAAAAAAAAB///AH//AAAAAAAAAAB//4AAAAAAAAAP///+AAAf/+AAAAAAAAAAB//8//8AAAAAAAAAAAf//wD//gAAAAAAAAAAP//AAAAAAAAAf///+AAAH//gAAAAAAAAAAf//P//AAAAAAAAAAAD//8A//4AAAAAAAAAAD//wAAAAAAAA////+AAAD//4AAAAAAAAAAH//z//wAAAAAAAAAAA///gf/+AAAAAAAAAAA//8AAAAAAAA/////AAAA//8AAAAAAAAAAA//+//8AAAAAAAAAAAP//4H//gAAAAAAAAAAP//gAAAAAAB/////AAAAP//AAAAAAAAAAAP//v//AAAAAAAAAAAB//+B//4AAAAAAAAAAD//4AAAAAAB/////AAAAH//wAAAAAAAAAAD//7//wAAAAAAAAAAAf//g//8AAAAAAAAAAA//+AAAAAAD/////AAAAB//8AAAAAAAAAAA//+//8AAAAAAAAAAAH//4P//AAAAAAAAAAAH//gAAAAAH/////AAAAAf//AAAAAAAAAAAP//v//AAAAAAAAAAAB///D//wAAAAAAAAAAB//4AAAAAH/////AAAAAH//wAAAAAAAAAAD/////wAAAAAAAAAAAf//w//8AAAAAAAAAAAf//AAAAAP/////AAAAAB//8AAAAAAAAAAA/////8AAAAAAAAAAAH//8f//AAAAAAAAAAAH//wAAAAP////+AAAAAA//+AAAAAAAAAAAH/////AAAAAAAAAAAB///H//wAAAAAAAAAAB//8AAAAP////+AAAAAAP//gAAAAAAAAAAB/////wAAAAAAAAAAAP//x//8AAAAAAAAAAAf//AAAAP////8AAAAAAD//4AAAAAAAAAAAf////8AAAAAAAAAAAD//8f//AAAAAAAAAAAH//wAAAP////8AAAAAAA//+AAAAAAAAAAAH/////AAAAAAAAAAAA///H//wAAAAAAAAAAB//8AAAP////4AAAAAAAP//gAAAAAAAAAAB/////wAAAAAAAAAAAP//x//8AAAAAAAAAAAf//AAAP////4AAAAAAAD//4AAAAAAAAAAAf////8AAAAAAAAAAAD//8f/+AAAAAAAAAAAH//wAAH////wAAAAAAAA//+AAAAAAAAAAAH/////AAAAAAAAAAAA///P//wAAAAAAAAAAB//8AAH////gAAAAAAAAP//gAAAAAAAAAAB/////wAAAAAAAAAAAP//z//4AAAAAAAAAAAf//AAD////gAAAAAAAAD//4AAAAAAAAAAAf////8AAAAAAAAAAAD//8//+AAAAAAAAAAAH//wAD////AAAAAAAAAA//+AAAAAAAAAAAH/////AAAAAAAAAAAA///P//wAAAAAAAAAAB//8AB///+AAAAAAAAAAP//gAAAAAAAAAAB/////wAAAAAAAAAAAP//z//8AAAAAAAAAAAf//AA///+AAAAAB/8AAD//4AAAAAAAAAAAf////8AAAAAAAAAAAD//8f//AAAAAAAAAAAH//wAf//+AAAAAD//4AA//+AAAAAAAAAAAH/////AAAAAAAAAAAA///H//wAAAAAAAAAAB//8AP//8AAAAAH///gAP//wAAAAAAAAAAD/////wAAAAAAAAAAAP//x//8AAAAAAAAAAAf//AH//8AAAAAH///+AD//8AAAAAAAAAAA//+//8AAAAAAAAAAAD//8f//AAAAAAAAAAAH//wD//8AAAAAH////wA///AAAAAAAAAAAP//v//AAAAAAAAAAAA//+H//wAAAAAAAAAAB//4B//8AAAAAD////+AP//wAAAAAAAAAAD//7//wAAAAAAAAAAAf//h//8AAAAAAAAAAAf/+Af/8AAAAAD///P/wD//8AAAAAAAAAAA//+//8AAAAAAAAAAAH//4f//AAAAAAAAAAAH//gP/+AAAAAB//4AP+Af//AAAAAAAAAAAP//v//AAAAAAAAAAAB//+H//wAAAAAAAAAAD//4D/+AAAAAB//4AA/wH//wAAAAAAAAAAD//z//wAAAAAAAAAAAf//g//+AAAAAAAAAAA//+B//AAAAAA//4AAH+B//+AAAAAAAAAAA//8//8AAAAAAAAAAAH//wP//gAAAAAAAAAAP//A//AAAAAAf/8AAAfwf//gAAAAAAAAAAf//P//AAAAAAAAAAAB//8D//4AAAAAAAAAAD//wP/gAAAAAf/+AAAD8H//4AAAAAAAAAAH//z//wAAAAAAAAAAA///A//+AAAAAAAAAAA//8H/wAAAAAP/+AAAAfg//+AAAAAAAAAAB//4//8AAAAAAAAAAAP//wH//wAAAAAAAAAAf/+B/4AAAAAH//AAAAH4P//wAAAAAAAAAAf/+P//AAAAAAAAAAAD//4B//8AAAAAAAAAAH//gf8AAAAAD//gAAAA/D//8AAAAAAAAAAH//j//wAAAAAAAAAAB//+Af//AAAAAAAAAAB//4P+AAAAAB//wAAAAHwf//AAAAAAAAAAD//w//8AAAAAAAAAAAf//AD//4AAAAAAAAAAf/8D/gAAAAA//4AAAAB+H//4AAAAAAAAAA//8P//AAAAAAAAAAAH//wA//+AAAAAAAAAAP//A/wAAAAA//8AAAAAPg//+AAAAAAAAAAP//D//wAAAAAAAAAAD//8AH//gAAAAAAAAAD//gP4AAAAAf/+AAAAAD4P//gAAAAAAAAAH//gf/8AAAAAAAAAAA//+AB//8AAAAAAAAAA//4H+AAAAAP//AAAAAA/B//8AAAAAAAAAB//4H//AAAAAAAAAAAP//gAP//AAAAAAAAAAf/8B/AAAAAH//wAAAAAPwf//AAAAAAAAAAf/8B//wAAAAAAAAAAH//wAD//4AAAAAAAAAH//AfwAAAAD//4AAAAAD8D//wAAAAAAAAAP//Af/+AAAAAAAAAAB//4AAf/+AAAAAAAAAD//gH8AAAAB//8AAAAAAfA//+AAAAAAAAAD//gH//gAAAAAAAAAA//+AAH//gAAAAAAAAA//4B+AAAAA//+AAAAAAHwH//gAAAAAAAAB//wA//4AAAAAAAAAAf//AAA//8AAAAAAAAAP/8AfgAAAAf//AAAAAAB8A//8AAAAAAAAAf/8AP/+AAAAAAAAAAH//wAAH//gAAAAAAAAH/+AH4AAAAf//gAAAAAA/gP//gAAAAAAAAP/+AD//gAAAAAAAAAD//4AAA//4AAAAAAAAD//gB+AAAAP//wAAAAAAP4B//4AAAAAAAAD//gAf/8AAAAAAAAAA//8AAAP//AAAAAAAAA//wAfgAAAH//4AAAAAAD+AP//AAAAAAAAB//wAH//AAAAAAAAAAf/+AAAB//wAAAAAAAAf/4AH4AAAD//8AAAAAAA/gB//wAAAAAAAAf/4AA//4AAAAAAAAAP//AAAAP/+AAAAAAAAH/+AB+AAAB//+AAAAAAAP4AP/+AAAAAAAAP/8AAP/+AAAAAAAAAH//wAAAB//wAAAAAAAD//AAPgAAA///AAAAAAAH+AD//wAAAAAAAH/+AAB//wAAAAAAAAD//4AAAAP/+AAAAAAAB//gAD4AAA///gAAAAAAB/gAf/+AAAAAAAB//gAAP/+AAAAAAAAB//8AAAAB//wAAAAAAA//wAA/AAAf//4AAAAAAA/4AD//wAAAAAAA//wAAB//gAAAAAAAA//+AAAAAP/8AAAAAAAf/4AAPwAAP//8AAAAAAAP8AAP/8AAAAAAAf/4AAAP/8AAAAAAAAf/+AAAAAB//wAAAAAAH/8AAB+AAP//+AAAAAAAH/AAB//gAAAAAAP/8AAAB//gAAAAAAAP//AAAAAAP/+AAAAAAD/+AAAfwAP///AAAAAAAB/wAAP/+AAAAAAH/+AAAAP/8AAAAAAAH//gAAAAAB//wAAAAAD//AAAD+AP///AAAAAAAA/8AAB//wAAAAAD/+AAAAB//wAAAAAAH//gAAAAAAH/+AAAAAB//AAAA/8f///gAAAAAAAf/AAAH/+AAAAAB//AAAAAP/+AAAAAAH//wAAAAAAA//4AAAAA//gAAAH/////wAAAAAAAP/wAAA//wAAAAA//gAAAAA//4AAAAAH//wAAAAAAAD//AAAAA//wAAAB/////4AAAAAAAH/4AAAD//AAAAA//gAAAAAH//gAAAAH//wAAAAAAAAf/8AAAAf/wAAAAP////8AAAAAAAD/+AAAAf/8AAAA//wAAAAAAf//AAAAP//wAAAAAAAAB//wAAA//wAAAAB////8AAAAAAAB//gAAAB//wAAA//wAAAAAAB//+AAAf//wAAAAAAAAAH//wAB//wAAAAAP///+AAAAAAAA//wAAAAH//wAB//wAAAAAAAH///7////wAAAAAAAAAAf//+f//wAAAAAB///+AAAAAAAAf/8AAAAAf//8f//wAAAAAAAAP///////gAAAAAAAAAAA//////wAAAAAAH///AAAAAAAAP//AAAAAA//////wAAAAAAAAAf/////+AAAAAAAAAAAAB/////gAAAAAAAf/+AAAAAAAAP//gAAAAAB/////gAAAAAAAAAAf////4AAAAAAAAAAAAAD////AAAAAAAAA/8AAAAAAAAD//4AAAAAAD////AAAAAAAAAAAAP//8AAAAAAAAAAAAAAAB//4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA//4AAAAAAA=', 'base64');
// Logo reducido a la mitad (208 x 55 px) para que no salga gigante
const LOGO_S = (() => {
  const w = LOGO_W / 2, h = Math.floor(LOGO_H / 2), xb = w / 8, out = Buffer.alloc(xb * h), sx = LOGO_W / 8;
  const px = (x, y) => (LOGO[y * sx + (x >> 3)] >> (7 - (x & 7))) & 1;
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const on = px(2 * x, 2 * y) + px(2 * x + 1, 2 * y) + px(2 * x, 2 * y + 1) + px(2 * x + 1, 2 * y + 1) >= 2;
    if (on) out[y * xb + (x >> 3)] |= 0x80 >> (x & 7);
  }
  return { w, h, b: out };
})();
// Ícono de cambio (flechas ⇄), 96 x 64 px
const CHG_ICON = { w: 96, h: 64, b: Buffer.from('AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAAAAAAAAAAAAAA4AAAAAAAAAAAAAAA+AAAAAAAAAAAAAAA/AAAAAAAAAAAAAAA/wAAAAAAAAAAAAAA/8AAAAAAAAAAAAAA//AAAAAAAAAAAAAA//wAAAAAAAAAAAAA//8AAAP///////////+AAAP////////////gAAP////////////4AAP////////////+AAP////////////4AAP////////////gAAP///////////+AAAAAAAAAAAAA//8AAAAAAAAAAAAA//wAAAAAAAAAAAAA//AAAAAAAAAAAAAA/8AAAAAAAAAAAAAA/wAAAAAAAAAAAAAA/AAAAAAAAAAAAAAA+AAAAAAAAAAAAAAA4AAAAAAAAAAAAAAAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAAAAAAAAAAAAADgAAAAAAAAAAAAAAPgAAAAAAAAAAAAAAfgAAAAAAAAAAAAAB/gAAAAAAAAAAAAAH/gAAAAAAAAAAAAAf/gAAAAAAAAAAAAB//gAAAAAAAAAAAAH//gAAAAAAAAAAAAP///////////+AAA////////////+AAD////////////+AAP////////////+AAD////////////+AAA////////////+AAAP///////////+AAAH//gAAAAAAAAAAAAB//gAAAAAAAAAAAAAf/gAAAAAAAAAAAAAH/gAAAAAAAAAAAAAB/gAAAAAAAAAAAAAAfgAAAAAAAAAAAAAAPgAAAAAAAAAAAAAADgAAAAAAAAAAAAAAAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA', 'base64') };
class Doc {
  constructor() { this.b = [Buffer.from([ESC, 0x40])]; if (ACC) this.raw([ESC, 0x74, 16]); }
  raw(a) { this.b.push(Buffer.from(a)); return this; }
  st({ align = 'left', em = false, dw = false, dh = false, reverse = false } = {}) {
    return this.raw([ESC, 0x61, { left: 0, center: 1, right: 2 }[align], ESC, 0x45, em ? 1 : 0, GS, 0x21, (dw ? 0x10 : 0) | (dh ? 0x01 : 0), GS, 0x42, 0]);
  }
  text(s) { this.b.push(Buffer.from(plain(s) + '\n', ACC ? 'latin1' : 'ascii')); return this; }
  line(s = '', o) { if (o) this.st(o); return this.text(s); }
  lines(arr, o) { if (o) this.st(o); arr.forEach((l) => this.text(l)); return this; }
  hr(ch = '-') { return this.line(ch.repeat(W), {}); }
  feed(n = 1) { return this.raw([ESC, 0x64, n]); }
  icon(L) {
    const xb = L.w / 8;
    this.raw([ESC, 0x61, 1, GS, 0x76, 0x30, 0, xb & 0xff, xb >> 8, L.h & 0xff, L.h >> 8]); this.b.push(L.b);
    return this.raw([0x0a]);
  }
  logo() {
    const L = LOGO_S, xb = L.w / 8;
    this.raw([ESC, 0x61, 1, GS, 0x76, 0x30, 0, xb & 0xff, xb >> 8, L.h & 0xff, L.h >> 8]); this.b.push(L.b);
    return this.raw([0x0a]);
  }
  qr(data, size = 6) {
    const b = Buffer.from(String(data), 'ascii'), n = b.length + 3;
    this.raw([ESC, 0x61, 1]);
    this.raw([GS, 0x28, 0x6b, 4, 0, 0x31, 0x41, 0x32, 0]);
    this.raw([GS, 0x28, 0x6b, 3, 0, 0x31, 0x43, size]);
    this.raw([GS, 0x28, 0x6b, 3, 0, 0x31, 0x45, 0x31]);
    this.raw([GS, 0x28, 0x6b, n & 0xff, n >> 8, 0x31, 0x50, 0x30]); this.b.push(b);
    return this.raw([GS, 0x28, 0x6b, 3, 0, 0x31, 0x51, 0x30, 0x0a]);
  }
  // xmlBody: mismo nombre que en la Edge Function; aquí devuelve los bytes ESC/POS con corte de papel
  xmlBody() { this.st().raw([GS, 0x56, 66, 0]); return Buffer.concat(this.b); }
}

function payPlan(d, v, tot) {
  if (!v) return;
  if (typeof v === 'string') { try { v = JSON.parse(v); } catch { v = { m: v }; } }
  const N = { efectivo: 'Efectivo', tarjeta: 'Tarjeta', qr: 'QR', mixto: 'Mixto' };
  d.lines(lr('Paga con', N[v.m] || v.m || ''), { em: true });
  if (v.m === 'efectivo' && v.recv != null && v.recv !== '') {
    d.lines(lr('Entrega', money(+v.recv)));
    if (+v.recv > tot) d.lines(lr('Cambio', money(+v.recv - tot)), { em: true });
  }
  if (v.m === 'mixto' && v.split) for (const k of ['efectivo', 'qr', 'tarjeta']) if (+v.split[k] > 0) d.lines(lr('  ' + N[k], money(+v.split[k])));
  d.st();
}

// Tabla de productos para comandas: CANT | PRODUCTO, nombre al lado de la cantidad
function itemTable(d, items, notes = true) {
  // Bloque centrado en el papel; cantidad y nombre alineados a la izquierda dentro del bloque
  const C = 6, NW = W - C - 4;
  const rows = (items || []).map((i) => ({ q: String(i.q), ls: wrap(i.n, NW), ns: notes && i.note ? wrap('>> ' + String(i.note).toUpperCase(), NW) : [] }));
  const bw = C + Math.max(8, ...rows.map((r) => Math.max(...r.ls.map((l) => l.length), ...r.ns.map((l) => l.length))));
  const L = ' '.repeat(Math.max(0, Math.floor((W - bw) / 2)));
  d.st({ em: true }).line(L + 'CANT'.padEnd(C) + 'PRODUCTO');
  d.st().line('-'.repeat(W));
  for (const r of rows) {
    d.lines(r.ls.map((l, k) => L + (k ? '' : r.q).padEnd(C) + l), { em: true, dh: true });
    if (r.ns.length) d.lines(r.ns.map((l) => L + ' '.repeat(C) + l), { em: true });
  }
  d.st();
}

function head(d, title, p) {
  if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
  d.logo();
  d.line(title, { align: 'center', em: true });
}

export function renderTicket(job, opts = {}) {
  W = opts.columnas || 48; ACC = opts.acentos !== false; const tz = opts.zona || 'America/La_Paz';
  const p = job.payload || {}, d = new Doc();
  const at = when(p.at || Date.parse(job.created_at) || Date.now(), tz);
  // cocina o barra en "Por caja": la comanda sale en caja y dice para quién es
  if (p.area && (job.kind === 'comanda' || job.kind === 'cambio')) { d.line('PARA ' + String(p.area).toUpperCase(), { align: 'center', em: true, dw: true, dh: true }); d.feed(1); }

  if (job.kind === 'comanda') {
    if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
    if (p.anula) {
      // aviso de producto restado: no se prepara
      d.line('*** YA NO PREPARAR ***', { align: 'center', em: true, dw: true, dh: true });
      d.feed(1);
      d.line('MESA ' + (p.table || ''), { align: 'center', em: true, dw: true, dh: true });
      d.line(at, { align: 'center' });
      d.line(`Mesero: ${p.waiter || '-'}`, { align: 'center' });
      d.hr('=');
      for (const i of p.items || []) d.lines(wrap(`${i.q} x ${String(i.n || '').replace(/^YA NO PREPARAR: /, '')}`, Math.floor(W / 2)), { em: true, dw: true, dh: true });
      d.hr('=');
      d.line('ANULADO - no preparar', { align: 'center', em: true });
      return d.xmlBody();
    }
    if (p.pagado) {
      // Salón por ticket: solo logo, fecha y hora, y CANT | PRODUCTO con línea al medio
      if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
      d.logo();
      d.line(at, { align: 'center' });
      d.feed(1);
      const C = 6, NW = W - C - 4;
      d.st({ em: true }).line('CANT'.padEnd(C) + '| PRODUCTO');
      d.st().line('- '.repeat(Math.floor(W / 2)));
      for (const i of p.items || []) {
        const ls = wrap(i.n, NW);
        d.lines(ls.map((l, k) => (k ? '' : ' ' + String(i.q)).padEnd(C) + '| ' + l), { em: true, dh: true });
        d.st().line('- '.repeat(Math.floor(W / 2)));
      }
      d.st();
      const N = { efectivo: 'Efectivo', qr: 'QR', tarjeta: 'Tarjeta', mixto: 'Mixto' }, sp = p.split || {};
      const parts = p.pagado === 'mixto' ? ['efectivo', 'qr', 'tarjeta'].filter((k) => +sp[k] > 0).map((k) => N[k] + ' ' + money(+sp[k])) : [];
      d.lines(wrap('Pagado: ' + (parts.length ? parts.join(' + ') : (N[p.pagado] || p.pagado)), W), { align: 'center', em: true });
      d.feed(1);
      return d.xmlBody();
    }
    // cortesía de admin: el servidor pone la nota "CORTESÍA" en cada producto → título grande y sin repetirla en la nota
    const GIFT = /^\s*cortes[ií]a\s*(·\s*)?/i;
    const gift = (p.items || []).length > 0 && p.items.every((i) => GIFT.test(i.note || ''));
    const items = gift ? p.items.map((i) => ({ ...i, note: String(i.note || '').replace(GIFT, '') })) : p.items;
    d.logo();
    d.feed(1);
    d.line(p.table === 'SV' ? 'VENTA RÁPIDA' : 'MESA ' + (p.table || ''), { align: 'center', em: true, dw: true, dh: true });
    if (gift) { d.feed(1); d.line('*** CORTESÍA ***', { align: 'center', em: true, dw: true, dh: true }); }
    d.feed(1);
    d.line(at, { align: 'center' });
    d.line(`Mesero: ${p.waiter || '-'}${p.pax ? ' - ' + p.pax + ' pers.' : ''}`, { align: 'center' });
    d.hr();
    itemTable(d, items);
    d.hr();
    d.line(`Comanda #${p.ticket || ''} - ${p.by || ''}`, { align: 'center' });
    return d.xmlBody();
  }

  if (job.kind === 'cambio') {
    if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
    if (p.moveFrom && p.moveItem) {
      if (d.logo) d.logo();
      d.line('*** MOVER PRODUCTO ***', { align: 'center', em: true, dw: true, dh: true });
      d.feed(1);
      d.line(`MESA ${p.moveFrom} > ${p.table}`, { align: 'center', em: true, dw: true, dh: true });
      d.hr();
      for (const i of p.items || []) {
        d.lines(wrap(`${i.q} ${i.n}`), { em: true, dh: true });
        if (i.note) d.lines(wrap('>> ' + String(i.note).toUpperCase()), { em: true });
      }
      d.hr();
      d.lines(wrap(`Entregar en la mesa ${p.table} (no preparar de nuevo).`), { align: 'center' });
      d.line(at, { align: 'center' });
      d.line(`${p.waiter ? 'Mesero: ' + p.waiter + ' · ' : ''}${p.by || ''}`, { align: 'center' });
      return d.xmlBody();
    }
    if (p.moveFrom) {
      if (d.logo) d.logo();
      d.line(p.join ? '*** JUNTAR MESAS ***' : '*** CAMBIO DE MESA ***', { align: 'center', em: true, dw: true, dh: true });
      d.feed(1);
      d.line(`MESA ${p.moveFrom} > ${p.table}`, { align: 'center', em: true, dw: true, dh: true });
      d.feed(1);
      d.lines(wrap(p.join ? `Los pedidos de la mesa ${p.moveFrom} ahora son de la mesa ${p.table}.` : `Lo pendiente de la mesa ${p.moveFrom} se entrega en la mesa ${p.table}.`), { align: 'center' });
      d.hr();
      d.line(at, { align: 'center' });
      d.line(`${p.waiter ? 'Mesero: ' + p.waiter + ' · ' : ''}${p.by || ''}`, { align: 'center' });
      return d.xmlBody();
    }
    d.logo();
    d.line('CAMBIO - MESA ' + (p.table || ''), { align: 'center', em: true, dw: true, dh: true });
    d.line(`${at} - Mesero: ${p.waiter || '-'}`, { align: 'center' });
    d.hr();
    // Izquierda: cantidad y producto. Derecha: qué hacer.
    const C = 5, row = (i, tag) => {
      const ls = wrap(i.n, W - C - tag.length - 1);
      d.lines(ls.map((l, k) => {
        const left = (k ? '' : String(i.q)).padEnd(C) + l;
        return k ? left : left + ' '.repeat(Math.max(1, W - left.length - tag.length)) + tag;
      }), { em: true, dh: true });
      if (i.note) d.lines(wrap('>> ' + String(i.note).toUpperCase(), W - C).map((l) => ' '.repeat(C) + l), { em: true });
    };
    d.st({ em: true }).line('CANT'.padEnd(C) + 'PRODUCTO');
    d.st().line('-'.repeat(W));
    for (const i of p.out || []) row(i, 'CAMBIAR');
    if ((p.out || []).length && (p.items || []).length) d.line(' '.repeat(C) + 'POR:', { em: true });
    for (const i of p.items || []) row(i, 'NUEVO');
    d.st();
    d.hr();
    d.line(`Cambio${p.ticket ? ' #' + p.ticket : ''} - ${p.by || ''}`, { align: 'center' });
    return d.xmlBody();
  }

  if (job.kind === 'precuenta') {
    const seats = Array.isArray(p.seats) ? p.seats.filter((g) => (g.items || []).length) : [];
    const who = [at, p.waiter, p.pax ? p.pax + ' pers.' : ''].filter(Boolean).join(' - ');
    if (seats.length) {
      // Todo en un solo papel: una sección por persona y el resumen general al final
      const n = seats.filter((g) => g.seat).length;
      const N = { efectivo: 'Efectivo', tarjeta: 'Tarjeta', qr: 'QR', mixto: 'Mixto' };
      head(d, 'PRECUENTA - MESA ' + (p.table || ''), p);
      d.st({ align: 'center' }).line(who);
      d.hr('=');
      seats.forEach((g, k) => {
        if (k) d.st().line('- '.repeat(W / 2));
        d.line(g.seat ? `PERSONA ${g.seat}${n > 1 ? ' DE ' + n : ''}` : 'SIN ASIGNAR', { align: 'center', em: true, dh: true });
        d.st();
        d.st();
        for (const i of g.items || []) d.lines(lr(`${i.q} ${i.n}`, money(i.t)), {});
        if (+g.svc) d.lines(lr('Servicio 10%', money(g.svc)));
        d.lines(lr('Total persona ' + (g.seat || ''), money(g.total)), { em: true });
        d.st();
        payPlan(d, g.method, +g.total);
        d.feed(1).line('NIT / CI: ______________________________');
        d.feed(1).line('Nombre: ________________________________');
      });
      d.hr('=');
      d.line('RESUMEN GENERAL', { align: 'center', em: true, dh: true });
      d.st();
      for (const g of seats) {
        let v = g.method; if (typeof v === 'string') { try { v = JSON.parse(v); } catch { v = { m: v }; } }
        d.lines(lr(`${g.seat ? 'Persona ' + g.seat : 'Sin asignar'}${v && v.m ? ' - ' + (N[v.m] || v.m) : ''}`, money(g.total)), {});
      }
      d.hr();
      d.lines(lr('Subtotal', money(p.sub)));
      if (+p.svc) d.lines(lr('Servicio 10%', money(p.svc)));
      d.lines(lr('TOTAL MESA', money(p.total)), { em: true, dh: true });
      d.st().hr();
      d.feed(1).line('No valido como factura - Sistema PayPos', { align: 'center' });
      return d.xmlBody();
    }
    head(d, 'PRECUENTA - MESA ' + (p.table || ''), p);
    d.line(who, { align: 'center' });
    d.hr();
    for (const i of p.items || []) d.lines(lr(`${i.q} ${i.n}`, money(i.t)), {});
    d.hr();
    d.lines(lr('Subtotal', money(p.sub)));
    if (+p.svc) d.lines(lr('Servicio 10%', money(p.svc)));
    d.lines(lr('TOTAL', money(p.total)), { em: true });
    payPlan(d, p.method, +p.total);
    d.st().hr();
    d.line('Datos para su factura:', { em: true }).st();
    d.feed(1).line('NIT / CI: ______________________________');
    d.feed(1).line('Nombre o razon social:');
    d.feed(1).line('________________________________________');
    d.feed(1).line('Correo: ________________________________');
    d.feed(1).line('No valido como factura - Sistema PayPos', { align: 'center' });
    return d.xmlBody();
  }

  if (job.kind === 'factura') {
    // Mismo diseño que el comprobante en pantalla
    const c = p.customer || p.cust || {};
    const M = { efectivo: 'Efectivo', tarjeta: 'Tarjeta', qr: 'QR' };
    const inv = p.invoice || {};
    if (inv.cuf) {
      const e = p.emisor || {}, doc = (c.nit && c.nit !== '0') ? c.nit + (c.comp ? '-' + c.comp : '') : '0';
      if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
      d.logo();
      if (e.razon && e.razon !== 'DŌZO') d.lines(wrap(e.razon), { align: 'center', em: true });
      d.line('CASA MATRIZ', { align: 'center' });
      d.line('No. Punto de Venta ' + (e.punto_venta ?? 0), { align: 'center' });
      if (e.direccion) d.lines(wrap(e.direccion), { align: 'center' });
      if (e.telefono) d.line('Telf. ' + e.telefono, { align: 'center' });
      if (e.ciudad) d.line(e.ciudad, { align: 'center' });
      d.hr();
      d.line('FACTURA', { align: 'center', em: true, dw: true, dh: true });
      d.line('CON DERECHO A CRÉDITO FISCAL', { align: 'center', em: true });
      d.st({ align: 'center' });
      if (e.nit) d.line('NIT: ' + e.nit);
      d.line('FACTURA N°: ' + inv.numero, { em: true });
      d.line('CÓD. AUTORIZACIÓN:', { align: 'center' });
      d.lines(wrap(inv.cuf, W), { align: 'center' });
      d.hr();
      d.st();
      d.lines(wrap('NOMBRE/RAZÓN SOCIAL: ' + (c.name || 'S/N')));
      d.line('NIT/CI/CEX: ' + doc);
      d.line('COD. CLIENTE: ' + doc);
      d.line('FECHA DE EMISIÓN: ' + when(Date.parse(inv.fecha) || p.at));
      d.line(`Mesa ${p.table_id || p.table || ''}${p.seat ? ' · Persona ' + p.seat : ''}${(p.waiter_name || p.waiter) ? ' · ' + (p.waiter_name || p.waiter) : ''}`);
      d.hr();
      d.line('DETALLE', { align: 'center', em: true });
      // tabla: CANT | DESCRIPCIÓN | P.U. | TOTAL (el nombre largo sigue en la línea de abajo)
      const DW = W - 25, num = (v) => money(v).replace('Bs ', '');
      const row = (q, n, pu, t) => String(q).padEnd(5) + String(n).padEnd(DW) + String(pu).padStart(9) + String(t).padStart(11);
      d.line(row('CANT', 'DESCRIPCIÓN', 'P.U.', 'TOTAL'), { em: true });
      d.hr();
      const item = (q, n, pu) => {
        const ns = wrap(n, DW - 1);
        d.line(row(q, ns[0], num(pu), num(pu * q)));
        for (const x of ns.slice(1)) d.line(' '.repeat(5) + x);
      };
      for (const l of p.lines || []) item(l.q, l.n, l.p);
      if (+(p.svc ?? p.tip)) item(1, 'Servicio 10%', +(p.svc ?? p.tip));
      const ftot = +p.total || 0;
      d.hr();
      const sub = (+p.sub || 0) + (+(p.svc ?? p.tip) || 0);
      d.lines(lr('SUBTOTAL Bs', money(sub).replace('Bs ', '')));
      d.lines(lr('DESCUENTO Bs', money(p.disc).replace('Bs ', '')));
      d.lines(lr('TOTAL Bs', money(ftot).replace('Bs ', '')), { em: true });
      d.st();
      d.lines(lr('MONTO GIFT CARD Bs', '0,00'));
      d.lines(lr('MONTO A PAGAR Bs', money(ftot).replace('Bs ', '')), { em: true });
      d.st();
      d.lines(lr('IMPORTE BASE CRÉDITO FISCAL Bs', money(ftot).replace('Bs ', '')));
      d.feed(1);
      if (inv.literal) d.lines(wrap('Son: ' + inv.literal));
      d.hr();
      if (p.method === 'mixto' && p.split) {
        for (const k of ['efectivo', 'qr', 'tarjeta']) if (+p.split[k] > 0) d.lines(lr(M[k] || k, money(p.split[k])));
      } else d.lines(lr(M[p.method] || p.method || 'Pago', money(p.recv)));
      if (+p.change > 0) d.lines(lr('Cambio', money(p.change)));
      d.hr();
      // leyendas del SIAT juntas y en letra chica (fuente B, 64 columnas), como en las facturas de otros negocios
      const WB = Math.round(W * 4 / 3);
      d.raw([ESC, 0x4d, 1]);
      d.lines(wrap('ESTA FACTURA CONTRIBUYE AL DESARROLLO DEL PAÍS, EL USO ILÍCITO SERÁ SANCIONADO PENALMENTE DE ACUERDO A LEY', WB), { align: 'center', em: true });
      d.lines(wrap('Ley N° 453: El proveedor debe brindar atención sin discriminación, con respeto, calidez y cordialidad a los usuarios y consumidores.', WB), { align: 'center' });
      d.lines(wrap('"Este documento es la Representación Gráfica de un Documento Fiscal Digital emitido en una modalidad de facturación en línea"', WB), { align: 'center', em: true });
      d.raw([ESC, 0x4d, 0]);
      const qrUrl = e.nit && p.qr_base ? `${p.qr_base}?nit=${e.nit}&cuf=${inv.cuf}&numero=${inv.numero}&t=2` : inv.url;
      if (qrUrl && d.qr) { d.feed(1); d.qr(qrUrl); }
      if (inv.env === 'sandbox') d.line('*** PRUEBA - SIN VALOR LEGAL ***', { align: 'center', em: true });
      d.line('Factura generada por sopglide', { align: 'center' });
      return d.xmlBody();
    }
    if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
    d.logo();
    d.line('Resto bar', { align: 'center' });
    d.line('Nota de venta N° ' + (p.id || ''), { align: 'center' });
    d.lines(wrap(`${at} · Mesa ${p.table_id || p.table || ''}${p.seat ? ' · Persona ' + p.seat : ''}${(p.waiter_name || p.waiter) ? ' · ' + (p.waiter_name || p.waiter) : ''}`), { align: 'center' });
    d.hr();
    d.line('Cliente: ' + (c.name || 'S/N'), { align: 'left' });
    d.line('NIT/CI: ' + (c.nit || '0') + (c.comp ? '-' + c.comp : ''));
    d.hr();
    const QW = 6, AW = 13, DW = W - QW - AW;
    const row = (q, det, amt) => {
      const ls = wrap(det, DW - 1);
      return ls.map((l, k) => (k ? ''.padEnd(QW) : String(q).padEnd(QW)) + l.padEnd(DW) + (k === ls.length - 1 ? plain(amt).padStart(AW) : ''.padStart(AW)));
    };
    d.lines(row('Cant.', 'Detalle', 'Importe'), { em: true });
    d.st();
    for (const l of p.lines || []) d.lines(row(l.q, l.n, money(l.p * l.q)));
    d.hr();
    d.lines(lr('Subtotal', money(p.sub)));
    if (+p.disc) d.lines(lr('Descuento', '-' + money(p.disc)));
    if (+(p.svc ?? p.tip)) d.lines(lr('Servicio 10%', money(p.svc ?? p.tip)));
    d.hr('=');
    d.lines(lr('TOTAL', money(p.total), Math.floor(W / 2)), { em: true, dw: true, dh: true });
    d.st();
    if (p.method === 'mixto' && p.split) {
      for (const k of ['efectivo', 'qr', 'tarjeta']) if (+p.split[k] > 0) d.lines(lr(M[k] || k, money(p.split[k])));
      if (+p.change > 0) d.lines(lr('Cambio', money(p.change)));
    } else {
      d.lines(lr(M[p.method] || p.method || 'Pago', money(p.recv)));
      if (p.method === 'efectivo') d.lines(lr('Cambio', money(p.change)));
    }
    if (inv.estado === 'ERROR') { d.feed(1); d.lines(wrap('NOTA DE VENTA - Factura no emitida todavía. Se reintentará desde Caja.'), { align: 'center' }); }
    d.feed(1);
    d.line('Gracias por su visita · Sistema PayPos', { align: 'center' });
    return d.xmlBody();
  }

  if (job.kind === 'cierre') {
    const r = p, by = r.by || {}, cnt = r.cnt || {};
    // propina por método (tipBy): lo esperado = ventas + propina, igual que en pantalla
    const tb = r.tipBy || {}, tE = +tb.efectivo || 0, tK = +tb.tarjeta || 0, tQ = +tb.qr || 0, tT = tE + tK + tQ, hasT = !!r.tipBy && tT > 0.005;
    const r2 = (n) => Math.round(n * 100) / 100, sale = r2((+by.efectivo || 0) + (+by.tarjeta || 0) + (+by.qr || 0));
    const dl = (v) => Math.abs(+v || 0) < 0.005 ? 'Cuadra' : (+v > 0 ? 'Sobra ' : 'Falta ') + money(Math.abs(+v));
    head(d, 'CIERRE DE CAJA N ' + (r.id || ''), p);
    d.line('Apertura: ' + when(r.opened, tz), { align: 'center' });
    d.line('Cierre:   ' + when(r.closed, tz), { align: 'center' });
    d.st().hr();
    [['Tickets', String(r.tickets ?? 0)], ...(+r.disc ? [['Descuentos', '-' + money(r.disc)]] : [])].forEach(([a, b]) => d.lines(lr(a, b)));
    if (hasT) { d.lines(lr('Ventas', money(sale))); d.lines(lr('+ Propina', money(tT))); }
    d.lines(lr(hasT ? 'TOTAL COBRADO' : 'VENTA REAL', money(hasT ? r2(sale + tT) : r.gross)), { em: true }).st();
    d.hr();
    [['efectivo', 'Efectivo'], ['tarjeta', 'Tarjeta'], ['qr', 'QR']].forEach(([k, l]) => d.lines(lr(`${l} (${cnt[k] || 0})`, money(by[k]))));
    d.hr();
    [['Fondo inicial', money(r.fondo)], ['+ Ventas efectivo', money(by.efectivo)], ...(hasT ? [['+ Propina efectivo', money(tE)]] : []), ['+ Ingresos', money(r.ins)], ['- Salidas', money(r.outs)],
     ['Efectivo esperado', money(hasT ? r2((+r.expCash || 0) + tE) : r.expCash)], ['Efectivo contado', money(r.cash)], ['Diferencia efectivo', dl(r.dc)],
]
      .forEach(([a, b]) => d.lines(lr(a, b)));
    d.hr();
    if (hasT) { d.lines(lr('Ventas tarjeta', money(by.tarjeta))); d.lines(lr('+ Propina tarjeta', money(tK))); }
    d.lines(lr('Tarjeta esperada', money(hasT ? r2((+by.tarjeta || 0) + tK) : by.tarjeta)), { em: true }); d.st();
    [['Tarjeta contada', money(r.card)], ['Diferencia tarjeta', dl(r.dk)]].forEach(([a, b]) => d.lines(lr(a, b)));
    d.hr();
    if (hasT) { d.lines(lr('Ventas QR', money(by.qr))); d.lines(lr('+ Propina QR', money(tQ))); }
    d.lines(lr('QR esperado', money(hasT ? r2((+by.qr || 0) + tQ) : by.qr)), { em: true }); d.st();
    [['QR contado', money(r.qr)], ['Diferencia QR', dl(r.dq)]].forEach(([a, b]) => d.lines(lr(a, b)));
    d.hr();
    d.lines(lr('RESULTADO', dl(r.diffTotal)), { em: true }).st();
    if ((r.moves || []).length) { d.hr(); d.line('Movimientos', { align: 'center' }).st(); r.moves.forEach((m) => d.lines(lr(m.motivo || '', (m.type === 'in' ? '+' : '-') + money(m.amt)))); }
    const den = Object.entries(r.denoms || {}).filter(([, n]) => +n);
    if (den.length) { d.hr(); d.line('Conteo de efectivo', { align: 'center' }).st(); den.sort((a, b) => b[0] - a[0]).forEach(([v, n]) => d.lines(lr(`${n} x Bs ${String(v).replace('.', ',')}`, money(v * n)))); }
    if (r.note) { d.hr(); d.lines(wrap('Obs.: ' + r.note)); }
    d.feed(2).line('Firma cajero: ____________________');
    d.line('Sistema PayPos', { align: 'center' });
    return d.xmlBody();
  }

  // prueba
  head(d, 'PRUEBA DE IMPRESIÓN', p);
  d.line(at, { align: 'center' });
  d.st().hr();
  d.lines(wrap(`Si lees esto, la impresora de ${String(job.target || '').toUpperCase()} esta conectada al puente de impresion.`));
  d.hr();
  d.line('Sistema PayPos', { align: 'center' });
  return d.xmlBody();
}

