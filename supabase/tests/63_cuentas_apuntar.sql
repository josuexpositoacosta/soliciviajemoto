-- Pruebas de las cuentas que trabajan desde más de un teléfono (8K1): qué se apunta, qué no, que nadie lo nota, la lista de control y el borrado.
-- Datos inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000630' || quien)::uuid $$;
create function pg_temp.ses(cual text) returns uuid language sql as $$ select md5('0630' || cual)::uuid $$;
-- Sin decir la sesión, un token que no la trae.
create function pg_temp.soy(quien text, sesion text default null) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_strip_nulls(jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0630@prueba.test',
    'session_id', sesion)) || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;
create function pg_temp.base(orden text) returns void language plpgsql security definer as $$ begin execute orden; end $$;
create function pg_temp.falla(orden text, codigo text) returns void language plpgsql as $$
declare hubo text;
begin
  begin execute orden; exception when others then hubo := sqlstate; end;
  assert hubo is not distinct from codigo, format('esperaba %s y hubo %s en: %s', codigo, hubo, orden);
end $$;
create function pg_temp.veces() returns integer language sql security definer as $$
  select coalesce(sum(veces), 0)::integer from privado.cuentas_varios_telefonos where usuario_id = pg_temp.id('a1') $$;
create function pg_temp.telefono(cual text) returns uuid language sql security definer as $$
  select id from public.dispositivos where usuario_id = pg_temp.id('a1') and instalacion_id = 'cuentas-' || cual $$;
-- Pasa el tiempo entre una cosa y la siguiente.
create function pg_temp.pasa(cuanto interval) returns void language sql security definer as $$
  update privado.sesiones_telefono set abierta_en = abierta_en - cuanto, trabajo_en = trabajo_en - cuanto;
  update public.licencias_cambios set en = en - cuanto where usuario_id = pg_temp.id('a1');
