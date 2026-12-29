-- Pruebas de invitar (8D1): el código, apuntarse, contar viajes, estados, «Por revisar», control, borrar cuentas y la limpieza.
-- Datos inventados y sin distancias: simultaneas.sh la pasa también, con las distancias imitadas.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

-- a1 y a2 invitan · b01 a b20 nuevos · c1 a c4 clientes · e1 llegó hace mucho · ad administra
create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-000000490' || lpad(quien, 3, '0'))::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', quien || '@prueba.test')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}'::jsonb end)::text, true);
$$;
create function pg_temp.falla(orden text, codigo text, detalle text default null) returns void language plpgsql as $$
declare hubo text; el_detalle text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, el_detalle = pg_exception_detail;
  end;
  assert hubo is not distinct from codigo and (detalle is null or detalle = el_detalle),
    format('esperaba %s %s y hubo %s %s en: %s', codigo, detalle, hubo, el_detalle, orden);
end $$;
-- Lo que hace la base por su cuenta, en medio de una prueba.
create function pg_temp.base(orden text) returns void language plpgsql security definer as $$ begin execute orden; end $$;
create function pg_temp.ref(quien text) returns public.referidos language sql security definer as $$
  select r from public.referidos r where r.invitado_id = pg_temp.id(quien);
$$;
create function pg_temp.codigo(quien text) returns text language sql security definer as $$
  select c.codigo from privado.codigos_invitar c where c.usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.pone(quien text, el_codigo text) returns jsonb language sql as $$
  select pg_temp.soy(quien);
  select public.poner_codigo(el_codigo);
$$;
-- Como la app de control: cambia un ajuste con la marca que tiene ahora.
create function pg_temp.ajusta(cambios jsonb) returns void language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  perform public.control_cambiar_funcion('referidos',
    (select (x ->> 'cambiada_en')::timestamptz from jsonb_array_elements(public.control_funciones() -> 'funciones') x where x ->> 'clave' = 'referidos'), cambios);
end $$;
create function pg_temp.aceptado(conductor text, cliente text, domicilio boolean default false) returns uuid language sql security definer as $$
  insert into public.solicitudes (id, cliente_id, conductor_id, origen, ciudad, estado, es_domicilio, creada_en, recogida_en)
  values (gen_random_uuid(), pg_temp.id(cliente), pg_temp.id(conductor), extensions.st_setsrid(extensions.st_makepoint(-79.95, 22.4), 4326),
    'Invitalandia', 'asignada', domicilio, now() - interval '3 hours', now() - interval '3 hours')
  returning id;
$$;
-- Un viaje terminado con cada uno de esos clientes, por el camino de la app.
create function pg_temp.viaja(conductor text, clientes text[]) returns void language plpgsql as $$
declare c text; viaje uuid;
begin
  foreach c in array clientes loop
    viaje := pg_temp.aceptado(conductor, c);
    perform pg_temp.soy(conductor);
    perform public.terminar_viaje(viaje);
  end loop;
end $$;
-- La fila de ese invitado, como la ve quien le invitó. Los nombres son distintos.
create function pg_temp.lo_ve(quien text, invitado text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return (select f from jsonb_array_elements(public.mis_referidos() -> 'filas') f where f ->> 'nombre' = 'Ref' || invitado);
end $$;
create function pg_temp.revision(quien text) returns uuid language sql security definer as $$
  select r.id from public.revisiones r where r.usuario_id = pg_temp.id(quien) and r.tipo = 'referido_dudoso';
$$;
create function pg_temp.novedades(quien text) returns text language sql security definer as $$
  select string_agg(n.texto, ' | ' order by n.id) from privado.novedades n where n.usuario_id = pg_temp.id(quien) and n.app = 'viajes' and n.tipo = 'referidos';
$$;
-- Se apunta con el código de a2, si no lo está, y hace esos viajes. Cómo queda y qué hay que mirar.
create function pg_temp.dudoso(quien text, clientes text[]) returns text language plpgsql as $$
begin
  if (pg_temp.ref(quien)).id is null then
    perform pg_temp.pone(quien, pg_temp.codigo('a2'));
  end if;
  perform pg_temp.viaja(quien, clientes);
  return (pg_temp.ref(quien)).estado || ' ' || (pg_temp.ref(quien)).dudas::text;
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

create temp table gente as
select s, n from unnest(array['a1', 'a2', 'e1', 'c1', 'c2', 'c3', 'c4', 'ad'] || array(select 'b' || lpad(x::text, 2, '0') from generate_series(1, 20) x))
  with ordinality t(s, n);
insert into auth.users (id, email) select pg_temp.id(s), 'invitar-' || s || '@prueba.test' from gente;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, registrado_en)
select pg_temp.id(s), 'Ref' || s || ' Apellido Inventado', case when s ~ '^[abe]' and s <> 'ad' then 'conductor' else 'cliente' end::public.rol_usuario, 'Invitalandia',
       '+53 5 949 00' || lpad(n::text, 2, '0'), s ~ '^[abe]' and s <> 'ad', now() - interval '1 day' from gente;
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(s), 'moto', 'Suzuki', 'P9490' || lpad(n::text, 2, '0'), 'Roja' from gente where s ~ '^[abe]' and s <> 'ad';
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
do $$ begin
  assert (select f.desde_version is null and not f.encendida and f.nombre = 'Invitar' from public.funciones f where f.clave = 'referidos'),
    'nace apagada y aún no se puede encender';
