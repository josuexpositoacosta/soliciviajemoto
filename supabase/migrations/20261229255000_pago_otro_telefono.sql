-- Terminar el pago desde otro teléfono (8B16). Quien ya avisó sin número y lo pone en otro teléfono que aún no había visto su pago (por eso no
-- dice de qué deuda) completa ese aviso, en vez de abrir otro. Con la deuda dicha, todo como estaba.
set local lock_timeout = '5s';

-- Se cambia una línea de la que hay, sin copiarla entera. Si no es la esperada, falla y no se aplica nada.
do $$
declare
  f constant regprocedure := 'public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer)';
  cuerpo text := pg_get_functiondef(f);
  viejo constant text := 'or num is not null and p_id is null and y.estado in (';
begin
  if length(cuerpo) - length(replace(cuerpo, viejo, '')) <> length(viejo) then
    raise exception 'En % no está una sola vez: %', f, viejo;
  end if;
  execute replace(cuerpo, viejo, $n$or num is not null and (p_id is null or p_deuda is null and y.numero is null and y.deuda is not distinct from e.id)
         and y.estado in ($n$);
end $$;
