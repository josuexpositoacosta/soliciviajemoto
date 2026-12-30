-- Pruebas de que decide la distancia y no el nombre de la ciudad (M3). Datos inventados, en el mar: lejos de los de verdad y de las demás pruebas.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql
\ir _mapa.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000670' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')::text, true);
$$;
create function pg_temp.base(orden text) returns void language plpgsql security definer as $$ begin execute orden; end $$;
-- Un punto a tantos metros al norte de la recogida.
create function pg_temp.a_metros(m float8) returns extensions.geography language sql as $$
  select extensions.st_project('SRID=4326;POINT(-81 20.5)'::extensions.geography, m, 0);
$$;
create function pg_temp.mover(quien text, m float8) returns void language sql security definer as $$
  update public.perfiles set ubicacion = pg_temp.a_metros(m), ubicacion_en = now() where id = pg_temp.id(quien);
$$;
create function pg_temp.lo_ve(quien text, pedido uuid) returns boolean language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return exists (select 1 from public.solicitudes_cercanas() s where s.id = pedido);
end $$;
create function pg_temp.puede_dar_precio(quien text, pedido uuid) returns boolean language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  perform public.enviar_oferta(gen_random_uuid(), pedido, 100, 'CUP');
  return true;
exception when sqlstate 'PT404' then return false;
end $$;
create function pg_temp.cuantos_lo_llevan(pedido uuid) returns integer language sql security definer as $$
  select privado.cuantos_lo_llevan(s) from public.solicitudes s where s.id = pedido;
$$;

-- ad, administrador · c1 y a2 son de «Velasco»; a1, de «Gibara», vive a 500 m de c1. a2 está a 30 km.
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'distancia-' || s || '@prueba.test', case s when 'ad' then '{"rol": "admin"}' else '{}' end::jsonb from unnest(array['c1', 'a1', 'a2', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en) values
  (pg_temp.id('c1'), 'Clara', 'cliente', 'Velasco', '+53 5 967 0001', false, pg_temp.a_metros(0), now()),
  (pg_temp.id('a1'), 'Ana', 'conductor', 'Gibara', '+53 5 967 0002', true, pg_temp.a_metros(500), now()),
  (pg_temp.id('a2'), 'Abel', 'conductor', 'Velasco', '+53 5 967 0003', true, pg_temp.a_metros(30000), now());
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(s), 'moto', 'Suzuki', 'P96700' || right(s, 1), 'Roja' from unnest(array['a1', 'a2']) s;
insert into public.dispositivos (usuario_id, instalacion_id, version_app)
select pg_temp.id(s), 'distancia-' || s, '0.3.0' from unnest(array['c1', 'a1', 'a2']) s;
insert into public.licencias (usuario_id, hasta) select pg_temp.id(s), now() + interval '30 days' from unnest(array['c1', 'a1', 'a2']) s
on conflict do nothing;
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
update public.funciones set encendida = false where clave = 'niveles';
update public.funciones set valores = '{}' where clave = 'cercania';
update public.funciones set encendida = true, valores = '{}', desde_version = '0.3.0' where clave = 'domicilio';
update public.perfiles set disponible = true where id in (pg_temp.id('a1'), pg_temp.id('a2'));
insert into public.fichas_publicas (id, conductor_id) values ('distancia-a1', pg_temp.id('a1')), ('distancia-a2', pg_temp.id('a2'));
set local role authenticated;

-- 1. Dos vecinos con ciudades distintas se ven y completan el viaje. El de la misma ciudad a 30 km ni lo ve, ni puede, ni se cuenta.
do $$
declare viaje uuid := gen_random_uuid(); oferta uuid := gen_random_uuid(); r record;
begin
  perform pg_temp.soy('c1');
  assert (select array_agg(t.ficha) from pg_temp.transportes_en_mapa(pg_temp.a_metros(0), 'Velasco', null, 10000) t) = '{distancia-a1}', 'en el mapa, solo a1';
  select * into strict r from public.pedir_viaje(viaje, 20.5, -81, 'Velasco', p_ficha => 'distancia-a1');
  assert r.conductores_cerca = 1 and r.preferente_hasta is not null, format('se cuenta y puede ser el elegido: %s', r);
  assert pg_temp.lo_ve('a1', viaje) and not pg_temp.lo_ve('a2', viaje);
  assert not pg_temp.puede_dar_precio('a2', viaje), 'a 30 km no puede dar precio';
  perform pg_temp.soy('a1');
  perform public.enviar_oferta(oferta, viaje, 200, 'CUP', 5);
  perform pg_temp.soy('c1');
  assert (select array_agg(o.id) from public.ofertas_recibidas(viaje) o) = array[oferta];
  perform public.aceptar_oferta(oferta);
  perform pg_temp.soy('a1');
  perform public.terminar_viaje(viaje);
  perform pg_temp.soy('c1');
  assert (select estado = 'completada' and ciudad = 'Velasco' from public.solicitudes where id = viaje), 'terminado, con su ciudad para enseñarla';
  -- Elegir a uno de su ciudad a 30 km: el pedido sale normal, para todos.
  assert (select p.preferente_hasta is null from public.pedir_viaje(gen_random_uuid(), 20.5, -81, 'Velasco', p_ficha => 'distancia-a2') p), 'a 30 km no puede ser el elegido';
  perform public.cancelar_solicitud(s.id) from public.solicitudes s where s.cliente_id = auth.uid() and s.estado = 'abierta';
end $$;

-- 2. Las reglas casan alrededor de los 10 km: quien lo ve puede dar precio y se le cuenta; quien no, ninguna de las tres.
do $$
declare pedido uuid := gen_random_uuid(); m integer; ve boolean; r record;
begin
  perform pg_temp.soy('c1');
  select * into strict r from public.pedir_domicilio(p_id => pedido, p_lat => 20.5, p_lon => -81, p_ciudad => 'Velasco',
    p_referencia => 'El parque', p_destino => 'Calle 1', p_destino_lat => 20.51, p_destino_lon => -81.01, p_domicilio => '{"tipo": "Paquete",
    "tamano": "Una caja", "recibe": "Marta", "telefono": "+53 5 000 6700", "paga": "manda", "cerca": "Calle 1"}');
  assert r.conductores_cerca = 1, 'un domicilio cuenta al vecino de otra ciudad';
  assert not pg_temp.lo_ve('a2', pedido) and not pg_temp.puede_dar_precio('a2', pedido), 'a 30 km, aunque sea de su ciudad';
  foreach m in array array[500, 9700, 9900, 10000, 10100, 10300, 10600, 30000] loop
    perform pg_temp.mover('a1', m);
    ve := pg_temp.lo_ve('a1', pedido);
    assert ve = pg_temp.puede_dar_precio('a1', pedido) and ve::integer = pg_temp.cuantos_lo_llevan(pedido), format('a %s m no casan', m);
    assert case when m <= 9700 then ve when m >= 10300 then not ve else true end, format('a %s m: %s', m, ve);
  end loop;
end $$;

-- 3. El límite se cambia desde control y vale para todas las reglas: a 20 km, con 25 lo ve y puede dar precio; con 10, no.
create function pg_temp.pon_km(km integer) returns void language plpgsql as $$
declare marca timestamptz;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id('ad'), 'role', 'authenticated', 'app_metadata', jsonb_build_object('rol', 'admin'))::text, true);
  select (f ->> 'cambiada_en')::timestamptz into strict marca from jsonb_array_elements(public.control_funciones() -> 'funciones') f where f ->> 'clave' = 'cercania';
  perform public.control_cambiar_funcion('cercania', marca, jsonb_build_object('cer_km', km));
