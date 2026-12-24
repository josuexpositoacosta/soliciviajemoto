-- Pruebas del día a día del conductor (L2): recogida aproximada, «Ya llegué», terminar y cancelar como cliente, «Mi día» y
-- rechazar solo las ofertas vistas. Las que van a la vez están en simultaneas.sh.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

-- c1 y c2 clientes · a1 y a2 motos, a1 al este y a2 al norte de la recogida
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000009' || s)::uuid, 'dia-' || s || '@prueba.test'
from unnest(array['c1', 'c2', 'a1', 'a2']) s;

insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible) values
  ('00000000-0000-0000-0000-0000000009c1', 'Clara', 'cliente', 'Dialandia', null, null, '+53 5 900 0001', false),
  ('00000000-0000-0000-0000-0000000009c2', 'Carlos', 'cliente', 'Dialandia', null, null, null, false),
  ('00000000-0000-0000-0000-0000000009a1', 'Ana', 'conductor', 'Dialandia',
   'SRID=4326;POINT(-79.95037 22.40012)', now(), '+53 5 900 0011', true),
  ('00000000-0000-0000-0000-0000000009a2', 'Abel', 'conductor', 'Dialandia',
   'SRID=4326;POINT(-79.96037 22.41012)', now(), '+53 5 900 0012', true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color, plazas) values
  ('00000000-0000-0000-0000-0000000009a1', 'moto', 'Suzuki', 'P900001', 'Roja', 1),
  ('00000000-0000-0000-0000-0000000009a2', 'moto', 'Honda', 'P900002', 'Negra', 1);
insert into public.licencias (usuario_id, hasta)
select id, now() + interval '30 days' from public.perfiles where id::text like '00000000-0000-0000-0000-0000000009%';
update public.perfiles set disponible = true where id::text like '00000000-0000-0000-0000-0000000009a_';

-- Ayudas de la prueba: entrar como otro usuario y comprobar que una orden falla con un código.
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object(
    'sub', '00000000-0000-0000-0000-0000000009' || quien, 'role', 'authenticated')::text, true);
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
grant execute on function pg_temp.soy, pg_temp.falla to authenticated, anon;

set local role authenticated;

-- 1. La recogida y el destino salen redondeados a la cuadrícula; los dos conductores y todas las consultas ven lo mismo.
do $$
declare r record; r2 record;
begin
  perform pg_temp.soy('c1');
  perform public.pedir_viaje('90000000-0000-0000-0000-0000000000c1', 22.40012, -79.96037, 'Dialandia',
    'Frente al parque', 'Hospital', 22.41234, -79.97123);
  perform pg_temp.soy('a1');
  select * into strict r from public.solicitudes_cercanas();
  assert (r.lat, r.lon, r.destino_lat, r.destino_lon) = (22.3995, -79.9605, 22.4130, -79.9710), format('puntos: %s', r);
  assert to_jsonb(r)::text !~ '22\.40012|79\.96037|22\.41234|79\.97123', format('se escapa un punto exacto: %s', to_jsonb(r));
  select * into strict r2 from public.solicitudes_cercanas();
  assert r2 = r, 'repetir debería dar lo mismo';
  perform pg_temp.soy('a2');
  select * into strict r2 from public.solicitudes_cercanas();
  assert (r2.lat, r2.lon) = (r.lat, r.lon), 'el otro conductor debería ver el mismo punto';
end $$;

-- 2. Mover la recogida exacta dentro de su cuadro no cambia nada de lo que ve el conductor, ni la distancia de la oferta;
--    tampoco desde el borde de los 10 km. La distancia es la que hay hasta el punto enseñado.
reset role;
do $$
declare
  base jsonb;
  ahora jsonb;
  esquina text;
  desde text;
