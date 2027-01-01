-- Las reglas del pago (docs/18-pago-directo.md, L19): a otra tarjeta, en dos partes y de más. Teléfonos, tarjetas y números inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000740' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0740-' || quien || '@prueba.test')
    || case when quien ~ '^ad|^ae' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;
create function pg_temp.falla(orden text, codigo text, detalle text default null) returns void language plpgsql as $$
declare hubo text; dijo text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, dijo = pg_exception_detail;
  end;
  assert hubo is not distinct from codigo and (detalle is null or dijo = detalle), format('esperaba %s %s y hubo %s %s en: %s', codigo, detalle, hubo, dijo, orden);
end $$;
-- a1 y a2 conductores en pausa sin pagar · c1 cliente · ad administrador
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0740-' || s || '@prueba.test', case when s = 'ad' then '{"rol": "admin"}' else '{}' end::jsonb from unnest(array['a1', 'a2', 'c1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Regla ' || s, case when s ~ '^a\d' then 'conductor' else 'cliente' end::public.rol_usuario, 'Reglalandia',
       case when s ~ '\d' then '+53 5 974 000' || right(s, 1) end, s ~ '\d' from unnest(array['a1', 'a2', 'c1', 'ad']) s;
insert into public.licencias (usuario_id, desde, hasta) select pg_temp.id(s), now() - interval '200 days', now() from unnest(array['a1', 'a2']) s;
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('74000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
\ir _tarjeta.sql

-- Todo lo que se confirma solo está encendido, y las reglas, como vienen.
create function pg_temp.limpio(reglas jsonb default '{}') returns void language plpgsql as $$
declare todos uuid[] := array[pg_temp.id('a1'), pg_temp.id('a2')];
begin
  delete from privado.esperas_pago where usuario_id = any (todos);
  delete from public.pagos where usuario_id = any (todos) or numero like 'FALSO74%';
  delete from public.avisos_pago where usuario_id = any (todos);
  delete from public.pagos_esperados where usuario_id = any (todos);
  delete from privado.plazos where usuario_id = any (todos);
  delete from privado.novedades where usuario_id = pg_temp.id('ad');
  update public.funciones set valores = '{"pago_a_mano": "solo"}' || reglas where clave = 'pago';
  update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30,
    dias_aviso_previo = 15, dias_aviso = '{7,3,1}', pago_automatico = true, pago_automatico_max = null, version_minima = null, comprobar_numero_sms = false;
  update public.tarifas set importe = 500, cada_dias = 30 where id = '74000000-0000-0000-0000-000000000001';
  update public.licencias set conductor_desde = now() - interval '50 days', hasta = now() - interval '10 days', tipo = 'prueba', sin_prueba = false,
    guardado = '0', guardado_en = null where usuario_id = any (todos);
  update privado.telefonos_desde set desde = now() - interval '60 days' where usuario_id = any (todos);
  perform pg_temp.soy('ad');
end $$;
create function pg_temp.pago(n text) returns uuid language sql as $$ select md5('regla' || n)::uuid $$;
create function pg_temp.num(n text) returns text language sql as $$ select 'FALSO74' || lpad(n, 6, '0') $$;
-- Llega a control el SMS de quien cobra, con el teléfono de ese conductor: estado y qué no cuadra.
create function pg_temp.llega(n text, quien text, importe numeric default 500, cambios jsonb default '{}') returns text language plpgsql as $$
declare r text;
begin
  perform pg_temp.soy('ad');
  select concat_ws(' ', x ->> 'estado', (select string_agg(z, '+') from jsonb_array_elements_text(x -> 'razones') z)) into r
  from jsonb_array_elements(public.control_recibir_sms(jsonb_build_array(jsonb_build_object('id', pg_temp.pago(n), 'numero', pg_temp.num(n), 'importe', importe,
    'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333', 'telefono', '5974000' || right(quien, 1)) || cambios))) x;
  return r;
end $$;
-- Ese conductor abre el pago y manda lo que leyó en su SMS.
create function pg_temp.avisa(quien text, n text, tarjeta text default null, cuanto numeric default 500) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy(quien);
  perform public.mi_pago(false, pg_temp.pago(quien || n));
  r := public.avisar_pago(p_numero => pg_temp.num(n), p_id => pg_temp.pago(quien || n), p_respuesta => 'si', p_origen => 'sms', p_importe => cuanto, p_tarjeta_fin => tarjeta);
  perform pg_temp.soy('ad');
  return r;
end $$;
create function pg_temp.ve(quien text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy(quien);
  r := public.mi_pago(false, pg_temp.pago('mira' || quien));
  perform pg_temp.soy('ad');
  return r;
end $$;
create function pg_temp.licencia(quien text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy(quien);
  select to_jsonb(v) into r from public.verificar_licencia('inventada') v;
  perform pg_temp.soy('ad');
  return r;
end $$;
create function pg_temp.causa(quien text) returns text language sql as $$ select coalesce(causa, 'trabaja') from public.situacion_licencia(pg_temp.id(quien)) $$;
create function pg_temp.lista(quien text) returns jsonb language sql as $$ select public.control_lista_espera(0, null, pg_temp.id(quien)) #> '{filas,0}' $$;
create function pg_temp.decide(quien text, decision text, motivo text default null) returns jsonb language sql as $$
  select public.control_decidir_aviso((f ->> 'id')::bigint, (select x.cambiada_en from privado.esperas_pago x where x.n = (f ->> 'id')::bigint), decision, motivo)
  from pg_temp.lista(quien) f;
$$;
create function pg_temp.marca(n text) returns timestamptz language sql as $$ select cambiada_en from public.pagos where id = pg_temp.pago(n) $$;
create function pg_temp.confirma(n text, quien text, dias integer default null) returns jsonb language sql as $$
  select public.control_confirmar_pago(pg_temp.pago(n), pg_temp.id(quien), pg_temp.marca(n), dias) $$;
create function pg_temp.deshace(n text) returns jsonb language sql as $$ select public.control_deshacer_pago(pg_temp.pago(n), pg_temp.marca(n), 'No era') $$;
create function pg_temp.cuota(n text) returns jsonb language sql as $$ select public.pago_para_control(g) -> 'cuota' from public.pagos g where g.id = pg_temp.pago(n) $$;
create function pg_temp.queda(quien text) returns interval language sql as $$
  select z.vence - now() from public.licencias l, public.ajustes a, public.plazo_licencia(l, a) z where l.usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.novedades() returns text language sql as $$
  select coalesce(string_agg(texto, ' | ' order by id), '') from privado.novedades where usuario_id = pg_temp.id('ad') and app = 'control' $$;
create function pg_temp.plazo(quien text, hasta interval) returns void language sql as $$
  update public.licencias set hasta = now() + plazo.hasta where usuario_id = pg_temp.id(quien) $$;

-- 0. Los tres ajustes: como los demás de «pago», con su valor de inicio, su validación y su historial.
do $$
declare r jsonb; c record;
begin
  perform pg_temp.limpio();
  assert privado.valores_funcion('pago') @> '{"otra_tarjeta": "pausa", "dos_partes": "al_completar", "lo_que_sobra": "proponer"}';
  for c in select * from (values ('otra_tarjeta', 'sigue'), ('dos_partes', 'decide_admin'), ('lo_que_sobra', 'nada')) v(clave, otro) loop
    r := public.control_cambiar_funcion('pago', (select cambiada_en from public.funciones where clave = 'pago'), jsonb_build_object(c.clave, c.otro));
    assert privado.valores_funcion('pago') ->> c.clave = c.otro and r #>> '{cambios,0,clave}' = c.clave, r -> 'cambios' ->> 0;
    perform pg_temp.falla(format($q$select public.control_cambiar_funcion('pago', (select cambiada_en from public.funciones where clave = 'pago'), '{"%s": "otra_cosa"}')$q$, c.clave),
      '22023', c.clave);
  end loop;
end $$;

-- 1. A otra tarjeta, sin días: en pausa, y sabe por qué. Control lo recibe destacado.
do $$
declare r jsonb; viaje uuid;
begin
  perform pg_temp.limpio();
  insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, recogida_en, conductor_id)
  values (gen_random_uuid(), pg_temp.id('c1'), 'SRID=4326;POINT(-79.95 22.4)', 'Reglalandia', 'asignada', now(), pg_temp.id('a1')) returning id into viaje;
  perform pg_temp.avisa('a2', '19');
  r := pg_temp.avisa('a1', '10', '9999');
  assert r ->> 'espera' = 'a_mano' and r ->> 'pausa' = 'ya', r::text;
  assert pg_temp.causa('a1') = 'pago_en_revision' and not public.licencia_activa(pg_temp.id('a1')) and pg_temp.causa('a2') = 'trabaja';
  r := pg_temp.licencia('a1');
  assert r ->> 'estado' = 'caducada' and r ->> 'motivo' like 'Ese pago fue a la tarjeta acabada en 9999%' and r -> 'espera' = '{"estado": "a_mano", "pausa": "ya", "pausa_por": "tarjeta", "tarjeta": "9999"}', r::text;
  r := pg_temp.ve('a1') #> '{avisos,0}';
  assert r ->> 'pausa' = 'ya' and r #>> '{no_cuadra,tarjeta}' = '9999', r::text;
  r := pg_temp.lista('a1');
  assert r ->> 'otra_tarjeta' = '9999' and r ->> 'pausa' = 'ya' and (r ->> 'urgente')::boolean and not r ? 'deja_seguir', r::text;
  assert public.control_lista_espera() #>> '{filas,0,conductor,id}' = pg_temp.id('a1')::text, 'el primero, aunque avisó después';
  assert (public.resumen_pagos() ->> 'espera_otra_tarjeta')::int = 1 and (public.resumen_pagos() ->> 'espera_vencida')::int >= 1, public.resumen_pagos()::text;
  assert pg_temp.novedades() like '%Regla a1%9999%', pg_temp.novedades();
  -- Repetirlo no avisa otra vez, y al cumplirse las horas no se dice que sigue trabajando.
  perform pg_temp.avisa('a1', '10', '9999');
  assert pg_temp.novedades() not like '%|%', pg_temp.novedades();
  update privado.esperas_pago set desde = now() - interval '3 days', antes = now() - interval '1 day' where usuario_id = pg_temp.id('a1');
  perform privado.avisar_esperas();
  assert pg_temp.novedades() not like '%Regla a1%trabajando%' and pg_temp.causa('a1') = 'pago_en_revision', pg_temp.novedades();
  -- Ni cambiar las horas lo suelta.
  update public.funciones set valores = valores || '{"horas_verificacion": 168}' where clave = 'pago';
  assert pg_temp.causa('a1') = 'pago_en_revision';
  -- El viaje en marcha se termina.
  perform pg_temp.soy('a1');
  perform public.terminar_viaje(viaje);
  assert (select estado from public.solicitudes where id = viaje) = 'completada';
  perform pg_temp.soy('ad');
end $$;

-- 2. Cómo se levanta: el administrador dice que siga, llega el pago bueno, se confirma a mano, la tarjeta pasa a ser nuestra o se cambia el ajuste.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '20', '9999');
  r := pg_temp.decide('a1', 'seguir');
  assert r ->> 'estado' = 'a_mano' and (r ->> 'deja_seguir')::boolean and not r ? 'pausa' and r #>> '{cambios,0,hecho}' = 'sigue' and pg_temp.causa('a1') = 'trabaja', r::text;
  assert pg_temp.decide('a1', 'seguir') = r, 'repetido';
  assert pg_temp.queda('a1') = '-10 days' and not exists (select 1 from public.pagos where usuario_id = pg_temp.id('a1'));
  -- Se puede rechazar después; y reabrir también es dejar que siga.
  perform pg_temp.decide('a1', 'rechazar', 'No llegó');
  assert pg_temp.causa('a1') = 'sin_pagar';
  perform public.control_decidir_aviso(x.n, x.cambiada_en, 'reabrir') from privado.esperas_pago x where x.usuario_id = pg_temp.id('a1');
  update privado.esperas_pago set estado = 'a_mano' where usuario_id = pg_temp.id('a1');
  assert pg_temp.causa('a1') = 'trabaja';
  -- Otro pago a otra tarjeta es otro caso.
  perform pg_temp.soy('a1');
  perform public.avisar_pago(pg_temp.num('21'), pg_temp.pago('a120'), 'si', 'sms', p_tarjeta_fin => '8888');
  assert pg_temp.causa('a1') = 'pago_en_revision';
  perform pg_temp.soy('ad');
  -- «Seguir» solo es para esto.
  perform pg_temp.avisa('a2', '29');
  perform pg_temp.falla($q$select pg_temp.decide('a2', 'seguir')$q$, 'PT409', 'estado');
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select public.control_decidir_aviso(1, now(), 'seguir')$q$, '42501');

  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '22', '9999');
  assert pg_temp.llega('23', 'a1') = 'confirmado' and pg_temp.causa('a1') = 'trabaja' and pg_temp.queda('a1') = '30 days';
  assert not pg_temp.lista('a1') ? 'pausa' and not coalesce(public.resumen_pagos() ? 'espera_otra_tarjeta', false);

  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '24', '9999');
  perform public.control_registrar_pago(pg_temp.pago('25'), pg_temp.id('a1'), 'manual', 500, 'Lo arreglamos');
  assert pg_temp.causa('a1') = 'trabaja' and pg_temp.queda('a1') = '30 days';

  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '26', '9999');
  insert into privado.tarjetas_cobro (id, numero, cifras, telefono) values (pg_temp.pago('t'), '0000111122229999', '9999', '50000001');
  assert pg_temp.causa('a1') = 'trabaja' and not pg_temp.lista('a1') ?| array['otra_tarjeta', 'pausa'], 'se mira con las de ahora';
  delete from privado.tarjetas_cobro where id = pg_temp.pago('t');
  assert pg_temp.causa('a1') = 'pago_en_revision';
  update public.funciones set valores = valores || '{"otra_tarjeta": "sigue"}' where clave = 'pago';
  assert pg_temp.causa('a1') = 'trabaja' and pg_temp.lista('a1') ->> 'otra_tarjeta' = '9999' and not pg_temp.licencia('a1') -> 'espera' ? 'pausa';
