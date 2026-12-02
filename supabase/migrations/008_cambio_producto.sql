-- Cambiar un producto que ya se envió (el mesero se equivocó).
-- Quita 1 del producto enviado, agrega 1 del nuevo (ya enviado) y avisa a cocina/barra
-- con un ticket de CAMBIO: lo que se anula y lo que se prepara.

alter table public.pos_tickets add column if not exists kind text not null default 'comanda';
alter table public.pos_tickets add column if not exists removed jsonb not null default '[]'::jsonb;

alter table public.pos_print_jobs drop constraint if exists pos_print_jobs_kind_check;
alter table public.pos_print_jobs add constraint pos_print_jobs_kind_check
  check (kind in ('comanda','precuenta','factura','cierre','prueba','cambio'));

create or replace function public.pos_tg_ticket_print()
returns trigger language plpgsql security definer set search_path = public as $$
declare o public.pos_orders;
begin
  select * into o from public.pos_orders where id = new.order_id;
  insert into public.pos_print_jobs(target, kind, payload)
  values (new.station, case when new.kind = 'cambio' then 'cambio' else 'comanda' end, jsonb_build_object(
    'ticket', new.id, 'station', new.station, 'table', new.table_id,
    'waiter', coalesce(o.waiter_name,''), 'pax', coalesce(o.pax,0), 'by', coalesce(new.created_by,''),
    'at', (extract(epoch from new.created_at)*1000)::bigint, 'items', new.items, 'out', new.removed));
  return new;
end $$;

create or replace function public.pos_change_item(p_item uuid, p_product text, p_by text)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  it public.pos_order_items; o public.pos_orders; pr public.pos_products;
  v_new uuid; v_out jsonb; v_in jsonb; tk public.pos_tickets; v_items jsonb; v_done boolean := false; e jsonb;
begin
  select i.* into it from public.pos_order_items i join public.pos_orders x on x.id = i.order_id
   where i.id = p_item and x.status = 'open' for update of i;
  if it.id is null then raise exception 'No se encontró el producto'; end if;
  if it.sent_at is null then raise exception 'Ese producto aún no se envió'; end if;
  select * into pr from public.pos_products where id = p_product and active;
  if pr.id is null then raise exception 'Producto no disponible'; end if;
  select * into o from public.pos_orders where id = it.order_id;

  -- 1 menos del producto equivocado
  if it.qty <= 1 then delete from public.pos_order_items where id = it.id;
  else update public.pos_order_items set qty = qty - 1 where id = it.id; end if;

  -- 1 del producto correcto, ya enviado
  insert into public.pos_order_items(order_id, product_id, name, price, qty, station, created_by, sent_at)
  values (it.order_id, pr.id, pr.name, pr.price, 1, pr.station, p_by, now()) returning id into v_new;

  -- Entregas: descontar el producto equivocado de la comanda pendiente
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
    -- el área nueva prepara; el área anterior solo recibe el aviso de anulación
    insert into public.pos_tickets(order_id, table_id, station, items, created_by, kind, removed)
    values (it.order_id, o.table_id, pr.station, v_in, p_by, 'cambio', '[]'::jsonb);
    insert into public.pos_print_jobs(target, kind, payload)
    values (it.station, 'cambio', jsonb_build_object(
      'station', it.station, 'table', o.table_id, 'waiter', coalesce(o.waiter_name,''), 'pax', coalesce(o.pax,0),
      'by', coalesce(p_by,''), 'at', (extract(epoch from now())*1000)::bigint, 'items', '[]'::jsonb, 'out', v_out));
  end if;
  return v_new;
end $$;

revoke all on function public.pos_change_item(uuid,text,text) from public;
grant execute on function public.pos_change_item(uuid,text,text) to anon, authenticated;