begin
  foreach desde in array array['-79.95037 22.40012', '-79.96037 22.41012', '-79.96037 22.48912', '-79.96037 22.48987'] loop
    update public.perfiles set ubicacion = ('SRID=4326;POINT(' || desde || ')')::extensions.geography
    where id = '00000000-0000-0000-0000-0000000009a1';
    base := null;
    foreach esquina in array array['-79.9605 22.3995', '-79.9612 22.3988', '-79.9598 22.4002', '-79.9612 22.4002', '-79.9598 22.3988'] loop
      update public.solicitudes set origen = ('SRID=4326;POINT(' || esquina || ')')::extensions.geography
      where id = '90000000-0000-0000-0000-0000000000c1';
      perform pg_temp.soy('a1');
      select coalesce(jsonb_agg(to_jsonb(x)), '[]') into ahora from public.solicitudes_cercanas() x;
      base := coalesce(base, ahora);
      assert ahora = base, format('desde %s, la esquina %s se distingue: %s', desde, esquina, ahora);
    end loop;
  end loop;
  update public.perfiles set ubicacion = 'SRID=4326;POINT(-79.95037 22.40012)'
  where id = '00000000-0000-0000-0000-0000000009a1';
  update public.solicitudes set origen = 'SRID=4326;POINT(-79.96037 22.40012)'
  where id = '90000000-0000-0000-0000-0000000000c1';
end $$;
set local role authenticated;
do $$
declare r record;
begin
  perform pg_temp.soy('a1');
  select * into strict r from public.solicitudes_cercanas();
  assert r.distancia_m = 1100, format('distancia hasta el punto enseñado: %s', r.distancia_m);
  perform public.enviar_oferta('90000000-0000-0000-0000-0000000000f1', '90000000-0000-0000-0000-0000000000c1', 300, 'CUP', 8);
  assert (select distancia_m from public.ofertas where id = '90000000-0000-0000-0000-0000000000f1') = r.distancia_m,
    'la oferta debería llevar la misma distancia que la lista';
end $$;

-- 3. Rechazar solo las vistas: la que llegó después se queda. Una lista vacía o con ofertas ajenas no rechaza nada.
do $$
begin
  perform pg_temp.soy('a2');
  perform public.enviar_oferta('90000000-0000-0000-0000-0000000000f2', '90000000-0000-0000-0000-0000000000c1', 250, 'CUP', 5);
  perform pg_temp.soy('c1');
  perform public.rechazar_ofertas('90000000-0000-0000-0000-0000000000c1', '{}');
  perform public.rechazar_ofertas('90000000-0000-0000-0000-0000000000c1', array['90000000-0000-0000-0000-0000000000f9']::uuid[]);
  assert (select count(*) from public.ofertas_recibidas('90000000-0000-0000-0000-0000000000c1')) = 2, 'no debería rechazar ninguna';
  perform public.rechazar_ofertas(p_solicitud => '90000000-0000-0000-0000-0000000000c1',
    p_ofertas => array['90000000-0000-0000-0000-0000000000f1']::uuid[]);
  assert (select array_agg(id) from public.ofertas_recibidas('90000000-0000-0000-0000-0000000000c1'))
    = array['90000000-0000-0000-0000-0000000000f2']::uuid[], 'debería quedar solo la que no había visto';
  perform pg_temp.soy('c2');
  perform pg_temp.falla($q$select public.rechazar_ofertas('90000000-0000-0000-0000-0000000000c1', array['90000000-0000-0000-0000-0000000000f2']::uuid[])$q$, 'PT404');
  -- Como la llama la app anterior: todas.
  perform pg_temp.soy('c1');
  perform public.rechazar_ofertas(p_solicitud => '90000000-0000-0000-0000-0000000000c1');
  assert (select count(*) from public.ofertas_recibidas('90000000-0000-0000-0000-0000000000c1')) = 0, 'sin lista, todas';
end $$;