end $$;

-- 2b. Lo que dice él no levanta la pausa: ni corregir el número, ni otro aviso, ni juntar los dos, ni un pago que no llega. El pago bueno, sí.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '90', '9999');
  perform pg_temp.soy('a1');
  r := public.avisar_pago(pg_temp.num('91'), pg_temp.pago('a190'), 'si', 'escrito');
  assert r ->> 'espera' = 'a_mano' and r ->> 'pausa' = 'ya', r::text;
  perform pg_temp.soy('ad');
  r := pg_temp.lista('a1');
  assert r ->> 'numero' = pg_temp.num('91') and r ->> 'otra_tarjeta' = '9999' and r ->> 'pausa' = 'ya' and pg_temp.causa('a1') = 'pago_en_revision', r::text;
  assert pg_temp.novedades() not like '%|%', 'de la misma tarjeta se avisa una vez: ' || pg_temp.novedades();
  -- Sin decir de cuál habla, como la app de antes.
  perform pg_temp.soy('a1');
  perform public.avisar_pago(pg_temp.num('92'));
  perform pg_temp.soy('ad');
  assert pg_temp.causa('a1') = 'pago_en_revision' and pg_temp.lista('a1') ->> 'numero' = pg_temp.num('92');
  -- Otro aviso, con otro número; y después ese mismo número en el primero.
  perform pg_temp.avisa('a1', '93');
  assert pg_temp.causa('a1') = 'pago_en_revision' and pg_temp.licencia('a1') -> 'espera' = '{"estado": "a_mano", "pausa": "ya", "pausa_por": "tarjeta", "tarjeta": "9999"}', pg_temp.licencia('a1')::text;
  perform pg_temp.soy('a1');
  perform public.avisar_pago(pg_temp.num('93'), pg_temp.pago('a190'), 'si', 'escrito');
  perform pg_temp.soy('ad');
  assert pg_temp.causa('a1') = 'pago_en_revision' and pg_temp.lista('a1') ->> 'otra_tarjeta' = '9999', pg_temp.lista('a1')::text;
  -- Llega algo, pero no lo que debe; después, lo que debe: trabaja, y al confirmarlo se cierra.
  perform pg_temp.llega('94', 'a1', 1);
  assert pg_temp.causa('a1') = 'pago_en_revision', 'un peso no es el pago';
  assert pg_temp.llega('95', 'a1') = 'por_revisar doble' and pg_temp.causa('a1') = 'trabaja';
  perform pg_temp.confirma('95', 'a1');
  assert pg_temp.queda('a1') = '30 days' and not coalesce(public.resumen_pagos() ? 'espera_otra_tarjeta', false);

  -- El número corregido es el que casa con el pago bueno, aunque no traiga teléfono.
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '96', '9999');
  perform pg_temp.soy('a1');
  perform public.avisar_pago(pg_temp.num('97'), pg_temp.pago('a196'), 'si', 'escrito');
  assert pg_temp.llega('97', 'a1', cambios => '{"telefono": null}') = 'confirmado' and pg_temp.queda('a1') = '30 days';

  -- Con días, lo mismo: no se le quitan, y al acabarse estará en pausa.
  perform pg_temp.limpio();
  perform pg_temp.plazo('a1', '3 days');
  perform pg_temp.avisa('a1', '98', '9999');
  perform pg_temp.soy('a1');
  assert public.avisar_pago(pg_temp.num('99'), pg_temp.pago('a198'), 'si', 'escrito') ->> 'pausa' = 'al_vencer' and pg_temp.causa('a1') = 'trabaja';

  -- Con «sigue», como antes de la regla: el número nuevo vale y se vuelve a buscar.
  perform pg_temp.limpio('{"otra_tarjeta": "sigue"}');
  perform pg_temp.avisa('a1', '87', '9999');
  perform pg_temp.soy('a1');
  r := public.avisar_pago(pg_temp.num('88'), pg_temp.pago('a187'), 'si', 'escrito');
  assert r ->> 'espera' = 'esperando' and not r ? 'pausa', r::text;
  perform pg_temp.soy('ad');
  assert not pg_temp.lista('a1') ?| array['dice_tarjeta', 'otra_tarjeta'] and pg_temp.causa('a1') = 'trabaja';
