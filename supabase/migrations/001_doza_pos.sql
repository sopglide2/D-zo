-- =====================================================================
--  DŌZO · Sistema PayPos — base de datos (Supabase / PostgreSQL)
--  Mesas, pedidos, comandas, impresión, ventas y caja.
--  Las operaciones de dinero (cobrar, caja) se validan con PIN aquí,
--  en la base de datos, no solo en la app.
-- =====================================================================

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

-- ---------- Tablas ----------------------------------------------------

create table if not exists public.pos_staff (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  role       text not null check (role in ('mesero','caja','admin')),
  pin_hash   text not null,
  active     boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.pos_products (
  id       text primary key,
  name     text not null,
  category text not null,
  price    numeric(10,2) not null check (price >= 0),
  station  text not null check (station in ('cocina','barra')),
  active   boolean not null default true,
  sort     int not null default 0
);

create table if not exists public.pos_tables (
  id     text primary key,
  zone   text not null,
  sort   int not null default 0,
  active boolean not null default true
);

create table if not exists public.pos_orders (
  id             uuid primary key default gen_random_uuid(),
  table_id       text not null references public.pos_tables(id),
  waiter_name    text,
  pax            int not null default 2 check (pax between 1 and 50),
  status         text not null default 'open' check (status in ('open','paid','cancelled')),
  bill_requested boolean not null default false,
  opened_at      timestamptz not null default now(),
  closed_at      timestamptz
);
-- una sola cuenta abierta por mesa
create unique index if not exists pos_orders_one_open_per_table on public.pos_orders(table_id) where status = 'open';

create table if not exists public.pos_order_items (
  id         uuid primary key default gen_random_uuid(),
  order_id   uuid not null references public.pos_orders(id) on delete cascade,
  product_id text references public.pos_products(id),
  name       text not null,
  price      numeric(10,2) not null check (price >= 0),
  qty        int not null check (qty > 0),
  note       text not null default '',
  station    text not null check (station in ('cocina','barra')),
  sent_at    timestamptz,
  created_by text,
  created_at timestamptz not null default now()
);
create index if not exists pos_order_items_order on public.pos_order_items(order_id);

-- comandas (lo que ve/recibe cocina y barra)
create table if not exists public.pos_tickets (
  id         bigint generated always as identity primary key,
  order_id   uuid references public.pos_orders(id) on delete set null,
  table_id   text not null,
  station    text not null check (station in ('cocina','barra')),
  items      jsonb not null,
  created_by text,
  created_at timestamptz not null default now(),
  done_at    timestamptz
);

-- cola de impresión que escuchan las laptops (estaciones de impresión)
create table if not exists public.pos_print_jobs (
  id         bigint generated always as identity primary key,
  target     text not null check (target in ('cocina','barra','caja')),
  kind       text not null check (kind in ('comanda','precuenta','factura','cierre','prueba')),
  payload    jsonb not null,
  created_at timestamptz not null default now(),
  printed_at timestamptz,
  printed_by text
);
create index if not exists pos_print_jobs_pending on public.pos_print_jobs(target) where printed_at is null;

create table if not exists public.pos_cash_sessions (
  id        bigint generated always as identity primary key,
  opened_at timestamptz not null default now(),
  opened_by text,
  fondo     numeric(10,2) not null default 0 check (fondo >= 0),
  auto      boolean not null default false,
  closed_at timestamptz,
  closed_by text,
  report    jsonb
);
-- una sola caja abierta a la vez
create unique index if not exists pos_cash_sessions_one_open on public.pos_cash_sessions((true)) where closed_at is null;

create table if not exists public.pos_cash_moves (
  id         bigint generated always as identity primary key,
  session_id bigint not null references public.pos_cash_sessions(id),
  type       text not null check (type in ('in','out')),
  amt        numeric(10,2) not null check (amt > 0),
  motivo     text not null,
  created_by text,
  created_at timestamptz not null default now()
);

create table if not exists public.pos_sales (
  id             bigint generated always as identity primary key, -- N° de nota de venta
  order_id       uuid references public.pos_orders(id),
  table_id       text not null,
  session_id     bigint references public.pos_cash_sessions(id),
  waiter_name    text,
  cashier_name   text,
  method         text not null check (method in ('efectivo','tarjeta','qr')),
  sub            numeric(10,2) not null,
  disc           numeric(10,2) not null default 0,
  svc            numeric(10,2) not null,
  total          numeric(10,2) not null,
  recv           numeric(10,2) not null,
  change         numeric(10,2) not null default 0,
  lines          jsonb not null,
  customer       jsonb not null,
  invoice_status text not null default 'pendiente',
  created_at     timestamptz not null default now()
);
create index if not exists pos_sales_session on public.pos_sales(session_id);

-- ---------- Funciones auxiliares -------------------------------------

-- valida un PIN y (opcional) que el rol esté permitido; devuelve la persona
create or replace function public.pos_staff_by_pin(p_pin text, p_roles text[] default null)
returns public.pos_staff
language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff;
begin
  select * into s from public.pos_staff
   where active and pin_hash = crypt(coalesce(p_pin,''), pin_hash)
   limit 1;
  if s.id is null then raise exception 'PIN incorrecto' using errcode = 'P0001'; end if;
  if p_roles is not null and not (s.role = any(p_roles)) then
    raise exception 'No tienes permiso para esta acción' using errcode = 'P0001';
  end if;
  return s;
end $$;

-- ingreso: devuelve id, nombre y rol (nunca el PIN)
create or replace function public.pos_login(p_pin text)
returns table(id uuid, name text, role text)
language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff;
begin
  s := public.pos_staff_by_pin(p_pin, null);
  return query select s.id, s.name, s.role;
end $$;

create or replace function public.pos_staff_list()
returns table(id uuid, name text, role text, active boolean)
language sql security definer set search_path = public as $$
  select id, name, role, active from public.pos_staff order by role, name;
$$;

-- crear / editar personal (solo admin). p_pin null = no cambiar
create or replace function public.pos_staff_save(p_admin_pin text, p_id uuid, p_name text, p_role text, p_pin text, p_active boolean default true)
returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid;
begin
  perform public.pos_staff_by_pin(p_admin_pin, array['admin']);
  if coalesce(trim(p_name),'') = '' then raise exception 'Escribe el nombre'; end if;
  if p_role not in ('mesero','caja','admin') then raise exception 'Rol no válido'; end if;
  if p_pin is not null then
    if p_pin !~ '^\d{4,6}$' then raise exception 'El PIN debe tener de 4 a 6 números'; end if;
    if exists (select 1 from public.pos_staff where active and pin_hash = crypt(p_pin, pin_hash) and id is distinct from p_id) then
      raise exception 'Ese PIN ya lo usa otra persona';
    end if;
  end if;
  if p_id is null then
    if p_pin is null then raise exception 'Falta el PIN'; end if;
    insert into public.pos_staff(name, role, pin_hash, active)
    values (trim(p_name), p_role, crypt(p_pin, gen_salt('bf')), coalesce(p_active,true)) returning id into v_id;
  else
    update public.pos_staff set name = trim(p_name), role = p_role, active = coalesce(p_active,true),
           pin_hash = case when p_pin is null then pin_hash else crypt(p_pin, gen_salt('bf')) end
     where id = p_id returning id into v_id;
  end if;
  return v_id;
end $$;

-- ---------- Comandas e impresión -------------------------------------

-- envía lo pendiente de una cuenta: crea una comanda por área y marca enviado
create or replace function public.pos_send_order(p_order uuid, p_by text)
returns int
language plpgsql security definer set search_path = public as $$
declare v_table text; v_n int := 0; st text;
begin
  select table_id into v_table from public.pos_orders where id = p_order and status = 'open';
  if v_table is null then raise exception 'La cuenta no está abierta'; end if;
  foreach st in array array['cocina','barra'] loop
    if exists (select 1 from public.pos_order_items where order_id = p_order and station = st and sent_at is null) then
      insert into public.pos_tickets(order_id, table_id, station, items, created_by)
      select p_order, v_table, st,
             jsonb_agg(jsonb_build_object('n', name, 'q', qty, 'note', note) order by created_at), p_by
        from public.pos_order_items where order_id = p_order and station = st and sent_at is null;
      v_n := v_n + 1;
    end if;
  end loop;
  update public.pos_order_items set sent_at = now() where order_id = p_order and sent_at is null;
  return v_n;
end $$;

-- agrega 1 producto a la mesa (abre la cuenta si no existe). Atómico: varios equipos a la vez.
create or replace function public.pos_add_item(p_table text, p_product text, p_by text, p_waiter text default null)
returns uuid
language plpgsql security definer set search_path = public as $$
declare v_order uuid; pr public.pos_products; v_item uuid;
begin
  select * into pr from public.pos_products where id = p_product and active;
  if pr.id is null then raise exception 'Producto no disponible'; end if;
  select id into v_order from public.pos_orders where table_id = p_table and status = 'open';
  if v_order is null then
    begin
      insert into public.pos_orders(table_id, waiter_name) values (p_table, nullif(p_waiter,'')) returning id into v_order;
    exception when unique_violation then
      select id into v_order from public.pos_orders where table_id = p_table and status = 'open';
    end;
  end if;
  update public.pos_order_items set qty = qty + 1
   where id = (select id from public.pos_order_items where order_id = v_order and product_id = p_product and sent_at is null and note = ''
               order by created_at limit 1 for update)
   returning id into v_item;
  if v_item is null then
    insert into public.pos_order_items(order_id, product_id, name, price, qty, station, created_by)
    values (v_order, pr.id, pr.name, pr.price, 1, pr.station, p_by) returning id into v_item;
  end if;
  return v_item;
end $$;

-- suma/resta cantidad de una línea; si queda en 0 se borra; si la cuenta queda vacía se libera la mesa
create or replace function public.pos_change_qty(p_item uuid, p_delta int)
returns int
language plpgsql security definer set search_path = public as $$
declare v_order uuid; v_q int;
begin
  select i.order_id, i.qty + p_delta into v_order, v_q
    from public.pos_order_items i join public.pos_orders o on o.id = i.order_id
   where i.id = p_item and o.status = 'open' for update of i;
  if v_order is null then return null; end if;
  if v_q <= 0 then delete from public.pos_order_items where id = p_item;
  else update public.pos_order_items set qty = v_q where id = p_item; end if;
  if not exists (select 1 from public.pos_order_items where order_id = v_order) then
    update public.pos_orders set status = 'cancelled', closed_at = now(), bill_requested = false where id = v_order;
  end if;
  return greatest(v_q,0);
end $$;

-- TRIGGER: cada comanda nueva genera un trabajo de impresión en su área
create or replace function public.pos_tg_ticket_print()
returns trigger language plpgsql security definer set search_path = public as $$
declare o public.pos_orders;
begin
  select * into o from public.pos_orders where id = new.order_id;
  insert into public.pos_print_jobs(target, kind, payload)
  values (new.station, 'comanda', jsonb_build_object(
    'ticket', new.id, 'station', new.station, 'table', new.table_id,
    'waiter', coalesce(o.waiter_name,''), 'pax', coalesce(o.pax,0), 'by', coalesce(new.created_by,''),
    'at', (extract(epoch from new.created_at)*1000)::bigint, 'items', new.items));
  return new;
end $$;
drop trigger if exists pos_tg_ticket_print on public.pos_tickets;
create trigger pos_tg_ticket_print after insert on public.pos_tickets
  for each row execute function public.pos_tg_ticket_print();

-- TRIGGER: al pedir la cuenta se imprime la PRECUENTA en barra
create or replace function public.pos_tg_bill_print()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_items jsonb; v_sub numeric;
begin
  if new.bill_requested and not coalesce(old.bill_requested,false) and new.status = 'open' then
    select coalesce(jsonb_agg(x order by x->>'n'),'[]'::jsonb), coalesce(sum((x->>'t')::numeric),0)
      into v_items, v_sub
      from (select jsonb_build_object('n', name, 'p', price, 'q', sum(qty), 't', price*sum(qty)) x
              from public.pos_order_items where order_id = new.id group by name, price) g;
    insert into public.pos_print_jobs(target, kind, payload)
    values ('barra', 'precuenta', jsonb_build_object(
      'table', new.table_id, 'waiter', coalesce(new.waiter_name,''), 'pax', new.pax,
      'at', (extract(epoch from now())*1000)::bigint, 'items', v_items,
      'sub', v_sub, 'svc', round(v_sub*0.10,2), 'total', v_sub + round(v_sub*0.10,2)));
  end if;
  return new;
end $$;
drop trigger if exists pos_tg_bill_print on public.pos_orders;
create trigger pos_tg_bill_print after update of bill_requested on public.pos_orders
  for each row execute function public.pos_tg_bill_print();

-- la estación de impresión "toma" un trabajo (evita imprimir dos veces)
create or replace function public.pos_claim_job(p_id bigint, p_device text)
returns public.pos_print_jobs
language plpgsql security definer set search_path = public as $$
declare j public.pos_print_jobs;
begin
  update public.pos_print_jobs set printed_at = now(), printed_by = p_device
   where id = p_id and printed_at is null returning * into j;
  return j;
end $$;

create or replace function public.pos_reprint_job(p_id bigint)
returns bigint
language plpgsql security definer set search_path = public as $$
declare v bigint;
begin
  insert into public.pos_print_jobs(target, kind, payload)
  select target, kind, payload || jsonb_build_object('copia', true) from public.pos_print_jobs where id = p_id
  returning id into v;
  return v;
end $$;

create or replace function public.pos_test_print(p_target text, p_by text)
returns bigint
language plpgsql security definer set search_path = public as $$
declare v bigint;
begin
  insert into public.pos_print_jobs(target, kind, payload)
  values (p_target, 'prueba', jsonb_build_object('by', p_by, 'at', (extract(epoch from now())*1000)::bigint))
  returning id into v;
  return v;
end $$;

-- ---------- Caja ------------------------------------------------------

create or replace function public.pos_open_session_id(p_by text)
returns bigint language plpgsql security definer set search_path = public as $$
declare v bigint;
begin
  select id into v from public.pos_cash_sessions where closed_at is null;
  if v is null then
    insert into public.pos_cash_sessions(opened_by, fondo, auto) values (p_by, 0, true) returning id into v;
  end if;
  return v;
end $$;

create or replace function public.pos_open_session(p_pin text, p_fondo numeric)
returns bigint
language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff; v bigint;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  if exists (select 1 from public.pos_cash_sessions where closed_at is null) then raise exception 'Ya hay una caja abierta'; end if;
  if coalesce(p_fondo,0) < 0 then raise exception 'Fondo no válido'; end if;
  insert into public.pos_cash_sessions(opened_by, fondo) values (s.name, round(coalesce(p_fondo,0),2)) returning id into v;
  return v;
end $$;

create or replace function public.pos_add_move(p_pin text, p_type text, p_amt numeric, p_motivo text)
returns bigint
language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff; v bigint;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  if p_type not in ('in','out') then raise exception 'Tipo no válido'; end if;
  if coalesce(p_amt,0) <= 0 then raise exception 'Monto no válido'; end if;
  if coalesce(trim(p_motivo),'') = '' then raise exception 'Escribe el motivo'; end if;
  insert into public.pos_cash_moves(session_id, type, amt, motivo, created_by)
  values (public.pos_open_session_id(s.name), p_type, round(p_amt,2), trim(p_motivo), s.name) returning id into v;
  return v;
end $$;

create or replace function public.pos_del_move(p_pin text, p_id bigint)
returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.pos_staff_by_pin(p_pin, array['caja','admin']);
  delete from public.pos_cash_moves m using public.pos_cash_sessions c
   where m.id = p_id and c.id = m.session_id and c.closed_at is null;
end $$;

-- COBRAR (solo caja/admin): calcula todo en el servidor
create or replace function public.pos_pay_order(p_pin text, p_order uuid, p_disc numeric, p_method text, p_recv numeric, p_customer jsonb)
returns public.pos_sales
language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff; o public.pos_orders; v_sub numeric; v_disc numeric; v_base numeric; v_svc numeric; v_total numeric;
        v_recv numeric; v_lines jsonb; v_sale public.pos_sales;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  select * into o from public.pos_orders where id = p_order for update;
  if o.id is null or o.status <> 'open' then raise exception 'La cuenta ya fue cobrada o no existe'; end if;
  if p_method not in ('efectivo','tarjeta','qr') then raise exception 'Método no válido'; end if;
  select coalesce(sum(price*qty),0) into v_sub from public.pos_order_items where order_id = p_order;
  if v_sub <= 0 then raise exception 'La cuenta está vacía'; end if;
  v_disc  := least(greatest(round(coalesce(p_disc,0),2),0), v_sub);
  v_base  := v_sub - v_disc;
  v_svc   := round(v_base * 0.10, 2);
  v_total := v_base + v_svc;
  v_recv  := case when p_method = 'efectivo' then coalesce(p_recv, v_total) else v_total end;
  if v_recv < v_total then raise exception 'El monto recibido no cubre el total'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('n', name, 'p', price, 'q', q) order by name),'[]'::jsonb) into v_lines
    from (select name, price, sum(qty) q from public.pos_order_items where order_id = p_order group by name, price) g;
  insert into public.pos_sales(order_id, table_id, session_id, waiter_name, cashier_name, method, sub, disc, svc, total, recv, change, lines, customer)
  values (o.id, o.table_id, public.pos_open_session_id(s.name), o.waiter_name, s.name, p_method, v_sub, v_disc, v_svc, v_total,
          v_recv, v_recv - v_total, v_lines, coalesce(p_customer,'{}'::jsonb))
  returning * into v_sale;
  update public.pos_orders set status = 'paid', closed_at = now() where id = o.id;
  update public.pos_tickets set done_at = now() where order_id = o.id and done_at is null;
  insert into public.pos_print_jobs(target, kind, payload) values ('caja', 'factura', to_jsonb(v_sale)
     || jsonb_build_object('at', (extract(epoch from v_sale.created_at)*1000)::bigint));
  return v_sale;
