-- 021 · Las precuentas se imprimen en la Epson de caja (no en barra)
create or replace function public.pos_tg_precuenta_target() returns trigger language plpgsql as $$
begin
  if new.kind = 'precuenta' then new.target := 'caja'; end if;
  return new;
end $$;
drop trigger if exists pos_precuenta_target on public.pos_print_jobs;
create trigger pos_precuenta_target before insert on public.pos_print_jobs
for each row execute function public.pos_tg_precuenta_target();
