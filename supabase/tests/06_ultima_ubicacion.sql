-- Pruebas de la última ubicación (A2): enviar_posicion(), antigüedad 12 / 30 min, orden, radio y tipo.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql
\ir _mapa.sql

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000006' || s)::uuid, 'ubic-' || s || '@prueba.test'
from unnest(array['c1', 'a1', 'a2', 'a3', 'a4', 'a5']) s;

-- Cliente en (-79.9600, 22.4000). 0,001° de longitud ≈ 103 m.
insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible) values
  ('00000000-0000-0000-0000-0000000006c1', 'Cliente', 'cliente', 'Ubicalandia', null, null, null, false),
  -- Reciente y lejos (~1,5 km)
  ('00000000-0000-0000-0000-0000000006a1', 'Reciente lejos', 'conductor', 'Ubicalandia',
   'SRID=4326;POINT(-79.9455 22.4000)', now() - interval '11 minutes 59 seconds', '+53 5 000 0001', true),
  -- Reciente y a media distancia (~1 km)
  ('00000000-0000-0000-0000-0000000006a2', 'Reciente medio', 'conductor', 'Ubicalandia',
   'SRID=4326;POINT(-79.9503 22.4000)', now(), '+53 5 000 0002', true),
  -- Al lado pero visto hace 29 min
  ('00000000-0000-0000-0000-0000000006a3', 'Antiguo cerca', 'conductor', 'Ubicalandia',
   'SRID=4326;POINT(-79.9599 22.4000)', now() - interval '29 minutes 30 seconds', '+53 5 000 0003', true),
  -- Hace 12 min y medio: ya va con los antiguos, aunque hace_min diga 12 (~500 m)
  ('00000000-0000-0000-0000-0000000006a4', 'Antiguo medio', 'conductor', 'Ubicalandia',
   'SRID=4326;POINT(-79.9551 22.4000)', now() - interval '12 minutes 30 seconds', '+53 5 000 0004', true),
  -- Al lado pero de hace más de 30 min: no sale
  ('00000000-0000-0000-0000-0000000006a5', 'Perdido', 'conductor', 'Ubicalandia',
   'SRID=4326;POINT(-79.9600 22.4001)', now() - interval '30 minutes 1 second', '+53 5 000 0005', true);

insert into public.vehiculos (conductor_id, tipo, marca, chapa, color, plazas) values
  ('00000000-0000-0000-0000-0000000006a1', 'auto', 'Lada', 'P000001', 'Azul', 4),
  ('00000000-0000-0000-0000-0000000006a2', 'moto', 'Suzuki', 'P000002', 'Roja', 1),
  ('00000000-0000-0000-0000-0000000006a3', 'bicitaxi', 'Techo verde', null, 'Verde', 2),
  ('00000000-0000-0000-0000-0000000006a4', 'moto', 'Honda', 'P000004', 'Negra', 1),
  ('00000000-0000-0000-0000-0000000006a5', 'moto', 'Honda', 'P000005', 'Negra', 1);
insert into public.licencias (usuario_id, hasta)
select conductor_id, now() + interval '30 days' from public.vehiculos where conductor_id::text like '%-0000000006a_';
update public.perfiles set disponible = true
where id::text like '00000000-0000-0000-0000-0000000006a_';

-- conductores_cercanos es interna: se prueba sin cambiar de rol.

-- 1. Primero los de hasta 12 min y luego los de hasta 30; en cada grupo, por distancia. Los de más de 30 no salen.
do $$
declare nombres text[]; minutos integer[];
begin
  select array_agg(right(c.conductor_id::text, 2) order by c.orden), array_agg(c.hace_min order by c.orden)
  into nombres, minutos
  from public.conductores_cercanos('SRID=4326;POINT(-79.9600 22.4000)'::extensions.geography, 'Ubicalandia')
       with ordinality c (conductor_id, distancia_m, hace_min, orden);
  assert nombres = array['a2', 'a1', 'a3', 'a4'], format('orden inesperado: %s', nombres);
  assert minutos = array[0, 11, 29, 12], format('minutos inesperados: %s', minutos);
end $$;

-- 2. El límite deja fuera a los antiguos, no a los recientes.
do $$
declare nombres text[];
begin
  select array_agg(right(conductor_id::text, 2)) into nombres
  from public.conductores_cercanos('SRID=4326;POINT(-79.9600 22.4000)'::extensions.geography, 'Ubicalandia',
                                   p_minimo => 1, p_limite => 2);
  assert nombres = array['a2', 'a1'], format('con límite 2 esperaba los recientes: %s', nombres);
end $$;

-- 3. Filtro por tipo.
do $$
declare nombres text[];
begin
  select array_agg(right(conductor_id::text, 2)) into nombres
  from public.conductores_cercanos('SRID=4326;POINT(-79.9600 22.4000)'::extensions.geography, 'Ubicalandia', 'bicitaxi');
  assert nombres = array['a3'], format('esperaba solo el bicitaxi: %s', nombres);
end $$;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000006c1", "role": "authenticated"}', true) \g /dev/null

-- 4. El mapa respeta el mismo orden y trae tipo y antigüedad.
do $$
declare tipos text[]; minutos integer[];
begin
  select array_agg(m.tipo::text order by m.orden), array_agg(m.hace_min order by m.orden) into tipos, minutos
  from pg_temp.transportes_en_mapa('SRID=4326;POINT(-79.9600 22.4000)'::extensions.geography, 'Ubicalandia')
       with ordinality m (lat, lon, distancia_m, tipo, hace_min, orden);
  assert tipos = array['moto', 'auto', 'bicitaxi', 'moto'], format('tipos inesperados: %s', tipos);
  assert minutos = array[0, 11, 29, 12], format('minutos inesperados: %s', minutos);
