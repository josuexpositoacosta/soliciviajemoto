-- Pruebas de la limpieza por plazos (4.4): justo antes y justo después de los 12 meses, por lotes, y lo que no toca sigue entero.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-000000034' || quien)::uuid;
$$;
create function pg_temp.sol(n int) returns uuid language sql as $$
  select ('10000000-0000-0000-0034-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.ofe(n int) returns uuid language sql as $$
  select ('20000000-0000-0000-0034-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.quedan() returns text language sql as $$
  select coalesce(string_agg(n::text, ',' order by n), '') from generate_series(1, 40) n
  where exists (select 1 from public.solicitudes s where s.id = pg_temp.sol(n));
$$;

insert into auth.users (id, email)
select pg_temp.id(s), 'limpieza-' || s || '@prueba.test' from unnest(array['0c1', '0a1', '0a2']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible) values
  (pg_temp.id('0c1'), 'Clara', 'cliente', 'Limpialandia', '+53 5 340 0001', false),
  (pg_temp.id('0a1'), 'Ana', 'conductor', 'Limpialandia', '+53 5 340 0011', true),
  (pg_temp.id('0a2'), 'Abel', 'conductor', 'Limpialandia', '+53 5 340 0012', true);

-- Con su oferta aceptada, otra rechazada y el conductor elegido, si tiene conductor.
create function pg_temp.viaje(n int, el_estado public.estado_solicitud, creada timestamptz, recogida timestamptz, cerrada timestamptz, con boolean)
returns void language plpgsql as $$
begin
  insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, creada_en, caduca_en, recogida_en, cerrada_en, cancelada_por, conductor_id)
  values (pg_temp.sol(n), pg_temp.id('0c1'), 'SRID=4326;POINT(-79.95 22.4)', 'Limpialandia', el_estado, creada, creada + interval '30 minutes',
          recogida, cerrada, case when el_estado = 'cancelada' then 'cliente'::public.parte_viaje end, case when con then pg_temp.id('0a1') end);
  if con then
    insert into public.ofertas (id, solicitud_id, conductor_id, precio, moneda, distancia_m, estado, creada_en) values
      (pg_temp.ofe(n), pg_temp.sol(n), pg_temp.id('0a1'), 100, 'CUP', 100, 'aceptada', creada),
      (pg_temp.ofe(100 + n), pg_temp.sol(n), pg_temp.id('0a2'), 120, 'CUP', 100, 'rechazada', creada);
    update public.solicitudes set oferta_aceptada_id = pg_temp.ofe(n) where id = pg_temp.sol(n);
    insert into public.pedidos_preferidos (solicitud_id, conductor_id, hasta) values (pg_temp.sol(n), pg_temp.id('0a1'), creada);
  end if;
end $$;

-- Justo dentro del plazo: 1 a 7. Pasado por un segundo: 11 a 15.
do $$
declare
  corte timestamptz := now() - interval '12 months';
  dentro timestamptz := corte + interval '1 second';
  fuera timestamptz := corte - interval '1 second';
  antes timestamptz := corte - interval '1 day';
begin
  perform pg_temp.viaje(1, 'completada', antes, antes, dentro, true);
  perform pg_temp.viaje(2, 'cancelada', antes, antes, dentro, true);
  perform pg_temp.viaje(3, 'cancelada', antes, null, dentro, false);
  perform pg_temp.viaje(4, 'caducada', antes, null, corte, false);
  -- Sin cerrar: cuenta desde 12 h después de la recogida.
  perform pg_temp.viaje(5, 'asignada', antes, dentro - interval '12 hours', null, true);
  -- En curso, y una abierta que nadie cerró aunque sea vieja.
  perform pg_temp.viaje(6, 'asignada', now(), now(), null, true);
  perform pg_temp.viaje(7, 'abierta', antes, null, null, false);
  perform pg_temp.viaje(11, 'completada', antes, antes, fuera, true);
  perform pg_temp.viaje(12, 'cancelada', antes, antes, fuera, true);
  perform pg_temp.viaje(13, 'cancelada', antes, null, fuera, false);
  perform pg_temp.viaje(14, 'caducada', antes, null, fuera, false);
  perform pg_temp.viaje(15, 'asignada', antes, fuera - interval '12 hours', null, true);
end $$;

insert into public.conductores_guardados (cliente_id, conductor_id, guardado_en) values (pg_temp.id('0c1'), pg_temp.id('0a1'), now() - interval '3 years');
insert into public.contactos (id, cliente_id, conductor_id, medio, en, dia)
values (gen_random_uuid(), pg_temp.id('0c1'), pg_temp.id('0a1'), 'llamada', now() - interval '12 months 5 days', (now() - interval '12 months 5 days')::date);
insert into public.pagos (id, medio, estado, importe, moneda, numero, fecha, usuario_id, recibido_en, resuelto_en)
values (pg_temp.sol(900), 'transferencia', 'rechazado', 500, 'CUP', 'FALSO34000001', (now() - interval '4 years')::date, pg_temp.id('0a1'), now() - interval '4 years', now() - interval '4 years');
create temp table foto as
  select (select count(*) from public.telefonos_usados) as usados, (select count(*) from public.licencias) as licencias,
         (select count(*) from public.dispositivos) as dispositivos;

-- Lo que se ve del archivo, antes de limpiar.
create function pg_temp.archivo() returns text language sql as $$
  select string_agg(right(v.id::text, 2), ',' order by v.id) from public.viajes_de(pg_temp.id('0c1')) v;
$$;
create temp table visto as select pg_temp.archivo() as antes;

-- De uno en uno: nunca más que el tope, y la siguiente pasada sigue donde quedó.
do $$
declare
  pasadas integer := 0;
begin
  assert privado.olvidar_viajes(0) = 0 and pg_temp.quedan() = '1,2,3,4,5,6,7,11,12,13,14,15', pg_temp.quedan();
  while privado.olvidar_viajes(1) = 1 loop
    pasadas := pasadas + 1;
    assert pasadas < 1000, 'no acaba';
  end loop;
  assert pasadas >= 5, format('pasadas: %s', pasadas);
  assert pg_temp.quedan() = '1,2,3,4,5,6,7', pg_temp.quedan();
  assert privado.olvidar_viajes() = 0, 'repetirla no borra más';
end $$;

do $$
declare
  f record;
begin
  assert (select antes from visto) = '01,02,05' and pg_temp.archivo() = '01,02,05', pg_temp.archivo();
  -- Con el pedido se van sus ofertas y el elegido; los de los demás siguen.
  assert not exists (select 1 from public.ofertas o where o.id in (pg_temp.ofe(11), pg_temp.ofe(111), pg_temp.ofe(12), pg_temp.ofe(15)));
  assert (select count(*) from public.ofertas o where o.conductor_id in (pg_temp.id('0a1'), pg_temp.id('0a2'))) = 8, 'ofertas de 1, 2, 5 y 6';
  assert (select count(*) from public.pedidos_preferidos p where p.conductor_id = pg_temp.id('0a1')) = 4;
  assert (select s.oferta_aceptada_id from public.solicitudes s where s.id = pg_temp.sol(6)) = pg_temp.ofe(6), 'el viaje en curso, entero';
  -- Lo que no toca.
  assert exists (select 1 from public.conductores_guardados g where g.cliente_id = pg_temp.id('0c1')), 'Mis conductores';
  assert exists (select 1 from public.contactos c where c.cliente_id = pg_temp.id('0c1')), 'contactos: 13 meses';
  assert exists (select 1 from public.pagos g where g.id = pg_temp.sol(900) and g.usuario_id = pg_temp.id('0a1')), 'pagos: 5 años';
  select * into f from foto;
  assert f.usados = (select count(*) from public.telefonos_usados) and f.licencias = (select count(*) from public.licencias)
     and f.dispositivos = (select count(*) from public.dispositivos), 'una sola prueba';
end $$;

-- Eventos: el corte, por lotes, y el total de cada mes en hora de Cuba.
insert into public.eventos_uso (usuario_id, tipo, momento)
select pg_temp.id('0c1'), t::public.tipo_evento, m from (values
  ('inicio', now() - interval '12 months' + interval '1 second'), ('inicio', now() - interval '12 months'),
  ('oferta', now() - interval '12 months' - interval '1 second'),
  -- El 1 de marzo a las 4:59 en UTC aún es febrero en Cuba; a las 5:00, ya marzo.
  ('inicio', '2001-03-01 04:59+00'), ('inicio', '2001-03-01 05:00+00'), ('inicio', '2001-03-10 12:00+00'), ('llamada', '2001-03-10 12:00+00')) x(t, m);
do $$
declare
  dado integer;
begin
  -- El primer lote parte marzo por la mitad: el segundo suma sobre lo que había.
  assert privado.olvidar_eventos(2) = 2;
  assert (select string_agg(mes || ' ' || tipo || ' ' || veces, ', ' order by mes, tipo) from privado.uso_mensual where mes < '2002-01-01')
         = '2001-02-01 inicio 1, 2001-03-01 inicio 1';
  loop
    dado := privado.olvidar_eventos(2);
    exit when dado = 0;
  end loop;
  assert (select string_agg(mes || ' ' || tipo || ' ' || veces, ', ' order by mes, tipo) from privado.uso_mensual where mes < '2002-01-01')
         = '2001-02-01 inicio 1, 2001-03-01 inicio 2, 2001-03-01 llamada 1';
  assert (select count(*) from public.eventos_uso e where e.usuario_id = pg_temp.id('0c1')) = 2, 'los dos que aún están en plazo';
end $$;

-- El registro: una línea por pasada, que se olvida a los 30 días, y nadie de fuera lo ve.
insert into privado.limpiezas (en, que, filas) values
  (now() - interval '30 days' - interval '1 second', 'viajes', 77701), (now() - interval '30 days' + interval '1 second', 'viajes', 77702);
do $$
declare
  antes integer := (select count(*) from privado.limpiezas);
begin
  perform privado.olvidar_viajes();
  assert (select count(*) from privado.limpiezas) = antes, 'una menos y una más';
  assert (select array_agg(filas) from privado.limpiezas where filas > 77700) = '{77702}';
  assert not has_schema_privilege('authenticated', 'privado', 'usage') and not has_table_privilege('authenticated', 'privado.uso_mensual', 'select')
     and not has_function_privilege('authenticated', 'privado.olvidar_viajes(integer)', 'execute')
     and not has_function_privilege('anon', 'privado.olvidar_eventos(integer)', 'execute');
  assert (select count(*) from cron.job where jobname in ('olvidar-viajes', 'olvidar-eventos') and active) = 2, 'programadas';
end $$;

rollback;
\echo '✔ 34 limpieza por plazos'
