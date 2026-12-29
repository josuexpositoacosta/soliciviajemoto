-- Pruebas de la ayuda entre conductores (8E1): pedir, a quién se avisa y qué ve cada uno, «Voy», «Ahora no», «No puedo ir», cerrar, caducar,
-- enviar_posicion(), control y limpieza. Datos inventados y casi todos en el mismo sitio: simultaneas.sh la pasa también, con distancias
-- imitadas; lo que depende de ellas solo se mira con PostGIS de verdad.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql
-- Sin tarifa, tarjeta y teléfono no hay pausa por no pagar, y aquí se prueba.
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (gen_random_uuid(), 'Normal', 500, 30, true) on conflict do nothing;
\ir _tarjeta.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000480' || quien)::uuid $$;
create function pg_temp.aux(cual text) returns uuid language sql as $$ select ('48000000-0000-0000-0000-0000000000' || cual)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', quien || '@prueba.test')
    || case when quien = 'd0' then '{"app_metadata": {"rol": "admin"}}' else '{}'::jsonb end)::text, true);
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
-- Con ese cambio, eso es cierto. Después se deshace.
create function pg_temp.con(cambio text, cierto text) returns void language plpgsql as $$
declare r boolean;
begin
  begin
    perform pg_temp.base(cambio);
    execute 'select ' || cierto into r;
    raise exception using errcode = 'P0099';
  exception when sqlstate 'P0099' then null;
  end;
  assert r, format('con «%s» no se cumple: %s', cambio, cierto);
end $$;
create function pg_temp.fila(cual text) returns public.auxilios language sql security definer as $$
  select a from public.auxilios a where a.id = pg_temp.aux(cual);
$$;
create function pg_temp.avisos(quien text, evento text default 'auxilio') returns integer language sql security definer as $$
  select count(*)::integer from realtime.messages m where m.topic = 'conductor:' || pg_temp.id(quien) and m.event = evento;
$$;
create function pg_temp.pide(cual text, tipo text default 'Ponche', nota text default 'Rueda de atrás') returns jsonb language sql as $$
  select public.pedir_auxilio(pg_temp.aux(cual), tipo, nota, true, 22.41234, -79.96123);
$$;
create function pg_temp.mando() returns jsonb language sql as $$ select public.enviar_posicion(22.41301, -79.96102, true) $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- a1 y a5 piden; a2, a3 y a4 pueden ayudar; c1, cliente; d0, administrador.
insert into auth.users (id, email) select pg_temp.id(s), 'auxilio-' || s || '@prueba.test' from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'c1', 'd0']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select pg_temp.id(s), 'Auxilio ' || s, case when s like 'a%' then 'conductor' else 'cliente' end::public.rol_usuario, 'Auxilandia', '+53 5 948 000' || n,
       s like 'a%', extensions.st_setsrid(extensions.st_makepoint(-79.96102, 22.41301), 4326), now()
from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'c1']) with ordinality t(s, n);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.id(s), 'moto', 'Jawa', 'P94800' || right(s, 1), 'Azul' from unnest(array['a1', 'a2', 'a3', 'a4', 'a5']) s;
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;
create temp table distancias as
  select extensions.st_distance(extensions.st_setsrid(extensions.st_makepoint(-79.9, 22.4), 4326)::extensions.geography,
                                extensions.st_setsrid(extensions.st_makepoint(-79.8, 22.4), 4326)::extensions.geography) > 0 as de_verdad;
grant select on distancias to authenticated;

do $$ begin
  assert (select not f.encendida and f.desde_version is null from public.funciones f where f.clave = 'auxilio'), 'apagada, y aún no se puede encender';
  assert privado.en_marcha('auxilio') = 0;
end $$;
set local role authenticated;
do $$
declare s text;
begin
  foreach s in array array['a1', 'a2', 'a3', 'a4', 'a5', 'c1'] loop
    perform pg_temp.soy(s);
    perform public.abrir_app(p_instalacion_id => 'auxilio-tel-' || s, p_modelo => 'Redmi', p_version_app => '0.3.0', p_funciones => '0', p_novedad => 0);
  end loop;
  perform pg_temp.base('update public.perfiles set disponible = true where ciudad = ''Auxilandia'' and rol = ''conductor''');
