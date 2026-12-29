-- Pruebas de «cerca del premio» (8D8) y de quien pidió ayuda y sigue solo (8E5), en control. Datos inventados. simultaneas.sh la pasa también.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(n integer) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000510' || lpad(n::text, 2, '0'))::uuid $$;
create function pg_temp.aux(n integer) returns uuid language sql as $$ select ('51000000-0000-0000-0000-0000000000' || lpad(n::text, 2, '0'))::uuid $$;
create function pg_temp.soy(admin boolean) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(case when admin then 32 else 1 end), 'role', 'authenticated')
    || case when admin then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;

-- Del 1 al 30, conductores; 31, cliente; 32, administrador. Se deshace todo al final.
delete from public.auxilios;
delete from public.referidos;
insert into auth.users (id, email) select pg_temp.id(n), 'prueba-0510-' || n || '@prueba.test' from generate_series(1, 32) n;
insert into public.perfiles (id, nombre, rol, ciudad, telefono)
select pg_temp.id(n), 'Cerca' || n, case when n <= 30 then 'conductor' else 'cliente' end::public.rol_usuario, 'Cercalandia', '+53 5 951 00' || lpad(n::text, 2, '0')
from generate_series(1, 32) n;
insert into public.licencias (usuario_id, desde, hasta) select pg_temp.id(n), now(), now() + interval '30 days' from generate_series(1, 32) n on conflict do nothing;
-- La 6 aún no es conductora del todo.
update public.licencias l set conductor_desde = case when n <> 6 then now() - interval '9 days' end from generate_series(1, 31) n where l.usuario_id = pg_temp.id(n);

create function pg_temp.trae(quien integer, cuantos integer, el_estado text default 'cuenta', el_premio uuid default null) returns void language sql as $$
  insert into public.referidos (invita_id, clase, estado, viajes_meta, puesto_en, hasta, contado_en, premio_id)
  select pg_temp.id(quien), 'conductor', el_estado, 5, now() - interval '1 day', now() + interval '59 days', now(), el_premio from generate_series(1, cuantos);
$$;
create function pg_temp.ajusta(cambios jsonb) returns void language sql as $$ update public.funciones set valores = cambios where clave = 'referidos' $$;
-- «quién lleva/meta», en su orden.
create function pg_temp.cerca() returns text language sql as $$
  select string_agg(concat(substr(x ->> 'nombre', 6), ' ', x ->> 'lleva', '/', x ->> 'meta'), ', ' order by n)
  from jsonb_array_elements(public.control_referidos() -> 'cerca') with ordinality y(x, n);
