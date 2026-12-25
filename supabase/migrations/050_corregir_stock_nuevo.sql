-- Almacén (2026-12-25): Stock nuevo se suma apenas se escribe; si se corrige hacia abajo, se resta con una
-- entrada negativa (nunca más de lo que entró desde el inicio del día). Aplicada en producción.
create or replace function public.pos_inv_move(p_pin text, p_item text, p_type text, p_qty numeric, p_note text)
returns numeric language plpgsql security definer set search_path to 'public' as $function$
declare s public.pos_staff; v numeric; d numeric; ent numeric;
begin
  s := public.pos_staff_by_pin(p_pin, array['caja','admin']);
  if p_type not in ('entrada','merma','ajuste') then raise exception 'Movimiento no válido'; end if;
  if coalesce(p_qty,0) = 0 then raise exception 'Escribe la cantidad'; end if;
  d := case p_type when 'entrada' then p_qty when 'merma' then -abs(p_qty) else p_qty end;
  if p_type = 'entrada' and d < 0 then
    select entradas into ent from public.pos_inv_day where item_id = p_item;
    if coalesce(ent,0) + d < 0 then raise exception 'No puedes quitar más de lo que entró hoy'; end if;
  end if;
  v := public.pos_inv_apply(p_item, d, p_type, left(coalesce(p_note,''),140), null, s.name);
  if v is null then raise exception 'No se encontró el insumo'; end if;
  return v;
end $function$;
grant execute on function public.pos_inv_move(text,text,text,numeric,text) to anon, authenticated;
