-- Pruebas de los negocios (8F1): apagada no se ve, la ficha, los estados, la revisión, «papeles vistos», las categorías y quién ve qué.
-- Nombres, teléfonos y sitios inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

-- d1 y d2 tienen negocios (cliente y conductor) · c1 solo mira · ad administra
create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-000000540' || lpad(quien, 3, '0'))::uuid $$;
create function pg_temp.neg(n integer) returns uuid language sql as $$ select ('00000000-0000-0000-0000-000000541' || lpad(n::text, 3, '0'))::uuid $$;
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
create function pg_temp.fila(n integer) returns public.negocios language sql security definer as $$ select x from public.negocios x where x.id = pg_temp.neg(n) $$;
create function pg_temp.cat(el_nombre text) returns integer language sql security definer as $$
  select c.id::integer from public.negocio_categorias c where c.nombre = el_nombre;
$$;
create function pg_temp.ajusta(cambios jsonb) returns void language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  perform public.control_cambiar_funcion('negocios',
    (select (x ->> 'cambiada_en')::timestamptz from jsonb_array_elements(public.control_funciones() -> 'funciones') x where x ->> 'clave' = 'negocios'), cambios);
end $$;
-- Lo que hace control, con la marca de ahora.
create function pg_temp.decide(n integer, que text, motivo text default null, papeles boolean default false) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  return public.control_negocio_decidir(pg_temp.neg(n), (public.control_negocio(pg_temp.neg(n)) ->> 'cambiada_en')::timestamptz, que, motivo, papeles);
end $$;
create function pg_temp.categoria(dato jsonb) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  return public.control_categorias(jsonb_build_object('categoria', dato), (public.control_categorias() ->> 'cambiada_en')::timestamptz);
end $$;
create function pg_temp.novedades(quien text) returns text language sql security definer as $$
  select string_agg(n.texto, ' | ' order by n.id) from privado.novedades n where n.usuario_id = pg_temp.id(quien) and n.app = 'viajes' and n.tipo = 'negocios';
$$;
create function pg_temp.ficha(el_nombre text, la_categoria text) returns jsonb language sql as $$
  select jsonb_build_object('nombre', el_nombre, 'categoria', pg_temp.cat(la_categoria), 'lat', 22.4061234, 'lon', -79.9641234, 'direccion', 'Calle Inventada 320',
    'ciudad', 'Negocilandia', 'telefono', '+53 5000 5401', 'whatsapp', '5000 5401', 'horario', '[{"dias": [1, 2, 3, 4, 5, 6], "de": "08:00", "a": "18:00"}]'::jsonb);
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