end $$;
update public.funciones set encendida = false, valores = '{}', desde_version = '0.3.0' where clave = 'referidos';
delete from public.funciones_cambios where funcion = 'referidos';
delete from public.revisiones;
grant select on gente to authenticated;
set local role authenticated;
do $$
declare q text;
begin
  for q in select s from gente where s <> 'ad' loop
    perform pg_temp.soy(q);
    perform public.abrir_app(p_instalacion_id => 'invitar-tel-' || q, p_modelo => 'Redmi', p_version_app => '0.3.0', p_funciones => '0', p_novedad => 0);
  end loop;
  perform pg_temp.base($q$update public.licencias l set conductor_desde = now() - case right(l.usuario_id::text, 3) when '0a1' then interval '100 days'
    when '0a2' then interval '90 days' when '0e1' then interval '80 days' else interval '1 day' end where l.usuario_id::text like '%000000490%'$q$);
end $$;

-- 1. Apagada se rechaza, y por fuera no se lee nada.
do $$
declare orden text;
begin
  perform pg_temp.soy('b01');
  perform pg_temp.falla('select public.mis_referidos()', 'PT410', 'referidos');
  perform pg_temp.falla($q$select public.poner_codigo('CFHJKM')$q$, 'PT410', 'referidos');
  perform public.quitar_codigo();
  perform pg_temp.falla('select * from public.referidos', '42501');
  perform pg_temp.falla('select * from privado.codigos_invitar', '42501');
  foreach orden in array array['control_referidos()', 'control_anular_referido(gen_random_uuid(), now(), ''x'')', 'control_cuentas_por_decidir(null, true)'] loop
    perform pg_temp.falla('select public.' || orden, '42501');
  end loop;
  set local role anon;
  foreach orden in array array['mis_referidos()', 'poner_codigo(''CFHJKM'')', 'quitar_codigo()'] loop
    perform pg_temp.falla('select public.' || orden, '42501');
  end loop;
  set local role authenticated;
  perform pg_temp.ajusta('{"encendida": true}');
end $$;

-- 2. El código: siempre el mismo, corto y sin lo que se confunde. Un cliente no invita.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('a1');
  r := public.mis_referidos();
  assert r ->> 'codigo' ~ '^[CFHJKMPRTWXY34679]{6}$' and r - 'codigo' = '{"cuentan": 0, "filas": [], "gana": {"meta": 10, "dias": 30, "faltan": 10},
    "descuento": {"meta": 50, "porciento": 10, "faltan": 50}}', r::text;
  assert public.mis_referidos() = r, 'el mismo cada vez';
  perform set_config('prueba.vacia', octet_length(r::text)::text, true);
  perform pg_temp.soy('a2');
  assert public.mis_referidos() ->> 'codigo' <> r ->> 'codigo';
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select public.mis_referidos()', '23514', 'rol');
  perform pg_temp.falla(format('select public.poner_codigo(%L)', r ->> 'codigo'), '23514', 'rol');
  -- El nuevo ve hasta cuándo puede poner uno.
  perform pg_temp.soy('b01');
  assert (public.mis_referidos() ->> 'poner_hasta')::timestamptz = date_trunc('second', now() + interval '6 days');
end $$;

