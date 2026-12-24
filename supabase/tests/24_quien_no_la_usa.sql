-- Pruebas de desactivar en bloque a quien no usa la app (S3): protecciones, tope, fallo de uno, repetir y deshacer.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000240' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated',
    'email', 'prueba-0240-' || quien || '@prueba.test')
    || case when quien in ('ad', 'ae') then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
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
-- a1 sin usar 40 días · a2 sin usar 10 · a3 la usó hoy · a4 nunca · a5 recién registrado · ae otro administrador · a7 suscripción
-- a8 sin licencia · a9 con un viaje acordado · b1 con uno olvidado · ad quien actúa
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0240-' || s || '@prueba.test', case when s in ('ae', 'ad') then '{"rol": "admin"}' else '{}' end::jsonb
from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'ae', 'a7', 'a8', 'a9', 'b1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, creado_en)
select u.id, 'Baja ' || right(u.id::text, 2), 'cliente', 'Bajalandia',
       now() - make_interval(days => case right(u.id::text, 2) when 'a5' then 2 when 'a4' then 20 else 60 end)
from auth.users u where u.email like 'prueba-0240-%';
insert into public.dispositivos (usuario_id, instalacion_id, ultimo_acceso)
select pg_temp.id(s), 'baja-telefono-' || s, now() - make_interval(days => d)
from (values ('a1', 40), ('a2', 10), ('a3', 0), ('ae', 40), ('a7', 40), ('a8', 40), ('a9', 40), ('b1', 40)) v(s, d);
insert into public.licencias (usuario_id, tipo, desde, hasta)
select pg_temp.id(s), (case when s = 'a7' then 'suscripcion' else 'prueba' end)::public.tipo_licencia, now() - interval '60 days', now() + interval '10 days'
from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'ae', 'a7', 'a9', 'b1', 'ad']) s;
insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, recogida_en, conductor_id)
select gen_random_uuid(), pg_temp.id(s), 'SRID=4326;POINT(-79.95 22.4)', 'Bajalandia', 'asignada', now() + h, pg_temp.id('ae')
from (values ('a9', interval '2 days'), ('b1', interval '-3 days')) v(s, h);

create function pg_temp.varios(quienes text) returns uuid[] language sql as $$
  select array_agg(pg_temp.id(q)) from unnest(string_to_array(quienes, ',')) q;
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. Solo un administrador, y las tablas no se leen ni se escriben.
do $$
declare orden text;
begin
  foreach orden in array array['* from public.control_vista_previa_baja(pg_temp.varios(''a1''), ''sin7'')', '* from public.control_bajas()',
    '* from public.control_desactivar_en_bloque(gen_random_uuid(), pg_temp.varios(''a1''), ''sin7'', ''No la usa'')',
    '* from public.control_deshacer_baja(gen_random_uuid())', '* from public.desactivaciones', '* from public.desactivaciones_usuarios',
    'public.comprobar_baja(null, null)'] loop
    perform pg_temp.soy('a3');
    perform pg_temp.falla('select ' || orden, '42501');
    set local role anon;
    perform pg_temp.falla('select ' || orden, '42501');
    set local role authenticated;
  end loop;
end $$;

-- 2. La vista previa dice por qué no, sin cambiar nada. La lista dice lo mismo.
do $$
declare dan text; todos uuid[] := pg_temp.varios('a1,a2,a3,a4,a5,a7,a8,a9,ad,ae,b1,ff');
begin
  perform pg_temp.soy('ad');
  select string_agg(right(id::text, 2) || ':' || coalesce(impedimento, 'ok'), ',' order by id) into dan
  from public.control_vista_previa_baja(todos, 'sin7');
  assert dan = 'a1:ok,a2:ok,a3:usada,a4:ok,a5:reciente,a7:suscripcion,a8:sin_licencia,a9:con_viaje,ad:yo,ae:admin,b1:ok,ff:no_existe', dan;
  assert (select impedimento from public.control_vista_previa_baja(pg_temp.varios('a2'), 'sin30')) = 'usada'
    and (select impedimento from public.control_vista_previa_baja(pg_temp.varios('a1'), 'nunca')) = 'usada'
    and (select impedimento is null from public.control_vista_previa_baja(pg_temp.varios('a4'), 'nunca'));
  assert (select count(*) from public.licencias where estado = 'desactivada' and usuario_id = any (todos)) = 0;
  select string_agg(right(f ->> 'id', 2) || ':' || coalesce(f ->> 'impedimento', 'ok'), ',' order by f ->> 'id') into dan
  from jsonb_array_elements(public.control_conductores('{"rol": "todos", "uso": "sin7", "ciudad": "bajalandia"}') -> 'filas') f;
  assert dan = 'a1:ok,a2:ok,a4:ok,a7:suscripcion,a8:sin_licencia,a9:con_viaje,ad:yo,ae:admin,b1:ok', dan;
