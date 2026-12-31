-- Pruebas del nivel en «Mis conductores» y de la marca del punto a mano mientras el conductor viene. Datos inventados, en el mar.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000700' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')::text, true);
$$;

-- a1 con ficha · a2 sin ella · c1 cliente de los dos · c2 otro
insert into auth.users (id, email) select pg_temp.id(s), 'nivel-punto-' || s || '@prueba.test' from unnest(array['a1', 'a2', 'c1', 'c2']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible) values
  (pg_temp.id('c1'), 'Carla', 'cliente', 'Mar', null, false), (pg_temp.id('c2'), 'Celia', 'cliente', 'Mar', null, false),
  (pg_temp.id('a1'), 'Ana', 'conductor', 'Mar', '+53 5 970 0001', true), (pg_temp.id('a2'), 'Abel', 'conductor', 'Mar', '+53 5 970 0002', true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(s), 'moto', 'Suzuki', 'P97000' || right(s, 1), 'Roja' from unnest(array['a1', 'a2']) s;
insert into public.licencias (usuario_id, desde, conductor_desde, hasta)
select pg_temp.id(s), now() - interval '90 days', now() - interval '90 days', now() + interval '30 days' from unnest(array['a1', 'a2']) s
on conflict (usuario_id) do update set desde = excluded.desde, conductor_desde = excluded.conductor_desde, hasta = excluded.hasta;
insert into public.fichas_publicas (id, conductor_id) values ('nivelpunto70', pg_temp.id('a1'));
insert into public.conductores_guardados (id, cliente_id, conductor_id) values
  (pg_temp.id('b1'), pg_temp.id('c1'), pg_temp.id('a1')), (pg_temp.id('b2'), pg_temp.id('c1'), pg_temp.id('a2'));
insert into privado.niveles (usuario_id, viajes, nivel, desde) select pg_temp.id(s), 300, 3, now() from unnest(array['a1', 'a2']) s
on conflict (usuario_id) do update set nivel = 3;
insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, conductor_id, recogida_en) values
  (pg_temp.id('d1'), pg_temp.id('c1'), 'SRID=4326;POINT(-81 20.51)', 'Mar', 'asignada', pg_temp.id('a1'), now());
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
update public.funciones set valores = '{}' where clave = 'ubicacion';

create function pg_temp.niveles(si boolean) returns void language sql security definer as $$
  update public.funciones set encendida = si, valores = '{}', desde_version = '0.5.0' where clave = 'niveles';
$$;
create function pg_temp.guardado(quien text) returns jsonb language sql as $$
  select x from jsonb_array_elements(public.mis_conductores_por_partes() -> 'conductores') x where x ->> 'id' = pg_temp.id(quien)::text;
$$;

-- 1. El nivel sale como en fichas(). En los demás casos, la respuesta es la de siempre, sin la clave.
do $$
declare con jsonb; sin jsonb;
begin
  perform pg_temp.niveles(true), pg_temp.soy('c1');
  con := pg_temp.guardado('b1');
  assert con ->> 'nivel' = 'Oro' and con ->> 'nivel' = (select f.nivel from public.fichas(array['nivelpunto70']) f), con::text;
  assert pg_temp.guardado('b2') is not null and not pg_temp.guardado('b2') ? 'nivel', 'sin ficha no se dice';

  perform pg_temp.niveles(false);
  sin := pg_temp.guardado('b1');
  assert sin = con - 'nivel', 'apagada: ' || sin;
  perform pg_temp.niveles(true);
  update public.perfiles set ficha_nivel = false where id = pg_temp.id('a1');
  assert pg_temp.guardado('b1') = sin, 'no lo enseña';
  update public.perfiles set ficha_nivel = true where id = pg_temp.id('a1');
  update privado.niveles set nivel = 1 where usuario_id = pg_temp.id('a1');
  assert pg_temp.guardado('b1') = sin, 'el primero no lleva';
  update privado.niveles set nivel = 3 where usuario_id = pg_temp.id('a1');
  update public.licencias set hasta = now() - interval '60 days' where usuario_id = pg_temp.id('a1');
  assert not public.licencia_activa(pg_temp.id('a1')) and not pg_temp.guardado('b1') ? 'nivel', 'en pausa';
  update public.licencias set hasta = now() + interval '30 days' where usuario_id = pg_temp.id('a1');
  assert pg_temp.guardado('b1') = con;