-- 3. Apuntarse: como se escriba, una sola vez, y quitarlo.
do $$
declare r jsonb; uno text := pg_temp.codigo('a1'); otro text := pg_temp.codigo('a2');
begin
  assert pg_temp.pone('b01', 'no existe') = '{"estado": "no_existe", "quedan": 9}';
  assert pg_temp.pone('b01', null) ->> 'estado' = 'no_existe';
  perform pg_temp.falla(format('select public.poner_codigo(%L)', pg_temp.codigo('b01')), '23514', 'propio');
  r := pg_temp.pone('b01', ' ' || lower(left(uno, 3)) || '-' || right(uno, 3) || ' ');
  assert r - 'hasta' = '{"estado": "apuntado", "nombre": "Refa1", "viajes": 5, "faltan": 5}'
    and (r ->> 'hasta')::timestamptz = date_trunc('second', now() + interval '60 days'), r::text;
  perform set_config('prueba.pone', octet_length(r::text)::text, true);
  assert pg_temp.pone('b01', uno) = r and public.mis_referidos() -> 'me_invito' = r and not public.mis_referidos() ? 'poner_hasta', 'repetir contesta igual';
  perform pg_temp.falla(format('select public.poner_codigo(%L)', otro), 'PT409', 'ya_tienes');
  assert pg_temp.lo_ve('a1', 'b01') = '{"nombre": "Refb01", "estado": "apuntado"}', 'primer nombre y estado, nada más';
  perform pg_temp.soy('b01');
  perform public.quitar_codigo(), public.quitar_codigo();
  assert pg_temp.lo_ve('a1', 'b01') is null;
  assert pg_temp.pone('b01', otro) ->> 'nombre' = 'Refa2', 'y puede poner otro';
  perform public.quitar_codigo();
  perform pg_temp.pone('b01', uno);
  -- Quien llegó antes no se apunta con el de uno que llegó después, ni pasado su plazo.
  perform pg_temp.soy('b02');
  perform public.mis_referidos();
  perform pg_temp.base($q$update public.licencias set conductor_desde = now() - interval '2 days' where usuario_id = pg_temp.id('b03')$q$);
  perform pg_temp.soy('b03');
  perform pg_temp.falla(format('select public.poner_codigo(%L)', pg_temp.codigo('b02')), 'PT409', 'despues');
  perform pg_temp.soy('e1');
  perform pg_temp.falla(format('select public.poner_codigo(%L)', uno), 'PT409', 'tarde');
end $$;

-- 4. Diez intentos al día.
do $$
begin
  for n in 1..10 loop
    assert pg_temp.pone('b20', 'CCCCC' || n) = jsonb_build_object('estado', 'no_existe', 'quedan', 10 - n);
  end loop;
  perform pg_temp.falla(format('select public.poner_codigo(%L)', pg_temp.codigo('a1')), 'PT409', 'muchos');
  perform pg_temp.base($q$update privado.codigos_probados set momentos = array[now() - interval '25 hours'] where usuario_id = pg_temp.id('b20')$q$);
  assert pg_temp.pone('b20', pg_temp.codigo('a1')) ->> 'estado' = 'apuntado', 'al día siguiente, sí';
  perform public.quitar_codigo();
end $$;

-- 5. Cambiar los ajustes: los apuntados siguen con los suyos, y acortar los días no le quita el plazo a quien ya se registró.
do $$
begin
  perform pg_temp.ajusta('{"ref_viajes": 2, "ref_plazo": 10}');
  perform pg_temp.pone('b02', pg_temp.codigo('a1'));
  assert (pg_temp.ref('b01')).viajes_meta = 5 and (pg_temp.ref('b01')).hasta = now() + interval '60 days', 'los suyos';
  assert (pg_temp.ref('b02')).viajes_meta = 2 and (pg_temp.ref('b02')).hasta = now() + interval '10 days', 'los de ahora';
  perform pg_temp.ajusta('{"ref_dias_codigo": 0}');
  perform pg_temp.soy('b04');
  assert (public.mis_referidos() ->> 'poner_hasta')::timestamptz = date_trunc('second', now() + interval '6 days'), 'se registró con 7';
  -- Uno que se registró después del cambio: solo al registrarse.
  perform pg_temp.base($q$update public.licencias set conductor_desde = clock_timestamp() where usuario_id = pg_temp.id('b05')$q$);
  perform pg_temp.soy('b05');
  assert (public.mis_referidos() ->> 'poner_hasta')::timestamptz < now() + interval '62 minutes', 'con 0 días, una hora';
  perform pg_temp.ajusta('{"ref_dias_codigo": 7, "ref_viajes": 5, "ref_plazo": 60}');
end $$;

