-- Pruebas del punto que el conductor pone a mano: salto, marca y ajustes. Datos inventados, en el mar.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000690' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')::text, true);
$$;
-- La última posición de a1: a tantos metros al norte del punto de partida y de hace tantos minutos.
create function pg_temp.estaba(m float8, minutos integer) returns void language sql security definer as $$
  update public.perfiles set ubicacion = extensions.st_project('SRID=4326;POINT(-81 20.5)'::extensions.geography, m, 0),
    ubicacion_en = now() - make_interval(mins => minutos), ubicacion_a_mano = false where id = pg_temp.id('a1');
$$;
create function pg_temp.a_mano() returns boolean language sql security definer as $$
  select ubicacion_a_mano from public.perfiles where id = pg_temp.id('a1');
$$;
-- «bien», o por qué no.
create function pg_temp.poner(quien text, lat float8 default 20.5, lon float8 default -81) returns text language plpgsql as $$
declare que text;
begin
  perform pg_temp.soy(quien);
  perform public.enviar_posicion_a_mano(lat, lon);
  return 'bien';
exception when check_violation then
  get stacked diagnostics que = pg_exception_detail;
  return coalesce(nullif(que, ''), sqlerrm);
end $$;
create function pg_temp.en_mapa() returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy('c1');
  return public.transportes_en_mapa('SRID=4326;POINT(-81 20.5)', 'Mar', null, 5000)::jsonb -> 0;
end $$;

insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'mano-' || s || '@prueba.test', case when s = 'ad' then '{"rol": "admin"}'::jsonb end from unnest(array['ad', 'c1', 'a1']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible) values
  (pg_temp.id('c1'), 'Carla', 'cliente', 'Mar', null, false),
  (pg_temp.id('a1'), 'Ana', 'conductor', 'Mar', '+53 5 969 0002', true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values (pg_temp.id('a1'), 'moto', 'Suzuki', 'P969001', 'Roja');
insert into public.dispositivos (usuario_id, instalacion_id, version_app)
select pg_temp.id(s), 'punto-a-mano-' || s, '0.3.0' from unnest(array['c1', 'a1']) s;
insert into public.licencias (usuario_id, hasta) select pg_temp.id(s), now() + interval '30 days' from unnest(array['c1', 'a1']) s
on conflict do nothing;
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
update public.funciones set valores = '{}' where clave in ('ubicacion', 'cercania');
update public.funciones set encendida = false where clave = 'domicilio';
update public.perfiles set disponible = true where id = pg_temp.id('a1');

-- 1. Quién puede.
do $$
begin
  assert has_function_privilege('authenticated', 'public.enviar_posicion_a_mano(double precision, double precision)', 'execute');
  assert not has_function_privilege('anon', 'public.enviar_posicion_a_mano(double precision, double precision)', 'execute');
  assert not has_column_privilege('authenticated', 'public.perfiles', 'ubicacion_a_mano', 'update'), 'la marca solo la mueve el servidor';
end $$;
set local role authenticated;
do $$
begin
  assert pg_temp.poner('c1') like 'Solo los conductores%', 'un cliente no';
  assert pg_temp.poner('a1', 91) = 'Posición fuera de rango' and pg_temp.poner('a1', null) = 'Posición fuera de rango';
  perform set_config('request.jwt.claims', '{"role": "authenticated"}', true);
  begin
    perform public.enviar_posicion_a_mano(20.5, -81);
    assert false, 'sin sesión no';
  exception when insufficient_privilege then null;
  end;
end $$;

-- 2. Sin posición anterior vale cualquiera; después, 3 km y uno más por minuto.
do $$
declare m integer; hace integer; bien boolean;
begin
  assert pg_temp.poner('a1') = 'bien', 'la primera';
  for m, hace, bien in values (2900, 0, true), (3100, 0, false), (12900, 10, true), (13100, 10, false), (300000, 24 * 60, true) loop
    perform pg_temp.estaba(m, hace);
    assert pg_temp.poner('a1') = case when bien then 'bien' else 'lejos' end, format('a %s m, hace %s min', m, hace);
    assert pg_temp.a_mano() = bien, 'la rechazada no deja marca';
  end loop;
end $$;

-- 3. La marca: se queda al repetir el mismo punto con la función de siempre y se va con uno del GPS, por cualquiera de las dos.
do $$
declare fila jsonb;
begin
  perform pg_temp.estaba(0, 0);
  assert pg_temp.en_mapa() ? 'lat' and not pg_temp.en_mapa() ? 'mano', 'la del GPS no lleva nada de más';
  assert pg_temp.poner('a1') = 'bien';
  perform public.enviar_posicion(20.5, -81);
  assert pg_temp.a_mano(), 'repetirla no la confirma';
  fila := pg_temp.en_mapa();
  assert fila -> 'mano' = 'true' and fila -> 'hace_min' = '0', fila::text;
  perform pg_temp.soy('a1');
  perform public.enviar_posicion(20.5001, -81);
  assert not pg_temp.a_mano() and not pg_temp.en_mapa() ? 'mano', 'el GPS la confirma';
  assert pg_temp.poner('a1') = 'bien';
  perform public.enviar_posicion(20.5, -81.0001, true);
  assert not pg_temp.a_mano(), 'también quien pregunta por ayudas';
end $$;

-- 4. Junto a su precio, hasta que el GPS la confirme.
do $$
declare pedido uuid := gen_random_uuid(); oferta uuid := gen_random_uuid();
begin
  assert pg_temp.poner('a1') = 'bien';
  perform pg_temp.soy('c1');
  perform public.pedir_viaje(pedido, 20.5, -81, 'Mar');
  perform pg_temp.soy('a1');
  perform public.enviar_oferta(oferta, pedido, 200, 'CUP', 5);
  perform pg_temp.soy('c1');
  assert (select o.a_mano from public.ofertas_recibidas(pedido) o where o.id = oferta);
  perform pg_temp.soy('a1');
  perform public.enviar_posicion(20.5002, -81);
  perform pg_temp.soy('c1');
  assert (select o.a_mano is null from public.ofertas_recibidas(pedido) o where o.id = oferta), 'vacía si no';
end $$;

-- 5. Desde control: el salto vale al momento y los plazos llegan al teléfono.
do $$
declare marca timestamptz;
begin
  assert public.funciones_al_telefono('0.3.0', '') -> 'ubicacion' = '{"ubi_horas": 3, "ubi_sin_gps": 20, "ubi_espera": 10, "ubi_aviso": 7}';
  perform pg_temp.estaba(8000, 0);
  assert pg_temp.poner('a1') = 'lejos';
  perform set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id('ad'), 'role', 'authenticated', 'app_metadata', jsonb_build_object('rol', 'admin'))::text, true);
  select (f ->> 'cambiada_en')::timestamptz into strict marca from jsonb_array_elements(public.control_funciones() -> 'funciones') f where f ->> 'clave' = 'ubicacion';
  perform public.control_cambiar_funcion('ubicacion', marca, '{"ubi_km": 10, "ubi_horas": 5}');
  assert public.funciones_al_telefono('0.3.0', '') -> 'ubicacion' -> 'ubi_horas' = '5';
  assert pg_temp.poner('a1') = 'bien', 'con 10 km, sí';
end $$;

-- 6. La de las apps instaladas, igual: sin respuesta y sin tope.
do $$
begin
  assert pg_get_function_result('public.enviar_posicion(double precision, double precision)'::regprocedure) = 'void';
  perform pg_temp.estaba(300000, 0);
  perform pg_temp.soy('a1');
  perform public.enviar_posicion(20.5, -81);
  assert not pg_temp.a_mano();
end $$;

rollback;
\echo '✔ 69_punto_a_mano: 6 pruebas superadas'
