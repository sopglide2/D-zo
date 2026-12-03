-- Cuenta dividida por persona: cada producto puede tener una persona (seat 1..N).
-- Se cobra por persona (cada una con su factura y su 10% de servicio). La mesa se cierra cuando todo está pagado.

alter table public.pos_order_items add column if not exists seat int;
alter table public.pos_order_items add column if not exists paid_sale bigint;
alter table public.pos_sales add column if not exists seat int;
create index if not exists pos_order_items_paid on public.pos_order_items(paid_sale);

-- el inventario no se mueve cuando solo se reparten filas entre personas
create or replace function public.pos_tg_inv_items()
returns trigger language plpgsql security definer set search_path = public as $$
declare o_q numeric := 0; n_q numeric := 0; d numeric; pid text; v_oid uuid; v_by text; r record;
begin
  if current_setting('pos.skip_inv', true) = 'on' then return null; end if;
  if tg_op in ('UPDATE','DELETE') and old.sent_at is not null then o_q := old.qty; end if;
  if tg_op in ('INSERT','UPDATE') and new.sent_at is not null then n_q := new.qty; end if;
  if tg_op = 'UPDATE' and old.product_id <> new.product_id then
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

-- asignar n unidades de una fila a una persona (p_seat null = sin asignar)
create or replace function public.pos_item_seat(p_item uuid, p_n int, p_seat int, p_by text)
returns uuid language plpgsql security definer set search_path = public as $$
declare it public.pos_order_items; v_dst uuid; n int;
begin
  select i.* into it from public.pos_order_items i join public.pos_orders o on o.id = i.order_id
   where i.id = p_item and o.status = 'open' and i.paid_sale is null for update of i;
  if it.id is null then raise exception 'No se encontró el producto'; end if;
  if p_seat is not null and (p_seat < 1 or p_seat > 50) then raise exception 'Persona no válida'; end if;
  n := least(greatest(coalesce(p_n, it.qty), 1), it.qty);
  if it.seat is not distinct from p_seat then return it.id; end if;
  perform set_config('pos.skip_inv', 'on', true);
  select id into v_dst from public.pos_order_items
   where order_id = it.order_id and product_id = it.product_id and id <> it.id and paid_sale is null
     and coalesce(note,'') = coalesce(it.note,'') and seat is not distinct from p_seat
     and ((sent_at is null) = (it.sent_at is null))
   limit 1 for update;
  if v_dst is not null then
    update public.pos_order_items set qty = qty + n where id = v_dst;
    if n >= it.qty then delete from public.pos_order_items where id = it.id;
    else update public.pos_order_items set qty = qty - n where id = it.id; end if;
  elsif n >= it.qty then
    update public.pos_order_items set seat = p_seat where id = it.id; v_dst := it.id;
  else
    update public.pos_order_items set qty = qty - n where id = it.id;
    insert into public.pos_order_items(order_id, product_id, name, price, qty, station, created_by, note, sent_at, seat)
    values (it.order_id, it.product_id, it.name, it.price, n, it.station, coalesce(p_by, it.created_by), it.note, it.sent_at, p_seat)
    returning id into v_dst;
  end if;
  perform set_config('pos.skip_inv', 'off', true);
  return v_dst;
end $$;
revoke all on function public.pos_item_seat(uuid,int,int,text) from public;
grant execute on function public.pos_item_seat(uuid,int,int,text) to anon, authenticated;