end $$;
create function pg_temp.en_el_mapa(radio integer) returns integer language plpgsql as $$
begin
  perform pg_temp.soy('c1');
  return (select count(*) from pg_temp.transportes_en_mapa(pg_temp.a_metros(0), 'Velasco', null, radio));
end $$;
do $$
declare pedido uuid; km integer; ve boolean;
begin
  perform pg_temp.soy('c1');
  select s.id into strict pedido from public.solicitudes s where s.cliente_id = auth.uid() and s.estado = 'abierta';
  perform pg_temp.mover('a1', 20000);
  foreach km in array array[10, 25, 10] loop
    if km <> 10 or pg_temp.lo_ve('a1', pedido) then perform pg_temp.pon_km(km); end if;
    ve := km = 25;
    assert pg_temp.lo_ve('a1', pedido) = ve, format('con %s km, verlo', km);
    assert pg_temp.puede_dar_precio('a1', pedido) = ve, format('con %s km, dar precio', km);
    assert pg_temp.cuantos_lo_llevan(pedido) = ve::integer, format('con %s km, contarlo', km);
    -- Sin radio, y con todo el que haya, como lo pide la app nueva.
    assert pg_temp.en_el_mapa(null) = ve::integer and pg_temp.en_el_mapa(1 << 30) = ve::integer, format('con %s km, en el mapa', km);
    assert pg_temp.en_el_mapa(10000) = 0, 'la app instalada pide 10 km y no recibe a nadie de más lejos';
    assert not pg_temp.lo_ve('a2', pedido), 'a 30 km, nunca';
    assert public.funciones_al_telefono('0.3.0', '') -> 'cercania' = jsonb_build_object('cer_km', km), 'la app sabe la cifra de verdad';
  end loop;
  -- Fuera de los límites no se guarda.
  foreach km in array array[4, 51] loop
    begin
      perform pg_temp.pon_km(km);
      assert false, 'tenía que fallar';
    exception when invalid_parameter_value then null;
    end;
  end loop;
end $$;

