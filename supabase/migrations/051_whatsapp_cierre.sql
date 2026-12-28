-- 051: al cerrar caja, el reporte llega por WhatsApp a los dueños (sin que la cajera haga nada).
-- El cierre (pos_close_session) pone closed_at; este disparador llama a la Edge Function "pos-whatsapp".
-- Token de Meta, id del número que envía y números de los dueños van en pos_secrets 'whatsapp'
-- (solo servidor, nunca en el repo ni en el navegador). Sin esa fila no se manda nada.
alter table public.pos_cash_sessions add column if not exists wa_at timestamptz;   -- cuándo se mandó
alter table public.pos_cash_sessions add column if not exists wa_error text;       -- último error, si hubo

create or replace function public.pos_wa_kick()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
begin
  if old.closed_at is null and new.closed_at is not null and new.report is not null
     and exists (select 1 from public.pos_secrets where k = 'whatsapp') then
    perform net.http_post(
      'https://nugnpniptewwouuhatxy.supabase.co/functions/v1/pos-whatsapp',
      body => jsonb_build_object('session', new.id),
      headers => jsonb_build_object('Content-Type','application/json'),
      timeout_milliseconds => 30000);
  end if;
  return new;
exception when others then
  return new;  -- si el envío falla, el cierre sigue igual (la cajera no ve nada)
end $$;
revoke all on function public.pos_wa_kick() from public, anon, authenticated;

drop trigger if exists pos_cash_sessions_wa on public.pos_cash_sessions;
create trigger pos_cash_sessions_wa after update of closed_at on public.pos_cash_sessions
  for each row execute function public.pos_wa_kick();

-- imágenes del ticket del cierre (privadas: WhatsApp las baja con un enlace firmado que vence en 3 días)
insert into storage.buckets (id, name, public) values ('cierres', 'cierres', false) on conflict (id) do nothing;
