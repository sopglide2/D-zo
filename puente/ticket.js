// Arma el ticket en comandos ESC/POS (Epson TM y compatibles, papel 80 mm).
// Mismo diseño que las tickets de la Edge Function pos-print.

let W = 48;      // columnas por línea (80 mm fuente A = 48; si sale cortado usa 42)
let ACC = true;  // true: imprime acentos y ñ (tabla WPC1252); false: sin acentos

const ascii = (s) => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '');
const plain = (s) => {
  let t = String(s ?? '').replace(/[Ōō]/g, (c) => c === 'Ō' ? 'O' : 'o').replace(/[–—]/g, '-').replace(/[“”]/g, '"').replace(/[‘’]/g, "'")
    .replace(/[·•]/g, '-').replace(/\r/g, '');
  if (!ACC) t = ascii(t).replace(/[«»]/g, '"').replace(/×/g, 'x');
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
class Doc {
  constructor() { this.b = [Buffer.from([ESC, 0x40])]; if (ACC) this.raw([ESC, 0x74, 16]); }
  raw(a) { this.b.push(Buffer.from(a)); return this; }
  st({ align = 'left', em = false, dw = false, dh = false, reverse = false } = {}) {
    return this.raw([ESC, 0x61, { left: 0, center: 1, right: 2 }[align], ESC, 0x45, em ? 1 : 0, GS, 0x21, (dw ? 0x10 : 0) | (dh ? 0x01 : 0), GS, 0x42, reverse ? 1 : 0]);
  }
  text(s) { this.b.push(Buffer.from(plain(s) + '\n', ACC ? 'latin1' : 'ascii')); return this; }
  line(s = '', o) { if (o) this.st(o); return this.text(s); }
  lines(arr, o) { if (o) this.st(o); arr.forEach((l) => this.text(l)); return this; }
  hr(ch = '-') { return this.line(ch.repeat(W), {}); }
  feed(n = 1) { return this.raw([ESC, 0x64, n]); }
  // xmlBody: mismo nombre que en la Edge Function; aquí devuelve los bytes ESC/POS con corte de papel
  xmlBody() { this.st().feed(4).raw([GS, 0x56, 66, 0]); return Buffer.concat(this.b); }
}

function head(d, title, p) {
  if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
  d.line('DOZO', { align: 'center', em: true, dw: true, dh: true });
  d.line(title, { align: 'center', em: true });
}

export function renderTicket(job, opts = {}) {
  W = opts.columnas || 48; ACC = opts.acentos !== false; const tz = opts.zona || 'America/La_Paz';
  const p = job.payload || {}, d = new Doc();
  const at = when(p.at || Date.parse(job.created_at) || Date.now(), tz);

  if (job.kind === 'comanda') {
    if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
    d.line(String(p.station || job.target || '').toUpperCase(), { align: 'center', em: true, reverse: true });
    d.feed(1);
    d.line('MESA ' + (p.table || ''), { align: 'center', em: true, dw: true, dh: true });
    d.feed(1);
    d.line(at, { align: 'center' });
    d.line(`Mesero: ${p.waiter || '-'}${p.pax ? ' - ' + p.pax + ' pers.' : ''}`, { align: 'center' });
    d.hr();
    for (const i of p.items || []) {
      const ls = wrap(`${i.q} x ${i.n}`, Math.floor(W / 2));
      d.lines(ls, { em: true, dh: true });
      if (i.note) d.lines(wrap('  >> ' + i.note), { em: true });
    }
    d.hr();
    d.line(`Comanda #${p.ticket || ''} - ${p.by || ''}`, { align: 'center' });
    return d.xmlBody();
  }

  if (job.kind === 'precuenta') {
    head(d, 'PRECUENTA - MESA ' + (p.table || ''), p);
    d.line(`${at} - ${p.waiter || ''}${p.pax ? ' - ' + p.pax + ' pers.' : ''}`, { align: 'center' });
    d.hr();
    for (const i of p.items || []) d.lines(lr(`${i.q} ${i.n}`, money(i.t)), {});
    d.hr();
    d.lines(lr('Subtotal', money(p.sub)));
    d.lines(lr('Servicio 10%', money(p.svc)));
    d.lines(lr('TOTAL', money(p.total)), { em: true });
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
    const c = p.customer || p.cust || {};
    head(d, 'NOTA DE VENTA N ' + (p.id || ''), p);
    d.line(`${at} - Mesa ${p.table_id || p.table || ''}`, { align: 'center' });
    if (p.waiter_name || p.waiter) d.line('Mesero: ' + (p.waiter_name || p.waiter), { align: 'center' });
    d.hr();
    d.line('Cliente: ' + (c.name || 'S/N'), { align: 'left' });
    d.line('NIT/CI: ' + (c.nit || '0') + (c.comp ? '-' + c.comp : ''));
    d.hr();
    for (const l of p.lines || []) d.lines(lr(`${l.q} ${l.n}`, money(l.p * l.q)));
    d.hr();
    d.lines(lr('Subtotal', money(p.sub)));
    if (+p.disc) d.lines(lr('Descuento', '-' + money(p.disc)));
    d.lines(lr('Servicio 10%', money(p.svc ?? p.tip)));
    d.lines(lr('TOTAL', money(p.total)), { em: true });
    d.st();
    const M = { efectivo: 'Efectivo', tarjeta: 'Tarjeta', qr: 'QR' };
    d.lines(lr(M[p.method] || p.method || 'Pago', money(p.recv)));
    if (p.method === 'efectivo') d.lines(lr('Cambio', money(p.change)));
    if (p.cashier_name) d.line('Cajero: ' + p.cashier_name);
    d.hr();
    d.lines(wrap('Factura pendiente de emision en SIAT' + (c.email ? ' - se enviara a ' + c.email : '')), { align: 'center' });
    d.line('Gracias por su visita - Sistema PayPos');
    return d.xmlBody();
  }

  if (job.kind === 'cierre') {
    const r = p, by = r.by || {}, cnt = r.cnt || {};
    const dl = (v) => Math.abs(+v || 0) < 0.005 ? 'Cuadra' : (+v > 0 ? 'Sobra ' : 'Falta ') + money(Math.abs(+v));
    head(d, 'CIERRE DE CAJA N ' + (r.id || ''), p);
    d.line('Apertura: ' + when(r.opened, tz), { align: 'center' });
    d.line('Cierre:   ' + when(r.closed, tz), { align: 'center' });
    d.st().hr();
    [['Tickets', String(r.tickets ?? 0)], ['Ventas (sin servicio)', money(r.net)], ...(+r.disc ? [['Descuentos', '-' + money(r.disc)]] : []),
     ['Servicio 10%', money(r.svc)]].forEach(([a, b]) => d.lines(lr(a, b)));
    d.lines(lr('TOTAL COBRADO', money(r.gross)), { em: true }).st();
    d.hr();
    [['efectivo', 'Efectivo'], ['tarjeta', 'Tarjeta'], ['qr', 'QR']].forEach(([k, l]) => d.lines(lr(`${l} (${cnt[k] || 0})`, money(by[k]))));
    d.hr();
    [['Fondo inicial', money(r.fondo)], ['+ Ventas efectivo', money(by.efectivo)], ['+ Ingresos', money(r.ins)], ['- Salidas', money(r.outs)],
     ['Efectivo esperado', money(r.expCash)], ['Efectivo contado', money(r.cash)], ['Diferencia efectivo', dl(r.dc)],
     ['Tarjeta declarada', money(r.card)], ['Diferencia tarjeta', dl(r.dk)], ['QR declarado', money(r.qr)], ['Diferencia QR', dl(r.dq)]]
      .forEach(([a, b]) => d.lines(lr(a, b)));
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