-- 4. Con miles de personas repartidas por Cuba, los cercanos salen del índice de la posición, sin recorrer la tabla, y las respuestas no
-- pasan de su tope aunque alrededor haya ciudades de todos los nombres.
reset role;
insert into auth.users (id, email)
select ('00000000-0000-0000-0067-' || lpad(n::text, 12, '0'))::uuid, 'distancia-' || n || '@prueba.test' from generate_series(1, 5000) n;
-- Uno de cada diez, a menos de 9 km de c1; los demás, a lo largo de 800 km. Uno de cada cuatro es conductor.
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select ('00000000-0000-0000-0067-' || lpad(n::text, 12, '0'))::uuid, 'Persona', case when n % 4 = 0 then 'conductor' else 'cliente' end::public.rol_usuario,
  'Ciudad ' || n % 7, '+53 5 967 1000', n % 4 = 0,
  case when n % 10 < 1 or n % 40 = 4 then extensions.st_project(pg_temp.a_metros(0), 100 + 8900.0 * (n % 97) / 97, n)
    else extensions.st_setsrid(extensions.st_makepoint(-84 + 8.0 * n / 5000, 21 + (n % 100) / 100.0), 4326)::extensions.geography end, now()
from generate_series(1, 5000) n;
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select p.id, 'moto', 'Jawa', 'L' || right(p.id::text, 6), 'Azul' from public.perfiles p where p.id::text like '00000000-0000-0000-0067-%' and p.rol = 'conductor';
insert into public.licencias (usuario_id, hasta)
select p.id, now() + interval '30 days' from public.perfiles p where p.id::text like '00000000-0000-0000-0067-%' on conflict do nothing;
update public.perfiles set disponible = true where id::text like '00000000-0000-0000-0067-%' and rol = 'conductor';
insert into public.solicitudes (id, cliente_id, origen, ciudad)
select gen_random_uuid(), p.id, p.ubicacion, p.ciudad from public.perfiles p where p.id::text like '00000000-0000-0000-0067-%' and p.rol = 'cliente';
-- Todas las que se cruzan: con las cuentas de las pruebas de antes, la base cree vacía una de miles.
analyze public.perfiles, public.solicitudes, public.vehiculos, public.licencias, public.dispositivos, public.fichas_publicas;
select pg_temp.mover('a1', 500);

-- Ejecuta la orden y dice cuántas veces recorrió entera la tabla y cuántas usó el índice.
create function pg_temp.por_indice(que text, orden text, tabla regclass, indice regclass, tope integer) returns void language plpgsql as $$
declare recorridas bigint := pg_stat_get_xact_numscans(tabla); usos bigint := pg_stat_get_xact_numscans(indice); t timestamptz := clock_timestamp(); r record;
begin
  execute 'select count(*) as filas, octet_length(json_agg(x)::text) as bytes from (' || orden || ') x' into r;
  raise notice '%: % ms, % filas, % bytes', que, round(extract(epoch from clock_timestamp() - t) * 1000), r.filas, r.bytes;
  assert r.filas = tope, format('%s: %s filas y el tope es %s', que, r.filas, tope);
  assert pg_stat_get_xact_numscans(tabla) = recorridas, que || ' recorre la tabla entera';
  assert pg_stat_get_xact_numscans(indice) > usos, que || ' no usa el índice de la posición';
end $$;
do $$
begin
  perform pg_temp.soy('c1');
  perform pg_temp.por_indice('mapa', $q$select * from pg_temp.transportes_en_mapa(pg_temp.a_metros(0), 'Velasco', null, 10000)$q$,
    'public.perfiles', 'public.perfiles_ubicacion_idx', 60);
  perform pg_temp.por_indice('mapa sin radio', $q$select * from pg_temp.transportes_en_mapa(pg_temp.a_metros(0), 'Velasco')$q$,
    'public.perfiles', 'public.perfiles_ubicacion_idx', 20);
  perform pg_temp.por_indice('cuántos lo llevan', $q$select generate_series(1, privado.cuantos_lo_llevan(s)) from public.solicitudes s
    where s.cliente_id = pg_temp.id('c1') and s.estado = 'abierta'$q$, 'public.perfiles', 'public.perfiles_ubicacion_idx', 1);
  -- Con el límite más alto que deja control.
  update public.funciones set valores = '{"cer_km": 50}' where clave = 'cercania';
  perform pg_temp.por_indice('mapa a 50 km', $q$select * from pg_temp.transportes_en_mapa(pg_temp.a_metros(0), 'Velasco', null, 1 << 30)$q$,
    'public.perfiles', 'public.perfiles_ubicacion_idx', 60);
  perform pg_temp.soy('a1');
  perform pg_temp.por_indice('pedidos a 50 km', 'select * from public.solicitudes_cercanas()', 'public.solicitudes', 'public.solicitudes_origen_idx', 20);
  update public.funciones set valores = '{}' where clave = 'cercania';
  perform pg_temp.por_indice('pedidos', 'select * from public.solicitudes_cercanas()', 'public.solicitudes', 'public.solicitudes_origen_idx', 20);
end $$;

rollback;
\echo '✔ 67_cerca_por_distancia'