end $$;

-- 1. Apagada: nada nuevo. Decir que no quiere ayudar, siempre.
do $$
begin
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select pg_temp.pide('01')$q$, 'PT410', 'auxilio');
  perform pg_temp.falla('select public.quiero_ayudar(true)', 'PT410', 'auxilio');
  perform pg_temp.falla('select public.auxilio_listas()', 'PT410', 'auxilio');
  perform public.quiero_ayudar(false);
  assert public.auxilio_actual() is null and pg_temp.mando() is null;
  perform pg_temp.base($q$update public.funciones set encendida = true, desde_version = '0.3.0', valores = '{}' where clave = 'auxilio'$q$);
end $$;

-- 2. «Quiero ayudar» nace apagado, es solo de conductores y sale en su perfil cuando es que sí. Nadie toca las tablas por su cuenta.
do $$
declare s text; r jsonb;
begin
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select public.quiero_ayudar(true)', '23514', 'rol');
  perform pg_temp.falla($q$select pg_temp.pide('01')$q$, '23514', 'rol');
  foreach s in array array['a2', 'a3'] loop
    perform pg_temp.soy(s);
    r := public.abrir_app(p_instalacion_id => 'auxilio-tel-' || s, p_modelo => 'Redmi', p_version_app => '0.3.0', p_funciones => '0', p_novedad => 0);
    assert not r -> 'perfil' ? 'quiere_ayudar', r::text;
    perform public.quiero_ayudar(true), public.quiero_ayudar(true);
    r := public.abrir_app(p_instalacion_id => 'auxilio-tel-' || s, p_modelo => 'Redmi', p_version_app => '0.3.0', p_funciones => '0', p_novedad => 0);
    assert r #> '{perfil,quiere_ayudar}' = 'true', r::text;
  end loop;
  perform pg_temp.falla('select public.quiero_ayudar(null)', '23514');
  perform pg_temp.falla('update public.perfiles set quiere_ayudar = false', '42501');
  perform pg_temp.falla('select 1 from public.auxilios', '42501');
  perform pg_temp.falla(format('select privado.ficha_auxilio(%L, %L)', pg_temp.aux('01'), pg_temp.id('a1')), '42501');
  perform pg_temp.falla('select public.control_auxilios()', '42501');

  r := public.auxilio_listas();
  assert r -> 'tipos' -> 0 = '{"nombre": "Ponche", "icono": "ponche"}' and jsonb_array_length(r -> 'tipos') = 4
    and r -> 'emergencias' -> 0 = '{"nombre": "Policía", "dato": "106", "icono": "policia"}' and jsonb_array_length(r -> 'emergencias') = 3, r::text;
  assert public.auxilio_listas(r ->> 'v') is null;
  perform set_config('prueba.listas', octet_length(r::text)::text, true);
end $$;