-- 6. Contar: cada viaje una vez, solo los terminados. Al llegar cuenta, y ya no se quita.
do $$
declare viaje uuid;
begin
  perform pg_temp.viaja('b01', array['c1', 'c2']);
  assert pg_temp.lo_ve('a1', 'b01') = '{"nombre": "Refb01", "estado": "apuntado", "faltan": 3}', pg_temp.lo_ve('a1', 'b01')::text;
  viaje := pg_temp.aceptado('b01', 'c3');
  perform pg_temp.soy('b01');
  perform public.cancelar_viaje(viaje);
  viaje := pg_temp.aceptado('b01', 'c3');
  perform public.terminar_viaje(viaje), public.terminar_viaje(viaje);
  perform pg_temp.soy('c3');
  perform public.terminar_viaje(viaje);
  assert (pg_temp.ref('b01')).viajes = 3, 'cancelar no suma, y repetir tampoco';
  -- Borrar la cuenta de un cliente no le baja la cuenta.
  perform pg_temp.base($q$delete from public.solicitudes where conductor_id = pg_temp.id('b01') and cliente_id = pg_temp.id('c3')$q$);
  perform pg_temp.viaja('b01', array['c4']);
  assert pg_temp.lo_ve('a1', 'b01') ->> 'faltan' = '1' and pg_temp.novedades('a1') is null;
  perform pg_temp.viaja('b01', array['c3']);
  assert pg_temp.lo_ve('a1', 'b01') = '{"nombre": "Refb01", "estado": "cuenta"}' and public.mis_referidos() ->> 'cuentan' = '1', pg_temp.lo_ve('a1', 'b01')::text;
  assert (pg_temp.ref('b01')).contado_en = now() and pg_temp.novedades('a1') = 'Refb01 ya cuenta. Te faltan 9.', pg_temp.novedades('a1');
  perform pg_temp.viaja('b01', array['c1']);
  assert (pg_temp.ref('b01')).viajes = 5, 'ya no se suma';
  perform pg_temp.soy('b01');
  perform pg_temp.falla('select public.quitar_codigo()', 'PT409', 'cuenta');
  assert public.mis_referidos() -> 'me_invito' = '{"estado": "cuenta", "nombre": "Refa1", "viajes": 5}', public.mis_referidos()::text;
end $$;

-- 7. Un domicilio entregado cuenta como un viaje, y vale cuándo se entregó aunque se sepa después.
do $$
declare d uuid[] := array[pg_temp.aceptado('b02', 'c1', true), pg_temp.aceptado('b02', 'c2', true)];
begin
  perform pg_temp.base(format($q$insert into public.domicilios (solicitud_id, tipo, icono, tamano, recibe_nombre, codigo, paga)
    select x, 'Otro', 'otros', 'Una caja', 'Marta', '1234', 'manda' from unnest(%L::uuid[]) x$q$, d));
  perform pg_temp.base($q$update public.referidos set puesto_en = now() - interval '11 days', hasta = now() - interval '1 minute' where invitado_id = pg_temp.id('b02')$q$);
  assert pg_temp.lo_ve('a1', 'b02') = '{"nombre": "Refb02", "estado": "no_cuenta", "causa": "plazo"}', pg_temp.lo_ve('a1', 'b02')::text;
  perform pg_temp.soy('b02');
  perform pg_temp.falla('select public.quitar_codigo()', 'PT409', 'no_cuenta');
  perform public.entregar(d[1], '1234');
  assert (pg_temp.ref('b02')).viajes = 0, 'pasado el plazo no suma';
  perform public.entregar(d[2], '1234', null, 3600);
  assert (pg_temp.ref('b02')).viajes = 1, 'se entregó hace una hora, dentro del plazo';
end $$;