end $$;

-- 2c. Gratis, de prueba o con días regalados: nada que parar.
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '89', '9999');
  assert pg_temp.causa('a1') = 'pago_en_revision';
  perform pg_temp.plazo('a1', '5 days');
  assert pg_temp.causa('a1') = 'trabaja' and pg_temp.lista('a1') ->> 'pausa' = 'al_vencer', 'le regalan días';
  update public.ajustes set cobro_desde = now() + interval '90 days';
  assert pg_temp.causa('a1') = 'trabaja' and not pg_temp.licencia('a1') -> 'espera' ? 'pausa', 'gratis para todos';
end $$;

-- 3. Quien tiene días los conserva, también los de margen. Ante la duda, no se para a nadie.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.plazo('a1', '3 days');
  r := pg_temp.avisa('a1', '30', '9999');
  assert r ->> 'pausa' = 'al_vencer' and pg_temp.causa('a1') = 'trabaja' and pg_temp.licencia('a1') ->> 'motivo' is null, r::text;
  assert pg_temp.licencia('a1') #>> '{espera,pausa}' = 'al_vencer' and pg_temp.lista('a1') ->> 'pausa' = 'al_vencer';
  perform pg_temp.plazo('a1', '-2 days');
  assert pg_temp.causa('a1') = 'trabaja';
  perform pg_temp.plazo('a1', '-6 days');
  assert pg_temp.causa('a1') = 'pago_en_revision';
  -- Una retirada hace menos de siete días es nuestra, y unas cifras a medias no dicen nada.
  perform pg_temp.limpio();
  insert into privado.tarjetas_cobro (id, cifras, retirada_en, gracia_dias) values (pg_temp.pago('v'), '7777', now() - interval '3 days', 7);
  assert not pg_temp.avisa('a1', '31', '7777') ? 'pausa' and pg_temp.causa('a1') = 'trabaja';
  assert not pg_temp.avisa('a2', '32', '77') ? 'pausa' and pg_temp.causa('a2') = 'trabaja';
  delete from privado.tarjetas_cobro where id = pg_temp.pago('v');
