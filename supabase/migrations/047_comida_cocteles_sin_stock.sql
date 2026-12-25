-- 2026-12-25, pedido del dueño: cócteles y comida se venden sin límite (sin stock ni "Agotado").
-- Se ocultan "Servicio" (Bs 4.400) y todo Alma Nativa (Alma Nativa, Alma Nativa 2x50 y las tres copias "alma nativia"); "red bull" pasa a Refrescos.
-- Respaldo de recetas e insumos antes del cambio (para volver atrás si hace falta).
create table if not exists public.pos_respaldo_stock_20261225 as
  select r.product_id, r.item_id, r.qty, i.stock, i.inicio, i.min, i.active as item_active
  from public.pos_recipes r join public.pos_products p on p.id = r.product_id
  left join public.pos_inv_items i on i.id = r.item_id
  where p.category in ('Cócteles','Piqueos','Platos','Postres','Entradas','Tragos');
alter table public.pos_respaldo_stock_20261225 enable row level security;
revoke all on public.pos_respaldo_stock_20261225 from anon, authenticated;

update public.pos_products set active = false where id in ('x591ebd91','x7caeacfd','x7e459a39','xb36a9835','xb86305d3','x28a04656');
update public.pos_products set category = 'Refrescos' where id = 'x632dccfe';

update public.pos_inv_items set active = false, updated_at = now()
  where id in (select item_id from public.pos_respaldo_stock_20261225);
delete from public.pos_recipes
  where product_id in (select id from public.pos_products where category in ('Cócteles','Piqueos','Platos','Postres','Entradas','Tragos'));
