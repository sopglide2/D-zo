-- Aviso de impresoras (2027-01-01): la pantalla compara la última señal del puente con la hora del SERVIDOR,
-- no con el reloj del celular o iPad (si va adelantado, decía "Sin señal" aunque la caja imprimía).
create or replace function public.pos_printers_ver()
returns table(target text, via_caja boolean, last_seen timestamptz, last_name text, pendientes int, desde timestamptz, ahora timestamptz)
language sql security definer set search_path = public as $$
  select e.target, e.via_caja, e.last_seen, e.last_name, e.pendientes, e.desde, now() from public.pos_printers_estado() e
$$;
grant execute on function public.pos_printers_ver() to anon, authenticated;
