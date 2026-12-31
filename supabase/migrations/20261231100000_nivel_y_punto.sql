-- Dos datos que faltaban: el nivel de un conductor guardado y «Ubicación puesta por el conductor» en el viaje en marcha.
-- Los dos viajan solo cuando los hay, y la app que no los conozca no los mira. No cambia ninguna firma ni tipo de respuesta.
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

-- ---------------------------------------------------------------------------------------------
-- El nivel en «Mis conductores»
-- ---------------------------------------------------------------------------------------------

-- Como en fichas(): sin ficha activa (o en pausa) no sale. mis_conductores() se queda igual: solo la llaman apps que no lo mirarían, y a esas
-- les llegaría la columna vacía en cada fila.
select pg_temp.cambiar('public.mis_conductores_por_partes(timestamptz, uuid, integer)', 'select m.*, g.guardado_en,', 'select m.*, g.guardado_en, g.conductor_id,');
select pg_temp.cambiar('public.mis_conductores_por_partes(timestamptz, uuid, integer)', $v$'disponible', p.disponible)$v$,
  $n$'disponible', p.disponible,
        'nivel', case when p.ficha is not null then privado.insignia_de(p.conductor_id) end)$n$);
comment on function public.mis_conductores_por_partes is
  'Lo de mis_conductores(), de p_cuantos en p_cuantos (20 si no se dice, 50 como mucho), con «nivel», como en fichas(), solo si lo hay. p_antes y p_antes_id: guardado_en e id de la última recibida.';

-- ---------------------------------------------------------------------------------------------
-- El punto puesto a mano, mientras viene
-- ---------------------------------------------------------------------------------------------

-- La marca va siempre con la posición, y solo a quien ya la ve.
select pg_temp.cambiar('public.conductor_en(public.solicitudes)', 'floor(extract(epoch from now() - p.ubicacion_en)))::integer)',
  $n$floor(extract(epoch from now() - p.ubicacion_en)))::integer)
         || case when p.ubicacion_a_mano then '{"mano": true}' else '{}' end::jsonb$n$);
comment on function public.conductor_en is
  'La última posición del conductor de un viaje propio en curso: lat, lon, hace_s (segundos) y «mano», solo si la puso en el mapa. Vacía si no toca verla o es de hace más de 30 min.';

select pg_temp.cambiar('public.avisar_posicion(uuid, uuid, double precision, double precision)', $v$'lon', round(p_lon::numeric, 5)),$v$,
  $n$'lon', round(p_lon::numeric, 5))
      || case when (select p.ubicacion_a_mano from public.solicitudes s join public.perfiles p on p.id = s.conductor_id where s.id = p_solicitud)
           then '{"mano": true}' else '{}' end::jsonb,$n$);

-- El aviso sale de enviar_posicion(): la marca tiene que estar puesta antes. No la quita, porque el punto que recibe es el mismo.
select pg_temp.cambiar('public.enviar_posicion_a_mano(double precision, double precision)',
  $v$  perform public.enviar_posicion(p_lat, p_lon);
  update public.perfiles p set ubicacion_a_mano = true where p.id = yo and not p.ubicacion_a_mano;
$v$,
  $n$  update public.perfiles p
     set ubicacion = extensions.st_setsrid(extensions.st_makepoint(p_lon, p_lat), 4326)::extensions.geography, ubicacion_a_mano = true
   where p.id = yo;
  perform public.enviar_posicion(p_lat, p_lon);
$n$);

drop function pg_temp.cambiar(regprocedure, text, text);