-- 3. Pedir: cada dato mal dice cuál es. Avisa a los dos que quieren. Repetirlo no crea otro, tampoco con la función ya apagada.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select pg_temp.pide('01', 'Hambre')$q$, '23514', 'tipo');
  perform pg_temp.falla($q$select pg_temp.pide('01', null)$q$, '23514', 'tipo');
  perform pg_temp.falla($q$select pg_temp.pide('01', 'Ponche', repeat('a', 201))$q$, '23514', 'nota');
  perform pg_temp.falla($q$select public.pedir_auxilio(pg_temp.aux('01'), 'Ponche', null, null, 22.4, -79.9)$q$, '23514', 'pago');
  perform pg_temp.falla($q$select public.pedir_auxilio(pg_temp.aux('01'), 'Ponche', null, true, null, -79.9)$q$, '23514', 'punto');
  perform pg_temp.falla($q$select public.pedir_auxilio(pg_temp.aux('01'), 'Ponche', null, true, 91, -79.9)$q$, '23514', 'punto');
  perform pg_temp.falla($q$select public.pedir_auxilio(null, 'Ponche', null, true, 22.4, -79.9)$q$, '23514');

  r := pg_temp.pide('01');
  assert r @> '{"soy": "pide", "estado": "buscando", "tipo": "Ponche", "icono": "ponche", "pago": true, "nota": "Rueda de atrás", "avisados": 2,
    "lat": 22.41234, "lon": -79.96123}' and not r ? 'con', r::text;
  assert (r ->> 'caduca_en')::timestamptz = date_trunc('second', now() + interval '60 minutes'), r::text;
  assert pg_temp.avisos('a2') = 1 and pg_temp.avisos('a3') = 1 and pg_temp.avisos('a4') = 0 and pg_temp.avisos('a1') = 0;
  perform set_config('prueba.pide', octet_length(r::text)::text, true);
  assert public.auxilio_actual() = r and public.auxilio_actual(pg_temp.aux('01')) = r;
  perform pg_temp.con('update public.funciones set encendida = false where clave = ''auxilio''', format('pg_temp.pide(''01'', ''Hambre'') = %L', r));
  assert pg_temp.avisos('a2') = 1, 'repetirlo no avisa otra vez';
  perform pg_temp.falla($q$select pg_temp.pide('02')$q$, 'PT409', 'en_marcha');
  perform pg_temp.soy('a5');
  perform pg_temp.falla($q$select pg_temp.pide('01')$q$, 'PT409', 'id');
end $$;

-- 4. Antes de «Voy»: sin nombre, sin teléfono y con el punto de la cuadrícula. El aviso del canal lleva solo el id.
do $$
declare r jsonb; corto jsonb; real boolean := (select de_verdad from distancias);
begin
  perform pg_temp.soy('a2');
  r := public.auxilio_actual();
  assert r @> '{"soy": "cerca", "estado": "buscando", "tipo": "Ponche", "nota": "Rueda de atrás", "pago": true,
    "con": {"transporte": "moto", "marca": "Jawa", "color": "Azul"}}', r::text;
  assert r::text !~ '948|Auxilio a1|chapa|41234|96123|avisados', r::text;
  if real then
    assert r @> '{"lat": 22.4130, "lon": -79.9605, "m": 100}', r::text;
  end if;
  perform set_config('prueba.cerca', octet_length(r::text)::text, true);
  corto := pg_temp.mando();
  assert corto - 'auxilio' = '{}' and corto -> 'auxilio' = jsonb_build_object('id', pg_temp.aux('01'), 'estado', 'buscando', 'tipo', 'Ponche', 'icono', 'ponche',
    'pago', true, 'm', r -> 'm'), corto::text;
  assert octet_length(corto::text) < 200, corto::text;
  perform set_config('prueba.aviso', octet_length(corto::text)::text, true);
  assert public.enviar_posicion(22.41301, -79.96102, false) is null, 'solo a quien lo pregunta';
  assert pg_temp.mando() = corto, 'sigue saliendo mientras siga abierto: así el teléfono sabe cuándo quitarlo';
  -- Encendida o no, lo pedido se avisa.
  perform pg_temp.con('update public.funciones set encendida = false where clave = ''auxilio''', format('pg_temp.mando() = %L', corto));

  -- Quien pide sabe por su propia posición que el suyo sigue.
  perform pg_temp.soy('a1');
  assert pg_temp.mando() = jsonb_build_object('auxilio', jsonb_build_object('id', pg_temp.aux('01'), 'estado', 'buscando'));
end $$;
reset role;
do $$ begin
  assert not exists (select 1 from realtime.messages m where m.event = 'auxilio' and m.payload::text ~ 'lat|Rueda|Ponche'), 'el aviso lleva solo el id';
end $$;
set local role authenticated;

