-- Pago mixto: una cuenta pagada en partes (efectivo + QR + tarjeta).
-- pos_sales.split guarda cuánto se cobró por cada método: {"efectivo":x,"tarjeta":y,"qr":z}.
-- recv = efectivo recibido + tarjeta + QR; change = vuelto del efectivo.

alter table public.pos_sales add column if not exists split jsonb;
alter table public.pos_sales drop constraint if exists pos_sales_method_check;
alter table public.pos_sales add constraint pos_sales_method_check check (method in ('efectivo','tarjeta','qr','mixto'));

-- monto de una venta por método (sirve para ventas simples y mixtas)
create or replace function public.pos_sale_part(v public.pos_sales, k text)
returns numeric language sql immutable as $$
  select case when v.method = 'mixto' then coalesce((v.split->>k)::numeric, 0)
              when v.method = k then v.total else 0 end
$$;

drop function if exists public.pos_pay_order(text,uuid,numeric,text,numeric,jsonb);
create or replace function public.pos_pay_order(p_pin text, p_order uuid, p_disc numeric, p_method text, p_recv numeric, p_customer jsonb, p_split jsonb default null)
returns public.pos_sales
language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff; o public.pos_orders; v_sub numeric; v_disc numeric; v_base numeric; v_svc numeric; v_total numeric;
        v_recv numeric; v_lines jsonb; v_sale public.pos_sales; v_split jsonb; ef numeric; tj numeric; qr numeric;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  select * into o from public.pos_orders where id = p_order for update;
  if o.id is null or o.status <> 'open' then raise exception 'La cuenta ya fue cobrada o no existe'; end if;
  if p_method not in ('efectivo','tarjeta','qr','mixto') then raise exception 'Método no válido'; end if;
  select coalesce(sum(price*qty),0) into v_sub from public.pos_order_items where order_id = p_order;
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
    from (select name, price, sum(qty) q from public.pos_order_items where order_id = p_order group by name, price) g;
  insert into public.pos_sales(order_id, table_id, session_id, waiter_name, cashier_name, method, sub, disc, svc, total, recv, change, lines, customer, split)
  values (o.id, o.table_id, public.pos_open_session_id(s.name), o.waiter_name, s.name, p_method, v_sub, v_disc, v_svc, v_total,
          v_recv, v_recv - v_total, v_lines, coalesce(p_customer,'{}'::jsonb), v_split) returning * into v_sale;
  update public.pos_orders set status = 'paid', closed_at = now() where id = o.id;
  update public.pos_tickets set done_at = now() where order_id = o.id and done_at is null;
  insert into public.pos_print_jobs(target, kind, payload) values ('caja', 'factura', to_jsonb(v_sale) || jsonb_build_object('at', (extract(epoch from v_sale.created_at)*1000)::bigint));
  return v_sale;
end $$;
grant execute on function public.pos_pay_order(text,uuid,numeric,text,numeric,jsonb,jsonb) to anon, authenticated;

create or replace function public.pos_close_session(p_pin text, p_denoms jsonb, p_card numeric, p_qr numeric, p_note text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff; c public.pos_cash_sessions; r jsonb; v_cash numeric := 0; k text; v_by jsonb; v_cnt jsonb; e numeric; t numeric; q numeric;
        v_net numeric; v_svc numeric; v_disc numeric; v_gross numeric; v_n int; v_in numeric; v_out numeric; v_exp numeric;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  select * into c from public.pos_cash_sessions where closed_at is null for update;
  if c.id is null then raise exception 'No hay caja abierta'; end if;
  if exists (select 1 from public.pos_orders where status = 'open' and exists (select 1 from public.pos_order_items i where i.order_id = pos_orders.id)) then
    raise exception 'Hay mesas con consumo sin cobrar';
  end if;
  for k in select jsonb_object_keys(coalesce(p_denoms,'{}'::jsonb)) loop
    v_cash := v_cash + k::numeric * greatest(coalesce((p_denoms->>k)::numeric,0),0);
  end loop;
  v_cash := round(v_cash,2);
  select coalesce(sum(public.pos_sale_part(x,'efectivo')),0), coalesce(sum(public.pos_sale_part(x,'tarjeta')),0),
         coalesce(sum(public.pos_sale_part(x,'qr')),0), coalesce(sum(sub-disc),0), coalesce(sum(svc),0), coalesce(sum(disc),0), coalesce(sum(total),0), count(*)
    into e, t, q, v_net, v_svc, v_disc, v_gross, v_n from public.pos_sales x where session_id = c.id;
  v_by := jsonb_build_object('efectivo', e, 'tarjeta', t, 'qr', q);
  select jsonb_build_object('efectivo', count(*) filter (where public.pos_sale_part(x,'efectivo') > 0),
                            'tarjeta', count(*) filter (where public.pos_sale_part(x,'tarjeta') > 0),
                            'qr', count(*) filter (where public.pos_sale_part(x,'qr') > 0),
                            'mixto', count(*) filter (where method = 'mixto'))
    into v_cnt from public.pos_sales x where session_id = c.id;
  select coalesce(sum(amt) filter (where type='in'),0), coalesce(sum(amt) filter (where type='out'),0) into v_in, v_out from public.pos_cash_moves where session_id = c.id;
  v_exp := c.fondo + e + v_in - v_out;
  r := jsonb_build_object('id', c.id, 'opened', (extract(epoch from c.opened_at)*1000)::bigint, 'closed', (extract(epoch from now())*1000)::bigint,
    'opened_by', c.opened_by, 'closed_by', s.name, 'fondo', c.fondo, 'tickets', v_n, 'net', v_net, 'svc', v_svc, 'disc', v_disc,
    'gross', v_gross, 'by', v_by, 'cnt', v_cnt, 'ins', v_in, 'outs', v_out,
    'moves', coalesce((select jsonb_agg(jsonb_build_object('t',(extract(epoch from created_at)*1000)::bigint,'type',type,'amt',amt,'motivo',motivo) order by created_at) from public.pos_cash_moves where session_id = c.id),'[]'::jsonb),
    'expCash', v_exp, 'cash', v_cash, 'card', coalesce(p_card,0), 'qr', coalesce(p_qr,0),
    'dc', v_cash - v_exp, 'dk', coalesce(p_card,0) - t, 'dq', coalesce(p_qr,0) - q,
    'diffTotal', (v_cash - v_exp) + (coalesce(p_card,0) - t) + (coalesce(p_qr,0) - q),
    'denoms', coalesce(p_denoms,'{}'::jsonb), 'note', coalesce(trim(p_note),''));
  update public.pos_cash_sessions set closed_at = now(), closed_by = s.name, report = r where id = c.id;
  insert into public.pos_print_jobs(target, kind, payload) values ('caja', 'cierre', r);
  return r;
end $$;
