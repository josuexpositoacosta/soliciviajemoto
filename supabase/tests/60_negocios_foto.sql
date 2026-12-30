-- Pruebas de la foto de un negocio (8F5): quién la pone y quién la ve, su límite, la revisión, repetir, y que no quede ninguna suelta.
-- Nombres, teléfonos y sitios inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

-- d1 y d2 tienen negocios (cliente y conductor) · c1 solo mira · ad administra
create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-000000600' || lpad(quien, 3, '0'))::uuid $$;
create function pg_temp.neg(n integer) returns uuid language sql as $$ select ('00000000-0000-0000-0000-000000601' || lpad(n::text, 3, '0'))::uuid $$;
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
create function pg_temp.ficha(el_nombre text, la_categoria text) returns jsonb language sql as $$
  select jsonb_build_object('nombre', el_nombre, 'categoria', pg_temp.cat(la_categoria), 'lat', 22.4061234, 'lon', -79.9641234, 'direccion', 'Calle Inventada 320',
    'ciudad', 'Negocilandia', 'telefono', '+53 5000 6001', 'whatsapp', '5000 6001', 'horario', '[{"dias": [1, 2, 3, 4, 5, 6], "de": "08:00", "a": "18:00"}]'::jsonb);
$$;
-- Un JPEG de mentira de ese tamaño: con la cabecera de verdad, que es lo que mira la base, y otro trozo delante. Mide 1024 × 768 si no se dice otra cosa.
create function pg_temp.jpg(bytes integer, relleno text default 'a', cabecera text default 'ffe000046161ffffc000110803000400') returns text language sql as $$
  select translate(encode(decode('ffd8' || cabecera, 'hex') || convert_to(repeat(relleno, bytes - 2 - length(cabecera) / 2), 'UTF8'), 'base64'), E'\n', '');
$$;
create function pg_temp.foto(n integer) returns uuid language sql as $$ select ('00000000-0000-0000-0000-000000602' || lpad(n::text, 3, '0'))::uuid $$;
-- Las guardadas de un negocio, por su número.
create function pg_temp.hay(n integer) returns text language sql security definer as $$
  select coalesce(string_agg(ltrim(right(f.id::text, 3), '0'), ',' order by f.id), '') from privado.negocio_fotos f where f.negocio_id = pg_temp.neg(n);
$$;
create function pg_temp.sube(negocio integer, foto integer, jpg text default pg_temp.jpg(5000)) returns jsonb language sql as $$
  select public.subir_foto_negocio(pg_temp.neg(negocio), pg_temp.foto(foto), jpg);
$$;
create function pg_temp.ve(negocio integer, foto integer) returns boolean language plpgsql as $$
begin
  return public.foto_negocio(pg_temp.neg(negocio), pg_temp.foto(foto)) is not null;
exception when sqlstate 'PT404' then
  return false;