-- agregar producto: solo se suma a la fila sin persona
create or replace function public.pos_add_item(p_table text, p_product text, p_by text, p_waiter text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_order uuid; pr public.pos_products; v_item uuid;
begin
  select * into pr from public.pos_products where id = p_product and active;
  if pr.id is null then raise exception 'Producto no disponible'; end if;
  select id into v_order from public.pos_orders where table_id = p_table and status = 'open';
  if v_order is null then
    begin
      insert into public.pos_orders(table_id, waiter_name) values (p_table, nullif(p_waiter,'')) returning id into v_order;
    exception when unique_violation then
      select id into v_order from public.pos_orders where table_id = p_table and status = 'open';
    end;
  end if;
  update public.pos_order_items set qty = qty + 1
   where id = (select id from public.pos_order_items where order_id = v_order and product_id = p_product and sent_at is null
                 and note = '' and seat is null and paid_sale is null order by created_at limit 1 for update)
   returning id into v_item;
  if v_item is null then
    insert into public.pos_order_items(order_id, product_id, name, price, qty, station, created_by)
    values (v_order, pr.id, pr.name, pr.price, 1, pr.station, p_by) returning id into v_item;
  end if;
  return v_item;
end $$;

create or replace function public.pos_change_qty(p_item uuid, p_delta integer)
returns integer language plpgsql security definer set search_path = public as $$
declare v_order uuid; v_q int;
begin
  select i.order_id, i.qty + p_delta into v_order, v_q from public.pos_order_items i join public.pos_orders o on o.id = i.order_id
   where i.id = p_item and o.status = 'open' and i.paid_sale is null for update of i;
  if v_order is null then return null; end if;
  if v_q <= 0 then delete from public.pos_order_items where id = p_item; else update public.pos_order_items set qty = v_q where id = p_item; end if;
  if not exists (select 1 from public.pos_order_items where order_id = v_order and paid_sale is null) then
    if exists (select 1 from public.pos_order_items where order_id = v_order) then
      update public.pos_orders set status = 'paid', closed_at = now(), bill_requested = false where id = v_order;
    else
      update public.pos_orders set status = 'cancelled', closed_at = now(), bill_requested = false where id = v_order;
    end if;
  end if;
  return greatest(v_q,0);
end $$;

-- cobro: p_seat null = todo lo pendiente; 0 = lo sin asignar; 1..N = esa persona
drop function if exists public.pos_pay_order(text,uuid,numeric,text,numeric,jsonb,jsonb);
create or replace function public.pos_pay_order(p_pin text, p_order uuid, p_disc numeric, p_method text, p_recv numeric, p_customer jsonb,
  p_split jsonb default null, p_seat int default null)
returns public.pos_sales
language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff; o public.pos_orders; v_sub numeric; v_disc numeric; v_base numeric; v_svc numeric; v_total numeric;
        v_recv numeric; v_lines jsonb; v_sale public.pos_sales; v_split jsonb; ef numeric; tj numeric; qr numeric; v_ids uuid[]; v_left int;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  select * into o from public.pos_orders where id = p_order for update;
  if o.id is null or o.status <> 'open' then raise exception 'La cuenta ya fue cobrada o no existe'; end if;
  if p_method not in ('efectivo','tarjeta','qr','mixto') then raise exception 'Método no válido'; end if;
  select array_agg(id) into v_ids from public.pos_order_items
   where order_id = p_order and paid_sale is null
     and (p_seat is null or (p_seat = 0 and seat is null) or seat = p_seat);
  if v_ids is null then raise exception 'No hay nada por cobrar%', case when p_seat is null then '' else ' para esa persona' end; end if;
  select coalesce(sum(price*qty),0) into v_sub from public.pos_order_items where id = any(v_ids);
  if v_sub <= 0 then raise exception 'La cuenta está vacía'; end if;
  v_disc := least(greatest(round(coalesce(p_disc,0),2),0), v_sub);
  v_base := v_sub - v_disc; v_svc := round(v_base * 0.10, 2); v_total := v_base + v_svc;
  if p_method = 'mixto' then
    ef := round(greatest(coalesce((p_split->>'efectivo')::numeric,0),0),2);
    tj := round(greatest(coalesce((p_split->>'tarjeta')::numeric,0),0),2);
    qr := round(greatest(coalesce((p_split->>'qr')::numeric,0),0),2);
    if (ef > 0)::int + (tj > 0)::int + (qr > 0)::int < 2 then raise exception 'El pago mixto necesita al menos dos métodos'; end if;
    if abs(ef + tj + qr - v_total) > 0.009 then raise exception 'Las partes no suman el total (Bs %)', v_total; end if;
    v_split := jsonb_build_object('efectivo', ef, 'tarjeta', tj, 'qr', qr);
    v_recv := coalesce(p_recv, ef);
    if v_recv < ef then raise exception 'El efectivo recibido no cubre la parte en efectivo'; end if;
    v_recv := v_recv + tj + qr;
  else
    v_recv := case when p_method = 'efectivo' then coalesce(p_recv, v_total) else v_total end;
  end if;
  if v_recv < v_total then raise exception 'El monto recibido no cubre el total'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('n', name, 'p', price, 'q', q) order by name),'[]'::jsonb) into v_lines
    from (select name, price, sum(qty) q from public.pos_order_items where id = any(v_ids) group by name, price) g;
  insert into public.pos_sales(order_id, table_id, session_id, waiter_name, cashier_name, method, sub, disc, svc, total, recv, change, lines, customer, split, seat)
  values (o.id, o.table_id, public.pos_open_session_id(s.name), o.waiter_name, s.name, p_method, v_sub, v_disc, v_svc, v_total,
          v_recv, v_recv - v_total, v_lines, coalesce(p_customer,'{}'::jsonb), v_split, p_seat) returning * into v_sale;
  update public.pos_order_items set paid_sale = v_sale.id where id = any(v_ids);
  select count(*) into v_left from public.pos_order_items where order_id = o.id and paid_sale is null;
  if v_left = 0 then
    update public.pos_orders set status = 'paid', closed_at = now() where id = o.id;
    update public.pos_tickets set done_at = now() where order_id = o.id and done_at is null;
  end if;
  insert into public.pos_print_jobs(target, kind, payload) values ('caja', 'factura', to_jsonb(v_sale) || jsonb_build_object('at', (extract(epoch from v_sale.created_at)*1000)::bigint));
  return v_sale;
