-- Venta rápida: el ticket de caja muestra la nota de cada producto (ej. sabores de
-- la promo Alma Nativa: "Alma Nativa 2x50 (Frutilla + Api)"). Las líneas de la
-- venta (pos_sales.lines, que usa la factura) no cambian.
create or replace function public.pos_salon_ticket_job(v public.pos_sales, p_copia boolean default false)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_items jsonb;
begin
  select jsonb_agg(jsonb_build_object('n', case when note <> '' then name || ' (' || note || ')' else name end, 'q', q, 'note', '') order by name, note)
    into v_items
    from (select name, coalesce(note,'') note, sum(qty) q from public.pos_order_items where paid_sale = v.id group by name, coalesce(note,'')) g;
  if v_items is null then
    select coalesce(jsonb_agg(jsonb_build_object('n', l->>'n', 'q', (l->>'q')::numeric, 'note', '')), '[]'::jsonb) into v_items
      from jsonb_array_elements(v.lines) l;
  end if;
  insert into public.pos_print_jobs(target, kind, payload) values ('caja', 'comanda', jsonb_build_object(
    'ticket', v.id, 'station', 'caja', 'table', v.table_id, 'waiter', coalesce(v.waiter_name,''),
    'by', coalesce(v.cashier_name,''), 'at', (extract(epoch from v.created_at)*1000)::bigint,
    'items', v_items, 'pagado', v.method, 'split', v.split, 'total', v.total, 'copia', p_copia));
end $$;
