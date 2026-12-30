// Edge Function "pos-whatsapp": manda el cierre de caja por WhatsApp como IMAGEN (ticket, ticket.ts) con la API oficial de Meta.
// Plantilla 'cierre_caja' (categoría Utilidad): encabezado IMAGEN; cuerpo "*Cierre de caja · DŌZO*\n{{1}}" con {{1}} = "Sábado 26 de diciembre"; pie "Sopglide".
// La llama la base de datos (disparador de la migración 051) cuando se cierra una caja.
// Configuración en pos_secrets k='whatsapp' (texto JSON, solo servidor):
//   Meta directo: {"token":"...","phone_id":"...","to":["591...","591..."],"template":"cierre_caja","lang":"es"}
//   Por Twilio:   {"provider":"twilio","sid":"AC...","auth":"...","from":"+1...","content_sid":"HX...","to":["591..."]}
//   (plantilla de Twilio tipo twilio/media: cuerpo "*Cierre de caja · DŌZO*\n{{1}}",
//    media "https://nugnpniptewwouuhatxy.supabase.co/storage/v1/object/sign/cierres/{{2}}")
// Solo manda una vez por caja (wa_at) y solo cierres recientes (no reenvía cierres viejos).
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { ImageResponse } from 'https://deno.land/x/og_edge@0.0.6/mod.ts';
import { datos, arbol, fuentes, ALTO } from './ticket.ts';
import { LOGO, DOZO } from './logo.ts';

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
  auth: { persistSession: false },
});
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { 'Content-Type': 'application/json' } });
// Twilio (proveedor oficial de WhatsApp): la variable 2 es el final del enlace firmado de la imagen
function enviarTwilio(cfg: any, n: string, resumen: string, url: string) {
  const suf = url.split('/object/sign/cierres/')[1] || '';
  const body = new URLSearchParams({
    To: 'whatsapp:+' + n, From: 'whatsapp:' + cfg.from, ContentSid: cfg.content_sid,
    ContentVariables: JSON.stringify({ 1: resumen, 2: suf }),
  });
  return fetch(`https://api.twilio.com/2010-04-01/Accounts/${cfg.sid}/Messages.json`, {
    method: 'POST', body,
    headers: { Authorization: 'Basic ' + btoa(`${cfg.sid}:${cfg.auth}`), 'Content-Type': 'application/x-www-form-urlencoded' },
    signal: AbortSignal.timeout(15000),
  });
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
  const tw = cfg.provider === 'twilio';
  if (!to.length || (tw ? !(cfg.sid && cfg.auth && cfg.from && cfg.content_sid) : !(cfg.token && cfg.phone_id))) return json({ ok: false, error: 'WhatsApp sin configurar' }, 400);

  const d = datos(s.report);

  const png = new Uint8Array(await new ImageResponse(arbol(d, LOGO, DOZO) as any, { width: 1080, height: ALTO, fonts: await fuentes() }).arrayBuffer());
  const path = `caja-${id}-${Date.now()}.png`;
  const up = await db.storage.from('cierres').upload(path, png, { contentType: 'image/png', upsert: true });
  if (up.error) return json({ ok: false, error: 'no se pudo subir la imagen: ' + up.error.message }, 500);
  const { data: sig } = await db.storage.from('cierres').createSignedUrl(path, 3 * 24 * 3600);
  if (!sig?.signedUrl) return json({ ok: false, error: 'sin enlace de imagen' }, 500);
  // texto del chat: sin cifras ni cuadre (pedido del dueño), solo el día
  const MES = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
  const DIA = ['Domingo', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado'];
  const ab = new Date(+s.report.opened - 4 * 3600e3);
  const resumen = `${DIA[ab.getUTCDay()]} ${ab.getUTCDate()} de ${MES[ab.getUTCMonth()]}`;
  if (dry) return json({ ok: true, resumen, to: to.length });

  const errs: string[] = [];
  for (const n of to) {
    try {
      const r = tw ? await enviarTwilio(cfg, n, resumen, sig.signedUrl) : await fetch(`https://graph.facebook.com/v21.0/${cfg.phone_id}/messages`, {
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
      if (!r.ok) { const o = await r.json().catch(() => ({})); errs.push(`…${n.slice(-3)}: ${o?.error?.message || o?.message || 'HTTP ' + r.status}`); }
    } catch (e) { errs.push(`…${n.slice(-3)}: ${(e as Error).message}`); }
  }
  await db.from('pos_cash_sessions').update({ wa_at: new Date().toISOString(), wa_error: errs.length ? errs.join(' | ').slice(0, 500) : null }).eq('id', id);
  return json({ ok: errs.length < to.length, enviados: to.length - errs.length, errores: errs });
});
