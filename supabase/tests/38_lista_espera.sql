-- Pruebas de la lista de espera del pago (8B2): el id del teléfono, trabajar mientras se busca, lo que llega repetido, tarde o en otro orden, lo
-- que decide un administrador y los ajustes. Tarjetas, teléfonos y números inventados. simultaneas.sh la pasa también en Actions, con lo de a la vez.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000380' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0380-' || quien || '@prueba.test')
    || case when quien in ('ad', 'ae') then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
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

-- a1 a a3 en pausa sin pagar · c1 cliente · ad y ae administradores
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0380-' || s || '@prueba.test', case when s in ('ad', 'ae') then '{"rol": "admin"}' else '{}' end::jsonb
from unnest(array['a1', 'a2', 'a3', 'c1', 'ad', 'ae']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Espera ' || s, case when s ~ '^a\d$' then 'conductor' else 'cliente' end::public.rol_usuario, 'Esperalandia',
       case when s ~ '^a\d$' then '+53 5 938 000' || right(s, 1) end, s ~ '^a\d$'
from unnest(array['a1', 'a2', 'a3', 'c1', 'ad', 'ae']) s;
insert into public.licencias (usuario_id, desde, hasta) select p.id, now(), now() + interval '30 days' from public.perfiles p where p.ciudad = 'Esperalandia';
select public.apuntar_telefono(p.id, p.telefono) from (select * from public.perfiles where ciudad = 'Esperalandia' and rol = 'conductor' order by id) p;
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('38000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
\ir _tarjeta.sql
delete from privado.tarjetas_cobro;
insert into privado.tarjetas_cobro (id, nombre, banco, numero, cifras, titular, telefono, orden, retirada_en, gracia_dias) values
  ('38000000-0000-0000-0000-0000000000f1', 'Primera', 'BPA', '0000111122223333', '3333', 'Titular Inventado', '50000000', 1, null, null),
  ('38000000-0000-0000-0000-0000000000f2', 'Segunda', 'BANDEC', '0000111122224444', '4444', null, '50000001', 2, null, null),
  ('38000000-0000-0000-0000-0000000000f3', 'Sin teléfono', null, '0000111122225555', '5555', null, null, 3, null, null),
  ('38000000-0000-0000-0000-0000000000f4', 'Retirada', null, '0000111122226666', '6666', null, '50000002', 4, now() - interval '2 days', 7);
delete from privado.contactos_ayuda;
insert into privado.contactos_ayuda (id, canal, dato, orden) values (gen_random_uuid(), 'whatsapp', '5350000001', 1);

create function pg_temp.limpio(automatico boolean default false) returns void language plpgsql security definer as $$
declare todos uuid[] := array[pg_temp.id('a1'), pg_temp.id('a2'), pg_temp.id('a3')];
begin
  delete from privado.esperas_pago where usuario_id = any (todos);
  delete from public.pagos where usuario_id = any (todos) or numero like 'FALSO38%';
  delete from privado.esperas_pago where usuario_id = any (todos);
  delete from public.avisos_pago where usuario_id = any (todos);
  delete from public.pagos_esperados where usuario_id = any (todos);
  delete from privado.tarjetas_vistas; delete from privado.novedades;
  update public.funciones set valores = case when automatico then '{"pago_a_mano": "solo"}' else '{}' end::jsonb where clave = 'pago';
  update public.tarifas set importe = 500 where id = '38000000-0000-0000-0000-000000000001';
  update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30,
    dias_aviso_previo = 15, dias_aviso = '{7,3,1}', pago_automatico = automatico, pago_automatico_max = null, version_minima = null, comprobar_numero_sms = false where unica;
  update public.licencias set desde = now() - interval '200 days', conductor_desde = now() - interval '50 days', hasta = now() - interval '10 days',
    tipo = 'prueba', estado = 'activa', causa = null, sin_prueba = false, guardado = '0', guardado_en = null, tarifa_id = null, mes_decidido = null
  where usuario_id = any (todos);
  update privado.telefonos_desde set desde = now() - interval '60 days' where usuario_id = any (todos);
end $$;
-- Un id del teléfono.
create function pg_temp.t(n text) returns uuid language sql as $$ select md5('0380' || n)::uuid $$;
-- Llega el SMS a los administradores. Sin teléfono, solo se une por el número.
create function pg_temp.llega(n text, telefono text default null, cambios jsonb default '{}') returns text language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_recibir_sms(jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('id', md5('sms38' || n)::uuid, 'numero', 'FALSO38' || lpad(n, 6, '0'),
    'importe', 500, 'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333', 'telefono', telefono)) || cambios));
  perform set_config('request.jwt.claims', antes, true);
  return concat_ws(' ', r #>> '{0,estado}', (select string_agg(z, '+') from jsonb_array_elements_text(r #> '{0,razones}') z));
end $$;
create function pg_temp.num(n text) returns text language sql as $$ select 'FALSO38' || lpad(n, 6, '0') $$;
create function pg_temp.causa(quien text) returns text language sql security definer as $$ select coalesce(causa, 'trabaja') from public.situacion_licencia(pg_temp.id(quien)) $$;
create function pg_temp.dias(quien text) returns integer language sql security definer as $$
  select round(extract(epoch from hasta - now()) / 86400)::integer from public.licencias where usuario_id = pg_temp.id(quien) $$;
-- «esperando 1, a_mano 2»: por orden, con el final del número.
create function pg_temp.lista(quien text) returns text language sql security definer as $$
  select coalesce(string_agg(concat_ws(' ', estado, ltrim(substr(numero, 8), '0')), ', ' order by n), 'nada') from privado.esperas_pago where usuario_id = pg_temp.id(quien) $$;
create function pg_temp.deuda(quien text) returns uuid language sql security definer as $$
  select id from public.pagos_esperados where usuario_id = pg_temp.id(quien) and estado = 'abierto' $$;
create function pg_temp.antes(quien text) returns interval language sql security definer as $$
  select max(antes) - now() from privado.esperas_pago where usuario_id = pg_temp.id(quien) and estado in ('esperando', 'encontrado', 'a_mano') $$;
create function pg_temp.adelanta(quien text, cuanto interval) returns void language sql security definer as $$
  update privado.esperas_pago set empezado_en = empezado_en - cuanto, avisado_en = avisado_en - cuanto, desde = desde - cuanto, antes = antes - cuanto
  where usuario_id = pg_temp.id(quien) $$;
-- Con los SMS de quien cobra leídos: lo que pasa si no se leen está en 39_repaso_cobro.sql.
create function pg_temp.pasa_la_hora() returns void language sql security definer as $$
  insert into privado.repasos_cobro (telefono, leido)
  select distinct t, tstzmultirange(tstzrange(now() - interval '100 days', now(), '[]')) from privado.esperas_pago x, unnest(x.telefonos) t on conflict do nothing;
  select privado.avisar_esperas() $$;
create function pg_temp.novedades(quien text) returns integer language sql security definer as $$
  select count(*)::integer from privado.novedades where usuario_id = pg_temp.id(quien) and app = 'control' and tipo = 'pago_en_espera' $$;
create function pg_temp.pon(orden text) returns void language plpgsql security definer as $$ begin execute orden; end $$;
-- Como la app de control: con lo que tiene delante. Decide el último aviso de ese conductor.
create function pg_temp.fila(quien text) returns jsonb language sql security definer as $$
  select jsonb_build_object('id', n, 'cambiada_en', cambiada_en) from privado.esperas_pago where usuario_id = pg_temp.id(quien) order by n desc limit 1 $$;
create function pg_temp.decide(quien text, decision text, motivo text default null) returns jsonb language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); f jsonb := pg_temp.fila(quien); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_decidir_aviso((f ->> 'id')::bigint, (f ->> 'cambiada_en')::timestamptz, decision, motivo);
  perform set_config('request.jwt.claims', antes, true);
  return r;
