// Ticket del cierre de caja como imagen (1080x1350) para WhatsApp.
// Diseño elegido por el dueño: ticket claro, tabla Medio de pago | Esperado | Contado | Diferencia,
// fondo de caja aparte, firma Sopglide. Se dibuja con satori (árbol de objetos, sin React).
/* eslint-disable @typescript-eslint/no-explicit-any */

const r2 = (n: number) => Math.round((Number(n) || 0) * 100) / 100;
const num = (n: number) => Math.abs(r2(n)).toLocaleString('es-BO', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const sgn = (n: number) => (r2(n) < 0 ? '−' : r2(n) > 0 ? '+' : '') + num(n);
const DIAS = ['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'];
const bo = (ms: number) => new Date(ms - 4 * 3600e3); // hora de Bolivia (UTC-4)
const hm = (d: Date) => String(d.getUTCHours()).padStart(2, '0') + ':' + String(d.getUTCMinutes()).padStart(2, '0');

export type Fila = { n: string; esp: number; con: number; dif: number };
export type Extras = { prom: number; propina: number; top: { n: string; q: number }[]; mesero: { n: string; v: number } | null; pico: string; vs: number | null };
export type Datos = { fecha: string; total: number; filas: Fila[]; fondo: number; ins: number; outs: number; dif: number; tickets: number; cerro: string; hora: string; x: Extras };

// Datos de más: promedio, propina, más vendidos, mejor mesero, hora pico y comparación con la semana pasada.
// sales = pos_sales de la caja; antes = total de la caja de hace una semana (o null si no hubo).
export function extras(sales: any[], total: number, propina: number, antes: number | null): Extras {
  const prod = new Map<string, number>(), mes = new Map<string, number>(), hora = new Map<number, number>();
  for (const s of sales) {
    for (const l of s.lines || []) { const n = String(l.n || '').trim(); if (n) prod.set(n, (prod.get(n) || 0) + (+l.q || 0)); }
    const w = String(s.waiter_name || '').trim(); if (w) mes.set(w, (mes.get(w) || 0) + (+s.total || 0));
    const hh = bo(Date.parse(s.created_at)).getUTCHours(); hora.set(hh, (hora.get(hh) || 0) + 1);
  }
  const top = [...prod].sort((a, b) => b[1] - a[1]).slice(0, 3).map(([n, q]) => ({ n: n.charAt(0).toUpperCase() + n.slice(1), q }));
  const m = [...mes].sort((a, b) => b[1] - a[1])[0];
  const p = [...hora].sort((a, b) => b[1] - a[1])[0];
  return {
    prom: sales.length ? r2(total / sales.length) : 0, propina: r2(propina), top,
    mesero: m ? { n: m[0], v: r2(m[1]) } : null,
    pico: p ? `${String(p[0]).padStart(2, '0')}:00 a ${String((p[0] + 1) % 24).padStart(2, '0')}:00` : '',
    vs: antes && antes > 0 ? Math.round((total / antes - 1) * 100) : null,
  };
}

// Cifras del ticket a partir del report de pos_close_session.
// Todo sin fondo: el fondo de caja va aparte, así la tabla suma igual que "Total cobrado".
export function datos(r: any, sales: any[] = [], antes: number | null = null): Datos {
  const tip = r.tipBy || {}, by = r.by || {};
  const te = +tip.efectivo || 0, tk = +tip.tarjeta || 0, tq = +tip.qr || 0;
  const fondo = +r.fondo || 0, ins = +r.ins || 0, outs = +r.outs || 0;
  const vE = (+by.efectivo || 0) + te, vK = (+by.tarjeta || 0) + tk, vQ = (+by.qr || 0) + tq;
  const filas: Fila[] = [
    // efectivo esperado = ventas + propina + ingresos − gastos; contado = lo contado − fondo
    { n: 'Efectivo', esp: r2(vE + ins - outs), con: r2((+r.cash || 0) - fondo), dif: r2(+r.dc || 0) },
    { n: 'Tarjeta', esp: r2(vK), con: r2(+r.card || 0), dif: r2(+r.dk || 0) },
    { n: 'QR', esp: r2(vQ), con: r2(+r.qr || 0), dif: r2(+r.dq || 0) },
  ];
  const a = bo(+r.opened), c = bo(+r.closed);
  const total = r.tipBy ? r2(vE + vK + vQ) : r2(r.gross);
  return {
    fecha: `${DIAS[a.getUTCDay()]} ${a.getUTCDate()}/${a.getUTCMonth() + 1} · ${hm(a)} a ${hm(c)}`,
    total, filas, fondo, ins: r2(ins), outs: r2(outs), dif: r2(+r.diffTotal || 0),
    tickets: +r.tickets || 0, cerro: String(r.closed_by || '-'), hora: hm(c),
    x: extras(sales, total, te + tk + tq, antes),
  };
}

// colores del ticket
const C = { papel: '#fbf9f5', fondo: '#d9d4cb', tinta: '#1c1815', gris: '#6d645b', suave: '#9b9085', linea: '#e7e1d8', ok: '#2e7d4f', mal: '#b8441f', mas: '#2a5db0' };
const est = (d: number) => (Math.abs(d) < 0.005 ? 'ok' : d < 0 ? 'mal' : 'mas');

// h(): crea un nodo para satori
const limpio = (o: any) => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined));
const h = (type: string, style: any, ...children: any[]) => ({ type, props: { style: limpio({ display: 'flex', ...style }), children: children.flat().filter((x) => x !== null && x !== false) } });
const t = (s: string, style: any = {}) => h('div', style, s);

