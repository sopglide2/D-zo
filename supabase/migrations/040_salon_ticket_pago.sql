-- Ticket del salón: también manda las partes del pago mixto (para imprimir "Pagado: Efectivo Bs X + QR Bs Y")
create or replace function public.pos_salon_ticket_job(v public.pos_sales, p_copia boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.pos_print_jobs(target, kind, payload) values ('caja', 'comanda', jsonb_build_object(
    'ticket', v.id, 'station', 'caja', 'table', v.table_id, 'waiter', coalesce(v.waiter_name,''),
    'by', coalesce(v.cashier_name,''), 'at', (extract(epoch from v.created_at)*1000)::bigint,
    'items', (select coalesce(jsonb_agg(jsonb_build_object('n', l->>'n', 'q', (l->>'q')::numeric, 'note', '')), '[]'::jsonb) from jsonb_array_elements(v.lines) l),
    'pagado', v.method, 'split', v.split, 'total', v.total, 'copia', p_copia));
end $$;
revoke all on function public.pos_salon_ticket_job(public.pos_sales, boolean) from public, anon, authenticated;
