-- Foto opcional de cada producto (Inventario → Editar / Añadir producto).
-- La foto (JPEG chico, recortado en la app) va en una tabla aparte para no cargarla
-- en cada recarga: pos_products.img_v cambia cuando cambia la foto y la app la baja una sola vez.
alter table public.pos_products add column if not exists img_v integer;

create table if not exists public.pos_product_img (
  id text primary key references public.pos_products(id) on delete cascade,
  img text not null,
  updated_at timestamptz not null default now()
);
alter table public.pos_product_img enable row level security;
revoke all on public.pos_product_img from anon, authenticated;
grant select on public.pos_product_img to anon, authenticated;
grant select, insert, update, delete on public.pos_product_img to service_role;
drop policy if exists pos_product_img_read on public.pos_product_img;
create policy pos_product_img_read on public.pos_product_img for select using (true);

create or replace function public.pos_product_set_img(p_pin text, p_id text, p_img text)
returns integer
language plpgsql
security definer
set search_path to 'public'
as $function$
declare s public.pos_staff; v integer;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  if not exists (select 1 from public.pos_products where id = p_id) then raise exception 'Producto no encontrado'; end if;
  if p_img is null or p_img = '' then
    delete from public.pos_product_img where id = p_id;
    update public.pos_products set img_v = null where id = p_id;
    return null;
  end if;
  if p_img not like 'data:image/%' or length(p_img) > 400000 then raise exception 'Foto no válida'; end if;
  insert into public.pos_product_img(id, img, updated_at) values (p_id, p_img, now())
    on conflict (id) do update set img = excluded.img, updated_at = now();
  update public.pos_products set img_v = coalesce(img_v, 0) + 1 where id = p_id returning img_v into v;
  return v;
end $function$;
grant execute on function public.pos_product_set_img(text,text,text) to anon, authenticated;