end $$;
create function pg_temp.marca(n text) returns timestamptz language sql security definer as $$ select cambiada_en from public.pagos where id = md5('sms38' || n)::uuid $$;
create function pg_temp.ajusta(cambios jsonb) returns jsonb language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_cambiar_funcion('pago', (select (f ->> 'cambiada_en')::timestamptz
    from jsonb_array_elements(public.control_funciones() -> 'funciones') f where f ->> 'clave' = 'pago'), cambios);
  perform set_config('request.jwt.claims', antes, true);
  return r;
end $$;
create function pg_temp.pago(n text) returns text language sql security definer as $$
  select concat_ws(' ', estado, array_to_string(razones, '+')) from public.pagos where id = md5('sms38' || n)::uuid $$;
-- Un mes después: ya debe lo siguiente.
create function pg_temp.mes(quien text) returns void language sql security definer as $$
  update public.licencias set hasta = now() - interval '10 days' where usuario_id = pg_temp.id(quien) $$;
-- Avisó dos veces de la misma deuda y se confirmó con el 1: queda abierto el 2, con número o sin él.
create function pg_temp.con_uno_viejo(quien text, con_numero boolean default true) returns void language plpgsql as $$
declare deuda uuid;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy(quien);
  deuda := (public.mi_pago(false, pg_temp.t('1')) ->> 'deuda')::uuid;
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si', null, deuda);
  perform public.avisar_pago(pg_temp.num('2'), pg_temp.t('2'), 'si', null, deuda);
  if not con_numero then
    perform pg_temp.pon(format('update privado.esperas_pago set numero = null where usuario_id = %L and numero = %L', pg_temp.id(quien), pg_temp.num('2')));
  end if;
  perform pg_temp.llega('1');
  perform pg_temp.soy('ad');
  perform public.control_confirmar_pago(md5('sms381')::uuid, pg_temp.id(quien), pg_temp.marca('1'));
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. Permisos: cada uno lo suyo, control solo un administrador, y las tablas y piezas de dentro, nadie.
do $$
declare quien text; orden text;
begin
  foreach orden in array array['public.control_lista_espera()', 'public.control_decidir_aviso(1, now(), ''rechazar'', ''Porque sí'')'] loop
    foreach quien in array array['a1', 'c1'] loop
      perform pg_temp.soy(quien);
      perform pg_temp.falla('select ' || orden, '42501');
    end loop;
  end loop;
  set local role anon;
  foreach orden in array array['public.control_lista_espera()', 'public.control_decidir_aviso(1, now(), ''rechazar'', ''Porque sí'')', 'public.mis_avisos_pago()',
    'public.mi_pago(true, gen_random_uuid())', 'public.avisar_pago(null, gen_random_uuid())'] loop
    perform pg_temp.falla('select ' || orden, '42501');
  end loop;
  set local role authenticated;
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select public.mis_avisos_pago()', '23514');
  perform pg_temp.falla('select public.avisar_pago(null, gen_random_uuid())', '23514');
  perform pg_temp.falla('select public.mi_pago(true, gen_random_uuid())', '23514');
  perform pg_temp.soy('ad');
  foreach orden in array array['* from privado.esperas_pago', '* from privado.esperas_cambios', 'privado.avisar_esperas()', 'privado.trabaja_esperando(auth.uid())',
    '* from privado.espera_por_id(auth.uid(), auth.uid())', 'privado.ajuste_pago(''horas_verificacion'')'] loop
    perform pg_temp.falla('select ' || orden, '42501');
  end loop;
end $$;

-- 2. La app instalada: sin id, la misma forma de siempre. Y no se apunta nada como empezado.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  r := public.mi_pago();
  assert (select array_agg(k order by k) from jsonb_object_keys(r) k) = '{cobro,debe,para,plan,vence,whatsapp}', r::text;
  assert (select array_agg(k order by k) from jsonb_object_keys(r -> 'cobro') k) = '{tarjeta,telefono,titular}' and pg_temp.lista('a1') = 'nada', r::text;
  assert public.avisar_pago() = '{"estado": "en_revision"}' and public.avisar_pago() = '{"estado": "en_revision"}';
  assert public.avisar_pago(pg_temp.num('1')) = '{"estado": "en_revision"}' and pg_temp.lista('a1') = 'esperando 1', pg_temp.lista('a1');
  assert public.avisar_pago(pg_temp.num('2')) = '{"estado": "en_revision"}' and pg_temp.lista('a1') = 'esperando 2', 'corrige el que no apareció: ' || pg_temp.lista('a1');
  r := public.mi_pago();
  assert r ->> 'estado' = 'en_revision' and (r ->> 'debe')::boolean and not r ?| array['cobro', 'avisos', 'deuda'], r::text;
  perform pg_temp.falla($q$select public.avisar_pago('123')$q$, '22023');
end $$;