end $$;

-- 4. En dos partes: 300 no dan días y sabe cuánto falta; con los 200, los 30 de una vez.
do $$
declare r jsonb; antes timestamptz;
begin
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '40', cuanto => 300);
  assert pg_temp.llega('40', 'a1', 300) = 'por_revisar importe' and pg_temp.causa('a1') = 'trabaja';
  assert pg_temp.cuota('40') = '{"importe": 500, "moneda": "CUP", "falta": 200, "al_confirmar": "parte"}', pg_temp.cuota('40')::text;
  r := pg_temp.confirma('40', 'a1');
  assert r ->> 'estado' = 'confirmado' and (r ->> 'parte')::boolean and not r ?| array['dias', 'hasta'] and r -> 'cuota' = '{"importe": 500, "moneda": "CUP", "falta": 200}', r::text;
  assert r #>> '{cambios,0,detalle}' = 'Es una parte: faltan 200 CUP', r::text;
  -- Ya no se busca nada suyo: en pausa hasta que diga que pagó el resto.
  assert pg_temp.queda('a1') = '-10 days' and pg_temp.causa('a1') = 'sin_pagar';
  assert pg_temp.licencia('a1') ->> 'motivo' = 'Ya tenemos 300 de 500 CUP: te faltan 200 para activar tu plan', pg_temp.licencia('a1')::text;
  r := pg_temp.ve('a1');
  assert r -> 'partes' = '{"total": 500, "pagado": 300, "falta": 200, "moneda": "CUP"}' and r #>> '{plan,importe}' = '200' and r ? 'cobro' and (r ->> 'debe')::boolean, r::text;
  assert r #> '{historial,0,parte}' = 'true' and not r #> '{historial,0}' ? 'hasta', r::text;
  perform pg_temp.soy('a1');
  assert public.avisar_pago(pg_temp.num('40'), pg_temp.pago('a140'), 'si') @> '{"estado": "confirmado", "falta": 200}';
  -- El mismo mensaje, o su captura, no cuenta otra vez.
  perform pg_temp.llega('40', 'a1', 300);
  perform pg_temp.falla($q$select public.control_registrar_pago(gen_random_uuid(), pg_temp.id('a1'), 'manual', 300, 'Captura', null, pg_temp.num('40'))$q$, 'PT409', 'numero_usado');
  perform pg_temp.falla($q$select public.control_registrar_pago(gen_random_uuid(), pg_temp.id('a1'), 'manual', 200, 'Captura')$q$, 'PT409', 'doble');
  assert privado.partes_pagadas((select esperado_id from public.pagos where id = pg_temp.pago('40'))) = 300;
  -- Dice que pagó el resto, sin número: trabaja otra vez y su aviso es de 200.
  perform pg_temp.soy('a1');
  perform public.mi_pago(false, pg_temp.pago('a141'));
  perform public.avisar_pago(null, pg_temp.pago('a141'), 'si');
  perform pg_temp.soy('ad');
  assert pg_temp.causa('a1') = 'trabaja' and pg_temp.lista('a1') ->> 'dice_importe' = '200', pg_temp.lista('a1')::text;
  -- Llega justo lo que falta: no se confirma solo, y sin decir días da los de la cuota.
  assert pg_temp.llega('41', 'a1', 200) like 'por_revisar %' and pg_temp.queda('a1') = '-10 days';
  assert pg_temp.cuota('41') = '{"importe": 500, "moneda": "CUP", "ya": 300, "dias": 30, "al_confirmar": "dias"}', pg_temp.cuota('41')::text;
  r := pg_temp.confirma('41', 'a1');
  assert (r ->> 'dias')::int = 30 and pg_temp.queda('a1') = '30 days' and not r ? 'parte', r::text;
  assert not pg_temp.ve('a1') ? 'partes' and pg_temp.cuota('40') = '{"importe": 500, "moneda": "CUP"}', 'ya no falta nada';

  -- Lo de un mes no cuenta para el siguiente.
  perform pg_temp.plazo('a1', '2 days');
  assert not pg_temp.ve('a1') ? 'partes' and pg_temp.ve('a1') #>> '{plan,importe}' = '500';
  perform pg_temp.llega('42', 'a1', 200);
  assert pg_temp.cuota('42') ->> 'falta' = '300' and not pg_temp.cuota('42') ? 'ya', pg_temp.cuota('42')::text;
