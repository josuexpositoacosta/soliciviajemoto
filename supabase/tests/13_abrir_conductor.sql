-- Pruebas de abrir_app() para el conductor: lo mismo que mi_dia(), viaje_actual() y solicitudes_cercanas(), y al cliente nada.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql
-- Con qué pagar: sin tarifa, tarjeta y teléfono no se puede cobrar.
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (gen_random_uuid(), 'Normal', 500, 30, true) on conflict do nothing;
update privado.datos_cobro set tarjeta = '0000111122223333', telefono = '50000000';

-- c1 y c2 clientes; a1 y a2 conductores en el mismo sitio.
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-000000000c' || s)::uuid, 'trece-' || s || '@prueba.test'
from unnest(array['c1', 'c2', 'a1', 'a2']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, registro_completo, ubicacion, ubicacion_en) values
  ('00000000-0000-0000-0000-000000000cc1', 'Clara', 'cliente', 'Trecelandia', null, false, true, null, null),
  ('00000000-0000-0000-0000-000000000cc2', 'Carlos', 'cliente', 'Trecelandia', null, false, true, null, null),
  ('00000000-0000-0000-0000-000000000ca1', 'Yunior', 'conductor', 'Trecelandia', '+53 5 913 0001', true, true,
   'SRID=4326;POINT(-79.951234 22.401234)', now() - interval '5 minutes'),
  ('00000000-0000-0000-0000-000000000ca2', 'Ana', 'conductor', 'Trecelandia', '+53 5 913 0002', true, true,
   'SRID=4326;POINT(-79.951234 22.401234)', now());
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color, plazas) values
  ('00000000-0000-0000-0000-000000000ca1', 'moto', 'Suzuki', 'P913001', 'Roja', 1),
  ('00000000-0000-0000-0000-000000000ca2', 'moto', 'Suzuki', 'P913002', 'Azul', 1);

create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object(
    'sub', '00000000-0000-0000-0000-000000000c' || quien, 'role', 'authenticated')::text, true);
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
-- Lo que dan las funciones sueltas a quien pregunta, con los vacíos quitados.
create function pg_temp.dia() returns jsonb language sql as $$
  select jsonb_strip_nulls(coalesce(jsonb_agg(to_jsonb(d)), '[]')) from public.mi_dia() d;
$$;
create function pg_temp.cerca() returns jsonb language sql as $$
  select jsonb_strip_nulls(coalesce(jsonb_agg(to_jsonb(s)), '[]')) from public.solicitudes_cercanas() s;
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- 1. Sin sesión sigue sin poderse.
set local role anon;
select pg_temp.falla($$select public.abrir_app('trece-telefono-1')$$, '42501');
set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated"}', true);
select pg_temp.falla($$select public.abrir_app('trece-telefono-1')$$, '42501');

-- 2. Al cliente, ni una clave más.
select pg_temp.soy('c1');
do $$
declare r jsonb := public.abrir_app('trece-telefono-0');
begin
  assert (select array_agg(k order by k) from jsonb_object_keys(r) k) = array['licencia', 'perfil'], r::text;
end $$;

-- 3. Conductor no disponible: su día y que no lleva viajes, pero de las solicitudes no se habla.
select pg_temp.soy('a1');
do $$
declare r jsonb := public.abrir_app('trece-telefono-1');
begin
  assert r -> 'dia' = '[]' and r -> 'viajes' = '[]', r::text;
  assert not r ? 'solicitudes' and not r ? 'solicitud', r::text;
end $$;

-- 4. Disponible y sin solicitudes: contestado y vacío, con la posición usada.
-- (a2 abre antes: es lo que le da la prueba.)
select pg_temp.soy('a2');
do $$ begin perform public.abrir_app('trece-telefono-2'); end $$;
reset role;
update public.perfiles set disponible = true where id::text like '00000000-0000-0000-0000-000000000ca%';
set local role authenticated;
select pg_temp.soy('a1');
do $$
declare r jsonb := public.abrir_app('trece-telefono-1');
begin
  assert r -> 'solicitudes' = '{"desde": [22.4012, -79.9512], "filas": []}', r::text;
end $$;

-- 5. Con solicitudes y viajes hechos: lo mismo que las funciones sueltas, en el mismo orden. La que tiene a2 como preferente
--    se la lleva él con su minuto; a1 no la ve. La caducada no la ve nadie.
reset role;
insert into public.solicitudes (id, cliente_id, origen, ciudad, destino_texto, punto_referencia, nota, caduca_en) values
  ('c0000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000cc1', 'SRID=4326;POINT(-79.95 22.41)',
   'Trecelandia', 'Hospital', 'La farmacia', null, now() + interval '20 minutes');
insert into public.solicitudes (id, cliente_id, origen, ciudad, destino_texto, caduca_en) values
  ('c0000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000cc2', 'SRID=4326;POINT(-79.95 22.402)',
   'Trecelandia', 'Terminal', now() + interval '20 minutes');
insert into public.pedidos_preferidos (solicitud_id, conductor_id, hasta) values
  ('c0000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000ca2', now() + interval '50 seconds');
insert into public.solicitudes (id, cliente_id, conductor_id, origen, ciudad, destino_texto, estado, recogida_en, cerrada_en) values
  ('c0000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000cc1', '00000000-0000-0000-0000-000000000ca1',
   'SRID=4326;POINT(-79.95 22.41)', 'Trecelandia', 'Parque', 'completada', now(), now());
insert into public.ofertas (id, solicitud_id, conductor_id, precio, moneda, distancia_m, estado) values
  ('d0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000ca1',
   250, 'CUP', 900, 'aceptada');
