-- 055: Modo evento (local alquilado, sin factura salvo que el cliente la pida).
-- Un admin lo prende en Ajustes; se apaga solo a las 06:00 (hora Bolivia) del día siguiente.
-- Con el modo prendido, la caja elige "Sin factura" (por defecto) o NIT/Carnet/Sin datos.
-- La venta "Sin factura" lleva customer.nofac = true y el disparador NO la factura
-- (queda invoice = null: no es error, no se reintenta sola). Con el modo apagado, nofac se ignora
-- y todo factura como siempre.

insert into public.pos_config(k, v) values ('evento', jsonb_build_object('on', false))
on conflict (k) do nothing;

create or replace function public.pos_evento_on()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select (v->>'on')::boolean and now() < (v->>'hasta')::timestamptz
                   from public.pos_config where k = 'evento'), false)
$$;

create or replace function public.pos_evento_set(p_pin text, p_on boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_loc timestamp; v_end timestamp; v jsonb;
begin
  perform public.pos_staff_by_pin(p_pin, array['admin']);
  v_loc := now() at time zone 'America/La_Paz';
  v_end := date_trunc('day', v_loc) + interval '6 hours';
  if v_end <= v_loc then v_end := v_end + interval '1 day'; end if;
  v := case when p_on
    then jsonb_build_object('on', true, 'hasta', (v_end at time zone 'America/La_Paz'))
    else jsonb_build_object('on', false) end;
  insert into public.pos_config(k, v) values ('evento', v)
  on conflict (k) do update set v = excluded.v;
  return v;
end $$;

create or replace function public.pos_tg_sale_invoice()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if current_setting('pos.salon', true) = 'on' then
    new.invoice := null;
    return new;
  end if;
  if coalesce(new.customer->>'nofac','') = 'true' and public.pos_evento_on() then
    new.invoice := null;
    return new;
  end if;
  if coalesce((select (v->>'on')::boolean from public.pos_config where k = 'factura'), false) then
    new.invoice := jsonb_build_object('estado','ENVIANDO');
  end if;
  return new;
end $$;

revoke all on function public.pos_evento_set(text, boolean) from public;
grant execute on function public.pos_evento_on(), public.pos_evento_set(text, boolean) to anon, authenticated;