end $$;

-- 5. Dos administradores: lo que uno miraba cambió cuando el otro contó una parte.
do $$
declare antes timestamptz;
begin
  perform pg_temp.limpio();
  perform pg_temp.llega('50', 'a1', 300);
  perform pg_temp.llega('51', 'a1', 200);
  antes := pg_temp.marca('51');
  perform pg_temp.confirma('50', 'a1');
  perform pg_temp.falla(format('select public.control_confirmar_pago(%L, %L, %L)', pg_temp.pago('51'), pg_temp.id('a1'), antes), 'PT409', 'cambio');
  assert pg_temp.queda('a1') = '-10 days';
  perform pg_temp.confirma('51', 'a1');
  assert pg_temp.queda('a1') = '30 days';

  -- Deshacer: la parte no se puede mientras otra dio los días; deshecho ese, vuelve a faltar.
  perform pg_temp.falla($q$select pg_temp.deshace('50')$q$, 'PT409', 'cuota_completa');
  perform pg_temp.deshace('51');
  assert pg_temp.queda('a1') = '-10 days' and pg_temp.ve('a1') #>> '{partes,falta}' = '200', pg_temp.ve('a1')::text;
  perform pg_temp.deshace('50');
  assert not pg_temp.ve('a1') ? 'partes' and pg_temp.ve('a1') #>> '{plan,importe}' = '500';
  assert (select count(*) from public.pagos where usuario_id = pg_temp.id('a1') and estado = 'por_revisar' and razones @> '{deshecho}' and not parte) = 2;
  -- Y se pueden volver a contar, en el otro orden.
  perform pg_temp.confirma('51', 'a1');
  assert pg_temp.ve('a1') #>> '{partes,falta}' = '300';
  perform pg_temp.confirma('50', 'a1');
  assert pg_temp.queda('a1') = '30 days' and (select count(*) from privado.plazos where usuario_id = pg_temp.id('a1')) = 1;

  -- Se deshace cuando ya debe la siguiente: las partes pasan a ella, con su precio.
  perform pg_temp.plazo('a1', '2 days');
  update public.tarifas set importe = 800 where id = '74000000-0000-0000-0000-000000000001';
  assert pg_temp.ve('a1') #>> '{plan,importe}' = '800';
  perform pg_temp.deshace('50');
  assert pg_temp.ve('a1') -> 'partes' = '{"total": 500, "pagado": 200, "falta": 300, "moneda": "CUP"}', pg_temp.ve('a1')::text;
