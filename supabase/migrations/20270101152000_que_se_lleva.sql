-- En un domicilio de tipo «Otro», qué es: lo ven todos los conductores antes de dar precio (docs/08-tareas.md, N3). La nota sigue siendo solo para
-- el elegido.
--
-- Las apps instaladas no lo mandan y no se les exige. La nueva solo lo pregunta si domicilio_listas() trae «que»: con una base sin esto, no.
set local lock_timeout = '5s';

create or replace function pg_temp.cambiar(f regprocedure, viejo text, nuevo text) returns void language plpgsql as $$
declare
  cuerpo text := pg_get_functiondef(f);
begin
  if length(cuerpo) - length(replace(cuerpo, viejo, '')) <> length(viejo) then
    raise exception '% no es la esperada: %', f, viejo;
  end if;
  execute replace(cuerpo, viejo, nuevo);
end;
$$;

alter table public.domicilios add column que text check (char_length(que) between 1 and 40);
comment on column public.domicilios.que is 'Qué es, si el tipo no lo dice. Lo ven todos los conductores: no admite teléfonos. Se borra con los datos de quien recibe.';

select pg_temp.cambiar('privado.leer_domicilio(uuid, jsonb)', $v$  d.tamano := p_datos ->> 'tamano';$v$, $n$  d.que := nullif(btrim(p_datos ->> 'que'), '');
  if char_length(d.que) > 40 then
    raise exception 'Di qué es en 40 letras como mucho' using errcode = 'check_violation', detail = 'que';
  end if;
  if d.que ~ '([0-9][^0-9]*){6}' then
    raise exception 'Qué es lo ven todos los conductores: no pongas teléfonos' using errcode = 'check_violation', detail = 'que';
  end if;
  d.tamano := p_datos ->> 'tamano';$n$);
select pg_temp.cambiar('privado.datos_domicilio(uuid, boolean)', $v$'tipo', d.tipo,$v$, $n$'tipo', d.tipo, 'que', d.que,$n$);
select pg_temp.cambiar('public.domicilio_listas(text)', $v$'tamanos', ajustes -> 'dom_tamanos',$v$, $n$'tamanos', ajustes -> 'dom_tamanos', 'que', true,$n$);
select pg_temp.cambiar('privado.olvidar_domicilios(integer)', 'set recibe_nombre = null,', 'set que = null, recibe_nombre = null,');
comment on function privado.olvidar_domicilios is
  'Borra nombre y teléfono de quien recibe, qué es, la nota y el código a los «dom_dias_datos» días de cerrarse. Lo demás se va con su solicitud.';

drop function pg_temp.cambiar(regprocedure, text, text);