-- 3. La app nueva: a dónde pagar, con todas las tarjetas que valen, y queda apuntado que empezó. Eso no deja trabajar.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  r := public.mi_pago(false, pg_temp.t('1'));
  assert r #>> '{cobro,id}' = '38000000-0000-0000-0000-0000000000f1' and r #>> '{cobro,banco}' = 'BPA' and (r ->> 'deuda')::uuid = pg_temp.deuda('a1'), r::text;
  assert r -> 'tarjetas' = '[{"id": "38000000-0000-0000-0000-0000000000f2", "nombre": "Segunda", "banco": "BANDEC", "tarjeta": "0000111122224444", "telefono": "50000001"}]',
    'ni la retirada ni la que no tiene teléfono: ' || r;
  assert r ->> 'confirmacion' = 'obligatoria' and r ->> 'buscar_h' = '6' and r #>> '{codigos,transferir}' = '*444*45#' and r #>> '{bancos,1,codigo}' = '02', r::text;
  assert r #>> '{avisos,0,estado}' = 'empezado' and (r #>> '{avisos,0,id}')::uuid = pg_temp.t('1') and not r ? 'estado', r::text;
  assert pg_temp.causa('a1') = 'sin_pagar', 'empezar no es pagar';
  assert (select v.espera from public.verificar_licencia('x') v) = '{"estado": "empezado"}';
  -- Otra vez, o con la app instalada otra vez: es el mismo.
  perform public.mi_pago(true, pg_temp.t('1'));
  perform public.mi_pago(true, pg_temp.t('2'));
  assert pg_temp.lista('a1') = 'empezado', pg_temp.lista('a1');
  -- Dijo que no: no queda nada.
  assert public.avisar_pago(null, pg_temp.t('2'), 'no') = '{"estado": "cerrado"}' and pg_temp.lista('a1') = 'nada';
  assert public.avisar_pago(null, pg_temp.t('2'), 'no') = '{"estado": "cerrado"}', 'repetido';
  -- Sin que le toque, no se enseña ni se apunta.
  perform pg_temp.pon(format('update public.licencias set hasta = now() + interval ''20 days'' where usuario_id = %L', pg_temp.id('a2')));
  perform pg_temp.soy('a2');
  r := public.mi_pago(false, pg_temp.t('1'));
  assert not r ?| array['cobro', 'tarjetas', 'codigos', 'bancos', 'avisos', 'debe'] and pg_temp.lista('a2') = 'nada', r::text;
end $$;

-- 4. «Ya pagué» y «No sé si pagué»: los dos trabajan igual. Repetir contesta lo mismo y no renueva las horas.
do $$
declare r jsonb; otra jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.mi_pago(false, pg_temp.t('1'));
  r := public.avisar_pago(null, pg_temp.t('1'), 'si', null, pg_temp.deuda('a1'), 500, '38000000-0000-0000-0000-0000000000f2', 600);
  assert r ->> 'estado' = 'en_revision' and r ->> 'espera' = 'esperando' and r ? 'antes' and r ? 'aviso' and not r ?| array['id', 'hasta', 'motivo'], r::text;
  assert pg_temp.causa('a1') = 'trabaja' and pg_temp.antes('a1') = '24 hours' and pg_temp.dias('a1') = -10, 'trabaja, sin días de regalo';
  assert public.avisar_pago(null, pg_temp.t('1'), 'si', null, pg_temp.deuda('a1'), 500, null, 900) = r, 'repetido, lo mismo';
  assert public.avisar_pago(null, pg_temp.t('1'), 'no') = r, 'un «no» que llega tarde no lo borra';
  select to_jsonb(v) into otra from public.verificar_licencia('x') v;
  assert otra ->> 'estado' = 'activa' and otra #>> '{espera,estado}' = 'esperando' and otra ->> 'pagar_antes' is null, otra::text;
  r := public.mi_pago(false, pg_temp.t('1'));
  assert (r ->> 'debe')::boolean and r ->> 'estado' = 'en_revision' and r #>> '{avisos,0,tarjeta}' = '4444' and not r ? 'cobro', r::text;
  -- Con otro id y sin número es el mismo pago: contesta cuál.
  r := public.avisar_pago(null, pg_temp.t('9'), 'si');
  assert (r ->> 'id')::uuid = pg_temp.t('1') and pg_temp.lista('a1') = 'esperando', r::text;
  perform pg_temp.adelanta('a1', '10 hours');
  perform public.avisar_pago(null, pg_temp.t('1'), 'si');
  perform public.avisar_pago(pg_temp.num('5'), pg_temp.t('5'), 'si');
  assert pg_temp.antes('a1') = '14 hours', 'otro aviso de la misma deuda no da más horas: ' || pg_temp.antes('a1');

  -- No sabe, porque no pudo consultar: 48 h más, una vez.
  perform pg_temp.soy('a2');
  r := public.avisar_pago(null, pg_temp.t('1'), 'no_se');
  assert r ->> 'espera' = 'esperando' and pg_temp.causa('a2') = 'trabaja' and pg_temp.antes('a2') = '72 hours', pg_temp.antes('a2')::text;
  perform public.avisar_pago(null, pg_temp.t('1'), 'no_se');
  assert pg_temp.antes('a2') = '72 hours';
end $$;

-- 5. El dinero llega antes o después: lo mismo. Y lo que dice el teléfono no confirma nada.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio(true);
  perform pg_temp.soy('a1');
  perform public.mi_pago(false, pg_temp.t('1'));
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si', 'sms', pg_temp.deuda('a1'), 500, null, 5);
  assert pg_temp.dias('a1') = -10, 'su palabra no basta';
  assert pg_temp.llega('1') = 'confirmado' and pg_temp.lista('a1') = 'confirmado 1' and pg_temp.dias('a1') = 30, pg_temp.lista('a1');
  r := public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si');
  assert r ->> 'estado' = 'confirmado' and r ? 'hasta' and not r ? 'espera', r::text;
  assert (select v.espera from public.verificar_licencia('x') v) is null;
  -- Al revés.
  perform pg_temp.soy('a2');
  assert pg_temp.llega('2') = 'por_revisar sin_conductor';
  r := public.avisar_pago(pg_temp.num('2'), pg_temp.t('1'), 'si');
  assert r ->> 'estado' = 'confirmado' and pg_temp.lista('a2') = 'confirmado 2' and pg_temp.lista('a1') = 'confirmado 1', r::text;
  -- Sin avisar: el SMS trae su teléfono y cierra lo que empezó.
  perform pg_temp.soy('a3');
  perform public.mi_pago(false, pg_temp.t('1'));
  assert pg_temp.llega('3', '59380003') = 'confirmado' and pg_temp.lista('a3') = 'confirmado', pg_temp.lista('a3');
