-- 042: al corregir una factura ya no se imprime sola. pos-factura deja el papel guardado
-- (printed_by = 'retenida') y la caja elige "Imprimir" o "Listo".
-- pos_print_invoice manda a la impresora de caja la última factura de esa venta
-- (también sirve para volver a imprimir desde Facturas → Ver).
create or replace function public.pos_print_invoice(p_pin text, p_sale bigint)
returns bigint language plpgsql security definer set search_path = public as $$
declare v bigint; j public.pos_print_jobs;
begin
  perform public.pos_staff_by_pin(p_pin, array['caja','admin']);
  select * into j from public.pos_print_jobs
   where kind = 'factura' and payload->>'id' = p_sale::text and payload->'invoice'->>'cuf' is not null
   order by id desc limit 1;
  if j.id is null then raise exception 'No hay factura para imprimir'; end if;
  insert into public.pos_print_jobs(target, kind, payload)
  values ('caja', 'factura', case when j.printed_by = 'retenida' then j.payload else j.payload || jsonb_build_object('copia', true) end)
  returning id into v;
  update public.pos_print_jobs set printed_by = 'retenida-impresa' where id = j.id and printed_by = 'retenida';
  return v;
end $$;
revoke all on function public.pos_print_invoice(text, bigint) from public;
grant execute on function public.pos_print_invoice(text, bigint) to anon, authenticated;
