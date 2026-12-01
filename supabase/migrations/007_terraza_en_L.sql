-- 007: plano con solo Salón y Terraza (terraza en L con 8 mesas)
-- Las mesas de barra se desactivan (no se borran: quedan en el historial de ventas)
update public.pos_tables set active = false where zone = 'Barra';
insert into public.pos_tables(id, zone, sort, active) values
  ('T5','Terraza',16,true),('T6','Terraza',17,true),('T7','Terraza',18,true),('T8','Terraza',19,true)
on conflict (id) do update set zone = excluded.zone, active = true;
update public.pos_tables set sort = 8 + cast(substr(id,2) as int) - 1 where zone = 'Terraza';