end $$;

-- 3. Lo que no vale.
do $$
begin
  perform pg_temp.falla($q$select public.control_desactivar_en_bloque(gen_random_uuid(),
    (select array_agg(gen_random_uuid()) from generate_series(1, 101)), 'sin7', 'No la usa')$q$, '22023');
  perform pg_temp.falla($q$select public.control_desactivar_en_bloque(gen_random_uuid(), '{}', 'sin7', 'No la usa')$q$, '22023');
  perform pg_temp.falla($q$select public.control_desactivar_en_bloque(gen_random_uuid(), pg_temp.varios('a1'), 'sin7', '  ')$q$, '22023');
  perform pg_temp.falla($q$select public.control_desactivar_en_bloque(gen_random_uuid(), pg_temp.varios('a1'), 'todos', 'No la usa')$q$, '22023');
  perform pg_temp.falla($q$select public.control_desactivar_en_bloque(null, pg_temp.varios('a1'), 'sin7', 'No la usa')$q$, '22023');
  perform pg_temp.falla($q$select public.control_deshacer_baja(gen_random_uuid())$q$, 'PT404');
end $$;

-- 4. a2 la abre entre la vista previa y la confirmación, y a4 falla al guardarse: los demás siguen. Repetirla no hace nada más.
reset role;
update public.dispositivos set ultimo_acceso = now() where usuario_id = pg_temp.id('a2');
create function pg_temp.romper() returns trigger language plpgsql as $$ begin raise exception 'fallo de prueba'; end $$;
create trigger baja_romper before update on public.licencias
for each row when (new.usuario_id = '00000000-0000-0000-0000-0000000240a4') execute function pg_temp.romper();
set local role authenticated;
do $$
declare
  dan text; vez integer; l jsonb;
  lote constant uuid := '24000000-0000-0000-0000-0000000000b1';
begin
  for vez in 1..2 loop
    select string_agg(right(id::text, 2) || ':' || resultado, ',' order by id) into dan
    from public.control_desactivar_en_bloque(lote, pg_temp.varios('a1,a2,a4,a9,ad,a1,ff'), 'sin7', case vez when 1 then ' No la usa ' else 'Otro' end);
    assert dan = 'a1:desactivada,a2:usada,a4:error,a9:con_viaje,ad:yo', dan;
  end loop;
  perform pg_temp.soy('a1');
  select to_jsonb(v) into l from public.verificar_licencia('baja-telefono-a1') v;
  assert l ->> 'causa' = 'sin_uso' and l ->> 'motivo' = 'No la usa' and l ->> 'estado' = 'desactivada', l::text;
  perform pg_temp.soy('ad');
  assert (select desactivadas = 1 and reactivadas = 0 and motivo = 'No la usa' and correo = 'prueba-0240-ad@prueba.test'
          from public.control_bajas() where id = lote);
  assert public.control_ficha(pg_temp.id('a1')) #>> '{cambios,0,cambios,causa,1}' = 'sin_uso', 'queda en su historial';
end $$;

-- 5. Deshacer, dos veces sin daño; lo que un administrador cambió después no se pisa.
do $$
declare
  vez integer;
  lote constant uuid := '24000000-0000-0000-0000-0000000000b1';
  otro constant uuid := '24000000-0000-0000-0000-0000000000b2';
begin
  for vez in 1..2 loop
    assert (select string_agg(right(id::text, 2) || ':' || resultado, ',') from public.control_deshacer_baja(lote)) = 'a1:reactivada';
  end loop;
  assert (select estado = 'activa' and causa is null and motivo_desactivacion is null from public.licencias where usuario_id = pg_temp.id('a1'));
  assert (select reactivadas = 1 from public.control_bajas() where id = lote);
  perform public.control_desactivar_en_bloque(otro, pg_temp.varios('a1'), 'sin30', 'No la usa');
  update public.licencias set causa = 'bloqueado' where usuario_id = pg_temp.id('a1');
  assert (select resultado from public.control_deshacer_baja(otro)) = 'cambiada';
  assert (select estado = 'desactivada' from public.licencias where usuario_id = pg_temp.id('a1'));
end $$;

reset role;
rollback;
\echo '✔ 24_quien_no_la_usa'
