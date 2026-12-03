-- Inventario: stock por producto, insumos con recetas, movimientos y conteos.
-- Un producto "se vende tal cual" = receta con 1 insumo (ej. Paceña 620 ml × 1).

create table if not exists public.pos_inv_items (
  id text primary key,
  name text not null,
  unit text not null default 'u' check (unit in ('u','kg','g','l','ml')),
  stock numeric not null default 0,
  min numeric not null default 0,
  cost numeric not null default 0,
  active boolean not null default true,
  sort int not null default 0,
  updated_at timestamptz not null default now()
);
create table if not exists public.pos_recipes (
  product_id text not null references public.pos_products(id) on delete cascade,
  item_id text not null references public.pos_inv_items(id) on delete cascade,
  qty numeric not null check (qty > 0),
  primary key (product_id, item_id)
);
create table if not exists public.pos_inv_moves (
  id bigserial primary key,
  item_id text not null references public.pos_inv_items(id) on delete cascade,
  type text not null check (type in ('venta','devolucion','entrada','merma','ajuste','conteo')),
  qty numeric not null,
  stock_after numeric,
  note text not null default '',
  ref text,
  created_by text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists pos_inv_moves_item on public.pos_inv_moves(item_id, created_at desc);
create index if not exists pos_inv_moves_at on public.pos_inv_moves(created_at desc);
create table if not exists public.pos_inv_counts (
  id bigserial primary key,
  lines jsonb not null,
  note text not null default '',
  created_by text not null default '',
  created_at timestamptz not null default now()
);

do $$ declare t text; begin
  foreach t in array array['pos_inv_items','pos_recipes','pos_inv_moves','pos_inv_counts'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to anon, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to service_role', t);
    execute format('drop policy if exists %I on public.%I', t||'_read', t);
    execute format('create policy %I on public.%I for select using (true)', t||'_read', t);
  end loop;
end $$;
grant usage, select on all sequences in schema public to service_role;

-- realtime para que el "agotado" llegue a todos los celulares
do $$ begin
  begin alter publication supabase_realtime add table public.pos_inv_items; exception when others then null; end;
  begin alter publication supabase_realtime add table public.pos_recipes; exception when others then null; end;
end $$;

-- mueve stock y registra el movimiento
create or replace function public.pos_inv_apply(p_item text, p_delta numeric, p_type text, p_note text, p_ref text, p_by text)
returns numeric language plpgsql security definer set search_path = public as $$
declare v numeric;
begin
  update public.pos_inv_items set stock = stock + p_delta, updated_at = now() where id = p_item returning stock into v;
  if v is null then return null; end if;
  insert into public.pos_inv_moves(item_id, type, qty, stock_after, note, ref, created_by)
  values (p_item, p_type, p_delta, v, coalesce(p_note,''), p_ref, coalesce(p_by,''));
  return v;
end $$;
revoke all on function public.pos_inv_apply(text,numeric,text,text,text,text) from public, anon, authenticated;

-- Descuento automático: cuando un producto se ENVÍA (comanda), cambia su cantidad enviada o se quita
create or replace function public.pos_tg_inv_items()
returns trigger language plpgsql security definer set search_path = public as $$
declare o_q numeric := 0; n_q numeric := 0; d numeric; pid text; v_oid uuid; v_by text; r record;
begin
  if tg_op in ('UPDATE','DELETE') and old.sent_at is not null then o_q := old.qty; end if;
  if tg_op in ('INSERT','UPDATE') and new.sent_at is not null then n_q := new.qty; end if;
  if tg_op = 'UPDATE' and old.product_id <> new.product_id then
    -- cambio de producto en la misma fila: devolver el viejo y descontar el nuevo
    for r in select item_id, qty from public.pos_recipes where product_id = old.product_id loop
      perform public.pos_inv_apply(r.item_id, r.qty * o_q, 'devolucion', old.name, old.order_id::text, coalesce(new.created_by,''));
    end loop;
    o_q := 0;
  end if;
  d := n_q - o_q;
  if d = 0 then return null; end if;
  pid := case when tg_op = 'DELETE' then old.product_id else new.product_id end;
  v_oid := case when tg_op = 'DELETE' then old.order_id else new.order_id end;
  v_by := case when tg_op = 'DELETE' then coalesce(old.created_by,'') else coalesce(new.created_by,'') end;
  for r in select rc.item_id, rc.qty, p.name from public.pos_recipes rc join public.pos_products p on p.id = rc.product_id where rc.product_id = pid loop
    perform public.pos_inv_apply(r.item_id, -(r.qty * d), case when d > 0 then 'venta' else 'devolucion' end, r.name, v_oid::text, v_by);
  end loop;
  return null;
end $$;
drop trigger if exists pos_inv_items_tg on public.pos_order_items;
create trigger pos_inv_items_tg after insert or update of sent_at, qty, product_id or delete on public.pos_order_items
  for each row execute function public.pos_tg_inv_items();

-- ===== RPCs (solo caja / admin) =====
create or replace function public.pos_inv_save_item(p_pin text, p_id text, p_name text, p_unit text, p_min numeric, p_cost numeric, p_stock numeric default null)
returns text language plpgsql security definer set search_path = public as $$
declare s public.pos_staff; v_id text := nullif(trim(coalesce(p_id,'')),''); v_old numeric;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  if coalesce(trim(p_name),'') = '' then raise exception 'Escribe el nombre'; end if;
  if v_id is null then
    v_id := 'i' || substr(md5(random()::text || clock_timestamp()::text), 1, 8);
    insert into public.pos_inv_items(id, name, unit, min, cost, stock, sort)
    values (v_id, trim(p_name), coalesce(p_unit,'u'), greatest(coalesce(p_min,0),0), greatest(coalesce(p_cost,0),0), 0,
            coalesce((select max(sort)+1 from public.pos_inv_items),0));
    if coalesce(p_stock,0) <> 0 then perform public.pos_inv_apply(v_id, p_stock, 'entrada', 'Stock inicial', null, s.name); end if;
  else
    update public.pos_inv_items set name = trim(p_name), unit = coalesce(p_unit,unit), min = greatest(coalesce(p_min,0),0),
      cost = greatest(coalesce(p_cost,0),0), active = true, updated_at = now() where id = v_id returning stock into v_old;
    if v_old is null then raise exception 'No se encontró el insumo'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.pos_inv_delete_item(p_pin text, p_id text)
returns void language plpgsql security definer set search_path = public as $$
declare s public.pos_staff;
begin
  s := public.pos_staff_by_pin(p_pin, array['admin']);
  delete from public.pos_recipes where item_id = p_id;
  update public.pos_inv_items set active = false, updated_at = now() where id = p_id;
end $$;

create or replace function public.pos_inv_move(p_pin text, p_item text, p_type text, p_qty numeric, p_note text)
returns numeric language plpgsql security definer set search_path = public as $$
declare s public.pos_staff; v numeric; d numeric;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  if p_type not in ('entrada','merma','ajuste') then raise exception 'Movimiento no válido'; end if;
  if coalesce(p_qty,0) = 0 then raise exception 'Escribe la cantidad'; end if;
  d := case p_type when 'entrada' then abs(p_qty) when 'merma' then -abs(p_qty) else p_qty end;
  v := public.pos_inv_apply(p_item, d, p_type, left(coalesce(p_note,''),140), null, s.name);
  if v is null then raise exception 'No se encontró el insumo'; end if;
  return v;
end $$;

create or replace function public.pos_inv_set_recipe(p_pin text, p_product text, p_lines jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare s public.pos_staff; e jsonb;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  delete from public.pos_recipes where product_id = p_product;
  for e in select x from jsonb_array_elements(coalesce(p_lines,'[]'::jsonb)) x loop
    if coalesce((e->>'qty')::numeric,0) > 0 and exists (select 1 from public.pos_inv_items where id = e->>'item' and active) then
      insert into public.pos_recipes(product_id, item_id, qty) values (p_product, e->>'item', (e->>'qty')::numeric)
      on conflict (product_id, item_id) do update set qty = excluded.qty;
    end if;
  end loop;
end $$;

-- "Se vende tal cual": crea el insumo con el nombre del producto y lo enlaza 1 a 1
create or replace function public.pos_inv_simple(p_pin text, p_product text, p_stock numeric, p_min numeric)
returns text language plpgsql security definer set search_path = public as $$
declare s public.pos_staff; pr public.pos_products; v_id text;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  select * into pr from public.pos_products where id = p_product;
  if pr.id is null then raise exception 'Producto no encontrado'; end if;
  v_id := 'p_' || pr.id;
  insert into public.pos_inv_items(id, name, unit, min, stock, sort)
  values (v_id, pr.name, 'u', greatest(coalesce(p_min,0),0), 0, coalesce((select max(sort)+1 from public.pos_inv_items),0))
  on conflict (id) do update set name = excluded.name, active = true, min = excluded.min, updated_at = now();
  delete from public.pos_recipes where product_id = pr.id;
  insert into public.pos_recipes(product_id, item_id, qty) values (pr.id, v_id, 1);
  if coalesce(p_stock,0) <> 0 then perform public.pos_inv_apply(v_id, p_stock, 'entrada', 'Stock inicial', null, s.name); end if;
  return v_id;
end $$;

-- Conteo físico: fija el stock al contado y guarda las diferencias
create or replace function public.pos_inv_count(p_pin text, p_lines jsonb, p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s public.pos_staff; e jsonb; it public.pos_inv_items; out jsonb := '[]'::jsonb; c numeric; r jsonb; v_id bigint;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  for e in select x from jsonb_array_elements(coalesce(p_lines,'[]'::jsonb)) x loop
    if e->>'counted' is null or e->>'counted' = '' then continue; end if;
    select * into it from public.pos_inv_items where id = e->>'item' for update;
    if it.id is null then continue; end if;
    c := (e->>'counted')::numeric;
    out := out || jsonb_build_array(jsonb_build_object('item', it.id, 'n', it.name, 'u', it.unit, 'expected', it.stock, 'counted', c,
            'diff', c - it.stock, 'cost', it.cost));
    if c <> it.stock then perform public.pos_inv_apply(it.id, c - it.stock, 'conteo', coalesce(p_note,''), null, s.name); end if;
  end loop;
  if jsonb_array_length(out) = 0 then raise exception 'No contaste ningún insumo'; end if;
  insert into public.pos_inv_counts(lines, note, created_by) values (out, left(coalesce(p_note,''),200), s.name) returning id into v_id;
  r := jsonb_build_object('id', v_id, 'lines', out, 'by', s.name, 't', (extract(epoch from now())*1000)::bigint);
  return r;
end $$;

grant execute on function public.pos_inv_save_item(text,text,text,text,numeric,numeric,numeric),
  public.pos_inv_delete_item(text,text), public.pos_inv_move(text,text,text,numeric,text),
  public.pos_inv_set_recipe(text,text,jsonb), public.pos_inv_simple(text,text,numeric,numeric),
  public.pos_inv_count(text,jsonb,text) to anon, authenticated;