end $$;

-- 5b. En tres partes. Lo que no llega no dice «hasta»: aún no hay días. Y dos cuotas a medias no se mezclan al deshacer.
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.llega('52', 'a1', 1);
  assert pg_temp.cuota('52') @> '{"falta": 499, "al_confirmar": "parte"}'
    and not (select public.pago_para_control(g) ? 'hasta' from public.pagos g where g.id = pg_temp.pago('52')), pg_temp.cuota('52')::text;
  perform pg_temp.confirma('52', 'a1');
  perform pg_temp.llega('53', 'a1', 299);
  assert pg_temp.cuota('53') @> '{"ya": 1, "falta": 200, "al_confirmar": "parte"}', pg_temp.cuota('53')::text;
  perform pg_temp.confirma('53', 'a1');
  assert pg_temp.ve('a1') #>> '{partes,pagado}' = '300' and pg_temp.queda('a1') = '-10 days';
  perform pg_temp.llega('54', 'a1', 200);
  perform pg_temp.confirma('54', 'a1');
  assert pg_temp.queda('a1') = '30 days';
  perform pg_temp.llega('55', 'a1', 250);
  perform pg_temp.confirma('55', 'a1');
  assert pg_temp.queda('a1') = '30 days' and (select parte from public.pagos where id = pg_temp.pago('55')), 'es de la siguiente';
  perform pg_temp.falla($q$select pg_temp.deshace('54')$q$, 'PT409', 'cuota_siguiente');
  assert pg_temp.queda('a1') = '30 days';
  perform pg_temp.deshace('55');
  perform pg_temp.deshace('54');
  assert pg_temp.queda('a1') = '-10 days' and pg_temp.ve('a1') #>> '{partes,falta}' = '200', pg_temp.ve('a1')::text;
