-- Cortesía de admin (pedido del dueño, 2026-12-23): en una mesa o en Venta rápida, un admin
-- elige productos y toca "Cortesía". La comanda sale a barra/cocina como siempre y esos
-- productos desaparecen del pedido: no se cobran, no hay factura, no entran a la caja.
-- El inventario SÍ se descuenta (como venta) para que el conteo del día cuadre.
-- Solo toma los productos nuevos (sin enviar); lo que la mesa ya pidió antes sigue igual.
create or replace function public.pos_gift_send(p_pin text, p_order uuid)
returns integer
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
declare s public.pos_staff; o public.pos_orders; v_ids uuid[]; st text;
begin
  s := public.pos_staff_by_pin(p_pin, array['admin']);
  select * into o from public.pos_orders where id = p_order for update;
  if o.id is null or o.status <> 'open' then raise exception 'La cuenta no está abierta'; end if;
  select array_agg(id) into v_ids from public.pos_order_items
   where order_id = p_order and paid_sale is null and sent_at is null;
  if v_ids is null then raise exception 'No hay productos nuevos para la cortesía'; end if;
  -- comanda a cada estación (mismo formato que pos_send_order)
  foreach st in array array['cocina','barra'] loop
    if exists (select 1 from public.pos_order_items where id = any(v_ids) and station = st) then
      insert into public.pos_tickets(order_id, table_id, station, items, created_by)
      select p_order, o.table_id, st, jsonb_agg(jsonb_build_object('n', name, 'q', qty, 'note', note) order by created_at), s.name
        from public.pos_order_items where id = any(v_ids) and station = st;
    end if;
  end loop;
  -- marcar enviados descuenta el inventario (trigger pos_inv_items_tg)
  update public.pos_order_items set sent_at = now() where id = any(v_ids);
  -- quitar del pedido sin devolver el stock
  perform set_config('pos.skip_inv', 'on', true);
  delete from public.pos_order_items where id = any(v_ids);
  perform set_config('pos.skip_inv', 'off', true);
  -- si no queda nada por cobrar, la mesa se libera (igual que pos_change_qty)
  if not exists (select 1 from public.pos_order_items where order_id = p_order and paid_sale is null) then
    if exists (select 1 from public.pos_order_items where order_id = p_order) then
      update public.pos_orders set status = 'paid', closed_at = now(), bill_requested = false where id = p_order;
    else
      update public.pos_orders set status = 'cancelled', closed_at = now(), bill_requested = false where id = p_order;
    end if;
  end if;
  return cardinality(v_ids);
end $function$;

grant execute on function public.pos_gift_send(text, uuid) to anon, authenticated;
