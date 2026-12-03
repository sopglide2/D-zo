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
      if (i.note) d.lines(wrap('  >> ' + String(i.note).toUpperCase()), { em: true });
    }
    d.hr();
    d.line(`Comanda #${p.ticket || ''} - ${p.by || ''}`, { align: 'center' });
    return d.xmlBody();
  }

  if (job.kind === 'cambio') {
    if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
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
    // Mismo diseño que el comprobante en pantalla
    const c = p.customer || p.cust || {};
    const M = { efectivo: 'Efectivo', tarjeta: 'Tarjeta', qr: 'QR' };
    const inv = p.invoice || {};
    if (inv.cuf) {
      const e = p.emisor || {}, doc = (c.nit && c.nit !== '0') ? c.nit + (c.comp ? '-' + c.comp : '') : '0';
      if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
      d.line('D O Z O', { align: 'center', em: true, dw: true, dh: true });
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
      d.line(`Mesa ${p.table_id || p.table || ''}${(p.waiter_name || p.waiter) ? ' · ' + (p.waiter_name || p.waiter) : ''}`);
      d.hr();
      d.line('DETALLE', { align: 'center', em: true });
      d.st();
      for (const l of p.lines || []) {
        d.lines(wrap(l.n), { em: true }); d.st();
        d.lines(lr(`${l.q} x ${money(l.p).replace('Bs ', '')} - 0,00`, money(l.p * l.q).replace('Bs ', '')));
      }
      if (+(p.svc ?? p.tip)) { d.lines(wrap('Servicio 10%'), { em: true }); d.st(); d.lines(lr(`1 x ${money(p.svc ?? p.tip).replace('Bs ', '')} - 0,00`, money(p.svc ?? p.tip).replace('Bs ', ''))); }
      d.hr();
      const sub = (+p.sub || 0) + (+(p.svc ?? p.tip) || 0);
      d.lines(lr('SUBTOTAL Bs', money(sub).replace('Bs ', '')));
      d.lines(lr('DESCUENTO Bs', money(p.disc).replace('Bs ', '')));
      d.lines(lr('TOTAL Bs', money(p.total).replace('Bs ', '')), { em: true });
      d.st();
      d.lines(lr('MONTO GIFT CARD Bs', '0,00'));
      d.lines(lr('MONTO A PAGAR Bs', money(p.total).replace('Bs ', '')), { em: true });
      d.st();
      d.lines(lr('IMPORTE BASE CRÉDITO FISCAL Bs', money(p.total).replace('Bs ', '')));
      d.feed(1);
      if (inv.literal) d.lines(wrap('Son: ' + inv.literal));
      d.hr();
      if (p.method === 'mixto' && p.split) {
        for (const k of ['efectivo', 'qr', 'tarjeta']) if (+p.split[k] > 0) d.lines(lr(M[k] || k, money(p.split[k])));
      } else d.lines(lr(M[p.method] || p.method || 'Pago', money(p.recv)));
      if (+p.change > 0) d.lines(lr('Cambio', money(p.change)));
      d.hr();
      d.lines(wrap('ESTA FACTURA CONTRIBUYE AL DESARROLLO DEL PAÍS, EL USO ILÍCITO SERÁ SANCIONADO PENALMENTE DE ACUERDO A LEY'), { align: 'center' });
      d.feed(1);
      d.lines(wrap('Ley N° 453: El proveedor debe brindar atención sin discriminación, con respeto, calidez y cordialidad a los usuarios y consumidores.'), { align: 'center' });
      d.feed(1);
      d.lines(wrap('"Este documento es la Representación Gráfica de un Documento Fiscal Digital emitido en una modalidad de facturación en línea"'), { align: 'center' });
      const qrUrl = e.nit && p.qr_base ? `${p.qr_base}?nit=${e.nit}&cuf=${inv.cuf}&numero=${inv.numero}&t=2` : inv.url;
      if (qrUrl && d.qr) { d.feed(1); d.qr(qrUrl); }
      if (inv.env === 'sandbox') d.line('*** PRUEBA - SIN VALOR LEGAL ***', { align: 'center', em: true });
      d.line('Gracias por su visita · Sistema PayPos', { align: 'center' });
      return d.xmlBody();
    }
    if (p.copia) d.line('*** COPIA ***', { align: 'center', em: true });
    d.line('D O Z O', { align: 'center', em: true, dw: true, dh: true });
    d.line('Resto bar', { align: 'center' });
    d.line('Nota de venta N° ' + (p.id || ''), { align: 'center' });
    d.lines(wrap(`${at} · Mesa ${p.table_id || p.table || ''}${(p.waiter_name || p.waiter) ? ' · ' + (p.waiter_name || p.waiter) : ''}`), { align: 'center' });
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
    d.lines(lr('Servicio 10%', money(p.svc ?? p.tip)));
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
    d.feed(1);
    d.lines(wrap(inv.estado === 'ERROR' ? 'NOTA DE VENTA - Factura no emitida todavía. Se reintentará desde Caja.' : 'Factura pendiente de emisión en SIAT' + (c.email ? ' · se enviará a ' + c.email : '')), { align: 'center' });
    d.feed(1);
    d.line('Gracias por su visita · Sistema PayPos', { align: 'center' });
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
  head(d, 'PRUEBA DE IMPRESIÓN', p);
  d.line(at, { align: 'center' });
  d.st().hr();
  d.lines(wrap(`Si lees esto, la impresora de ${String(job.target || '').toUpperCase()} esta conectada al puente de impresion.`));
  d.hr();
  d.line('Sistema PayPos', { align: 'center' });
  return d.xmlBody();
}