end $$;

-- 6. Con tu toque: el cambio de paso se ve en la respuesta, aunque «estado» siga igual para las apps de antes.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.avisar_pago(null, pg_temp.t('1'), 'si');
  assert pg_temp.llega('1', '59380001') = 'por_confirmar';
  r := public.avisar_pago(null, pg_temp.t('1'), 'si');
  assert r ->> 'estado' = 'en_revision' and r ->> 'espera' = 'encontrado' and not r ? 'antes', r::text;
  perform pg_temp.soy('a2');
  perform public.avisar_pago(null, pg_temp.t('1'), 'si');
  assert pg_temp.llega('2', '59380002', '{"importe": 400}') = 'por_revisar importe';
  r := public.avisar_pago(null, pg_temp.t('1'), 'si');
  assert r ->> 'espera' = 'a_mano' and pg_temp.causa('a2') = 'trabaja', r::text;
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select pg_temp.decide(%L, %L, %L)', 'a2', 'rechazar', 'No está'), 'PT409', 'tiene_pago');
  perform public.control_rechazar_pago(md5('sms382')::uuid, pg_temp.marca('2'), 'Falta dinero');
  perform pg_temp.soy('a2');
  r := public.avisar_pago(null, pg_temp.t('1'), 'si');
  assert r ->> 'estado' = 'rechazado' and r ->> 'motivo' = 'Falta dinero' and pg_temp.causa('a2') = 'sin_pagar', r::text;
  -- Confirmado y deshecho.
  perform pg_temp.soy('ad');
  perform public.control_confirmar_pago(md5('sms381')::uuid, pg_temp.id('a1'), pg_temp.marca('1'));
  assert pg_temp.lista('a1') = 'confirmado';
  perform public.control_deshacer_pago(md5('sms381')::uuid, pg_temp.marca('1'), 'No era suyo');
  assert pg_temp.lista('a1') = 'rechazado' and pg_temp.causa('a1') = 'sin_pagar', concat(pg_temp.lista('a1'), pg_temp.causa('a1'));
end $$;

-- 7. Un aviso sin número que llega tarde no abre la deuda siguiente: ni con la deuda, ni la app de antes.
do $$
declare r jsonb; deuda uuid;
begin
  perform pg_temp.limpio(true);
  perform pg_temp.soy('a1');
  deuda := (public.mi_pago(false, pg_temp.t('1')) ->> 'deuda')::uuid;
  perform pg_temp.llega('1', '59380001');
  assert pg_temp.dias('a1') = 30;
  assert public.avisar_pago() ->> 'estado' = 'confirmado', 'la app de antes';
  r := public.avisar_pago(null, pg_temp.t('7'), 'si', null, deuda);
  assert r ->> 'estado' = 'confirmado' and r ? 'hasta' and pg_temp.deuda('a1') is null and pg_temp.lista('a1') = 'confirmado', r::text;
  -- Un mes después ya debe otra vez: el aviso viejo sigue siendo del pago viejo.
  perform pg_temp.pon(format('update public.licencias set hasta = now() - interval ''10 days'' where usuario_id = %L', pg_temp.id('a1')));
  r := public.avisar_pago(null, pg_temp.t('8'), 'si', null, deuda);
  assert r ->> 'estado' = 'confirmado' and pg_temp.causa('a1') = 'sin_pagar' and pg_temp.lista('a1') = 'confirmado', r::text;
  r := public.avisar_pago(null, pg_temp.t('1'), 'si', null, deuda);
  assert r ->> 'estado' = 'confirmado' and pg_temp.causa('a1') = 'sin_pagar', r::text;
  -- El de este mes, sí.
  assert public.avisar_pago(null, pg_temp.t('10'), 'si') ->> 'espera' = 'esperando' and pg_temp.causa('a1') = 'trabaja';
end $$;

-- 8. Lo de otra cuenta no sirve: ni su id, ni su deuda, ni su número. Y ninguna pista de que exista.
do $$
declare r jsonb; ajena uuid;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  ajena := (public.mi_pago(false, pg_temp.t('1')) ->> 'deuda')::uuid;
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si');
  perform pg_temp.soy('a2');
  r := public.avisar_pago(null, pg_temp.t('1'), 'si', null, ajena);
  assert r ->> 'espera' = 'esperando' and pg_temp.lista('a1') = 'esperando 1' and pg_temp.lista('a2') = 'esperando' and pg_temp.deuda('a2') <> ajena, r::text;
  assert jsonb_array_length(public.mis_avisos_pago() -> 'filas') = 1 and public.mis_avisos_pago()::text !~ 'FALSO', public.mis_avisos_pago()::text;
  -- El mismo número, dicho por los dos: al llegar, lo mira una persona.
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si');
  assert pg_temp.llega('1') = 'por_revisar varios_conductores';
  assert pg_temp.lista('a1') = 'a_mano 1' and pg_temp.lista('a2') = 'a_mano 1', concat(pg_temp.lista('a1'), ' · ', pg_temp.lista('a2'));
  perform pg_temp.soy('ad');
  perform public.control_unir_pago(md5('sms381')::uuid, pg_temp.marca('1'), pg_temp.id('a1'));
  assert pg_temp.lista('a1') = 'encontrado 1' and pg_temp.lista('a2') = 'a_mano 1', concat(pg_temp.lista('a1'), ' · ', pg_temp.lista('a2'));
  perform public.control_confirmar_pago(md5('sms381')::uuid, pg_temp.id('a1'), pg_temp.marca('1'));
  assert pg_temp.lista('a1') = 'confirmado 1' and pg_temp.dias('a2') = -10;
  perform pg_temp.soy('a3');
  r := public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si');
  assert r ->> 'estado' = 'rechazado' and r ->> 'motivo' like '%ya se usó%' and pg_temp.lista('a3') = 'nada' and pg_temp.causa('a3') = 'sin_pagar', r::text;
end $$;

