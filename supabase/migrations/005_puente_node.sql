-- 005: puente de impresión en Node.js (laptop con impresoras USB)

-- si la impresora falla (sin papel, apagada), el puente devuelve el trabajo a la cola para reintentar
create or replace function public.pos_unclaim_job(p_id bigint, p_device text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.pos_print_jobs set printed_at = null, printed_by = null
   where id = p_id and printed_by = p_device and printed_at > now() - interval '15 minutes';
end $$;

-- el puente avisa cada 30 s que está encendido (se ve en Ajustes y evita impresiones dobles)
create or replace function public.pos_bridge_ping(p_targets text[], p_name text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.pos_printers set last_seen = now(), last_name = left(coalesce(nullif(trim(p_name),''),'Puente'), 40)
   where target = any(coalesce(p_targets,'{}'));
end $$;

grant execute on function public.pos_unclaim_job(bigint,text), public.pos_bridge_ping(text[],text) to anon, authenticated;