-- 8. Lo dudoso espera a una persona. Cada motivo, con su invitado.
do $$
declare viaje uuid;
begin
  assert pg_temp.dudoso('b06', array['c1', 'c2', 'c1', 'c2', 'c1']) = 'por_revisar {viajes}', (pg_temp.ref('b06'))::text;
  assert pg_temp.dudoso('b07', array['c1', 'c2', 'c3', 'c1', 'c2']) = 'cuenta {}', (pg_temp.ref('b07'))::text;
  perform pg_temp.base($q$update public.vehiculos set chapa = (select v.chapa from public.vehiculos v where v.conductor_id = pg_temp.id('a2')) where conductor_id = pg_temp.id('b08')$q$);
  assert pg_temp.dudoso('b08', array['c1', 'c2', 'c3', 'c1', 'c2']) = 'por_revisar {chapa}', (pg_temp.ref('b08'))::text;
  perform pg_temp.base($q$update public.perfiles set telefono = (select p.telefono from public.perfiles p where p.id = pg_temp.id('e1')) where id = pg_temp.id('b09')$q$);
  assert pg_temp.dudoso('b09', array['c1', 'c2', 'c3', 'c1', 'c2']) = 'por_revisar {telefono}', (pg_temp.ref('b09'))::text;
  perform pg_temp.base($q$insert into public.dispositivos (usuario_id, instalacion_id, ultimo_acceso) values (pg_temp.id('b10'), 'invitar-tel-a2', now() - interval '1 day')$q$);
  assert pg_temp.dudoso('b10', array['c1', 'c2', 'c3', 'c1', 'c2']) = 'por_revisar {aparato}', (pg_temp.ref('b10'))::text;
  -- Demasiado seguidos.
  perform pg_temp.pone('b11', pg_temp.codigo('a2'));
  for n in 1..5 loop
    viaje := pg_temp.aceptado('b11', 'c' || 1 + n % 4);
    perform pg_temp.base(format('update public.solicitudes set creada_en = now() - interval ''10 minutes'' where id = %L', viaje));
    perform pg_temp.soy('b11');
    perform public.terminar_viaje(viaje);
  end loop;
  assert (pg_temp.ref('b11')).dudas = '{viajes}', (pg_temp.ref('b11'))::text;
  -- El teléfono repetido que un administrador ya dio por bueno no es una duda.
  perform pg_temp.base($q$update public.perfiles set telefono = (select p.telefono from public.perfiles p where p.id = pg_temp.id('e1')) where id = pg_temp.id('b12')$q$);
  perform pg_temp.soy('ad');
  perform public.control_resolver_revision((select r.id from public.revisiones r where r.usuario_id = pg_temp.id('b12')), 'dar_prueba');
  assert pg_temp.dudoso('b12', array['c1', 'c2', 'c3', 'c1', 'c2']) = 'cuenta {}', (pg_temp.ref('b12'))::text;
  -- Ni quien invita ni el invitado saben qué se mira.
  assert pg_temp.lo_ve('a2', 'b10') = '{"nombre": "Refb10", "estado": "por_revisar"}' and public.mis_referidos() ->> 'cuentan' = '2', pg_temp.lo_ve('a2', 'b10')::text;
  perform pg_temp.soy('b10');
  assert public.mis_referidos() -> 'me_invito' = '{"estado": "por_revisar", "nombre": "Refa2", "viajes": 5}';
  perform pg_temp.falla('select public.quitar_codigo()', 'PT409', 'por_revisar');
end $$;

-- 9. «Por revisar»: la app instalada no recibe el tipo nuevo por ningún lado; la nueva sí, si lo pide.
do $$
declare r jsonb; caso jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_resumen();
  assert r ->> 'referidos_por_decidir' = '5' and r ->> 'por_revisar' = '2' and r ->> 'cuentas_por_decidir' = '2', r::text;
  assert (select count(*) from public.control_por_revisar() x) = 2 and not exists (select 1 from public.control_por_revisar() x where x.tipo = 'referido_dudoso');
  assert public.control_cuentas_por_decidir()::text !~ 'referido' and jsonb_array_length(public.control_cuentas_por_decidir() -> 'filas') = 2, 'la chapa de b08 y el teléfono de b09';
  assert public.control_ficha(pg_temp.id('b10'))::text !~ 'referido_dudoso';
  r := public.control_cuentas_por_decidir(null, true);
  assert jsonb_array_length(r -> 'filas') = 7, r::text;
  select f into caso from jsonb_array_elements(r -> 'filas') f where f ->> 'usuario_id' = pg_temp.id('b10')::text;
  assert caso @> '{"tipos": ["referido_dudoso"], "cuantas": 2, "personas": [{"nombre": "Refb10 Apellido Inventado"}, {"nombre": "Refa2 Apellido Inventado"}],
    "referido": {"dudas": ["aparato"], "viajes": 5}}' and caso #>> '{referido,invita}' = pg_temp.id('a2')::text and caso ->> 'id' = pg_temp.revision('b10')::text, caso::text;
  perform set_config('prueba.caso', octet_length(caso::text)::text, true);
end $$;
do $$
declare q text;
begin
  perform pg_temp.soy('ad');
  -- Los botones de siempre no valen aquí.
  foreach q in array array['dar_prueba', 'sin_prueba', 'visto', 'comprobado'] loop
    perform pg_temp.falla(format('select public.control_resolver_revision(%L, %L)', pg_temp.revision('b06'), q), '22023');
  end loop;
  perform pg_temp.falla('select public.control_resolver_revision((select id from public.revisiones where tipo = ''telefono_repetido'' and resuelta_en is null), ''cuenta'')', '22023');
  perform public.control_resolver_revision(pg_temp.revision('b06'), 'cuenta', 'Son sus vecinos'), public.control_resolver_revision(pg_temp.revision('b06'), 'cuenta');
  perform pg_temp.falla(format('select public.control_resolver_revision(%L, ''no_cuenta'')', pg_temp.revision('b06')), 'PT409');
  assert pg_temp.lo_ve('a2', 'b06') ->> 'estado' = 'cuenta' and pg_temp.novedades('a2') like '%Refb06 ya cuenta. Te faltan 7.', pg_temp.novedades('a2');
  perform pg_temp.soy('ad');
  perform public.control_resolver_revision(pg_temp.revision('b08'), 'no_cuenta');
  assert pg_temp.lo_ve('a2', 'b08') = '{"nombre": "Refb08", "estado": "no_cuenta", "causa": "no_valido"}', pg_temp.lo_ve('a2', 'b08')::text;
  -- Decidir su cuenta no decide el invitado.
  perform pg_temp.soy('ad');
  perform public.control_resolver_revision((select r.id from public.revisiones r where r.usuario_id = pg_temp.id('b09') and r.tipo = 'telefono_repetido'), 'sin_prueba');
  assert (pg_temp.ref('b09')).estado = 'por_revisar' and (select r.resuelta_en is null from public.revisiones r where r.id = pg_temp.revision('b09'));
