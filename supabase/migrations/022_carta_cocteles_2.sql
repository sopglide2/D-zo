-- 022 · Nueva carta de cócteles (25) — la anterior (ck01–ck16) sale de la carta
update public.pos_products set active = false where id like 'ck%';
update public.pos_inv_items set active = false where id like 'p_ck%';
delete from public.pos_recipes where product_id like 'ck%';

insert into public.pos_products(id, name, category, price, station, active, sort) values
 ('cc01','Diabla Supay','Cócteles',49,'barra',true,50),
 ('cc02','Dōzo Mule','Cócteles',49,'barra',true,51),
 ('cc03','Moon Dōzo','Cócteles',49,'barra',true,52),
 ('cc04','Taiyo Dōzo','Cócteles',49,'barra',true,53),
 ('cc05','Green Space','Cócteles',49,'barra',true,54),
 ('cc06','Funky Singani','Cócteles',49,'barra',true,55),
 ('cc07','Smoky Dōzo','Cócteles',49,'barra',true,56),
 ('cc08','Singroni','Cócteles',49,'barra',true,57),
 ('cc09','Morada Nikkei','Cócteles',49,'barra',true,58),
 ('cc10','Golden Dragon','Cócteles',49,'barra',true,59),
 ('cc11','Red Samurai','Cócteles',49,'barra',true,60),
 ('cc12','Habana Ginger','Cócteles',49,'barra',true,61),
 ('cc13','Apple Vodka','Cócteles',49,'barra',true,62),
 ('cc14','Cuba Libre','Cócteles',39,'barra',true,63),
 ('cc15','Fernando (Fernet con Coca)','Cócteles',39,'barra',true,64),
 ('cc16','Negroni','Cócteles',50,'barra',true,65),
 ('cc17','Whisky Sour','Cócteles',50,'barra',true,66),
 ('cc18','Singani Sour','Cócteles',50,'barra',true,67),
 ('cc19','Old Fashioned','Cócteles',50,'barra',true,68),
 ('cc20','Aperol Spritz','Cócteles',50,'barra',true,69),
 ('cc21','Cosmopolitan','Cócteles',50,'barra',true,70),
 ('cc22','Manhattan','Cócteles',50,'barra',true,71),
 ('cc23','Paloma','Cócteles',50,'barra',true,72),
 ('cc24','Chuflay','Cócteles',50,'barra',true,73),
 ('cc25','La Ñatita (Cóctel del Barman)','Cócteles',60,'barra',true,74)
on conflict (id) do update set name = excluded.name, category = excluded.category, price = excluded.price,
  station = excluded.station, active = true, sort = excluded.sort;

do $$
declare r record;
begin
  for r in select id, name, sort from public.pos_products where id like 'cc%' loop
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