-- 4. «Ya llegué»: solo el conductor asignado, una vez, y se ve en el viaje de los dos y en la fila del cliente.
do $$
declare hora timestamptz; r record;
begin
  perform pg_temp.soy('a1');
  perform public.enviar_oferta('90000000-0000-0000-0000-0000000000f3', '90000000-0000-0000-0000-0000000000c1', 300, 'CUP', 8);
  perform pg_temp.falla($q$select public.ya_llegue('90000000-0000-0000-0000-0000000000c1')$q$, 'PT404');
  perform pg_temp.soy('c1');
  select * into strict r from public.aceptar_oferta('90000000-0000-0000-0000-0000000000f3');
  assert r.llegada_en is null and r.chapa = 'P900001', format('recién aceptado: %s', r);
  perform pg_temp.falla($q$select public.ya_llegue('90000000-0000-0000-0000-0000000000c1')$q$, 'PT404');
  perform pg_temp.soy('a2');
  perform pg_temp.falla($q$select public.ya_llegue('90000000-0000-0000-0000-0000000000c1')$q$, 'PT404');
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select public.ya_llegue(null)$q$, 'PT404');
  hora := public.ya_llegue('90000000-0000-0000-0000-0000000000c1');
  assert hora = now(), 'debería ser la hora de ahora';
  assert (select llegada_en from public.viaje_actual()) = hora, 'lo ve el conductor';
  perform pg_temp.soy('c1');
  assert (select llegada_en from public.viaje_actual()) = hora, 'lo ve el cliente';
  assert (select llegada_en from public.solicitudes) = hora, 'y en su solicitud';
end $$;
reset role;
update public.solicitudes set llegada_en = now() - interval '5 minutes' where id = '90000000-0000-0000-0000-0000000000c1';
set local role authenticated;
do $$
begin
  perform pg_temp.soy('a1');
  assert public.ya_llegue('90000000-0000-0000-0000-0000000000c1') = now() - interval '5 minutes', 'repetir no cambia la hora';
  -- 5. El cliente termina el viaje; repetir «Ya llegué» tarde no falla ni lo reabre.
  perform pg_temp.soy('c1');
  perform public.terminar_viaje('90000000-0000-0000-0000-0000000000c1');
  assert (select estado from public.solicitudes) = 'completada', 'el cliente puede terminar';
  perform pg_temp.soy('a1');
  perform public.ya_llegue('90000000-0000-0000-0000-0000000000c1');
  perform public.terminar_viaje('90000000-0000-0000-0000-0000000000c1');
  perform pg_temp.soy('c1');
  assert (select estado from public.solicitudes) = 'completada', 'sigue terminado';
end $$;

-- 6. Con la recogida a más de 2 h no se puede decir que llegó; cancelado por el cliente, tampoco.
do $$
begin
  perform pg_temp.soy('c2');
  perform public.pedir_viaje('90000000-0000-0000-0000-0000000000c2', 22.4, -79.96, 'Dialandia', p_hora => now() + interval '3 hours');
  perform pg_temp.soy('a1');
  perform public.enviar_oferta('90000000-0000-0000-0000-0000000000f4', '90000000-0000-0000-0000-0000000000c2', 100, 'CUP');
  assert (select destino_lat is null and destino_lon is null and lat is not null from public.solicitudes_cercanas()), 'sin punto de destino';
  perform pg_temp.soy('c2');
  perform public.aceptar_oferta('90000000-0000-0000-0000-0000000000f4');
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select public.ya_llegue('90000000-0000-0000-0000-0000000000c2')$q$, '23514');
  perform pg_temp.soy('c2');
  perform public.cancelar_solicitud('90000000-0000-0000-0000-0000000000c2');
  assert (select estado = 'cancelada' and cancelada_por = 'cliente' from public.solicitudes), 'el cliente cancela un viaje aceptado';
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select public.ya_llegue('90000000-0000-0000-0000-0000000000c2')$q$, 'PT409');
end $$;

-- 7. «Mi día»: por moneda, con el día y la semana de Cuba; ni cancelados, ni de otros, ni de la semana pasada.
reset role;
do $$
declare
  hoy timestamp := date_trunc('day', now() at time zone 'America/Havana');
  lunes timestamp := date_trunc('week', now() at time zone 'America/Havana');