end $$;
-- Tampoco le cambia por qué está en pausa.
reset role;
update public.licencias set sin_prueba = true, hasta = desde + interval '1 second' where usuario_id = pg_temp.id('b11');
update public.ajustes set cobro_desde = now() - interval '100 days';
update public.licencias set conductor_desde = now() - interval '1 day', desde = now() - interval '2 days', hasta = now() - interval '1 day' where usuario_id = pg_temp.id('b11');
do $$ begin
  assert (select s.causa from public.situacion_licencia(pg_temp.id('b11')) s) is distinct from 'numero_repetido';
  update public.revisiones set tipo = 'telefono_repetido' where id = pg_temp.revision('b11');
  assert (select s.causa from public.situacion_licencia(pg_temp.id('b11')) s) = 'numero_repetido', 'con uno de teléfono, sí';
  update public.revisiones set tipo = 'referido_dudoso' where usuario_id = pg_temp.id('b11');
end $$;
update public.ajustes set cobro_desde = null;
set local role authenticated;

-- 10. Control: quién ha invitado, sus invitados, y anular con motivo.
do $$
declare r jsonb; f jsonb; orden constant text := 'select public.control_anular_referido(%L, %L, %L)';
begin
  perform pg_temp.soy('ad');
  r := public.control_referidos();
  assert r ->> 'cuantos' = '2' and r #>> '{filas,0,nombre}' = 'Refa2 Apellido Inventado' and r #> '{filas,0}' @> '{"cuentan": 3, "todos": 7}'
    and r #> '{filas,1}' @> '{"cuentan": 1, "todos": 2}', r::text;
  r := public.control_referidos(jsonb_build_object('invita', pg_temp.id('a2')));
  assert r -> 'cuantos' = '{"todos": 7, "cuenta": 3, "apuntado": 0, "por_revisar": 3, "no_cuenta": 1}' and r #>> '{invita,codigo}' = pg_temp.codigo('a2'), r::text;
  r := public.control_referidos(jsonb_build_object('invita', pg_temp.id('a2'), 'estado', 'por_revisar'));
  assert jsonb_array_length(r -> 'filas') = 3;
  select x into f from jsonb_array_elements(r -> 'filas') x where x #>> '{invitado,id}' = pg_temp.id('b10')::text;
  assert f ->> 'revision' = pg_temp.revision('b10')::text and f -> 'dudas' = '["aparato"]', f::text;
  perform set_config('prueba.control', octet_length(f::text)::text, true);
  perform pg_temp.falla('select public.control_referidos(''{"inventado": 1}'')', '22023');
  perform pg_temp.falla('select public.control_referidos(''{"estado": "cuenta"}'')', '22023');
  perform pg_temp.falla(format('select public.control_referidos(''{"invita": "%s"}'')', gen_random_uuid()), 'PT404');
  perform pg_temp.falla('select public.control_referidos(''{}'', ''{}'')', '22023');

  perform pg_temp.falla(format(orden, f ->> 'id', f ->> 'cambiada_en', '  '), '22023', 'motivo');
  perform pg_temp.falla(format(orden, f ->> 'id', now() - interval '1 day', 'x'), 'PT409', 'cambio');
  perform pg_temp.falla(format(orden, gen_random_uuid(), now(), 'x'), 'PT404');
  perform public.control_anular_referido((f ->> 'id')::uuid, (f ->> 'cambiada_en')::timestamptz, ' Es la misma persona ');
  perform public.control_anular_referido((f ->> 'id')::uuid, null, 'Otra vez');
  assert (select v.decision = 'no_cuenta' and v.correo = 'ad@prueba.test' from public.revisiones v where v.id = pg_temp.revision('b10')), 'sale de «Por revisar»';
  -- Uno que ya contaba: deja de contar, y queda desde cuándo contó.
  perform public.control_anular_referido((pg_temp.ref('b07')).id, (pg_temp.ref('b07')).cambiada_en, 'Prueba');
  assert (pg_temp.ref('b07')).contado_en is not null and (pg_temp.ref('b07')).estado = 'no_cuenta';
  r := public.control_referidos(jsonb_build_object('invita', pg_temp.id('a2'), 'estado', 'no_cuenta'));
  assert r #> '{cuantos,cuenta}' = '2' and jsonb_path_exists(r, '$.filas[*].anulado ? (@.motivo == "Es la misma persona" && @.por == "ad@prueba.test")'), r::text;
  assert pg_temp.lo_ve('a2', 'b10') = '{"nombre": "Refb10", "estado": "no_cuenta", "causa": "anulado"}', 'el motivo lo ve solo control';
  -- El anulado ni se quita ni prueba otra vez.
  perform pg_temp.soy('b10');
  perform pg_temp.falla('select public.quitar_codigo()', 'PT409', 'no_cuenta');
  perform pg_temp.falla(format('select public.poner_codigo(%L)', pg_temp.codigo('a1')), 'PT409', 'ya_tienes');