end $$;

-- 2. La marca llega con la posición, en la consulta y en el aviso, y se va con la del GPS.
create function pg_temp.lo_ve() returns jsonb language sql as $$
  select public.conductor_en(s) from public.solicitudes s where s.id = pg_temp.id('d1');
$$;
-- Lo del último aviso, sin el «id» que Realtime puede añadir.
create function pg_temp.aviso() returns jsonb language sql security definer as $$
  select m.payload - 'id' from realtime.messages m where m.event = 'posicion' and m.topic = 'cliente:' || pg_temp.id('c1');
$$;
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;
do $$
declare de_siempre jsonb;
begin
  perform pg_temp.soy('a1'), public.enviar_posicion(20.5, -81);
  de_siempre := jsonb_build_object('solicitud', pg_temp.id('d1'), 'lat', 20.5, 'lon', -81);
  assert (pg_temp.aviso() ->> 'lat')::numeric = 20.5 and not pg_temp.aviso() ? 'mano' and pg_temp.aviso() = de_siempre, pg_temp.aviso()::text;
  perform pg_temp.soy('c1');
  assert pg_temp.lo_ve() = '{"lat": 20.5, "lon": -81, "hace_s": 0}', pg_temp.lo_ve()::text;

  -- El primer aviso del punto a mano ya la lleva.
  perform pg_temp.soy('a1'), public.enviar_posicion_a_mano(20.501, -81);
  assert pg_temp.aviso() = de_siempre || '{"lat": 20.501, "mano": true}', pg_temp.aviso()::text;
  perform pg_temp.soy('c1');
  assert pg_temp.lo_ve() = '{"lat": 20.501, "lon": -81, "hace_s": 0, "mano": true}', pg_temp.lo_ve()::text;
  -- Su «sigo aquí» no la confirma.
  perform pg_temp.soy('a1'), public.enviar_posicion(20.501, -81);
  assert pg_temp.aviso() -> 'mano' = 'true';

  perform public.enviar_posicion(20.502, -81);
  assert pg_temp.aviso() = de_siempre || '{"lat": 20.502}', pg_temp.aviso()::text;
  perform pg_temp.soy('c1');
  assert pg_temp.lo_ve() = '{"lat": 20.502, "lon": -81, "hace_s": 0}', pg_temp.lo_ve()::text;
end $$;

-- 3. Quien no ve la posición tampoco sabe que es a mano: otro cliente, y el suyo antes de tiempo.
do $$
begin
  perform pg_temp.soy('a1'), public.enviar_posicion_a_mano(20.501, -81);
  perform pg_temp.soy('c2');
  assert public.conductor_en(jsonb_populate_record(null::public.solicitudes, jsonb_build_object('id', pg_temp.id('d1'), 'cliente_id', pg_temp.id('c2')))) is null;
end $$;
reset role;
update public.solicitudes set recogida_en = now() + interval '1 day' where id = pg_temp.id('d1');
do $$
begin
  perform pg_temp.soy('c1');
  assert pg_temp.lo_ve() is null;
end $$;

-- 4. Los permisos y las respuestas, los de siempre.
do $$
declare f text;
begin
  foreach f in array array['public.mis_conductores_por_partes(timestamptz, uuid, integer)', 'public.conductor_en(public.solicitudes)',
    'public.enviar_posicion_a_mano(double precision, double precision)'] loop
    assert has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute'), f;
    assert (select p.prosecdef and p.proconfig = array['search_path=""'] from pg_proc p where p.oid = f::regprocedure), f;
  end loop;
  assert not has_function_privilege('authenticated', 'public.avisar_posicion(uuid, uuid, double precision, double precision)', 'execute');
end $$;

rollback;
\echo '✔ 70_nivel_y_punto: 4 pruebas superadas'
