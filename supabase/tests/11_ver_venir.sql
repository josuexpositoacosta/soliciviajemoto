-- Pruebas de «ver venir al conductor» (D9): solo el cliente de ese viaje, solo mientras va a recogerle.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

-- c1 y c2 clientes · a1 el conductor del viaje de c1 · a2 otro conductor
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-000000000b' || s)::uuid, 'venir-' || s || '@prueba.test'
from unnest(array['c1', 'c2', 'a1', 'a2']) s;
insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible) values
  ('00000000-0000-0000-0000-000000000bc1', 'Clara', 'cliente', 'Venirlandia', null, null, null, false),
  ('00000000-0000-0000-0000-000000000bc2', 'Carlos', 'cliente', 'Venirlandia', null, null, null, false),
  ('00000000-0000-0000-0000-000000000ba1', 'Ana', 'conductor', 'Venirlandia',
   'SRID=4326;POINT(-79.95037 22.40012)', now() - interval '90 seconds', '+53 5 910 0011', true),
  ('00000000-0000-0000-0000-000000000ba2', 'Abel', 'conductor', 'Venirlandia',
   'SRID=4326;POINT(-79.90001 22.41001)', now(), '+53 5 910 0012', true);
insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, conductor_id, recogida_en) values
  ('b0000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-000000000bc1',
   'SRID=4326;POINT(-79.96037 22.40012)', 'Venirlandia', 'asignada', '00000000-0000-0000-0000-000000000ba1', now()),
  ('b0000000-0000-0000-0000-0000000000c2', '00000000-0000-0000-0000-000000000bc2',
   'SRID=4326;POINT(-79.96037 22.40012)', 'Venirlandia', 'abierta', null, null);

create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object(
    'sub', '00000000-0000-0000-0000-000000000b' || quien, 'role', 'authenticated')::text, true);
$$;
create function pg_temp.falla(orden text, codigo text) returns void language plpgsql as $$
declare hubo text;
begin
  begin
    execute orden;
  exception when others then
    hubo := sqlstate;
  end;
  assert hubo is not distinct from codigo, format('esperaba %s y hubo %s en: %s', codigo, hubo, orden);
end $$;
-- Como la pide la app: una columna más de su solicitud.
create function pg_temp.lo_ve() returns jsonb language sql as $$
  select public.conductor_en(s) from public.solicitudes s where s.id = 'b0000000-0000-0000-0000-0000000000c1';
$$;
-- Saltándose la tabla: con una fila inventada en la que uno dice ser el cliente.
create function pg_temp.inventada(quien text, id text, conductor text) returns jsonb language sql as $$
  select public.conductor_en(jsonb_populate_record(null::public.solicitudes, jsonb_build_object(
    'id', id, 'estado', 'asignada', 'recogida_en', now(),
    'cliente_id', '00000000-0000-0000-0000-000000000b' || quien,
    'conductor_id', '00000000-0000-0000-0000-000000000b' || conductor)));
$$;
grant execute on function pg_temp.soy, pg_temp.falla, pg_temp.lo_ve, pg_temp.inventada to authenticated, anon;

-- Solo los avisos de esta prueba.
create function pg_temp.avisos() returns table (topic text, payload jsonb, private boolean) language sql as $$
  select m.topic, m.payload, m.private from realtime.messages m
  where m.event = 'posicion' and m.topic like '%00000000-0000-0000-0000-000000000b%';
$$;

set local role authenticated;

-- 1. Su cliente la ve, con cuánto hace y sin nada más.
do $$
begin
  perform pg_temp.soy('c1');
  assert pg_temp.lo_ve() = '{"lat": 22.40012, "lon": -79.95037, "hace_s": 90}', format('hay: %s', pg_temp.lo_ve());
end $$;

-- 2. Nadie más: ni otro cliente, ni otro conductor, ni el propio conductor, ni con una fila inventada, ni sin entrar.
do $$
declare quien text;
begin
  foreach quien in array array['c2', 'a1', 'a2'] loop
    perform pg_temp.soy(quien);
    assert pg_temp.lo_ve() is null, format('%s no debería verla', quien);
    assert pg_temp.inventada(quien, 'b0000000-0000-0000-0000-0000000000c1', 'a1') is null, format('%s, inventando', quien);
    -- El id de su pedido, que no tiene conductor, y uno que no existe.
    assert pg_temp.inventada(quien, 'b0000000-0000-0000-0000-0000000000c2', 'a1') is null, format('%s, con el de c2', quien);
    assert pg_temp.inventada(quien, 'b0000000-0000-0000-0000-0000000000ff', 'a1') is null, format('%s, con otro id', quien);
  end loop;
  -- Ni su cliente puede cambiar de conductor.
  perform pg_temp.soy('c1');
  assert pg_temp.inventada('c1', 'b0000000-0000-0000-0000-0000000000c1', 'a2') = pg_temp.lo_ve(), 'manda la solicitud de verdad';
  -- Las de dentro no se pueden llamar.
  perform pg_temp.falla($q$select public.avisar_posicion(auth.uid(), 'b0000000-0000-0000-0000-0000000000c1', 1, 1)$q$, '42501');
  perform pg_temp.falla($q$select public.conductor_se_ve(null::public.solicitudes)$q$, '42501');
