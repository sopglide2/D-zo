-- 056: "Emitir factura" después de cobrar Sin factura puede sumar lo que el cliente pagó ANTES
-- (Promo Año Nuevo: N personas × Bs 300). Va en customer.extra = [{id,n,p,q}] y pos-factura (v20)
-- lo agrega como línea de la factura. No cambia la venta, la caja ni el cierre.
create or replace function public.pos_invoice_emit(p_pin text, p_sale bigint, p_customer jsonb)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare r public.pos_sales; v_extra jsonb;
begin
  perform public.pos_staff_by_pin(p_pin, array['caja','admin']);
  select * into r from public.pos_sales where id = p_sale for update;
  if not found then raise exception 'Venta no encontrada'; end if;
  if coalesce(r.invoice->>'cuf','') <> '' then raise exception 'Esta venta ya tiene factura'; end if;
  if coalesce(r.customer->>'nofac','') <> 'true' then raise exception 'Esta venta no es Sin factura'; end if;
  if coalesce(p_customer->>'nit','') !~ '^\d{4,15}$' or coalesce(trim(p_customer->>'name'),'') = '' then
    raise exception 'Falta NIT/CI o nombre';
  end if;
  select jsonb_agg(jsonb_build_object('id', coalesce(e->>'id','extra'), 'n', coalesce(e->>'n','Extra'),
                                      'p', (e->>'p')::numeric, 'q', (e->>'q')::int))
    into v_extra
    from jsonb_array_elements(case when jsonb_typeof(p_customer->'extra') = 'array' then p_customer->'extra' else '[]'::jsonb end) e
   where (e->>'p') ~ '^\d+(\.\d+)?$' and (e->>'q') ~ '^\d{1,2}$' and (e->>'p')::numeric > 0 and (e->>'q')::int > 0;
  update public.pos_sales
     set customer = (coalesce(customer,'{}'::jsonb) - 'nofac' - 'extra')
                    || jsonb_strip_nulls(jsonb_build_object(
                         'nit', p_customer->>'nit', 'name', trim(p_customer->>'name'),
                         'comp', coalesce(p_customer->>'comp',''), 'email', coalesce(p_customer->>'email',''),
                         'tipo', coalesce((p_customer->>'tipo')::int, 5),
                         'card', nullif(p_customer->>'card',''),
                         'extra', v_extra)),
         invoice = jsonb_build_object('estado','ENVIANDO')
   where id = p_sale;
  perform public.pos_invoice_kick(p_sale);
end $$;