-- 9. Se cumplen las horas: se avisa a los administradores, una vez, y nadie queda en pausa. Si después aparece, se une.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si');
  perform pg_temp.pasa_la_hora();
  assert pg_temp.lista('a1') = 'esperando 1' and pg_temp.novedades('ad') = 0;
  perform pg_temp.adelanta('a1', '21 hours');
  perform pg_temp.soy('ad');
  r := public.control_lista_espera(0, null, pg_temp.id('a1'));
  assert (r #>> '{filas,0,urgente}')::boolean and not r -> 'filas' -> 0 ? 'vencida' and not (r ->> 'mas')::boolean, r::text;
  perform pg_temp.adelanta('a1', '4 hours');
  perform pg_temp.pasa_la_hora();
  perform pg_temp.pasa_la_hora();
  assert pg_temp.lista('a1') = 'a_mano 1' and pg_temp.novedades('ad') = 1 and pg_temp.novedades('ae') = 1 and pg_temp.novedades('a1') = 0;
  assert pg_temp.causa('a1') = 'trabaja', 'solo lo para un administrador';
  r := public.control_lista_espera(0, null, pg_temp.id('a1')) #> '{filas,0}';
  assert (r ->> 'vencida')::boolean and not r ?| array['urgente', 'pago', 'cambios'] and r #>> '{conductor,nombre}' = 'Espera a1', r::text;
  assert (public.control_resumen() #>> '{pagos,espera_vencida}')::integer >= 1, public.control_resumen()::text;
  assert jsonb_array_length(public.control_conductores('{"causa": "pago_en_revision", "ciudad": "esperalandia"}') -> 'filas') = 1;
  perform pg_temp.soy('a1');
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si');
  perform pg_temp.pasa_la_hora();
  assert pg_temp.novedades('ad') = 1, 'repetir no vuelve a avisar';
  assert pg_temp.llega('1') = 'por_confirmar' and pg_temp.lista('a1') = 'encontrado 1', pg_temp.lista('a1');
end $$;

-- 10. Un administrador lo rechaza y lo reabre. Con otro aviso de la misma deuda no se lo salta; si el dinero aparece, vuelve solo.
do $$
declare r jsonb; f jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.avisar_pago(null, pg_temp.t('1'), 'si');
  perform pg_temp.falla(format('select pg_temp.decide(%L, %L, %L)', 'a1', 'rechazar', 'x'), '22023', 'motivo');
  perform pg_temp.falla(format('select pg_temp.decide(%L, %L)', 'a1', 'rechazar'), '22023', 'motivo');
  perform pg_temp.falla(format('select pg_temp.decide(%L, %L)', 'a1', 'borrar'), '22023');
  perform pg_temp.falla(format('select pg_temp.decide(%L, %L)', 'a1', 'reabrir'), 'PT409', 'estado');
  f := pg_temp.fila('a1');
  r := pg_temp.decide('a1', 'rechazar', 'No aparece en el banco');
  assert r ->> 'estado' = 'rechazado' and r #>> '{cambios,0,por}' = 'prueba-0380-ad@prueba.test' and pg_temp.causa('a1') = 'sin_pagar', r::text;
  assert pg_temp.decide('a1', 'rechazar', 'No aparece en el banco') = r, 'dos toques, uno en el historial';
  perform pg_temp.soy('ae');
  perform pg_temp.falla(format('select public.control_decidir_aviso(%s, %L, %L, %L)', f ->> 'id', f ->> 'cambiada_en', 'rechazar', 'Otro motivo'), 'PT409', 'cambio');
  perform pg_temp.falla('select public.control_decidir_aviso(-1, now(), ''rechazar'', ''Porque sí'')', 'PT404');
  assert jsonb_array_length(public.control_lista_espera(0, null, pg_temp.id('a1')) -> 'filas') = 0
    and jsonb_array_length(public.control_lista_espera(0, 'rechazado', pg_temp.id('a1')) -> 'filas') = 1;
  perform pg_temp.falla('select public.control_lista_espera(0, ''otro'')', '22023');

  perform pg_temp.soy('a1');
  r := public.mi_pago();
  assert r ->> 'estado' = 'rechazado' and r ->> 'motivo' = 'No aparece en el banco' and r ? 'cobro', 'lo ve también la app de antes: ' || r;
  r := public.avisar_pago(null, pg_temp.t('1'), 'si');
  assert r ->> 'estado' = 'rechazado' and r ->> 'motivo' = 'No aparece en el banco', r::text;
  assert public.avisar_pago(null, pg_temp.t('2'), 'si') ->> 'estado' = 'en_revision' and pg_temp.causa('a1') = 'pago_en_revision', pg_temp.causa('a1');
  perform public.avisar_pago();
  assert pg_temp.causa('a1') = 'pago_en_revision' and pg_temp.lista('a1') = 'rechazado, esperando', pg_temp.lista('a1');
  perform pg_temp.soy('ad');
  assert (public.control_lista_espera(0, null, pg_temp.id('a1')) #>> '{filas,0,sin_horas}')::boolean;
  assert pg_temp.llega('1', '59380001') = 'por_confirmar' and pg_temp.causa('a1') = 'trabaja', 'su dinero llegó';

  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.avisar_pago(null, pg_temp.t('1'), 'si');
  perform pg_temp.adelanta('a1', '30 hours');
  perform pg_temp.pasa_la_hora();
  perform pg_temp.decide('a1', 'rechazar', 'No aparece');
  r := pg_temp.decide('a1', 'reabrir');
  assert r ->> 'estado' = 'esperando' and jsonb_array_length(r -> 'cambios') = 2 and pg_temp.causa('a1') = 'trabaja' and pg_temp.antes('a1') = '24 hours', r::text;
  assert pg_temp.decide('a1', 'reabrir') = r, 'dos toques';
  -- Bloqueado por otra cosa: avisar no lo desbloquea.
  perform pg_temp.pon(format('update public.licencias set estado = ''desactivada'', causa = ''bloqueado'', motivo_desactivacion = ''Quejas'' where usuario_id = %L', pg_temp.id('a1')));
  assert pg_temp.causa('a1') = 'bloqueado' and not public.mi_pago(true, pg_temp.t('3')) ? 'cobro';
end $$;

-- 11. Varios pagos a la vez, hasta el tope; el que ya llegó no cuenta. Un número escrito mal se corrige con el mismo id.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si', 'escrito');
  perform public.avisar_pago(pg_temp.num('2'), pg_temp.t('1'), 'si', 'lista');
  perform public.avisar_pago(null, pg_temp.t('1'), 'si');
  assert pg_temp.lista('a1') = 'esperando 2', 'corregido, y sin número no se borra: ' || pg_temp.lista('a1');
  perform public.avisar_pago(pg_temp.num('3'), pg_temp.t('3'), 'si');
  perform public.avisar_pago(pg_temp.num('4'), pg_temp.t('4'), 'si');
  perform pg_temp.falla(format('select public.avisar_pago(%L, %L, %L)', pg_temp.num('5'), pg_temp.t('5'), 'si'), 'PT409', 'avisos_abiertos');
  assert public.avisar_pago(pg_temp.num('4'), pg_temp.t('6'), 'si') ->> 'estado' = 'en_revision', 'el mismo número con otro id es el mismo';
  assert pg_temp.lista('a1') = 'esperando 2, esperando 3, esperando 4', pg_temp.lista('a1');
  perform pg_temp.llega('5');
  assert public.avisar_pago(pg_temp.num('5'), pg_temp.t('5'), 'si') ->> 'espera' = 'a_mano', 'ese dinero ya llegó: con tantos números, lo mira una persona';
  perform pg_temp.falla(format('select public.avisar_pago(%L, %L, %L)', pg_temp.num('6'), pg_temp.t('7'), 'si'), 'PT409', 'muchos_numeros');
  perform pg_temp.falla($q$select public.avisar_pago(null, gen_random_uuid(), 'quizás')$q$, '22023');
  perform pg_temp.falla($q$select public.avisar_pago(null, gen_random_uuid(), 'si', 'inventado')$q$, '22023');
  perform pg_temp.falla($q$select public.avisar_pago(null, null, 'no')$q$, '22023');
  -- Lo que no tiene sentido no rompe nada.
  perform pg_temp.soy('a2');
  assert public.avisar_pago(null, pg_temp.t('1'), 'si', 'sms', gen_random_uuid(), -5, gen_random_uuid(), 2147483647) ->> 'espera' = 'esperando';
end $$;

-- 12. Empezó a pagar y mientras cambió algo: se puso gratis, subió la tarifa o se retiró la tarjeta. Lo suyo vale.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.mi_pago(false, pg_temp.t('1'));
  perform pg_temp.pon('update public.ajustes set cobro_desde = null where unica');
  assert public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si') ->> 'espera' = 'esperando', 'gratis, pero el dinero ya salió';
  perform pg_temp.soy('a2');
  perform pg_temp.falla(format('select public.avisar_pago(null, %L, %L)', pg_temp.t('1'), 'si'), 'PT412');
  perform pg_temp.falla('select public.avisar_pago()', 'PT412');

  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.mi_pago(false, pg_temp.t('1'));
  perform pg_temp.pon('update public.tarifas set importe = 900 where id = ''38000000-0000-0000-0000-000000000001''');
  perform pg_temp.pon(format('update public.pagos_esperados set importe = 900 where usuario_id = %L', pg_temp.id('a1')));
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si');
  assert pg_temp.llega('1') = 'por_confirmar', 'pagó lo que se le enseñó';
  perform pg_temp.soy('ad');
  perform public.control_confirmar_pago(md5('sms381')::uuid, pg_temp.id('a1'), pg_temp.marca('1'));
  assert pg_temp.dias('a1') = 30;
  perform pg_temp.soy('a2');
  perform public.avisar_pago(pg_temp.num('2'), pg_temp.t('1'), 'si');
  assert pg_temp.llega('2') = 'por_revisar importe', 'a este se le pidieron 900';

  -- A la segunda tarjeta, que se retira después: se le había enseñado. A la otra retirada, no.
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.mi_pago(false, pg_temp.t('1'));
  perform pg_temp.pon('update privado.tarjetas_cobro set retirada_en = now() - interval ''60 days'', gracia_dias = 7 where cifras = ''4444''');
  assert pg_temp.llega('1', '59380001', '{"cuenta": "4444"}') = 'por_confirmar' and pg_temp.lista('a1') = 'encontrado', pg_temp.lista('a1');
  assert pg_temp.llega('2', '59380002', '{"cuenta": "4444"}') = 'por_revisar cuenta';
  perform pg_temp.pon('update privado.tarjetas_cobro set retirada_en = null, gracia_dias = null where cifras = ''4444''');
end $$;

-- 13. Los pasos que no existen no se pueden dar, ni por error del propio servidor.
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.avisar_pago(null, pg_temp.t('1'), 'si');
  perform pg_temp.falla($q$select pg_temp.pon('update privado.esperas_pago set estado = ''empezado'', avisado_en = null, desde = null, antes = null')$q$, '23514');
  perform pg_temp.falla($q$select pg_temp.pon('update privado.esperas_pago set estado = ''confirmado''')$q$, '23514');
  perform pg_temp.falla($q$select pg_temp.pon('update privado.esperas_pago set id = gen_random_uuid()')$q$, '23514');
  perform pg_temp.falla(format('select pg_temp.pon(%L)', format('insert into privado.esperas_pago (usuario_id, id, estado) values (%L, gen_random_uuid(), ''rechazado'')',
    pg_temp.id('a2'))), '23514');
end $$;

-- 14. Los ajustes: con sus límites, con historial, y sin acortarle a nadie.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.avisar_pago(null, pg_temp.t('1'), 'si');
  perform pg_temp.ajusta('{"horas_verificacion": 12}');
  assert pg_temp.antes('a1') = '24 hours', 'si bajan, no se le acorta';
  perform public.avisar_pago(null, pg_temp.t('1'), 'si') from (select pg_temp.soy('a2')) x;
  assert pg_temp.antes('a2') = '12 hours';
  perform pg_temp.ajusta('{"horas_verificacion": 72}');
  assert pg_temp.antes('a1') = '72 hours' and pg_temp.antes('a2') = '72 hours', 'si suben, se le alarga';
  perform pg_temp.falla($q$select pg_temp.ajusta('{"horas_verificacion": 169}')$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.ajusta('{"horas_verificacion": 4}')$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.ajusta('{"pago_a_mano": "siempre"}')$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.ajusta('{"codigo_transferir": "llama ya"}')$q$, '22023');
  perform pg_temp.ajusta('{"pago_a_mano": "solo", "confirmacion_sms": "recomendada", "codigo_transferir": "*444*46#"}');
  perform pg_temp.soy('a3');
  r := public.mi_pago(false, pg_temp.t('1'));
  assert r ->> 'confirmacion' = 'recomendada' and r #>> '{codigos,transferir}' = '*444*46#', r::text;
end $$;

-- 15. Un aviso solo deja trabajar por su deuda. Pagada con otro, el que queda se busca, pero no vale para el mes siguiente.
do $$
declare r jsonb; deuda uuid; caso text;
begin
  foreach caso in array array['sms', 'a mano', 'juntar'] loop
    perform pg_temp.limpio();
    perform pg_temp.soy('a1');
    deuda := (public.mi_pago(false, pg_temp.t('1')) ->> 'deuda')::uuid;
    perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si', null, deuda);
    perform public.avisar_pago(pg_temp.num('2'), pg_temp.t('2'), 'si', null, deuda);
    if caso = 'sms' then
      perform pg_temp.llega('1');
      perform pg_temp.soy('ad');
      perform public.control_confirmar_pago(md5('sms381')::uuid, pg_temp.id('a1'), pg_temp.marca('1'));
      assert pg_temp.lista('a1') = 'confirmado 1, esperando 2', pg_temp.lista('a1');
    elsif caso = 'a mano' then
      perform pg_temp.soy('ad');
      perform public.control_registrar_pago(md5('sms389')::uuid, pg_temp.id('a1'), 'manual', 500, 'Otro número', null, pg_temp.num('9'));
      assert pg_temp.lista('a1') = 'esperando 1, esperando 2', pg_temp.lista('a1');
    else
      perform pg_temp.soy('ad');
      perform public.control_registrar_pago(md5('sms389')::uuid, pg_temp.id('a1'), 'efectivo', 500, 'En mano');
      perform pg_temp.llega('1');
      perform public.control_juntar_pago(md5('sms381')::uuid, pg_temp.marca('1'), md5('sms389')::uuid, pg_temp.marca('9'));
      assert pg_temp.lista('a1') = 'confirmado 1, esperando 2', pg_temp.lista('a1');
    end if;
    perform pg_temp.adelanta('a1', '30 hours');
    perform pg_temp.pasa_la_hora();
    assert pg_temp.novedades('ad') = 0, caso || ': ya se cobró, no hay nada que avisar';
    r := public.control_lista_espera(0, null, pg_temp.id('a1')) #> '{filas,0}';
    assert (r ->> 'de_mas')::boolean and not r ?| array['vencida', 'urgente'], caso || ': ' || r;
    assert not coalesce(public.control_resumen() -> 'pagos', '{}') ? 'espera_vencida', public.control_resumen()::text;
    perform pg_temp.mes('a1');
    perform pg_temp.soy('a1');
    assert pg_temp.causa('a1') = 'sin_pagar' and (select v.espera from public.verificar_licencia('x') v) is null, caso || ': ' || pg_temp.causa('a1');
    r := public.mi_pago();
    assert r ? 'cobro' and not r ? 'estado', caso || ', ve cómo pagar lo siguiente: ' || r;
    r := public.avisar_pago(pg_temp.num('2'), pg_temp.t('2'), 'si', null, deuda);
    assert r ->> 'estado' = 'en_revision' and (r ->> 'de_mas')::boolean and pg_temp.causa('a1') = 'sin_pagar', r::text;
  end loop;
end $$;

-- 16. Con uno viejo abierto, el del mes siguiente vale: con id o sin él, con número o sin él, y por adelantado.
do $$
declare r jsonb; caso text; deuda uuid;
begin
  foreach caso in array array['id y número', 'id', 'número', 'nada'] loop
    perform pg_temp.con_uno_viejo('a1');
    perform pg_temp.mes('a1');
    perform pg_temp.soy('a1');
    assert pg_temp.causa('a1') = 'sin_pagar';
    r := public.avisar_pago(case when caso like '%número' then pg_temp.num('3') end, case when caso like 'id%' then pg_temp.t('3') end);
    assert r ->> 'estado' = 'en_revision' and pg_temp.causa('a1') = 'trabaja', caso || ': ' || pg_temp.causa('a1');
    assert pg_temp.lista('a1') = 'confirmado 1, esperando 2, esperando' || case when caso like '%número' then ' 3' else '' end, caso || ': ' || pg_temp.lista('a1');
    assert (select v.espera ->> 'estado' from public.verificar_licencia('x') v) = 'esperando';
    -- Y las horas del nuevo, sí se vigilan.
    perform pg_temp.adelanta('a1', '30 hours');
    perform pg_temp.pasa_la_hora();
    assert pg_temp.novedades('ad') = 1 and pg_temp.causa('a1') = 'trabaja';
  end loop;

  -- El viejo, sin número: la app de antes tampoco lo completa, y su SMS se une al nuevo.
  perform pg_temp.con_uno_viejo('a1', false);
  perform pg_temp.mes('a1');
  perform pg_temp.soy('a1');
  perform public.avisar_pago(pg_temp.num('3'));
  assert pg_temp.lista('a1') = 'confirmado 1, esperando, esperando 3' and pg_temp.causa('a1') = 'trabaja', pg_temp.lista('a1');
  perform pg_temp.con_uno_viejo('a1', false);
  perform pg_temp.mes('a1');
  perform pg_temp.soy('a1');
  perform public.avisar_pago();
  perform pg_temp.llega('4', '59380001');
  assert pg_temp.lista('a1') in ('confirmado 1, esperando, a_mano', 'confirmado 1, esperando, encontrado'), pg_temp.lista('a1');

  -- La pantalla que dejó abierta sin contestar pasa a hablar de lo que debe ahora.
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  deuda := (public.mi_pago(false, pg_temp.t('1')) ->> 'deuda')::uuid;
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si', null, deuda);
  perform public.mi_pago(true, pg_temp.t('5'));
  perform pg_temp.llega('1');
  perform public.control_confirmar_pago(md5('sms381')::uuid, pg_temp.id('a1'), pg_temp.marca('1')) from (select pg_temp.soy('ad')) x;
  perform pg_temp.mes('a1');
  perform pg_temp.soy('a1');
  assert (public.mi_pago(false, pg_temp.t('5')) ->> 'deuda')::uuid <> deuda;
  perform public.avisar_pago(pg_temp.num('5'), pg_temp.t('5'), 'si', null, deuda);
  assert pg_temp.causa('a1') = 'trabaja', pg_temp.lista('a1');

  -- Por adelantado, antes de que le toque: cuando le toque, sigue trabajando.
  perform pg_temp.con_uno_viejo('a1');
  perform pg_temp.soy('a1');
  assert not public.mi_pago() ? 'debe';
  r := public.mi_pago(true, pg_temp.t('6'));
  assert public.avisar_pago(pg_temp.num('6'), pg_temp.t('6'), 'si', null, (r ->> 'deuda')::uuid) ->> 'espera' = 'esperando';
  perform pg_temp.pon('select public.preparar_pagos()');
  perform pg_temp.mes('a1');
  assert pg_temp.causa('a1') = 'trabaja', 'pagó por adelantado: ' || pg_temp.lista('a1');
end $$;

-- 17. Los viejos no gastan el tope; el que habla de lo ya pagado no vale para lo siguiente; su dinero, si llega, es un pago de más.
do $$
declare r jsonb; deuda uuid;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  deuda := (public.mi_pago(false, pg_temp.t('1')) ->> 'deuda')::uuid;
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('1'), 'si', null, deuda);
  perform public.avisar_pago(pg_temp.num('2'), pg_temp.t('2'), 'si', null, deuda);
  perform public.avisar_pago(null, pg_temp.t('2'), 'si', null, deuda);
  perform pg_temp.ajusta('{"avisos_abiertos": 2}');
  perform pg_temp.llega('1');
  perform public.control_confirmar_pago(md5('sms381')::uuid, pg_temp.id('a1'), pg_temp.marca('1')) from (select pg_temp.soy('ad')) x;
  perform pg_temp.soy('a1');
  -- Llega tarde otro de la misma deuda.
  r := public.avisar_pago(pg_temp.num('3'), pg_temp.t('3'), 'si', null, deuda);
  assert (r ->> 'de_mas')::boolean and pg_temp.lista('a1') = 'confirmado 1, esperando 2, esperando 3', r::text;
  perform pg_temp.mes('a1');
  assert pg_temp.causa('a1') = 'sin_pagar', 'los dos hablan de lo ya pagado';
  assert public.avisar_pago(pg_temp.num('4'), pg_temp.t('4'), 'si') ->> 'espera' = 'esperando' and pg_temp.causa('a1') = 'trabaja', 'el tope es de los que cuentan';
  perform pg_temp.soy('ad');
  assert public.control_lista_espera(0, null, pg_temp.id('a1')) #>> '{filas,0,numero}' = pg_temp.num('4'), 'primero, el que cuenta';
end $$;
do $$
declare r jsonb;
begin
  perform pg_temp.con_uno_viejo('a1');
  assert pg_temp.llega('2') like 'por_revisar%doble%', pg_temp.pago('2');
  assert pg_temp.lista('a1') = 'confirmado 1, a_mano 2', pg_temp.lista('a1');
  perform pg_temp.soy('ad');
  r := public.control_lista_espera(0, null, pg_temp.id('a1')) #> '{filas,0}';
  assert r ? 'pago' and not r ? 'de_mas', 'ya llegó: se decide en el pago ' || r;
  perform public.control_confirmar_pago(md5('sms382')::uuid, pg_temp.id('a1'), pg_temp.marca('2'));
  assert pg_temp.lista('a1') = 'confirmado 1, confirmado 2' and pg_temp.dias('a1') = 60, pg_temp.dias('a1')::text;
end $$;

-- 18. Se deshace el pago que cerró la deuda: el que quedaba vuelve a contar, con sus horas de entonces.
do $$
begin
  perform pg_temp.con_uno_viejo('a1');
  perform pg_temp.adelanta('a1', '30 hours');
  perform pg_temp.pasa_la_hora();
  assert pg_temp.novedades('ad') = 0;
  perform pg_temp.soy('ad');
  perform public.control_deshacer_pago(md5('sms381')::uuid, pg_temp.marca('1'), 'Era de otro');
  assert pg_temp.lista('a1') = 'rechazado 1, esperando 2' and pg_temp.dias('a1') = -10 and pg_temp.causa('a1') = 'trabaja', concat(pg_temp.lista('a1'), pg_temp.causa('a1'));
  perform pg_temp.pasa_la_hora();
  assert pg_temp.lista('a1') = 'rechazado 1, a_mano 2' and pg_temp.novedades('ad') = 1;
  assert (public.control_lista_espera(0, null, pg_temp.id('a1')) #>> '{filas,0,vencida}')::boolean;
end $$;

-- 19. La limpieza: lo que solo empezó, 90 días; lo decidido, 12 meses, y sin el número a los 90 días. Lo que espera no se borra.
reset role;
do $$
begin
  perform pg_temp.limpio();
  perform public.mi_pago(false, pg_temp.t('1')) from (select pg_temp.soy('a1')) x;
  perform public.avisar_pago(pg_temp.num('2'), pg_temp.t('1'), 'si') from (select pg_temp.soy('a2')) x;
  perform public.avisar_pago(pg_temp.num('3'), pg_temp.t('1'), 'si') from (select pg_temp.soy('a3')) x;
  perform pg_temp.decide('a3', 'rechazar', 'No aparece');
  update privado.esperas_pago set visto_en = now() - interval '91 days', avisado_en = avisado_en - interval '91 days';
  perform public.olvidar_pagos();
  assert pg_temp.lista('a1') = 'nada' and pg_temp.lista('a2') = 'esperando 2' and pg_temp.lista('a3') = 'rechazado', concat_ws(' · ', pg_temp.lista('a1'), pg_temp.lista('a2'), pg_temp.lista('a3'));
  update privado.esperas_pago set avisado_en = now() - interval '13 months';
  perform public.olvidar_pagos();
  assert pg_temp.lista('a2') = 'esperando 2' and pg_temp.lista('a3') = 'rechazado', 'lo de quien aún debe se queda';
  delete from public.pagos_esperados where usuario_id = pg_temp.id('a3');
  perform public.olvidar_pagos();
  assert pg_temp.lista('a2') = 'esperando 2' and pg_temp.lista('a3') = 'nada';
  -- Borrar la cuenta se lleva sus avisos.
  delete from auth.users where id = pg_temp.id('a2');
  assert not exists (select 1 from privado.esperas_pago where usuario_id = pg_temp.id('a2'));
  assert (select count(*) from cron.job where jobname = 'avisar-esperas') = 1;
end $$;

rollback;
\echo '✔ 38_lista_espera'
