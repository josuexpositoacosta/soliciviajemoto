-- Pruebas de la oferta con precio a acordar, lo que apunta el conductor y su permiso (T1).
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000250' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated',
    'email', 'prueba-0250-' || quien || '@prueba.test')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;
-- El código y, si se dice, el detalle con el que la app sabe que falta el precio.
create function pg_temp.falla(orden text, codigo text, detalle text default null) returns void language plpgsql as $$
declare hubo text; dijo text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, dijo = pg_exception_detail;
  end;
  assert hubo is not distinct from codigo and (detalle is null or dijo is not distinct from detalle), format('esperaba %s %s y hubo %s %s en: %s', codigo, detalle, hubo, dijo, orden);
end $$;
-- Pedido, oferta o viaje número n.
create function pg_temp.n(n integer) returns uuid language sql as $$ select ('25000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;

-- c1 cliente con la app nueva · c2 con la 0.1.0 · c3 sin versión conocida · a1, a2 y a3 conductores · ad administrador
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0250-' || s || '@prueba.test', case s when 'ad' then '{"rol": "admin"}' else '{}' end::jsonb
from unnest(array['c1', 'c2', 'c3', 'a1', 'a2', 'a3', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible)
select pg_temp.id(s), 'Prueba ' || s, case when s like 'a_' and s <> 'ad' then 'conductor' else 'cliente' end::public.rol_usuario, 'Acordalandia',
       ('SRID=4326;POINT(' || x || ' 22.40012)')::extensions.geography, now(), '+53 5 925 000' || translate(right(s, 1), 'd', '9'), s like 'a_' and s <> 'ad'
from (values ('c1', '-79.95'), ('c2', '-79.95'), ('c3', '-79.95'), ('a1', '-79.951'), ('a2', '-79.96'), ('a3', '-79.97'), ('ad', '-79.95')) v(s, x);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select id, 'moto', 'Suzuki', 'P92500' || right(id::text, 1), 'Roja' from public.perfiles where ciudad = 'Acordalandia' and rol = 'conductor';
insert into public.dispositivos (usuario_id, instalacion_id, modelo, version_app, ultimo_acceso)
select pg_temp.id(s), 'acordar-telefono-' || s, 'Redmi', v, now() - interval '1 hour'
from (values ('c1', '0.2.0'), ('c2', '0.1.0'), ('a1', '0.2.0'), ('a2', '0.10.0'), ('a3', '0.2.0')) x(s, v);
insert into public.licencias (usuario_id, dispositivo_id, hasta)
select p.id, d.id, now() + interval '30 days'
from public.perfiles p left join public.dispositivos d on d.usuario_id = p.id where p.ciudad = 'Acordalandia';
update public.perfiles set disponible = true where ciudad = 'Acordalandia' and rol = 'conductor';
update public.ajustes set precio_a_acordar = true, tarifa_en_ficha = true, cobro_desde = null, version_minima = null;

create function pg_temp.version(quien text, v text) returns void language sql security definer as $$
  update public.dispositivos set version_app = v where usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.cambiada(quien text) returns timestamptz language sql security definer as $$
  select actualizado_en from public.licencias where usuario_id = pg_temp.id(quien);
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;
set local role authenticated;

-- 1. Sin precio ni moneda vale; uno solo de los dos, no. Las que tienen precio salen primero aunque estén más lejos.
do $$
declare r record; orden text;
begin
  perform pg_temp.soy('c1');
  perform public.pedir_viaje(pg_temp.n(1), 22.40012, -79.95, 'Acordalandia', 'Frente al parque', 'Hospital');
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select public.enviar_oferta(pg_temp.n(11), pg_temp.n(1), null, 'CUP')$q$, '23514');
  perform pg_temp.falla($q$select public.enviar_oferta(pg_temp.n(11), pg_temp.n(1), 100, null)$q$, '23514');
  perform pg_temp.falla($q$select public.enviar_oferta(pg_temp.n(11), pg_temp.n(1), null, '')$q$, '23514');
  perform pg_temp.falla($q$select public.enviar_oferta(pg_temp.n(11), pg_temp.n(1), 'NaN', 'CUP')$q$, '23514');
  for i in 1..2 loop
    select * into strict r from public.enviar_oferta(pg_temp.n(11), pg_temp.n(1), null, null, 5);
    assert r.estado = 'enviada', 'repetirla devuelve la misma';
  end loop;
  perform pg_temp.falla($q$select public.enviar_oferta(pg_temp.n(11), pg_temp.n(1), 100, 'CUP', 5)$q$, 'PT409');
  select * into strict r from public.solicitudes_cercanas();
  assert r.oferta_id = pg_temp.n(11) and r.precio is null and r.moneda is null, format('el conductor ve la suya: %s', r);
  perform pg_temp.soy('a2');
  perform public.enviar_oferta(pg_temp.n(12), pg_temp.n(1), 300, 'cup');
  perform pg_temp.soy('a3');
  perform public.enviar_oferta(pg_temp.n(13), pg_temp.n(1), 200, 'CUP');
  perform pg_temp.soy('c1');
  select string_agg(coalesce(precio::text, '-') || coalesce(moneda, '-'), ' ') into orden from public.ofertas_recibidas(pg_temp.n(1));
  assert orden = '300.00CUP 200.00CUP --', orden;
end $$;

-- 2. Al cliente con la app antigua, o sin versión conocida, no se le puede mandar: el conductor lo sabe en el momento y su oferta
--    anterior sigue.
do $$
declare r record; quien text; n integer;
begin
  for quien, n in values ('c2', 2), ('c3', 3) loop
    perform pg_temp.soy(quien);
    perform public.pedir_viaje(pg_temp.n(n), 22.40012, -79.95, 'Acordalandia');
    perform pg_temp.soy('a1');
    perform public.enviar_oferta(pg_temp.n(n * 10), pg_temp.n(n), 150, 'CUP');
    perform pg_temp.falla(format('select public.enviar_oferta(pg_temp.n(%s), pg_temp.n(%s), null, null)', n * 10 + 1, n), '23514', 'falta_precio');
    perform pg_temp.soy(quien);
    select * into strict r from public.ofertas_recibidas(pg_temp.n(n));
    assert r.precio = 150, 'la anterior sigue';
  end loop;
  -- Se actualiza y ya la recibe. Si vuelve a la antigua, deja de salirle.
  perform pg_temp.version('c2', '0.2.0');
  perform pg_temp.soy('a2');
  perform public.enviar_oferta(pg_temp.n(22), pg_temp.n(2), null, null);
  perform pg_temp.soy('c2');
  assert (select count(*) = 2 from public.ofertas_recibidas(pg_temp.n(2)));
  perform pg_temp.version('c2', '0.1.0');
  assert (select count(*) = 1 and bool_and(precio is not null) from public.ofertas_recibidas(pg_temp.n(2))), 'la antigua no recibe vacíos';
end $$;

-- 3. El viaje: precio vacío para los dos; con la app antigua sale algo que entiende, y nunca se pierde el viaje.
do $$
declare v record;
begin
  perform pg_temp.soy('c1');
  select * into strict v from public.aceptar_oferta(pg_temp.n(11));
  assert v.estado = 'asignada' and v.precio is null and v.moneda is null, format('%s', v);
  perform pg_temp.soy('a1');
  select * into strict v from public.viaje_actual();
  assert v.precio is null and v.moneda is null;
  perform pg_temp.version('a1', '0.1.0');
  select * into strict v from public.viaje_actual();
  assert v.precio = 0 and v.moneda = 'A ACORDAR', format('antigua: %s', v);
  perform pg_temp.version('a1', '0.2.0');

  -- 4. Apuntar lo cobrado: solo él, terminado, una vez y con los límites de siempre.
  perform pg_temp.falla($q$select public.apuntar_cobrado(pg_temp.n(1), 250, 'CUP')$q$, 'PT409');
  perform public.terminar_viaje(pg_temp.n(1));
  assert (select (moneda is null, viajes_hoy, ganado_hoy, viajes_semana, ganado_semana) = (true, 1, 0::numeric, 1, 0::numeric) from public.mi_dia()),
    'cuenta y no suma';
  perform pg_temp.version('a1', '0.1.0');
  assert (select moneda = 'A ACORDAR' and ganado_hoy = 0 from public.mi_dia()), 'antigua: nada vacío';
  perform pg_temp.version('a1', '0.2.0');
  perform pg_temp.falla($q$select public.apuntar_cobrado(pg_temp.n(1), 0, 'CUP')$q$, '23514');
  perform pg_temp.falla($q$select public.apuntar_cobrado(pg_temp.n(1), null, null)$q$, '23514');
  perform pg_temp.falla($q$select public.apuntar_cobrado(pg_temp.n(1), 10000001, 'CUP')$q$, '23514');
  perform pg_temp.falla($q$select public.apuntar_cobrado(pg_temp.n(1), 250, 'pesos')$q$, '23514');
  perform pg_temp.soy('c1');
  perform pg_temp.falla($q$select public.apuntar_cobrado(pg_temp.n(1), 250, 'CUP')$q$, 'PT404');
  perform pg_temp.soy('a2');
  perform pg_temp.falla($q$select public.apuntar_cobrado(pg_temp.n(1), 250, 'CUP')$q$, 'PT404');
  perform pg_temp.soy('a1');
  perform public.apuntar_cobrado(pg_temp.n(1), 250, 'cup');
  perform public.apuntar_cobrado(pg_temp.n(1), 250.00, 'CUP');
  perform pg_temp.falla($q$select public.apuntar_cobrado(pg_temp.n(1), 260, 'CUP')$q$, 'PT409');
  assert (select (moneda, viajes_hoy, ganado_hoy) = ('CUP', 1, 250::numeric) from public.mi_dia()), 'ya suma';
end $$;

-- 5. En el archivo: el conductor ve lo que apuntó; el cliente, solo que era a acordar, y tampoco lo lee de la tabla.
do $$
declare v jsonb;
begin
  v := public.mis_viajes() #> '{viajes,0}';
  assert v @> '{"precio": 250, "moneda": "CUP", "a_acordar": true}', v::text;
  perform pg_temp.soy('c1');
  v := public.mis_viajes() #> '{viajes,0}';
  assert v @> '{"a_acordar": true}' and not v ? 'precio' and not v ? 'moneda', v::text;
  assert not exists (select 1 from public.ofertas), 'el cliente no lee ofertas';
  assert (select to_jsonb(s)::text !~ 'cobrado' from public.solicitudes s where s.id = pg_temp.n(1));
end $$;

-- 6. Con precio acordado no hay nada que apuntar, y el archivo sale como antes. Pasados 7 días, tampoco.
do $$
declare v jsonb;
begin
  perform pg_temp.soy('c2');
  perform public.aceptar_oferta(pg_temp.n(20));
  perform pg_temp.soy('a1');
  perform public.terminar_viaje(pg_temp.n(2));
  perform pg_temp.falla($q$select public.apuntar_cobrado(pg_temp.n(2), 250, 'CUP')$q$, 'PT409');
  select x into v from jsonb_array_elements(public.mis_viajes() -> 'viajes') x where x ->> 'id' = pg_temp.n(2)::text;
  assert v @> '{"precio": 150, "moneda": "CUP"}' and not v ? 'a_acordar', v::text;
end $$;
reset role;
update public.ofertas set cobrado = null, cobrado_moneda = null where id = pg_temp.n(11);
update public.solicitudes set cerrada_en = now() - interval '7 days 1 minute' where id = pg_temp.n(1);
set local role authenticated;
do $$
begin
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select public.apuntar_cobrado(pg_temp.n(1), 250, 'CUP')$q$, 'PT409');
end $$;

