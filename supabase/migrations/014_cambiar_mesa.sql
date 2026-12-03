-- Cambiar de mesa (el mesero se equivocó) o juntar dos mesas.
-- Si la mesa destino está libre, la cuenta se mueve; si está ocupada, se juntan las cuentas.
-- Avisa a cocina/barra si tenían comandas pendientes de esa mesa.
create or replace function public.pos_move_table(p_from text, p_to text, p_by text)
returns text language plpgsql security definer set search_path = public as $$
declare o public.pos_orders; o2 public.pos_orders; st text; v_mode text;
begin
  if p_from = p_to then raise exception 'Elige otra mesa'; end if;
  if not exists (select 1 from public.pos_tables where id = p_to and active) then raise exception 'Mesa no encontrada'; end if;
  select * into o from public.pos_orders where table_id = p_from and status = 'open' for update;
  if o.id is null then raise exception 'La mesa % no tiene pedido', p_from; end if;
  select * into o2 from public.pos_orders where table_id = p_to and status = 'open' for update;

  if o2.id is null then
    update public.pos_orders set table_id = p_to where id = o.id;
    update public.pos_tickets set table_id = p_to where order_id = o.id;
    v_mode := 'movida';
  else
    update public.pos_order_items set order_id = o2.id where order_id = o.id;
    update public.pos_tickets set order_id = o2.id, table_id = p_to where order_id = o.id;
    update public.pos_orders set pax = least(50, o2.pax + o.pax), bill_requested = o2.bill_requested or o.bill_requested,
      opened_at = least(o2.opened_at, o.opened_at) where id = o2.id;
    update public.pos_orders set status = 'cancelled', closed_at = now() where id = o.id;
    v_mode := 'juntada';
  end if;

  -- aviso impreso donde haya comandas sin entregar de esa mesa
  for st in select distinct station from public.pos_tickets
            where table_id = p_to and done_at is null and order_id = coalesce(o2.id, o.id) loop
    insert into public.pos_print_jobs(target, kind, payload) values (st, 'cambio', jsonb_build_object(
      'station', st, 'table', p_to, 'moveFrom', p_from, 'join', o2.id is not null,
      'waiter', coalesce(o.waiter_name,''), 'by', coalesce(p_by,''),
      'at', (extract(epoch from now())*1000)::bigint, 'items', '[]'::jsonb, 'out', '[]'::jsonb));
  end loop;
  return v_mode;
end $$;
revoke all on function public.pos_move_table(text,text,text) from public;
grant execute on function public.pos_move_table(text,text,text) to anon, authenticated;
