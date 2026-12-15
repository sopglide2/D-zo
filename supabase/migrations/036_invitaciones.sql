-- 036: Invitaciones por link
-- El administrador genera un link de un solo uso (vence en 48 h) y la persona invitada
-- crea su propia cuenta (nombre, usuario y contraseña). Sin invitación no se puede crear cuenta.

create table if not exists public.pos_invites (
  id          uuid primary key default gen_random_uuid(),
  code_hash   text not null unique,              -- solo se guarda el hash del código, nunca el código
  role        text not null check (role in ('mesero','caja','admin')),
  created_by  uuid references public.pos_staff(id) on delete set null,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null default now() + interval '48 hours',
  used_at     timestamptz,
  used_by     uuid references public.pos_staff(id) on delete set null
);

-- Nadie lee ni escribe la tabla directo: solo a través de las funciones de abajo.
alter table public.pos_invites enable row level security;
revoke all on public.pos_invites from anon, authenticated;

-- Crear invitación (solo administrador). Devuelve el código en claro una sola vez.
create or replace function public.pos_invite_create(p_token text, p_role text)
returns text
language plpgsql security definer
set search_path to 'public', 'extensions'
as $$
declare s public.pos_staff; v_code text;
begin
  s := public.pos_staff_by_pin(p_token, array['admin']);
  if p_role not in ('mesero','caja','admin') then raise exception 'Rol no válido'; end if;
  v_code := encode(gen_random_bytes(12), 'hex');
  insert into public.pos_invites(code_hash, role, created_by)
  values (encode(digest(v_code, 'sha256'), 'hex'), p_role, s.id);
  return v_code;
end $$;

-- Revisar un link antes de mostrar el formulario.
create or replace function public.pos_invite_check(p_code text)
returns table(ok boolean, role text, msg text)
language plpgsql security definer
set search_path to 'public', 'extensions'
as $$
declare i public.pos_invites;
begin
  select * into i from public.pos_invites
   where code_hash = encode(digest(coalesce(p_code,''), 'sha256'), 'hex');
  if i.id is null then
    return query select false, null::text, 'Este link de invitación no es válido.'::text; return;
  end if;
  if i.used_at is not null then
    return query select false, null::text, 'Este link ya se usó. Pide uno nuevo al administrador.'::text; return;
  end if;
  if i.expires_at < now() then
    return query select false, null::text, 'Este link venció. Pide uno nuevo al administrador.'::text; return;
  end if;
  return query select true, i.role, null::text;
end $$;

-- Crear la cuenta con la invitación y entrar de una vez (devuelve lo mismo que pos_login).
create or replace function public.pos_invite_accept(p_code text, p_name text, p_username text, p_password text)
returns table(token uuid, id uuid, name text, role text, username text, msg text)
language plpgsql security definer
set search_path to 'public', 'extensions'
as $$
declare i public.pos_invites; v_user text := lower(trim(coalesce(p_username,''))); v_id uuid; v_tok uuid;
begin
  select * into i from public.pos_invites
   where code_hash = encode(digest(coalesce(p_code,''), 'sha256'), 'hex')
   for update;
  if i.id is null or i.used_at is not null or i.expires_at < now() then
    raise exception 'Este link ya no sirve. Pide uno nuevo al administrador.';
  end if;
  if coalesce(trim(p_name),'') = '' then raise exception 'Escribe tu nombre'; end if;
  if v_user !~ '^[a-z0-9._-]{3,30}$' then raise exception 'El usuario debe tener de 3 a 30 letras o números, sin espacios'; end if;
  if exists (select 1 from public.pos_staff s where lower(s.username) = v_user) then raise exception 'Ese usuario ya existe, elige otro'; end if;
  if coalesce(length(p_password),0) < 6 then raise exception 'La contraseña debe tener al menos 6 caracteres'; end if;

  insert into public.pos_staff(name, username, role, pin_hash, active)
  values (trim(p_name), v_user, i.role, crypt(p_password, gen_salt('bf')), true)
  returning pos_staff.id into v_id;

  update public.pos_invites set used_at = now(), used_by = v_id where pos_invites.id = i.id;
  insert into public.pos_auth_sessions(staff_id) values (v_id) returning pos_auth_sessions.token into v_tok;
  return query select v_tok, v_id, trim(p_name), i.role, v_user, null::text;
end $$;

grant execute on function public.pos_invite_create(text, text) to anon, authenticated;
grant execute on function public.pos_invite_check(text) to anon, authenticated;
grant execute on function public.pos_invite_accept(text, text, text, text) to anon, authenticated;