end $$;

-- 6. Cambio de tarifa entre medias, descuento, otra moneda y lo que no se olvida.
do $$
declare r jsonb; d uuid;
begin
  perform pg_temp.limpio();
  perform pg_temp.llega('60', 'a1', 300);
  perform pg_temp.confirma('60', 'a1');
  update public.tarifas set importe = 900, cada_dias = 60 where id = '74000000-0000-0000-0000-000000000001';
  update public.pagos_esperados set creado_en = now() - interval '40 days' where usuario_id = pg_temp.id('a1') returning id into d;
  perform pg_temp.plazo('a1', '40 days');
  perform public.preparar_pagos();
  assert (select id from public.pagos_esperados where usuario_id = pg_temp.id('a1') and estado = 'abierto') = d, 'no se olvida';
  perform pg_temp.plazo('a1', '-10 days');
  assert pg_temp.ve('a1') #>> '{partes,falta}' = '200', 'se le guarda el precio';
  -- En dólares no se suma: los días los dice el administrador, y con eso queda cerrada.
  perform pg_temp.llega('61', 'a1', 200, '{"moneda": "USD"}');
  assert pg_temp.cuota('61') = '{"importe": 500, "moneda": "CUP", "ya": 300, "al_confirmar": "elegir"}', pg_temp.cuota('61')::text;
  perform pg_temp.falla($q$select pg_temp.confirma('61', 'a1')$q$, '22023', 'faltan_dias');
  perform pg_temp.llega('62', 'a1', 200);
  perform pg_temp.confirma('62', 'a1');
  assert pg_temp.queda('a1') = '30 days', pg_temp.queda('a1')::text;

  -- Con descuento, se completa lo rebajado.
  perform pg_temp.limpio();
  perform public.esperar_pago(pg_temp.id('a1'));
  update public.pagos_esperados set importe = 450, importe_entero = 500, descuento = 10, descuento_por = 'invitados' where usuario_id = pg_temp.id('a1');
  perform pg_temp.llega('63', 'a1', 250);
  perform pg_temp.confirma('63', 'a1');
  r := pg_temp.ve('a1');
  assert r #>> '{plan,importe}' = '200' and not r -> 'plan' ? 'descuento', r::text;
  perform pg_temp.llega('64', 'a1', 200);
  perform pg_temp.confirma('64', 'a1');
  assert pg_temp.queda('a1') = '30 days';

  -- Aplazar el cobro no le guarda días que no tiene.
  perform pg_temp.limpio();
  perform pg_temp.llega('65', 'a1', 300);
  perform pg_temp.confirma('65', 'a1');
  perform pg_temp.plazo('a1', '20 days');
  update public.ajustes set cobro_desde = now() + interval '90 days';
  assert (select guardado from public.licencias where usuario_id = pg_temp.id('a1')) = '0';
