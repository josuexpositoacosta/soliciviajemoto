-- Pruebas del catálogo de los negocios (8F9): clases, secciones, unidad, «Hay», páginas, buscar dentro, ocultar, denunciar un artículo y ofertas.
-- Nombres, teléfonos y sitios inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

-- d1 y d2 tienen negocio · c1 mira · ad administra
create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-000000560' || lpad(quien, 3, '0'))::uuid $$;
create function pg_temp.neg(n integer) returns uuid language sql as $$ select ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.art(n integer) returns uuid language sql as $$ select ('00000000-0000-0000-0002-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.hoy() returns date language sql as $$ select (now() at time zone 'America/Havana')::date $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', quien || '@prueba.test')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}'::jsonb end)::text, true);
$$;
create function pg_temp.falla(orden text, codigo text, detalle text default null, pista text default null) returns void language plpgsql as $$
declare hubo text; el_detalle text; la_pista text; dijo text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, el_detalle = pg_exception_detail, la_pista = pg_exception_hint, dijo = message_text;
  end;
  assert hubo is not distinct from codigo and (detalle is null or detalle = el_detalle) and (pista is null or pista = la_pista),
    format('esperaba %s %s y hubo %s %s %s (%s) en: %s', codigo, detalle, hubo, el_detalle, la_pista, dijo, orden);
end $$;
create function pg_temp.base(orden text) returns void language plpgsql security definer as $$ begin execute orden; end $$;
create function pg_temp.fila(n integer) returns public.negocios language sql security definer as $$ select x from public.negocios x where x.id = pg_temp.neg(n) $$;
create function pg_temp.cuantas(orden text) returns integer language plpgsql security definer as $$ declare n integer; begin execute 'select count(*) from ' || orden into n; return n; end $$;
create function pg_temp.cat(el_nombre text) returns integer language sql security definer as $$
  select c.id::integer from public.negocio_categorias c where c.nombre = el_nombre;
$$;
create function pg_temp.ajusta(cambios jsonb, cual text default 'negocios') returns void language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  perform public.control_cambiar_funcion(cual,
    (select (x ->> 'cambiada_en')::timestamptz from jsonb_array_elements(public.control_funciones() -> 'funciones') x where x ->> 'clave' = cual), cambios);
end $$;
create function pg_temp.decide(n integer, que text, motivo text default null) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  return public.control_negocio_decidir(pg_temp.neg(n), (public.control_negocio(pg_temp.neg(n)) ->> 'cambiada_en')::timestamptz, que, motivo);
end $$;
create function pg_temp.novedades(quien text, el_tipo text) returns text language sql security definer as $$
  select string_agg(n.texto, ' | ' order by n.id) from privado.novedades n where n.usuario_id = pg_temp.id(quien) and n.app = 'viajes' and n.tipo = el_tipo;
$$;
create function pg_temp.ficha(el_nombre text, la_categoria text, el_telefono text) returns jsonb language sql as $$
  select jsonb_build_object('nombre', el_nombre, 'categoria', pg_temp.cat(la_categoria), 'lat', 10.001, 'lon', -140, 'direccion', 'Calle Inventada 1', 'telefono', el_telefono);
$$;
-- Los nombres que salen buscando desde el punto de siempre, en medio del mar para no encontrar otros.
create function pg_temp.busca(el_texto text default null, la_categoria text default null, lejos boolean default false) returns text language sql as $$
  select string_agg(x ->> 'nombre', ', ' order by n)
  from jsonb_array_elements(public.negocios_cerca(10, -140, pg_temp.cat(la_categoria), el_texto, lejos) -> 'filas') with ordinality t(x, n);
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