$$;
create function pg_temp.abre(sesion text, telefono text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.pasa('1 hour'), pg_temp.soy('a1', pg_temp.ses(sesion)::text);
  return public.abrir_app('cuentas-' || telefono, 'Redmi', '0.4.0');
end $$;
-- Se pone disponible, como lo escribe la app, desde esa sesión. Devuelve cuántas veces se ha apuntado ya.
create function pg_temp.trabaja(sesion text) returns integer language plpgsql as $$
begin
  perform pg_temp.pasa('1 hour'), pg_temp.soy('a1', pg_temp.ses(sesion)::text);
  update public.perfiles set disponible = false where id = pg_temp.id('a1');
  update public.perfiles set disponible = true where id = pg_temp.id('a1');
  return pg_temp.veces();
end $$;
create function pg_temp.pasar_licencia(telefono uuid) returns void language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  perform public.control_telefono(pg_temp.id('a1'), (select l.actualizado_en from public.licencias l where l.usuario_id = pg_temp.id('a1')), telefono);
end $$;
create function pg_temp.empezar() returns void language sql security definer as $$
  delete from privado.sesiones_telefono;
  delete from privado.cuentas_varios_telefonos;
  delete from public.licencias_cambios where usuario_id = pg_temp.id('a1');
  update public.licencias set dispositivo_id = pg_temp.telefono('uno') where usuario_id = pg_temp.id('a1');
  delete from public.licencias_cambios where usuario_id = pg_temp.id('a1');
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- a1 conductor · c1 cliente · ad administrador
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0630-' || s || '@prueba.test', case when s = 'ad' then '{"rol": "admin"}' else '{}' end::jsonb from unnest(array['a1', 'c1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select pg_temp.id(s), 'Cuenta ' || s, case when s = 'a1' then 'conductor' else 'cliente' end::public.rol_usuario, 'Cuentalandia', case when s = 'a1' then '+53 5 963 0001' end,
       s = 'a1', 'SRID=4326;POINT(-79.95 22.4)', now() from unnest(array['a1', 'c1', 'ad']) s;
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values (pg_temp.id('a1'), 'moto', 'Suzuki', 'P963001', 'Roja');
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false where unica;
update public.funciones set valores = '{}' where clave = 'limpieza';
delete from privado.sesiones_telefono;
delete from privado.cuentas_varios_telefonos;
insert into public.solicitudes (id, cliente_id, origen, ciudad) values (pg_temp.ses('pedido'), pg_temp.id('c1'), 'SRID=4326;POINT(-79.95 22.4)', 'Cuentalandia');

-- 1. Se sabe con qué teléfono se registró la sesión de un conductor, y repetirlo no escribe. De un cliente, o sin sesión en el token, nada.
set local role authenticated;
select pg_temp.abre('s1', 'uno') \g /dev/null
select pg_temp.soy('c1', pg_temp.ses('cliente')::text) \g /dev/null
select public.abrir_app('cuentas-cliente', 'Redmi', '0.4.0') \g /dev/null
select pg_temp.soy('a1') \g /dev/null
select public.registrar_inicio('cuentas-uno', 'Redmi', '0.4.0') \g /dev/null
reset role;
do $$
declare donde tid;
begin
  assert (select array_agg((s.sesion, s.dispositivo_id)::text) from privado.sesiones_telefono s)
       = array[(pg_temp.ses('s1'), pg_temp.telefono('uno'))::text], 'solo la del conductor';
  assert (select l.dispositivo_id from public.licencias l where l.usuario_id = pg_temp.id('a1')) = pg_temp.telefono('uno');
  select ctid into donde from privado.sesiones_telefono;
  perform pg_temp.soy('a1', pg_temp.ses('s1')::text), public.registrar_inicio('cuentas-uno', 'Redmi', '0.4.1');
  assert (select s.ctid from privado.sesiones_telefono s) = donde, 'el mismo teléfono: no se escribe otra vez';
end $$;

-- 2. Lo normal no es un caso: trabajar y renovar el token, actualizar, reinstalar, volver a entrar, y el otro teléfono que solo mira o paga.
set local role authenticated;
do $$
declare s text;
begin
  assert pg_temp.trabaja('s1') + pg_temp.trabaja('s1') = 0, 'la misma sesión';
  perform pg_temp.abre('s2', 'uno');
  assert pg_temp.trabaja('s2') + pg_temp.trabaja('s2') = 0, 'reinstalada';
  perform pg_temp.abre('s3', 'uno');
  assert pg_temp.trabaja('s3') = 0, 'volvió a entrar';
  perform pg_temp.abre('pago', 'dos');
  perform public.mi_pago(false, pg_temp.ses('x'));
  perform public.viaje_actual();
  perform public.enviar_posicion(22.4, -79.95);
  assert pg_temp.trabaja('s3') = 0 and pg_temp.trabaja('s3') = 0, 'el otro teléfono no trabajó';
  -- Una sesión que nunca se registró (la app no llegó a reiniciarse) no es otro teléfono.
  assert pg_temp.trabaja('sin-registrar') + pg_temp.trabaja('sin-registrar') = 0;
end $$;
reset role;

-- 3. Cambiar de teléfono de verdad, con el viejo aún sin enterarse, y volver al primero a los días: tampoco.
select pg_temp.empezar() \g /dev/null
set local role authenticated;
do $$
begin
  perform pg_temp.abre('s1', 'uno'), pg_temp.abre('n1', 'dos');
  assert pg_temp.trabaja('s1') = 0;
  perform pg_temp.pasar_licencia(pg_temp.telefono('dos'));
  assert pg_temp.trabaja('n1') = 0 and pg_temp.trabaja('s1') = 0 and pg_temp.trabaja('n1') = 0, 'recién cambiado';
  perform pg_temp.pasa('5 days');
  assert pg_temp.trabaja('n1') = 0;
  perform pg_temp.pasar_licencia(pg_temp.telefono('uno'));
  perform pg_temp.pasa('5 days');
  assert pg_temp.trabaja('s1') = 0 and pg_temp.trabaja('s1') = 0, 'volvió al primero';
end $$;
reset role;

-- 4. Trabajar en uno, en otro y otra vez en ese: una vez por vuelta. También con ofertas, entrando de nuevo cada vez y con dos sesiones del mismo teléfono.
select pg_temp.empezar() \g /dev/null
set local role authenticated;
do $$
begin
  perform pg_temp.abre('s1', 'uno'), pg_temp.abre('n1', 'dos');
  assert pg_temp.trabaja('s1') = 0 and pg_temp.trabaja('n1') = 0, 'aún no ha vuelto';
  assert pg_temp.trabaja('s1') = 0 and pg_temp.trabaja('n1') = 1 and pg_temp.trabaja('n1') = 1, 'una por vuelta';
  perform pg_temp.trabaja('s1');
  perform pg_temp.pasa('1 hour'), pg_temp.soy('a1', pg_temp.ses('n1')::text);
  perform public.enviar_oferta(pg_temp.ses('o1'), pg_temp.ses('pedido'), 200, 'CUP', 8);
  assert pg_temp.veces() = 2, 'con una oferta';
  perform public.enviar_oferta(pg_temp.ses('o1'), pg_temp.ses('pedido'), 200, 'CUP', 8);
  assert pg_temp.veces() = 2, 'repetida por un corte';
  perform pg_temp.trabaja('s1'), pg_temp.abre('n2', 'dos');
  assert pg_temp.trabaja('n2') = 3, 'entró de nuevo en el otro';
end $$;
reset role;
select pg_temp.empezar() \g /dev/null
set local role authenticated;
do $$
begin
  perform pg_temp.abre('s1', 'uno'), pg_temp.abre('s2', 'uno');
  assert pg_temp.trabaja('s1') = 0 and pg_temp.trabaja('s2') = 0 and pg_temp.trabaja('s1') = 1 and pg_temp.trabaja('s2') = 2;
end $$;
reset role;
do $$ begin
  assert (select array_agg((v.dia, v.veces, v.ultima_en)::text) from privado.cuentas_varios_telefonos v)
       = array[((now() at time zone 'America/Havana')::date, 2, now())::text], 'una fila por día';
end $$;

-- 5. Nadie lo nota: contesta igual siendo un caso o no, y también si el apunte no puede hacerse.
create temp table antes (abrir jsonb) on commit drop;
grant all on antes to authenticated;
set local role authenticated;
insert into antes select pg_temp.abre('s1', 'uno');
do $$ begin
  assert pg_temp.abre('n9', 'uno') = (select abrir from antes), 'otra sesión';
  perform pg_temp.soy('a1', 'esto no es una sesión');
  assert public.abrir_app('cuentas-uno', 'Redmi', '0.4.0') = (select abrir from antes);
  update public.perfiles set disponible = false where id = pg_temp.id('a1');
  update public.perfiles set disponible = true where id = pg_temp.id('a1');
end $$;
reset role;
alter table privado.sesiones_telefono rename to sesiones_rota;
set local role authenticated;
do $$
declare r record;
begin
  perform pg_temp.soy('a1', pg_temp.ses('s1')::text);
  assert public.abrir_app('cuentas-uno', 'Redmi', '0.4.0') = (select abrir from antes), 'abrir';
  update public.perfiles set disponible = false where id = pg_temp.id('a1');
  update public.perfiles set disponible = true where id = pg_temp.id('a1');
  assert (select disponible from public.perfiles where id = pg_temp.id('a1')), 'disponible';
  select * into r from public.enviar_oferta(pg_temp.ses('o2'), pg_temp.ses('pedido'), 250, 'CUP', 8);
  assert r.estado = 'enviada', 'ofertar';
end $$;
reset role;
alter table privado.sesiones_rota rename to sesiones_telefono;

-- 6. Lo que añade a cada llamada, con las cuentas y sesiones de un año. Solo se enseña: el tiempo de una máquina compartida no se puede exigir.
insert into privado.sesiones_telefono (sesion, usuario_id, dispositivo_id, trabajo_en) select gen_random_uuid(), pg_temp.id('c1'), gen_random_uuid(), now() from generate_series(1, 5000);
insert into privado.sesiones_telefono (sesion, usuario_id, dispositivo_id, trabajo_en) select gen_random_uuid(), pg_temp.id('a1'), pg_temp.telefono('uno'), now() - interval '1 day' from generate_series(1, 20);
analyze privado.sesiones_telefono;
do $$
declare
  t timestamptz;
  plan json;
  abrir numeric;
  trabajar numeric := 0;
  n constant integer := 200;
begin
  perform pg_temp.soy('a1', pg_temp.ses('s1')::text);
  for i in 1..n loop
    update public.perfiles set disponible = false where id = pg_temp.id('a1');
    execute 'explain (analyze, format json) update public.perfiles set disponible = true where id = pg_temp.id(''a1'')' into plan;
    trabajar := trabajar + (select (x ->> 'Time')::numeric from json_array_elements(plan #> '{0,Triggers}') x where x ->> 'Trigger Name' = 'perfiles_apuntar_trabajo');
  end loop;
  assert trabajar > 0;
  t := clock_timestamp();
  for i in 1..n loop perform privado.apuntar_sesion(pg_temp.id('a1'), pg_temp.telefono('uno')); end loop;
  abrir := extract(epoch from clock_timestamp() - t) * 1000;
  raise notice 'Lo que añade: % ms al abrir la app y % ms al ponerse disponible u ofertar', round(abrir / n, 3), round(trabajar / n, 3);
end $$;

-- 7. La lista de control: solo el administrador, la más reciente primero, de 20 en 20 y sin repetir ni saltarse a nadie.
delete from privado.cuentas_varios_telefonos;
set local role authenticated;
do $$ begin
  perform pg_temp.soy('ad');
  assert public.control_varios_telefonos() = '{"resumen": {"cuentas": 0, "semana": 0, "veces": 0, "guarda_dias": 90}, "filas": []}', public.control_varios_telefonos()::text;
end $$;
reset role;
insert into auth.users (id, email) select md5('0630m' || n)::uuid, 'prueba-0630-m' || n || '@prueba.test' from generate_series(1, 41) n;
insert into public.perfiles (id, nombre, rol, ciudad) select md5('0630m' || n)::uuid, 'Muchos ' || n, 'cliente', 'Cuentalandia' from generate_series(1, 41) n;
-- De dos en dos a la misma hora, para que la página corte en un empate.
insert into privado.cuentas_varios_telefonos (usuario_id, dia, veces, ultima_en)
select md5('0630m' || n)::uuid, current_date - n / 2, 1, now() - make_interval(days => n / 2) from generate_series(1, 41) n;
insert into privado.cuentas_varios_telefonos (usuario_id, dia, veces, ultima_en) values
  (pg_temp.id('a1'), '2026-12-01', 3, now() - interval '30 days'), (pg_temp.id('a1'), '2026-12-02', 4, now() + interval '1 second');
set local role authenticated;
do $$
declare r jsonb; tras jsonb; ids text[] := '{}'; paginas integer := 0; orden text;
begin
  perform pg_temp.soy('a1');
  perform pg_temp.falla('select public.control_varios_telefonos()', '42501');
  foreach orden in array array['table privado.sesiones_telefono', 'table privado.cuentas_varios_telefonos', 'select privado.apuntar_sesion(null, null)'] loop
    perform pg_temp.falla(orden, '42501');
  end loop;
  perform pg_temp.soy('ad');
  foreach orden in array array['{}', '{"en": "ayer mismo", "id": "x"}', '[]', '"x"'] loop
    perform pg_temp.falla(format('select public.control_varios_telefonos(%L)', orden), '22023');
  end loop;
  r := public.control_varios_telefonos('null');
  assert r -> 'resumen' = '{"cuentas": 42, "semana": 14, "veces": 48, "guarda_dias": 90}', r ->> 'resumen';
  assert r #> '{filas,0}' = jsonb_build_object('id', pg_temp.id('a1'), 'nombre', 'Cuenta a1', 'telefono', '+53 5 963 0001', 'veces', 7, 'dias', 2,
    'primera', '2026-12-01', 'ultima', date_trunc('second', now() + interval '1 second')), r #>> '{filas,0}';
  loop
    paginas := paginas + 1;
    ids := ids || array(select f ->> 'id' from jsonb_array_elements(r -> 'filas') f);
    tras := r -> 'tras';
    exit when tras is null;
    r := public.control_varios_telefonos(tras);
    assert not r ? 'resumen';
  end loop;
  assert paginas = 3 and cardinality(ids) = 42 and (select count(distinct x) from unnest(ids) x) = 42, format('%s páginas, %s filas', paginas, cardinality(ids));
end $$;
reset role;

-- 8. Se borra solo al pasar el plazo que diga control; la sesión que se sigue usando, no. Y al borrar la cuenta, todo.
delete from privado.cuentas_varios_telefonos;
delete from privado.sesiones_telefono;
insert into privado.cuentas_varios_telefonos (usuario_id, dia)
select pg_temp.id('a1'), (now() at time zone 'America/Havana')::date - n from unnest(array[28, 32, 88, 92]) n;
insert into privado.sesiones_telefono (sesion, usuario_id, abierta_en, trabajo_en) values
  (pg_temp.ses('vieja'), pg_temp.id('a1'), now() - interval '91 days', null), (pg_temp.ses('usada'), pg_temp.id('a1'), now() - interval '91 days', now() - interval '89 days');
do $$ begin
  perform pg_temp.soy('ad');
  assert public.control_vista_previa_limpieza('{"lim_cuentas_dias": 90}') = '{"lim_cuentas_dias": 1}'
     and public.control_vista_previa_limpieza('{"lim_cuentas_dias": 30}') = '{"lim_cuentas_dias": 3}';
  perform privado.olvidar_lo_demas(100000);
  assert (select count(*) from privado.cuentas_varios_telefonos) = 3 and (select array_agg(sesion) from privado.sesiones_telefono) = array[pg_temp.ses('usada')];
  perform public.control_cambiar_funcion('limpieza', (select f.cambiada_en from public.funciones f where f.clave = 'limpieza'), '{"lim_cuentas_dias": 30}');
  perform privado.olvidar_lo_demas(100000);
  assert (select count(*) from privado.cuentas_varios_telefonos) = 1 and not exists (select 1 from privado.sesiones_telefono);
end $$;
insert into privado.sesiones_telefono (sesion, usuario_id) values (pg_temp.ses('s1'), pg_temp.id('a1'));
delete from auth.users where id = pg_temp.id('a1');
do $$ begin
  assert not exists (select 1 from privado.cuentas_varios_telefonos) and not exists (select 1 from privado.sesiones_telefono), 'queda algo de la cuenta borrada';
end $$;

rollback;
\echo '✔ 63_cuentas_apuntar'
