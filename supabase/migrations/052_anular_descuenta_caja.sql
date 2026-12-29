-- Facturas → Corregir / anular → "Solo anular" (2026-12-29, pedido del dueño): la venta deja de contar en el
-- cierre de caja. Una venta cuenta salvo que su factura quede ANULADA sin reemplazo. Si el SIAT rechaza la
-- anulación, la factura vuelve a quedar vigente y la venta sigue contando. Si después se toca "Emitir", vuelve a
-- contar. Los cierres ya hechos no cambian (su reporte está guardado). No toca stock.
create or replace function public.pos_close_session(p_pin text, p_denoms jsonb, p_card numeric, p_qr numeric, p_note text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'extensions'
as $function$
declare s public.pos_staff; c public.pos_cash_sessions; r jsonb; v_cash numeric := 0; k text; v_by jsonb; v_cnt jsonb; e numeric; t numeric; q numeric;
        v_net numeric; v_svc numeric; v_disc numeric; v_gross numeric; v_n int; v_in numeric; v_out numeric; te numeric; tt numeric; tq numeric; v_exp numeric;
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
  -- solo plata real: a cada método se le quita su parte de propina
  select coalesce(sum(public.pos_sale_part(x,'efectivo') - public.pos_sale_tip_part(x,'efectivo')),0),
         coalesce(sum(public.pos_sale_part(x,'tarjeta') - public.pos_sale_tip_part(x,'tarjeta')),0),
         coalesce(sum(public.pos_sale_part(x,'qr') - public.pos_sale_tip_part(x,'qr')),0),
         coalesce(sum(sub-disc),0), coalesce(sum(svc),0), coalesce(sum(disc),0), coalesce(sum(total-svc),0), count(*)
    into e, t, q, v_net, v_svc, v_disc, v_gross, v_n from public.pos_sales x
   where session_id = c.id and coalesce(x.invoice->>'estado','') <> 'ANULADA';
  e := round(e,2); t := round(t,2); q := round(q,2);
  select coalesce(sum(public.pos_sale_tip_part(x,'efectivo')),0), coalesce(sum(public.pos_sale_tip_part(x,'tarjeta')),0), coalesce(sum(public.pos_sale_tip_part(x,'qr')),0)
    into te, tt, tq from public.pos_sales x
   where session_id = c.id and coalesce(x.invoice->>'estado','') <> 'ANULADA';
  te := round(te,2); tt := round(tt,2); tq := round(tq,2);
  v_by := jsonb_build_object('efectivo', e, 'tarjeta', t, 'qr', q);
  select jsonb_build_object('efectivo', count(*) filter (where public.pos_sale_part(x,'efectivo') > 0),
                            'tarjeta', count(*) filter (where public.pos_sale_part(x,'tarjeta') > 0),
                            'qr', count(*) filter (where public.pos_sale_part(x,'qr') > 0),
                            'mixto', count(*) filter (where method = 'mixto'))
    into v_cnt from public.pos_sales x
   where session_id = c.id and coalesce(x.invoice->>'estado','') <> 'ANULADA';
  select coalesce(sum(amt) filter (where type='in'),0), coalesce(sum(amt) filter (where type='out'),0) into v_in, v_out from public.pos_cash_moves where session_id = c.id;
  v_exp := c.fondo + e + v_in - v_out;
  r := jsonb_build_object('id', c.id, 'opened', (extract(epoch from c.opened_at)*1000)::bigint, 'closed', (extract(epoch from now())*1000)::bigint,
    'opened_by', c.opened_by, 'closed_by', s.name, 'fondo', c.fondo, 'tickets', v_n, 'net', v_net, 'svc', v_svc, 'disc', v_disc,
    'gross', v_gross, 'by', v_by, 'cnt', v_cnt, 'ins', v_in, 'outs', v_out,
    'moves', coalesce((select jsonb_agg(jsonb_build_object('t',(extract(epoch from created_at)*1000)::bigint,'type',type,'amt',amt,'motivo',motivo) order by created_at) from public.pos_cash_moves where session_id = c.id),'[]'::jsonb),
    'expCash', v_exp, 'cash', v_cash, 'card', coalesce(p_card,0), 'qr', coalesce(p_qr,0),
    'dc', v_cash - te - v_exp, 'dk', coalesce(p_card,0) - tt - t, 'dq', coalesce(p_qr,0) - tq - q, 'tipBy', jsonb_build_object('efectivo', te, 'tarjeta', tt, 'qr', tq),
    'diffTotal', (v_cash - te - v_exp) + (coalesce(p_card,0) - tt - t) + (coalesce(p_qr,0) - tq - q),
    'denoms', coalesce(p_denoms,'{}'::jsonb), 'note', coalesce(trim(p_note),''));
  update public.pos_cash_sessions set closed_at = now(), closed_by = s.name, report = r where id = c.id;
  insert into public.pos_print_jobs(target, kind, payload) values ('caja', 'cierre', r);
  return r;
end $function$;