end $$;

-- CERRAR CAJA con cuadre (solo caja/admin)
create or replace function public.pos_close_session(p_pin text, p_denoms jsonb, p_card numeric, p_qr numeric, p_note text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff; c public.pos_cash_sessions; r jsonb;
        v_cash numeric := 0; k text; v_by jsonb; v_cnt jsonb; e numeric; t numeric; q numeric;
        v_net numeric; v_svc numeric; v_disc numeric; v_gross numeric; v_n int; v_in numeric; v_out numeric; v_exp numeric;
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
  select coalesce(sum(total) filter (where method='efectivo'),0), coalesce(sum(total) filter (where method='tarjeta'),0),
         coalesce(sum(total) filter (where method='qr'),0), coalesce(sum(sub-disc),0), coalesce(sum(svc),0),
         coalesce(sum(disc),0), coalesce(sum(total),0), count(*)
    into e, t, q, v_net, v_svc, v_disc, v_gross, v_n
    from public.pos_sales where session_id = c.id;
  v_by  := jsonb_build_object('efectivo', e, 'tarjeta', t, 'qr', q);
  select jsonb_build_object('efectivo', count(*) filter (where method='efectivo'), 'tarjeta', count(*) filter (where method='tarjeta'), 'qr', count(*) filter (where method='qr'))
    into v_cnt from public.pos_sales where session_id = c.id;
  select coalesce(sum(amt) filter (where type='in'),0), coalesce(sum(amt) filter (where type='out'),0)
    into v_in, v_out from public.pos_cash_moves where session_id = c.id;
  v_exp := c.fondo + e + v_in - v_out;
  r := jsonb_build_object(
    'id', c.id, 'opened', (extract(epoch from c.opened_at)*1000)::bigint, 'closed', (extract(epoch from now())*1000)::bigint,
    'opened_by', c.opened_by, 'closed_by', s.name, 'fondo', c.fondo, 'tickets', v_n, 'net', v_net, 'svc', v_svc, 'disc', v_disc,
    'gross', v_gross, 'by', v_by, 'cnt', v_cnt, 'ins', v_in, 'outs', v_out,
    'moves', coalesce((select jsonb_agg(jsonb_build_object('t',(extract(epoch from created_at)*1000)::bigint,'type',type,'amt',amt,'motivo',motivo) order by created_at) from public.pos_cash_moves where session_id = c.id),'[]'::jsonb),
    'expCash', v_exp, 'cash', v_cash, 'card', coalesce(p_card,0), 'qr', coalesce(p_qr,0),
    'dc', v_cash - v_exp, 'dk', coalesce(p_card,0) - t, 'dq', coalesce(p_qr,0) - q,
    'diffTotal', (v_cash - v_exp) + (coalesce(p_card,0) - t) + (coalesce(p_qr,0) - q),
    'denoms', coalesce(p_denoms,'{}'::jsonb), 'note', coalesce(trim(p_note),''));
  update public.pos_cash_sessions set closed_at = now(), closed_by = s.name, report = r where id = c.id;
  insert into public.pos_print_jobs(target, kind, payload) values ('caja', 'cierre', r);
  return r;
end $$;

-- DEJAR TODO EN CERO (solo admin). No toca menú, mesas ni personal.
create or replace function public.pos_reset_all(p_admin_pin text)
returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.pos_staff_by_pin(p_admin_pin, array['admin']);
  truncate public.pos_print_jobs, public.pos_tickets, public.pos_sales, public.pos_cash_moves, public.pos_order_items, public.pos_orders, public.pos_cash_sessions restart identity cascade;
end $$;

-- ---------- Seguridad (RLS) ------------------------------------------
-- La app usa la clave pública (anon). Leer está permitido; el dinero y la
-- caja solo se modifican con las funciones de arriba (que piden PIN).

alter table public.pos_staff         enable row level security;
alter table public.pos_products      enable row level security;
alter table public.pos_tables enable row level security;
alter table public.pos_orders        enable row level security;
alter table public.pos_order_items   enable row level security;
alter table public.pos_tickets       enable row level security;
alter table public.pos_print_jobs    enable row level security;
alter table public.pos_cash_sessions enable row level security;
alter table public.pos_cash_moves    enable row level security;
alter table public.pos_sales         enable row level security;

drop policy if exists r_products on public.pos_products;           create policy r_products on public.pos_products for select using (true);
drop policy if exists r_tables on public.pos_tables;        create policy r_tables on public.pos_tables for select using (true);
drop policy if exists r_orders on public.pos_orders;               create policy r_orders on public.pos_orders for select using (true);
drop policy if exists i_orders on public.pos_orders;               create policy i_orders on public.pos_orders for insert with check (status = 'open');
drop policy if exists u_orders on public.pos_orders;               create policy u_orders on public.pos_orders for update using (status = 'open') with check (status in ('open','cancelled'));
drop policy if exists r_items on public.pos_order_items;           create policy r_items on public.pos_order_items for select using (true);
drop policy if exists w_items_i on public.pos_order_items;         create policy w_items_i on public.pos_order_items for insert with check (exists (select 1 from public.pos_orders o where o.id = order_id and o.status = 'open'));
drop policy if exists w_items_u on public.pos_order_items;         create policy w_items_u on public.pos_order_items for update using (exists (select 1 from public.pos_orders o where o.id = order_id and o.status = 'open'));
drop policy if exists w_items_d on public.pos_order_items;         create policy w_items_d on public.pos_order_items for delete using (exists (select 1 from public.pos_orders o where o.id = order_id and o.status = 'open'));
drop policy if exists r_tickets on public.pos_tickets;             create policy r_tickets on public.pos_tickets for select using (true);
drop policy if exists u_tickets on public.pos_tickets;             create policy u_tickets on public.pos_tickets for update using (true);
drop policy if exists r_jobs on public.pos_print_jobs;             create policy r_jobs on public.pos_print_jobs for select using (true);
drop policy if exists r_sessions on public.pos_cash_sessions;      create policy r_sessions on public.pos_cash_sessions for select using (true);
drop policy if exists r_moves on public.pos_cash_moves;            create policy r_moves on public.pos_cash_moves for select using (true);
drop policy if exists r_sales on public.pos_sales;                 create policy r_sales on public.pos_sales for select using (true);

-- la app solo puede LEER dinero/caja/impresión; escribir solo vía funciones con PIN
revoke all on public.pos_staff from anon, authenticated;
revoke insert, update, delete, truncate on public.pos_sales, public.pos_cash_sessions, public.pos_cash_moves, public.pos_print_jobs, public.pos_products, public.pos_tables from anon, authenticated;
revoke delete, truncate on public.pos_orders, public.pos_tickets from anon, authenticated;
revoke all on function public.pos_staff_by_pin(text, text[]) from public, anon, authenticated;
revoke all on function public.pos_open_session_id(text) from public, anon, authenticated;
grant execute on function public.pos_add_item(text,text,text,text), public.pos_change_qty(uuid,int), public.pos_login(text), public.pos_staff_list(), public.pos_staff_save(text,uuid,text,text,text,boolean),
  public.pos_send_order(uuid,text), public.pos_claim_job(bigint,text), public.pos_reprint_job(bigint), public.pos_test_print(text,text),
  public.pos_open_session(text,numeric), public.pos_add_move(text,text,numeric,text), public.pos_del_move(text,bigint),
  public.pos_pay_order(text,uuid,numeric,text,numeric,jsonb), public.pos_close_session(text,jsonb,numeric,numeric,text),
  public.pos_reset_all(text) to anon, authenticated;

-- ---------- Tiempo real ----------------------------------------------
do $$ begin
  begin alter publication supabase_realtime add table public.pos_orders;        exception when others then null; end;
  begin alter publication supabase_realtime add table public.pos_order_items;   exception when others then null; end;
  begin alter publication supabase_realtime add table public.pos_tickets;       exception when others then null; end;
  begin alter publication supabase_realtime add table public.pos_print_jobs;    exception when others then null; end;
  begin alter publication supabase_realtime add table public.pos_sales;         exception when others then null; end;
  begin alter publication supabase_realtime add table public.pos_cash_sessions; exception when others then null; end;
  begin alter publication supabase_realtime add table public.pos_cash_moves;    exception when others then null; end;
end $$;

-- ---------- Permisos explícitos para la app (Supabase no los da por defecto) ----------
grant usage on schema public to anon, authenticated;
grant select on public.pos_products, public.pos_tables, public.pos_orders, public.pos_order_items, public.pos_tickets,
  public.pos_print_jobs, public.pos_cash_sessions, public.pos_cash_moves, public.pos_sales to anon, authenticated;
grant insert, update on public.pos_orders to anon, authenticated;
grant insert, update, delete on public.pos_order_items to anon, authenticated;
grant update on public.pos_tickets to anon, authenticated;
revoke all on function public.pos_tg_ticket_print() from public, anon, authenticated;
revoke all on function public.pos_tg_bill_print() from public, anon, authenticated;