$$;
-- Todos los que salen, y solo ellos, ven en «Invitar» que les falta eso.
create function pg_temp.cuadra() returns boolean language sql as $$
  select coalesce(jsonb_object_agg(x ->> 'id', (x ->> 'meta')::integer - (x ->> 'lleva')::integer), '{}') = (
    select coalesce(jsonb_object_agg(pg_temp.id(n), m.faltan), '{}')
    from generate_series(1, 31) n cross join lateral (select (privado.mis_premios(pg_temp.id(n)) #>> '{gana,faltan}')::integer as faltan) m
    where m.faltan in (1, 2) and exists (select 1 from public.referidos r where r.invita_id = pg_temp.id(n) and r.estado = 'cuenta' and r.premio_id is null))
  from jsonb_array_elements(coalesce(public.control_referidos() -> 'cerca', '[]')) x;
$$;

-- 1. Cerca del premio: a quien le faltan 1 o 2, primero a quien menos.
do $$
declare r jsonb; el_premio uuid;
begin
  perform pg_temp.soy(true), pg_temp.ajusta('{}');
  assert not public.control_referidos() ? 'cerca', 'sin nadie, no viaja';
  perform pg_temp.trae(1, 8), pg_temp.trae(2, 9), pg_temp.trae(3, 7);
  -- El 4 ya lo ganó; el 5 lleva 9, y más que no cuentan; la 6 y el 31 no pueden ganar; el 7 ya llegó y se le apunta en minutos.
  insert into privado.premios (usuario_id, numero, dias, invitados) values (pg_temp.id(4), 1, 30, 10) returning id into el_premio;
  perform pg_temp.trae(4, 10, 'cuenta', el_premio), pg_temp.trae(4, 9), pg_temp.trae(5, 9), pg_temp.trae(5, 3, 'apuntado'), pg_temp.trae(5, 1, 'por_revisar'),
    pg_temp.trae(6, 9), pg_temp.trae(31, 9), pg_temp.trae(7, 10);
  assert pg_temp.cerca() = '2 9/10, 5 9/10, 1 8/10' and pg_temp.cuadra(), pg_temp.cerca();
  r := public.control_referidos();
  assert r #> '{cerca,0}' = jsonb_build_object('id', pg_temp.id(2), 'nombre', 'Cerca2', 'lleva', 9, 'meta', 10), 'sin teléfono ni nada más: ' || r::text;
  assert r ->> 'cuantos' = '8' and jsonb_array_length(r -> 'filas') = 8, 'lo de antes, igual';
  assert not public.control_referidos(jsonb_build_object('invita', pg_temp.id(2))) ? 'cerca';
  -- En «Invitar», lo de siempre.
  assert privado.mis_premios(pg_temp.id(20)) #> '{gana}' = '{"meta": 10, "dias": 30, "faltan": 10}' and privado.mis_premios(pg_temp.id(7)) #>> '{gana,faltan}' = '0'
    and privado.mis_premios(pg_temp.id(4)) -> 'gana' = '{"meta": 10, "dias": 30}' and privado.mis_premios(pg_temp.id(6)) is null;
  -- Si se repite, el 4 lleva los de después del premio.
  perform pg_temp.ajusta('{"ref_repetir": true}');
  assert pg_temp.cerca() = '2 9/10, 4 9/10, 5 9/10, 1 8/10' and pg_temp.cuadra(), pg_temp.cerca();
  -- Con otra meta, otros.
  perform pg_temp.ajusta('{"ref_meta": 9}');
  assert pg_temp.cerca() = '1 8/9, 3 7/9' and pg_temp.cuadra(), pg_temp.cerca();
  -- 20 como mucho, y solo en la primera página.
  perform pg_temp.ajusta('{}'), pg_temp.trae(n, 9) from generate_series(8, 30) n;
  r := public.control_referidos();
  assert jsonb_array_length(r -> 'cerca') = 20 and pg_temp.cerca() !~ '8/10' and r ? 'tras' and not public.control_referidos('{}', r -> 'tras') ? 'cerca', pg_temp.cerca();
  perform set_config('prueba.cerca', octet_length((r -> 'cerca')::text)::text, true);
end $$;

-- 2. Las ayudas: 23 solos (el 1 es el que más lleva), 24 y 25 con alguien en camino, 29 con su hora pasada y 30 ya cerradas. El 25 y las cerradas son
-- de ahora; el 24 y el 29, de hace horas.
create function pg_temp.pide(n integer, hace interval) returns void language sql as $$
  insert into public.auxilios (id, conductor_id, tipo, icono, nota, pago, punto, creado_en, caduca_en)
  values (pg_temp.aux(n), pg_temp.id(n), 'Ponche', 'ponche', 'La nota', true, extensions.st_setsrid(extensions.st_makepoint(-79.96102, 22.41301), 4326), now() - hace, now() + interval '1 hour');
$$;
create function pg_temp.va(n integer, quien integer) returns void language sql as $$
  update public.auxilios set estado = 'en_camino', ayuda_id = pg_temp.id(quien), voy_en = now() where id = pg_temp.aux(n);
$$;
create function pg_temp.no_va(n integer) returns void language sql as $$
  update public.auxilios set estado = 'buscando', ayuda_id = null, voy_en = null where id = pg_temp.aux(n);
$$;
create function pg_temp.nums(r jsonb) returns integer[] language sql as $$
  select array_agg(right(x ->> 'id', 2)::integer order by n) from jsonb_array_elements(r -> 'filas') with ordinality y(x, n);
$$;
do $$
declare r jsonb; vistas integer[]; paginas integer := 1; antes jsonb;
begin
  perform pg_temp.pide(n, make_interval(mins => 60 - n)) from generate_series(1, 23) n;
  perform pg_temp.pide(24, interval '3 hours'), pg_temp.pide(25, interval '0'), pg_temp.pide(29, interval '2 hours');
  perform pg_temp.va(24, 26), pg_temp.va(25, 27);
  update public.auxilios set caduca_en = now() - interval '1 minute' where id = pg_temp.aux(29);
  insert into public.auxilios (id, conductor_id, tipo, icono, pago, estado, creado_en, caduca_en, cerrado_en)
  select pg_temp.aux(n), pg_temp.id(28), 'Ponche', 'ponche', true, 'terminado', now() - n * interval '1 microsecond', now(), now() from generate_series(40, 69) n;

  r := public.control_auxilios();
  assert pg_temp.nums(r) = array(select generate_series(1, 20)) and r ->> 'cuantos' = '56' and r::text !~ 'nota|"lat|punto', r::text;
  perform set_config('prueba.tras', octet_length((r -> 'tras')::text)::text, true);
  -- Entre páginas: a uno ya visto y a otro por ver les llega ayuda, se cierra otro por ver, y pide uno nuevo.
  perform pg_temp.va(2, 1), pg_temp.va(22, 3), pg_temp.pide(30, interval '-1 second');
  update public.auxilios set estado = 'cancelado', cerrado_en = now() where id = pg_temp.aux(23);
  vistas := pg_temp.nums(r);
  r := public.control_auxilios(r -> 'tras');
  assert (pg_temp.nums(r))[1:6] = '{21,22,23,30,25,40}' and r #>> '{filas,1,estado}' = 'en_camino', r::text;
  vistas := vistas || pg_temp.nums(r);
  -- Y ahora se quedan solos el 25, ya visto, y el 24, que está al final.
  perform pg_temp.no_va(25), pg_temp.no_va(24);
  while r ? 'tras' loop
    r := public.control_auxilios(r -> 'tras');
    vistas := vistas || pg_temp.nums(r);
    paginas := paginas + 1;
  end loop;
  assert cardinality(vistas) = 57 and (select count(distinct v) from unnest(vistas) v) = 57 and paginas = 2 and vistas[56:57] = '{29,24}', vistas::text;
  -- Al volver a mirar, los que ahora están solos.
  assert (pg_temp.nums(public.control_auxilios()))[1:3] = '{24,1,3}', public.control_auxilios()::text;

  update public.auxilios set estado = 'buscando', cerrado_en = null where id = pg_temp.aux(23);
  -- El «tras» de antes de esta versión sigue por lo último, sin fijarse en quién está solo.
  r := public.control_auxilios(jsonb_build_object('creado_en', now() - interval '69 microseconds', 'id', pg_temp.aux(69)));
  assert (pg_temp.nums(r))[1:2] = '{23,22}' and pg_temp.nums(r) = array(select generate_series(23, 4, -1)) and not r -> 'tras' ? 'solos', r::text;
  assert pg_temp.nums(public.control_auxilios(r -> 'tras')) = '{3,2,1,29,24}';
  -- Sin nadie solo, como siempre.
  update public.auxilios set estado = 'cancelado', cerrado_en = now() where estado = 'buscando';
  antes := public.control_auxilios();
  assert not antes -> 'tras' ? 'solos' and (pg_temp.nums(antes))[1:3] = '{30,25,40}', antes::text;
end $$;

-- 3. Inicio: más de 10 minutos buscando y sin nadie. Sin ninguno, o apagada, no viaja.
do $$
declare r jsonb;
begin
  delete from public.auxilios;
  update public.funciones set encendida = true, desde_version = '0.3.0' where clave = 'auxilio';
  perform pg_temp.pide(1, interval '10 minutes'), pg_temp.pide(2, interval '20 minutes'), pg_temp.pide(3, interval '30 minutes');
  perform pg_temp.va(2, 5);
  update public.auxilios set caduca_en = now() where id = pg_temp.aux(3);
  assert not public.control_resumen() ? 'ayuda_sola', 'justo 10, con alguien en camino o caducada, no: ' || public.control_resumen()::text;
  perform pg_temp.pide(8, interval '11 minutes'), pg_temp.pide(9, interval '15 minutes');
  r := public.control_resumen();
  assert r -> 'ayuda_sola' = jsonb_build_object('cuantos', 2, 'id', pg_temp.aux(9), 'nombre', 'Cerca9', 'desde', date_trunc('second', now() - interval '15 minutes')), r::text;
  assert r ?& array['gratis', 'por_revisar', 'activos', 'versiones'];
  perform set_config('prueba.sola', octet_length((r -> 'ayuda_sola')::text)::text, true);
  update public.funciones set encendida = false where clave = 'auxilio';
  assert not public.control_resumen() ? 'ayuda_sola', 'apagada';
end $$;

-- 4. Solo administradores, y la pieza de dentro, nadie.
do $$
declare orden text; hubo text;
begin
  perform pg_temp.soy(false);
  foreach orden in array array['public.control_referidos()', 'public.control_auxilios()', 'public.control_resumen()'] loop
    hubo := null;
    begin
      execute 'select ' || orden;
    exception when insufficient_privilege then hubo := 'no puede';
    end;
    assert hubo is not null, orden;
  end loop;
  assert not has_function_privilege('authenticated', 'privado.hacia_el_premio(uuid[])', 'execute')
    and not has_function_privilege('anon', 'public.control_auxilios(jsonb)', 'execute');
end $$;

select format('20 cerca del premio %s; «tras» con 23 solos %s; en Inicio %s',
  current_setting('prueba.cerca'), current_setting('prueba.tras'), current_setting('prueba.sola')) as bytes \gset
\echo '  bytes:' :bytes
rollback;
\echo '✔ 51 cerca del premio y quien sigue solo'