end $$;
-- La quita control, con la marca de ahora.
create function pg_temp.quita(n integer, motivo text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  return public.control_quitar_foto_negocio(pg_temp.neg(n), (public.control_negocio(pg_temp.neg(n)) ->> 'cambiada_en')::timestamptz, motivo);
end $$;
-- Los avisos de d1 que hablan de una foto quitada.
create function pg_temp.avisos() returns text[] language sql security definer as $$
  select coalesce(array_agg(x.texto order by x.id), '{}') from privado.novedades x
  where x.usuario_id = pg_temp.id('d1') and x.app = 'viajes' and x.tipo = 'negocios' and x.texto like 'Quitamos la foto%';
$$;
create function pg_temp.mio() returns jsonb language sql as $$ select public.mis_negocios() -> 'filas' -> 0 $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

insert into auth.users (id, email) select pg_temp.id(s), 'foto-' || s || '@prueba.test' from unnest(array['d1', 'd2', 'c1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Persona ' || s, case when s = 'd2' then 'conductor' else 'cliente' end::public.rol_usuario, 'Negocilandia', '+53 5 960 00' || lpad(n::text, 2, '0'), s = 'd2'
from unnest(array['d1', 'd2', 'c1', 'ad']) with ordinality t(s, n);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values (pg_temp.id('d2'), 'moto', 'Suzuki', 'P960001', 'Roja');
insert into public.dispositivos (usuario_id, instalacion_id, modelo, version_app)
select pg_temp.id(s), 'foto-tel-' || s, 'Redmi', '0.4.0' from unnest(array['d1', 'd2', 'c1']) s;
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

-- 1. Apagada no contesta, las tablas no se leen y lo de control es de control.
do $$
declare
  orden text;
  de_la_app constant text[] := array[format('subir_foto_negocio(%L, %L, ''x'')', pg_temp.neg(1), pg_temp.foto(1)), format('foto_negocio(%L, %L)', pg_temp.neg(1), pg_temp.foto(1))];
  de_control constant text := format('control_foto_negocio(%L, %L)', pg_temp.neg(1), pg_temp.foto(1));
begin
  perform pg_temp.soy('d1');
  foreach orden in array de_la_app loop perform pg_temp.falla('select public.' || orden, 'PT410', 'negocios'); end loop;
  perform pg_temp.falla('select public.' || de_control, '42501');
  foreach orden in array array['privado.negocio_fotos', 'privado.negocio_fotos_dia'] loop perform pg_temp.falla('select * from ' || orden, '42501'); end loop;
  set local role anon;
  foreach orden in array de_la_app || de_control loop perform pg_temp.falla('select public.' || orden, '42501'); end loop;
  set local role authenticated;
  perform pg_temp.ajusta('{"encendida": true}');
end $$;

-- 2. Solo en el suyo, solo un JPEG, hasta 60 KB y sin datos de dónde se tomó. Lo que no vale no deja nada.
do $$
declare r jsonb; marca timestamptz;
begin
  perform pg_temp.soy('d1');
  assert public.negocio_listas() -> 'foto' = 'true';
  perform pg_temp.falla('select pg_temp.sube(1, 1)', 'PT404');
  perform public.guardar_negocio(pg_temp.neg(1), pg_temp.ficha('Taller Inventado', 'Mecánico'));
  perform pg_temp.soy('d2');
  perform pg_temp.falla('select pg_temp.sube(1, 1)', 'PT404');
  perform pg_temp.soy('d1');
  perform pg_temp.falla('select pg_temp.sube(1, 1, pg_temp.jpg(61441))', '23514', 'foto');
  perform pg_temp.falla('select pg_temp.sube(1, 1, pg_temp.jpg(200000))', '23514', 'foto');
  perform pg_temp.falla('select pg_temp.sube(1, 1, encode(convert_to(repeat(''<svg>'', 100), ''UTF8''), ''base64''))', '23514', 'foto');
  perform pg_temp.falla('select pg_temp.sube(1, 1, ''esto no es base64'')', '23514', 'foto');
  perform pg_temp.falla('select pg_temp.sube(1, 1, '''')', '23514', 'foto');
  perform pg_temp.falla('select pg_temp.sube(1, 1, null)', '22023', 'foto');
  -- Con las medidas bien, lo que falla son los datos de dónde se tomó.
  perform pg_temp.falla($q$select pg_temp.sube(1, 1, pg_temp.jpg(500, 'a', 'ffe100104578696600006161616161616161' || 'ffc000110803000400'))$q$, '23514', 'foto');
  -- Medidas enormes, cero, sin medidas o una cabecera que se sale.
  perform pg_temp.falla($q$select pg_temp.sube(1, 1, pg_temp.jpg(500, 'a', 'ffc0001108ffffffff'))$q$, '23514', 'foto');
  perform pg_temp.falla($q$select pg_temp.sube(1, 1, pg_temp.jpg(500, 'a', 'ffc200110803000401'))$q$, '23514', 'foto');
  perform pg_temp.falla($q$select pg_temp.sube(1, 1, pg_temp.jpg(500, 'a', 'ffc000110800000400'))$q$, '23514', 'foto');
  perform pg_temp.falla($q$select pg_temp.sube(1, 1, pg_temp.jpg(500, 'a', 'ffdb'))$q$, '23514', 'foto');
  perform pg_temp.falla($q$select pg_temp.sube(1, 1, pg_temp.jpg(500, 'a', 'ffe0ffff'))$q$, '23514', 'foto');
  assert pg_temp.hay(1) = '';
  r := pg_temp.sube(1, 1, pg_temp.jpg(61440));
  assert r ->> 'foto' = pg_temp.foto(1)::text and r ->> 'estado' = 'borrador' and pg_temp.hay(1) = '1', r::text;
  assert public.foto_negocio(pg_temp.neg(1), pg_temp.foto(1)) = pg_temp.jpg(61440), 'vuelve igual que se mandó';
  marca := (pg_temp.fila(1)).cambiada_en;
  assert pg_temp.sube(1, 1) = r and (pg_temp.fila(1)).cambiada_en = marca, 'repetirla no cambia nada';
  -- Una que no está no se puede poner a mano.
  perform pg_temp.falla(format('select public.guardar_negocio(%L, %L)', pg_temp.neg(1), jsonb_build_object('foto', pg_temp.foto(9))), '22023', 'foto');
end $$;

-- 3. La que aún no se aprobó, solo su dueño y control. Cambiarla antes de publicar quita la de antes.
do $$
begin
  perform pg_temp.soy('d1');
  perform pg_temp.sube(1, 2);
  assert pg_temp.hay(1) = '2' and pg_temp.ve(1, 2) and not pg_temp.ve(1, 1);
  perform public.enviar_negocio(pg_temp.neg(1));
  perform pg_temp.soy('c1');
  assert not pg_temp.ve(1, 2), 'por revisar no la ve otro';
  perform pg_temp.falla(format('select public.control_foto_negocio(%L, %L)', pg_temp.neg(1), pg_temp.foto(2)), '42501');
  perform pg_temp.soy('ad');
  assert public.control_negocio(pg_temp.neg(1)) -> 'datos' ->> 'foto' = pg_temp.foto(2)::text;
  assert public.control_foto_negocio(pg_temp.neg(1), pg_temp.foto(2)) = pg_temp.jpg(5000);
  perform pg_temp.falla(format('select public.control_foto_negocio(%L, %L)', pg_temp.neg(1), pg_temp.foto(1)), 'PT404', 'foto');
  -- Si la cambia mientras se mira, no se aprueba sin verla.
  perform pg_temp.base(format('update public.negocios set cambiada_en = now() - interval ''1 minute'' where id = %L', pg_temp.neg(1)));
  perform pg_temp.soy('d1');
  perform pg_temp.sube(1, 3);
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select public.control_negocio_decidir(%L, now() - interval ''1 minute'', ''publicar'')', pg_temp.neg(1)), 'PT409', 'cambio');
  perform pg_temp.decide(1, 'publicar');
  perform pg_temp.soy('c1');
  assert public.negocio(pg_temp.neg(1)) ->> 'foto' = pg_temp.foto(3)::text and pg_temp.ve(1, 3);
  assert not public.negocios_cerca(22.4061, -79.9641)::text like '%foto%', 'en la lista no viaja';
end $$;

-- 4. Publicado: cambiarla se manda a revisar sola y mientras se ve la de antes. Rechazada, otra la sustituye; aprobada, se va la vieja.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('d1');
  r := pg_temp.sube(1, 4);
  assert r ->> 'cambios' = 'por_revisar' and r ->> 'foto' = pg_temp.foto(4)::text and pg_temp.hay(1) = '3,4', r::text;
  perform pg_temp.soy('c1');
  assert public.negocio(pg_temp.neg(1)) ->> 'foto' = pg_temp.foto(3)::text and pg_temp.ve(1, 3) and not pg_temp.ve(1, 4);
  perform pg_temp.soy('ad');
  assert public.control_negocio(pg_temp.neg(1)) -> 'antes' = jsonb_build_object('foto', pg_temp.foto(3)), 'control ve las dos';
  perform pg_temp.decide(1, 'rechazar', 'No se ve el negocio.');
  perform pg_temp.soy('d1');
  assert pg_temp.hay(1) = '3,4' and pg_temp.ve(1, 4) and public.mis_negocios() -> 'filas' -> 0 ->> 'cambios' = 'rechazados';
  r := pg_temp.sube(1, 5);
  assert r ->> 'cambios' = 'por_revisar' and pg_temp.hay(1) = '3,5', 'la rechazada no se queda';
  -- Con otro cambio a la vez, los dos.
  perform public.guardar_negocio(pg_temp.neg(1), '{"nombre": "Taller Nuevo"}');
  perform pg_temp.decide(1, 'publicar');
  perform pg_temp.soy('c1');
  assert pg_temp.hay(1) = '5' and pg_temp.ve(1, 5) and public.negocio(pg_temp.neg(1)) ->> 'nombre' = 'Taller Nuevo';
end $$;

-- 5. Apagadas: no se ven ni se suben, no se borran, y control sigue viendo lo que aprueba.
do $$
begin
  perform pg_temp.ajusta('{"neg_foto": false}');
  assert public.control_foto_negocio(pg_temp.neg(1), pg_temp.foto(5)) is not null and public.control_negocio(pg_temp.neg(1)) -> 'datos' ? 'foto';
  perform pg_temp.soy('c1');
  assert public.negocio_listas() -> 'foto' = 'false' and not public.negocio(pg_temp.neg(1)) ? 'foto' and not pg_temp.ve(1, 5);
  perform pg_temp.soy('d1');
  assert not public.mis_negocios() -> 'filas' -> 0 ? 'foto' and not pg_temp.ve(1, 5);
  perform pg_temp.falla('select pg_temp.sube(1, 6)', 'PT409', 'foto');
  perform public.guardar_negocio(pg_temp.neg(1), '{"telefono": "50006002"}');
  perform pg_temp.ajusta('{"neg_foto": true}');
  perform pg_temp.soy('c1');
  assert pg_temp.ve(1, 5) and pg_temp.hay(1) = '5';
  -- En pausa solo la ve su dueño.
  perform pg_temp.decide(1, 'pausar', 'Prueba');
  perform pg_temp.soy('c1');
  assert not pg_temp.ve(1, 5);
  perform pg_temp.decide(1, 'reanudar');
end $$;

-- 6. Quitarla vale al momento, también la que esperaba, y no toca los demás cambios.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('d1');
  perform pg_temp.sube(1, 6);
  perform public.guardar_negocio(pg_temp.neg(1), '{"nombre": "Taller Tercero"}');
  r := public.guardar_negocio(pg_temp.neg(1), '{"foto": null}');
  assert pg_temp.hay(1) = '' and not r ? 'foto' and r ->> 'cambios' = 'por_revisar' and r ->> 'nombre' = 'Taller Tercero', r::text;
  perform pg_temp.soy('c1');
  assert not public.negocio(pg_temp.neg(1)) ? 'foto';
  perform pg_temp.soy('d1');
  perform public.guardar_negocio(pg_temp.neg(1), '{"nombre": "Taller Nuevo"}');
  -- Una sola foto esperando, y se quita: no queda nada por revisar.
  perform pg_temp.sube(1, 7);
  r := public.guardar_negocio(pg_temp.neg(1), '{"foto": null}');
  assert not r ? 'cambios' and pg_temp.hay(1) = '', r::text;
end $$;

-- 7. La quita control: con motivo, se borra de verdad, sigue publicado sin revisión y su dueño lo lee hasta que pone otra.
do $$
declare r jsonb; marca timestamptz;
begin
  perform pg_temp.base('delete from privado.negocio_fotos_dia');
  perform pg_temp.soy('d1');
  perform pg_temp.falla(format('select public.control_quitar_foto_negocio(%L, now(), ''No.'')', pg_temp.neg(1)), '42501');
  set local role anon;
  perform pg_temp.falla(format('select public.control_quitar_foto_negocio(%L, now(), ''No.'')', pg_temp.neg(1)), '42501');
  set local role authenticated;
  perform pg_temp.sube(1, 41);
  perform pg_temp.decide(1, 'publicar');
  perform pg_temp.falla('select pg_temp.quita(1, ''  '')', '22023', 'motivo');
  perform pg_temp.falla('select pg_temp.quita(1, null)', '22023', 'motivo');
  perform pg_temp.falla('select pg_temp.quita(1, repeat(''x'', 81))', '22023', 'motivo');
  perform pg_temp.falla(format('select public.control_quitar_foto_negocio(%L, now() - interval ''1 day'', ''No.'')', pg_temp.neg(1)), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_quitar_foto_negocio(%L, null, ''No.'')', pg_temp.neg(1)), 'PT409', 'cambio');
  assert pg_temp.hay(1) = '41' and pg_temp.avisos() = '{}', 'lo que falla no quita ni avisa';

  r := pg_temp.quita(1, ' La foto no es del negocio. ');
  assert pg_temp.hay(1) = '' and not r -> 'datos' ? 'foto' and r ->> 'estado' = 'publicado' and not r ? 'enviado_en', r::text;
  assert r -> 'historial' -> 0 ->> 'que' = 'quitar_foto' and r -> 'historial' -> 0 ->> 'motivo' = 'La foto no es del negocio.'
     and r -> 'historial' -> 0 ->> 'por' = 'ad@prueba.test', r::text;
  assert pg_temp.avisos() = array['Quitamos la foto de «Taller Nuevo»: La foto no es del negocio.'], pg_temp.avisos()::text;
  -- Repetirla, también con la marca de antes: ni falla ni avisa dos veces.
  marca := (pg_temp.fila(1)).cambiada_en;
  perform pg_temp.quita(1, 'Otro motivo');
  perform public.control_quitar_foto_negocio(pg_temp.neg(1), now() - interval '1 day', 'Otro motivo');
  assert (pg_temp.fila(1)).cambiada_en = marca and cardinality(pg_temp.avisos()) = 1;
  perform pg_temp.soy('c1');
  assert public.negocio(pg_temp.neg(1)) ->> 'nombre' = 'Taller Nuevo' and not public.negocio(pg_temp.neg(1))::text like '%foto%', 'la gente no lee el motivo';
  perform pg_temp.soy('d1');
  assert pg_temp.mio() ->> 'foto_motivo' = 'La foto no es del negocio.' and pg_temp.mio() ->> 'estado' = 'publicado' and not pg_temp.mio() ? 'cambios';
  -- Cambiar otra cosa no lo quita; con las fotos apagadas no sale.
  assert public.guardar_negocio(pg_temp.neg(1), '{"telefono": "50006003"}') ? 'foto_motivo';
  perform pg_temp.ajusta('{"neg_foto": false}');
  perform pg_temp.soy('d1');
  assert not pg_temp.mio() ? 'foto_motivo';
  perform pg_temp.ajusta('{"neg_foto": true}');
  perform pg_temp.soy('d1');
  r := pg_temp.sube(1, 42);
  assert not r ? 'foto_motivo' and r ->> 'cambios' = 'por_revisar' and (pg_temp.fila(1)).foto_motivo is null, 'al poner otra desaparece';

  -- La que se ve y la que espera, las dos. Lo demás que esperaba sigue esperando.
  perform pg_temp.decide(1, 'publicar');
  perform pg_temp.soy('d1');
  perform pg_temp.sube(1, 43);
  perform public.guardar_negocio(pg_temp.neg(1), '{"nombre": "Taller Cuarto"}');
  assert pg_temp.hay(1) = '42,43';
  r := pg_temp.quita(1, 'No.');
  assert pg_temp.hay(1) = '' and r ? 'enviado_en' and r -> 'antes' = '{"nombre": "Taller Nuevo"}' and r -> 'datos' ->> 'nombre' = 'Taller Cuarto', r::text;
  perform pg_temp.soy('d1');
  assert pg_temp.mio() ->> 'cambios' = 'por_revisar' and pg_temp.mio() ->> 'foto_motivo' = 'No.';
  perform public.guardar_negocio(pg_temp.neg(1), '{"nombre": "Taller Nuevo"}');

  -- Si solo esperaba la foto, y rechazada, no queda nada pendiente ni su motivo.
  perform pg_temp.sube(1, 44);
  perform pg_temp.decide(1, 'rechazar', 'No se ve.');
  r := pg_temp.quita(1, 'No.');
  assert pg_temp.hay(1) = '' and not r ? 'antes' and not r ? 'enviado_en' and not r ? 'motivo' and r ->> 'estado' = 'publicado', r::text;

  -- Uno nuevo, sin publicar: sigue esperando.
  perform pg_temp.soy('d2');
  perform public.guardar_negocio(pg_temp.neg(3), pg_temp.ficha('Ponchera Inventada', 'Ponchera'));
  perform pg_temp.sube(3, 45);
  perform public.enviar_negocio(pg_temp.neg(3));
  r := pg_temp.quita(3, 'No.');
  assert pg_temp.hay(3) = '' and r ->> 'estado' = 'por_revisar' and r ? 'enviado_en', r::text;
  -- Sin dueño no hay a quién decírselo.
  perform pg_temp.base(format('update public.negocios set dueno_id = null, foto_motivo = null, foto = %L where id = %L', pg_temp.foto(46), pg_temp.neg(3)));
  perform pg_temp.quita(3, 'No.');
  assert (pg_temp.fila(3)).foto is null and (pg_temp.fila(3)).foto_motivo is null;
  perform pg_temp.base(format('delete from public.negocios where id = %L', pg_temp.neg(3)));
end $$;

-- 8. Nadie llena la base: como mucho dos por negocio y un tope al día, que no se salta borrando el negocio.
do $$
declare i integer;
begin
  perform pg_temp.base('delete from privado.negocio_fotos_dia');
  perform pg_temp.ajusta('{"neg_fotos_dia": 3}');
  perform pg_temp.soy('d1');
  for i in 11..13 loop perform pg_temp.sube(1, i); end loop;
  assert pg_temp.hay(1) = '13';
  perform pg_temp.sube(1, 13);
  perform pg_temp.falla('select pg_temp.sube(1, 14)', 'PT409', 'muchas');
  assert pg_temp.hay(1) = '13';
  perform public.borrar_negocio(pg_temp.neg(1));
  assert pg_temp.hay(1) = '', 'se va con el negocio';
  perform public.guardar_negocio(pg_temp.neg(2), pg_temp.ficha('Otro Taller', 'Mecánico'));
  perform pg_temp.falla('select pg_temp.sube(2, 15)', 'PT409', 'muchas');
  perform pg_temp.base('update privado.negocio_fotos_dia set dia = dia - 1');
  perform pg_temp.sube(2, 15);
  assert pg_temp.hay(2) = '15', 'mañana, otra vez';
end $$;
reset role;

-- 9. La limpieza se lleva la de un borrador viejo y la de un cambio rechazado que se quedó así; la que se ve y la que espera, no.
insert into public.negocios (id, dueno_id, estado, nombre, publicado_en, enviado_en, foto, propuesta, motivo, cambiada_en)
select pg_temp.neg(x.n), pg_temp.id('d2'), x.estado, 'Viejo', case when x.estado = 'publicado' then now() end, x.enviado, pg_temp.foto(x.n), x.propuesta, x.motivo, now() - interval '91 days'
from (values (21, 'borrador', null::timestamptz, null::jsonb, null), (22, 'publicado', null, jsonb_build_object('foto', pg_temp.foto(32)), 'No'),
  (23, 'publicado', null, jsonb_build_object('foto', pg_temp.foto(33), 'nombre', 'Nuevo'), 'No'),
  (24, 'publicado', now(), jsonb_build_object('foto', pg_temp.foto(34)), null)) x(n, estado, enviado, propuesta, motivo);
insert into privado.negocio_fotos (negocio_id, id, jpg)
select pg_temp.neg(n), pg_temp.foto(f), decode(pg_temp.jpg(200), 'base64') from (values (21, 21), (22, 22), (22, 32), (23, 23), (23, 33), (24, 24), (24, 34)) x(n, f);
do $$ begin
  perform privado.olvidar_lo_demas(100000);
  assert not exists (select 1 from public.negocios where id = pg_temp.neg(21)) and pg_temp.hay(21) = '';
  assert pg_temp.hay(22) = '22' and (pg_temp.fila(22)).propuesta is null and (pg_temp.fila(22)).motivo is null;
  assert pg_temp.hay(23) = '23' and (pg_temp.fila(23)).propuesta = '{"nombre": "Nuevo"}' and (pg_temp.fila(23)).motivo = 'No';
  assert pg_temp.hay(24) = '24,34';
end $$;

-- 10. Al borrar la cuenta, todas las suyas y su cuenta del día.
delete from auth.users where id in (pg_temp.id('d1'), pg_temp.id('d2'));
do $$ begin
  assert not exists (select 1 from privado.negocio_fotos) and not exists (select 1 from privado.negocio_fotos_dia);
end $$;
rollback;
\echo '✔ 60 foto de un negocio'