begin
  delete from public.solicitudes where id::text like '90000000-%';
  insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, conductor_id, recogida_en, cerrada_en, cancelada_por)
  select ('90000000-0000-0000-0000-0000000001' || lpad(n::text, 2, '0'))::uuid, '00000000-0000-0000-0000-0000000009c1',
         'SRID=4326;POINT(-79.96 22.4)', 'Dialandia', estado::public.estado_solicitud,
         ('00000000-0000-0000-0000-0000000009' || quien)::uuid, cuando at time zone 'America/Havana',
         cuando at time zone 'America/Havana', case when estado = 'cancelada' then 'conductor'::public.parte_viaje end
  from (values
    (1, 'completada', 'a1', hoy),                             -- la medianoche de Cuba ya es hoy
    (2, 'completada', 'a1', hoy + interval '1 minute'),
    (3, 'completada', 'a1', hoy + interval '1 minute'),       -- en USD
    (4, 'completada', 'a1', lunes),                           -- esta semana; si hoy es lunes, también hoy
    (5, 'completada', 'a1', lunes - interval '1 minute'),     -- la semana pasada
    (6, 'cancelada', 'a1', hoy + interval '1 minute'),
    (7, 'completada', 'a2', hoy + interval '1 minute')
  ) x (n, estado, quien, cuando);
  insert into public.ofertas (id, solicitud_id, conductor_id, precio, moneda, distancia_m, estado)
  select replace(s.id::text, '90000000', '90000001')::uuid, s.id, s.conductor_id,
         case right(s.id::text, 1) when '1' then 100.50 when '2' then 200 when '3' then 5 when '4' then 40 else 1000 end,
         case right(s.id::text, 1) when '3' then 'USD' else 'CUP' end, 100, 'aceptada'
  from public.solicitudes s where s.id::text like '90000000-%';
  update public.solicitudes set oferta_aceptada_id = replace(id::text, '90000000', '90000001')::uuid where id::text like '90000000-%';
end $$;
set local role authenticated;
do $$
declare
  r record;
  -- Los lunes, el viaje «del lunes» también es de hoy.
  es_lunes boolean := extract(isodow from now() at time zone 'America/Havana') = 1;
begin
  perform pg_temp.soy('a1');
  assert (select array_agg(moneda) from public.mi_dia()) = array['CUP', 'USD'], 'una fila por moneda, la más usada primero';
  select * into strict r from public.mi_dia() where moneda = 'CUP';
  assert (r.viajes_semana, r.ganado_semana) = (3, 340.50), format('semana en CUP: %s', r);
  assert (r.viajes_hoy, r.ganado_hoy) = (case when es_lunes then 3 else 2 end, case when es_lunes then 340.50 else 300.50 end),
    format('hoy en CUP: %s', r);
  select * into strict r from public.mi_dia() where moneda = 'USD';
  assert (r.viajes_hoy, r.ganado_hoy, r.viajes_semana, r.ganado_semana) = (1, 5::numeric, 1, 5::numeric), format('USD: %s', r);
  -- La hora de la conexión no cuenta.
  set local timezone = 'Asia/Tokyo';
  assert (select ganado_semana from public.mi_dia() where moneda = 'CUP') = 340.50, 'debería ser la semana de Cuba';
  set local timezone = 'UTC';
  perform pg_temp.soy('c1');
  assert (select count(*) from public.mi_dia()) = 0, 'el cliente no ganó nada';
end $$;

-- 8. Nadie usa las internas, y sin entrar no se usa ninguna.
do $$
begin
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select public.punto_aproximado(null)$q$, '42501');
  perform pg_temp.falla($q$select public.distancia_aproximada(null, null)$q$, '42501');
  perform pg_temp.falla($q$select public.datos_de_viaje('00000000-0000-0000-0000-0000000009a1')$q$, '42501');
  perform pg_temp.falla($q$update public.solicitudes set llegada_en = now()$q$, '42501');
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.falla($q$select public.ya_llegue('90000000-0000-0000-0000-000000000101')$q$, '42501');
end $$;
set local role anon;
do $$
begin
  perform pg_temp.falla($q$select public.solicitudes_cercanas()$q$, '42501');
  perform pg_temp.falla($q$select public.ya_llegue('90000000-0000-0000-0000-000000000101')$q$, '42501');
  perform pg_temp.falla($q$select public.mi_dia()$q$, '42501');
  perform pg_temp.falla($q$select public.rechazar_ofertas('90000000-0000-0000-0000-000000000101')$q$, '42501');
end $$;

rollback;
\echo '✔ 08_dia_conductor'