end $$;

-- 11. Apagarla no corta: los apuntados siguen contando, se puede quitar y repetir el suyo contesta. Nuevos, no.
do $$
declare avisos text;
begin
  perform pg_temp.pone('b13', pg_temp.codigo('a1')), pg_temp.pone('b14', pg_temp.codigo('a1'));
  avisos := pg_temp.novedades('a1');
  perform pg_temp.ajusta('{"encendida": false}');
  assert (select x ->> 'en_marcha' from jsonb_array_elements(public.control_funciones() -> 'funciones') x where x ->> 'clave' = 'referidos') = '4', 'b09, b11, b13 y b14';
  perform pg_temp.viaja('b13', array['c1', 'c2', 'c3', 'c4', 'c1']);
  assert (pg_temp.ref('b13')).estado = 'cuenta' and pg_temp.novedades('a1') = avisos, 'cuenta, sin avisar de algo que no se ve';
  assert pg_temp.pone('b14', pg_temp.codigo('a1')) ->> 'estado' = 'apuntado';
  perform public.quitar_codigo();
  assert (pg_temp.ref('b14')).id is null;
  perform pg_temp.falla(format('select public.poner_codigo(%L)', pg_temp.codigo('a1')), 'PT410', 'referidos');
  perform pg_temp.ajusta('{"encendida": true}');
end $$;

-- 12. Con «ref_clientes», también los clientes, y suman los viajes que piden. Al apagarlo, los apuntados siguen.
do $$
declare viaje uuid;
begin
  perform pg_temp.ajusta('{"ref_clientes": true, "ref_viajes": 1}');
  assert pg_temp.pone('c4', pg_temp.codigo('a1')) ->> 'estado' = 'apuntado';
  assert public.mis_referidos() ? 'codigo';
  perform pg_temp.ajusta('{"ref_clientes": false}');
  viaje := pg_temp.aceptado('e1', 'c4');
  perform pg_temp.soy('c4');
  perform public.terminar_viaje(viaje);
  assert (pg_temp.ref('c4')).clase = 'cliente' and (pg_temp.ref('c4')).estado = 'cuenta', (pg_temp.ref('c4'))::text;
  assert public.mis_referidos() #>> '{me_invito,estado}' = 'cuenta';
  perform pg_temp.soy('c3');
  perform pg_temp.falla('select public.mis_referidos()', '23514', 'rol');
  perform pg_temp.ajusta('{"ref_viajes": 5}');
end $$;

-- 13. Al borrar una cuenta queda el número, sin nombre.
do $$
declare r jsonb;
begin
  perform pg_temp.pone('b15', pg_temp.codigo('a1'));
  perform pg_temp.base($q$delete from auth.users where id in (pg_temp.id('b01'), pg_temp.id('b11'), pg_temp.id('b15'))$q$);
  perform pg_temp.soy('a1');
  r := public.mis_referidos();
  assert r ->> 'cuentan' = '3' and r -> 'filas' @> '[{"estado": "cuenta"}, {"estado": "no_cuenta", "causa": "cuenta_borrada"}]'
    and (select count(*) from jsonb_array_elements(r -> 'filas') f where not f ? 'nombre') = 2, r::text;
  perform pg_temp.soy('ad');
  r := public.control_referidos(jsonb_build_object('invita', pg_temp.id('a2')));
  assert r #> '{cuantos,por_revisar}' = '1' and r::text !~ 'Refb11', r::text;
  assert public.control_resumen() ->> 'referidos_por_decidir' = '1';
  -- Quien invitó: su gente sigue, y su código deja de existir.
  perform set_config('prueba.codigo_a2', pg_temp.codigo('a2'), true);
  perform pg_temp.base($q$delete from auth.users where id = pg_temp.id('a2')$q$);
  perform pg_temp.soy('b06');
  assert public.mis_referidos() -> 'me_invito' = '{"estado": "cuenta", "viajes": 5}', public.mis_referidos()::text;
  assert pg_temp.pone('b16', current_setting('prueba.codigo_a2')) ->> 'estado' = 'no_existe';