-- 7. El permiso: apagado para todos, con excepción por conductor, y solo lo cambia un administrador. Lo ya enviado se queda.
do $$
declare r jsonb; lic jsonb;
begin
  perform pg_temp.version('c1', '0.2.0');
  perform pg_temp.soy('c1');
  perform public.pedir_viaje(pg_temp.n(4), 22.40012, -79.95, 'Acordalandia');
  perform pg_temp.soy('a1');
  assert not public.abrir_app('acordar-telefono-a1', 'Redmi', '0.2.0') ? 'permisos', 'con todo encendido no viaja nada';
  perform public.enviar_oferta(pg_temp.n(41), pg_temp.n(4), null, null);
  perform pg_temp.falla($q$select public.control_permisos(pg_temp.id('a1'), now(), '{"precio_a_acordar": true}')$q$, '42501');
  perform pg_temp.falla($q$select public.permiso_conductor(pg_temp.id('a1'), 'precio_a_acordar')$q$, '42501');
  perform pg_temp.falla($q$select public.entiende_sin_precio(pg_temp.id('c1'))$q$, '42501');

  perform pg_temp.soy('ad');
  r := public.control_cambiar_ajustes('{"precio_a_acordar": false}');
  assert (r ->> 'precio_a_acordar')::boolean is false and r #>> '{cambios,0,clave}' = 'precio_a_acordar', r::text;
  perform pg_temp.falla($q$select public.control_cambiar_ajustes('{"precio_a_acordar": null}')$q$, '23502');
  lic := public.control_permisos(pg_temp.id('a2'), pg_temp.cambiada('a2'), '{"precio_a_acordar": true}');
  assert lic @> '{"precio_a_acordar": true}' and not lic ? 'tarifa_en_ficha', lic::text;

  perform pg_temp.soy('a1');
  assert public.abrir_app('acordar-telefono-a1', 'Redmi', '0.2.0') -> 'permisos' = '{"precio_a_acordar": false}';
  assert (select count(*) = 1 from public.enviar_oferta(pg_temp.n(41), pg_temp.n(4), null, null)), 'el reintento de la enviada vale';
  perform pg_temp.falla($q$select public.enviar_oferta(pg_temp.n(42), pg_temp.n(4), null, null)$q$, '23514', 'falta_precio');
  perform pg_temp.soy('a2');
  assert not public.abrir_app('acordar-telefono-a2', 'Redmi', '0.10.0') ? 'permisos', 'su excepción manda';
  perform public.enviar_oferta(pg_temp.n(43), pg_temp.n(4), null, null);
  perform pg_temp.soy('c1');
  assert not public.abrir_app('acordar-telefono-c1', 'Redmi', '0.2.0') ? 'permisos', 'al cliente no se le dice';
  assert (select count(*) = 2 from public.ofertas_recibidas(pg_temp.n(4))), 'lo ya enviado se queda';
  assert (select precio is null from public.aceptar_oferta(pg_temp.n(41))), 'y se puede aceptar';

  -- Prohibido a uno con todo encendido; después, como todos. Queda quién lo hizo.
  perform pg_temp.soy('ad');
  perform public.control_cambiar_ajustes('{"precio_a_acordar": true}');
  perform public.control_permisos(pg_temp.id('a3'), pg_temp.cambiada('a3'), '{"precio_a_acordar": false, "tarifa_en_ficha": false}');
  r := public.control_ficha(pg_temp.id('a3'));
  assert r -> 'licencia' @> '{"precio_a_acordar": false, "tarifa_en_ficha": false}', r::text;
  assert r #> '{cambios,0}' @> '{"por": "prueba-0250-ad@prueba.test", "cambios": {"precio_a_acordar": [null, false], "tarifa_en_ficha": [null, false]}}', r::text;
  perform pg_temp.soy('a3');
  assert public.abrir_app('acordar-telefono-a3', 'Redmi', '0.2.0') -> 'permisos' = '{"precio_a_acordar": false, "tarifa_en_ficha": false}';
  perform pg_temp.soy('ad');
  lic := public.control_permisos(pg_temp.id('a3'), pg_temp.cambiada('a3'), '{"precio_a_acordar": null}');
  assert not lic ? 'precio_a_acordar' and lic @> '{"tarifa_en_ficha": false}', 'solo cambia lo que se dice';

  perform pg_temp.falla($q$select public.control_permisos(pg_temp.id('a3'), pg_temp.cambiada('a3') - interval '1 second', '{"precio_a_acordar": true}')$q$, 'PT409');
  perform pg_temp.falla($q$select public.control_permisos(pg_temp.id('a3'), pg_temp.cambiada('a3'), '{"otro": true}')$q$, '22023');
  perform pg_temp.falla($q$select public.control_permisos(pg_temp.id('a3'), pg_temp.cambiada('a3'), '{"precio_a_acordar": "si"}')$q$, '22023');
  perform pg_temp.falla($q$select public.control_permisos(pg_temp.id('a3'), pg_temp.cambiada('a3'), '{}')$q$, '22023');
  perform pg_temp.falla($q$select public.control_permisos(pg_temp.id('a3'), pg_temp.cambiada('a3'), null)$q$, '22023');
  perform pg_temp.falla($q$select public.control_permisos(pg_temp.id('c1'), pg_temp.cambiada('c1'), '{"precio_a_acordar": true}')$q$, '22023');
end $$;

reset role;
rollback;
\echo '✔ 25_precio_a_acordar'
