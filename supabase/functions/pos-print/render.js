// Convierte un trabajo de impresión (comanda, precuenta, factura, cierre, prueba)
// en ePOS-Print XML para impresoras Epson TM (papel 80 mm).
// Sin acentos: así sale bien en cualquier tabla de caracteres de la impresora.

export const W = 42; // columnas por línea (fuente A, 80 mm; seguro para TM-m30 y TM-T88)

const plain = (s) => String(s ?? '')
  .normalize('NFD').replace(/[̀-ͯ]/g, '')
  .replace(/[Ōō]/g, 'O').replace(/[–—]/g, '-').replace(/[“”«»]/g, '"').replace(/[‘’]/g, "'")
  .replace(/[×]/g, 'x').replace(/[·•]/g, '-').replace(/[^\x20-\x7E\n]/g, '');
const xml = (s) => plain(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

const money = (n) => 'Bs ' + (Math.round((+n || 0) * 100) / 100).toFixed(2).replace('.', ',').replace(/\B(?=(\d{3})+(?!\d))/g, '.');
const pad2 = (n) => String(n).padStart(2, '0');
const when = (ms, tz = 'America/La_Paz') => {
  const d = new Date(ms || Date.now());
  try {
    return new Intl.DateTimeFormat('es-BO', { timeZone: tz, day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false }).format(d).replace(',', '');
  } catch (_) { return `${pad2(d.getDate())}/${pad2(d.getMonth() + 1)}/${d.getFullYear()} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`; }
};

// líneas que no pasan del ancho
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
// izquierda ... derecha
function lr(a, b, w = W) {
  b = plain(b); const room = w - b.length - 1;
  const la = wrap(a, Math.max(8, room));
  return la.map((l, i) => i === la.length - 1 ? l + ' '.repeat(Math.max(1, w - l.length - b.length)) + b : l);
}

class Doc {
  constructor() { this.x = []; }
  raw(s) { this.x.push(s); return this; }
  st({ align = 'left', em = false, dw = false, dh = false, reverse = false } = {}) {
    return this.raw(`<text align="${align}"/><text em="${em}" reverse="${reverse}"/><text dw="${dw}" dh="${dh}"/>`);
  }
  line(s = '', o) { if (o) this.st(o); return this.raw(`<text>${xml(s)}&#10;</text>`); }
  lines(arr, o) { if (o) this.st(o); arr.forEach((l) => this.raw(`<text>${xml(l)}&#10;</text>`)); return this; }
  hr(ch = '-') { return this.line(ch.repeat(W), {}); }
  feed(n = 1) { return this.raw(`<feed line="${n}"/>`); }
  xmlBody() { this.st().feed(2).raw('<cut type="feed"/>'); return this.x.join(''); }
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

function head(d, title, p) {
  if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
  d.line('DOZO', { align: 'center', em: true, dw: true, dh: true });
  d.line(title, { align: 'center', em: true });
}

export function renderJob(job, tz) {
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
      if (i.note) d.lines(wrap('  >> ' + String(i.note).toUpperCase()), { em: true });
    }
    d.hr();
    d.line(`Comanda #${p.ticket || ''} - ${p.by || ''}`, { align: 'center' });
    return d.xmlBody();
  }

  if (job.kind === 'cambio') {
    if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
    if (p.moveFrom) {
      if (d.logo) d.logo();
      d.line(String(p.station || job.target || '').toUpperCase(), { align: 'center', em: true, reverse: true });
      d.feed(1);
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
    d.line(String(p.station || job.target || '').toUpperCase(), { align: 'center', em: true, reverse: true });
    d.feed(1);
    d.line('*** CAMBIO ***', { align: 'center', em: true, dw: true, dh: true });
    d.line('MESA ' + (p.table || ''), { align: 'center', em: true, dw: true, dh: true });
    d.feed(1);
    d.line(at, { align: 'center' });
    d.line(`Mesero: ${p.waiter || '-'}`, { align: 'center' });
    d.hr();
    if ((p.out || []).length) {
      d.line('NO PREPARAR', { em: true, reverse: true });
      for (const i of p.out) d.lines(wrap(`${i.q} x ${i.n}`, Math.floor(W / 2)), { em: true, dh: true });
      d.st();
    }
    if ((p.items || []).length) {
      if ((p.out || []).length) d.feed(1);
      d.line('PREPARAR', { em: true, reverse: true });
      for (const i of p.items) {
        d.lines(wrap(`${i.q} x ${i.n}`, Math.floor(W / 2)), { em: true, dh: true });
        if (i.note) d.lines(wrap('  >> ' + String(i.note).toUpperCase()), { em: true });
      }
      d.st();
    }
    d.hr();
    d.line(`Cambio${p.ticket ? ' #' + p.ticket : ''} - ${p.by || ''}`, { align: 'center' });
    return d.xmlBody();
  }

  if (job.kind === 'precuenta') {
    head(d, 'PRECUENTA - MESA ' + (p.table || ''), p);
    d.line(`${at} - ${p.waiter || ''}${p.pax ? ' - ' + p.pax + ' pers.' : ''}`, { align: 'center' });
    d.hr();
    if (Array.isArray(p.seats) && p.seats.length) {
      for (const g of p.seats) {
        d.line(g.seat ? 'PERSONA ' + g.seat : 'SIN ASIGNAR', { em: true, reverse: true });
        for (const i of g.items || []) d.lines(lr(`${i.q} ${i.n}`, money(i.t)), {});
        d.lines(lr('Servicio 10%', money(g.svc)));
        d.lines(lr('Total persona', money(g.total)), { em: true });
        d.st();
        payPlan(d, g.method, +g.total);
        d.feed(1).line('NIT/CI: ____________ Nombre: ___________');
        d.hr();
      }
      d.line('TOTAL MESA', { em: true });
      d.st();
    } else {
      for (const i of p.items || []) d.lines(lr(`${i.q} ${i.n}`, money(i.t)), {});
      d.hr();
    }
    d.lines(lr('Subtotal', money(p.sub)));
    d.lines(lr('Servicio 10%', money(p.svc)));
    d.lines(lr('TOTAL', money(p.total)), { em: true });
    payPlan(d, p.method, +p.total);
    d.st().hr();
    if (!(Array.isArray(p.seats) && p.seats.length)) {
      d.line('Datos para su factura:', { em: true }).st();
      d.feed(1).line('NIT / CI: ______________________________');
      d.feed(1).line('Nombre o razon social:');
      d.feed(1).line('________________________________________');
      d.feed(1).line('Correo: ________________________________');
    }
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
    if (p.method === 'mixto' && p.split) {
      for (const k of ['efectivo', 'qr', 'tarjeta']) if (+p.split[k] > 0) d.lines(lr(M[k] || k, money(p.split[k])));
      if (+p.change > 0) d.lines(lr('Cambio', money(p.change)));
    } else {
      d.lines(lr(M[p.method] || p.method || 'Pago', money(p.recv)));
      if (p.method === 'efectivo') d.lines(lr('Cambio', money(p.change)));
    }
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
]
      .forEach(([a, b]) => d.lines(lr(a, b)));
    d.hr();
    d.lines(lr('Tarjeta esperada', money(by.tarjeta)), { em: true }); d.st();
    [['Tarjeta contada', money(r.card)], ['Diferencia tarjeta', dl(r.dk)]].forEach(([a, b]) => d.lines(lr(a, b)));
    d.hr();
    d.lines(lr('QR esperado', money(by.qr)), { em: true }); d.st();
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
  head(d, 'PRUEBA DE IMPRESION', p);
  d.line(at, { align: 'center' });
  d.st().hr();
  d.lines(wrap(`Si lees esto, la impresora de ${String(job.target || '').toUpperCase()} esta conectada directo al sistema, sin computadora.`));
  d.hr();
  d.line('Sistema PayPos', { align: 'center' });
  return d.xmlBody();
}

// Respuesta completa para Server Direct Print (varios trabajos en una sola consulta)
export function printRequestXML(jobs, tz) {
  const body = jobs.map((j) =>
    `<ePOSPrint><Parameter><devid>local_printer</devid><timeout>10000</timeout><printjobid>j${j.id}</printjobid></Parameter>` +
    `<PrintData><epos-print xmlns="http://www.epson-pos.com/schemas/2011/03/epos-print">${renderJob(j, tz)}</epos-print></PrintData></ePOSPrint>`).join('');
  return `<?xml version="1.0" encoding="utf-8"?><PrintRequestInfo Version="2.00">${body}</PrintRequestInfo>`;
}

// Lee la confirmación de la impresora: { ok:[ids], fail:[ids] }
export function parseResponse(text) {
  const ok = [], fail = [];
  const re = /<ePOSPrint>([\s\S]*?)<\/ePOSPrint>/g; let m;
  while ((m = re.exec(text || ''))) {
    const id = (/<printjobid>\s*j?(\d+)\s*<\/printjobid>/.exec(m[1]) || [])[1];
    if (!id) continue;
    const success = /success\s*=\s*"true"/i.test(m[1]);
    (success ? ok : fail).push(Number(id));
  }
  return { ok, fail };
}
