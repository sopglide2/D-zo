-- 2026-12-25, regla del dueño: solo lo cerrado lleva stock (refrescos, cervezas, botellas, cigarrillos).
-- Lo servido va sin stock: shots y copas de Tequila, Ron, Whisky y Vino espumante (copa).
insert into public.pos_respaldo_stock_20261225 (product_id, item_id, qty, stock, inicio, min, item_active)
  select r.product_id, r.item_id, r.qty, i.stock, i.inicio, i.min, i.active
  from public.pos_recipes r left join public.pos_inv_items i on i.id = r.item_id
  where r.product_id in ('tq1','tq2','rn2','rn3','wh4','v2');
update public.pos_inv_items set active = false, updated_at = now() where id in ('p_tq1','p_tq2','p_rn2','p_rn3','p_wh4','p_v2');
delete from public.pos_recipes where product_id in ('tq1','tq2','rn2','rn3','wh4','v2');
