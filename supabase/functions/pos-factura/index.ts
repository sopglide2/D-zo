// Edge Function "pos-factura": emite la factura SIAT de una venta a través de factura.bo
// La llama la base de datos (pg_net) al cobrar, o desde Caja con "Reintentar".
// La API Key vive en pos_secrets (solo servidor). Es idempotente: si la venta ya tiene CUF, no vuelve a facturar.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
  auth: { persistSession: false },
});
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { 'Content-Type': 'application/json' } });
const r2 = (n: number) => Math.round(n * 100) / 100;

Deno.serve(async (req) => {
  let saleId = 0, dry = false, fixed = false;
  try { const b = await req.json(); saleId = Number(b.sale) || 0; dry = b.dry === true; } catch { /* */ }
  if (!saleId) return json({ ok: false, error: 'venta no indicada' }, 400);

  let { data: sale, error: e0 } = await db.from('pos_sales').select('*').eq('id', saleId).maybeSingle();
  if (!sale) return json({ ok: false, error: 'venta no encontrada', detalle: e0?.message || null }, 404);

  const { data: cfgRow } = await db.from('pos_config').select('v').eq('k', 'factura').single();
  const cfg = cfgRow?.v || {};
  const prod = cfg.env === 'prod';
  const { data: keyRow } = await db.from('pos_secrets').select('v').eq('k', prod ? 'facturabo_key_prod' : 'facturabo_key').single();
  const api = cfg.api || 'https://apisandbox.factura.bo';

  // Anular (y, si se pidió, volver a emitir con los datos corregidos)
  if (sale.invoice?.estado === 'ANULANDO') {
    const inv = sale.invoice, prev = inv.prev || {};
    try {
      const r = await fetch(`${api}/v1/facturas/${encodeURIComponent(inv.anular_cuf)}/anular`, {
        method: 'POST', headers: { 'X-API-KEY': keyRow?.v || '', 'Content-Type': 'application/json' },
        body: JSON.stringify({ motivo: Number(inv.motivo) || 1, sucursal: cfg.emisor?.sucursal ?? 0, punto_venta: cfg.emisor?.punto_venta ?? 0 }),
        signal: AbortSignal.timeout(40000),
      });
      const o = await r.json().catch(() => ({}));
      if (!r.ok || !o.ok) throw new Error(o?.detail?.mensaje || o?.error?.mensaje || (typeof o?.error === 'string' ? o.error : '') || `HTTP ${r.status}`);
    } catch (e) {
      // no se pudo anular: la factura sigue vigente
      await db.from('pos_sales').update({ invoice: { ...prev, anular_error: String((e as Error).message || e).slice(0, 200), anular_at: Date.now() } }).eq('id', sale.id);
      return json({ ok: false, error: 'No se pudo anular: ' + (e as Error).message });
    }
    const anuladas = [...(inv.anuladas || []), { numero: prev.numero, cuf: prev.cuf, total: prev.total, motivo: inv.motivo, por: inv.by || '', at: Date.now() }];
    if (!inv.redo) {
      await db.from('pos_sales').update({ invoice: { estado: 'ANULADA', anuladas } }).eq('id', sale.id);
      return json({ ok: true, anulada: prev.numero });
    }
    fixed = true; // factura corregida: no se imprime sola, la caja elige "Imprimir" o "Listo"
    const dd = inv.data || {};
    await db.from('pos_sales').update({
      disc: dd.disc, svc: dd.svc, total: dd.total, recv: dd.total, change: 0, method: dd.method, split: dd.split ?? null,
      customer: dd.customer || sale.customer, invoice: { estado: 'ENVIANDO', anuladas },
    }).eq('id', sale.id);
    ({ data: sale } = await db.from('pos_sales').select('*').eq('id', saleId).maybeSingle());
    if (!sale) return json({ ok: false, error: 'venta no encontrada' }, 404);
  }

  if (sale.invoice?.cuf && !dry) return json({ ok: true, invoice: sale.invoice });
  if (sale.invoice?.estado === 'ANULADA' && !dry) return json({ ok: true, invoice: sale.invoice });
  if (Date.now() - Date.parse(sale.created_at) > 3 * 24 * 3600e3 && !(sale.invoice?.anuladas || []).length) return json({ ok: false, error: 'venta antigua' }, 400);
  const anuladas = sale.invoice?.anuladas || [];
  const firstTry = !sale.invoice || sale.invoice.estado === 'ENVIANDO' && !sale.invoice.intentos;

  // productos de la cuenta (con su código interno)
  let { data: items } = await db.from('pos_order_items').select('product_id,name,price,qty').eq('paid_sale', sale.id);
  if (!items || !items.length) ({ data: items } = await db.from('pos_order_items').select('product_id,name,price,qty').eq('order_id', sale.order_id));
  const grouped = new Map<string, { id: string; n: string; p: number; q: number }>();
  for (const i of items || []) {
    const k = `${i.product_id}|${i.price}`;
    const g = grouped.get(k) || { id: i.product_id, n: i.name, p: +i.price, q: 0 };
    g.q += +i.qty; grouped.set(k, g);
  }
  const lines = [...grouped.values()].filter((g) => g.q > 0);
  // extra que el cliente pagó ANTES (ej. Promo Año Nuevo N × 300): se agrega a la factura, no toca la caja
  const extra = (Array.isArray(sale.customer?.extra) ? sale.customer.extra : [])
    .map((x: Record<string, unknown>) => ({ id: String(x.id || 'extra'), n: String(x.n || 'Extra'), p: r2(+(x.p as number) || 0), q: Math.round(+(x.q as number) || 0) }))
    .filter((x: { p: number; q: number }) => x.p > 0 && x.q > 0 && x.q < 100);
  const extraT = r2(extra.reduce((a: number, x: { p: number; q: number }) => a + x.p * x.q, 0));

  // método de pago SIAT
  // solo los medios con los que se pagó el CONSUMO: si la cajera declaró la propina en otro medio, ese medio no cuenta
  const partOf = (k: string) => sale.method === 'mixto' ? +(sale.split?.[k] || 0) : (sale.method === k ? +sale.total : 0);
  const tipK = sale.tip_method && partOf(sale.tip_method) >= (+sale.svc || 0) - 0.005 ? sale.tip_method : null;
  const parts = sale.method === 'mixto'
    ? ['efectivo', 'tarjeta', 'qr'].filter((k) => partOf(k) - (k === tipK ? (+sale.svc || 0) : 0) > 0.005)
    : [sale.method];
  const mp = cfg.mp?.[parts.join('+')] ?? 5;

  const c = sale.customer || {};
  const doc = String(c.nit || '0').trim() || '0';
  const sn = doc === '0' || !c.name || c.name === 'S/N';
  const card = String(c.card || '').replace(/\D/g, '');
  const body: Record<string, unknown> = {
    emisor: { sucursal: cfg.emisor?.sucursal ?? 0, punto_venta: cfg.emisor?.punto_venta ?? 0, actividad_economica: String(cfg.actividad) },
    cliente: {
      // En línea el SIAT no acepta documento 0: sin datos se usa 99002 / CONTROL TRIBUTARIO (RND 102000000017)
      tipo_documento: sn ? 1 : (+c.tipo || 1),
      numero_documento: sn ? '99002' : doc,
      ...(c.comp ? { complemento: String(c.comp) } : {}),
      razon_social: sn ? 'CONTROL TRIBUTARIO' : String(c.name),
      ...(c.email ? { correo: String(c.email) } : {}),
    },
    metodo_pago: mp,
    descuento_adicional: r2(+sale.disc || 0),
    // con tarjeta el SIAT exige numeroTarjeta: 4 primeros + 8 ceros + 4 últimos (los da la caja desde el voucher)
    ...(parts.includes('tarjeta') && card.length === 8 ? { numero_tarjeta: card.slice(0, 4) + '00000000' + card.slice(4) } : {}),
    ...(+c.tipo === 5 && !sn ? { codigo_excepcion: 1 } : {}),
    // Solo lo consumido: la propina / servicio 10% NO se factura (se cobra aparte)
    items: [
      ...[...lines, ...extra].map((l) => ({
        codigo_producto: l.id, codigo_sin: Number(cfg.codigo_sin), descripcion: l.n,
        cantidad: l.q, unidad_medida: Number(cfg.unidad || 57), precio_unitario: r2(l.p),
      })),
    ],
  };

  // En producción nunca se hacen pruebas "dry": emitirían una factura real
  if (dry && prod) return json({ ok: true, body, nota: 'producción: no se emite en modo prueba' });

  let invoice: Record<string, unknown>;
  try {
    if (!keyRow?.v) throw new Error('Falta la API Key de factura.bo');
    if (parts.includes('tarjeta') && card.length !== 8) throw new Error('Faltan los dígitos de la tarjeta (4 primeros y 4 últimos del voucher)');
    // El CUFD del SIAT vence cada 24 h: se renueva solo si pasaron más de 20 h
    if (prod && cfg.codigo_sistema && (!cfg.cufd_at || Date.now() - Number(cfg.cufd_at) > 20 * 3600e3)) {
      const sy = await fetch(`${api}/v1/sincronizar`, {
        method: 'POST',
        headers: { 'X-API-KEY': keyRow.v, 'Content-Type': 'application/json' },
        body: JSON.stringify({ nit: Number(cfg.emisor?.nit), codigo_sistema: cfg.codigo_sistema, sucursal: cfg.emisor?.sucursal ?? 0, punto_venta: cfg.emisor?.punto_venta ?? 0 }),
        signal: AbortSignal.timeout(25000),
      });
      const so = await sy.json().catch(() => ({}));
      if (sy.ok && so.ok) {
        await db.from('pos_config').update({ v: { ...cfg, cufd_at: Date.now() }, updated_at: new Date().toISOString() }).eq('k', 'factura');
      } else {
        throw new Error('SIAT: ' + (so?.detail?.mensaje || so?.error?.mensaje || `sincronizar HTTP ${sy.status}`));
      }
    }
    const res = await fetch(`${api}/v1/facturas`, {
      method: 'POST',
      headers: { 'X-API-KEY': keyRow.v, 'Content-Type': 'application/json', 'X-Idempotency-Key': `dozo-venta-${sale.id}-${Date.parse(sale.created_at)}-${(body.cliente as Record<string, unknown>).numero_documento}${anuladas.length ? '-v' + anuladas.length : ''}${dry ? '-prueba-' + Date.now() : ''}` },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(25000),
    });
    const out = await res.json().catch(() => ({}));
    if (!res.ok || !out.ok || !out.datos?.cuf) {
      const msg = out?.detail?.mensaje || out?.error?.mensaje || out?.error?.message || (typeof out?.error === 'string' ? out.error : '') || `HTTP ${res.status}`;
      throw new Error(msg);
    }
    const d = out.datos;
    invoice = {
      estado: d.estado, cuf: d.cuf, numero: d.numero_factura, fecha: d.fecha_emision, literal: d.monto_literal,
      url: d.url_publica, total: d.monto_total, env: cfg.env || 'sandbox', ...(anuladas.length ? { anuladas } : {}),
    };
  } catch (e) {
    invoice = { estado: 'ERROR', error: String((e as Error).message || e).slice(0, 300), intentos: (+(sale.invoice?.intentos) || 0) + 1, at: Date.now(), ...(anuladas.length ? { anuladas } : {}) };
  }

  if (dry) return json({ ok: !!invoice.cuf, invoice, body });
  await db.from('pos_sales').update({ invoice }).eq('id', sale.id);

  // papel en caja: con factura si salió; si falló, la nota de venta solo la primera vez
  if (invoice.cuf || firstTry) {
    // la factura impresa muestra solo lo consumido: sin propina ni en el detalle ni en el pago
    let fx: Record<string, unknown> = {};
    if (invoice.cuf) {
      const tp = +sale.svc || 0, ft = r2(+sale.sub - (+sale.disc || 0) + extraT);
      // de qué medio sale la propina: el que declaró la cajera; si no, primero efectivo y el resto proporcional
      const tipOf = (k: string) => {
        if (!tp) return 0;
        if (tipK) return k === tipK ? tp : 0;
        if (sale.method !== 'mixto') return sale.method === k ? tp : 0;
        const te = Math.min(tp, partOf('efectivo'));
        if (k === 'efectivo') return te;
        const o = partOf('tarjeta') + partOf('qr');
        return o ? r2((tp - te) * partOf(k) / o) : 0;
      };
      const sp: Record<string, number> = {};
      for (const k of ['efectivo', 'tarjeta', 'qr']) sp[k] = r2(Math.max(partOf(k) - tipOf(k), 0));
      if (extraT) { const k0 = ['efectivo', 'tarjeta', 'qr'].find((k) => sp[k] > 0.005) || sale.method; sp[k0] = r2((sp[k0] || 0) + extraT); }
      const used = Object.keys(sp).filter((k) => sp[k] > 0.005);
      fx = used.length > 1
        ? { svc: 0, tip: 0, total: ft, method: 'mixto', split: sp, recv: r2(ft + (sp.efectivo > 0 ? (+sale.change || 0) : 0)), change: sp.efectivo > 0 ? (+sale.change || 0) : 0 }
        : { svc: 0, tip: 0, total: ft, method: used[0] || sale.method, split: null, recv: r2(ft + (used[0] === 'efectivo' ? (+sale.change || 0) : 0)), change: used[0] === 'efectivo' ? (+sale.change || 0) : 0 };
    }
    if (invoice.cuf && extraT) fx = { ...fx, sub: r2(+sale.sub + extraT), lines: [...(sale.lines || []), ...extra.map((x: { n: string; p: number; q: number }) => ({ n: x.n, p: x.p, q: x.q }))] };
    const payload = { ...sale, ...fx, invoice, emisor: cfg.emisor || {}, qr_base: cfg.qr_base || '', at: Date.parse(sale.created_at) };
    // corregida o "Sin datos": queda guardada sin imprimir (printed_by 'retenida'); pos_print_invoice la manda a la impresora
    // si el cliente la pide. Con NIT o carnet sale sola como siempre.
    const hold = fixed || (sn && !!invoice.cuf);
    await db.from('pos_print_jobs').insert(hold
      ? { target: 'caja', kind: 'factura', payload, printed_at: new Date().toISOString(), printed_by: 'retenida' }
      : { target: 'caja', kind: 'factura', payload });
  }
  return json({ ok: !!invoice.cuf, invoice });
});