-- 5. Quien no toca no recibe nada, ni al consultar, ni al mandar su posición, ni diciendo «Voy»; y a quien pide no se le cuenta.
do $$
declare cambio text; nada constant text := 'public.auxilio_actual() is null and public.auxilio_actual(pg_temp.aux(''01'')) is null and pg_temp.mando() is null';
begin
  perform pg_temp.soy('a4');
  execute 'select ' || nada into strict cambio;
  assert cambio::boolean, 'a4 no quiere ayudar';
  perform pg_temp.falla($q$select public.voy(pg_temp.aux('01'))$q$, 'PT409', 'no_puedes');
  perform pg_temp.soy('c1');
  assert public.auxilio_actual() is null and pg_temp.mando() is null;
  perform pg_temp.falla($q$select public.voy(pg_temp.aux('01'))$q$, 'PT409', 'no_puedes');

  perform pg_temp.soy('a2');
  foreach cambio in array array[
    'update public.perfiles set quiere_ayudar = false where id = pg_temp.id(''a2'')',
    'update public.perfiles set disponible = false where id = pg_temp.id(''a2'')',
    'update public.dispositivos set version_app = ''0.2.0'' where usuario_id = pg_temp.id(''a2'')',
    'update public.licencias set estado = ''desactivada'' where usuario_id = pg_temp.id(''a2'')',
    'insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, conductor_id, recogida_en) select pg_temp.aux(''f1''), pg_temp.id(''c1''), ubicacion, ''Auxilandia'', ''asignada'', id, now() from public.perfiles where id = pg_temp.id(''a2'')',
    'insert into privado.auxilio_no values (pg_temp.aux(''01''), pg_temp.id(''a2''))',
    'update public.auxilios set caduca_en = now()'] loop
    perform pg_temp.con(cambio, nada);
    perform pg_temp.con(cambio, 'pg_temp.falla($q$select public.voy(pg_temp.aux(''01''))$q$, ''PT409'') is not null');
  end loop;
  perform pg_temp.con('update public.perfiles set ubicacion_en = now() - interval ''31 minutes'' where id = pg_temp.id(''a2'')', 'public.auxilio_actual() is null');
  -- Un viaje para mañana no estorba.
  perform pg_temp.con('insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, conductor_id, recogida_en) select pg_temp.aux(''f1''), pg_temp.id(''c1''), ubicacion, ''Auxilandia'', ''asignada'', id, now() + interval ''1 day'' from public.perfiles where id = pg_temp.id(''a2'')',
    'public.auxilio_actual() is not null');
  -- A unos 7 km: con 5 no, con 8 sí.
  if (select de_verdad from distancias) then
    perform pg_temp.con('update public.perfiles set ubicacion = extensions.st_setsrid(extensions.st_makepoint(-79.96, 22.475), 4326) where id = pg_temp.id(''a2'')',
      'public.auxilio_actual() is null and public.enviar_posicion(22.475, -79.96, true) is null');
    perform pg_temp.con('update public.funciones set valores = ''{"aux_km": 8}'' where clave = ''auxilio''', 'public.enviar_posicion(22.475, -79.96, true) is not null');
  end if;
end $$;