end $$;

-- 7. Los días los dice el administrador: con el ajuste, o porque los escribe (la app de antes).
do $$
begin
  perform pg_temp.limpio('{"dos_partes": "decide_admin"}');
  perform pg_temp.llega('70', 'a1', 300);
  assert pg_temp.cuota('70') ->> 'al_confirmar' = 'elegir';
  perform pg_temp.falla($q$select pg_temp.confirma('70', 'a1')$q$, '22023', 'faltan_dias');
  perform pg_temp.limpio();
  perform pg_temp.llega('71', 'a1', 300);
  assert (pg_temp.confirma('71', 'a1', 18) ->> 'dias')::int = 18 and pg_temp.queda('a1') = '18 days' and not pg_temp.ve('a1') ? 'partes';
  -- Apuntado a mano, igual: sin días es una parte.
  perform pg_temp.limpio();
  assert (public.control_registrar_pago(pg_temp.pago('72'), pg_temp.id('a1'), 'efectivo', 300, 'En mano') ->> 'parte')::boolean;
  assert (public.control_registrar_pago(pg_temp.pago('73'), pg_temp.id('a1'), 'efectivo', 200, 'El resto', p_otro_mas => true) ->> 'dias')::int = 30;
end $$;

-- 8. De más: se proponen los días de lo que sobra, enteros y a su favor, y no se dan hasta que alguien los confirma.
do $$
declare c record;
begin
  for c in select * from (values (600, 100, 36), (501, 1, 31), (510, 10, 31), (1000, 500, 60), (99999, 99499, 366)) v(pago, sobra, dias) loop
    perform pg_temp.limpio();
    perform pg_temp.avisa('a1', '80', cuanto => c.pago);
    assert pg_temp.llega('80', 'a1', c.pago) = 'por_revisar importe' and pg_temp.queda('a1') = '-10 days', c.pago::text;
    assert pg_temp.cuota('80') = jsonb_build_object('importe', 500, 'moneda', 'CUP', 'sobra', c.sobra, 'dias', c.dias, 'al_confirmar', 'elegir'), pg_temp.cuota('80')::text;
    perform pg_temp.falla($q$select pg_temp.confirma('80', 'a1')$q$, '22023', 'faltan_dias');
  end loop;
  perform pg_temp.limpio();
  perform pg_temp.llega('81', 'a1', 600);
  perform pg_temp.confirma('81', 'a1', 36);
  assert pg_temp.queda('a1') = '36 days';
  perform pg_temp.limpio('{"lo_que_sobra": "nada"}');
  perform pg_temp.llega('82', 'a1', 600);
  assert pg_temp.cuota('82') = '{"importe": 500, "moneda": "CUP", "sobra": 100, "al_confirmar": "elegir"}', pg_temp.cuota('82')::text;
  -- Una parte y después el importe entero: sobra la parte.
  perform pg_temp.limpio();
  perform pg_temp.llega('83', 'a1', 100);
  perform pg_temp.confirma('83', 'a1');
  update public.pagos set resuelto_en = now() - interval '20 days' where id = pg_temp.pago('83');
  assert pg_temp.llega('84', 'a1') = 'por_revisar importe' and pg_temp.queda('a1') = '-10 days', 'no se confirma solo';
  assert pg_temp.cuota('84') @> '{"ya": 100, "sobra": 100, "dias": 36, "al_confirmar": "elegir"}', pg_temp.cuota('84')::text;
  -- Lo justo sigue igual que siempre, y sin «cuota».
  perform pg_temp.limpio();
  assert pg_temp.llega('85', 'a1') = 'confirmado' and pg_temp.queda('a1') = '30 days' and pg_temp.cuota('85') is null;
end $$;

-- 9. Nada de esto se puede llamar desde el teléfono.
do $$
declare f text;
begin
  foreach f in array array['parado_por_tarjeta', 'en_pausa_por_tarjeta', 'pausa_por_tarjeta', 'partes_pagadas', 'por_pagar', 'cuenta_cuota', 'es_parte', 'falta_tras', 'motivo_de_pausa', 'cuota_para_control'] loop
    assert not has_function_privilege('authenticated', (select p.oid from pg_proc p where p.proname = f and p.pronamespace = 'privado'::regnamespace), 'execute'), f;
  end loop;
end $$;

rollback;
\echo '✔ 74_reglas_del_pago'
