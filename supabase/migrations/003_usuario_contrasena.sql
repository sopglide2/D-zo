-- =====================================================================
--  DŌZO · Ingreso con USUARIO y CONTRASEÑA (reemplaza el PIN)
--  - contraseñas cifradas (bcrypt) en pos_staff.pin_hash
--  - sesiones con llave temporal (vence a las 16 h)
--  - bloqueo de 5 minutos tras 5 intentos fallidos
--  Las funciones de dinero siguen recibiendo el parámetro "p_pin", pero
--  ahora ese valor es la LLAVE DE SESIÓN, no un PIN.
-- =====================================================================

alter table public.pos_staff add column if not exists username text;
alter table public.pos_staff add column if not exists failed int not null default 0;
alter table public.pos_staff add column if not exists locked_until timestamptz;
create unique index if not exists pos_staff_username_uq on public.pos_staff (lower(username));

create table if not exists public.pos_auth_sessions (
  token      uuid primary key default gen_random_uuid(),
  staff_id   uuid not null references public.pos_staff(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '16 hours',
  revoked    boolean not null default false
);
alter table public.pos_auth_sessions enable row level security;
revoke all on public.pos_auth_sessions from anon, authenticated;

-- usuarios y contraseñas iniciales para el personal existente (CAMBIARLAS)
update public.pos_staff set username = 'admin', pin_hash = extensions.crypt('admin1234', extensions.gen_salt('bf'))
 where username is null and role = 'admin' and name = 'Administrador';
update public.pos_staff set username = 'caja', pin_hash = extensions.crypt('caja1234', extensions.gen_salt('bf'))
 where username is null and role = 'caja' and name = 'Caja';
update public.pos_staff set username = lower(name), pin_hash = extensions.crypt('mesero1234', extensions.gen_salt('bf'))
 where username is null and role = 'mesero';
update public.pos_staff set username = 'usuario' || left(id::text, 4) where username is null;
alter table public.pos_staff alter column username set not null;

-- valida la LLAVE DE SESIÓN (y opcionalmente el rol). Devuelve la persona.
create or replace function public.pos_staff_by_pin(p_pin text, p_roles text[] default null)
returns public.pos_staff language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff; v_tok uuid;
begin
  begin v_tok := p_pin::uuid; exception when others then raise exception 'Tu sesión venció. Vuelve a ingresar.' using errcode = 'P0001'; end;
  select st.* into s from public.pos_auth_sessions a join public.pos_staff st on st.id = a.staff_id
   where a.token = v_tok and not a.revoked and a.expires_at > now() and st.active;
  if s.id is null then raise exception 'Tu sesión venció. Vuelve a ingresar.' using errcode = 'P0001'; end if;
  if p_roles is not null and not (s.role = any(p_roles)) then
    raise exception 'No tienes permiso para esta acción' using errcode = 'P0001';
  end if;
  return s;
end $$;

-- ingreso con usuario y contraseña. Si falla devuelve msg (no lanza error,
-- para que el contador de intentos fallidos quede guardado).
drop function if exists public.pos_login(text);
drop function if exists public.pos_login(text,text);
create or replace function public.pos_login(p_user text, p_pass text)
returns table(token uuid, id uuid, name text, role text, username text, msg text)
language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff; v_tok uuid;
begin
  select * into s from public.pos_staff where lower(pos_staff.username) = lower(trim(coalesce(p_user,''))) for update;
  if s.id is null or not s.active then
    perform crypt('x', gen_salt('bf'));  -- mismo tiempo de respuesta
    return query select null::uuid, null::uuid, null::text, null::text, null::text, 'Usuario o contraseña incorrectos'::text; return;
  end if;
  if s.locked_until is not null and s.locked_until > now() then
    return query select null::uuid, null::uuid, null::text, null::text, null::text,
      format('Usuario bloqueado por intentos fallidos. Intenta en %s min.', ceil(extract(epoch from s.locked_until - now())/60)::int); return;
  end if;
  if s.locked_until is not null then s.failed := 0; end if;  -- el bloqueo ya pasó
  if s.pin_hash <> crypt(coalesce(p_pass,''), s.pin_hash) then
    update public.pos_staff set failed = s.failed + 1,
           locked_until = case when s.failed + 1 >= 5 then now() + interval '5 minutes' else null end
     where pos_staff.id = s.id;
    return query select null::uuid, null::uuid, null::text, null::text, null::text,
      case when s.failed + 1 >= 5 then 'Demasiados intentos. Usuario bloqueado por 5 minutos.' else 'Usuario o contraseña incorrectos' end; return;
  end if;
  update public.pos_staff set failed = 0, locked_until = null where pos_staff.id = s.id;
  delete from public.pos_auth_sessions where expires_at < now() - interval '7 days';
  insert into public.pos_auth_sessions(staff_id) values (s.id) returning pos_auth_sessions.token into v_tok;
  return query select v_tok, s.id, s.name, s.role, s.username, null::text;
end $$;

create or replace function public.pos_logout(p_token text)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.pos_auth_sessions set revoked = true where token::text = p_token;
end $$;

-- comprobar sesión al abrir la app
create or replace function public.pos_me(p_token text)
returns table(id uuid, name text, role text, username text)
language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff;
begin
  s := public.pos_staff_by_pin(p_token, null);
  return query select s.id, s.name, s.role, s.username;
end $$;

drop function if exists public.pos_staff_list();
create or replace function public.pos_staff_list()
returns table(id uuid, name text, username text, role text, active boolean)
language sql security definer set search_path = public as $$
  select id, name, username, role, active from public.pos_staff order by role, name;
$$;

-- crear / editar personal (solo admin). p_password null = no cambiar
drop function if exists public.pos_staff_save(text,uuid,text,text,text,boolean);
create or replace function public.pos_staff_save(p_token text, p_id uuid, p_name text, p_username text, p_role text, p_password text, p_active boolean default true)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid; v_user text := lower(trim(coalesce(p_username,'')));
begin
  perform public.pos_staff_by_pin(p_token, array['admin']);
  if coalesce(trim(p_name),'') = '' then raise exception 'Escribe el nombre'; end if;
  if v_user !~ '^[a-z0-9._-]{3,30}$' then raise exception 'El usuario debe tener de 3 a 30 letras o números, sin espacios'; end if;
  if p_role not in ('mesero','caja','admin') then raise exception 'Rol no válido'; end if;
  if exists (select 1 from public.pos_staff where lower(username) = v_user and id is distinct from p_id) then raise exception 'Ese usuario ya existe'; end if;
  if p_password is not null and length(p_password) < 6 then raise exception 'La contraseña debe tener al menos 6 caracteres'; end if;
  if p_id is null then
    if p_password is null then raise exception 'Escribe una contraseña'; end if;
    insert into public.pos_staff(name, username, role, pin_hash, active)
    values (trim(p_name), v_user, p_role, crypt(p_password, gen_salt('bf')), coalesce(p_active,true)) returning id into v_id;
  else
    update public.pos_staff set name = trim(p_name), username = v_user, role = p_role, active = coalesce(p_active,true),
           failed = case when p_password is null then failed else 0 end,
           locked_until = case when p_password is null then locked_until else null end,
           pin_hash = case when p_password is null then pin_hash else crypt(p_password, gen_salt('bf')) end
     where id = p_id returning id into v_id;
    if p_password is not null or not coalesce(p_active,true) then
      update public.pos_auth_sessions set revoked = true where staff_id = p_id;  -- cierra sus sesiones
    end if;
  end if;
  return v_id;
end $$;

-- cada persona puede cambiar su propia contraseña
create or replace function public.pos_change_password(p_token text, p_old text, p_new text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare s public.pos_staff;
begin
  s := public.pos_staff_by_pin(p_token, null);
  if s.pin_hash <> crypt(coalesce(p_old,''), s.pin_hash) then raise exception 'La contraseña actual no es correcta'; end if;
  if length(coalesce(p_new,'')) < 6 then raise exception 'La contraseña nueva debe tener al menos 6 caracteres'; end if;
  update public.pos_staff set pin_hash = crypt(p_new, gen_salt('bf')) where id = s.id;
end $$;

revoke all on function public.pos_staff_by_pin(text, text[]) from public, anon, authenticated;
grant execute on function public.pos_login(text,text), public.pos_logout(text), public.pos_me(text), public.pos_staff_list(),
  public.pos_staff_save(text,uuid,text,text,text,text,boolean), public.pos_change_password(text,text,text) to anon, authenticated;
