-- Cobro sin propina: si el cliente no paga el servicio del 10%, la caja lo indica (p_svc = false)
-- y la venta queda con svc = 0. Por defecto se cobra el servicio, como antes.
drop function if exists public.pos_pay_order(text, uuid, numeric, text, numeric, jsonb, jsonb, integer);

create or replace function public.pos_pay_order(p_pin text, p_order uuid, p_disc numeric, p_method text, p_recv numeric, p_customer jsonb,
  p_split jsonb default null, p_seat integer default null, p_svc boolean default true)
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
  v_svc := case when coalesce(p_svc, true) then round(v_base * 0.10, 2) else 0 end;
  v_total := v_base + v_svc;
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

grant execute on function public.pos_pay_order(text, uuid, numeric, text, numeric, jsonb, jsonb, integer, boolean) to anon, authenticated;
