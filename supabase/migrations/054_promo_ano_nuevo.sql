-- 2026-12-31, pedido del dueño: promo de Año Nuevo (Bs 300 por persona, ya pagada en la reserva).
-- En la mesa: botón "★ Promo Año Nuevo" → cuántas personas → qué falta de cada plato → se manda lo de ahora.
-- Los platos van en la categoría "Promo Año Nuevo" a Bs 0. Al completar el combo (o al cobrar los extras),
-- pos_promo_close los quita del pedido: así no entran en la caja ni en la factura (el SIAT no acepta
-- líneas de Bs 0) y, si no queda nada más, la mesa se cierra.
insert into public.pos_products(id, name, category, price, station, active, sort) values
  ('pn1', 'Ceviche de autor', 'Promo Año Nuevo', 0, 'cocina', true, 1),
  ('pn2', 'Chaufa mar y tierra', 'Promo Año Nuevo', 0, 'cocina', true, 2),
  ('pn3', 'Cremoso de copoazú', 'Promo Año Nuevo', 0, 'cocina', true, 3)
on conflict (id) do nothing;

-- personas con promo en la mesa (lo pone el mesero al abrir la promo)
alter table public.pos_orders add column if not exists promo_pax int;

create or replace function public.pos_promo_close(p_pin text, p_order uuid)
returns integer
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
declare s public.pos_staff; o public.pos_orders; v_n int;
begin
  s := public.pos_staff_by_pin(p_pin);  -- mesero, caja o admin
  select * into o from public.pos_orders where id = p_order for update;
  if o.id is null or o.status <> 'open' then raise exception 'La cuenta no está abierta'; end if;
  -- quitar la promo del pedido sin mover el inventario
  perform set_config('pos.skip_inv', 'on', true);
  delete from public.pos_order_items i using public.pos_products p
   where i.order_id = p_order and i.paid_sale is null and i.price = 0
     and p.id = i.product_id and p.category ilike 'promo%';
  get diagnostics v_n = row_count;
  perform set_config('pos.skip_inv', 'off', true);
  if not exists (select 1 from public.pos_order_items where order_id = p_order and paid_sale is null) then
    update public.pos_orders set status = case when exists (select 1 from public.pos_order_items where order_id = p_order)
                                               then 'paid' else 'cancelled' end,
           closed_at = now(), bill_requested = false where id = p_order;
    update public.pos_tickets set done_at = now() where order_id = p_order and done_at is null;
  end if;
  return v_n;
end $function$;
grant execute on function public.pos_promo_close(text, uuid) to anon, authenticated;
