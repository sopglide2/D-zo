-- Venta directa del salón: la cajera cobra sin escoger mesa.
-- Usa una "mesa" interna SV (zona Salón) que no aparece en el plano; el ticket no muestra mesa.
insert into public.pos_tables(id, zone, sort, active) values ('SV', 'Salón', 999, true)
on conflict (id) do update set zone = 'Salón', active = true;
