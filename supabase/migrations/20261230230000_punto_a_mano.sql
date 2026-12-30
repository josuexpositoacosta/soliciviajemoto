-- El conductor bajo techo dice dónde está en el mapa. Cómo funciona: docs/03-datos.md, «El punto puesto a mano».
--
-- enviar_posicion() sigue siendo la del GPS, con la misma firma y sin respuesta: las apps instaladas no notan nada.
set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------------------------
-- Los ajustes
-- ---------------------------------------------------------------------------------------------

-- Una «función» sin interruptor, como «cercania»: control la dibuja sola.
insert into public.funciones (clave, orden, nombre, que_hace, con_interruptor, encendida, desde_version, grupos) values
  ('ubicacion', 11, 'Ubicación', 'El punto que un conductor pone a mano si el GPS no llega, y cuándo se le pregunta si sigue ahí.', false, true, '0.3.0',
   array['Punto a mano', '¿Sigues aquí?', 'Aviso para mejorarla']);
-- Desde los 30 min sin posición no se le ve: la pregunta tiene que llegar antes.
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, al_telefono, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('ubicacion', 1, 'ubi_km', 'numero', 1, 50, '3', false, 'Punto a mano', 'km', null, 'A qué distancia de su última posición se puede poner',
   'Desde el siguiente punto que ponga alguien.'),
  ('ubicacion', 2, 'ubi_km_min', 'numero', 1, 5, '1', false, 'Punto a mano', 'km', null, 'Cuánto más por cada minuto que haya pasado',
   'Desde el siguiente punto que ponga alguien.'),
  ('ubicacion', 3, 'ubi_horas', 'numero', 1, 12, '3', true, '¿Sigues aquí?', 'horas', 'hora', 'Cada cuánto se pregunta con el punto a mano',
   'En cada teléfono, la próxima vez que abra la app.'),
  ('ubicacion', 4, 'ubi_sin_gps', 'numero', 10, 25, '20', true, '¿Sigues aquí?', 'minutos', 'minuto', 'Cuánto se espera al GPS antes de preguntar',
   'En cada teléfono, la próxima vez que abra la app.'),
  ('ubicacion', 5, 'ubi_espera', 'numero', 5, 30, '10', true, '¿Sigues aquí?', 'minutos', 'minuto', 'Cuánto se espera la respuesta',
   'Sin respuesta deja de estar disponible. En cada teléfono, la próxima vez que abra la app.'),
  ('ubicacion', 6, 'ubi_aviso', 'numero', 1, 90, '7', true, 'Aviso para mejorarla', 'días', 'día', 'Cuánto tarda en volver a salir si lo cierran',
   'En cada teléfono, la próxima vez que abra la app.');

-- ---------------------------------------------------------------------------------------------
-- Guardarlo
-- ---------------------------------------------------------------------------------------------

alter table public.perfiles add column ubicacion_a_mano boolean not null default false;
comment on column public.perfiles.ubicacion_a_mano is
  'La posición la puso el conductor en el mapa y el GPS aún no la confirma. Solo la cambian enviar_posicion_a_mano() y enviar_posicion().';

create function public.enviar_posicion_a_mano(p_lat double precision, p_lon double precision)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  mio public.perfiles;
  v jsonb;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  -- «is not true» rechaza también los vacíos.
  if (p_lat between -90 and 90 and p_lon between -180 and 180) is not true then
    raise exception 'Posición fuera de rango' using errcode = 'check_violation';
  end if;
  select * into mio from public.perfiles p where p.id = yo for update;
  if (mio.rol = 'conductor') is not true then
    raise exception 'Solo los conductores ponen su punto a mano' using errcode = 'check_violation';
  end if;
  v := privado.valores_funcion('ubicacion');
  -- Sin posición anterior, o sin saber de cuándo es, no hay con qué comparar.
  if mio.ubicacion_en is not null and extensions.st_distance(mio.ubicacion, extensions.st_setsrid(extensions.st_makepoint(p_lon, p_lat), 4326)::extensions.geography)
     > 1000 * ((v ->> 'ubi_km')::integer + (v ->> 'ubi_km_min')::integer * greatest(0, extract(epoch from now() - mio.ubicacion_en)) / 60) then
    raise exception 'Ese punto está muy lejos de donde estabas. Acércalo, o sal a la calle y te encuentra el GPS.'
      using errcode = 'check_violation', detail = 'lejos';
  end if;
  perform public.enviar_posicion(p_lat, p_lon);
  update public.perfiles p set ubicacion_a_mano = true where p.id = yo and not p.ubicacion_a_mano;
