-- Facturación SIAT a través de factura.bo
-- pos_secrets: solo lo lee el servidor (service_role). La API Key nunca llega al navegador.
create table if not exists public.pos_secrets (k text primary key, v text not null, updated_at timestamptz not null default now());
alter table public.pos_secrets enable row level security;
revoke all on public.pos_secrets from anon, authenticated;

-- configuración visible (sin secretos)
create table if not exists public.pos_config (k text primary key, v jsonb not null, updated_at timestamptz not null default now());
alter table public.pos_config enable row level security;
revoke all on public.pos_config from anon, authenticated;
grant select on public.pos_config to anon, authenticated;
drop policy if exists pos_config_read on public.pos_config;
create policy pos_config_read on public.pos_config for select using (true);

insert into public.pos_config(k, v) values ('factura', jsonb_build_object(
  'on', true,
  'env', 'sandbox',
  'api', 'https://apisandbox.factura.bo',
  'actividad', '4641300',          -- sandbox (empresa demo). Producción: actividad de DŌZO
  'codigo_sin', 1000871,           -- sandbox. Producción: código SIN de comidas/bebidas
  'unidad', 57,                    -- UNIDAD (BIENES)
  'unidad_servicio', 58,           -- UNIDAD (SERVICIOS), para el 10% de servicio
  'mp', jsonb_build_object('efectivo',1,'tarjeta',2,'qr',32,'efectivo+tarjeta',10,'efectivo+qr',37,'tarjeta+qr',42,'efectivo+tarjeta+qr',88),
  'emisor', jsonb_build_object('razon','DŌZO','nit','','direccion','','telefono','','ciudad','','sucursal',0,'punto_venta',0),
  'qr_base', 'https://pilotosiat.impuestos.gob.bo/consulta/QR'
)) on conflict (k) do nothing;

alter table public.pos_sales add column if not exists invoice jsonb;

-- Llama a la Edge Function pos-factura (asíncrono, desde el servidor)
create or replace function public.pos_invoice_kick(p_sale bigint)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform net.http_post(
    'https://nugnpniptewwouuhatxy.supabase.co/functions/v1/pos-factura',
    body => jsonb_build_object('sale', p_sale),
    headers => jsonb_build_object('Content-Type','application/json'),
    timeout_milliseconds => 30000);
end $$;
revoke all on function public.pos_invoice_kick(bigint) from public, anon, authenticated;

-- Reintento desde Caja (solo caja/admin)
create or replace function public.pos_invoice_retry(p_pin text, p_sale bigint)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  if not exists (select 1 from public.pos_sales where id = p_sale and coalesce(invoice->>'cuf','') = '') then
    raise exception 'Esta venta ya tiene factura';
  end if;
  update public.pos_sales set invoice = coalesce(invoice,'{}'::jsonb) || jsonb_build_object('estado','ENVIANDO') where id = p_sale;
  perform public.pos_invoice_kick(p_sale);
end $$;
grant execute on function public.pos_invoice_retry(text,bigint) to anon, authenticated;

-- Al cobrar: si la facturación está activa, la nota se imprime cuando llega la factura (la Edge Function la encola)
create or replace function public.pos_tg_sale_invoice()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce((select (v->>'on')::boolean from public.pos_config where k = 'factura'), false) then
    new.invoice := jsonb_build_object('estado','ENVIANDO');
  end if;
  return new;
end $$;
drop trigger if exists pos_sale_invoice_b on public.pos_sales;
create trigger pos_sale_invoice_b before insert on public.pos_sales for each row execute function public.pos_tg_sale_invoice();

create or replace function public.pos_tg_sale_invoice_after()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.invoice is not null then perform public.pos_invoice_kick(new.id); end if;
  return new;
end $$;
drop trigger if exists pos_sale_invoice_a on public.pos_sales;
create trigger pos_sale_invoice_a after insert on public.pos_sales for each row execute function public.pos_tg_sale_invoice_after();

-- No imprimir la nota de inmediato si se va a facturar (evita doble papel)
create or replace function public.pos_tg_skip_factura_job()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.kind = 'factura' and new.payload ? 'invoice' and (new.payload->'invoice'->>'estado') = 'ENVIANDO' then
    return null;
  end if;
  return new;
end $$;
drop trigger if exists pos_skip_factura_job on public.pos_print_jobs;
create trigger pos_skip_factura_job before insert on public.pos_print_jobs for each row execute function public.pos_tg_skip_factura_job();
