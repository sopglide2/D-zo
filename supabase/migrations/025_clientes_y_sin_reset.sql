-- 1) Clientes registrados: al cobrar con NIT/CI se guarda el nombre; la próxima vez se completa solo.
create table if not exists public.pos_customers (
  nit text primary key,
  name text not null,
  comp text not null default '',
  tipo int not null default 1,
  email text not null default '',
  uses int not null default 1,
  updated_at timestamptz not null default now()
);
alter table public.pos_customers enable row level security;  -- solo se usa por las funciones de abajo

create or replace function public.pos_tg_customer_save()
 returns trigger language plpgsql security definer set search_path to 'public'
as $$
declare c jsonb := coalesce(new.customer,'{}'::jsonb); v_nit text := btrim(coalesce(c->>'nit','')); v_name text := btrim(coalesce(c->>'name',''));
begin
  if v_nit ~ '^\d{4,15}$' and v_nit not in ('0','99002','99001','99003') and v_name <> '' and upper(v_name) not in ('S/N','SIN NOMBRE','CONTROL TRIBUTARIO') then
    insert into public.pos_customers(nit, name, comp, tipo, email)
    values (v_nit, v_name, coalesce(c->>'comp',''), coalesce(nullif(c->>'tipo','')::int,1), coalesce(c->>'email',''))
    on conflict (nit) do update set name = excluded.name, comp = excluded.comp, tipo = excluded.tipo,
      email = case when excluded.email <> '' then excluded.email else pos_customers.email end,
      uses = pos_customers.uses + 1, updated_at = now();
  end if;
  return new;
end $$;

drop trigger if exists tg_customer_save on public.pos_sales;
create trigger tg_customer_save after insert or update of customer on public.pos_sales
  for each row execute function public.pos_tg_customer_save();

-- clientes de las ventas que ya existen (el más reciente manda)
insert into public.pos_customers(nit, name, comp, tipo, email, uses, updated_at)
select distinct on (btrim(customer->>'nit')) btrim(customer->>'nit'), btrim(customer->>'name'), coalesce(customer->>'comp',''),
       coalesce(nullif(customer->>'tipo','')::int,1), coalesce(customer->>'email',''),
       count(*) over (partition by btrim(customer->>'nit')), created_at
  from public.pos_sales
 where btrim(coalesce(customer->>'nit','')) ~ '^\d{4,15}$' and btrim(customer->>'nit') not in ('0','99002','99001','99003')
   and btrim(coalesce(customer->>'name','')) <> '' and upper(btrim(customer->>'name')) not in ('S/N','SIN NOMBRE','CONTROL TRIBUTARIO')
 order by btrim(customer->>'nit'), created_at desc
on conflict (nit) do nothing;

create or replace function public.pos_customer_find(p_nit text)
 returns jsonb language sql stable security definer set search_path to 'public'
as $$
  select jsonb_build_object('nit', nit, 'name', name, 'comp', comp, 'tipo', tipo, 'email', email)
    from public.pos_customers where nit = btrim(coalesce(p_nit,'')) limit 1
$$;
grant execute on function public.pos_customer_find(text) to anon, authenticated;

-- 2) "Dejar todo en cero" queda deshabilitado: ya no se pueden borrar ventas, cierres ni mesas.
create or replace function public.pos_reset_all(p_admin_pin text)
 returns void language plpgsql security definer set search_path to 'public'
as $$
begin
  raise exception 'Esta opción está deshabilitada: no se pueden borrar ventas ni cierres.';
end $$;
