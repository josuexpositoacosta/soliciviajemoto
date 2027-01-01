-- Pruebas del repaso completo por teléfono de cobro (8B7): qué cuenta como leído, cuándo se cumplen las horas de un aviso, qué pasa si nadie lee y
-- el margen de fechas. Tarjetas, teléfonos y números inventados. simultaneas.sh la pasa también en Actions, con lo de a la vez.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000390' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0390-' || quien || '@prueba.test')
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
select pg_temp.id(s), 'prueba-0390-' || s || '@prueba.test', case when s in ('ad', 'ae') then '{"rol": "admin"}' else '{}' end::jsonb
from unnest(array['a1', 'a2', 'a3', 'c1', 'ad', 'ae']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Repaso ' || s, case when s ~ '^a\d$' then 'conductor' else 'cliente' end::public.rol_usuario, 'Repasolandia',
       case when s ~ '^a\d$' then '+53 5 939 000' || right(s, 1) end, s ~ '^a\d$'
from unnest(array['a1', 'a2', 'a3', 'c1', 'ad', 'ae']) s;
insert into public.licencias (usuario_id, desde, hasta) select p.id, now(), now() + interval '30 days' from public.perfiles p where p.ciudad = 'Repasolandia';
select public.apuntar_telefono(p.id, p.telefono) from (select * from public.perfiles where ciudad = 'Repasolandia' and rol = 'conductor' order by id) p;
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('39000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
\ir _tarjeta.sql
delete from privado.tarjetas_cobro;
insert into privado.tarjetas_cobro (id, nombre, banco, numero, cifras, titular, telefono, orden, retirada_en, gracia_dias) values
  ('39000000-0000-0000-0000-0000000000f1', 'Primera', 'BPA', '0000111122223333', '3333', 'Titular Inventado', '50000000', 1, null, null),
  ('39000000-0000-0000-0000-0000000000f2', 'Segunda', 'BANDEC', '0000111122224444', '4444', null, '50000001', 2, null, null),
  ('39000000-0000-0000-0000-0000000000f3', 'Sin teléfono', null, '0000111122225555', '5555', null, null, 3, null, null),
  ('39000000-0000-0000-0000-0000000000f4', 'Retirada', null, '0000111122226666', '6666', null, '50000002', 4, now() - interval '2 days', 7);
delete from privado.contactos_ayuda;
insert into privado.contactos_ayuda (id, canal, dato, orden) values (gen_random_uuid(), 'whatsapp', '5350000001', 1);

create function pg_temp.limpio(automatico boolean default false) returns void language plpgsql security definer as $$
declare todos uuid[] := array[pg_temp.id('a1'), pg_temp.id('a2'), pg_temp.id('a3')];
begin
  delete from privado.esperas_pago where usuario_id = any (todos);
  delete from public.pagos where usuario_id = any (todos) or numero like 'FALSO39%';
  delete from privado.esperas_pago where usuario_id = any (todos);
  delete from public.avisos_pago where usuario_id = any (todos);
  delete from public.pagos_esperados where usuario_id = any (todos);
  delete from privado.tarjetas_vistas; delete from privado.novedades;
  update public.funciones set valores = '{}' where clave = 'pago';
  update public.tarifas set importe = 500 where id = '39000000-0000-0000-0000-000000000001';
  update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30,
    dias_aviso_previo = 15, dias_aviso = '{7,3,1}', pago_automatico = automatico, pago_automatico_max = null, version_minima = null, comprobar_numero_sms = false where unica;
  update public.licencias set desde = now() - interval '200 days', conductor_desde = now() - interval '50 days', hasta = now() - interval '10 days',
    tipo = 'prueba', estado = 'activa', causa = null, sin_prueba = false, guardado = '0', guardado_en = null, tarifa_id = null, mes_decidido = null
  where usuario_id = any (todos);
  update privado.telefonos_desde set desde = now() - interval '60 days' where usuario_id = any (todos);
end $$;
-- Un id del teléfono.
create function pg_temp.t(n text) returns uuid language sql as $$ select md5('0390' || n)::uuid $$;
-- Llega el SMS a los administradores. Sin teléfono, solo se une por el número.
create function pg_temp.llega(n text, telefono text default null, cambios jsonb default '{}') returns text language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_recibir_sms(jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('id', md5('sms39' || n)::uuid, 'numero', 'FALSO39' || lpad(n, 6, '0'),
    'importe', 500, 'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333', 'telefono', telefono)) || cambios));
  perform set_config('request.jwt.claims', antes, true);
  return concat_ws(' ', r #>> '{0,estado}', (select string_agg(z, '+') from jsonb_array_elements_text(r #> '{0,razones}') z));
end $$;
create function pg_temp.num(n text) returns text language sql as $$ select 'FALSO39' || lpad(n, 6, '0') $$;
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
create function pg_temp.marca(n text) returns timestamptz language sql security definer as $$ select cambiada_en from public.pagos where id = md5('sms39' || n)::uuid $$;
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
  select concat_ws(' ', estado, array_to_string(razones, '+')) from public.pagos where id = md5('sms39' || n)::uuid $$;
-- Un mes después: ya debe lo siguiente.
create function pg_temp.mes(quien text) returns void language sql security definer as $$
  update public.licencias set hasta = now() - interval '10 days' where usuario_id = pg_temp.id(quien) $$;
delete from privado.esperas_pago;
create function pg_temp.sin_repasos() returns void language sql security definer as $$ delete from privado.repasos_cobro; delete from privado.novedades $$;
create function pg_temp.hora() returns void language sql security definer as $$ select privado.avisar_esperas() $$;
create function pg_temp.textos(que text) returns text language sql security definer as $$
  select coalesce(string_agg(texto, ' | ' order by id), 'nada') from privado.novedades where usuario_id = pg_temp.id('ad') and app = 'control' and tipo = que $$;
create function pg_temp.telefonos(quien text) returns text language sql security definer as $$
  select array_to_string(telefonos, ' ') from privado.esperas_pago where usuario_id = pg_temp.id(quien) order by n desc limit 1 $$;
-- Control leyó ese teléfono desde hace «desde» horas hasta hace «hasta». Devuelve su fila de control_repasos().
create function pg_temp.lee(tel text, desde integer, hasta integer default 0, completo boolean default true) returns jsonb language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_apuntar_repaso(tel, desde * 3600, hasta * 3600, completo);
  perform set_config('request.jwt.claims', antes, true);
  return (select t from jsonb_array_elements(r -> 'telefonos') t where t ->> 'telefono' = tel);
end $$;
create function pg_temp.tel(cual text) returns jsonb language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_repasos();
  perform set_config('request.jwt.claims', antes, true);
  return case when cual = '*' then r else (select t from jsonb_array_elements(r -> 'telefonos') t where t ->> 'telefono' = cual) end;
end $$;
create function pg_temp.en_control(quien text) returns jsonb language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_lista_espera(0, null, pg_temp.id(quien)) #> '{filas,0}';
  perform set_config('request.jwt.claims', antes, true);
  return r;
end $$;
-- Cuántos hay en espera según el resumen. Sin las fechas, que se miran aparte.
create function pg_temp.en_resumen() returns jsonb language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_resumen() -> 'pagos';
  perform set_config('request.jwt.claims', antes, true);
  return (select jsonb_object_agg(e.key, e.value) from jsonb_each(r) e where e.key ~ '^espera' and e.key !~ '_desde$');
end $$;
-- Avisa con la primera tarjeta delante, y hace «hace» horas de eso.
create function pg_temp.avisa(quien text, hace integer, numero text default null) returns void language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  perform public.mi_pago(false, pg_temp.t('1'));
  perform public.avisar_pago(numero, pg_temp.t('1'), 'si');
  perform pg_temp.adelanta(quien, make_interval(hours => hace));
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. Permisos: solo un administrador; las tablas y las piezas de dentro, nadie.
do $$
declare quien text; orden text;
begin
  foreach orden in array array['public.control_repasos()', 'public.control_apuntar_repaso(''50000000'', 60, 0, true)'] loop
    foreach quien in array array['a1', 'c1'] loop
      perform pg_temp.soy(quien);
      perform pg_temp.falla('select ' || orden, '42501');
    end loop;
    set local role anon;
    perform pg_temp.falla('select ' || orden, '42501');
    set local role authenticated;
  end loop;
  perform pg_temp.soy('ad');
  foreach orden in array array['* from privado.repasos_cobro', 'privado.telefono_cobra(''50000000'')', '* from privado.esperan_a(''50000000'')',
    'privado.telefonos_de_aviso(auth.uid(), null)', 'privado.avisar_esperas()'] loop
    perform pg_temp.falla('select ' || orden, '42501');
  end loop;
end $$;

-- 2. Apuntar un repaso: la hora es del servidor, lo futuro no vale, lo que quedó a medias no cuenta y los huecos se ven.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.soy('ad');
  perform pg_temp.falla('select public.control_apuntar_repaso(''50000000'', 3600, -1, true)', '22023');
  perform pg_temp.falla('select public.control_apuntar_repaso(''50000000'', -5, -10, true)', '22023');
  perform pg_temp.falla('select public.control_apuntar_repaso(''50000000'', 60, 3600, true)', '22023');
  perform pg_temp.falla('select public.control_apuntar_repaso(''50000000'', null, 0, true)', '22023');
  perform pg_temp.falla('select public.control_apuntar_repaso(''50000000'', 2147483647, 2147483647, true)', '22023');
  perform pg_temp.falla('select public.control_apuntar_repaso(''50009999'', 3600, 0, true)', 'PT404', 'telefono');
  perform pg_temp.falla('select public.control_apuntar_repaso(null, 3600, 0, true)', 'PT404', 'telefono');
  r := pg_temp.tel('*');
  assert r ->> 'aviso_h' = '6' and r ->> 'sin_telefono' = '0' and jsonb_array_length(r -> 'telefonos') = 3, r::text;
  assert r #> '{telefonos,0}' = '{"telefono": "50000000", "tarjetas": ["3333"], "cobra": true, "esperando": 0}', r::text;

  r := pg_temp.lee('50000000', 48, 0, false);
  assert r ? 'a_medias_en' and not r ? 'leido_hasta', 'a medias no cuenta: ' || r;
  perform pg_temp.soy('ad');
  perform public.control_apuntar_repaso('50000000', 3600);
  assert not pg_temp.tel('50000000') ? 'leido_hasta', 'sin decir que acabó, tampoco';
  r := pg_temp.lee('50000000', 48, 24);
  assert (r ->> 'leido_hasta')::timestamptz = date_trunc('second', now() - interval '24 hours')
    and (r ->> 'leido_desde')::timestamptz = date_trunc('second', now() - interval '48 hours') and r ? 'a_medias_en', r::text;
  assert pg_temp.lee('50000000', 48, 24) = r, 'repetirlo no cambia nada';
  r := pg_temp.lee('50000000', 10, 0);
  assert (r ->> 'leido_desde')::timestamptz = date_trunc('second', now() - interval '10 hours') and not r ? 'a_medias_en', 'queda un hueco: ' || r;
  r := pg_temp.lee('50000000', 30, 5);
  assert (r ->> 'leido_desde')::timestamptz = date_trunc('second', now() - interval '48 hours')
    and (r ->> 'leido_hasta')::timestamptz = date_trunc('second', now()), 'se cerró, y uno que llega tarde no retrasa nada: ' || r;
  perform pg_temp.lee('+53 5 000 0001', 24 * 400);
  assert pg_temp.tel('50000001') ? 'leido_hasta' and not pg_temp.tel('50000002') ? 'leido_hasta', 'cada teléfono, lo suyo';
end $$;

-- 3. Las horas no se cumplen hasta que ese teléfono lee después. Mientras, no se dice que no aparece, y él trabaja.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.avisa('a1', 25);
  assert pg_temp.telefonos('a1') = '50000000', pg_temp.telefonos('a1');
  -- Leyó hace 2 h: antes de que se cumplieran.
  perform pg_temp.lee('50000000', 100, 2);
  -- Otro teléfono que lee no dice nada de este.
  perform pg_temp.lee('50000001', 100, 0);
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'esperando' and pg_temp.causa('a1') = 'trabaja' and pg_temp.textos('pago_en_espera') = 'nada', pg_temp.lista('a1');
  r := pg_temp.en_control('a1');
  assert r -> 'sin_leer' = '["50000000"]' and not r ? 'vencida' and (r ->> 'urgente')::boolean, r::text;
  assert pg_temp.en_resumen() = '{"espera_por_leer": 1}', 'pasó de su tiempo y aún se espera que lean: ' || pg_temp.en_resumen()::text;
  perform pg_temp.soy('a1');
  r := public.avisar_pago(null, pg_temp.t('1'), 'si');
  assert r ->> 'espera' = 'esperando' and not r ? 'antes', 'no se le enseña una hora que ya pasó: ' || r;
  assert (select v.espera from public.verificar_licencia('x') v) = '{"estado": "esperando"}';
  assert not public.mis_avisos_pago() #> '{filas,0}' ? 'antes';
  -- A medias, igual.
  perform pg_temp.lee('50000000', 100, 0, false);
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'esperando';
  -- Lee después: ahora sí.
  perform pg_temp.lee('50000000', 3, 0);
  perform pg_temp.hora();
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'a_mano' and pg_temp.causa('a1') = 'trabaja' and pg_temp.novedades('ad') = 1 and pg_temp.novedades('ae') = 1, pg_temp.lista('a1');
  assert pg_temp.textos('pago_en_espera') like 'No aparece el pago de Repaso a1 (500 CUP).%', pg_temp.textos('pago_en_espera');
  r := pg_temp.en_control('a1');
  assert (r ->> 'vencida')::boolean and not r ? 'sin_leer', r::text;
  perform pg_temp.soy('ad');
  assert public.control_resumen() -> 'pagos' ? 'espera_vencida' and not public.control_resumen() -> 'pagos' ? 'espera_sin_leer';
  assert pg_temp.en_resumen() = '{"espera_vencida": 1}', 'se leyó y no aparece: ' || pg_temp.en_resumen()::text;
  assert pg_temp.llega('1', '59390001') = 'por_confirmar' and pg_temp.lista('a1') = 'encontrado', 'y si después aparece, se une';
end $$;

-- 4. La app de control de hoy no dice qué leyó: a la misma hora de siempre pasa a una persona y se avisa, sin decir que no aparece.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.avisa('a1', 23);
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'esperando' and pg_temp.textos('pago_en_espera') = 'nada' and pg_temp.textos('sms_sin_leer') = 'nada';
  perform pg_temp.adelanta('a1', '2 hours');
  perform pg_temp.hora();
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'a_mano' and pg_temp.causa('a1') = 'trabaja' and pg_temp.novedades('ad') = 1, pg_temp.lista('a1');
  assert pg_temp.textos('pago_en_espera') = 'Se cumplieron las horas del pago de Repaso a1 (500 CUP) y no consta que se leyeran los SMS de quien cobra. '
    || 'Míralo en la lista de espera. Mientras, sigue trabajando.', pg_temp.textos('pago_en_espera');
  assert pg_temp.textos('sms_sin_leer') = 'nada', 'de quien nunca lo dijo no se sabe cuántas horas lleva';
  r := pg_temp.en_control('a1');
  assert r -> 'sin_leer' = '["50000000"]' and not r ? 'vencida', r::text;
  perform pg_temp.soy('ad');
  assert public.control_resumen() #>> '{pagos,espera_vencida}' = '1' and public.control_resumen() #>> '{pagos,espera_sin_leer}' = '1', public.control_resumen()::text;
  -- Otro que acaba de avisar, a tiempo: no suma en lo que hay que decidir, y el más viejo sigue siendo a1 (8J9).
  perform pg_temp.avisa('a2', 3);
  assert pg_temp.en_resumen() = '{"espera_vencida": 1, "espera_sin_leer": 1, "espera_a_tiempo": 1}', pg_temp.en_resumen()::text;
  perform pg_temp.soy('ad');
  r := public.control_resumen() -> 'pagos';
  assert (r ->> 'espera_desde')::timestamptz = date_trunc('second', now() - interval '25 hours') and r -> 'espera_vencida_desde' = r -> 'espera_desde', r::text;
  r := pg_temp.decide('a2', 'rechazar', 'Era una prueba');
  assert pg_temp.en_resumen() = '{"espera_vencida": 1, "espera_sin_leer": 1}', 'lo rechazado ya no espera: ' || pg_temp.en_resumen()::text;
  perform pg_temp.pon(format('delete from privado.esperas_pago where usuario_id = %L', pg_temp.id('a2')));
  -- Sigue sirviendo todo lo de antes: el SMS se une, se rechaza y se reabre.
  r := pg_temp.decide('a1', 'rechazar', 'No aparece');
  r := pg_temp.decide('a1', 'reabrir');
  assert r ->> 'estado' = 'esperando' and not r ? 'sin_leer' and pg_temp.antes('a1') = '24 hours', r::text;
  perform pg_temp.adelanta('a1', '25 hours');
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'a_mano' and pg_temp.novedades('ad') = 2, 'las horas nuevas se vigilan otra vez';
  -- Control se actualiza y lee desde antes: entonces sí consta que no está.
  perform pg_temp.lee('50000000', 24 * 60);
  perform pg_temp.hora();
  assert pg_temp.novedades('ad') = 3 and pg_temp.textos('pago_en_espera') like '% | No aparece el pago de Repaso a1%', pg_temp.textos('pago_en_espera');
  assert (pg_temp.en_control('a1') ->> 'vencida')::boolean;
  -- O aparece.
  perform pg_temp.avisa('a2', 25);
  perform pg_temp.sin_repasos();
  perform pg_temp.hora();
  assert pg_temp.lista('a2') = 'a_mano' and pg_temp.llega('2', '59390002') = 'por_confirmar' and pg_temp.lista('a2') = 'encontrado', pg_temp.lista('a2');
end $$;

-- 5. Leyó después, pero solo desde hace poco: faltan días, y se dice desde cuándo. Esperar no lo arregla.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.avisa('a1', 25);
  r := pg_temp.lee('50000000', 10, 0);
  assert (r ->> 'leer_desde')::timestamptz = date_trunc('second', now() - interval '25 hours') and r ->> 'esperando' = '1', r::text;
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'a_mano' and pg_temp.textos('pago_en_espera') like '%no consta que se leyeran%', pg_temp.textos('pago_en_espera');
  r := pg_temp.lee('50000000', 26, 0);
  assert not r ? 'leer_desde', r::text;
  perform pg_temp.hora();
  assert (pg_temp.en_control('a1') ->> 'vencida')::boolean and pg_temp.textos('pago_en_espera') like '%No aparece%';
end $$;

-- 6. A qué teléfono pudo llegar: el de su tarjeta; si no se sabe cuál, todos los posibles. Y lo que nadie va a leer no se queda dormido.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  -- Dice que pagó a la segunda.
  perform pg_temp.soy('a1');
  perform public.mi_pago(false, pg_temp.t('1'));
  perform public.avisar_pago(null, pg_temp.t('1'), 'si', null, null, null, '39000000-0000-0000-0000-0000000000f2');
  assert pg_temp.telefonos('a1') = '50000001', pg_temp.telefonos('a1');
  -- La app instalada: la que se le enseñó. Sin constar ninguna, todas las que valen, también la retirada en su gracia.
  perform pg_temp.soy('a2');
  perform public.mi_pago();
  perform public.avisar_pago();
  assert pg_temp.telefonos('a2') = '50000000', pg_temp.telefonos('a2');
  perform pg_temp.soy('a3');
  perform public.avisar_pago();
  assert pg_temp.telefonos('a3') = '50000000 50000001 50000002', pg_temp.telefonos('a3');
  -- Entonces tienen que haber leído todos.
  perform pg_temp.adelanta('a3', '25 hours');
  perform pg_temp.lee('50000000', 100);
  perform pg_temp.lee('50000001', 100);
  perform pg_temp.lee('50000002', 100, 2);
  perform pg_temp.hora();
  assert pg_temp.lista('a3') = 'esperando' and pg_temp.en_control('a3') -> 'sin_leer' = '["50000002"]', pg_temp.en_control('a3')::text;
  perform pg_temp.lee('50000002', 100);
  perform pg_temp.hora();
  assert pg_temp.lista('a3') = 'a_mano' and (pg_temp.en_control('a3') ->> 'vencida')::boolean;

  -- Cambia el teléfono de la tarjeta: su SMS fue al de antes. Como ya nadie lo lee, lo mira una persona, aunque lea el nuevo.
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.avisa('a1', 25);
  perform pg_temp.lee('50000000', 100, 5);
  perform pg_temp.pon('update privado.tarjetas_cobro set telefono = ''50000007'' where cifras = ''3333''');
  perform pg_temp.lee('50000007', 100);
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'a_mano' and pg_temp.en_control('a1') -> 'sin_leer' = '["50000000"]', pg_temp.en_control('a1')::text;
  r := pg_temp.tel('50000000');
  assert not (r ->> 'cobra')::boolean and r ->> 'esperando' = '1' and not r ? 'tarjetas', r::text;
  perform pg_temp.lee('50000000', 100);
  perform pg_temp.hora();
  assert pg_temp.tel('50000000') is null, 'si aun así lo lee, vale, y deja de salir';
  assert (pg_temp.en_control('a1') ->> 'vencida')::boolean;
  -- Cambió entre que la vio y avisó: pudo llegar a cualquiera de los dos.
  perform pg_temp.soy('a2');
  perform public.mi_pago(false, pg_temp.t('1'));
  perform pg_temp.pon('update privado.tarjetas_cobro set telefono = ''50000000'' where cifras = ''3333''');
  perform public.avisar_pago(null, pg_temp.t('1'), 'si');
  assert pg_temp.telefonos('a2') = '50000000 50000007', pg_temp.telefonos('a2');

  -- Retirada y pasada su gracia: igual, a una persona.
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.avisa('a1', 25);
  perform pg_temp.lee('50000000', 100, 5);
  perform pg_temp.pon('update privado.tarjetas_cobro set retirada_en = now() - interval ''2 days'', gracia_dias = 7 where cifras = ''3333''');
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'esperando', 'en su gracia se sigue leyendo';
  perform pg_temp.pon('update privado.tarjetas_cobro set retirada_en = now() - interval ''20 days'' where cifras = ''3333''');
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'a_mano' and pg_temp.novedades('ad') = 1, pg_temp.lista('a1');
  perform pg_temp.pon('update privado.tarjetas_cobro set retirada_en = null, gracia_dias = null where cifras = ''3333''');

  -- Sin ningún teléfono: también.
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.avisa('a1', 25);
  perform pg_temp.pon('update privado.esperas_pago set telefonos = ''{}''');
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'a_mano' and pg_temp.novedades('ad') = 1 and pg_temp.en_control('a1') -> 'sin_leer' = '[]', pg_temp.en_control('a1')::text;
  assert pg_temp.tel('*') ->> 'sin_telefono' = '1';
end $$;

-- 7. Dejó de leer: se avisa a las horas del ajuste, a las 48 y cada semana. A la semana de cumplirse, el pago pasa a una persona.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.lee('50000000', 200, 7);
  perform pg_temp.hora();
  assert pg_temp.textos('sms_sin_leer') = 'nada', 'sin nadie esperando no se molesta';
  perform pg_temp.avisa('a1', 1);
  perform pg_temp.hora();
  perform pg_temp.hora();
  assert pg_temp.textos('sms_sin_leer') = 'El teléfono •••• 0000 lleva 7 h sin leer los SMS de los pagos y hay 1 pago esperando. Abre en él la app de control.',
    pg_temp.textos('sms_sin_leer');
  assert (pg_temp.tel('50000000') ->> 'avisar')::boolean and pg_temp.textos('pago_en_espera') = 'nada', pg_temp.tel('50000000')::text;
  -- Lee: se acabó, y la próxima vez se cuenta desde cero.
  assert not pg_temp.lee('50000000', 200) ? 'avisar';
  perform pg_temp.pon('delete from privado.novedades');
  perform pg_temp.pon('update privado.repasos_cobro set leido = tstzmultirange(tstzrange(now() - interval ''200 hours'', now() - interval ''5 hours''))');
  perform pg_temp.hora();
  assert pg_temp.textos('sms_sin_leer') = 'nada', 'con 5 h, aún no';
  perform pg_temp.ajusta('{"repaso_aviso_h": 4}');
  perform pg_temp.hora();
  assert pg_temp.textos('sms_sin_leer') like '%lleva 5 h%', pg_temp.textos('sms_sin_leer');
  perform pg_temp.falla($q$select pg_temp.ajusta('{"repaso_aviso_h": 0}')$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.ajusta('{"repaso_aviso_h": 73}')$q$, '22023');
  -- Pasan los días.
  perform pg_temp.pon('delete from privado.novedades');
  perform pg_temp.pon('update privado.repasos_cobro set avisado_en = now() - interval ''30 hours'', leido = tstzmultirange(tstzrange(now() - interval ''200 hours'', now() - interval ''40 hours''))');
  perform pg_temp.hora();
  assert pg_temp.textos('sms_sin_leer') = 'nada';
  perform pg_temp.pon('update privado.repasos_cobro set avisado_en = now() - interval ''45 hours'', leido = tstzmultirange(tstzrange(now() - interval ''200 hours'', now() - interval ''49 hours''))');
  perform pg_temp.hora();
  perform pg_temp.hora();
  assert pg_temp.textos('sms_sin_leer') like '%lleva 49 h%' and pg_temp.textos('sms_sin_leer') not like '%|%', pg_temp.textos('sms_sin_leer');
  perform pg_temp.pon('delete from privado.novedades');
  perform pg_temp.pon('update privado.repasos_cobro set avisado_en = now() - interval ''6 days''');
  perform pg_temp.hora();
  assert pg_temp.textos('sms_sin_leer') = 'nada';
  perform pg_temp.pon('update privado.repasos_cobro set avisado_en = now() - interval ''7 days''');
  perform pg_temp.hora();
  assert pg_temp.textos('sms_sin_leer') <> 'nada', 'cada semana';

  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.avisa('a1', 24 * 7);
  perform pg_temp.lee('50000000', 400, 175);
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'esperando' and pg_temp.textos('sms_sin_leer') <> 'nada' and pg_temp.textos('pago_en_espera') = 'nada', pg_temp.lista('a1');
  perform pg_temp.adelanta('a1', '25 hours');
  perform pg_temp.hora();
  assert pg_temp.lista('a1') = 'a_mano' and pg_temp.textos('pago_en_espera') like '%no consta%' and pg_temp.causa('a1') = 'trabaja', pg_temp.lista('a1');
end $$;

-- 8. El margen de la fecha cuenta desde que avisó: leído días después, se une igual. Lo demasiado viejo sigue yendo a una persona.
do $$
declare hoy date := (now() at time zone 'America/Havana')::date;
begin
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.avisa('a1', 24 * 15, pg_temp.num('1'));
  perform pg_temp.avisa('a2', 24 * 15);
  perform pg_temp.avisa('a3', 24 * 15);
  assert pg_temp.llega('1', null, jsonb_build_object('fecha', hoy - 15)) = 'por_confirmar' and pg_temp.lista('a1') = 'encontrado 1', pg_temp.pago('1');
  assert pg_temp.llega('2', '59390002', jsonb_build_object('fecha', hoy - 16)) = 'por_confirmar' and pg_temp.lista('a2') = 'encontrado', pg_temp.pago('2');
  assert pg_temp.llega('3', '59390003', jsonb_build_object('fecha', hoy - 26)) = 'por_revisar fecha', pg_temp.pago('3');
  -- Más nuevo que el aviso y viejo para hoy, tampoco es de ese aviso.
  assert pg_temp.llega('4', '59390003', jsonb_build_object('fecha', hoy - 12)) like 'por_revisar%fecha%', pg_temp.pago('4');
  -- Sin aviso, como siempre.
  perform pg_temp.limpio();
  assert pg_temp.llega('5', '59390001', jsonb_build_object('fecha', hoy - 15)) = 'por_revisar fecha', pg_temp.pago('5');
  assert pg_temp.llega('6', '59390002', jsonb_build_object('fecha', hoy - 9)) = 'por_confirmar', pg_temp.pago('6');
  -- El aviso de otro no le vale.
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', 24 * 15);
  assert pg_temp.llega('7', '59390002', jsonb_build_object('fecha', hoy - 15)) = 'por_revisar varios_conductores+fecha', pg_temp.pago('7');
end $$;

-- 9. Nada de esto toca licencias ni enciende el cobro.
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.pon('update public.ajustes set cobro_desde = null where unica');
  perform pg_temp.lee('50000000', 100);
  perform pg_temp.hora();
  perform pg_temp.soy('ad');
  assert public.control_resumen() -> 'cobro_desde' is null or public.control_resumen() ->> 'cobro_desde' is null;
  assert pg_temp.dias('a1') = -10 and pg_temp.causa('a1') = 'trabaja', 'sin fecha de cobro, nadie para';
end $$;

-- 9b. Se rechazó su aviso y avisa otra vez de lo mismo con las horas ya cumplidas: la lista de control se abre y las tareas siguen para todos.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.avisa('a1', 100);
  perform pg_temp.lee('50000000', 200, 0);
  perform pg_temp.decide('a1', 'rechazar', 'No aparece');
  perform pg_temp.soy('a1');
  perform public.mi_pago(false, pg_temp.t('2'));
  perform public.avisar_pago(pg_temp.num('7'), pg_temp.t('2'), 'si');
  assert pg_temp.antes('a1') < interval '0', 'las horas son de la deuda: no se renuevan';
  r := pg_temp.en_control('a1');
  assert r is not null and not r ? 'sin_leer', r::text;
  perform pg_temp.hora();
  assert pg_temp.causa('a1') = 'pago_en_revision', 'tras un rechazo, avisar no basta: ' || pg_temp.causa('a1');
  assert pg_temp.llega('7', '59390001') = 'por_confirmar' and pg_temp.lista('a1') like '%encontrado 7%', 'si después aparece, se une: ' || pg_temp.lista('a1');
end $$;

-- 10. La limpieza: el repaso de un teléfono que ya no cobra, y los teléfonos de lo ya decidido.
reset role;
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.sin_repasos();
  perform pg_temp.avisa('a1', 1);
  perform pg_temp.decide('a1', 'rechazar', 'No aparece');
  insert into privado.repasos_cobro (telefono) values ('50000000'), ('50000099');
  update privado.esperas_pago set avisado_en = now() - interval '91 days';
  perform public.olvidar_pagos();
  assert (select string_agg(telefono, ' ') from privado.repasos_cobro) = '50000000' and pg_temp.telefonos('a1') = '', pg_temp.telefonos('a1');
end $$;

rollback;
\echo '✔ 39_repaso_cobro'