insert into auth.users (id, email) select pg_temp.id(s), 'catalogo-' || s || '@prueba.test' from unnest(array['d1', 'd2', 'c1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, registrado_en)
select pg_temp.id(s), 'Persona ' || s, 'cliente', 'Negocilandia', '+53 5 956 00' || lpad(n::text, 2, '0'), false, now()
from unnest(array['d1', 'd2', 'c1', 'ad']) with ordinality t(s, n);
insert into public.dispositivos (usuario_id, instalacion_id, modelo, version_app)
select pg_temp.id(s), 'catalogo-tel-' || s, 'Redmi', '0.4.0' from unnest(array['d1', 'd2', 'c1']) s;
delete from public.negocios;
delete from privado.novedades;
update public.negocio_categorias set pide = '{}';
update public.funciones set encendida = false, valores = '{}', desde_version = '0.4.0' where clave = 'negocios';
update public.funciones set valores = '{}' where clave = 'limpieza';
delete from public.funciones_cambios where funcion in ('negocios', 'limpieza');

-- Un artículo suelto de un lote.
create function pg_temp.guarda(n integer, cambios jsonb) returns jsonb language sql as $$ select public.guardar_articulos(pg_temp.neg(n), jsonb_build_array(cambios)) $$;
create function pg_temp.a(n integer, cambios jsonb default '{}') returns jsonb language sql as $$ select jsonb_build_object('id', pg_temp.art(n)) || cambios $$;
create function pg_temp.nombres(r jsonb) returns text language sql as $$
  select string_agg(x ->> 'nombre', ', ' order by n) from jsonb_array_elements(r -> 'filas') with ordinality t(x, n);
$$;
create function pg_temp.uno(r jsonb, el_nombre text) returns jsonb language sql as $$
  select x from jsonb_array_elements(r -> 'filas') x where x ->> 'nombre' = el_nombre;
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;
set local role authenticated;

-- 1. Apagada no contesta, nadie lee la tabla y lo de control es de control.
do $$
declare
  orden text;
  de_la_app constant text[] := array[format('negocio_articulos(%L, p_clase => ''producto'')', pg_temp.neg(1)),
    format('poner_oferta_negocio(%L, %L, ''Una oferta'', %L)', pg_temp.neg(1), pg_temp.art(1), pg_temp.hoy()), format('quitar_oferta_negocio(%L, %L)', pg_temp.neg(1), pg_temp.art(1)),
    format('denunciar_negocio(%L, %L, ''Otro'', p_articulo => %L)', pg_temp.art(1), pg_temp.neg(1), pg_temp.art(1))];
  de_control constant text[] := array[format('control_articulos(%L)', pg_temp.neg(1)), format('control_ocultar_articulo(%L, %L, true, ''Una prueba.'')', pg_temp.neg(1), pg_temp.art(1)),
    format('control_quitar_oferta(%L, %L, ''Una prueba.'')', pg_temp.neg(1), pg_temp.art(1))];
begin
  perform pg_temp.soy('c1');
  foreach orden in array de_la_app loop perform pg_temp.falla('select public.' || orden, 'PT410', 'negocios'); end loop;
  foreach orden in array de_control loop perform pg_temp.falla('select public.' || orden, '42501'); end loop;
  perform pg_temp.falla('select * from public.negocio_ofertas', '42501');
  set local role anon;
  foreach orden in array de_la_app || de_control loop perform pg_temp.falla('select public.' || orden, '42501'); end loop;
  set local role authenticated;
  perform pg_temp.ajusta('{"encendida": true}');
end $$;

-- 2. Lo que baja con las listas, y qué clase sale antes en cada categoría, que se cambia en control.
do $$
declare r jsonb; marca timestamptz;
begin
  perform pg_temp.soy('c1');
  r := public.negocio_listas();
  assert r @> '{"dias_precio": 15, "lista": 20, "productos": 100, "secciones": 12, "ofertas": {"caben": 1, "dias": 30}}' and r #> '{unidades,producto}' ? 'la libra' and r #> '{unidades,servicio}' ? 'cada vez', r::text;
  assert jsonb_path_query_array(r, '$.categorias[*] ? (@.servicios_primero == true).nombre') = '["Mecánico", "Ponchera"]', r::text;
  perform pg_temp.soy('ad');
  marca := (public.control_categorias() ->> 'cambiada_en')::timestamptz;
  r := public.control_categorias(jsonb_build_object('categoria', jsonb_build_object('id', pg_temp.cat('Comida'), 'servicios_primero', true)), marca);
  assert jsonb_path_query_first(r, '$.filas[*] ? (@.nombre == "Comida").servicios_primero') = 'true', r::text;
  r := public.control_categorias(jsonb_build_object('categoria', jsonb_build_object('id', pg_temp.cat('Comida'), 'servicios_primero', false)), (r ->> 'cambiada_en')::timestamptz);
  assert jsonb_path_query_first(r, '$.filas[*] ? (@.nombre == "Comida")') ->> 'servicios_primero' is null;
  r := public.control_categorias('{"categoria": {"nombre": "Peluquería", "icono": "peluqueria", "servicios_primero": true}}', (r ->> 'cambiada_en')::timestamptz);
  assert jsonb_path_query_first(r, '$.filas[*] ? (@.nombre == "Peluquería").servicios_primero') = 'true', r::text;
  perform pg_temp.falla(format('select public.control_categorias(''{"categoria": {"id": %s, "servicios_primero": 1}}'', %L)', pg_temp.cat('Comida'), r ->> 'cambiada_en'), '22023');
end $$;

-- 3. Producto o servicio, con lo que lleva cada uno. Lo de siempre no viaja.
do $$
declare r jsonb; hoy date := pg_temp.hoy();
begin
  perform pg_temp.soy('d1');
  perform public.guardar_negocio(pg_temp.neg(1), pg_temp.ficha('Mipyme Inventada', 'Tienda', '50005601'));
  r := public.guardar_articulos(pg_temp.neg(1), jsonb_build_array(
    pg_temp.a(1, '{"nombre": "Aceite de girasol", "precio": 1250, "unidad": " la botella ", "seccion": "Comida", "detalle": "De 1 litro, sellada."}'),
    pg_temp.a(2, '{"nombre": "Imprimir y copiar", "clase": "servicio", "tipo_precio": "desde", "precio": 10, "unidad": "la hoja"}'),
    pg_temp.a(3, '{"nombre": "Comida para fiestas", "clase": "servicio", "tipo_precio": "acordar", "detalle": ""}'),
    pg_temp.a(4, '{"nombre": "Refresco de cola", "precio": 250, "seccion": "Bebidas"}')));
  assert r = jsonb_build_object('cuantos', 4, 'servicios', 2, 'precios', 3, 'hasta', hoy + 15), r::text;
  r := public.negocio_articulos(pg_temp.neg(1));
  assert pg_temp.nombres(r) = 'Aceite de girasol, Refresco de cola, Imprimir y copiar, Comida para fiestas', 'en una tienda, antes los productos: ' || r::text;
  assert r #> '{filas,0}' = pg_temp.a(1, jsonb_build_object('nombre', 'Aceite de girasol', 'precio', 1250, 'de', hoy, 'unidad', 'la botella', 'seccion', 'Comida', 'detalle', 'De 1 litro, sellada.'))
    and r #> '{filas,2}' = pg_temp.a(2, jsonb_build_object('nombre', 'Imprimir y copiar', 'clase', 'servicio', 'tipo_precio', 'desde', 'precio', 10, 'de', hoy, 'unidad', 'la hoja'))
    and r #> '{filas,3}' = pg_temp.a(3, '{"nombre": "Comida para fiestas", "clase": "servicio", "tipo_precio": "acordar"}'), r::text;
  assert r -> 'secciones' = '["Comida", "Bebidas"]', 'el dueño ve sus secciones aunque sean pocos artículos';

  -- Agotar es un toque: no cambia nada más, tampoco la fecha del precio.
  perform pg_temp.base(format('update public.negocio_productos set precio_de = precio_de - 3 where id = %L', pg_temp.art(1)));
  perform pg_temp.guarda(1, pg_temp.a(1, '{"hay": false}'));
  r := public.negocio_articulos(pg_temp.neg(1)) #> '{filas,0}';
  assert r @> jsonb_build_object('hay', false, 'precio', 1250, 'de', hoy - 3, 'unidad', 'la botella', 'seccion', 'Comida'), r::text;
  perform pg_temp.guarda(1, pg_temp.a(1, '{"hay": true, "detalle": null}'));
  assert not public.negocio_articulos(pg_temp.neg(1)) #> '{filas,0}' ?| array['hay', 'detalle'];

  -- Lo que no puede ser.
  foreach r in array array['{"clase": "otra"}', '{"hay": "si"}', '{"tipo_precio": "gratis"}', '{"clase": null}', '{"oculto": null}', '{"oculto_motivo": null}']::jsonb[] loop
    perform pg_temp.falla(format('select pg_temp.guarda(1, %L)', pg_temp.a(1, r)), '22023', null, pg_temp.art(1)::text);
  end loop;
  perform pg_temp.falla(format('select pg_temp.guarda(1, %L)', pg_temp.a(1, '{"tipo_precio": "desde"}')), '23514', 'tipo_precio', pg_temp.art(1)::text);
  perform pg_temp.falla(format('select pg_temp.guarda(1, %L)', pg_temp.a(2, '{"hay": false}')), '23514', 'hay');
  perform pg_temp.falla(format('select pg_temp.guarda(1, %L)', pg_temp.a(3, '{"precio": 5}')), '23514', 'precio');
  perform pg_temp.falla(format('select pg_temp.guarda(1, %L)', pg_temp.a(1, jsonb_build_object('unidad', repeat('a', 31)))), '23514', 'unidad');
  perform pg_temp.falla(format('select pg_temp.guarda(1, %L)', pg_temp.a(1, jsonb_build_object('seccion', repeat('a', 21)))), '23514', 'seccion');
  perform pg_temp.falla(format('select pg_temp.guarda(1, %L)', pg_temp.a(1, jsonb_build_object('detalle', repeat('a', 121)))), '23514', 'detalle', pg_temp.art(1)::text);
  perform pg_temp.falla(format('select pg_temp.guarda(1, %L)', pg_temp.a(1, jsonb_build_object('detalle', E'dos\nlíneas'))), '23514', 'detalle');

  -- De una clase a la otra, y a acordar: lo que ya no lleva se olvida.
  perform pg_temp.guarda(1, pg_temp.a(4, '{"hay": false}'));
  perform pg_temp.guarda(1, pg_temp.a(4, '{"clase": "servicio", "tipo_precio": "acordar"}'));
  r := pg_temp.uno(public.negocio_articulos(pg_temp.neg(1)), 'Refresco de cola');
  assert r @> '{"clase": "servicio", "tipo_precio": "acordar"}' and not r ?| array['precio', 'de', 'hay'], r::text;
  perform pg_temp.guarda(1, pg_temp.a(4, '{"clase": "producto", "precio": 250}'));
  r := pg_temp.uno(public.negocio_articulos(pg_temp.neg(1)), 'Refresco de cola');
  assert r -> 'precio' = '250' and not r ?| array['clase', 'tipo_precio', 'hay'], r::text;
end $$;

-- 4. Secciones: la misma escrita de dos maneras es una, y hay un tope que no quita las puestas.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('d1');
  perform pg_temp.guarda(1, pg_temp.a(5, '{"nombre": "Malta", "precio": 300, "seccion": "bebídas"}'));
  assert public.negocio_articulos(pg_temp.neg(1)) -> 'secciones' = '["Comida", "Bebidas"]';
  perform pg_temp.ajusta('{"neg_secciones": 1}');
  perform pg_temp.soy('d1');
  perform pg_temp.falla(format('select pg_temp.guarda(1, %L)', pg_temp.a(5, '{"nombre": "Jabón", "seccion": "Aseo"}')), 'PT409', 'secciones');
  perform pg_temp.guarda(1, pg_temp.a(5, '{"precio": 310}'));
  perform pg_temp.ajusta('{"neg_secciones": 12}');
  perform pg_temp.soy('d1');
  perform public.enviar_negocio(pg_temp.neg(1));
  r := pg_temp.decide(1, 'publicar');
  assert r #> '{catalogo,cuantos}' = '5' and r #> '{articulos,servicios}' = '2', r::text;

  -- La gente solo las ve si hay bastantes artículos.
  perform pg_temp.soy('c1');
  assert not public.negocio_articulos(pg_temp.neg(1)) ? 'secciones';
  perform pg_temp.ajusta('{"neg_secciones_desde": 5}');
  perform pg_temp.soy('c1');
  assert public.negocio_articulos(pg_temp.neg(1)) -> 'secciones' = '["Comida", "Bebidas"]';
  assert not public.negocio_articulos(pg_temp.neg(1), p_clase => 'servicio') ? 'secciones', 'solo las de esa clase';
  assert pg_temp.nombres(public.negocio_articulos(pg_temp.neg(1), p_clase => 'servicio')) = 'Imprimir y copiar, Comida para fiestas';
  assert pg_temp.nombres(public.negocio_articulos(pg_temp.neg(1), p_seccion => 'Bebidas')) = 'Refresco de cola, Malta';
  assert pg_temp.nombres(public.negocio_articulos(pg_temp.neg(1), p_texto => 'aseite')) = 'Aceite de girasol'
    and pg_temp.nombres(public.negocio_articulos(pg_temp.neg(1), p_texto => 'fiesta')) = 'Comida para fiestas'
    and public.negocio_articulos(pg_temp.neg(1), p_texto => 'helicóptero') = '{"filas": []}';
  perform pg_temp.falla(format('select public.negocio_articulos(%L, p_texto => ''a'')', pg_temp.neg(1)), '23514', 'texto');
  perform pg_temp.falla(format('select public.negocio_articulos(%L, p_clase => ''otra'')', pg_temp.neg(1)), '22023');
  perform pg_temp.falla(format('select public.negocio_articulos(%L, ''{"id": 1}'')', pg_temp.neg(1)), '22023');
end $$;

-- 5. La ficha: los 3 primeros, antes lo que hay. Un precio caducado dice de cuándo era solo en el catálogo.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('d1');
  perform pg_temp.guarda(1, pg_temp.a(1, '{"hay": false}'));
  perform pg_temp.base(format('update public.negocio_productos set precio_de = %L where id = %L', pg_temp.hoy() - 20, pg_temp.art(4)));
  perform pg_temp.soy('c1');
  r := public.negocio(pg_temp.neg(1)) -> 'articulos';
  assert pg_temp.nombres(r) = 'Refresco de cola, Malta, Aceite de girasol' and r @> '{"cuantos": 5, "servicios": 2}', r::text;
  assert r #> '{filas,0}' = '{"nombre": "Refresco de cola"}' and r #> '{filas,2,hay}' = 'false' and not r #> '{filas,2}' ?| array['id', 'unidad', 'seccion'], r::text;
  r := pg_temp.uno(public.negocio_articulos(pg_temp.neg(1)), 'Refresco de cola');
  assert r ->> 'caducado' = (pg_temp.hoy() - 20)::text and not r ?| array['precio', 'de', 'viejo'], r::text;
  assert pg_temp.nombres(public.negocio_articulos(pg_temp.neg(1), p_clase => 'producto')) = 'Aceite de girasol, Refresco de cola, Malta', 'en el catálogo, lo agotado no se mueve';
  -- En una de servicios, al revés.
  perform pg_temp.base(format('update public.negocios set categoria_id = %s where id = %L', pg_temp.cat('Mecánico'), pg_temp.neg(1)));
  assert pg_temp.nombres(public.negocio(pg_temp.neg(1)) -> 'articulos') = 'Imprimir y copiar, Comida para fiestas, Refresco de cola';
  assert public.negocio(pg_temp.neg(1)) #> '{articulos,filas,0,tipo_precio}' = '"desde"';
  perform pg_temp.base(format('update public.negocios set categoria_id = %s where id = %L', pg_temp.cat('Tienda'), pg_temp.neg(1)));
end $$;

-- 6. Buscar un producto enseña a quien lo tiene: lo agotado no cuenta.
do $$ begin
  perform pg_temp.soy('c1');
  assert pg_temp.busca('aceite') is null, 'está agotado';
  assert pg_temp.busca('inventada') = 'Mipyme Inventada', 'por su nombre sí sale';
  assert public.negocios_cerca(10, -140) #>> '{filas,0,articulo,nombre}' = 'Imprimir y copiar', 'el primero que hay y con precio al día';
  perform pg_temp.soy('d1');
  perform pg_temp.guarda(1, pg_temp.a(1, '{"hay": true}'));
  perform pg_temp.soy('c1');
  assert pg_temp.busca('aceite') = 'Mipyme Inventada';
  assert public.negocios_cerca(10, -140, null, 'aceite') #> '{filas,0,articulo}' = jsonb_build_object('nombre', 'Aceite de girasol', 'precio', 1250, 'de', pg_temp.hoy() - 3);
  assert public.negocios_cerca(10, -140, null, 'imprimir') #> '{filas,0,articulo}' @> '{"clase": "servicio", "tipo_precio": "desde"}';
end $$;

-- 7. Ocultar uno: solo control, con motivo. No lo ve nadie más que su dueño, que no lo puede enseñar otra vez.
do $$
declare r jsonb; antes jsonb;
begin
  perform pg_temp.base('delete from privado.novedades');
  perform pg_temp.soy('d1');
  perform pg_temp.falla(format('select public.control_ocultar_articulo(%L, %L, false)', pg_temp.neg(1), pg_temp.art(1)), '42501');
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select public.control_ocultar_articulo(%L, %L, true, '' '')', pg_temp.neg(1), pg_temp.art(1)), '22023', 'motivo');
  perform pg_temp.falla(format('select public.control_ocultar_articulo(%L, %L, true)', pg_temp.neg(1), pg_temp.art(1)), '22023', 'motivo');
  perform pg_temp.falla(format('select public.control_ocultar_articulo(%L, %L, null, ''Una prueba.'')', pg_temp.neg(1), pg_temp.art(1)), '22023');
  perform pg_temp.falla(format('select public.control_ocultar_articulo(%L, %L, true, ''Una prueba.'')', pg_temp.neg(1), pg_temp.art(99)), 'PT404', 'articulo');
  r := public.control_ocultar_articulo(pg_temp.neg(1), pg_temp.art(1), true, 'El precio no es de verdad.');
  assert r ->> 'oculto' = 'El precio no es de verdad.' and public.control_ocultar_articulo(pg_temp.neg(1), pg_temp.art(1), true, 'El precio no es de verdad.') = r, r::text;
  r := public.control_negocio(pg_temp.neg(1));
  assert r #> '{catalogo,ocultos}' = '1' and r #> '{articulos,cuantos}' = '4' and r #>> '{historial,0,que}' = 'ocultar' and r #>> '{historial,0,despues,articulo}' = 'Aceite de girasol'
    and r #>> '{historial,1,que}' <> 'ocultar', 'repetir no se apunta: ' || r::text;
  assert pg_temp.novedades('d1', 'negocios') = 'La gente ya no ve «Aceite de girasol». Mira por qué en «Lo que vendo».', pg_temp.novedades('d1', 'negocios');
  assert pg_temp.uno(public.control_articulos(pg_temp.neg(1)), 'Aceite de girasol') ? 'oculto' and pg_temp.nombres(public.control_articulos(pg_temp.neg(1), p_texto => 'aceite')) = 'Aceite de girasol';
  perform pg_temp.falla(format('select public.control_articulos(%L)', pg_temp.neg(99)), 'PT404');

  perform pg_temp.soy('c1');
  assert not (public.negocio_articulos(pg_temp.neg(1))::text || public.negocio(pg_temp.neg(1))::text || public.negocios_cerca(10, -140)::text) ~ 'Aceite|oculto';
  assert public.negocio(pg_temp.neg(1)) #> '{articulos,cuantos}' = '4' and pg_temp.busca('aceite') is null;
  assert not public.negocio_articulos(pg_temp.neg(1)) ? 'secciones', 'los ocultos tampoco cuentan para enseñar las secciones';

  perform pg_temp.soy('d1');
  assert pg_temp.guarda(1, pg_temp.a(1, '{"precio": 900}')) @> '{"cuantos": 5, "ocultos": 1}';
  assert public.confirmar_precios(pg_temp.neg(1)) -> 'ocultos' = '1';
  r := pg_temp.uno(public.negocio_articulos(pg_temp.neg(1)), 'Aceite de girasol');
  assert r @> '{"precio": 900, "oculto": "El precio no es de verdad."}', 'corregirlo no lo enseña: ' || r::text;
  -- Ni quitarlo, ni cambiarlo entero: sigue oculto. Y el lote no se queda a medias.
  perform pg_temp.falla(format('select public.guardar_articulos(%L, %L)', pg_temp.neg(1), jsonb_build_array(pg_temp.a(5, '{"borrar": true}'), pg_temp.a(1, '{"borrar": true}'))),
    'PT409', 'oculto', pg_temp.art(1)::text);
  assert pg_temp.guarda(1, pg_temp.a(1, '{"nombre": "Otra cosa", "clase": "servicio", "seccion": null}')) @> '{"cuantos": 5, "ocultos": 1}';
  assert pg_temp.uno(public.negocio_articulos(pg_temp.neg(1)), 'Otra cosa') ? 'oculto';
  perform pg_temp.soy('c1');
  assert not (public.negocio_articulos(pg_temp.neg(1))::text || public.negocio(pg_temp.neg(1))::text) ~ 'Otra cosa';
  perform pg_temp.soy('d1');
  perform pg_temp.guarda(1, pg_temp.a(1, '{"nombre": "Aceite de girasol", "clase": "producto", "seccion": "Comida"}'));

  perform pg_temp.soy('ad');
  assert not public.control_ocultar_articulo(pg_temp.neg(1), pg_temp.art(1), false) ? 'oculto';
  assert public.control_negocio(pg_temp.neg(1)) #>> '{historial,0,que}' = 'ensenar';
  assert pg_temp.novedades('d1', 'negocios') ~ 'Ya se ve otra vez «Aceite de girasol».$';
  perform pg_temp.soy('c1');
  assert pg_temp.busca('aceite') = 'Mipyme Inventada';
end $$;

-- 8. Denunciar un artículo: va aparte de la del negocio y control ve cuál es, aunque se borre.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('c1');
  perform pg_temp.falla(format('select public.denunciar_negocio(%L, %L, ''Otro'', p_articulo => %L)', pg_temp.art(50), pg_temp.neg(1), pg_temp.art(99)), 'PT404', 'articulo');
  perform public.denunciar_negocio(pg_temp.art(50), pg_temp.neg(1), 'El teléfono no sirve');
  perform public.denunciar_negocio(pg_temp.art(51), pg_temp.neg(1), 'El precio no es ese', 'Una nota', pg_temp.art(5));
  perform public.denunciar_negocio(pg_temp.art(52), pg_temp.neg(1), 'Vende algo prohibido', null, pg_temp.art(5));
  perform public.denunciar_negocio(pg_temp.art(53), pg_temp.neg(1), 'Ya no existe o se mudó');
  assert pg_temp.cuantas('public.negocio_denuncias') = 2, 'una sin mirar de cada cosa';
  perform pg_temp.soy('d1');
  perform pg_temp.guarda(1, pg_temp.a(5, '{"borrar": true}'));
  perform pg_temp.soy('ad');
  r := public.control_negocio(pg_temp.neg(1)) -> 'denuncias';
  assert r -> 'cuantas' = '2' and jsonb_path_query_first(r, '$.filas[*] ? (@.motivo == "Vende algo prohibido").articulo') = pg_temp.a(5, '{"nombre": "Malta"}')
    and not jsonb_path_query_first(r, '$.filas[*] ? (@.motivo == "Ya no existe o se mudó")') ? 'articulo', r::text;
end $$;

-- 9. Las ofertas: una a la vez, con su último día. Se quitan solas.
do $$
declare r jsonb; hoy date := pg_temp.hoy();
begin
  perform pg_temp.soy('c1');
  assert not public.negocio(pg_temp.neg(1)) ? 'ofertas';
  perform pg_temp.falla(format('select public.poner_oferta_negocio(%L, %L, ''Una oferta'', %L)', pg_temp.neg(1), pg_temp.art(1), hoy), 'PT404');
  perform pg_temp.falla(format('select public.quitar_oferta_negocio(%L, %L)', pg_temp.neg(1), pg_temp.art(1)), 'PT404');
  perform pg_temp.soy('d1');
  perform pg_temp.falla(format('select public.poner_oferta_negocio(%L, null, ''Una oferta'', %L)', pg_temp.neg(1), hoy), '22023');
  perform pg_temp.falla(format('select public.poner_oferta_negocio(%L, %L, ''ay'', %L)', pg_temp.neg(1), pg_temp.art(1), hoy), '23514', 'texto');
  perform pg_temp.falla(format('select public.poner_oferta_negocio(%L, %L, ''Una oferta'', null)', pg_temp.neg(1), pg_temp.art(1)), '23514', 'hasta');
  perform pg_temp.falla(format('select public.poner_oferta_negocio(%L, %L, ''Una oferta'', %L)', pg_temp.neg(1), pg_temp.art(1), hoy - 1), '23514', 'hasta');
  perform pg_temp.falla(format('select public.poner_oferta_negocio(%L, %L, ''Una oferta'', %L)', pg_temp.neg(1), pg_temp.art(1), hoy + 31), '23514', 'hasta');
  r := public.poner_oferta_negocio(pg_temp.neg(1), pg_temp.art(1), ' Cambio de aceite a 1 200 CUP ', hoy + 30);
  assert r = jsonb_build_array(pg_temp.a(1, jsonb_build_object('texto', 'Cambio de aceite a 1 200 CUP', 'hasta', hoy + 30))), r::text;
  assert public.poner_oferta_negocio(pg_temp.neg(1), pg_temp.art(1), 'Cambio de aceite a 1 200 CUP', hoy + 30) = r, 'repetir no la duplica';
  perform pg_temp.falla(format('select public.poner_oferta_negocio(%L, %L, ''Otra oferta'', %L)', pg_temp.neg(1), pg_temp.art(2), hoy), 'PT409', 'tope');
  r := public.poner_oferta_negocio(pg_temp.neg(1), pg_temp.art(1), 'Cambio de aceite a 1 100 CUP', hoy);
  assert public.mis_negocios() #> '{filas,0,ofertas}' = r and jsonb_array_length(r) = 1, r::text;
  perform pg_temp.soy('c1');
  assert public.negocio(pg_temp.neg(1)) -> 'ofertas' = jsonb_build_array(jsonb_build_object('texto', 'Cambio de aceite a 1 100 CUP', 'hasta', hoy)), 'el último día se ve';
  perform pg_temp.soy('ad');
  assert public.control_negocio(pg_temp.neg(1)) -> 'ofertas' = r, 'control las ve con su id';

  -- Bajar el tope no quita la puesta, y se puede corregir.
  perform pg_temp.ajusta('{"neg_promos": 0}');
  perform pg_temp.soy('d1');
  assert jsonb_array_length(public.poner_oferta_negocio(pg_temp.neg(1), pg_temp.art(1), 'Cambio de aceite a 1 000 CUP', hoy)) = 1;
  perform pg_temp.ajusta('{"neg_promos": 1}');
  -- Pasado su día no se ve, ni ocupa sitio.
  perform pg_temp.base(format('update public.negocio_ofertas set hasta = %L', hoy - 1));
  perform pg_temp.soy('d1');
  assert not public.negocio(pg_temp.neg(1)) ? 'ofertas' and not public.mis_negocios() #> '{filas,0}' ? 'ofertas';
  assert jsonb_array_length(public.poner_oferta_negocio(pg_temp.neg(1), pg_temp.art(2), 'Otra oferta', hoy)) = 1;

  -- Control quita una con motivo: el dueño lo lee en el aviso y queda en el historial una sola vez.
  perform pg_temp.base('delete from privado.novedades');
  perform pg_temp.falla(format('select public.control_quitar_oferta(%L, %L, ''Una prueba.'')', pg_temp.neg(1), pg_temp.art(2)), '42501');
  perform public.poner_oferta_negocio(pg_temp.neg(1), pg_temp.art(2), repeat('a', 100), hoy);
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select public.control_quitar_oferta(%L, %L, '' '')', pg_temp.neg(1), pg_temp.art(2)), '22023', 'motivo');
  perform pg_temp.falla(format('select public.control_quitar_oferta(%L, %L, null)', pg_temp.neg(1), pg_temp.art(2)), '22023', 'motivo');
  perform pg_temp.falla(format('select public.control_quitar_oferta(%L, %L, repeat(''a'', 81))', pg_temp.neg(1), pg_temp.art(2)), '22023', 'motivo');
  perform pg_temp.falla(format('select public.control_quitar_oferta(%L, %L, ''Una prueba.'')', pg_temp.neg(99), pg_temp.art(2)), 'PT404');
  assert public.control_quitar_oferta(pg_temp.neg(1), pg_temp.art(2), repeat('b', 80)) is null;
  assert public.control_quitar_oferta(pg_temp.neg(1), pg_temp.art(2), repeat('b', 80)) is null, 'repetirla no falla';
  r := public.control_negocio(pg_temp.neg(1));
  assert not r ? 'ofertas' and r #>> '{historial,0,que}' = 'quitar_oferta' and r #>> '{historial,0,motivo}' = repeat('b', 80)
    and r #>> '{historial,0,despues,oferta}' = repeat('a', 100) and r #>> '{historial,1,que}' <> 'quitar_oferta', r::text;
  assert pg_temp.novedades('d1', 'negocios') = format('Quitamos tu oferta «%s»: %s', repeat('a', 100), repeat('b', 80)), pg_temp.novedades('d1', 'negocios');

  perform pg_temp.soy('d1');
  perform public.poner_oferta_negocio(pg_temp.neg(1), pg_temp.art(2), 'Otra oferta', hoy);
  assert public.quitar_oferta_negocio(pg_temp.neg(1), pg_temp.art(2)) is null and public.quitar_oferta_negocio(pg_temp.neg(1), pg_temp.art(2)) is null;
end $$;
reset role;

-- 10. La limpieza borra las que acabaron hace más de lo que dice el plazo.
insert into public.negocio_ofertas (negocio_id, id, texto, hasta) values (pg_temp.neg(1), pg_temp.art(11), 'Vieja', pg_temp.hoy() - 31), (pg_temp.neg(1), pg_temp.art(12), 'Menos vieja', pg_temp.hoy() - 29);
do $$ begin
  perform pg_temp.soy('ad');
  assert public.control_vista_previa_limpieza('{"lim_ofertas_dias": 30}') = '{"lim_ofertas_dias": 1}', public.control_vista_previa_limpieza('{"lim_ofertas_dias": 30}')::text;
  perform privado.olvidar_lo_demas(100000);
  assert (select array_agg(right(x.id::text, 2) order by x.id) from public.negocio_ofertas x) = '{01,12}', (select array_agg(x.id)::text from public.negocio_ofertas x);
end $$;

-- 11. 300 artículos de 30 en 30, puestos de una vez y sin repetir ni saltar aunque uno se agote y otro se borre entre páginas.
insert into public.negocios (id, dueno_id, estado, nombre, categoria_id, punto, telefono, publicado_en)
values (pg_temp.neg(3), pg_temp.id('d2'), 'publicado', 'Tienda Grande', pg_temp.cat('Tienda'), 'SRID=4326;POINT(-150 10)', '50005603', now());
insert into public.negocio_productos (negocio_id, id, nombre, precio, precio_de, clase, unidad, seccion, detalle, creado_en)
select pg_temp.neg(3), pg_temp.art(1000 + n), 'Artículo inventado ' || n, 100 + n, pg_temp.hoy(), case when n % 5 = 0 then 'servicio' else 'producto' end, 'cada uno',
  'Sección ' || n % 8, case when n % 3 = 0 then 'Un detalle corto de prueba' end, now() from generate_series(1, 300) n;
set local role authenticated;
do $$
declare r jsonb; tras jsonb; ids text[] := '{}'; clases text := ''; bytes integer;
begin
  perform pg_temp.soy('c1');
  loop
    r := public.negocio_articulos(pg_temp.neg(3), tras);
    assert jsonb_array_length(r -> 'filas') <= 30 and (tras is null) = (r ? 'secciones'), 'las secciones, solo en la primera';
    ids := ids || array(select x ->> 'id' from jsonb_array_elements(r -> 'filas') x);
    clases := clases || (select string_agg(case when x ? 'clase' then 's' else 'p' end, '' order by n) from jsonb_array_elements(r -> 'filas') with ordinality t(x, n));
    bytes := coalesce(bytes, octet_length(r::text));
    tras := r -> 'tras';
    exit when tras is null;
    if cardinality(ids) = 30 then
      perform pg_temp.base(format('update public.negocio_productos set hay = false where id = %L', ids[5]));
      perform pg_temp.base(format('delete from public.negocio_productos where id = %L', ids[30]));
    end if;
  end loop;
  assert cardinality(ids) = 300 and (select count(distinct x) from unnest(ids) x) = 300 and clases ~ '^p{240}s{60}$', format('%s %s', cardinality(ids), clases);
  perform set_config('prueba.pagina', bytes::text, true);
end $$;
reset role;
\pset tuples_only on
\pset format unaligned
select format('  bytes de una página de 30 artículos: %s', current_setting('prueba.pagina'));

rollback;
\echo '✔ 56 catálogo de los negocios'
