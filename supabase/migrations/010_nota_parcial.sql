-- Nota para una parte de la línea: "2 Pique macho, 1 sin huevo".
-- Si p_n >= cantidad, la nota va a toda la línea; si no, separa p_n unidades en una línea nueva con la nota.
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
  -- ¿ya hay una línea igual con esa nota? se junta ahí
  select id into v_dst from public.pos_order_items
   where order_id = it.order_id and product_id = it.product_id and sent_at is null and coalesce(note,'') = v_note and id <> it.id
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
  insert into public.pos_order_items(order_id, product_id, name, price, qty, station, created_by, note)
  values (it.order_id, it.product_id, it.name, it.price, n, it.station, coalesce(p_by, it.created_by), v_note)
  returning id into v_dst;
  return v_dst;
end $$;
revoke all on function public.pos_item_note(uuid,int,text,text) from public;
grant execute on function public.pos_item_note(uuid,int,text,text) to anon, authenticated;