end;
$$;
comment on function public.enviar_posicion_a_mano is
  'Como enviar_posicion(), con el punto que el conductor puso en el mapa: queda marcado hasta que llegue uno del GPS. 23514 con detail «lejos» si está demasiado lejos de su última posición.';
revoke execute on function public.enviar_posicion_a_mano from public, anon;
grant execute on function public.enviar_posicion_a_mano to authenticated;

-- Todo en un bloque: «db push» no abre una transacción para el archivo, y ofertas_recibidas() no puede faltar entre borrarla y crearla.
do $$
declare
  cuerpo text;
  -- El mismo punto repetido es su «sigo aquí»: no lo confirma nadie. Otro distinto es del GPS.
  viejo constant text := E'         ubicacion_en = now()\n';
  nuevo constant text := $n$         ubicacion_en = now(),
         ubicacion_a_mano = ubicacion_a_mano and (extensions.st_distance(
           ubicacion, extensions.st_setsrid(extensions.st_makepoint(p_lon, p_lat), 4326)::extensions.geography) > 0) is not true
$n$;
  columnas constant text := 'nivel text)';
  valores constant text := 'privado.insignia_de(p.id)';
begin
  set local lock_timeout = '5s';
  cuerpo := pg_get_functiondef('public.enviar_posicion(double precision, double precision)'::regprocedure);
  if length(cuerpo) - length(replace(cuerpo, viejo, '')) <> length(viejo) then
    raise exception 'enviar_posicion no es la esperada';
  end if;
  execute replace(cuerpo, viejo, nuevo);

  -- Vacía en quien está donde dice el GPS. La app que no la conozca no la mira.
  cuerpo := pg_get_functiondef('public.ofertas_recibidas(uuid)'::regprocedure);
  if length(cuerpo) - length(replace(replace(cuerpo, columnas, ''), valores, '')) <> length(columnas) + length(valores) then
    raise exception 'ofertas_recibidas no es la esperada';
  end if;
  drop function public.ofertas_recibidas(uuid);
  execute replace(replace(cuerpo, columnas, 'nivel text, a_mano boolean)'), valores, valores || ', nullif(p.ubicacion_a_mano, false)');
  revoke execute on function public.ofertas_recibidas from public, anon;
  grant execute on function public.ofertas_recibidas to authenticated;
end $$;
comment on function public.enviar_posicion(double precision, double precision) is
  'Guarda la última posición propia con la hora del servidor y, yendo a recoger, se la manda al cliente de ese viaje. Un punto distinto del que puso a mano le quita la marca. No devuelve nada.';
comment on function public.ofertas_recibidas is
  'Ofertas vigentes de una solicitud propia, primero las que tienen precio y luego por cercanía, sin teléfono ni chapa. «nivel», como en fichas(): no cambia el orden. «a_mano», si el conductor puso su punto. Máximo 30.';

-- ---------------------------------------------------------------------------------------------
-- Decírselo al cliente
-- ---------------------------------------------------------------------------------------------

-- La de 20261229320000 con «mano», que, como «dom», solo viaja cuando es que sí.
create or replace function public.transportes_en_mapa(
  p_ubicacion extensions.geography,
  p_ciudad    text,
  p_tipo      public.tipo_transporte default null,
  p_radio     integer default null
)
returns json
language sql
stable
security definer
set search_path = ''
as $$
  -- Entre fila y fila, lo mismo que ponía la API.
  select coalesce('[' || string_agg(
    left(x.fila, -1) || case when x.dom then ',"dom":true' else '' end || case when x.mano then ',"mano":true' else '' end || '}', E', \n ') || ']', '[]')::json
  from (
    select row_to_json((select r from (select t.lat, t.lon, t.distancia_m, t.tipo, t.hace_min, t.ficha) r))::text as fila,
           -- La misma regla que al repartirlos; lo demás (libre, con licencia, cerca) ya lo cumple quien sale aquí.
           (select privado.funcion_vale((select auth.uid()), 'domicilio')) and privado.lleva_domicilios(t.conductor) as dom,
           (select p.ubicacion_a_mano from public.perfiles p where p.id = t.conductor) as mano
    from privado.transportes(p_ubicacion, p_ciudad, p_tipo, p_radio) t) x;
$$;
comment on function public.transportes_en_mapa is
  'Transportes libres cerca: lat, lon, distancia_m, tipo, hace_min y ficha, que solo la llevan los que la activaron. Todo sale de la posición redondeada a ~100 m. «dom», solo en quien puede recibir un domicilio y si está encendido; «mano», solo en quien puso su punto en el mapa.';
