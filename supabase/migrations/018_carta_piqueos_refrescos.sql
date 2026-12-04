-- =====================================================================
--  018 · Carta real: Piqueos + Refrescos pequeños con stock,
--        y edición de productos/precios desde Inventario (caja/admin)
-- =====================================================================

-- Editar o crear un producto de la carta
create or replace function public.pos_product_save(p_pin text, p_id text, p_name text, p_price numeric,
  p_category text, p_station text, p_active boolean default true)
returns text language plpgsql security definer set search_path = public as $$
declare s public.pos_staff; v_id text := nullif(trim(coalesce(p_id,'')),'');
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  if coalesce(trim(p_name),'') = '' then raise exception 'Escribe el nombre'; end if;
  if coalesce(trim(p_category),'') = '' then raise exception 'Elige la categoría'; end if;
  if p_price is null or p_price < 0 then raise exception 'Precio no válido'; end if;
  if p_station not in ('cocina','barra') then raise exception 'Elige cocina o barra'; end if;
  if v_id is null then
    v_id := 'x' || substr(replace(gen_random_uuid()::text,'-',''),1,8);
    insert into public.pos_products(id, name, category, price, station, active, sort)
    values (v_id, trim(p_name), trim(p_category), round(p_price,2), p_station, coalesce(p_active,true),
            coalesce((select max(sort)+1 from public.pos_products where category = trim(p_category)),
                     (select max(sort)+1 from public.pos_products), 0));
  else
    update public.pos_products set name = trim(p_name), category = trim(p_category), price = round(p_price,2),
      station = p_station, active = coalesce(p_active,true) where id = v_id;
    if not found then raise exception 'Producto no encontrado'; end if;
    update public.pos_inv_items set name = trim(p_name), updated_at = now() where id = 'p_' || v_id;
  end if;
  return v_id;
end $$;
revoke all on function public.pos_product_save(text,text,text,numeric,text,text,boolean) from public;
grant execute on function public.pos_product_save(text,text,text,numeric,text,text,boolean) to anon, authenticated;

-- La comida de prueba y los "Sin alcohol" de prueba salen de la carta
update public.pos_products set active = false where id in ('e1','e2','e3','e4','p1','p2','p3','p4','p5','s1','s2','s3','s4');
update public.pos_inv_items set active = false where id in ('p_s1','p_s3');
delete from public.pos_recipes where product_id in ('e1','e2','e3','e4','p1','p2','p3','p4','p5','s1','s2','s3','s4');

-- Piqueos (cocina) — precio provisional Bs 50, se edita en Inventario › Carta
insert into public.pos_products(id, name, category, price, station, active, sort) values
 ('pq01','TacoDŌZO','Piqueos',50,'cocina',true,0),
 ('pq02','Tortitas de choclo','Piqueos',50,'cocina',true,1),
 ('pq03','DŌZOduck','Piqueos',50,'cocina',true,2),
 ('pq04','Ostiones a la parmesana','Piqueos',50,'cocina',true,3),
 ('pq05','Empanadas de marisco','Piqueos',50,'cocina',true,4),
 ('pq06','Dumplings','Piqueos',50,'cocina',true,5),
 ('pq07','Dumplings vegetarianos','Piqueos',50,'cocina',true,6),
 ('pq08','Tartar japonés','Piqueos',50,'cocina',true,7),
 ('pq09','Tiradito de mango habanero','Piqueos',50,'cocina',true,8),
 ('pq10','Panceta glaseada','Piqueos',50,'cocina',true,9),
 ('pq11','Trío de hamburguesas','Piqueos',50,'cocina',true,10),
 ('pq12','Ceviche clásico','Piqueos',50,'cocina',true,11),
 ('pq13','Ceviche de la casa','Piqueos',50,'cocina',true,12),
 ('pq14','Ceviche de coco','Piqueos',50,'cocina',true,13),
 ('pq15','Trío de ceviches','Piqueos',50,'cocina',true,14),
 ('pq16','Anticucho de pollo','Piqueos',50,'cocina',true,15),
 ('pq17','Wantanes','Piqueos',50,'cocina',true,16)
on conflict (id) do update set name = excluded.name, category = excluded.category, station = excluded.station, active = true, sort = excluded.sort;

-- Refrescos pequeños (barra) — Bs 50 provisional, con stock
insert into public.pos_products(id, name, category, price, station, active, sort) values
 ('rf1','Coca-Cola pequeña','Refrescos',50,'barra',true,20),
 ('rf2','Coca-Cola Zero pequeña','Refrescos',50,'barra',true,21),
 ('rf3','Sprite pequeña','Refrescos',50,'barra',true,22),
 ('rf4','Fanta pequeña','Refrescos',50,'barra',true,23),
 ('rf5','Agua sin gas pequeña','Refrescos',50,'barra',true,24),
 ('rf6','Agua con gas pequeña','Refrescos',50,'barra',true,25)
on conflict (id) do update set name = excluded.name, category = excluded.category, station = excluded.station, active = true, sort = excluded.sort;

update public.pos_products set sort = 30 + sort where category in ('Cervezas','Tragos') and sort < 30;

-- Stock de refrescos: 1 botella por venta, stock inicial 24, mínimo 6
do $$
declare r record;
begin
  for r in select id, name, sort from public.pos_products where category = 'Refrescos' loop
    insert into public.pos_inv_items(id, name, unit, min, stock, sort)
    values ('p_'||r.id, r.name, 'u', 6, 0, r.sort)
    on conflict (id) do update set name = excluded.name, active = true, min = 6, updated_at = now();
    delete from public.pos_recipes where product_id = r.id;
    insert into public.pos_recipes(product_id, item_id, qty) values (r.id, 'p_'||r.id, 1);
    if (select stock from public.pos_inv_items where id = 'p_'||r.id) = 0 then
      perform public.pos_inv_apply('p_'||r.id, 24, 'entrada', 'Stock inicial', null, 'Sistema');
    end if;
  end loop;
end $$;

-- Cambios de carta y precios llegan al instante a todos los equipos
do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'pos_products') then
    alter publication supabase_realtime add table public.pos_products;
  end if;
end $$;