insert into auth.users (id, email) select pg_temp.id(s), 'negocio-' || s || '@prueba.test' from unnest(array['d1', 'd2', 'c1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Persona ' || s, case when s = 'd2' then 'conductor' else 'cliente' end::public.rol_usuario, 'Negocilandia', '+53 5 954 00' || lpad(n::text, 2, '0'), s = 'd2'
from unnest(array['d1', 'd2', 'c1', 'ad']) with ordinality t(s, n);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values (pg_temp.id('d2'), 'moto', 'Suzuki', 'P954001', 'Roja');
insert into public.dispositivos (usuario_id, instalacion_id, modelo, version_app)
select pg_temp.id(s), 'negocio-tel-' || s, 'Redmi', '0.4.0' from unnest(array['d1', 'd2', 'c1']) s;
do $$ begin
  assert (select f.desde_version is null and not f.encendida from public.funciones f where f.clave = 'negocios'), 'nace apagada y aún no se puede encender';
  assert (select string_agg(c.nombre, ',' order by c.orden) from public.negocio_categorias c) = 'Mecánico,Ponchera,Piezas,Combustible,Comida,Tienda,Otros';
end $$;
delete from public.negocios;
delete from privado.negocios_cambios;
-- Lo que pide «precio» se prueba en 55_negocios_buscar.sql, con sus artículos.
update public.negocio_categorias set pide = '{}' where pide = '{precio}';
update public.funciones set encendida = false, valores = '{}', desde_version = '0.4.0' where clave = 'negocios';
delete from public.funciones_cambios where funcion = 'negocios';
set local role authenticated;

-- 1. Apagada no contesta nada de la app; nadie lee las tablas y solo un administrador usa lo de control.
do $$
declare
  orden text;
  de_la_app constant text[] := array['negocio_listas()', 'mis_negocios()', format('negocio(%L)', pg_temp.neg(1)), format('guardar_negocio(%L, ''{}'')', pg_temp.neg(1)),
    format('enviar_negocio(%L)', pg_temp.neg(1)), format('pausar_negocio(%L)', pg_temp.neg(1)), format('abrir_negocio(%L)', pg_temp.neg(1))];
  de_control constant text[] := array['control_categorias()', 'control_negocios()', format('control_negocio(%L)', pg_temp.neg(1)),
    format('control_negocio_decidir(%L, now(), ''publicar'')', pg_temp.neg(1)), format('control_guardar_negocio(%L, null, ''{}'')', pg_temp.neg(1)),
    format('control_dar_negocio(%L, now(), ''59540001'')', pg_temp.neg(1))];
begin
  perform pg_temp.soy('d1');
  foreach orden in array de_la_app loop perform pg_temp.falla('select public.' || orden, 'PT410', 'negocios'); end loop;
  foreach orden in array de_control loop perform pg_temp.falla('select public.' || orden, '42501'); end loop;
  foreach orden in array array['public.negocios', 'public.negocio_categorias', 'privado.negocios_cambios'] loop
    perform pg_temp.falla('select * from ' || orden, '42501');
  end loop;
  perform pg_temp.falla(format('insert into public.negocios (id, dueno_id) values (%L, %L)', pg_temp.neg(1), pg_temp.id('d1')), '42501');
  set local role anon;
  foreach orden in array de_la_app || de_control loop perform pg_temp.falla('select public.' || orden, '42501'); end loop;
  set local role authenticated;
  perform pg_temp.ajusta('{"encendida": true}');
  -- Una app que no la entiende, tampoco.
  perform pg_temp.base($q$update public.dispositivos set version_app = '0.3.0' where instalacion_id = 'negocio-tel-c1'$q$);
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select public.negocio_listas()', 'PT410', 'negocios');
  perform pg_temp.base($q$update public.dispositivos set version_app = '0.4.0' where instalacion_id = 'negocio-tel-c1'$q$);
end $$;

-- 2. Las listas: en su orden, solo si cambiaron.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('c1');
  r := public.negocio_listas();
  assert r -> 'otras' = '2' and jsonb_path_query_array(r, '$.categorias[*].nombre') = '["Mecánico", "Ponchera", "Piezas", "Combustible", "Comida", "Tienda", "Otros"]', r::text;
  assert r -> 'categorias' -> 3 -> 'pide' = '["papeles"]' and not r -> 'categorias' -> 0 ? 'pide', r::text;
  assert public.negocio_listas(r ->> 'v') is null;
end $$;

-- 3. El borrador: a trozos, repetir no cambia nada, uno por persona y lo de otro no se toca ni se ve.
do $$
declare r jsonb; marca timestamptz;
begin
  perform pg_temp.soy('d1');
  r := public.guardar_negocio(pg_temp.neg(1), '{"nombre": " Taller Inventado "}');
  assert r ->> 'estado' = 'borrador' and r ->> 'nombre' = 'Taller Inventado' and r -> 'falta' = '["categoria", "sitio", "telefono"]', r::text;
  perform pg_temp.falla(format('select public.enviar_negocio(%L)', pg_temp.neg(1)), '23514', 'categoria');
  r := public.guardar_negocio(pg_temp.neg(1), pg_temp.ficha('Taller Inventado', 'Mecánico'));
  assert not r ? 'falta' and r ->> 'telefono' = '50005401' and r ->> 'whatsapp' = '5350005401' and r -> 'lat' = '22.40612', r::text;
  marca := (pg_temp.fila(1)).cambiada_en;
  assert public.guardar_negocio(pg_temp.neg(1), pg_temp.ficha('Taller Inventado', 'Mecánico')) = r and (pg_temp.fila(1)).cambiada_en = marca, 'repetir no cambia';
  assert public.guardar_negocio(pg_temp.neg(1), r - array['id', 'estado']) = r and (pg_temp.fila(1)).cambiada_en = marca, 'mandar lo recibido tampoco';
  perform pg_temp.falla(format('select public.guardar_negocio(%L, ''{}'')', pg_temp.neg(2)), 'PT409', 'tope');
  assert public.mis_negocios() = jsonb_build_object('puede_otro', false, 'filas', jsonb_build_array(r));
  perform pg_temp.falla(format('select public.negocio(%L)', pg_temp.neg(1)), 'PT404');

  perform pg_temp.soy('d2');
  perform pg_temp.falla(format('select public.guardar_negocio(%L, ''{"nombre": "Mío"}'')', pg_temp.neg(1)), 'PT409', 'id');
  perform pg_temp.falla(format('select public.enviar_negocio(%L)', pg_temp.neg(1)), 'PT404');
  perform pg_temp.falla(format('select public.pausar_negocio(%L)', pg_temp.neg(1)), 'PT404');
  perform pg_temp.falla(format('select public.abrir_negocio(%L)', pg_temp.neg(1)), 'PT404');
  assert public.mis_negocios() = '{"puede_otro": true, "filas": []}';
end $$;

-- 4. Lo que no vale.
do $$
declare x record;
begin
  perform pg_temp.soy('d1');
  for x in select * from (values
    ('{"nombre": "A"}', '23514', 'nombre'), ('{"nombre": 5}', '22023', 'nombre'), ('{"dueno_id": "x"}', '22023', 'dueno_id'), ('{"estado": "publicado"}', '22023', 'estado'),
    ('{"papeles_en": "x"}', '22023', 'papeles_en'), ('{"direccion": "a\nb c"}', '23514', 'direccion'), ('{"telefono": "123"}', '23514', 'telefono'),
    ('{"whatsapp": "123"}', '23514', 'whatsapp'), ('{"lat": 22.4}', '23514', 'sitio'), ('{"lat": 95, "lon": 1}', '23514', 'sitio'),
    ('{"categoria": 9999}', '23514', 'categoria'), ('{"categoria": 1.5}', '22023', 'categoria'), ('{"otras": ["a"]}', '22023', 'otras'), ('{"otras": [null]}', '22023', 'otras'),
    ('{"horario": [{"dias": [8], "de": "08:00", "a": "18:00"}]}', '23514', 'horario'), ('{"horario": [{"dias": [1], "de": "8:00", "a": "18:00"}]}', '23514', 'horario'),
    ('{"horario": [{"dias": [1], "de": "08:00", "a": "08:00"}]}', '23514', 'horario'), ('{"horario": [{"dias": [1], "de": "08:00"}]}', '23514', 'horario'),
    ('{"horario": [{"dias": [], "de": "08:00", "a": "18:00"}]}', '23514', 'horario'), ('{"horario": [1]}', '23514', 'horario'),
    ('[]', '22023', null)) v(dato, codigo, detalle) loop
    perform pg_temp.falla(format('select public.guardar_negocio(%L, %L)', pg_temp.neg(1), x.dato), x.codigo, x.detalle);
  end loop;
  perform pg_temp.falla(format('select public.guardar_negocio(%L, %L)', pg_temp.neg(1),
    jsonb_build_object('otras', jsonb_build_array(pg_temp.cat('Ponchera'), pg_temp.cat('Piezas'), pg_temp.cat('Tienda')))), '23514', 'otras');
  -- La principal no se repite entre las otras; y de madrugada o a cualquier hora vale.
  assert public.guardar_negocio(pg_temp.neg(1), jsonb_build_object('otras', jsonb_build_array(pg_temp.cat('Ponchera'), pg_temp.cat('Mecánico'))))
    -> 'otras' = jsonb_build_array(pg_temp.cat('Ponchera'));
  perform public.guardar_negocio(pg_temp.neg(1), '{"horario": [{"dias": [5, 6], "de": "20:00", "a": "02:00"}, {"dias": [7], "de": "00:00", "a": "24:00"}]}');
end $$;

-- 5. Mandar, rechazar con motivo, corregir y publicar. Quien mira solo ve lo público.
do $$
declare r jsonb; vieja timestamptz;
begin
  perform pg_temp.soy('d1');
  r := public.enviar_negocio(pg_temp.neg(1));
  assert r ->> 'estado' = 'por_revisar' and r ? 'enviado_en' and public.enviar_negocio(pg_temp.neg(1)) = r, r::text;
  perform pg_temp.falla(format('select public.guardar_negocio(%L, ''{"telefono": null}'')', pg_temp.neg(1)), '23514', 'telefono');
  perform pg_temp.falla(format('select public.pausar_negocio(%L)', pg_temp.neg(1)), 'PT409', 'estado');
  vieja := (pg_temp.fila(1)).cambiada_en;
  perform public.guardar_negocio(pg_temp.neg(1), '{"descripcion": "Arreglo motos"}');

  perform pg_temp.soy('ad');
  r := public.control_negocios() -> 'filas' -> 0;
  assert r ->> 'nombre' = 'Taller Inventado' and r ->> 'categoria' = 'Mecánico' and not r ? 'cambio' and not r ? 'papeles', r::text;
  perform pg_temp.falla(format('select public.control_negocio_decidir(%L, %L, ''publicar'')', pg_temp.neg(1), vieja), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_negocio_decidir(%L, now(), ''rechazar'', ''  '')', pg_temp.neg(1)), '22023', 'motivo');
  perform pg_temp.falla(format('select public.control_negocio_decidir(%L, now(), ''borrar'')', pg_temp.neg(1)), '22023');
  r := pg_temp.decide(1, 'rechazar', 'El teléfono no responde.');
  assert r ->> 'estado' = 'rechazado' and public.control_negocio_decidir(pg_temp.neg(1), vieja, 'rechazar', 'El teléfono no responde.') = r, 'repetir contesta igual';
  perform pg_temp.falla('select pg_temp.decide(1, ''destacar'')', 'PT409', 'estado');
  perform pg_temp.falla('select pg_temp.decide(1, ''publicar'')', 'PT409', 'estado');

  perform pg_temp.soy('d1');
  assert public.mis_negocios() -> 'filas' -> 0 ->> 'motivo' = 'El teléfono no responde.';
  perform public.guardar_negocio(pg_temp.neg(1), '{"telefono": "50005402"}');
  r := public.enviar_negocio(pg_temp.neg(1));
  assert r ->> 'estado' = 'por_revisar' and not r ? 'motivo', r::text;
  r := pg_temp.decide(1, 'publicar');
  assert r ->> 'estado' = 'publicado' and not r ? 'papeles' and (r ->> 'hasta')::timestamptz between now() + interval '89 days' and now() + interval '91 days', r::text;
  assert jsonb_path_query_array(r, '$.historial[*].que') = '["publicar", "rechazar"]' and r -> 'historial' -> 0 ->> 'por' = 'ad@prueba.test', r::text;
  assert r -> 'dueno' ->> 'nombre' = 'Persona d1';
  assert public.control_negocio_decidir(pg_temp.neg(1), vieja, 'publicar') = r, 'repetir contesta igual';
  assert pg_temp.novedades('d1') = '«Taller Inventado» todavía no se publica. Mira por qué en «Mi negocio». | «Taller Inventado» ya está publicado.', pg_temp.novedades('d1');

  perform pg_temp.soy('c1');
  r := public.negocio(pg_temp.neg(1));
  assert (select array_agg(k order by k) from jsonb_object_keys(r) k)
    = array['categoria', 'ciudad', 'descripcion', 'direccion', 'horario', 'id', 'lat', 'lon', 'nombre', 'otras', 'telefono', 'whatsapp'], r::text;
  perform set_config('prueba.ficha', octet_length(r::text)::text, true);
end $$;

-- 6. Publicado: teléfono y horario, ya; nombre, sitio y categoría esperan, y mientras se ve lo aprobado.
do $$
declare r jsonb; hasta timestamptz := (pg_temp.fila(1)).hasta;
begin
  perform pg_temp.soy('d1');
  r := public.guardar_negocio(pg_temp.neg(1), '{"telefono": "50005403", "nombre": "Taller Nuevo", "lat": 22.5, "lon": -79.9}');
  assert r ->> 'estado' = 'publicado' and r ->> 'nombre' = 'Taller Nuevo' and r ->> 'cambios' = 'sin_enviar', r::text;
  perform pg_temp.soy('c1');
  r := public.negocio(pg_temp.neg(1));
  assert r ->> 'nombre' = 'Taller Inventado' and r ->> 'telefono' = '50005403' and r -> 'lat' = '22.40612', r::text;
  perform pg_temp.soy('ad');
  assert public.control_negocios() -> 'filas' = '[]', 'sin mandar no hay nada que revisar';
  perform pg_temp.soy('d1');
  assert public.enviar_negocio(pg_temp.neg(1)) ->> 'cambios' = 'por_revisar';

  perform pg_temp.soy('ad');
  r := public.control_negocios();
  assert r -> 'filas' -> 0 -> 'cambio' = 'true' and r -> 'filas' -> 0 ->> 'nombre' = 'Taller Nuevo' and r -> 'cuantos' = '{"por_revisar": 1, "publicado": 1, "parado": 0}', r::text;
  assert public.control_negocio(pg_temp.neg(1)) -> 'antes' = '{"nombre": "Taller Inventado", "lat": 22.40612, "lon": -79.96412}', public.control_negocio(pg_temp.neg(1))::text;
  perform pg_temp.decide(1, 'rechazar', 'El sitio en el mapa no es ese.');
  perform pg_temp.soy('d1');
  r := public.mis_negocios() -> 'filas' -> 0;
  assert r ->> 'cambios' = 'rechazados' and r ->> 'motivo' = 'El sitio en el mapa no es ese.' and r ->> 'nombre' = 'Taller Nuevo' and r ->> 'estado' = 'publicado', 'no se pierde';
  perform public.guardar_negocio(pg_temp.neg(1), '{"lat": 22.40612, "lon": -79.96412}');
  perform public.enviar_negocio(pg_temp.neg(1));
  r := pg_temp.decide(1, 'publicar');
  assert not r ? 'antes' and r -> 'datos' ->> 'nombre' = 'Taller Nuevo' and r -> 'historial' -> 0 -> 'antes' ->> 'nombre' = 'Taller Inventado', r::text;
  assert (pg_temp.fila(1)).hasta = hasta, 'aprobar un cambio no lo renueva';
  -- Volver a lo que ya se ve quita lo pedido.
  perform pg_temp.soy('d1');
  perform public.guardar_negocio(pg_temp.neg(1), '{"nombre": "Otro"}');
  assert public.enviar_negocio(pg_temp.neg(1)) ->> 'cambios' = 'por_revisar';
  assert not public.guardar_negocio(pg_temp.neg(1), '{"nombre": "Taller Nuevo"}') ?| array['cambios', 'enviado_en'];
end $$;

-- 7. Las pausas: la del dueño vuelve sola; la del administrador no la quita él. Y el vencido no se ve.
do $$
declare hoy date := (now() at time zone 'America/Havana')::date;
begin
  perform pg_temp.soy('d1');
  perform pg_temp.falla(format('select public.pausar_negocio(%L, %L)', pg_temp.neg(1), hoy), '23514', 'hasta');
  assert public.pausar_negocio(pg_temp.neg(1), hoy + 1) @> jsonb_build_object('estado', 'pausado', 'pausa', jsonb_build_object('hasta', hoy + 1));
  perform pg_temp.falla(format('select public.negocio(%L)', pg_temp.neg(1)), 'PT404');
  perform pg_temp.base(format('update public.negocios set cerrado_hasta = %L where id = %L', hoy, pg_temp.neg(1)));
  assert public.negocio(pg_temp.neg(1)) ? 'id', 'ese día ya vuelve';
  assert public.pausar_negocio(pg_temp.neg(1)) -> 'pausa' = '{}' and public.abrir_negocio(pg_temp.neg(1)) ->> 'estado' = 'publicado';

  perform pg_temp.decide(1, 'pausar', 'Nos avisaron de que cerró.');
  perform pg_temp.soy('d1');
  assert public.abrir_negocio(pg_temp.neg(1)) @> '{"estado": "pausado", "pausa": {"motivo": "Nos avisaron de que cerró."}}';
  assert pg_temp.decide(1, 'reanudar') ->> 'estado' = 'publicado';
  assert pg_temp.decide(1, 'destacar') -> 'destacado' = 'true' and not pg_temp.decide(1, 'no_destacar') ? 'destacado';

  perform pg_temp.base(format('update public.negocios set hasta = now() - interval ''1 minute'' where id = %L', pg_temp.neg(1)));
  assert public.control_negocio(pg_temp.neg(1)) ->> 'estado' = 'vencido' and public.control_negocios('{"estado": "parado"}') -> 'filas' -> 0 ->> 'estado' = 'vencido';
  perform pg_temp.soy('c1');
  perform pg_temp.falla(format('select public.negocio(%L)', pg_temp.neg(1)), 'PT404');
  perform pg_temp.base(format('update public.negocios set hasta = null where id = %L', pg_temp.neg(1)));
  assert public.negocio(pg_temp.neg(1)) ? 'id', 'sin fecha no vence';
end $$;

-- 8. «Papeles vistos»: sin eso no se publica, tampoco al cambiarse a esa categoría. Queda quién y cuándo, y solo lo ve control.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('d2');
  perform public.guardar_negocio(pg_temp.neg(2), pg_temp.ficha('Gasolina Inventada', 'Combustible'));
  perform public.enviar_negocio(pg_temp.neg(2));
  perform pg_temp.soy('ad');
  assert public.control_negocios() -> 'filas' -> 0 -> 'papeles' = 'true' and public.control_negocio(pg_temp.neg(2)) -> 'pide_papeles' = 'true';
  perform pg_temp.falla('select pg_temp.decide(2, ''publicar'')', 'PT409', 'papeles');
  perform pg_temp.falla('select pg_temp.decide(2, ''publicar'', null, null)', 'PT409', 'papeles');
  r := pg_temp.decide(2, 'publicar', null, true);
  assert r ->> 'estado' = 'publicado' and r -> 'papeles' ->> 'por' = 'ad@prueba.test' and r -> 'papeles' ? 'en', r::text;
  perform pg_temp.soy('d2');
  assert not public.mis_negocios()::text ~ 'ad@prueba' and not public.negocio(pg_temp.neg(2)) ? 'papeles';

  perform pg_temp.soy('d1');
  perform public.guardar_negocio(pg_temp.neg(1), jsonb_build_object('otras', jsonb_build_array(pg_temp.cat('Combustible'))));
  perform public.enviar_negocio(pg_temp.neg(1));
  perform pg_temp.falla('select pg_temp.decide(1, ''publicar'')', 'PT409', 'papeles');
  perform pg_temp.decide(1, 'rechazar', 'No pudimos ver tus papeles.');
end $$;

-- 9. Las categorías: crear, cambiar, ordenar y apagar. Lo que una empieza a pedir vale para lo que se mande desde entonces.
do $$
declare r jsonb; marca timestamptz; ids jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_categorias();
  marca := (r ->> 'cambiada_en')::timestamptz;
  assert jsonb_path_query_first(r, '$.filas[*] ? (@.nombre == "Combustible").negocios') = '1', r::text;
  r := pg_temp.categoria('{"nombre": "Lavado de carros", "icono": "lavado", "pide": ["horario", "descripcion"]}');
  assert r -> 'filas' -> 6 ->> 'nombre' = 'Lavado de carros' and r -> 'filas' -> 7 -> 'es_otros' = 'true', r::text;
  assert public.control_categorias('{"categoria": {"nombre": "Lavado de carros", "icono": "lavado", "pide": ["descripcion", "horario"]}}', marca) = r, 'repetir no la duplica';
  perform pg_temp.falla(format('select public.control_categorias(''{"categoria": {"nombre": "Hospedaje", "icono": "hospedaje"}}'', %L)', marca), 'PT409', 'cambio');
  perform pg_temp.falla('select pg_temp.categoria(''{"nombre": "mecanico", "icono": "moto"}'')', '22023', 'nombre');
  perform pg_temp.falla('select pg_temp.categoria(''{"nombre": "Un nombre demasiado largo", "icono": "moto"}'')', '22023', 'nombre');
  perform pg_temp.falla('select pg_temp.categoria(''{"nombre": "Sin icono"}'')', '22023', 'icono');
  perform pg_temp.falla('select pg_temp.categoria(''{"nombre": "Rara", "icono": "moto", "pide": ["carne"]}'')', '22023');
  perform pg_temp.falla(format('select pg_temp.categoria(''{"id": %s, "activa": false}'')', pg_temp.cat('Otros')), 'PT409', 'otros');
  perform pg_temp.falla('select pg_temp.categoria(''{"id": 9999, "activa": false}'')', 'PT404');
  perform pg_temp.falla('select public.control_categorias(''{"orden": [1]}'', (public.control_categorias() ->> ''cambiada_en'')::timestamptz)', '22023', 'orden');

  select jsonb_agg(x -> 'id' order by x ->> 'nombre' desc) into ids from jsonb_array_elements(r -> 'filas') x;
  r := public.control_categorias(jsonb_build_object('orden', ids), (r ->> 'cambiada_en')::timestamptz);
  assert r -> 'filas' -> 0 ->> 'nombre' = 'Tienda' and r -> 'filas' -> 7 ->> 'nombre' = 'Otros', r::text;

  -- El que ya estaba publicado sigue pudiendo cambiar lo suyo, pero no quitar lo que tiene.
  perform pg_temp.categoria(jsonb_build_object('id', pg_temp.cat('Combustible'), 'pide', '["papeles", "horario", "descripcion"]'::jsonb));
  perform pg_temp.soy('d2');
  assert public.guardar_negocio(pg_temp.neg(2), '{"telefono": "50005409"}') -> 'falta' = '["descripcion"]';
  perform pg_temp.falla(format('select public.guardar_negocio(%L, ''{"horario": null}'')', pg_temp.neg(2)), '23514', 'horario');

  -- Al apagarla: a la primera de las suyas o a «Otros», se avisa, y al encenderla no vuelven.
  perform pg_temp.decide(2, 'pausar', 'Una prueba.');
  r := pg_temp.categoria(jsonb_build_object('id', pg_temp.cat('Combustible'), 'activa', false));
  assert (pg_temp.fila(2)).categoria_id = pg_temp.cat('Otros') and (pg_temp.fila(2)).estado = 'publicado';
  assert (pg_temp.fila(1)).propuesta is null or not (pg_temp.fila(1)).propuesta -> 'otras' @> to_jsonb(pg_temp.cat('Combustible')), 'tampoco queda en lo propuesto';
  assert pg_temp.novedades('d2') ~ 'La categoría «Combustible» ya no está: tu negocio pasa a «Otros».$', pg_temp.novedades('d2');
  perform pg_temp.categoria(jsonb_build_object('id', pg_temp.cat('Mecánico'), 'activa', false));
  assert (pg_temp.fila(1)).categoria_id = pg_temp.cat('Ponchera') and (pg_temp.fila(1)).otras = '{}', (pg_temp.fila(1))::text;
  perform pg_temp.soy('d1');
  perform pg_temp.falla(format('select public.guardar_negocio(%L, %L)', pg_temp.neg(1), jsonb_build_object('categoria', pg_temp.cat('Mecánico'))), '23514', 'categoria');
  assert not public.negocio_listas()::text ~ 'Mecánico';
  perform pg_temp.categoria(jsonb_build_object('id', pg_temp.cat('Mecánico'), 'activa', true));
  assert (pg_temp.fila(1)).categoria_id = pg_temp.cat('Ponchera');
end $$;

-- 10. Control pone uno, lo publica y se lo pasa a su dueño, con el tope de cada uno.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select public.control_guardar_negocio(%L, null, ''{"nombre": "A medias"}'')', pg_temp.neg(3)), '23514', 'categoria');
  r := public.control_guardar_negocio(pg_temp.neg(3), null, pg_temp.ficha('Cafetería Inventada', 'Comida'));
  assert r ->> 'estado' = 'por_revisar' and not r ? 'dueno', r::text;
  assert public.control_guardar_negocio(pg_temp.neg(3), null, pg_temp.ficha('Cafetería Inventada', 'Comida')) = r;
  perform pg_temp.falla(format('select public.control_guardar_negocio(%L, now(), ''{"nombre": "Otra"}'')', pg_temp.neg(3)), 'PT409', 'cambio');
  perform pg_temp.decide(3, 'publicar');
  r := public.control_guardar_negocio(pg_temp.neg(3), (public.control_negocio(pg_temp.neg(3)) ->> 'cambiada_en')::timestamptz, '{"nombre": "Cafetería Nueva"}');
  assert r -> 'antes' = '{"nombre": "Cafetería Inventada"}' and r -> 'historial' -> 0 ->> 'que' = 'editar', r::text;
  assert public.control_negocios('{"texto": "cafeteria nueva"}') -> 'filas' -> 0 -> 'sin_dueno' = 'true';
  assert jsonb_array_length(public.control_negocios('{"estado": "publicado", "texto": "50005401"}') -> 'filas') = 1;

  perform pg_temp.falla(format('select public.control_dar_negocio(%L, now(), ''59999999'')', pg_temp.neg(3)), 'PT404', 'telefono');
  perform pg_temp.falla(format('select public.control_dar_negocio(%L, now(), '''')', pg_temp.neg(3)), 'PT404', 'telefono');
  perform pg_temp.falla(format('select public.control_dar_negocio(%L, %L, ''59540001'')', pg_temp.neg(3), r ->> 'cambiada_en'), 'PT409', 'tope');
  r := public.control_dar_negocio(pg_temp.neg(3), (r ->> 'cambiada_en')::timestamptz, '+53 5954 0003');
  assert r -> 'dueno' ->> 'nombre' = 'Persona c1' and public.control_dar_negocio(pg_temp.neg(3), null, '59540003') = r;
  perform pg_temp.falla(format('select public.control_dar_negocio(%L, %L, ''59540002'')', pg_temp.neg(3), r ->> 'cambiada_en'), 'PT409', 'dueno');
  perform pg_temp.soy('c1');
  assert public.mis_negocios() -> 'filas' -> 0 ->> 'nombre' = 'Cafetería Nueva';
end $$;

-- 11. Los ajustes mandan: cuántos por persona, cuántas categorías de más y cuántos días.
do $$
declare hasta timestamptz := (pg_temp.fila(2)).hasta;
begin
  perform pg_temp.ajusta('{"neg_por_persona": 2, "neg_otras": 0, "neg_dias": 0, "neg_motivos": ["No es verdad."]}');
  assert (pg_temp.fila(2)).hasta = hasta, 'a los publicados no les cambia';
  perform pg_temp.soy('d1');
  perform pg_temp.falla(format('select public.guardar_negocio(%L, %L)', pg_temp.neg(4),
    pg_temp.ficha('Segundo', 'Comida') || jsonb_build_object('otras', jsonb_build_array(pg_temp.cat('Tienda')))), '23514', 'otras');
  perform public.guardar_negocio(pg_temp.neg(4), pg_temp.ficha('Segundo', 'Comida'));
  perform public.enviar_negocio(pg_temp.neg(4));
  assert not pg_temp.decide(4, 'publicar') ? 'hasta', 'con 0 no vence';
  perform pg_temp.soy('d1');
  perform pg_temp.falla(format('select public.guardar_negocio(%L, ''{}'')', pg_temp.neg(5)), 'PT409', 'tope');
  -- Apagada otra vez: la app no contesta y control sí.
  perform pg_temp.ajusta('{"encendida": false}');
  perform pg_temp.soy('d1');
  perform pg_temp.falla('select public.mis_negocios()', 'PT410', 'negocios');
  perform pg_temp.falla(format('select public.negocio(%L)', pg_temp.neg(1)), 'PT410', 'negocios');
end $$;
reset role;
do $$ begin
  assert privado.en_marcha_negocios() = (select count(*) from public.negocios n where n.enviado_en is not null or privado.estado_negocio(n) = 'publicado')
    and privado.en_marcha_negocios() > 0;
end $$;

-- 12. De 20 en 20, sin repetir ni saltar, el que más espera primero. Y lo que pesa.
delete from public.negocios;
insert into public.negocios (id, estado, nombre, categoria_id, ciudad, enviado_en)
select pg_temp.neg(100 + n), 'por_revisar', 'Negocio Inventado ' || n, pg_temp.cat('Comida'), 'Negocilandia', now() - make_interval(hours => n % 7) from generate_series(1, 45) n;
insert into public.negocios (id, estado, nombre, categoria_id, publicado_en, creado_en)
select pg_temp.neg(200 + n), 'publicado', 'Publicado ' || n, pg_temp.cat('Comida'), now(), now() - make_interval(hours => n % 7) from generate_series(1, 45) n;
set local role authenticated;
do $$
declare r jsonb; tras jsonb; ids text[]; que text;
begin
  perform pg_temp.soy('ad');
  foreach que in array array['por_revisar', 'publicado'] loop
    ids := '{}';
    tras := null;
    loop
      r := public.control_negocios(jsonb_build_object('estado', que), tras);
      assert (tras is null) = (r ? 'cuantos') and jsonb_array_length(r -> 'filas') <= 20;
      if que = 'por_revisar' and tras is null then
        perform set_config('prueba.control', octet_length(r::text)::text, true);
        assert (select bool_and(x) from (select (f ->> 'enviado_en')::timestamptz >= lag((f ->> 'enviado_en')::timestamptz) over (order by i) as x
          from jsonb_array_elements(r -> 'filas') with ordinality t(f, i)) y), r::text;
      end if;
      ids := ids || array(select x ->> 'id' from jsonb_array_elements(r -> 'filas') x);
      tras := r -> 'tras';
      exit when tras is null;
    end loop;
    assert cardinality(ids) = 45 and (select count(distinct x) from unnest(ids) x) = 45, format('%s: %s', que, cardinality(ids));
  end loop;
  perform pg_temp.falla('select public.control_negocios(''{}'', ''{"id": 1}'')', '22023');
  perform pg_temp.falla('select public.control_negocios(''{"dueno": 1}'')', '22023');
end $$;
reset role;

-- 13. Al borrar la cuenta se va su negocio con todo.
insert into public.negocios (id, dueno_id) values (pg_temp.neg(1), pg_temp.id('d1'));
insert into privado.negocios_cambios (negocio_id, que) values (pg_temp.neg(1), 'editar');
delete from auth.users where id = pg_temp.id('d1');
do $$ begin
  assert not exists (select 1 from public.negocios where id = pg_temp.neg(1)) and not exists (select 1 from privado.negocios_cambios where negocio_id = pg_temp.neg(1));
end $$;

select format('ficha pública %s; una página de control %s', current_setting('prueba.ficha'), current_setting('prueba.control')) as bytes \gset
\echo '  bytes:' :bytes
rollback;
\echo '✔ 54 negocios'