-- 6. «Ahora no»: no se le repite. «Voy»: gana el primero; desde ahí, punto exacto y teléfono, solo entre los dos.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('a3');
  perform public.quiero_ayudar(true), public.dejar_auxilio(pg_temp.aux('01')), public.dejar_auxilio(pg_temp.aux('01'));
  assert public.auxilio_actual() is null and pg_temp.mando() is null;
  perform pg_temp.falla($q$select public.dejar_auxilio(pg_temp.aux('99'))$q$, 'PT404');
  perform pg_temp.falla($q$select public.voy(pg_temp.aux('99'))$q$, 'PT404');
  perform pg_temp.soy('a1');
  assert (public.auxilio_actual() ->> 'estado') = 'buscando' and pg_temp.avisos('a1') = 0, '«Ahora no» no molesta a nadie';
  perform pg_temp.falla($q$select public.dejar_auxilio(pg_temp.aux('01'))$q$, 'PT409', 'tuyo');
  perform pg_temp.falla($q$select public.voy(pg_temp.aux('01'))$q$, 'PT409', 'no_puedes');

  perform pg_temp.soy('a2');
  perform pg_temp.falla($q$select public.voy(pg_temp.aux('01'), true)$q$, 'PT409', 'no_puedes');
  r := public.voy(pg_temp.aux('01'));
  assert r @> '{"soy": "ayuda", "estado": "en_camino", "lat": 22.41234, "lon": -79.96123, "nota": "Rueda de atrás",
    "con": {"nombre": "Auxilio a1", "telefono": "+53 5 948 0001", "marca": "Jawa"}}' and not r -> 'con' ?| array['lat', 'chapa'], r::text;
  assert public.voy(pg_temp.aux('01')) = r and public.auxilio_actual() = r and pg_temp.avisos('a1') = 1, 'repetirlo no avisa otra vez';
  perform set_config('prueba.voy', octet_length(r::text)::text, true);
  perform pg_temp.falla($q$select pg_temp.pide('02')$q$, 'PT409', 'ayudando');
  assert pg_temp.mando() = jsonb_build_object('auxilio', jsonb_build_object('id', pg_temp.aux('01'), 'estado', 'en_camino'));
  perform pg_temp.mando();
  assert pg_temp.avisos('a1', 'auxilio_posicion') = 1, 'solo queda la última posición';
  -- Que lo pidan con la función apagada o deje de querer ayudar no corta el que lleva.
  perform pg_temp.con('update public.funciones set encendida = false where clave = ''auxilio''', 'public.auxilio_actual() ->> ''soy'' = ''ayuda''');
  perform pg_temp.con('update public.perfiles set quiere_ayudar = false, disponible = false where id = pg_temp.id(''a2'')', 'public.auxilio_actual() #>> ''{con,telefono}'' is not null');

  perform pg_temp.soy('a1');
  r := public.auxilio_actual();
  assert r @> '{"soy": "pide", "estado": "en_camino", "con": {"nombre": "Auxilio a2", "telefono": "+53 5 948 0002", "chapa": "P948002",
    "lat": 22.41301, "lon": -79.96102, "hace_s": 0}}' and not r ? 'avisados', r::text;
  perform set_config('prueba.espera', octet_length(r::text)::text, true);
  perform pg_temp.con('update public.perfiles set ubicacion_en = now() - interval ''31 minutes'' where id = pg_temp.id(''a2'')',
    'not public.auxilio_actual() -> ''con'' ? ''lat''');
  perform pg_temp.con('update public.perfiles set telefono_visible = false where id = pg_temp.id(''a2'')', 'not public.auxilio_actual() -> ''con'' ? ''telefono''');

  -- Los demás, nada.
  perform pg_temp.soy('a4');
  perform public.quiero_ayudar(true);
  assert public.auxilio_actual() is null and public.auxilio_actual(pg_temp.aux('01')) is null and pg_temp.mando() is null;
  perform pg_temp.falla($q$select public.voy(pg_temp.aux('01'))$q$, 'PT409', 'otro');
  perform pg_temp.falla($q$select public.cerrar_auxilio(pg_temp.aux('01'))$q$, 'PT404');
end $$;

-- 7. «No puedo ir»: vuelve a buscar y avisa a los demás (a4), pero no a quien dijo «Ahora no» (a3) ni a él mismo. Con el tiempo entero.
do $$
declare antes integer := pg_temp.avisos('a3'); r jsonb;
begin
  perform pg_temp.base('update public.auxilios set caduca_en = now() + interval ''5 minutes''');
  perform pg_temp.soy('a2');
  perform public.dejar_auxilio(pg_temp.aux('01')), public.dejar_auxilio(pg_temp.aux('01'));
  assert public.auxilio_actual() is null and public.auxilio_actual(pg_temp.aux('01')) is null and pg_temp.mando() is null, 'ya no ve nada';
  assert pg_temp.avisos('a4') = 1 and pg_temp.avisos('a3') = antes and pg_temp.avisos('a2') = 1 and pg_temp.avisos('a1') = 2;
  assert pg_temp.avisos('a1', 'auxilio_posicion') = 0;
  perform pg_temp.falla($q$select public.voy(pg_temp.aux('01'))$q$, 'PT409', 'no_puedes');
  perform pg_temp.soy('a3');
  assert public.auxilio_actual() is null;
  perform pg_temp.soy('a1');
  r := public.auxilio_actual();
  assert r @> '{"estado": "buscando", "avisados": 1}' and not r ? 'con'
    and (r ->> 'caduca_en')::timestamptz = date_trunc('second', now() + interval '60 minutes'), r::text;
