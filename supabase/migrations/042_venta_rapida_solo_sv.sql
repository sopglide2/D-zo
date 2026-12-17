-- Solo "Venta rápida" (mesa interna SV) cobra sin factura; las mesas del salón vuelven a lo normal.
create or replace function public.pos_pay_salon(p_pin text, p_order uuid, p_disc numeric, p_method text, p_recv numeric,
  p_split jsonb default null, p_waiter text default null)
returns public.pos_sales language plpgsql security definer set search_path = public, extensions as $$
declare v_sale public.pos_sales; v_table text;
begin
  if not coalesce((select (v->>'ticket')::boolean from public.pos_config where k = 'salon'), false) then
    raise exception 'La venta rápida está apagada';
  end if;
  select table_id into v_table from public.pos_orders where id = p_order;
  if v_table is distinct from 'SV' then raise exception 'Solo para Venta rápida'; end if;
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
