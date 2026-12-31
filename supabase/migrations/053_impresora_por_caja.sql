-- Impresoras: botón "Por caja" (2026-12-31, pedido del dueño). Si cocina o barra fallan, la cajera la pasa a
-- "Por caja": sus comandas y cambios salen en la impresora de caja (y lo que estaba esperando también).
-- Al volver a "Impresora", lo nuevo vuelve a salir en cocina o barra. Reemplaza el desvío de emergencia del
-- 30/12 (todo a caja en pos_tg_precuenta_target). Cocina y barra quedan "Por caja" como estaban.

alter table public.pos_printers add column if not exists via_caja boolean not null default false;
update public.pos_printers set via_caja = true where target in ('cocina','barra');

create or replace function public.pos_tg_precuenta_target()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if new.kind = 'precuenta' then new.target := 'caja'; end if;
  if new.kind in ('comanda','cambio') and new.target in ('cocina','barra')
     and exists (select 1 from public.pos_printers where target = new.target and via_caja) then
    new.payload := coalesce(new.payload,'{}'::jsonb) || jsonb_build_object('area', new.target);
    new.target := 'caja';
  end if;
  return new;
end $function$;

-- Estado para la pantalla: señal del puente, si sale por caja y cuántos papeles esperan (y desde cuándo)
create or replace function public.pos_printers_estado()
returns table(target text, via_caja boolean, last_seen timestamptz, last_name text, pendientes int, desde timestamptz)
language sql security definer set search_path = public as $$
  select p.target, p.via_caja, p.last_seen, p.last_name,
         (select count(*)::int from public.pos_print_jobs j where j.target = p.target and j.printed_at is null
            and j.created_at > now() - interval '6 hours'),
         (select min(j.created_at) from public.pos_print_jobs j where j.target = p.target and j.printed_at is null
            and j.created_at > now() - interval '6 hours')
    from public.pos_printers p order by p.target
$$;

-- Cambiar cocina o barra entre "Impresora" y "Por caja" (cajera o administrador)
create or replace function public.pos_printer_via_caja(p_pin text, p_target text, p_on boolean)
returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  perform public.pos_staff_by_pin(p_pin, array['caja','admin']);
  if p_target not in ('cocina','barra') then raise exception 'Solo cocina o barra'; end if;
  update public.pos_printers set via_caja = p_on where target = p_target;
  if p_on then
    -- lo que estaba esperando en esa impresora sale ya por caja
    update public.pos_print_jobs
       set target = 'caja', payload = coalesce(payload,'{}'::jsonb) || jsonb_build_object('area', p_target)
     where target = p_target and printed_at is null and kind in ('comanda','cambio')
       and created_at > now() - interval '6 hours';
    get diagnostics n = row_count;
  end if;
  return n;
end $$;

grant execute on function public.pos_printers_estado(), public.pos_printer_via_caja(text,text,boolean) to anon, authenticated;
