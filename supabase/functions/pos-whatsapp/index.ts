// Edge Function "pos-whatsapp": manda el cierre de caja por WhatsApp como IMAGEN (ticket, ticket.ts) con la API oficial de Meta.
// Plantilla 'cierre_caja': encabezado IMAGEN + cuerpo con {{1}} = resumen corto ("Sáb 26/12 · Faltante Bs 20,00").
// La llama la base de datos (disparador de la migración 051) cuando se cierra una caja.
// Configuración en pos_secrets k='whatsapp' (texto JSON, solo servidor):
//   {"token":"...","phone_id":"...","to":["591...","591..."],"template":"cierre_caja","lang":"es"}
// Solo manda una vez por caja (wa_at) y solo cierres recientes (no reenvía cierres viejos).
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { ImageResponse } from 'https://deno.land/x/og_edge@0.0.6/mod.ts';
import { datos, arbol, fuentes, ALTO } from './ticket.ts';
import { LOGO, DOZO } from './logo.ts';

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
  auth: { persistSession: false },
});
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { 'Content-Type': 'application/json' } });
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

  // ventas de la caja (más vendidos, mesero, hora pico) y total de hace una semana
  const { data: sales } = await db.from('pos_sales').select('total, waiter_name, created_at, lines').eq('session_id', id);
  const c = Date.parse(s.closed_at);
  const { data: prev } = await db.from('pos_cash_sessions').select('report')
    .gte('closed_at', new Date(c - 7.5 * 864e5).toISOString()).lte('closed_at', new Date(c - 6.5 * 864e5).toISOString())
    .order('closed_at', { ascending: false }).limit(1);
  const pr = prev?.[0]?.report;
  const antes = pr ? datos(pr).total : null;
  const d = datos(s.report, sales || [], antes);

  const png = new Uint8Array(await new ImageResponse(arbol(d, LOGO, DOZO) as any, { width: 1080, height: ALTO, fonts: await fuentes() }).arrayBuffer());
  const path = `caja-${id}-${Date.now()}.png`;
  const up = await db.storage.from('cierres').upload(path, png, { contentType: 'image/png', upsert: true });
  if (up.error) return json({ ok: false, error: 'no se pudo subir la imagen: ' + up.error.message }, 500);
  const { data: sig } = await db.storage.from('cierres').createSignedUrl(path, 3 * 24 * 3600);
  if (!sig?.signedUrl) return json({ ok: false, error: 'sin enlace de imagen' }, 500);
  const res = Math.abs(d.dif) < 0.005 ? 'Cuadrado ✓' : (d.dif < 0 ? 'Faltante' : 'Sobrante') + ' Bs ' + Math.abs(d.dif).toLocaleString('es-BO', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const resumen = `${d.fecha.split(' · ')[0]} · ${res}`;
  if (dry) return json({ ok: true, resumen, to: to.length });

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
            components: [
              { type: 'header', parameters: [{ type: 'image', image: { link: sig.signedUrl } }] },
              { type: 'body', parameters: [{ type: 'text', text: resumen }] },
            ],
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
