-- =====================================================================
--  020 · Mapa editable por el administrador + 5 sillas de barra (B1–B5)
-- =====================================================================
create table if not exists public.pos_map (
  id int primary key default 1 check (id = 1),
  v jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by text
);
alter table public.pos_map enable row level security;
drop policy if exists pos_map_read on public.pos_map;
create policy pos_map_read on public.pos_map for select using (true);
grant select on public.pos_map to anon, authenticated;

create or replace function public.pos_map_save(p_pin text, p_v jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare s public.pos_staff;
begin
  s := public.pos_staff_by_pin(p_pin, array['admin']);
  if p_v is null or jsonb_typeof(p_v) <> 'object' then raise exception 'Mapa no válido'; end if;
  insert into public.pos_map(id, v, updated_at, updated_by) values (1, p_v, now(), s.name)
  on conflict (id) do update set v = excluded.v, updated_at = now(), updated_by = excluded.updated_by;
end $$;
revoke all on function public.pos_map_save(text, jsonb) from public;
grant execute on function public.pos_map_save(text, jsonb) to anon, authenticated;

-- Sillas de barra B1–B5
insert into public.pos_tables(id, zone, sort, active) values
 ('B1','Barra',20,true),('B2','Barra',21,true),('B3','Barra',22,true),('B4','Barra',23,true),('B5','Barra',24,true)
on conflict (id) do update set zone = 'Barra', sort = excluded.sort, active = true;

do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'pos_map') then
    alter publication supabase_realtime add table public.pos_map;
  end if;
end $$;
