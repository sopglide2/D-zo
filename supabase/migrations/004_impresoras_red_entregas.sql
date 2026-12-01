-- 004: impresoras de red sin computadora (Epson Server Direct Print) + entregas de comandas
-- La impresora consulta cada pocos segundos la Edge Function "pos-print", que le entrega
-- sus trabajos pendientes. Cocina y barra no necesitan laptop.

-- ---------- Impresoras de red ----------------------------------------
create table if not exists public.pos_printers (
  target    text primary key check (target in ('cocina','barra','caja')),
  key       text not null default encode(extensions.gen_random_bytes(12),'hex'),
  enabled   boolean not null default true,
  last_seen timestamptz,
  last_name text
);
insert into public.pos_printers(target) values ('cocina'),('barra'),('caja') on conflict (target) do nothing;
alter table public.pos_printers enable row level security;
revoke all on public.pos_printers from anon, authenticated;

-- trabajo entregado a una impresora de red y aún sin confirmar
alter table public.pos_print_jobs add column if not exists sent_at timestamptz;

-- comandas: quién las entregó a la mesa
alter table public.pos_tickets add column if not exists delivered_by text;

-- La estación del navegador no toma trabajos que una impresora de red ya está imprimiendo
create or replace function public.pos_claim_job(p_id bigint, p_device text)
returns public.pos_print_jobs
language plpgsql security definer set search_path = public as $$
declare j public.pos_print_jobs;
begin
  update public.pos_print_jobs set printed_at = now(), printed_by = p_device
   where id = p_id and printed_at is null and (sent_at is null or sent_at < now() - interval '90 seconds')
   returning * into j;
  return j;
end $$;

-- Lo usa la Edge Function (con clave de servicio): siguiente(s) trabajo(s) para una impresora
create or replace function public.pos_sdp_next(p_target text, p_key text, p_name text default null, p_max int default 4)
returns setof public.pos_print_jobs
language plpgsql security definer set search_path = public as $$
declare pr public.pos_printers;
begin
  select * into pr from public.pos_printers where target = p_target;
  if pr.target is null or not pr.enabled or pr.key <> coalesce(p_key,'') then
    raise exception 'Impresora no autorizada';
  end if;
  update public.pos_printers set last_seen = now(), last_name = coalesce(nullif(p_name,''), last_name) where target = p_target;
  return query
  update public.pos_print_jobs j set sent_at = now()
   where j.id in (select id from public.pos_print_jobs
                   where target = p_target and printed_at is null
                     and (sent_at is null or sent_at < now() - interval '90 seconds')
                     and created_at > now() - interval '6 hours'
                   order by id limit greatest(1, least(p_max, 10))
                   for update skip locked)
  returning j.*;
end $$;

-- La impresora confirma: ok = impreso; error = vuelve a la cola
create or replace function public.pos_sdp_result(p_target text, p_key text, p_ok bigint[], p_fail bigint[])
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.pos_printers where target = p_target and enabled and key = coalesce(p_key,'')) then
    raise exception 'Impresora no autorizada';
  end if;
  update public.pos_printers set last_seen = now() where target = p_target;
  update public.pos_print_jobs set printed_at = now(), printed_by = 'Impresora ' || p_target
   where target = p_target and id = any(coalesce(p_ok,'{}')) and printed_at is null;
  update public.pos_print_jobs set sent_at = null
   where target = p_target and id = any(coalesce(p_fail,'{}')) and printed_at is null;
end $$;
revoke all on function public.pos_sdp_next(text,text,text,int), public.pos_sdp_result(text,text,bigint[],bigint[]) from public, anon, authenticated;
grant execute on function public.pos_sdp_next(text,text,text,int), public.pos_sdp_result(text,text,bigint[],bigint[]) to service_role;

-- Estado de las impresoras de red (todos los equipos lo ven, sin claves)
create or replace function public.pos_printers_status()
returns table(target text, enabled boolean, last_seen timestamptz, last_name text)
language sql security definer set search_path = public as $$
  select target, enabled, last_seen, last_name from public.pos_printers order by target
$$;

-- Claves para configurar las impresoras (solo administrador)
create or replace function public.pos_printers_admin(p_token text)
returns table(target text, key text, enabled boolean, last_seen timestamptz, last_name text)
language plpgsql security definer set search_path = public as $$
begin
  perform public.pos_staff_by_pin(p_token, array['admin']);
  return query select p.target, p.key, p.enabled, p.last_seen, p.last_name from public.pos_printers p order by p.target;
end $$;

-- Cambiar la clave (si se filtró) o activar/desactivar una impresora (solo administrador)
create or replace function public.pos_printer_set(p_token text, p_target text, p_enabled boolean, p_new_key boolean default false)
returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.pos_staff_by_pin(p_token, array['admin']);
  update public.pos_printers set enabled = coalesce(p_enabled, enabled),
         key = case when p_new_key then encode(extensions.gen_random_bytes(12),'hex') else key end
   where target = p_target;
end $$;

-- ---------- Entregas: el mesero marca la comanda como entregada ------
create or replace function public.pos_deliver_ticket(p_token text, p_id bigint)
returns void
language plpgsql security definer set search_path = public as $$
declare s public.pos_staff;
begin
  s := public.pos_staff_by_pin(p_token);
  update public.pos_tickets set done_at = now(), delivered_by = s.name where id = p_id and done_at is null;
end $$;

grant execute on function public.pos_printers_status(), public.pos_printers_admin(text),
  public.pos_printer_set(text,text,boolean,boolean), public.pos_deliver_ticket(text,bigint) to anon, authenticated;

-- ya no se marca "listo" directo desde la app: se usa pos_deliver_ticket
revoke update on public.pos_tickets from anon, authenticated;
