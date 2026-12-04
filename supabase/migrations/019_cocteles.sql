-- =====================================================================
--  019 · Carta de cócteles (barra) con stock inicial de 30 cada uno
-- =====================================================================
update public.pos_products set active = false where id in ('t1','t2','t3','t4','t5');
delete from public.pos_recipes where product_id in ('t1','t2','t3','t4','t5');

insert into public.pos_products(id, name, category, price, station, active, sort) values
 ('ck01','Diabla Supay','Cócteles',45,'barra',true,50),
 ('ck02','Dōzo Mule','Cócteles',45,'barra',true,51),
 ('ck03','Moon Dōzo','Cócteles',45,'barra',true,52),
 ('ck04','Taiyo Dōzo','Cócteles',45,'barra',true,53),
 ('ck05','Green Space','Cócteles',45,'barra',true,54),
 ('ck06','Chuflay','Cócteles',39,'barra',true,55),
 ('ck07','Sin Tonic','Cócteles',39,'barra',true,56),
 ('ck08','Singani Sour','Cócteles',39,'barra',true,57),
 ('ck09','Cuba Libre','Cócteles',45,'barra',true,58),
 ('ck10','Mojito','Cócteles',45,'barra',true,59),
 ('ck11','Fernando','Cócteles',45,'barra',true,60),
 ('ck12','Negroni','Cócteles',45,'barra',true,61),
 ('ck13','Old Fashioned','Cócteles',45,'barra',true,62),
 ('ck14','Gin Tonic','Cócteles',45,'barra',true,63),
 ('ck15','Tom Collins','Cócteles',45,'barra',true,64),
 ('ck16','Whisky a las rocas','Cócteles',50,'barra',true,65)
on conflict (id) do update set name = excluded.name, category = excluded.category, price = excluded.price,
  station = excluded.station, active = true, sort = excluded.sort;

do $$
declare r record;
begin
  for r in select id, name, sort from public.pos_products where id like 'ck%' loop
    insert into public.pos_inv_items(id, name, unit, min, stock, sort)
    values ('p_'||r.id, r.name, 'u', 5, 0, r.sort)
    on conflict (id) do update set name = excluded.name, active = true, min = 5, updated_at = now();
    delete from public.pos_recipes where product_id = r.id;
    insert into public.pos_recipes(product_id, item_id, qty) values (r.id, 'p_'||r.id, 1);
    if (select stock from public.pos_inv_items where id = 'p_'||r.id) = 0 then
      perform public.pos_inv_apply('p_'||r.id, 30, 'entrada', 'Stock inicial', null, 'Sistema');
    end if;
  end loop;
end $$;