export const ALTO = 1560;
export function arbol(d: Datos, logo: string) {
  const W = { esp: 180, con: 180, dif: 190 };
  const mono = (s: any) => ({ fontFamily: 'JetBrains Mono', fontWeight: 500, fontSize: 28, ...s });
  const cab = (s: string, w?: number) => t(s, { width: w, flex: w ? undefined : 1, justifyContent: w ? 'flex-end' : 'flex-start', fontFamily: 'Inter', fontWeight: 600, fontSize: 17, letterSpacing: 2, color: C.suave });
  const sello = (k: string) => {
    if (k === 'ok') return h('div', { width: 34, height: 34, borderRadius: 17, background: C.ok, alignItems: 'center', justifyContent: 'center', marginLeft: 10 },
      { type: 'svg', props: { width: 18, height: 18, viewBox: '0 0 24 24', children: { type: 'path', props: { d: 'M5 12.5l4.5 4.5L19 7.5', stroke: '#fff', strokeWidth: 3.2, fill: 'none', strokeLinecap: 'round', strokeLinejoin: 'round' } } } });
    return h('div', { width: 34, height: 34, borderRadius: 17, background: k === 'mal' ? C.mal : C.mas, alignItems: 'center', justifyContent: 'center', marginLeft: 10, color: '#fff', fontFamily: 'Inter', fontWeight: 600, fontSize: 22 }, k === 'mal' ? '!' : '+');
  };
  const fila = (f: Fila) => h('div', { alignItems: 'center', padding: '22px 0', borderBottom: `1px solid ${C.linea}` },
    t(f.n, { flex: 1, fontFamily: 'Inter', fontWeight: 500, fontSize: 30, color: C.tinta }),
    t(num(f.esp), mono({ width: W.esp, justifyContent: 'flex-end', color: C.gris })),
    t(num(f.con), mono({ width: W.con, justifyContent: 'flex-end', color: C.tinta })),
    h('div', { width: W.dif, justifyContent: 'flex-end', alignItems: 'center' },
      t(sgn(f.dif), mono({ fontWeight: 600, fontSize: 26, color: C[est(f.dif) as 'ok'] })), sello(est(f.dif))));
  const sE = r2(d.filas.reduce((a, f) => a + f.esp, 0)), sC = r2(d.filas.reduce((a, f) => a + f.con, 0));
  const k = est(d.dif), col = C[k as 'ok'];
  const res = k === 'ok' ? 'CUADRADO' : k === 'mal' ? 'FALTANTE' : 'SOBRANTE';
  const resBg = k === 'ok' ? '#edf6f0' : k === 'mal' ? '#fdf1eb' : '#edf2fb', resBd = k === 'ok' ? '#c5e2cf' : k === 'mal' ? '#efcdbd' : '#c9d7f0';
  const aparte = (a: string, b: string) => h('div', { justifyContent: 'space-between', marginTop: 14, fontFamily: 'Inter', fontSize: 22, color: C.suave },
    t(a), t(b, { fontFamily: 'JetBrains Mono', fontWeight: 500, color: C.gris }));
  const dato = (a: string, b: string) => h('div', { flexDirection: 'column', alignItems: 'center', flex: 1 },
    t(a, { fontFamily: 'Inter', fontWeight: 500, fontSize: 18, letterSpacing: 4, color: '#8b7e71' }),
    t(b, { marginTop: 8, fontFamily: 'Fraunces', fontWeight: 500, fontSize: 44, color: C.tinta }));
  const punteada = h('div', { height: 0, borderTop: '3px dashed #d6cec3', margin: '28px 0' });

  return h('div', { width: 1080, height: ALTO, background: C.fondo, padding: '60px 90px', flexDirection: 'column' },
    h('div', { flexDirection: 'column', flex: 1, background: C.papel, borderRadius: 26, padding: '60px 70px 40px', boxShadow: '0 30px 60px rgba(60,40,20,0.18)' },
      t('DŌZO', { justifyContent: 'center', fontFamily: 'Outfit', fontWeight: 600, fontSize: 56, letterSpacing: 14, color: C.tinta }),
      t('CIERRE DE CAJA', { justifyContent: 'center', marginTop: 20, fontFamily: 'Inter', fontWeight: 500, fontSize: 22, letterSpacing: 6, color: '#8b7e71' }),
      t(d.fecha, { justifyContent: 'center', marginTop: 22, fontFamily: 'Inter', fontSize: 26, color: C.gris }),
      d.x.vs !== null ? h('div', { justifyContent: 'center', marginTop: 16 },
        t(`${d.x.vs >= 0 ? '▲' : '▼'} ${Math.abs(d.x.vs)}% vs. semana pasada`, { fontFamily: 'Inter', fontWeight: 600, fontSize: 20, padding: '8px 18px', borderRadius: 20,
          color: d.x.vs >= 0 ? C.ok : C.mal, background: d.x.vs >= 0 ? '#edf6f0' : '#fdf1eb' })) : null,
      punteada,
      h('div', { justifyContent: 'space-between' }, dato('TICKETS', String(d.tickets)), dato('PROMEDIO', 'Bs ' + num(d.x.prom)), dato('PROPINA', 'Bs ' + num(d.x.propina))),
      punteada,
      h('div', { paddingBottom: 16, borderBottom: `2px solid ${C.tinta}` }, cab('MEDIO DE PAGO'), cab('ESPERADO', W.esp), cab('CONTADO', W.con), cab('DIFERENCIA', W.dif)),
      d.filas.map(fila),
      h('div', { alignItems: 'center', paddingTop: 22, borderTop: `2px solid ${C.tinta}`, marginTop: -1 },
        t('Total', { flex: 1, fontFamily: 'Inter', fontWeight: 600, fontSize: 30, color: C.tinta }),
        t(num(sE), mono({ fontWeight: 600, width: W.esp, justifyContent: 'flex-end', color: C.gris })),
        t(num(sC), mono({ fontWeight: 600, width: W.con, justifyContent: 'flex-end', color: C.tinta })),
        t(sgn(d.dif), mono({ fontWeight: 600, fontSize: 26, width: W.dif, justifyContent: 'flex-end', color: col }))),
      h('div', { flexDirection: 'column', marginTop: 8 },
        d.fondo ? aparte('Fondo de caja (aparte)', 'Bs ' + num(d.fondo)) : null,
        d.ins ? aparte('Ingresos de caja (en efectivo)', '+' + num(d.ins)) : null,
        d.outs ? aparte('Gastos de caja (en efectivo)', '−' + num(d.outs)) : null),
      h('div', { marginTop: 24, justifyContent: 'space-between', alignItems: 'center', borderRadius: 18, padding: '24px 30px', background: resBg, border: `2px solid ${resBd}` },
        t(res, { fontFamily: 'Inter', fontWeight: 500, fontSize: 24, letterSpacing: 4, color: col }),
        t(k === 'ok' ? '✓' : 'Bs ' + num(d.dif), { fontFamily: k === 'ok' ? 'Inter' : 'JetBrains Mono', fontWeight: 600, fontSize: 40, color: col })),
      d.x.top.length ? h('div', { flexDirection: 'column', marginTop: 30 },
        t('MÁS VENDIDOS', { fontFamily: 'Inter', fontWeight: 600, fontSize: 17, letterSpacing: 2, color: C.suave, marginBottom: 6 }),
        d.x.top.map((p, i) => h('div', { alignItems: 'center', padding: '12px 0', borderBottom: `1px solid ${C.linea}` },
          t(String(i + 1), { width: 40, fontFamily: 'Fraunces', fontWeight: 500, fontSize: 28, color: '#b3a796' }),
          t(p.n, { flex: 1, fontFamily: 'Inter', fontWeight: 500, fontSize: 26, color: C.tinta }),
          t('× ' + p.q, mono({ fontSize: 24, color: C.gris }))))) : null,
      h('div', { justifyContent: 'space-between', marginTop: 18, fontFamily: 'Inter', fontSize: 22, color: C.suave },
        t(d.x.mesero ? `Mejor mesero: ${d.x.mesero.n}` : ''), t(d.x.pico ? `Hora pico: ${d.x.pico}` : '')),
      t(`Cerró ${d.cerro} · ${d.hora}`, { justifyContent: 'center', marginTop: 26, fontFamily: 'Inter', fontSize: 22, color: C.suave }),
      h('div', { justifyContent: 'center', alignItems: 'center', marginTop: 20 },
        h('div', { width: 60, height: 60, borderRadius: 17, background: '#2a2d32', alignItems: 'center', justifyContent: 'center', boxShadow: '0 6px 14px rgba(30,25,20,0.18)' },
          { type: 'img', props: { src: logo, width: 52, height: 52, style: { borderRadius: 12 } } }),
        t('Sopglide', { marginLeft: 16, fontFamily: 'Outfit', fontWeight: 500, fontSize: 32, letterSpacing: 4, color: '#2a2d32' }))));
}

// Fuentes (Google Fonts, TTF). Se bajan una vez por arranque de la función.
const CSS = 'https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600&family=Outfit:wght@500;600&family=Fraunces:opsz,wght@144,500&family=JetBrains+Mono:wght@500;600';
let cache: any[] | null = null;
export async function fuentes() {
  if (cache) return cache;
  const css = await (await fetch(CSS, { headers: { 'User-Agent': 'Mozilla/4.0' } })).text();
  const out: any[] = [];
  for (const m of css.matchAll(/font-family: '([^']+)';[^}]*?font-weight: (\d+);[^}]*?src: url\(([^)]+)\)/g)) {
    out.push({ name: m[1], weight: +m[2], style: 'normal', data: await (await fetch(m[3])).arrayBuffer() });
  }
  cache = out;
  return out;
}