end $$;

-- 8. «Ya llegué», terminar y dar las gracias, cada cosa una vez. Cerrado, ni teléfono ni puntos.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('a4');
  perform public.voy(pg_temp.aux('01')), pg_temp.mando();
  r := public.voy(pg_temp.aux('01'), true);
  assert r ? 'llegada_en' and public.voy(pg_temp.aux('01'), true) = r and pg_temp.avisos('a1') = 4, r::text;
  perform pg_temp.mando();
  assert pg_temp.avisos('a1', 'auxilio_posicion') = 0, 'ya llegó: no hace falta seguirlo';
  perform pg_temp.falla($q$select public.cerrar_auxilio(pg_temp.aux('01'), 'Yo mismo')$q$, '23514', 'rol');
  perform pg_temp.falla($q$select public.cerrar_auxilio(pg_temp.aux('01'), null, true)$q$, '23514', 'rol');
  perform public.cerrar_auxilio(pg_temp.aux('01')), public.cerrar_auxilio(pg_temp.aux('01'));
  assert pg_temp.avisos('a1') = 5 and public.auxilio_actual() is null;
  perform pg_temp.soy('a1');
  r := public.auxilio_actual(pg_temp.aux('01'));
  assert r @> '{"soy": "pide", "estado": "terminado", "con": {"nombre": "Auxilio a4"}}'
    and not r ?| array['lat', 'lon', 'nota', 'caduca_en'] and not r -> 'con' ?| array['telefono', 'lat', 'chapa'], r::text;
  perform pg_temp.falla($q$select public.cerrar_auxilio(pg_temp.aux('01'), repeat('a', 61))$q$, '23514', 'gracias');
  perform public.cerrar_auxilio(pg_temp.aux('01'), ' Muy rápido '), public.cerrar_auxilio(pg_temp.aux('01'), 'Otra cosa', true);
  assert (pg_temp.fila('01')).estado = 'terminado';
  perform pg_temp.soy('a4');
  assert public.auxilio_actual(pg_temp.aux('01')) @> '{"soy": "ayuda", "gracias": "Muy rápido"}' and pg_temp.avisos('a4') = 2;
  perform pg_temp.falla($q$select public.voy(pg_temp.aux('00'))$q$, 'PT404');
  perform pg_temp.soy('a2');
  perform pg_temp.falla($q$select public.voy(pg_temp.aux('01'))$q$, 'PT409', 'cerrado');
end $$;

