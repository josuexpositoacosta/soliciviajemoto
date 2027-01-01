-- El teléfono del cliente, al conductor elegido solo mientras dura el viaje. Uno que nadie cerró acaba a las 12 h de la recogida, como en el resto
-- de la app. Va después de 20270101130000, que cambia las mismas funciones.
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

select pg_temp.cambiar('public.datos_de_viaje(uuid, uuid)', 'when s.cliente_id = otro.id or otro.telefono_visible then otro.telefono end',
  $n$when s.cliente_id = otro.id then case when s.recogida_en > now() - interval '12 hours' then otro.telefono end
              when otro.telefono_visible then otro.telefono end$n$);
select pg_temp.cambiar('public.viaje_contacto(uuid)', $v$when s.estado = 'asignada' then otro.telefono end$v$,
  $n$when s.estado = 'asignada' and s.recogida_en > now() - interval '12 hours' then otro.telefono end$n$);

drop function pg_temp.cambiar(regprocedure, text, text);
