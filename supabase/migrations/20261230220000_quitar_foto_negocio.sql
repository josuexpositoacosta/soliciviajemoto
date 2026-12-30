-- Quitar la foto de un negocio desde control, con motivo y aviso a su dueño. Hasta ahora desaparecía sin decirle nada.
set local lock_timeout = '5s';

create or replace function pg_temp.cambiar(f regprocedure, viejo text, nuevo text) returns void language plpgsql as $$
declare
  cuerpo text := pg_get_functiondef(f);
begin
  if length(cuerpo) - length(replace(cuerpo, viejo, '')) <> length(viejo) then
    raise exception '% no es la esperada', f;
  end if;
  execute replace(cuerpo, viejo, nuevo);
end;
$$;

insert into privado.campos_funcion
  (funcion, orden, clave, tipo, minimo, maximo, letras_min, letras_max, inicial, titulo, que_cambia, grupo) values
  ('negocios', 23, 'neg_motivos_foto', 'textos', 1, 10, 3, 80,
   '["La foto no es del negocio.", "No se ve bien qué negocio es.", "Esa foto no se puede poner aquí."]',
   'Motivos para quitar una foto', 'A quien ya se le quitó le sigue saliendo el suyo.', 'La revisión');

alter table public.negocios add column foto_motivo text check (char_length(foto_motivo) between 1 and 80);
comment on column public.negocios.foto_motivo is
  'Por qué un administrador le quitó la foto. Lo lee su dueño en «Mi negocio» y se borra solo al poner otra.';

create function privado.olvidar_motivo_foto()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.foto_motivo := null;
  return new;
end;
$$;
create trigger olvidar_motivo_foto before update on public.negocios
  for each row when (new.foto_motivo is not null and (new.foto is not null or new.propuesta ->> 'foto' is not null))
  execute function privado.olvidar_motivo_foto();

-- Con las fotos apagadas no puede poner otra: no se le dice nada.
select pg_temp.cambiar('privado.negocio_del_dueno(public.negocios)', $v$'motivo', n.motivo,$v$,
  $n$'motivo', n.motivo,
    'foto_motivo', case when privado.con_fotos() then n.foto_motivo end,$n$);

-- El motivo va en el aviso, que no pasa de 220 letras, para que lo lea también quien tiene una app anterior.
create function public.control_quitar_foto_negocio(p_id uuid, p_cambiada_en timestamptz, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.negocios := privado.negocio_de_control(p_id);
  el_motivo text := btrim(p_motivo);
  queda jsonb := nullif(n.propuesta - 'foto', '{}');
  -- Solo proponía la foto: no queda nada que revisar.
  era_solo_foto boolean := n.propuesta is not null and queda is null;
begin
  if (char_length(el_motivo) between 1 and 80) is not true then
    raise exception 'Falta el motivo, hasta 80 letras' using errcode = 'invalid_parameter_value', detail = 'motivo';
  end if;
  -- Ya no tiene: se cortó la respuesta y se repite, o la quitó su dueño.
  if n.foto is null and n.propuesta ->> 'foto' is null then
    return public.control_negocio(p_id);
  end if;
  if n.cambiada_en is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: ábrelo otra vez' using errcode = 'PT409', detail = 'cambio';
  end if;
  -- soltar_fotos() borra las imágenes.
  update public.negocios x
     set foto = null, propuesta = queda, enviado_en = case when not era_solo_foto then x.enviado_en end,
         motivo = case when not era_solo_foto then x.motivo end, foto_motivo = case when x.dueno_id is not null then el_motivo end,
         cambiada_en = clock_timestamp()
   where x.id = p_id;
  insert into privado.negocios_cambios (negocio_id, que, motivo, por) values (p_id, 'quitar_foto', el_motivo, auth.jwt() ->> 'email');
  perform privado.avisar_dueno(n, format('Quitamos la foto de «%s»: %s', n.nombre, el_motivo));
  return public.control_negocio(p_id);
end;
$$;
comment on function public.control_quitar_foto_negocio is
  'Solo admin: quita con su motivo la foto de un negocio, la que se ve y la que espera revisión, sin tocar lo demás ni mandarlo a revisar. Avisa al dueño. Devuelve lo de control_negocio(). Sin foto no hace nada: repetirla no cambia nada.';

revoke execute on function privado.olvidar_motivo_foto from public, anon, authenticated;
revoke execute on function public.control_quitar_foto_negocio from public, anon;
grant execute on function public.control_quitar_foto_negocio to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