-- 9. Cancelar: buscando y con alguien en camino. El tope del día cuenta también los cancelados. En pausa por no pagar se puede pedir; bloqueado, no.
do $$
begin
  perform pg_temp.soy('a1');
  perform pg_temp.con($q$update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0;
      update public.licencias set desde = now() - interval '50 days', conductor_desde = now() - interval '50 days', hasta = now() - interval '10 days'
      where usuario_id = pg_temp.id('a1')$q$,
    $q$(public.abrir_app('auxilio-tel-a1', 'Redmi', '0.3.0') #>> '{licencia,causa}') = 'sin_pagar' and pg_temp.pide('02') ->> 'estado' = 'buscando'$q$);
  perform pg_temp.con('update public.licencias set estado = ''desactivada'' where usuario_id = pg_temp.id(''a1'')',
    'pg_temp.falla($q$select pg_temp.pide(''02'')$q$, ''23514'', ''bloqueado'') is not null');
  perform pg_temp.pide('02', 'Avería', ' '), public.cerrar_auxilio(pg_temp.aux('02'));
  assert (pg_temp.fila('02')).estado = 'cancelado' and (pg_temp.fila('02')).nota is null;
  perform pg_temp.pide('03', 'Remolque');
  perform pg_temp.soy('a2');
  perform public.voy(pg_temp.aux('03'));
  perform pg_temp.soy('a1');
  perform public.cerrar_auxilio(pg_temp.aux('03'), null, true);
  perform pg_temp.falla($q$select pg_temp.pide('04')$q$, 'PT409', 'al_dia');
  perform pg_temp.con('update public.funciones set valores = ''{"aux_dia": 4}'' where clave = ''auxilio''', 'pg_temp.pide(''04'') is not null');
  perform pg_temp.con('update public.auxilios set creado_en = creado_en - interval ''1 day''', 'pg_temp.pide(''04'') is not null');
  perform pg_temp.soy('a2');
  assert public.auxilio_actual(pg_temp.aux('03')) @> '{"soy": "ayuda", "estado": "cancelado"}' and public.auxilio_actual() is null;
end $$;

-- 10. Caducar. Pasada su hora no se ve, aunque la tarea no haya corrido, y se puede pedir otro. En camino, a las 4 h. Los abiertos conservan su hora y
-- el nombre de su tipo.
do $$
begin
  perform pg_temp.soy('a5');
  perform pg_temp.pide('05', 'Sin gasolina');
  perform pg_temp.con($q$update public.funciones set valores = '{"aux_min": 15, "aux_tipos": [{"nombre": "Otra", "icono": "otros", "orden": 1, "activa": true}]}' where clave = 'auxilio'$q$,
    $q$public.auxilio_actual() @> '{"tipo": "Sin gasolina"}' and (public.auxilio_actual() ->> 'caduca_en')::timestamptz > now() + interval '59 minutes'$q$);
  perform pg_temp.base('update public.auxilios set caduca_en = now() - interval ''1 minute'' where id = pg_temp.aux(''05'')');
  assert public.auxilio_actual() is null and public.auxilio_actual(pg_temp.aux('05')) ->> 'estado' = 'caducado' and pg_temp.mando() is null;
  perform pg_temp.con('select 1', 'pg_temp.pide(''06'') ->> ''estado'' = ''buscando'' and (pg_temp.fila(''05'')).estado = ''caducado''');
  perform pg_temp.base('do $x$ begin assert privado.caducar_auxilios() = 1 and privado.caducar_auxilios() = 0; end $x$');
  assert (pg_temp.fila('05')).cerrado_en = now() - interval '1 minute';
  perform pg_temp.pide('06');
  perform pg_temp.soy('a2');
  perform public.voy(pg_temp.aux('06')), pg_temp.mando();
  assert (pg_temp.fila('06')).caduca_en = now() + interval '4 hours' and pg_temp.avisos('a5', 'auxilio_posicion') = 1;
  perform pg_temp.base('update public.auxilios set caduca_en = now() where id = pg_temp.aux(''06'')');
  perform public.dejar_auxilio(pg_temp.aux('06'));
  assert (pg_temp.fila('06')).ayuda_id = pg_temp.id('a2'), 'pasada su hora no vuelve a buscar';
  assert public.auxilio_actual() is null and not public.auxilio_actual(pg_temp.aux('06')) -> 'con' ? 'telefono';
  perform pg_temp.base('do $x$ begin assert privado.caducar_auxilios() = 1; end $x$');
  assert pg_temp.avisos('a5', 'auxilio_posicion') = 0;
end $$;

-- 11. Control: los de hoy y los abiertos de ayer, de 20 en 20 y sin repetir, sin puntos ni notas.
do $$
declare r jsonb; tras jsonb; vistas text[] := '{}'; paginas integer := 0;
begin
  perform pg_temp.base($q$
    insert into public.auxilios (id, conductor_id, tipo, icono, nota, pago, punto, estado, creado_en, caduca_en, cerrado_en)
    select ('48000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid, pg_temp.id('a3'), 'Ponche', 'ponche', 'La nota', false, p.ubicacion, 'cancelado',
      now(), now(), now() from generate_series(1, 45) n join public.perfiles p on p.id = pg_temp.id('a3')$q$);
  perform pg_temp.base($q$update public.auxilios set creado_en = now() - interval '2 days' where id in (pg_temp.aux('02'), pg_temp.aux('03'))$q$);
  perform pg_temp.base($q$update public.auxilios set estado = 'buscando', cerrado_en = null, caduca_en = now() + interval '1 hour' where id = pg_temp.aux('02')$q$);
  perform pg_temp.soy('d0');
  loop
    r := public.control_auxilios(tras);
    assert jsonb_array_length(r -> 'filas') <= 20 and r::text !~ 'nota|"lat|punto|41234', r::text;
    vistas := vistas || array(select x ->> 'id' from jsonb_array_elements(r -> 'filas') x);
    paginas := paginas + 1;
    if paginas = 1 then perform set_config('prueba.control', octet_length(r::text)::text, true); end if;
    tras := r -> 'tras';
    exit when tras is null;
  end loop;
  assert cardinality(vistas) = (r ->> 'cuantos')::integer and (select count(distinct v) from unnest(vistas) v) = cardinality(vistas)
    and paginas = ceil(cardinality(vistas) / 20.0), format('%s %s', paginas, cardinality(vistas));
  assert pg_temp.aux('02')::text = any (vistas) and pg_temp.aux('03')::text <> all (vistas), 'el abierto de ayer sí; el cerrado, no';
  assert pg_temp.aux('01')::text = any (vistas);
  perform pg_temp.falla($q$select public.control_auxilios('{"id": "x"}')$q$, '22023');
  assert (select x -> 'en_marcha' = '1' from jsonb_array_elements(public.control_funciones() -> 'funciones') x where x ->> 'clave' = 'auxilio');
end $$;
reset role;

-- 12. Limpieza: a las 24 h de cerrarse, punto, nota, gracias y quién dijo que no; a los 90 días, la fila. Los abiertos, nunca.
do $$
begin
  update public.auxilios set cerrado_en = now() - interval '23 hours' where id = pg_temp.aux('01');
  perform privado.olvidar_auxilios(100000);
  assert (pg_temp.fila('01')).nota is not null and exists (select 1 from privado.auxilio_no n where n.auxilio_id = pg_temp.aux('01')), 'aún no';
  update public.auxilios set cerrado_en = now() - interval '25 hours' where id = pg_temp.aux('01');
  update public.auxilios set cerrado_en = now() - interval '91 days' where id = pg_temp.aux('03');
  perform privado.olvidar_auxilios(100000);
  assert num_nonnulls((pg_temp.fila('01')).punto, (pg_temp.fila('01')).nota, (pg_temp.fila('01')).gracias) = 0 and (pg_temp.fila('01')).tipo = 'Ponche'
    and not exists (select 1 from privado.auxilio_no n where n.auxilio_id = pg_temp.aux('01')), 'a las 24 h';
  assert (pg_temp.fila('03')).id is null and (pg_temp.fila('02')).punto is not null, 'a los 90 días';
  assert exists (select 1 from privado.limpiezas l where l.que = 'auxilios');
  assert (select count(*) from cron.job where jobname in ('caducar-auxilios', 'olvidar-auxilios')) = 2, 'programadas';
  -- Borrar la cuenta de quien fue no borra el auxilio; la de quien lo pidió, sí.
  delete from auth.users where id = pg_temp.id('a4');
  assert (pg_temp.fila('01')).id is not null and (pg_temp.fila('01')).ayuda_id is null;
  delete from auth.users where id = pg_temp.id('a1');
  assert (pg_temp.fila('01')).id is null;
end $$;

select format('aviso en enviar_posicion %s; ficha antes de «Voy» %s, después %s; quien pide, buscando %s y con ayuda en camino %s; listas %s; control, 20 filas %s',
  current_setting('prueba.aviso'), current_setting('prueba.cerca'), current_setting('prueba.voy'), current_setting('prueba.pide'),
  current_setting('prueba.espera'), current_setting('prueba.listas'), current_setting('prueba.control')) as bytes \gset
\echo '  bytes:' :bytes
rollback;
\echo '✔ 48 auxilio entre conductores'