update public.solicitudes set oferta_aceptada_id = 'd0000000-0000-0000-0000-000000000003'
where id = 'c0000000-0000-0000-0000-000000000003';
set local role authenticated;
select pg_temp.soy('a1');
do $$
declare r jsonb := public.abrir_app('trece-telefono-1');
begin
  assert jsonb_array_length(r #> '{solicitudes,filas}') = 1, r::text;
  assert r #> '{solicitudes,filas}' = pg_temp.cerca(), r::text;
  assert r #>> '{solicitudes,filas,0,destino}' = 'Hospital', r::text;
  assert (r #>> '{dia,0,ganado_hoy}')::numeric = 250, r::text;
  assert r -> 'dia' = pg_temp.dia(), r::text;
  assert r -> 'viajes' = '[]', 'el terminado no cuenta: ' || r;
end $$;
select pg_temp.soy('a2');
do $$
declare r jsonb := public.abrir_app('trece-telefono-2');
begin
  assert r #> '{solicitudes,filas}' = pg_temp.cerca(), r::text;
  assert jsonb_array_length(r #> '{solicitudes,filas}') = 2, r::text;
  assert (r #>> '{solicitudes,filas,0,para_ti}')::boolean, 'la suya, la primera: ' || r;
  assert (r #>> '{solicitudes,filas,0,ventaja_s}')::integer between 1 and 50, r::text;
  assert r -> 'dia' = '[]', 'lo ganado por otro, no: ' || r;
end $$;
reset role;
update public.solicitudes set caduca_en = now() - interval '1 second' where id = 'c0000000-0000-0000-0000-000000000001';
set local role authenticated;
select pg_temp.soy('a1');
do $$ begin assert public.abrir_app('trece-telefono-1') #> '{solicitudes,filas}' = '[]', 'caducada'; end $$;

-- 6. Con una oferta esperando respuesta, o con un viaje, «viajes» no sale: hay que preguntarlo ya conectado.
reset role;
insert into public.ofertas (id, solicitud_id, conductor_id, precio, moneda, distancia_m) values
  ('d0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000ca2',
   100, 'CUP', 100);
set local role authenticated;
select pg_temp.soy('a2');
do $$
declare r jsonb := public.abrir_app('trece-telefono-2');
begin
  assert not r ? 'viajes', 'le pueden aceptar en cualquier momento: ' || r;
  assert r #>> '{solicitudes,filas,0,oferta_estado}' = 'enviada' and r #> '{solicitudes,filas}' = pg_temp.cerca(), r::text;
end $$;
select pg_temp.soy('a1');
do $$ begin assert public.abrir_app('trece-telefono-1') ? 'viajes', 'la oferta de otro no cuenta'; end $$;
reset role;
update public.ofertas set estado = 'aceptada' where id = 'd0000000-0000-0000-0000-000000000002';
update public.solicitudes set estado = 'asignada', conductor_id = '00000000-0000-0000-0000-000000000ca2', recogida_en = now(),
  oferta_aceptada_id = 'd0000000-0000-0000-0000-000000000002'
where id = 'c0000000-0000-0000-0000-000000000002';
set local role authenticated;
select pg_temp.soy('a2');
do $$
begin
  assert (select count(*) from public.viaje_actual()) = 1;
  assert not public.abrir_app('trece-telefono-2') ? 'viajes', 'lleva un viaje';
end $$;

-- 7. Sin posición de los últimos 30 min, o sin ninguna: {} (no se sabe), no una lista vacía.
reset role;
update public.solicitudes set caduca_en = now() + interval '20 minutes' where id = 'c0000000-0000-0000-0000-000000000001';
update public.perfiles set ubicacion_en = now() - interval '31 minutes' where id = '00000000-0000-0000-0000-000000000ca1';
set local role authenticated;
select pg_temp.soy('a1');
do $$ begin assert public.abrir_app('trece-telefono-1') -> 'solicitudes' = '{}', 'posición vieja'; end $$;
reset role;
update public.perfiles set ubicacion_en = null, ubicacion = null where id = '00000000-0000-0000-0000-000000000ca1';
set local role authenticated;
select pg_temp.soy('a1');
do $$ begin assert public.abrir_app('trece-telefono-1') -> 'solicitudes' = '{}', 'sin posición'; end $$;

-- 8. Licencia caducada: lo dice, y ninguna solicitud, igual que la función suelta.
reset role;
update public.perfiles set ubicacion_en = now(), ubicacion = 'SRID=4326;POINT(-79.951234 22.401234)'
where id = '00000000-0000-0000-0000-000000000ca1';
set local role authenticated;
select pg_temp.soy('a1');
do $$ begin
  assert jsonb_array_length(public.abrir_app('trece-telefono-1') #> '{solicitudes,filas}') = 1, 'antes de caducar la ve';
end $$;
reset role;
update public.ajustes set cobro_desde = now() - interval '60 days' where unica;
update public.licencias set desde = now() - interval '40 days', conductor_desde = now() - interval '40 days', hasta = now() - interval '6 days'
where usuario_id = '00000000-0000-0000-0000-000000000ca1';
set local role authenticated;
select pg_temp.soy('a1');
do $$
declare r jsonb := public.abrir_app('trece-telefono-1');
begin
  assert r #>> '{licencia,estado}' <> 'activa', r::text;
  assert r #> '{solicitudes,filas}' = '[]' and pg_temp.cerca() = '[]', r::text;
end $$;

reset role;
rollback;
\echo '✔ 13_abrir_conductor'