end $$;
grant execute on function public.pos_pay_order(text,uuid,numeric,text,numeric,jsonb,jsonb,int) to anon, authenticated;

-- precuenta: solo lo pendiente; si hay personas asignadas, una sección por persona
create or replace function public.pos_tg_bill_print()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_items jsonb; v_sub numeric; v_seats jsonb;
begin
  if new.bill_requested and not coalesce(old.bill_requested,false) and new.status = 'open' then
    select coalesce(jsonb_agg(x order by x->>'n'),'[]'::jsonb), coalesce(sum((x->>'t')::numeric),0) into v_items, v_sub
      from (select jsonb_build_object('n', name, 'p', price, 'q', sum(qty), 't', price*sum(qty)) x
              from public.pos_order_items where order_id = new.id and paid_sale is null group by name, price) g;
    if exists (select 1 from public.pos_order_items where order_id = new.id and paid_sale is null and seat is not null) then
      select jsonb_agg(jsonb_build_object('seat', coalesce(seat,0), 'items', its, 'sub', sb, 'svc', round(sb*0.10,2), 'total', sb + round(sb*0.10,2)) order by coalesce(seat,999))
        into v_seats
        from (select seat, jsonb_agg(jsonb_build_object('n', name, 'p', price, 'q', q, 't', price*q) order by name) its, sum(price*q) sb
                from (select seat, name, price, sum(qty) q from public.pos_order_items where order_id = new.id and paid_sale is null
                      group by seat, name, price) a group by seat) b;
    end if;
    insert into public.pos_print_jobs(target, kind, payload) values ('barra', 'precuenta', jsonb_build_object(
      'table', new.table_id, 'waiter', coalesce(new.waiter_name,''), 'pax', new.pax, 'at', (extract(epoch from now())*1000)::bigint,
      'items', v_items, 'sub', v_sub, 'svc', round(v_sub*0.10,2), 'total', v_sub + round(v_sub*0.10,2), 'seats', v_seats));
  end if;
  return new;
end $$;

-- cambiar producto enviado: el nuevo queda con la misma persona
create or replace function public.pos_change_item(p_item uuid, p_product text, p_by text)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  it public.pos_order_items; o public.pos_orders; pr public.pos_products;
  v_new uuid; v_out jsonb; v_in jsonb; tk public.pos_tickets; v_items jsonb; v_done boolean := false; e jsonb;
