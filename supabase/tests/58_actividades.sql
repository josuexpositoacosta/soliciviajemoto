-- Pruebas de las actividades (8G1): apagada no se ve, lo que ve el conductor, proponer y su tope, control, repetir cada semana con el cambio de
-- hora, y la limpieza. Nombres, teléfonos y sitios inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

-- d1 y d2 conducen · c1 es cliente · ad administra
create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-000000580' || lpad(quien, 3, '0'))::uuid $$;
create function pg_temp.act(n integer) returns uuid language sql as $$ select ('00000000-0000-0000-0000-000000581' || lpad(n::text, 3, '0'))::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', quien || '@prueba.test')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}'::jsonb end)::text, true);
$$;
create function pg_temp.falla(orden text, codigo text, detalle text default null) returns void language plpgsql as $$
declare hubo text; el_detalle text; dijo text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, el_detalle = pg_exception_detail, dijo = message_text;
  end;
  assert hubo is not distinct from codigo and (detalle is null or detalle = el_detalle),
    format('esperaba %s %s y hubo %s %s (%s) en: %s', codigo, detalle, hubo, el_detalle, dijo, orden);
end $$;
create function pg_temp.base(orden text) returns void language plpgsql security definer as $$ begin execute orden; end $$;
create function pg_temp.hoy() returns date language sql as $$ select (now() at time zone 'America/Havana')::date $$;
create function pg_temp.fila(n integer) returns public.actividades language sql security definer as $$ select x from public.actividades x where x.id = pg_temp.act(n) $$;
create function pg_temp.ajusta(cambios jsonb) returns void language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  perform public.control_cambiar_funcion('actividades',
    (select (x ->> 'cambiada_en')::timestamptz from jsonb_array_elements(public.control_funciones() -> 'funciones') x where x ->> 'clave' = 'actividades'), cambios);