end $$;

-- 5. enviar_posicion(): guarda la posición con la hora del servidor y solo toca la fila propia.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000006a5", "role": "authenticated"}', true) \g /dev/null
do $$
begin
  perform public.enviar_posicion(22.4000, -79.9610);
end $$;
reset role;
do $$
declare n integer;
begin
  assert (select ubicacion_en = now() and round(extensions.st_y(ubicacion::extensions.geometry)::numeric, 4) = 22.4000
                 and round(extensions.st_x(ubicacion::extensions.geometry)::numeric, 4) = -79.9610
          from public.perfiles where id = '00000000-0000-0000-0000-0000000006a5'), 'la posición no se guardó bien';
  select count(*) into n from public.perfiles
  where id::text like '00000000-0000-0000-0000-0000000006a_' and ubicacion_en = now();
  assert n = 2, format('solo deberían ser de ahora la propia y la de a2; hay %s', n);
  assert pg_get_function_result('public.enviar_posicion(double precision, double precision)'::regprocedure) = 'void',
    'enviar_posicion no debería devolver nada';
end $$;

-- 6. Al mandarla, el que estaba perdido vuelve a salir.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000006c1", "role": "authenticated"}', true) \g /dev/null
do $$
begin
  assert exists (
    select 1 from pg_temp.transportes_en_mapa('SRID=4326;POINT(-79.9600 22.4000)'::extensions.geography, 'Ubicalandia')
    where hace_min = 0 and lon = -79.961), 'debería volver a salir';
end $$;

-- 7. La distancia sale de la posición redondeada y a 100 m.
do $$
declare r record;
begin
  for r in select * from pg_temp.transportes_en_mapa('SRID=4326;POINT(-79.9637 22.4021)'::extensions.geography, 'Ubicalandia') loop
    assert r.distancia_m = round(extensions.st_distance(
        extensions.st_setsrid(extensions.st_makepoint(r.lon, r.lat), 4326)::extensions.geography,
        'SRID=4326;POINT(-79.9637 22.4021)'::extensions.geography) / 100) * 100,
      format('distancia que no sale de la posición redondeada: %s', row_to_json(r));
  end loop;
end $$;

-- 8. Mover al conductor dentro de su celda de ~100 m no cambia NADA de lo que se ve, se consulte desde donde se
--    consulte (también en los bordes de los radios de 2, 5 y 10 km).
create function pg_temp.vistas() returns text language sql as $$
  select string_agg(coalesce((
    select json_agg(m)::text
    from pg_temp.transportes_en_mapa(
      ('SRID=4326;POINT(' || -79.9700 - km * 0.00971 - paso * 0.0001 || ' 22.4003)')::extensions.geography,
      'Ubicalandia', 'furgoneta') m), '-'), '|' order by km, paso)
  from unnest(array[0, 2, 5, 10]) km, generate_series(-12, 12) paso;
$$;
reset role;
update public.vehiculos set tipo = 'furgoneta', chapa = 'P000009'
where conductor_id = '00000000-0000-0000-0000-0000000006a3';
update public.perfiles set ubicacion_en = now(), ubicacion = 'SRID=4326;POINT(-79.9704 22.3996)'
where id = '00000000-0000-0000-0000-0000000006a3';
set local role authenticated;
select pg_temp.vistas() as antes \gset
reset role;
update public.perfiles set ubicacion = 'SRID=4326;POINT(-79.9696 22.4004)'
where id = '00000000-0000-0000-0000-0000000006a3';
set local role authenticated;
select pg_temp.vistas() = :'antes' as iguales, position('-|' in :'antes') > 0 and position('furgoneta' in :'antes') > 0 as util \gset
select set_config('prueba.iguales', :'iguales', true), set_config('prueba.util', :'util', true) \g /dev/null
do $$
begin
  assert current_setting('prueba.util')::boolean, 'la prueba debería cruzar el borde de los 10 km';
  assert current_setting('prueba.iguales')::boolean, 'se nota el movimiento dentro de la celda: la posición se puede deducir';
end $$;

-- 9. Fuera de rango o vacía se rechaza.
do $$
declare malo double precision[];
begin
  foreach malo slice 1 in array array[[91, 0], [-91, 0], [0, 181], [0, -181], [null, 0], [0, null],
                                      ['NaN', 0]]::double precision[][] loop
    begin
      perform public.enviar_posicion(malo[1], malo[2]);
      raise exception 'la posición % debería rechazarse', malo;
    exception when check_violation then null;
    end;
  end loop;
end $$;

-- 10. Los nombres antiguos ya no existen.
do $$
begin
  assert not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace
                     and proname in ('motoristas_cercanos', 'motos_en_mapa')), 'quedan funciones antiguas';
  assert to_regclass('public.motos') is null, 'queda la tabla motos';
  assert (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'completar_registro') = 1,
    'debería haber una sola completar_registro';
end $$;

-- 11. Sin sesión no se puede enviar.
reset role;
set local role anon;
do $$
begin
  begin
    perform public.enviar_posicion(22.4, -79.96);
    raise exception 'anon no debería poder enviar su posición';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
rollback;
