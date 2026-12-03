-- El mesero indica cómo paga cada persona (efectivo, QR, tarjeta, mixto) al pedir la cuenta.
-- La caja lo ve ya elegido; solo pone NIT y nombre.
alter table public.pos_orders add column if not exists pay_plan jsonb not null default '{}'::jsonb;
grant update (pay_plan) on public.pos_orders to anon, authenticated;

create or replace function public.pos_tg_bill_print()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_items jsonb; v_sub numeric; v_seats jsonb; v_plan jsonb := coalesce(new.pay_plan,'{}'::jsonb);
begin
  if new.bill_requested and not coalesce(old.bill_requested,false) and new.status = 'open' then
    select coalesce(jsonb_agg(x order by x->>'n'),'[]'::jsonb), coalesce(sum((x->>'t')::numeric),0) into v_items, v_sub
      from (select jsonb_build_object('n', name, 'p', price, 'q', sum(qty), 't', price*sum(qty)) x
              from public.pos_order_items where order_id = new.id and paid_sale is null group by name, price) g;
    if exists (select 1 from public.pos_order_items where order_id = new.id and paid_sale is null and seat is not null) then
      select jsonb_agg(jsonb_build_object('seat', coalesce(seat,0), 'items', its, 'sub', sb, 'svc', round(sb*0.10,2), 'total', sb + round(sb*0.10,2),
               'method', v_plan->>(coalesce(seat,0)::text)) order by coalesce(seat,999))
        into v_seats
        from (select seat, jsonb_agg(jsonb_build_object('n', name, 'p', price, 'q', q, 't', price*q) order by name) its, sum(price*q) sb
                from (select seat, name, price, sum(qty) q from public.pos_order_items where order_id = new.id and paid_sale is null
                      group by seat, name, price) a group by seat) b;
    end if;
    insert into public.pos_print_jobs(target, kind, payload) values ('barra', 'precuenta', jsonb_build_object(
      'table', new.table_id, 'waiter', coalesce(new.waiter_name,''), 'pax', new.pax, 'at', (extract(epoch from now())*1000)::bigint,
      'items', v_items, 'sub', v_sub, 'svc', round(v_sub*0.10,2), 'total', v_sub + round(v_sub*0.10,2), 'seats', v_seats,
      'method', v_plan->>'all'));
  end if;
  return new;
end $$;
