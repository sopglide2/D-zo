-- Salón por ticket (estilo Pacha): la cajera cobra al momento, SIN factura,
-- y en la impresora de caja sale un ticket "SALÓN · PAGADO" que el mesero lleva a la barra.
-- La terraza y el cobro normal no cambian.

insert into public.pos_config(k, v) values ('salon', jsonb_build_object('ticket', true))
on conflict (k) do nothing;

-- No facturar la venta cuando viene del cobro del salón (marca de la transacción pos.salon)
create or replace function public.pos_tg_sale_invoice()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if current_setting('pos.salon', true) = 'on' then
    new.invoice := null;
    return new;
  end if;
  if coalesce((select (v->>'on')::boolean from public.pos_config where k = 'factura'), false) then
    new.invoice := jsonb_build_object('estado','ENVIANDO');
  end if;
  return new;
end $$;

-- En el salón no se imprime la nota de venta: en su lugar sale el ticket
create or replace function public.pos_tg_skip_factura_job()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.kind = 'factura' and current_setting('pos.salon', true) = 'on' then
    return null;
  end if;
  if new.kind = 'factura' and new.payload ? 'invoice' and (new.payload->'invoice'->>'estado') = 'ENVIANDO' then
    return null;
  end if;
  return new;
end $$;

create or replace function public.pos_salon_ticket_job(v public.pos_sales, p_copia boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.pos_print_jobs(target, kind, payload) values ('caja', 'comanda', jsonb_build_object(
    'ticket', v.id, 'station', 'caja', 'table', v.table_id, 'waiter', coalesce(v.waiter_name,''),
    'by', coalesce(v.cashier_name,''), 'at', (extract(epoch from v.created_at)*1000)::bigint,
    'items', (select coalesce(jsonb_agg(jsonb_build_object('n', l->>'n', 'q', (l->>'q')::numeric, 'note', '')), '[]'::jsonb) from jsonb_array_elements(v.lines) l),
    'pagado', v.method, 'total', v.total, 'copia', p_copia));
end $$;
revoke all on function public.pos_salon_ticket_job(public.pos_sales, boolean) from public, anon, authenticated;

-- Cobro del salón: sin servicio, sin factura; lo no enviado se marca enviado (descuenta inventario) sin comanda a barra
create or replace function public.pos_pay_salon(p_pin text, p_order uuid, p_disc numeric, p_method text, p_recv numeric,
  p_split jsonb default null, p_waiter text default null)
returns public.pos_sales language plpgsql security definer set search_path = public, extensions as $$
declare v_sale public.pos_sales; v_zone text;
begin
  if not coalesce((select (v->>'ticket')::boolean from public.pos_config where k = 'salon'), false) then
    raise exception 'El cobro por ticket del salón está apagado';
  end if;
  select t.zone into v_zone from public.pos_orders o join public.pos_tables t on t.id = o.table_id where o.id = p_order;
  if v_zone is distinct from 'Salón' then raise exception 'Solo para mesas del salón'; end if;
  if nullif(p_waiter,'') is not null then
    update public.pos_orders set waiter_name = p_waiter where id = p_order and status = 'open';
  end if;
  perform set_config('pos.salon', 'on', true);
  v_sale := public.pos_pay_order(p_pin, p_order, p_disc, p_method, p_recv,
    jsonb_build_object('nit','0','comp','','name','S/N','email','','tipo',1,'salon',true), p_split, null, 0, null);
  perform set_config('pos.salon', 'off', true);
  update public.pos_order_items set sent_at = now() where paid_sale = v_sale.id and sent_at is null;
  perform public.pos_salon_ticket_job(v_sale);
  return v_sale;
end $$;
grant execute on function public.pos_pay_salon(text, uuid, numeric, text, numeric, jsonb, text) to anon, authenticated;

create or replace function public.pos_reprint_salon(p_pin text, p_sale bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v public.pos_sales;
begin
  perform public.pos_staff_by_pin(p_pin, array['caja','admin']);
  select * into v from public.pos_sales where id = p_sale and (customer->>'salon')::boolean is true;
  if v.id is null then raise exception 'Ese ticket no existe'; end if;
  perform public.pos_salon_ticket_job(v, true);
end $$;
grant execute on function public.pos_reprint_salon(text, bigint) to anon, authenticated;