begin
  select i.* into it from public.pos_order_items i join public.pos_orders x on x.id = i.order_id
   where i.id = p_item and x.status = 'open' and i.paid_sale is null for update of i;
  if it.id is null then raise exception 'No se encontró el producto'; end if;
  if it.sent_at is null then raise exception 'Ese producto aún no se envió'; end if;
  select * into pr from public.pos_products where id = p_product and active;
  if pr.id is null then raise exception 'Producto no disponible'; end if;
  select * into o from public.pos_orders where id = it.order_id;
  if it.qty <= 1 then delete from public.pos_order_items where id = it.id;
  else update public.pos_order_items set qty = qty - 1 where id = it.id; end if;
  insert into public.pos_order_items(order_id, product_id, name, price, qty, station, created_by, sent_at, seat)
  values (it.order_id, pr.id, pr.name, pr.price, 1, pr.station, p_by, now(), it.seat) returning id into v_new;
  select * into tk from public.pos_tickets
   where order_id = it.order_id and station = it.station and done_at is null
     and items @> jsonb_build_array(jsonb_build_object('n', it.name))
   order by created_at desc limit 1 for update;
  if tk.id is not null then
    v_items := '[]'::jsonb;
    for e in select x from jsonb_array_elements(tk.items) as a(x) loop
      if not v_done and e->>'n' = it.name then
        v_done := true;
        if coalesce((e->>'q')::int,1) > 1 then v_items := v_items || jsonb_build_array(jsonb_set(e, '{q}', to_jsonb((e->>'q')::int - 1))); end if;
      else v_items := v_items || jsonb_build_array(e); end if;
    end loop;
    if jsonb_array_length(v_items) = 0 then
      update public.pos_tickets set items = '[]'::jsonb, done_at = now(), delivered_by = 'Cambio' where id = tk.id;
    else
      update public.pos_tickets set items = v_items where id = tk.id;
    end if;
  end if;
  v_out := jsonb_build_array(jsonb_build_object('n', it.name, 'q', 1, 'note', coalesce(it.note,'')));
  v_in  := jsonb_build_array(jsonb_build_object('n', pr.name, 'q', 1, 'note', ''));
  if pr.station = it.station then
    insert into public.pos_tickets(order_id, table_id, station, items, created_by, kind, removed)
    values (it.order_id, o.table_id, pr.station, v_in, p_by, 'cambio', v_out);
  else
    insert into public.pos_tickets(order_id, table_id, station, items, created_by, kind, removed)
    values (it.order_id, o.table_id, pr.station, v_in, p_by, 'cambio', '[]'::jsonb);
    insert into public.pos_print_jobs(target, kind, payload)
    values (it.station, 'cambio', jsonb_build_object(
      'station', it.station, 'table', o.table_id, 'waiter', coalesce(o.waiter_name,''), 'pax', coalesce(o.pax,0),
      'by', coalesce(p_by,''), 'at', (extract(epoch from now())*1000)::bigint, 'items', '[]'::jsonb, 'out', v_out));
  end if;
  return v_new;
end $$;

-- nota parcial: respeta la persona
create or replace function public.pos_item_note(p_item uuid, p_n int, p_note text, p_by text)
returns uuid
language plpgsql security definer set search_path = public as $$
declare it public.pos_order_items; v_note text := left(trim(coalesce(p_note,'')), 140); v_dst uuid; n int;
begin
  select i.* into it from public.pos_order_items i join public.pos_orders o on o.id = i.order_id
   where i.id = p_item and o.status = 'open' for update of i;
  if it.id is null then raise exception 'No se encontró el producto'; end if;
  if it.sent_at is not null then raise exception 'Ese producto ya se envió'; end if;
  n := least(greatest(coalesce(p_n, it.qty), 1), it.qty);
  if coalesce(it.note,'') = v_note then return it.id; end if;
  select id into v_dst from public.pos_order_items
   where order_id = it.order_id and product_id = it.product_id and sent_at is null and coalesce(note,'') = v_note and id <> it.id
     and seat is not distinct from it.seat and paid_sale is null
   limit 1 for update;
  if v_dst is not null then
    update public.pos_order_items set qty = qty + n where id = v_dst;
    if n >= it.qty then delete from public.pos_order_items where id = it.id;
    else update public.pos_order_items set qty = qty - n where id = it.id; end if;
    return v_dst;
  end if;
  if n >= it.qty then
    update public.pos_order_items set note = v_note where id = it.id;
    return it.id;
  end if;
  update public.pos_order_items set qty = qty - n where id = it.id;
  insert into public.pos_order_items(order_id, product_id, name, price, qty, station, created_by, note, seat)
  values (it.order_id, it.product_id, it.name, it.price, n, it.station, coalesce(p_by, it.created_by), v_note, it.seat)
  returning id into v_dst;
  return v_dst;
end $$;