end $$;
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true) \g /dev/null
select pg_temp.falla($q$select public.conductor_en(null::public.solicitudes)$q$, '42501') \g /dev/null
reset role;

-- 3. Al enviar su posición, el aviso va solo a su cliente, por su canal privado, y solo queda el último.
set local role authenticated;
do $$
begin
  perform pg_temp.soy('a1');
  perform public.enviar_posicion(22.400123456, -79.951234567);
  perform public.enviar_posicion(22.401, -79.952);
  -- Otro conductor sin viaje, y un cliente: a nadie.
  perform pg_temp.soy('a2');
  perform public.enviar_posicion(22.5, -79.9);
  perform pg_temp.soy('c1');
  perform public.enviar_posicion(22.6, -79.9);
  assert (pg_temp.lo_ve() ->> 'hace_s')::integer = 0 and (pg_temp.lo_ve() ->> 'lat')::numeric = 22.401, 'y la consulta da lo mismo';
end $$;
reset role;
do $$
declare a record;
begin
  select * into strict a from pg_temp.avisos();
  assert a.topic = 'cliente:00000000-0000-0000-0000-000000000bc1' and a.private, format('canal: %s', a);
  -- Realtime puede añadir su «id».
  assert a.payload - 'id' = '{"solicitud": "b0000000-0000-0000-0000-0000000000c1", "lat": 22.401, "lon": -79.952}', format('aviso: %s', a);
end $$;

-- 4. Cuándo: con cada situación, ni se consulta ni se avisa.
create function pg_temp.prueba(caso text, cambio text, debe boolean) returns void language plpgsql as $$
declare la_ve boolean; avisa boolean;
begin
  update public.solicitudes set estado = 'asignada', recogida_en = now(), llegada_en = null, cancelada_por = null, cerrada_en = null
  where id = 'b0000000-0000-0000-0000-0000000000c1';
  execute 'update public.solicitudes set ' || cambio || $q$ where id = 'b0000000-0000-0000-0000-0000000000c1'$q$;
  delete from realtime.messages m where m.event = 'posicion' and m.topic = 'cliente:00000000-0000-0000-0000-000000000bc1';
  perform pg_temp.soy('a1');
  perform public.enviar_posicion(22.402, -79.953);
  avisa := exists (select 1 from pg_temp.avisos());
  perform pg_temp.soy('c1');
  la_ve := pg_temp.lo_ve() is not null;
  assert (la_ve, avisa) = (debe, debe), format('%s: la ve %s, avisa %s', caso, la_ve, avisa);
end $$;
select pg_temp.prueba('en curso', 'estado = estado', true) \g /dev/null
select pg_temp.prueba('terminado', $q$estado = 'completada', cerrada_en = now()$q$, false) \g /dev/null
select pg_temp.prueba('cancelado', $q$estado = 'cancelada', cancelada_por = 'cliente', cerrada_en = now()$q$, false) \g /dev/null
select pg_temp.prueba('ya llegó', 'llegada_en = now()', false) \g /dev/null
select pg_temp.prueba('mañana', $q$recogida_en = now() + interval '1 day'$q$, false) \g /dev/null
select pg_temp.prueba('46 min antes', $q$recogida_en = now() + interval '46 minutes'$q$, false) \g /dev/null
select pg_temp.prueba('45 min antes', $q$recogida_en = now() + interval '45 minutes'$q$, true) \g /dev/null
select pg_temp.prueba('11 h después', $q$recogida_en = now() - interval '11 hours'$q$, true) \g /dev/null
select pg_temp.prueba('12 h después', $q$recogida_en = now() - interval '12 hours'$q$, false) \g /dev/null

-- 5. Una posición de hace más de 30 min no sale.
update public.solicitudes set recogida_en = now() where id = 'b0000000-0000-0000-0000-0000000000c1';
update public.perfiles set ubicacion_en = now() - interval '31 minutes' where id = '00000000-0000-0000-0000-000000000ba1';
do $$
begin
  perform pg_temp.soy('c1');
  assert pg_temp.lo_ve() is null, 'vieja';
end $$;

rollback;
\echo '✔ 11_ver_venir'
