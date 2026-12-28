// Edge Function "pos-whatsapp": manda el reporte del cierre de caja por WhatsApp (API oficial de Meta).
// La llama la base de datos (disparador de la migración 051) cuando se cierra una caja.
// Configuración en pos_secrets k='whatsapp' (texto JSON, solo servidor):
//   {"token":"...","phone_id":"...","to":["591...","591..."],"template":"cierre_caja","lang":"es"}
// Solo manda una vez por caja (wa_at) y solo cierres recientes (no reenvía cierres viejos).
import { createClient } from 'jsr:@supabase/supabase-js@2';

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
  auth: { persistSession: false },
});
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { 'Content-Type': 'application/json' } });
const r2 = (n: number) => Math.round((Number(n) || 0) * 100) / 100;
const bs = (n: number) => { const v = r2(n), f = Number.isInteger(v) ? 0 : 2; return 'Bs ' + v.toLocaleString('es-BO', { minimumFractionDigits: f, maximumFractionDigits: f }); };
const DIAS = ['dom', 'lun', 'mar', 'mié', 'jue', 'vie', 'sáb'];
// hora de Bolivia (UTC-4, sin horario de verano)
const bo = (ms: number) => new Date(ms - 4 * 3600e3);
const hm = (d: Date) => String(d.getUTCHours()).padStart(2, '0') + ':' + String(d.getUTCMinutes()).padStart(2, '0');
const est = (d: number) => (d < -0.005 ? 'falta ' + bs(-d) : d > 0.005 ? 'sobra ' + bs(d) : 'cuadra');

// Texto de cada variable de la plantilla (sin saltos de línea: Meta no los acepta en variables)
export function partes(r: any): string[] {
  const tip = r.tipBy || {}, by = r.by || {};
  const te = +tip.efectivo || 0, tk = +tip.tarjeta || 0, tq = +tip.qr || 0;
  const venta = r2((+by.efectivo || 0) + (+by.tarjeta || 0) + (+by.qr || 0));
  const total = r.tipBy ? r2(venta + te + tk + tq) : r2(r.gross);
  const a = bo(+r.opened), c = bo(+r.closed);
  const fecha = `${DIAS[a.getUTCDay()]} ${a.getUTCDate()}/${a.getUTCMonth() + 1} · ${hm(a)} a ${hm(c)}`;
  const res = Math.abs(+r.diffTotal || 0) < 0.005 ? 'Cuadrado ✓' : (+r.diffTotal < 0 ? 'Falta ' + bs(-r.diffTotal) : 'Sobra ' + bs(+r.diffTotal));
  return [
    fecha,
    bs(total),
    // ventas de cada método (con propina, sin fondo): suman el total
    `${bs((+by.efectivo || 0) + te)} (${est(+r.dc || 0)})`,
    `${bs((+by.tarjeta || 0) + tk)} (${est(+r.dk || 0)})`,
    `${bs((+by.qr || 0) + tq)} (${est(+r.dq || 0)})`,
    String(r.tickets ?? 0),
    res,
    String(r.closed_by || '-'),
  ];
}

Deno.serve(async (req) => {
  let id = 0, dry = false;
  try { const b = await req.json(); id = Number(b.session) || 0; dry = b.dry === true; } catch { /* */ }
  if (!id) return json({ ok: false, error: 'caja no indicada' }, 400);

  const { data: s } = await db.from('pos_cash_sessions').select('id, closed_at, report, wa_at').eq('id', id).maybeSingle();
  if (!s?.closed_at || !s.report) return json({ ok: false, error: 'caja no cerrada' }, 400);
  if (s.wa_at && !dry) return json({ ok: true, ya: true });
  if (!dry && Date.now() - Date.parse(s.closed_at) > 2 * 3600e3) return json({ ok: false, error: 'cierre antiguo' }, 400);

  const { data: row } = await db.from('pos_secrets').select('v').eq('k', 'whatsapp').maybeSingle();
  let cfg: any = {};
  try { cfg = JSON.parse(row?.v || '{}'); } catch { /* */ }
  const to: string[] = (cfg.to || []).map((x: string) => String(x).replace(/\D/g, '')).filter(Boolean);
  if (!cfg.token || !cfg.phone_id || !to.length) return json({ ok: false, error: 'WhatsApp sin configurar' }, 400);

  const vars = partes(s.report);
  if (dry) return json({ ok: true, vars, to: to.length });

  const errs: string[] = [];
  for (const n of to) {
    try {
      const r = await fetch(`https://graph.facebook.com/v21.0/${cfg.phone_id}/messages`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${cfg.token}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          messaging_product: 'whatsapp', to: n, type: 'template',
          template: {
            name: cfg.template || 'cierre_caja', language: { code: cfg.lang || 'es' },
            components: [{ type: 'body', parameters: vars.map((text) => ({ type: 'text', text })) }],
          },
        }),
        signal: AbortSignal.timeout(15000),
      });
      if (!r.ok) { const o = await r.json().catch(() => ({})); errs.push(`…${n.slice(-3)}: ${o?.error?.message || 'HTTP ' + r.status}`); }
    } catch (e) { errs.push(`…${n.slice(-3)}: ${(e as Error).message}`); }
  }
  await db.from('pos_cash_sessions').update({ wa_at: new Date().toISOString(), wa_error: errs.length ? errs.join(' | ').slice(0, 500) : null }).eq('id', id);
  return json({ ok: errs.length < to.length, enviados: to.length - errs.length, errores: errs });
});