end $$;

-- 14. De 20 en 20, sin repetir ni saltar. Y lo que pesa.
reset role;
insert into auth.users (id) select ('00000000-0000-0000-0000-000000491' || lpad(n::text, 3, '0'))::uuid from generate_series(1, 45) n;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select ('00000000-0000-0000-0000-000000491' || lpad(n::text, 3, '0'))::uuid, 'Dayana Inventada', 'conductor', 'Invitalandia', '+53 5 949 10' || lpad(n::text, 2, '0'), true
from generate_series(1, 45) n;
insert into public.referidos (invita_id, invitado_id, clase, viajes, viajes_meta, puesto_en, hasta)
select pg_temp.id('e1'), ('00000000-0000-0000-0000-000000491' || lpad(n::text, 3, '0'))::uuid, 'conductor', 2, 5, now() - make_interval(days => n % 7), now() + interval '30 days'
from generate_series(1, 45) n;
set local role authenticated;
do $$
declare r jsonb; tras jsonb; vistas integer := 0; paginas integer := 0; ids text[] := '{}';
begin
  perform pg_temp.soy('e1');
  loop
    r := public.mis_referidos(tras);
    if tras is null then
      perform set_config('prueba.veinte', octet_length(r::text)::text, true);
    end if;
    vistas := vistas + jsonb_array_length(r -> 'filas');
    paginas := paginas + 1;
    tras := r -> 'tras';
    exit when tras is null;
  end loop;
  assert vistas = 45 and paginas = 3 and not r ? 'codigo', format('%s %s', vistas, paginas);
  perform pg_temp.falla('select public.mis_referidos(''{}'')', '22023');
  assert public.mis_referidos('null') ? 'codigo';
  perform pg_temp.soy('ad');
  loop
    r := public.control_referidos(jsonb_build_object('invita', pg_temp.id('e1')), tras);
    ids := ids || array(select x ->> 'id' from jsonb_array_elements(r -> 'filas') x);
    tras := r -> 'tras';
    exit when tras is null;
  end loop;
  assert cardinality(ids) = 45 and (select count(distinct x) from unnest(ids) x) = 45;
end $$;
reset role;

-- 15. La limpieza: lo que no contó, a los 12 meses de acabarse; lo que cuenta, solo si ya no queda nadie.
delete from public.referidos;
insert into public.referidos (invita_id, invitado_id, clase, estado, causa, viajes_meta, puesto_en, hasta, contado_en, cambiada_en) values
  (pg_temp.id('a1'), pg_temp.id('b02'), 'conductor', 'apuntado', null, 5, now() - interval '3 years', now() - interval '12 months 1 day', null, now()),
  (pg_temp.id('a1'), pg_temp.id('b03'), 'conductor', 'apuntado', null, 5, now() - interval '3 years', now() - interval '11 months', null, now()),
  (pg_temp.id('a1'), pg_temp.id('b04'), 'conductor', 'no_cuenta', 'no_valido', 5, now() - interval '3 years', now() - interval '2 years', null, now() - interval '12 months 1 day'),
  (pg_temp.id('a1'), pg_temp.id('b05'), 'conductor', 'no_cuenta', 'no_valido', 5, now() - interval '3 years', now() - interval '2 years', null, now() - interval '11 months'),
  (pg_temp.id('a1'), null, 'conductor', 'cuenta', null, 5, now() - interval '3 years', now() - interval '2 years', now() - interval '2 years', now() - interval '2 years'),
  (null, null, 'conductor', 'cuenta', null, 5, now() - interval '3 years', now() - interval '2 years', now() - interval '2 years', now() - interval '2 years');
do $$ begin
  assert privado.olvidar_referidos() = 3 and privado.olvidar_referidos() = 0, (select string_agg(r::text, ' ') from public.referidos r);
  assert (select count(*) from public.referidos r) = 3 and (select count(*) from public.referidos r where r.invitado_id in (pg_temp.id('b03'), pg_temp.id('b05'))) = 2;
  assert (select count(*) from cron.job where jobname = 'olvidar-referidos') = 1;
end $$;

select format('«Invitar» vacío %s; con 20 %s; poner el código %s; un caso por decidir %s; fila de control %s', current_setting('prueba.vacia'),
  current_setting('prueba.veinte'), current_setting('prueba.pone'), current_setting('prueba.caso'), current_setting('prueba.control')) as bytes \gset
\echo '  bytes:' :bytes
rollback;
\echo '✔ 49 invitar'
