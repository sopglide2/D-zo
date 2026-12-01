// Edge Function "pos-print": puente para impresoras Epson con Server Direct Print.
// La impresora (cocina, barra o caja) la consulta cada pocos segundos:
//   URL: https://<proyecto>.supabase.co/functions/v1/pos-print?t=cocina&k=<clave>
// 1) ConnectionType=GetRequest  -> le devolvemos sus trabajos pendientes en ePOS-Print XML
// 2) ConnectionType=SetResponse -> nos confirma qué imprimió; lo que falló vuelve a la cola
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { printRequestXML, parseResponse } from './render.js';

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
  auth: { persistSession: false },
});
const TZ = 'America/La_Paz';
const TARGETS = ['cocina', 'barra', 'caja'];

const xmlHeaders = { 'Content-Type': 'text/xml; charset=utf-8', 'Cache-Control': 'no-store' };

Deno.serve(async (req) => {
  const url = new URL(req.url);
  let form: URLSearchParams = new URLSearchParams();
  if (req.method === 'POST') {
    const ct = req.headers.get('content-type') || '';
    const raw = await req.text();
    form = ct.includes('application/x-www-form-urlencoded') || raw.includes('ConnectionType=') ? new URLSearchParams(raw) : new URLSearchParams();
  }
  // destino y clave: en la URL (?t=&k=) o en los campos ID/Name que manda la impresora
  const target = (url.searchParams.get('t') || form.get('Name') || '').toLowerCase().trim();
  const key = url.searchParams.get('k') || form.get('ID') || '';
  const conn = form.get('ConnectionType') || (req.method === 'GET' ? 'Ping' : '');

  if (!TARGETS.includes(target)) return new Response('destino no valido', { status: 400 });

  try {
    if (conn === 'SetResponse') {
      const { ok, fail } = parseResponse(form.get('ResponseFile') || '');
      const { error } = await db.rpc('pos_sdp_result', { p_target: target, p_key: key, p_ok: ok, p_fail: fail });
      if (error) return new Response('', { status: 403 });
      return new Response('', { status: 200 });
    }

    // GetRequest (o una prueba desde el navegador)
    const { data, error } = await db.rpc('pos_sdp_next', {
      p_target: target, p_key: key, p_name: form.get('Name') || 'Impresora ' + target, p_max: 4,
    });
    if (error) return new Response('', { status: 403 });
    const jobs = (data || []) as any[];
    if (conn === 'Ping') {
      // abierto en el navegador: solo confirma que la URL y la clave están bien (no imprime nada)
      if (jobs.length) await db.rpc('pos_sdp_result', { p_target: target, p_key: key, p_ok: [], p_fail: jobs.map((j) => j.id) });
      return new Response(`OK: la impresora de ${target} esta autorizada.`, { status: 200, headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
    }
    if (!jobs.length) return new Response('', { status: 200, headers: xmlHeaders });
    return new Response(printRequestXML(jobs, TZ), { status: 200, headers: xmlHeaders });
  } catch (_e) {
    return new Response('', { status: 500 });
  }
});
