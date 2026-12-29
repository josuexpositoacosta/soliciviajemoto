-- Pruebas de buscar negocios, lo que venden, visitas, denuncias, renovar, borrar, la limpieza y que cuenten como invitados (8F2).
-- Nombres, teléfonos y sitios inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

-- d1 y d2 tienen negocio · c1 y c2 miran · a1 es conductor e invita · ad administra
create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-000000550' || lpad(quien, 3, '0'))::uuid $$;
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

insert into auth.users (id, email) select pg_temp.id(s), 'buscar-' || s || '@prueba.test' from unnest(array['d1', 'd2', 'c1', 'c2', 'a1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, registrado_en)
select pg_temp.id(s), 'Persona ' || s, case when s = 'a1' then 'conductor' else 'cliente' end::public.rol_usuario, 'Negocilandia', '+53 5 955 00' || lpad(n::text, 2, '0'),
       s = 'a1', now() - case when s = 'a1' then interval '400 days' else interval '300 days' end
from unnest(array['d1', 'd2', 'c1', 'c2', 'a1', 'ad']) with ordinality t(s, n);
insert into public.licencias (usuario_id, desde, hasta) select pg_temp.id('a1'), now(), now() + interval '30 days' on conflict do nothing;
update public.licencias set conductor_desde = now() - interval '400 days' where usuario_id = pg_temp.id('a1');
insert into public.dispositivos (usuario_id, instalacion_id, modelo, version_app)
select pg_temp.id(s), 'buscar-tel-' || s, 'Redmi', '0.4.0' from unnest(array['d1', 'd2', 'c1', 'c2', 'a1']) s;
delete from public.negocios;
delete from public.referidos;
delete from privado.novedades;
update public.negocio_categorias set pide = '{precio}' where nombre = 'Ponchera';
update public.funciones set encendida = false, valores = '{}', desde_version = '0.4.0' where clave in ('negocios', 'referidos');
update public.funciones set valores = '{}' where clave = 'limpieza';
delete from public.funciones_cambios where funcion in ('negocios', 'referidos', 'limpieza');

-- 1. Cómo suena: lo mismo que la app.
do $$ begin
  assert privado.suena('Cafetería «El Güije» S.A.') = privado.suena('kafeteria el guije s a') and privado.suena('Zapatos') = privado.suena('sapatos')
    and privado.suena('Vaquería') = privado.suena('bakeria') and privado.suena('Hielo') = 'ielo' and privado.suena('Llantas') = privado.suena('yantas')
    and privado.suena('Chapistería') = 'capisteria' and privado.suena('Ajuste de gomas 13') = 'ajuste de gomas 13' and privado.suena('Guitarra') = 'gitara'
    and privado.suena('Envase') = privado.suena('embaze'), privado.suena('Cafetería «El Güije» S.A.') || ' / ' || privado.suena('Guitarra');
end $$;
set local role authenticated;

-- 2. Apagada no contesta, y nadie lee las tablas.
do $$
declare
  orden text;
  de_la_app constant text[] := array['negocios_cerca(10, -140)', format('negocio_articulos(%L)', pg_temp.neg(1)), format('guardar_articulos(%L, ''[]'')', pg_temp.neg(1)),
    format('confirmar_precios(%L)', pg_temp.neg(1)), 'contar_negocios(''[]'')', format('denunciar_negocio(%L, %L, ''Otro'')', pg_temp.art(1), pg_temp.neg(1)),
    format('renovar_negocio(%L)', pg_temp.neg(1)), format('borrar_negocio(%L)', pg_temp.neg(1))];
  de_control constant text := format('control_cerrar_denuncias(%L, ''{}'')', pg_temp.neg(1));
begin
  perform pg_temp.soy('c1');
  foreach orden in array de_la_app loop perform pg_temp.falla('select public.' || orden, 'PT410', 'negocios'); end loop;
  perform pg_temp.falla('select public.' || de_control, '42501');
  foreach orden in array array['public.negocio_productos', 'public.negocio_visitas', 'public.negocio_denuncias', 'privado.negocio_contados'] loop
    perform pg_temp.falla('select * from ' || orden, '42501');
  end loop;
  set local role anon;
  foreach orden in array de_la_app || de_control loop perform pg_temp.falla('select public.' || orden, '42501'); end loop;
  set local role authenticated;
  perform pg_temp.ajusta('{"encendida": true}');
  perform pg_temp.soy('c1');
  orden := public.negocio_listas()::text;
  assert orden::jsonb -> 'km' = '[5, 20]' and orden::jsonb #>> '{denuncias,0,nombre}' = 'El precio no es ese' and not orden::jsonb -> 'denuncias' -> 0 ? 'orden', orden;
end $$;

-- 3. Lo que vende: solo lo que cambia, con la fecha del precio, y la categoría que pide precio no deja mandarlo sin ninguno.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('d1');
  assert public.guardar_negocio(pg_temp.neg(1), pg_temp.ficha('Ponchera Inventada', 'Ponchera', '50005501')) -> 'falta' = '["precio"]';
  perform pg_temp.falla(format('select public.enviar_negocio(%L)', pg_temp.neg(1)), '23514', 'precio');
  r := public.guardar_articulos(pg_temp.neg(1), jsonb_build_array(
    jsonb_build_object('id', pg_temp.art(1), 'nombre', ' Coger un ponche ', 'precio', 200), jsonb_build_object('id', pg_temp.art(2), 'nombre', 'Aceite de motor')));
  assert r = jsonb_build_object('cuantos', 2, 'precios', 1, 'hasta', pg_temp.hoy() + 15), r::text;
  assert public.guardar_articulos(pg_temp.neg(1), jsonb_build_array(jsonb_build_object('id', pg_temp.art(1), 'precio', 200))) = r, 'repetir no lo duplica';
  assert public.negocio_articulos(pg_temp.neg(1)) = jsonb_build_object('filas', jsonb_build_array(
    jsonb_build_object('id', pg_temp.art(1), 'nombre', 'Coger un ponche', 'precio', 200, 'de', pg_temp.hoy()), jsonb_build_object('id', pg_temp.art(2), 'nombre', 'Aceite de motor')));
  assert public.mis_negocios() -> 'filas' -> 0 -> 'articulos' = r and not public.mis_negocios() -> 'filas' -> 0 ? 'semana';

  -- Todo o nada, y dice cuál.
  perform pg_temp.falla(format('select public.guardar_articulos(%L, %L)', pg_temp.neg(1),
    jsonb_build_array(jsonb_build_object('id', pg_temp.art(1), 'borrar', true), jsonb_build_object('id', pg_temp.art(3), 'nombre', 'Goma', 'precio', 1.5))), '23514', 'precio', pg_temp.art(3)::text);
  perform pg_temp.falla(format('select public.guardar_articulos(%L, %L)', pg_temp.neg(1), jsonb_build_array(jsonb_build_object('id', pg_temp.art(3), 'precio', 5)))
    , '23514', 'nombre', pg_temp.art(3)::text);
  perform pg_temp.falla(format('select public.guardar_articulos(%L, ''[{"id": "x"}]'')', pg_temp.neg(1)), '22023');
  perform pg_temp.falla(format('select public.guardar_articulos(%L, ''[5]'')', pg_temp.neg(1)), '22023');
  perform pg_temp.falla(format('select public.guardar_articulos(%L, ''{}'')', pg_temp.neg(1)), '22023');
  perform pg_temp.falla(format('select public.guardar_articulos(%L, %L)', pg_temp.neg(1), jsonb_build_array(jsonb_build_object('id', pg_temp.art(3), 'nombre', 'Goma', 'dueno', 1))), '22023');
  assert public.mis_negocios() -> 'filas' -> 0 -> 'articulos' = r, 'nada a medias';

  -- El tope impide añadir, no borra.
  perform pg_temp.ajusta('{"neg_productos": 1}');
  perform pg_temp.soy('d1');
  perform pg_temp.falla(format('select public.guardar_articulos(%L, %L)', pg_temp.neg(1), jsonb_build_array(jsonb_build_object('id', pg_temp.art(3), 'nombre', 'Goma')))
    , 'PT409', 'tope');
  perform public.guardar_articulos(pg_temp.neg(1), jsonb_build_array(jsonb_build_object('id', pg_temp.art(2), 'precio', 1900)));
  perform pg_temp.ajusta('{"neg_productos": 100}');

  -- De otro, ni se cambian ni se ven sin publicar.
  perform pg_temp.soy('c1');
  perform pg_temp.falla(format('select public.guardar_articulos(%L, ''[]'')', pg_temp.neg(1)), 'PT404');
  perform pg_temp.falla(format('select public.confirmar_precios(%L)', pg_temp.neg(1)), 'PT404');
  perform pg_temp.falla(format('select public.negocio_articulos(%L)', pg_temp.neg(1)), 'PT404');
  perform pg_temp.soy('d1');
  assert public.enviar_negocio(pg_temp.neg(1)) ->> 'estado' = 'por_revisar';
  assert pg_temp.decide(1, 'publicar') #> '{articulos,cuantos}' = '2';

  -- Control pone uno sin dueño, que no tiene por qué saber sus precios.
  assert public.control_guardar_negocio(pg_temp.neg(2), null, pg_temp.ficha('Ponchera del Mar', 'Ponchera', '50005502') || '{"lat": 10.02}') ->> 'estado' = 'por_revisar';
  perform pg_temp.decide(2, 'publicar');
end $$;

-- 4. El precio caduca: la gente deja de verlo y el dueño lo ve marcado, hasta que dice que sigue igual.
do $$
declare r jsonb;
begin
  perform pg_temp.base(format('update public.negocio_productos set precio_de = precio_de - 16 where id = %L', pg_temp.art(1)));
  perform pg_temp.soy('c1');
  r := public.negocio(pg_temp.neg(1)) -> 'articulos';
  assert r -> 'cuantos' = '2' and r -> 'filas' -> 0 = '{"nombre": "Coger un ponche"}' and r #> '{filas,1,precio}' = '1900', r::text;
  assert not public.negocio_articulos(pg_temp.neg(1)) -> 'filas' -> 0 ? 'precio';
  assert public.negocios_cerca(10, -140) #>> '{filas,0,articulo,nombre}' = 'Aceite de motor', 'en la lista, uno con precio';
  perform pg_temp.base(format('update public.negocio_productos set precio_de = precio_de + 1 where id = %L', pg_temp.art(1)));
  assert public.negocio(pg_temp.neg(1)) #> '{articulos,filas,0,precio}' = '200', 'el último día se ve';
  perform pg_temp.base(format('update public.negocio_productos set precio_de = precio_de - 1 where id = %L', pg_temp.art(1)));
  perform pg_temp.soy('d1');
  assert public.negocio_articulos(pg_temp.neg(1)) -> 'filas' -> 0 @> '{"precio": 200, "viejo": true}' and public.mis_negocios() #> '{filas,0,articulos,viejos}' = '1';
  assert public.confirmar_precios(pg_temp.neg(1)) = jsonb_build_object('cuantos', 2, 'precios', 2, 'hasta', pg_temp.hoy() + 15);
  perform pg_temp.soy('c1');
  assert public.negocio(pg_temp.neg(1)) #> '{articulos,filas,0,precio}' = '200';
  perform set_config('prueba.ficha', octet_length(public.negocio(pg_temp.neg(1))::text)::text, true);
end $$;

-- 5. Buscar: por distancia, por categoría, por nombre, por lo que vende y con faltas. Lo que no se ve no sale.
do $$
declare r jsonb;
begin
  perform pg_temp.base(format($q$insert into public.negocios (id, estado, nombre, categoria_id, otras, punto, telefono, publicado_en, descripcion) values
    (%L, 'publicado', 'Paladar Azul', %s, '{}', 'SRID=4326;POINT(-140 10.03)', '50005503', now(), 'Pizzas y jugos'),
    (%L, 'publicado', 'Taller Lejano', %s, '{%s}', 'SRID=4326;POINT(-140 10.1)', '50005504', now(), null),
    (%L, 'publicado', 'Otro Mundo', %s, '{}', 'SRID=4326;POINT(-140 10.9)', '50005505', now(), null)$q$,
    pg_temp.neg(3), pg_temp.cat('Comida'), pg_temp.neg(4), pg_temp.cat('Mecánico'), pg_temp.cat('Piezas'), pg_temp.neg(5), pg_temp.cat('Tienda')));
  perform pg_temp.base(format('insert into public.negocio_productos (negocio_id, id, nombre, precio, precio_de) values (%L, %L, ''Pan suave'', 50, %L), (%L, %L, ''Pantalón de trabajo'', null, null)',
    pg_temp.neg(3), pg_temp.art(1), pg_temp.hoy(), pg_temp.neg(4), pg_temp.art(1)));
  perform pg_temp.soy('c1');
  assert pg_temp.busca() = 'Ponchera Inventada, Ponchera del Mar, Paladar Azul', pg_temp.busca();
  assert pg_temp.busca(lejos => true) = 'Ponchera Inventada, Ponchera del Mar, Paladar Azul, Taller Lejano', 'más lejos';
  assert pg_temp.busca(null, 'Comida') = 'Paladar Azul' and pg_temp.busca(null, 'Piezas', true) = 'Taller Lejano' and pg_temp.busca(null, 'Tienda', true) is null;
  assert pg_temp.busca('paladar') = 'Paladar Azul' and pg_temp.busca('PALADÁR asul') = 'Paladar Azul' and pg_temp.busca('pisas') = 'Paladar Azul', 'nombre y descripción';
  assert pg_temp.busca('aceite') = 'Ponchera Inventada' and pg_temp.busca('aseite') = 'Ponchera Inventada' and pg_temp.busca('acite') = 'Ponchera Inventada', 'lo que vende';
  assert pg_temp.busca('ponchera') = 'Ponchera Inventada, Ponchera del Mar' and pg_temp.busca('mecanico', lejos => true) = 'Taller Lejano', 'la categoría';
  assert pg_temp.busca('pan', lejos => true) = 'Paladar Azul', 'pan no es pantalón: ' || coalesce(pg_temp.busca('pan', lejos => true), '');
  assert pg_temp.busca('batería de moto', lejos => true) is null and public.negocios_cerca(10, -140, null, 'helicóptero') = '{"filas": []}';
  assert public.negocios_cerca(10, -140, null, 'aceite') #> '{filas,0,articulo}' = jsonb_build_object('nombre', 'Aceite de motor', 'precio', 1900, 'de', pg_temp.hoy());
  assert pg_temp.busca('goma de moto', lejos => true) is null, 'con varias palabras no vale parecerse a media';
  assert pg_temp.busca('  ') = pg_temp.busca();
  r := public.negocios_cerca(10, -140) #> '{filas,0}';
  assert (select array_agg(k order by k) from jsonb_object_keys(r) k) = array['articulo', 'categoria', 'id', 'lat', 'lon', 'nombre'], r::text;

  perform pg_temp.falla('select public.negocios_cerca(null, -140)', '23514', 'sitio');
  perform pg_temp.falla('select public.negocios_cerca(95, -140)', '23514', 'sitio');
  perform pg_temp.falla('select public.negocios_cerca(10, -140, null, ''a'')', '23514', 'texto');
  perform pg_temp.falla('select public.negocios_cerca(10, -140, null, ''¡!'')', '23514', 'texto');
  perform pg_temp.falla('select public.negocios_cerca(10, -140, p_tras => ''{"id": 1}'')', '22023');

  -- Pausado, vencido o por revisar, no sale; lo propuesto, tampoco se encuentra hasta aprobarse.
  perform pg_temp.decide(3, 'pausar', 'Una prueba.');
  perform pg_temp.base(format('update public.negocios set hasta = now() - interval ''1 minute'' where id = %L', pg_temp.neg(2)));
  perform pg_temp.soy('d1');
  perform public.guardar_negocio(pg_temp.neg(1), '{"nombre": "Gomería Submarina"}');
  assert pg_temp.busca() = 'Ponchera Inventada' and pg_temp.busca('submarina') is null and pg_temp.busca('paladar') is null and pg_temp.busca('pan') is null;
  perform public.guardar_negocio(pg_temp.neg(1), '{"nombre": "Ponchera Inventada"}');
  perform pg_temp.decide(3, 'reanudar');
  assert pg_temp.decide(3, 'destacar') -> 'destacado' = 'true';
  perform pg_temp.soy('c1');
  assert public.negocios_cerca(10, -140) #> '{filas,1,destacado}' = 'true' and pg_temp.busca() = 'Ponchera Inventada, Paladar Azul', 'destacar no cambia el orden';

  -- Los km se cambian desde control.
  perform pg_temp.ajusta('{"neg_km": 1}');
  perform pg_temp.falla('select pg_temp.ajusta(''{"neg_km": 20}'')', '22023');
  perform pg_temp.soy('c1');
  assert pg_temp.busca() = 'Ponchera Inventada';
  perform pg_temp.ajusta('{"neg_km": 5}');
end $$;

-- 6. Visitas y llamadas: repetir no suma, y ni las del dueño ni las de hace mucho cuentan. El total no dice de quién.
do $$
declare lote jsonb := jsonb_build_array(jsonb_build_object('negocio', pg_temp.neg(1), 'que', 'visita', 'hace_s', 5), jsonb_build_object('negocio', pg_temp.neg(1), 'que', 'visita', 'hace_s', 9),
  jsonb_build_object('negocio', pg_temp.neg(1), 'que', 'llamada', 'hace_s', 1), jsonb_build_object('negocio', pg_temp.neg(99), 'que', 'visita', 'hace_s', 1),
  jsonb_build_object('negocio', pg_temp.neg(1), 'que', 'otra', 'hace_s', 1), jsonb_build_object('negocio', pg_temp.neg(1), 'que', 'visita', 'hace_s', 700000), '5', '{"negocio": "x"}');
begin
  perform pg_temp.base(format('update public.negocios set publicado_en = now() - interval ''20 days'' where id = %L', pg_temp.neg(1)));
  perform pg_temp.soy('c1');
  perform public.contar_negocios(lote);
  perform public.contar_negocios(lote);
  perform pg_temp.soy('d1');
  perform public.contar_negocios(lote);
  assert public.mis_negocios() #> '{filas,0,semana}' = '{"visitas": 1, "llamadas": 1}', public.mis_negocios()::text;
  perform pg_temp.soy('c2');
  perform public.contar_negocios(lote);
  perform public.contar_negocios(jsonb_build_array(jsonb_build_object('negocio', pg_temp.neg(1), 'que', 'visita', 'hace_s', 3 * 86400)));
  perform pg_temp.soy('d1');
  assert public.mis_negocios() #> '{filas,0,semana}' = '{"visitas": 3, "llamadas": 2}', public.mis_negocios()::text;
  assert pg_temp.cuantas('public.negocio_visitas') = 2, 'hoy y hace 3 días';
  perform pg_temp.falla('select public.contar_negocios(''{}'')', '22023');
  perform pg_temp.falla('select public.contar_negocios((select jsonb_agg(1) from generate_series(1, 51)))', '22023');
end $$;

-- 7. Denuncias: una sin mirar por persona, con tope al día. Las ve control con quién las mandó; el dueño, nada.
do $$
declare r jsonb; antes jsonb; ids uuid[];
begin
  perform pg_temp.soy('d1');
  antes := public.mis_negocios();
  perform pg_temp.falla(format('select public.denunciar_negocio(%L, %L, ''El precio no es ese'')', pg_temp.art(1), pg_temp.neg(1)), '23514', 'propio');
  perform pg_temp.soy('c1');
  perform pg_temp.falla(format('select public.denunciar_negocio(%L, %L, '' '')', pg_temp.art(1), pg_temp.neg(1)), '23514', 'motivo');
  perform pg_temp.falla(format('select public.denunciar_negocio(%L, %L, ''Otro'', repeat(''a'', 301))', pg_temp.art(1), pg_temp.neg(1)), '23514', 'nota');
  perform pg_temp.falla(format('select public.denunciar_negocio(%L, %L, ''Otro'')', pg_temp.art(1), pg_temp.neg(99)), 'PT404');
  perform public.denunciar_negocio(pg_temp.art(1), pg_temp.neg(1), 'El precio no es ese', E'Me cobraron\n300');
  perform public.denunciar_negocio(pg_temp.art(1), pg_temp.neg(1), 'El precio no es ese', E'Me cobraron\n300');
  perform public.denunciar_negocio(pg_temp.art(2), pg_temp.neg(1), 'El teléfono no sirve');
  perform pg_temp.soy('c2');
  perform public.denunciar_negocio(pg_temp.art(3), pg_temp.neg(1), 'Vende algo prohibido', 'Una nota');
  assert pg_temp.cuantas('public.negocio_denuncias') = 2;
  perform pg_temp.soy('d1');
  assert public.mis_negocios() = antes and pg_temp.novedades('d1', 'negocios') !~ 'denunc', 'el dueño no se entera';

  perform pg_temp.soy('ad');
  assert public.control_resumen() -> 'negocios' = '{"denunciados": 1}', (public.control_resumen() -> 'negocios')::text;
  r := public.control_negocios('{"estado": "denunciado"}');
  assert jsonb_array_length(r -> 'filas') = 1 and r #> '{filas,0,denuncias}' = '2' and r #> '{cuantos,denunciado}' = '1', r::text;
  r := public.control_negocio(pg_temp.neg(1)) -> 'denuncias';
  assert r -> 'cuantas' = '2' and r #>> '{filas,0,motivo}' = 'El teléfono no sirve' and r #>> '{filas,1,nota}' = 'Una nota' and r #>> '{filas,1,de,nombre}' = 'Persona c2', r::text;
  -- Se cierran las que se miraron; la que llega después espera.
  r := public.control_cerrar_denuncias(pg_temp.neg(1), array[pg_temp.art(1)]);
  assert r #> '{denuncias,cuantas}' = '1' and r #>> '{historial,0,que}' = 'denuncias';
  assert public.control_cerrar_denuncias(pg_temp.neg(1), array[pg_temp.art(1)]) = r, 'repetir contesta igual';
  assert not public.control_cerrar_denuncias(pg_temp.neg(1), array[pg_temp.art(3)]) ? 'denuncias';
  perform pg_temp.falla(format('select public.control_cerrar_denuncias(%L, ''{}'')', pg_temp.neg(99)), 'PT404');

  -- La misma ya mirada, si se repite el envío, no vuelve. Y el tope del día.
  perform pg_temp.ajusta('{"neg_denuncias_dia": 2}');
  perform pg_temp.soy('c1');
  perform public.denunciar_negocio(pg_temp.art(1), pg_temp.neg(1), 'El precio no es ese');
  assert pg_temp.cuantas('public.negocio_denuncias where resuelta_en is null') = 0;
  perform public.denunciar_negocio(pg_temp.art(4), pg_temp.neg(1), 'El precio no es ese');
  perform pg_temp.falla(format('select public.denunciar_negocio(%L, %L, ''Otro'')', pg_temp.art(5), pg_temp.neg(3)), 'PT409', 'muchas');
end $$;

-- 8. Vencer: se avisa una vez, y renovar vale desde ese día y también vencido. Nunca acorta.
do $$
declare r jsonb; hasta timestamptz;
begin
  perform pg_temp.base('delete from privado.novedades');
  perform pg_temp.base(format('update public.negocios set hasta = now() + interval ''8 days'' where id = %L', pg_temp.neg(1)));
  perform pg_temp.base('select privado.repasar_negocios()');
  assert pg_temp.novedades('d1', 'negocios') is null, 'aún no';
  hasta := (pg_temp.fila(1)).hasta;
  perform pg_temp.soy('d1');
  assert not public.renovar_negocio(pg_temp.neg(1)) ? 'renovar' and (pg_temp.fila(1)).hasta = hasta, 'antes de tiempo no cambia nada';
  perform pg_temp.base(format('update public.negocios set hasta = ''2027-01-05 12:00-05'' where id = %L', pg_temp.neg(1)));
  perform pg_temp.ajusta('{"neg_aviso_dias": 30}');
  if now() < '2027-01-05 12:00-05' then
    perform pg_temp.base('select privado.repasar_negocios(), privado.repasar_negocios()');
    assert pg_temp.novedades('d1', 'negocios') = '«Ponchera Inventada» deja de verse el 5 de enero. Si sigue abierto, renuévalo en «Mi negocio».', pg_temp.novedades('d1', 'negocios');
  end if;
  perform pg_temp.base('delete from privado.novedades');
  perform pg_temp.ajusta('{"neg_aviso_dias": 7}');
  perform pg_temp.base(format('update public.negocios set hasta = now() - interval ''40 days'' where id = %L', pg_temp.neg(1)));
  perform pg_temp.base('select privado.repasar_negocios(), privado.repasar_negocios()');
  assert pg_temp.novedades('d1', 'negocios') = '«Ponchera Inventada» ya no se ve. Si sigue abierto, renuévalo en «Mi negocio».', pg_temp.novedades('d1', 'negocios');
  perform pg_temp.soy('d1');
  assert public.mis_negocios() -> 'filas' -> 0 @> '{"estado": "vencido", "renovar": true}';
  r := public.renovar_negocio(pg_temp.neg(1));
  assert r ->> 'estado' = 'publicado' and not r ? 'renovar' and (r ->> 'hasta')::timestamptz > now() + interval '89 days' and public.renovar_negocio(pg_temp.neg(1)) = r, r::text;
  perform pg_temp.soy('c1');
  perform pg_temp.falla(format('select public.renovar_negocio(%L)', pg_temp.neg(1)), 'PT404');
  -- El que no tiene dueño lo renueva control.
  r := pg_temp.decide(2, 'renovar');
  assert r ->> 'estado' = 'publicado' and not r ? 'renovar' and r #>> '{historial,0,que}' = 'renovar' and pg_temp.decide(2, 'renovar') = r, r::text;
end $$;

-- 9. De 20 en 20 aunque algo cambie entre dos páginas: ni repetidos ni saltos. Con varios en el mismo sitio exacto.
reset role;
insert into public.negocios (id, estado, nombre, categoria_id, punto, publicado_en)
select pg_temp.neg(1000 + n), 'publicado', 'Puesto ' || n, pg_temp.cat('Comida'), extensions.st_setsrid(extensions.st_makepoint(-150, 10 + (n / 3) * 0.0005), 4326)::extensions.geography, now()
from generate_series(1, 50) n;
set local role authenticated;
do $$
declare r jsonb; tras jsonb; ids text[] := '{}'; vuelta integer := 0; que text;
begin
  foreach que in array array[null, 'puesto'] loop
    ids := '{}'; tras := null; vuelta := 0;
    loop
      perform pg_temp.soy('c1');
      r := public.negocios_cerca(10, -150, pg_temp.cat('Comida'), que, p_tras => tras);
      assert jsonb_array_length(r -> 'filas') <= 20;
      ids := ids || array(select x ->> 'id' from jsonb_array_elements(r -> 'filas') x);
      tras := r -> 'tras';
      exit when tras is null;
      vuelta := vuelta + 1;
      if vuelta = 1 then
        -- Se borra uno ya visto, el mismo en que se quedó, y aparece otro más cerca.
        perform pg_temp.base(format('update public.negocios set cerrado = true where id in (%L, %L)', ids[3], ids[20]));
        perform pg_temp.base(format('insert into public.negocios (id, estado, nombre, categoria_id, punto, publicado_en) values (%L, ''publicado'', ''Puesto nuevo'', %s, ''SRID=4326;POINT(-150 10)'', now())',
          pg_temp.neg(2000), pg_temp.cat('Comida')));
      end if;
    end loop;
    assert cardinality(ids) = 50 and (select count(distinct x) from unnest(ids) x) = 50, format('%s: %s', que, cardinality(ids));
    perform pg_temp.base(format('delete from public.negocios where id = %L', pg_temp.neg(2000)));
    perform pg_temp.base('update public.negocios set cerrado = false');
  end loop;
end $$;

-- 10. Contar como invitado: quien tiene un negocio puede poner un código, suma un día por cada uno que se ve y al llegar cuenta.
do $$
declare r jsonb; codigo text;
begin
  perform pg_temp.ajusta('{"encendida": true, "ref_dias_negocio": 3}', 'referidos');
  perform pg_temp.soy('a1');
  codigo := public.mis_referidos() ->> 'codigo';
  perform pg_temp.soy('c1');
  perform pg_temp.falla(format('select public.poner_codigo(%L)', codigo), '23514', 'rol');
  perform pg_temp.soy('d1');
  assert public.mis_referidos() ? 'poner_hasta', 'es nuevo desde que empezó su negocio';
  r := public.poner_codigo(codigo);
  assert r @> '{"estado": "apuntado", "dias": 3, "faltan_dias": 3}' and not r ?| array['viajes', 'faltan'] and (r ->> 'hasta')::timestamptz > now() + interval '62 days', r::text;
  perform pg_temp.base('select privado.repasar_negocios(), privado.repasar_negocios()');
  perform pg_temp.soy('a1');
  r := public.mis_referidos() #> '{filas,0}';
  assert r -> 'faltan_dias' = '2' and not r ? 'faltan', 'un día, uno: ' || r::text;
  -- Un día sin verse no suma.
  perform pg_temp.soy('d1');
  perform public.pausar_negocio(pg_temp.neg(1));
  perform pg_temp.base('update public.referidos set contado_dia = contado_dia - 1');
  perform pg_temp.base('select privado.repasar_negocios()');
  assert pg_temp.cuantas('public.referidos where viajes = 1') = 1;
  perform pg_temp.soy('d1');
  perform public.abrir_negocio(pg_temp.neg(1));
  perform pg_temp.base('select privado.repasar_negocios()');
  assert pg_temp.cuantas('public.referidos where viajes = 2 and estado = ''apuntado''') = 1;
  perform pg_temp.base('update public.referidos set contado_dia = contado_dia - 1');
  perform pg_temp.base('select privado.repasar_negocios()');
  assert pg_temp.cuantas('public.referidos where viajes = 3 and estado = ''cuenta''') = 1, (select 'no cuenta');
  assert pg_temp.novedades('a1', 'referidos') ~ '^Persona ya cuenta', pg_temp.novedades('a1', 'referidos');

  -- Con algo raro lo mira una persona.
  perform pg_temp.ajusta('{"ref_dias_negocio": 1}', 'referidos');
  perform pg_temp.soy('d2');
  perform public.guardar_negocio(pg_temp.neg(6), pg_temp.ficha('Taller Repetido', 'Mecánico', '50005501'));
  perform public.enviar_negocio(pg_temp.neg(6));
  perform public.poner_codigo(codigo);
  perform pg_temp.base('select privado.repasar_negocios()');
  assert pg_temp.cuantas('public.referidos where viajes = 0') = 1, 'sin publicar no suma';
  perform pg_temp.decide(6, 'publicar');
  perform pg_temp.base('select privado.repasar_negocios()');
  perform pg_temp.soy('ad');
  r := public.control_cuentas_por_decidir(null, true) -> 'filas' -> 0 -> 'referido';
  assert r @> '{"clase": "negocio", "dudas": ["negocio"]}', r::text;
end $$;
reset role;

-- 11. Borrar: se va todo lo suyo, repetirlo no falla y el de otro no se toca. Lo ya contado para quien invitó se queda.
do $$ begin
  assert exists (select 1 from public.negocio_productos where negocio_id = pg_temp.neg(1)) and exists (select 1 from public.negocio_visitas where negocio_id = pg_temp.neg(1))
    and exists (select 1 from public.negocio_denuncias where negocio_id = pg_temp.neg(1)) and exists (select 1 from privado.negocio_contados where negocio_id = pg_temp.neg(1));
end $$;
set local role authenticated;
do $$ begin
  perform pg_temp.soy('d2');
  perform public.borrar_negocio(pg_temp.neg(1));
  assert (pg_temp.fila(1)).id is not null, 'el de otro sigue';
  perform pg_temp.soy('d1');
  perform public.borrar_negocio(pg_temp.neg(1)), public.borrar_negocio(pg_temp.neg(1));
  assert public.mis_negocios() = '{"puede_otro": true, "filas": []}';
end $$;
reset role;
do $$
declare t text;
begin
  assert (pg_temp.fila(1)).id is null;
  foreach t in array array['public.negocio_productos', 'public.negocio_visitas', 'public.negocio_denuncias', 'privado.negocio_contados', 'privado.negocios_cambios'] loop
    assert pg_temp.cuantas(format('%s where negocio_id = %L', t, pg_temp.neg(1))) = 0, t;
  end loop;
  assert exists (select 1 from public.referidos where invitado_id = pg_temp.id('d1') and estado = 'cuenta');
end $$;

-- 12. La limpieza: lo de cada plazo y nada más, contado antes desde control.
delete from public.negocios;
insert into public.negocios (id, estado, nombre, publicado_en, enviado_en, hasta, cambiada_en)
select pg_temp.neg(x.n), x.estado, 'Viejo', case when x.estado = 'publicado' then now() - interval '3 years' end, case when x.estado = 'por_revisar' then now() end, x.hasta, x.cambiada
from (values (11, 'borrador', null, now() - interval '91 days'), (12, 'borrador', null, now() - interval '89 days'), (13, 'rechazado', null, now() - interval '91 days'),
  (14, 'por_revisar', null, now() - interval '91 days'), (15, 'publicado', now() - interval '13 months', now() - interval '2 years'),
  (16, 'publicado', now() - interval '11 months', now() - interval '2 years'), (17, 'publicado', null, now() - interval '2 years')) x(n, estado, hasta, cambiada);
insert into public.negocio_denuncias (id, negocio_id, usuario_id, motivo, en, resuelta_en, resuelta_por) values
  (pg_temp.art(21), pg_temp.neg(17), pg_temp.id('c1'), 'Otro', now() - interval '2 years', now() - interval '13 months', 'ad'),
  (pg_temp.art(22), pg_temp.neg(17), pg_temp.id('c1'), 'Otro', now() - interval '2 years', now() - interval '11 months', 'ad'),
  (pg_temp.art(23), pg_temp.neg(17), pg_temp.id('c1'), 'Otro', now() - interval '2 years', null, null);
insert into public.negocio_visitas (negocio_id, dia, visitas) values (pg_temp.neg(17), pg_temp.hoy() - 500, 1), (pg_temp.neg(17), pg_temp.hoy() - 300, 1);
insert into privado.negocio_contados (negocio_id, dia, que, marca) values (pg_temp.neg(17), pg_temp.hoy() - 9, 'visita', 'a'), (pg_temp.neg(17), pg_temp.hoy() - 7, 'visita', 'a');
do $$ begin
  perform pg_temp.soy('ad');
  assert public.control_vista_previa_limpieza() @> '{"lim_borradores_dias": 2, "lim_vencidos_meses": 1, "lim_denuncias_meses": 1, "lim_visitas_meses": 1}', public.control_vista_previa_limpieza()::text;
  assert public.control_vista_previa_limpieza('{"lim_vencidos_meses": 6}') = '{"lim_vencidos_meses": 2}';
  perform privado.olvidar_lo_demas(100000);
  perform privado.repasar_negocios();
  assert (select array_agg(right(x.id::text, 2) order by x.id) from public.negocios x) = '{12,14,16,17}', 'negocios';
  assert (select array_agg(right(x.id::text, 2) order by x.id) from public.negocio_denuncias x) = '{22,23}' and (select count(*) from public.negocio_visitas) = 1
    and (select count(*) from privado.negocio_contados) = 1;
  assert (select count(*) from cron.job where jobname = 'repasar-negocios') = 1;
end $$;

-- 13. Al borrar la cuenta de quien denunció, se va lo suyo.
delete from auth.users where id = pg_temp.id('c1');
do $$ begin assert not exists (select 1 from public.negocio_denuncias); end $$;

-- 14. Cuánto tarda y cuánto pesa con 5.000 negocios en una ciudad, 10 artículos cada uno.
delete from public.negocios;
insert into public.negocios (id, estado, nombre, categoria_id, punto, direccion, telefono, horario, publicado_en, hasta)
select pg_temp.neg(n), 'publicado', (array['Taller', 'Ponchera', 'Cafetería', 'Mipyme', 'Paladar'])[1 + n % 5] || ' ' || (array['Los Pinos', 'El Rápido', 'La Esquina', 'Azul'])[1 + n % 4] || ' ' || n,
  c.ids[1 + n % 7], extensions.st_setsrid(extensions.st_makepoint(-140 + (hashint4(n) % 9000) / 100000.0, 10 + (hashint4(n + 100000) % 9000) / 100000.0), 4326)::extensions.geography, 'Calle Inventada ' || n, '50000000',
  '[{"dias": [1, 2, 3, 4, 5, 6], "de": "08:00", "a": "18:00"}]', now(), now() + interval '90 days'
from generate_series(1, 5000) n cross join (select array_agg(id order by id) as ids from public.negocio_categorias) c;
insert into public.negocio_productos (negocio_id, id, nombre, precio, precio_de)
select pg_temp.neg(n), pg_temp.art(k), (array['Aceite de girasol', 'Refresco de cola', 'Coger un ponche', 'Ajuste de frenos', 'Pan suave', 'Jabón de lavar', 'Goma de moto', 'Pizza de queso', 'Cable eléctrico', 'Bujía'])[k]
  || case when (n + k) % 3 = 0 then '' else ' ' || (array['grande', 'chico', 'nuevo', 'del país'])[1 + (n + k) % 4] end, 100 + n, pg_temp.hoy()
from generate_series(1, 5000) n cross join generate_series(1, 10) k where k <> 9 or n % 1000 = 0;
analyze public.negocios;
analyze public.negocio_productos;
create function pg_temp.mide(que text, orden text) returns text language plpgsql as $$
declare t timestamptz; ms numeric[] := '{}'; r jsonb;
begin
  for i in 1..12 loop
    t := clock_timestamp();
    execute 'select ' || orden into r;
    ms := ms || round(1000 * extract(epoch from clock_timestamp() - t), 1);
  end loop;
  assert (select percentile_disc(0.5) within group (order by x) from unnest(ms) x) < 300, que || ' tarda demasiado: ' || ms::text;
  return format('  %s: %s ms (la peor de 12, %s), %s filas, %s bytes', que, (select percentile_disc(0.5) within group (order by x) from unnest(ms) x),
    (select max(x) from unnest(ms) x), jsonb_array_length(r -> 'filas'), octet_length(r::text));
end $$;
grant execute on function pg_temp.mide(text, text) to authenticated;
set local role authenticated;
select pg_temp.soy('d1') \g /dev/null
\pset tuples_only on
\pset format unaligned
select format('  bytes de una ficha con 2 artículos: %s', current_setting('prueba.ficha'));
select pg_temp.mide('cerca', 'public.negocios_cerca(10, -140)');
select pg_temp.mide('una categoría, más lejos', format('public.negocios_cerca(10, -140, %s, p_lejos => true)', pg_temp.cat('Comida')));
select pg_temp.mide('página 6', format('public.negocios_cerca(10, -140, p_tras => %L)', (
  with recursive p(n, r) as (select 1, public.negocios_cerca(10, -140) union all select n + 1, public.negocios_cerca(10, -140, p_tras => r -> 'tras') from p where n < 5)
  select r ->> 'tras' from p where n = 5)));
select pg_temp.mide('«aceite», lo tienen todos', 'public.negocios_cerca(10, -140, null, ''aseite'')');
select pg_temp.mide('«cable», lo tienen 5', 'public.negocios_cerca(10, -140, null, ''cable'', true)');
select pg_temp.mide('«pan», palabra corta', 'public.negocios_cerca(10, -140, null, ''pan'')');
select pg_temp.mide('nadie lo tiene, más lejos', 'public.negocios_cerca(10, -140, null, ''helicóptero'', true)');
reset role;
explain (analyze, costs on, timing on) select a.negocio_id from public.negocio_productos a where a.busca operator(extensions.%>) 'kable';
set enable_seqscan = off;
explain (analyze) select a.negocio_id from public.negocio_productos a where a.busca operator(extensions.%>) 'kable';

rollback;
\echo '✔ 55 buscar negocios'
