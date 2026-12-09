-- 1) Sin servicio / propina: se cobra solo lo consumido (svc = 0) en el cobro y en la precuenta.
-- 2) Una mesa abierta solo la puede usar el mesero que la atiende (caja y admin sí pueden).

create or replace function public.pos_pay_order(p_pin text, p_order uuid, p_disc numeric, p_method text, p_recv numeric, p_customer jsonb,
  p_split jsonb default null, p_seat integer default null)
 returns pos_sales
 language plpgsql
 security definer
 set search_path to 'public', 'extensions'
as $function$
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
  v_base := v_sub - v_disc;
  v_svc := 0;  -- ya no se cobra servicio
  v_total := v_base;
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
end $function$;

create or replace function public.pos_tg_bill_print()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_items jsonb; v_sub numeric; v_seats jsonb; v_plan jsonb := coalesce(new.pay_plan,'{}'::jsonb);
begin
  if new.bill_requested and not coalesce(old.bill_requested,false) and new.status = 'open' then
    select coalesce(jsonb_agg(x order by x->>'n'),'[]'::jsonb), coalesce(sum((x->>'t')::numeric),0) into v_items, v_sub
      from (select jsonb_build_object('n', name, 'p', price, 'q', sum(qty), 't', price*sum(qty)) x
              from public.pos_order_items where order_id = new.id and paid_sale is null group by name, price) g;
    if exists (select 1 from public.pos_order_items where order_id = new.id and paid_sale is null and seat is not null) then
      select jsonb_agg(jsonb_build_object('seat', coalesce(seat,0), 'items', its, 'sub', sb, 'svc', 0, 'total', sb,
               'method', v_plan->(coalesce(seat,0)::text)) order by coalesce(seat,999))
        into v_seats
        from (select seat, jsonb_agg(jsonb_build_object('n', name, 'p', price, 'q', q, 't', price*q) order by name) its, sum(price*q) sb
                from (select seat, name, price, sum(qty) q from public.pos_order_items where order_id = new.id and paid_sale is null
                      group by seat, name, price) a group by seat) b;
    end if;
    insert into public.pos_print_jobs(target, kind, payload) values ('barra', 'precuenta', jsonb_build_object(
      'table', new.table_id, 'waiter', coalesce(new.waiter_name,''), 'pax', new.pax, 'at', (extract(epoch from now())*1000)::bigint,
      'items', v_items, 'sub', v_sub, 'svc', 0, 'total', v_sub, 'seats', v_seats,
      'method', v_plan->'all'));
  end if;
  return new;
end $function$;

create or replace function public.pos_add_item(p_table text, p_product text, p_by text, p_waiter text default null)
 returns uuid
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_order uuid; v_owner text; pr public.pos_products; v_item uuid;
begin
  select * into pr from public.pos_products where id = p_product and active;
  if pr.id is null then raise exception 'Producto no disponible'; end if;
  select id, waiter_name into v_order, v_owner from public.pos_orders where table_id = p_table and status = 'open';
  -- un mesero no puede agregar en la mesa que atiende otro mesero
  if v_order is not null and v_owner is not null and v_owner <> coalesce(p_by,'')
     and exists (select 1 from public.pos_staff where name = p_by and role = 'mesero' and active) then
    raise exception 'La mesa % la atiende %. Solo ese mesero puede usarla.', p_table, v_owner;
  end if;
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
end $function$;