end $$;
create function pg_temp.datos(el_nombre text, en_dias integer, de text default '21:00', a text default '01:00', mas jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('nombre', el_nombre, 'tipo', 'Música', 'sitio', 'Parque Inventado', 'lat', 22.4061234, 'lon', -79.9641234,
    'dia', pg_temp.hoy() + en_dias, 'de', de, 'a', a) || mas;
$$;
-- Lo que hace control, con la marca de ahora.
create function pg_temp.pone(n integer, dato jsonb) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  return public.control_guardar_actividad(pg_temp.act(n), (pg_temp.fila(n)).cambiada_en, dato);
end $$;
create function pg_temp.decide(n integer, que text, motivo text default null, el_dia date default null) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  return public.control_decidir_actividad(pg_temp.act(n), (pg_temp.fila(n)).cambiada_en, que, motivo, el_dia);
end $$;
create function pg_temp.lista(quien text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.actividades(22.41, -79.96);
end $$;
create function pg_temp.nombres(r jsonb) returns text language sql as $$ select string_agg(f ->> 'nombre', ',' order by n) from jsonb_array_elements(r -> 'filas') with ordinality x(f, n) $$;
create function pg_temp.novedades(quien text) returns text language sql security definer as $$
  select string_agg(n.texto, ' | ' order by n.id) from privado.novedades n where n.usuario_id = pg_temp.id(quien) and n.app = 'viajes' and n.tipo = 'actividades';
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

insert into auth.users (id, email) select pg_temp.id(s), 'actividad-' || s || '@prueba.test' from unnest(array['d1', 'd2', 'c1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Persona ' || s, case when s like 'd_' then 'conductor' else 'cliente' end::public.rol_usuario, 'Fiestalandia', '+53 5 958 00' || lpad(n::text, 2, '0'), s like 'd_'
from unnest(array['d1', 'd2', 'c1', 'ad']) with ordinality t(s, n);
insert into public.dispositivos (usuario_id, instalacion_id, modelo, version_app)
select pg_temp.id(s), 'actividad-tel-' || s, 'Redmi', '0.4.0' from unnest(array['d1', 'd2', 'c1']) s;
do $$ begin
  assert (select f.desde_version is null and not f.encendida from public.funciones f where f.clave = 'actividades'), 'nace apagada y aún no se puede encender';
end $$;
delete from public.actividades;
update public.funciones set encendida = false, valores = '{}', desde_version = '0.4.0' where clave = 'actividades';
update public.funciones set valores = '{}' where clave = 'limpieza';
delete from public.funciones_cambios where funcion in ('actividades', 'limpieza');
set local role authenticated;

-- 1. Apagada no contesta nada de la app; nadie lee la tabla y solo un administrador usa lo de control.
do $$
declare
  orden text;
  de_la_app constant text[] := array['actividades(22.4, -79.9)', format('proponer_actividad(%L, ''{}'')', pg_temp.act(1)), format('dejar_propuesta(%L)', pg_temp.act(1))];
  de_control constant text[] := array['control_actividades()', format('control_guardar_actividad(%L, null, ''{}'')', pg_temp.act(1)),
    format('control_decidir_actividad(%L, now(), ''publicar'')', pg_temp.act(1))];
  antes jsonb;
begin
  perform pg_temp.soy('d1');
  foreach orden in array de_la_app loop perform pg_temp.falla('select public.' || orden, 'PT410', 'actividades'); end loop;
  foreach orden in array de_control loop perform pg_temp.falla('select public.' || orden, '42501'); end loop;
  perform pg_temp.falla('select * from public.actividades', '42501');
  perform pg_temp.falla(format('delete from public.actividades where id = %L', pg_temp.act(1)), '42501');
  perform pg_temp.falla('select * from privado.actividades_entre(current_date, current_date)', '42501');
  set local role anon;
  foreach orden in array de_la_app || de_control loop perform pg_temp.falla('select public.' || orden, '42501'); end loop;
  set local role authenticated;

  -- Apagada, control la prepara igual, y al abrir la app no cambia ni una letra; tampoco el resumen de control.
  -- La primera vez registra el teléfono; se compara desde la segunda.
  perform public.abrir_app('actividad-tel-d1', 'Redmi', '0.4.0', '0', 0);
  antes := public.abrir_app('actividad-tel-d1', 'Redmi', '0.4.0', '0', 0);
  perform pg_temp.pone(1, pg_temp.datos('Preparada', 1));
  perform pg_temp.soy('d1');
  assert public.abrir_app('actividad-tel-d1', 'Redmi', '0.4.0', '0', 0)::text = antes::text and not coalesce(antes -> 'funciones', '{}') ? 'actividades', antes::text;
  perform pg_temp.soy('ad');
  assert not public.control_resumen() ? 'actividades';

  perform pg_temp.ajusta('{"encendida": true}');
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select public.actividades(22.4, -79.9)', '23514', 'rol');
  perform pg_temp.falla(format('select public.proponer_actividad(%L, ''{}'')', pg_temp.act(2)), '23514', 'rol');
  -- Una app que no la entiende, tampoco.
  perform pg_temp.base($q$update public.dispositivos set version_app = '0.3.0' where instalacion_id = 'actividad-tel-d2'$q$);
  perform pg_temp.soy('d2');
  perform pg_temp.falla('select public.actividades(22.4, -79.9)', 'PT410', 'actividades');
  perform pg_temp.base($q$update public.dispositivos set version_app = '0.4.0' where instalacion_id = 'actividad-tel-d2'$q$);
end $$;

-- 2. Lo que ve el conductor: las horas de Cuba, solo las de cerca y de la semana, y nada si no cambió.
do $$
declare r jsonb; f jsonb;
begin
  r := pg_temp.lista('d1');
  f := r #> '{filas,0}';
  assert (f ->> 'empieza')::timestamptz = (pg_temp.hoy() + 1 + time '21:00') at time zone 'America/Havana'
     and (f ->> 'acaba')::timestamptz = (pg_temp.hoy() + 2 + time '01:00') at time zone 'America/Havana', f::text;
  assert f @> '{"nombre": "Preparada", "tipo": "Música", "icono": "musica", "sitio": "Parque Inventado", "lat": 22.40612, "lon": -79.96412}'
     and (select count(*) from jsonb_object_keys(f)) = 9, f::text;
  assert r -> 'aviso_min' = '60' and r -> 'quedan' = '3' and jsonb_path_query_array(r, '$.tipos[*].nombre') = '["Música", "Feria", "Deporte", "Fiesta", "Otro"]'
     and r #> '{tipos,0}' = '{"nombre": "Música", "icono": "musica"}' and not r ? 'mias' and not r ? 'tras', r::text;
  assert public.actividades(22.42, -79.95, r ->> 'v') is null, 'moverse un poco no la cambia';
  assert public.actividades(20.0, -75.8) -> 'filas' = '[]', 'lejos no sale';

  perform pg_temp.pone(2, pg_temp.datos('En curso', 0, '00:00', '23:59'));
  perform pg_temp.pone(3, pg_temp.datos('La que viene', 7));
  perform pg_temp.pone(4, pg_temp.datos('De madrugada', -1, '23:59', '23:58'));
  perform pg_temp.soy('d1');
  assert public.actividades(22.41, -79.96, r ->> 'v') is not null, 'cambió';
  assert pg_temp.nombres(pg_temp.lista('d1')) = 'De madrugada,En curso,Preparada', pg_temp.lista('d1')::text;

  -- Cambiar un ajuste se nota al volver a pedir.
  r := pg_temp.lista('d1');
  perform pg_temp.ajusta('{"act_aviso_min": 90}');
  perform pg_temp.soy('d1');
  assert public.actividades(22.41, -79.96, r ->> 'v') -> 'aviso_min' = '90';

  -- Sin decir dónde está, su última posición; y si no la hay, se pide.
  perform pg_temp.falla('select public.actividades()', '23514', 'sitio');
  perform pg_temp.falla('select public.actividades(22.4)', '23514', 'sitio');
  perform pg_temp.falla('select public.actividades(200, 0)', '23514', 'sitio');
  perform pg_temp.falla('select public.actividades(22.4, -79.9, null, ''{"en": "ayer"}'')', '22023');
  perform pg_temp.base(format('update public.perfiles set ubicacion = %L, ubicacion_en = now() where id = %L', 'SRID=4326;POINT(-79.96 22.41)', pg_temp.id('d1')));
  assert pg_temp.nombres(public.actividades()) = 'De madrugada,En curso,Preparada';
end $$;

-- 3. Proponer: nadie más la ve, repetir no gasta otra, y tres al día.
do $$
declare r jsonb; marca timestamptz; dato jsonb := pg_temp.datos('Fiesta de la cuadra', 2, '20:00', '00:00', '{"tipo": "Fiesta", "detalle": "Con\nmúsica"}');
begin
  perform pg_temp.soy('d1');
  r := public.proponer_actividad(pg_temp.act(10), dato);
  assert r @> '{"estado": "por_revisar", "nombre": "Fiesta de la cuadra", "icono": "fiesta", "detalle": "Con música", "de": "20:00", "a": "00:00"}' and not r ? 'repite', r::text;
  marca := (pg_temp.fila(10)).cambiada_en;
  assert public.proponer_actividad(pg_temp.act(10), dato) = r and (pg_temp.fila(10)).cambiada_en = marca, 'repetir no cambia nada';
  assert pg_temp.lista('d1') -> 'quedan' = '2' and pg_temp.lista('d1') -> 'mias' = jsonb_build_array(r), pg_temp.lista('d1')::text;
  assert pg_temp.nombres(pg_temp.lista('d2')) not like '%Fiesta%' and not pg_temp.lista('d2') ? 'mias', 'nadie más la ve';

  -- Mientras espera se puede cambiar, y sigue siendo una.
  perform pg_temp.soy('d1');
  assert public.proponer_actividad(pg_temp.act(10), dato || '{"nombre": "Fiesta grande"}') ->> 'nombre' = 'Fiesta grande';
  assert pg_temp.lista('d1') -> 'quedan' = '2';

  -- La de otro no se toca ni se retira; tampoco una que puso control.
  perform pg_temp.soy('d2');
  perform pg_temp.falla(format('select public.proponer_actividad(%L, %L)', pg_temp.act(10), dato), 'PT409', 'id');
  perform pg_temp.falla(format('select public.proponer_actividad(%L, %L)', pg_temp.act(1), dato), 'PT409', 'id');
  perform public.dejar_propuesta(pg_temp.act(10));
  assert (pg_temp.fila(10)).estado = 'por_revisar';

  -- El tope: retirarla no devuelve la del día.
  perform pg_temp.soy('d1');
  perform public.proponer_actividad(pg_temp.act(11), pg_temp.datos('Segunda', 1));
  perform public.proponer_actividad(pg_temp.act(12), pg_temp.datos('Tercera', 1));
  perform pg_temp.falla(format('select public.proponer_actividad(%L, %L)', pg_temp.act(13), dato), 'PT409', 'al_dia');
  perform public.dejar_propuesta(pg_temp.act(12));
  perform public.dejar_propuesta(pg_temp.act(12));
  perform public.dejar_propuesta(pg_temp.act(999));
  assert (pg_temp.fila(12)).estado = 'quitada' and pg_temp.lista('d1') -> 'quedan' = '0' and jsonb_array_length(pg_temp.lista('d1') -> 'mias') = 2;
  perform pg_temp.falla(format('select public.proponer_actividad(%L, %L)', pg_temp.act(13), dato), 'PT409', 'al_dia');
  assert public.proponer_actividad(pg_temp.act(12), pg_temp.datos('Tercera', 1)) ->> 'estado' = 'quitada', 'una petición atrasada no la revive';

  -- Con 0 no se propone, y el teléfono lo sabe. Las enviadas siguen esperando.
  perform pg_temp.ajusta('{"act_propuestas_dia": 0}');
  assert not pg_temp.lista('d2') ? 'quedan' and jsonb_array_length(pg_temp.lista('d1') -> 'mias') = 2;
  perform pg_temp.soy('d2');
  perform pg_temp.falla(format('select public.proponer_actividad(%L, %L)', pg_temp.act(13), dato), 'PT409', 'no_se_propone');
  perform pg_temp.ajusta('{"act_propuestas_dia": 3}');
end $$;

-- 4. Lo que no vale.
do $$
declare caso record;
begin
  perform pg_temp.soy('d2');
  for caso in select * from (values
    ('{"nombre": null}', '23514', 'nombre'), ('{"nombre": "A"}', '23514', 'nombre'), ('{"nombre": 5}', '22023', 'nombre'), ('{"tipo": "Boda"}', '23514', 'tipo'),
    ('{"tipo": null}', '23514', 'tipo'), ('{"sitio": " "}', '23514', 'sitio'), ('{"lat": null}', '23514', 'punto'), ('{"lat": 95}', '23514', 'punto'),
    ('{"dia": "2026-02-30"}', '22023', 'dia'), ('{"dia": "mañana"}', '22023', 'dia'), ('{"dia": "2020-01-01"}', '23514', 'pasada'), ('{"dia": "2199-01-01"}', '23514', 'dia'),
    ('{"de": "9 p. m."}', '22023', 'de'), ('{"a": "24:00"}', '22023', 'a'), ('{"a": "21:00"}', '23514', 'a'), ('{"a": null}', '23514', 'a'),
    ('{"repite": true}', '22023', 'repite'), ('{"estado": "publicada"}', '22023', 'estado'), ('{"estado": null}', '22023', 'estado'),
    (jsonb_build_object('detalle', repeat('x', 201))::text, '23514', 'detalle')) x(mas, codigo, detalle)
  loop
    perform pg_temp.falla(format('select public.proponer_actividad(%L, %L)', pg_temp.act(20), pg_temp.datos('Mala', 1, mas => caso.mas::jsonb)), caso.codigo, caso.detalle);
  end loop;
  perform pg_temp.falla(format('select public.proponer_actividad(%L, null)', pg_temp.act(20)), '22023');
  perform pg_temp.falla(format('select public.proponer_actividad(%L, ''[]'')', pg_temp.act(20)), '22023');
  perform pg_temp.falla(format('select public.proponer_actividad(null, %L)', pg_temp.datos('Mala', 1)), '23514', 'id');
  assert pg_temp.lista('d2') -> 'quedan' = '3', 'lo que falla no gasta';
end $$;

-- 5. Control decide: con motivo, avisando a quien la mandó, y nadie más sabe quién fue.
do $$
declare r jsonb; vieja timestamptz; mandado jsonb := pg_temp.datos('Segunda', 1);
begin
  perform pg_temp.soy('ad');
  r := public.control_actividades('propuestas');
  assert pg_temp.nombres(r) = 'Segunda,Fiesta grande' and r -> 'cuantas' = '{"propuestas": 2, "hoy": 2, "semana": 3, "todas": 4}'
     and r -> 'primera' = jsonb_build_object('dia', pg_temp.hoy() + 1, 'de', '21:00'), r::text;
  assert r #> '{filas,0,propuso}' = jsonb_build_object('id', pg_temp.id('d1'), 'nombre', 'Persona d1', 'telefono', '+53 5 958 0001')
     and r #> '{filas,0}' ?& array['enviada_en', 'cambiada_en', 'lat', 'lon'], r::text;
  assert public.control_resumen() -> 'actividades' = '{"por_revisar": 2}';
  assert (select x -> 'en_marcha' = '6' from jsonb_array_elements(public.control_funciones() -> 'funciones') x where x ->> 'clave' = 'actividades');

  perform pg_temp.falla(format('select public.control_decidir_actividad(%L, %L, ''rechazar'')', pg_temp.act(11), (pg_temp.fila(11)).cambiada_en), '22023', 'motivo');
  perform pg_temp.falla(format('select public.control_decidir_actividad(%L, %L, ''borrar'')', pg_temp.act(11), (pg_temp.fila(11)).cambiada_en), '22023');
  perform pg_temp.falla(format('select public.control_decidir_actividad(%L, now(), ''publicar'')', pg_temp.act(998)), 'PT404');
  perform pg_temp.falla($q$select pg_temp.decide(11, 'quitar')$q$, 'PT409', 'estado');

  -- La cambia antes de publicarla, y sigue esperando.
  vieja := (pg_temp.fila(10)).cambiada_en;
  assert pg_temp.pone(10, '{"sitio": "Calle Inventada"}') @> '{"estado": "por_revisar", "sitio": "Calle Inventada"}';
  perform pg_temp.falla(format('select public.control_decidir_actividad(%L, %L, ''publicar'')', pg_temp.act(10), vieja), 'PT409', 'cambio');
  r := pg_temp.decide(10, 'publicar');
  assert r ->> 'estado' = 'publicada' and pg_temp.decide(10, 'publicar') = r and pg_temp.novedades('d1') = '«Fiesta grande» ya está publicada. Ya la ven los demás.', pg_temp.novedades('d1');
  assert pg_temp.nombres(pg_temp.lista('d2')) like '%Fiesta grande' and pg_temp.lista('d2')::text not like '%Persona%' and pg_temp.lista('d2')::text not like '%' || pg_temp.id('d1') || '%';
  perform pg_temp.soy('d1');
  perform pg_temp.falla(format('select public.dejar_propuesta(%L)', pg_temp.act(10)), 'PT409', 'estado');
  assert public.proponer_actividad(pg_temp.act(10), pg_temp.datos('Otra cosa', 1)) ->> 'nombre' = 'Fiesta grande', 'publicada, ya no la cambia quien la propuso';

  r := pg_temp.decide(11, 'rechazar', 'El sitio no es ese.');
  assert r @> '{"estado": "rechazada", "motivo": "El sitio no es ese."}' and pg_temp.decide(11, 'rechazar', 'El sitio no es ese.') = r;
  assert pg_temp.novedades('d1') like '% | «Segunda» no se publicó. Mira por qué en «Actividades».';
  assert pg_temp.lista('d1') #> '{mias,0}' @> '{"estado": "rechazada", "motivo": "El sitio no es ese."}';
  perform pg_temp.falla($q$select pg_temp.pone(11, '{"nombre": "Arreglada"}')$q$, 'PT409', 'estado');

  -- La petición de antes, repetida tarde, no la vuelve a mandar. Corregirla sí, y gasta una del día.
  perform pg_temp.soy('d1');
  assert public.proponer_actividad(pg_temp.act(11), mandado) ->> 'estado' = 'rechazada';
  perform pg_temp.falla(format('select public.proponer_actividad(%L, %L)', pg_temp.act(11), mandado || '{"sitio": "Otro parque"}'), 'PT409', 'al_dia');
  perform pg_temp.ajusta('{"act_propuestas_dia": 4}');
  perform pg_temp.soy('d1');
  r := public.proponer_actividad(pg_temp.act(11), mandado || '{"sitio": "Otro parque"}');
  assert r @> '{"estado": "por_revisar", "sitio": "Otro parque"}' and not r ? 'motivo' and pg_temp.lista('d1') -> 'quedan' = '0', r::text;
end $$;

-- 6. Control pone y cambia: repetir no cambia nada, y un tipo quitado de la lista se conserva en las puestas.
do $$
declare r jsonb; dato jsonb := pg_temp.datos('Feria', 3, '09:00', '16:00', '{"tipo": "Feria"}');
begin
  r := pg_temp.pone(30, dato);
  assert r @> '{"estado": "publicada"}' and not r ? 'propuso' and public.control_guardar_actividad(pg_temp.act(30), null, dato) = r, 'repetir contesta lo mismo';
  perform pg_temp.falla(format('select public.control_guardar_actividad(%L, null, ''{"nombre": "Otra"}'')', pg_temp.act(30)), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_guardar_actividad(%L, now(), %L)', pg_temp.act(997), dato), 'PT404');
  perform pg_temp.ajusta('{"act_tipos": [{"nombre": "Música", "icono": "musica", "orden": 1, "activa": true}, {"nombre": "Feria", "icono": "feria", "orden": 2, "activa": false}]}');
  assert pg_temp.pone(30, dato || '{"nombre": "Feria grande"}') @> '{"nombre": "Feria grande", "tipo": "Feria", "icono": "feria"}';
  perform pg_temp.falla(format('select pg_temp.pone(31, %L)', dato), '23514', 'tipo');
  assert jsonb_array_length(pg_temp.lista('d1') -> 'tipos') = 1;
  -- Entera, y ya no se puede tocar.
  assert pg_temp.decide(30, 'quitar') ->> 'estado' = 'quitada' and pg_temp.decide(30, 'quitar') ->> 'estado' = 'quitada';
  perform pg_temp.falla(format('select pg_temp.pone(30, %L)', dato || '{"nombre": "Vuelve"}'), 'PT409', 'estado');
  assert pg_temp.nombres(pg_temp.lista('d1')) not like '%Feria%';
end $$;

-- 7. Cada semana: a la misma hora de Cuba aunque cambie el horario, «solo esta» y «todas».
do $$
begin
  assert pg_temp.pone(40, pg_temp.datos('Peña', -14, '21:00', '01:00', '{"repite": true}')) -> 'repite' = 'true';
  assert pg_temp.nombres(pg_temp.lista('d1')) like '%Peña%', 'aunque empezó hace dos semanas';
end $$;
reset role;
do $$
declare veces integer; horas integer; mal integer;
begin
  select count(*), count(distinct extract(hour from x.empieza at time zone 'UTC')),
         count(*) filter (where (x.empieza at time zone 'America/Havana') <> x.dia + time '21:00' or (x.acaba at time zone 'America/Havana') <> x.dia + 1 + time '01:00'
                          or (x.dia - pg_temp.hoy()) % 7 <> 0)
    into veces, horas, mal from privado.actividades_entre(pg_temp.hoy(), pg_temp.hoy() + 800) x where (x.a).id = pg_temp.act(40);
  assert veces = 115 and mal = 0 and horas = 2, format('%s veces, %s mal, %s horas distintas en UTC', veces, mal, horas);
end $$;
set local role authenticated;
do $$
declare r jsonb; hoy date := pg_temp.hoy();
begin
  perform pg_temp.soy('ad');
  r := public.control_actividades('todas');
  assert jsonb_path_query_array(r, '$.filas[*] ? (@.nombre == "Peña").dia') = jsonb_build_array(hoy), r::text;
  -- Cambiar desde la fila de otro día no quita las de antes; otra hora vale para todas.
  assert pg_temp.pone(40, jsonb_build_object('dia', hoy + 7, 'detalle', 'Entrada libre')) ->> 'dia' = (hoy - 14)::text;

  perform pg_temp.falla(format('select pg_temp.decide(40, ''quitar'', null, %L)', hoy + 1), '22023', 'dia');
  r := pg_temp.decide(40, 'quitar', null, hoy);
  assert r ->> 'estado' = 'publicada' and pg_temp.decide(40, 'quitar', null, hoy) = r, 'repetir no quita otra';
  assert pg_temp.nombres(pg_temp.lista('d1')) not like '%Peña%', 'la de hoy ya no está';
  perform pg_temp.soy('ad');
  assert jsonb_path_query_array(public.control_actividades('todas'), '$.filas[*] ? (@.nombre == "Peña").dia') = jsonb_build_array(hoy + 7), 'la semana que viene, sí';
  assert pg_temp.decide(40, 'quitar') ->> 'estado' = 'quitada';
  perform pg_temp.soy('ad');
  assert pg_temp.nombres(public.control_actividades('todas')) not like '%Peña%';
  perform pg_temp.falla('select public.control_actividades(''nada'')', '22023');
end $$;

-- 8. Por páginas, sin repetir ni saltar, aunque empiecen a la vez; y lo que pesa.
do $$
declare r jsonb; tras jsonb; ids text[] := '{}'; paginas integer := 0;
begin
  perform pg_temp.base('delete from public.actividades');
  for i in 1..45 loop perform pg_temp.pone(100 + i, pg_temp.datos('Actividad número ' || i, 1 + i % 2)); end loop;
  perform pg_temp.soy('d1');
  loop
    r := public.actividades(22.41, -79.96, null, tras);
    ids := ids || array(select f ->> 'id' from jsonb_array_elements(r -> 'filas') f);
    paginas := paginas + 1;
    assert (r ? 'v') = (tras is null) and jsonb_array_length(r -> 'filas') <= 20;
    if tras is null then perform set_config('prueba.bytes', octet_length(r::text)::text, true); end if;
    tras := r -> 'tras';
    exit when tras is null;
  end loop;
  assert paginas = 3 and cardinality(ids) = 45 and (select count(distinct i) from unnest(ids) i) = 45, format('%s páginas, %s filas', paginas, cardinality(ids));
  assert octet_length(public.actividades(22.41, -79.96)::text) < 7000, current_setting('prueba.bytes');
  -- Un cambio en la tercera página también cambia la versión.
  r := public.actividades(22.41, -79.96);
  perform pg_temp.pone(145, '{"nombre": "Cambiada"}');
  perform pg_temp.soy('d1');
  assert public.actividades(22.41, -79.96, r ->> 'v') is not null;

  perform pg_temp.soy('ad');
  r := public.control_actividades();
  assert jsonb_array_length(r -> 'filas') = 20 and r #> '{cuantas,semana}' = '45', r::text;
  r := public.control_actividades('semana', r -> 'tras');
  assert jsonb_array_length(r -> 'filas') = 20 and not r ? 'cuantas';
  assert jsonb_array_length(public.control_actividades('semana', r -> 'tras') -> 'filas') = 5;
end $$;
reset role;

-- 9. La limpieza: las pasadas y las quitadas, al día siguiente; las no publicadas, a los 30; la que se repite, nunca.
do $$
declare quedan text;
begin
  delete from public.actividades;
  insert into public.actividades (id, estado, nombre, tipo, icono, sitio, punto, dia, desde, hasta, repite, motivo, cambiada_en)
  select pg_temp.act(n), estado, 'Fila ' || n, 'Otro', 'otros', 'Parque', 'SRID=4326;POINT(-79.96 22.41)', pg_temp.hoy() + dias, '10:00', '11:00', repite,
         case when estado = 'rechazada' then 'No' end, now() - hace
  from (values (1, 'publicada', -3, false, interval '9 days'), (2, 'por_revisar', -3, false, '9 days'), (3, 'publicada', 0, false, '9 days'), (4, 'publicada', -30, true, '40 days'),
               (5, 'quitada', 5, false, '2 days'), (6, 'quitada', 5, false, '1 hour'), (7, 'rechazada', -40, false, '31 days'), (8, 'rechazada', -20, false, '29 days'),
               (9, 'quitada', -30, true, '2 days')) x(n, estado, dias, repite, hace);
  perform pg_temp.soy('ad');
  assert public.control_vista_previa_limpieza() @> '{"lim_actividades_dias": 4, "lim_propuestas_dias": 1}', public.control_vista_previa_limpieza()::text;
  assert public.control_actividades('propuestas') -> 'filas' = '[]' and not public.control_resumen() ? 'actividades', 'una propuesta que ya pasó no espera';
  perform privado.olvidar_lo_demas();
  select string_agg(right(a.id::text, 1), ',' order by a.id) into quedan from public.actividades a;
  assert quedan = '3,4,6,8', quedan;
end $$;

-- 10. Si quien la propuso borra su cuenta, la publicada sigue, sin nombre.
do $$
begin
  update public.actividades set proponente_id = pg_temp.id('d2') where id = pg_temp.act(4);
  delete from auth.users where id = pg_temp.id('d2');
  assert (pg_temp.fila(4)).estado = 'publicada' and (pg_temp.fila(4)).proponente_id is null;
end $$;

select current_setting('prueba.bytes') as bytes \gset
\echo '  bytes de una página de 20:' :bytes
rollback;
\echo '✔ 58 actividades'
