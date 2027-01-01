-- Pruebas del cruce del SMS de quien cobra con el número del conductor (8B17): el ajuste «pago_a_mano», «Puede ser de…» y los días de la tarjeta
-- vista. Teléfonos, tarjeta y números inventados. simultaneas.sh la pasa también en Actions, con lo de a la vez.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000430' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0430-' || quien || '@prueba.test')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;

-- a1 a a3 en pausa sin pagar · ad administrador
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0430-' || s || '@prueba.test', case when s = 'ad' then '{"rol": "admin"}' else '{}' end::jsonb
from unnest(array['a1', 'a2', 'a3', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Cruce ' || s, case when s ~ '\d' then 'conductor' else 'cliente' end::public.rol_usuario, 'Crucelandia',
       case when s ~ '\d' then '+53 5 943 100' || right(s, 1) end, s ~ '\d' from unnest(array['a1', 'a2', 'a3', 'ad']) s;
insert into public.licencias (usuario_id, desde, hasta) select p.id, now(), now() + interval '30 days' from public.perfiles p where p.ciudad = 'Crucelandia';
select public.apuntar_telefono(p.id, p.telefono) from (select * from public.perfiles where ciudad = 'Crucelandia' and rol = 'conductor' order by id) p;
update public.tarifas set general = false where general;
-- Un importe raro: en la base de verdad puede haber otros esperando.
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('43000000-0000-0000-0000-000000000001', 'Normal', 437.43, 30, true);
\ir _tarjeta.sql

create function pg_temp.limpio(modo text default null, automatico boolean default true) returns void language plpgsql security definer as $$
declare todos uuid[] := array[pg_temp.id('a1'), pg_temp.id('a2'), pg_temp.id('a3')];
begin
  delete from privado.esperas_pago where usuario_id = any (todos);
  delete from public.pagos where usuario_id = any (todos) or numero like 'FALSO43%';
  delete from privado.esperas_pago where usuario_id = any (todos);
  delete from public.avisos_pago where usuario_id = any (todos);
  delete from public.pagos_esperados where usuario_id = any (todos);
  -- Sin nada puesto, el valor inicial.
  update public.funciones set valores = case when modo is null then '{}' else jsonb_build_object('pago_a_mano', modo) end where clave = 'pago';
  update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30,
    dias_aviso_previo = 15, dias_aviso = '{7,3,1}', pago_automatico = automatico, pago_automatico_max = null, version_minima = null, comprobar_numero_sms = false where unica;
  update public.licencias set desde = now() - interval '200 days', conductor_desde = now() - interval '50 days', hasta = now() - interval '10 days',
    tipo = 'prueba', estado = 'activa', causa = null, sin_prueba = false, guardado = '0', guardado_en = null, tarifa_id = null, mes_decidido = null
  where usuario_id = any (todos);
  update privado.telefonos_desde set desde = now() - interval '60 days' where usuario_id = any (todos);
end $$;
create function pg_temp.pon(orden text) returns void language plpgsql security definer as $$ begin execute orden; end $$;
create function pg_temp.num(n text) returns text language sql as $$ select 'FALSO43' || lpad(n, 6, '0') $$;
create function pg_temp.p(n text) returns uuid language sql as $$ select md5('sms43' || n)::uuid $$;
-- Quien llama dice ese número, con el teléfono contando que lo sacó de «origen».
create function pg_temp.dice(quien text, n text, origen text default 'escrito') returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.avisar_pago(pg_temp.num(n), md5('0430' || quien || n)::uuid, 'si', origen);
end $$;
-- Llega el SMS de quien cobra. Sin teléfono, solo se une por el número. «estado razones».
create function pg_temp.llega(n text, telefono text default null, cambios jsonb default '{}') returns text language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_recibir_sms(jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('id', pg_temp.p(n), 'numero', pg_temp.num(n),
    'importe', 437.43, 'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333', 'telefono', telefono)) || cambios));
  return concat_ws(' ', r #>> '{0,estado}', (select string_agg(z, '+') from jsonb_array_elements_text(r #> '{0,razones}') z));
end $$;
-- «estado de quién · su aviso · días que tiene»
create function pg_temp.como(n text, quien text) returns text language sql security definer as $$
  select concat_ws(' · ', (select concat_ws(' ', g.estado, right(g.usuario_id::text, 2), nullif(array_to_string(g.razones, '+'), '')) from public.pagos g where g.id = pg_temp.p(n)),
    (select string_agg(x.estado, ',' order by x.n) from privado.esperas_pago x where x.usuario_id = pg_temp.id(quien)),
    (select round(extract(epoch from l.hasta - now()) / 86400) from public.licencias l where l.usuario_id = pg_temp.id(quien))) $$;
create function pg_temp.marca(n text) returns timestamptz language sql security definer as $$ select cambiada_en from public.pagos where id = pg_temp.p(n) $$;
create function pg_temp.fila(n text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  return (select f from jsonb_array_elements(public.control_pagos('por_revisar') -> 'filas') f where (f ->> 'id')::uuid = pg_temp.p(n));
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
-- Que salgan en la primera página, haya lo que haya.
delete from public.pagos where estado = 'por_revisar';

set local role authenticated;

-- 1. Lo inicial, «con_toque»: se encuentran solos en cualquier orden, sigue trabajando y falta el toque. Diga lo que diga el teléfono de dónde salió.
do $$
declare origen text;
begin
  foreach origen in array array['sms', 'lista', 'escrito'] loop
    perform pg_temp.limpio();
    assert pg_temp.dice('a1', '1', origen) ->> 'espera' = 'esperando';
    assert pg_temp.llega('1') = 'por_confirmar' and pg_temp.como('1', 'a1') = 'por_confirmar a1 · encontrado · -10', origen || ': ' || pg_temp.como('1', 'a1');
    assert pg_temp.llega('2') = 'por_revisar sin_conductor';
    assert pg_temp.dice('a2', '2', origen) ->> 'espera' = 'encontrado' and pg_temp.como('2', 'a2') = 'por_confirmar a2 · encontrado · -10', origen || ': ' || pg_temp.como('2', 'a2');
  end loop;
  -- Que pase el tiempo no lo confirma.
  perform pg_temp.pon('select public.confirmar_pendientes()');
  assert pg_temp.como('1', 'a1') = 'por_confirmar a1 · encontrado · -10', pg_temp.como('1', 'a1');
  perform pg_temp.soy('ad');
  perform public.control_confirmar_pago(pg_temp.p('1'), pg_temp.id('a1'), pg_temp.marca('1'));
  assert pg_temp.como('1', 'a1') = 'confirmado a1 · confirmado · 30', pg_temp.como('1', 'a1');
  -- La app instalada, que no manda id.
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  assert public.avisar_pago(pg_temp.num('1')) = '{"estado": "en_revision"}' and pg_temp.llega('1') = 'por_confirmar';
  perform pg_temp.soy('a1');
  assert public.avisar_pago(pg_temp.num('1')) = '{"estado": "en_revision"}' and public.mi_pago() ->> 'estado' = 'en_revision';
end $$;

-- 2. Si el SMS trae su teléfono de siempre, se confirma solo como hasta ahora, valga lo que valga el número y lo haya dicho o no.
do $$
declare modo text;
begin
  foreach modo in array array['no', 'con_toque', 'solo'] loop
    perform pg_temp.limpio(modo);
    perform pg_temp.dice('a1', '1');
    assert pg_temp.llega('1', '59431001') = 'confirmado' and pg_temp.llega('2', '59431002') = 'confirmado', modo || ': ' || pg_temp.como('1', 'a1');
    -- Su teléfono es de hace poco: decide el número.
    perform pg_temp.limpio(modo);
    perform pg_temp.pon(format('update privado.telefonos_desde set desde = now() where usuario_id = %L', pg_temp.id('a1')));
    perform pg_temp.dice('a1', '1');
    assert pg_temp.llega('1', '59431001') = case modo when 'no' then 'por_confirmar telefono_nuevo' when 'con_toque' then 'por_confirmar' else 'confirmado' end,
      modo || ': ' || pg_temp.como('1', 'a1');
  end loop;
end $$;

-- 3. «solo»: se confirma sin nadie, en cualquier orden, si cuadra todo y está puesto el automático.
do $$
begin
  perform pg_temp.limpio('solo');
  perform pg_temp.dice('a1', '1');
  assert pg_temp.llega('1') = 'confirmado' and pg_temp.como('1', 'a1') = 'confirmado a1 · confirmado · 30', pg_temp.como('1', 'a1');
  assert pg_temp.llega('2') = 'por_revisar sin_conductor' and pg_temp.dice('a2', '2') ->> 'estado' = 'confirmado', pg_temp.como('2', 'a2');
  perform pg_temp.limpio('solo', false);
  perform pg_temp.dice('a1', '1');
  assert pg_temp.llega('1') = 'por_confirmar', 'sin el automático, nada va solo';
  -- Al pasar de un toque a solo, lo que ya cuadraba.
  perform pg_temp.limpio();
  perform pg_temp.dice('a1', '1');
  assert pg_temp.llega('1') = 'por_confirmar';
  perform pg_temp.pon($q$update public.funciones set valores = '{"pago_a_mano": "solo"}' where clave = 'pago'$q$);
  perform pg_temp.pon('select public.confirmar_pendientes()');
  assert pg_temp.como('1', 'a1') = 'confirmado a1 · confirmado · 30', pg_temp.como('1', 'a1');
end $$;

-- 4. «solo», pero algo no cuadra: nunca se confirma solo, ni al llegar ni después.
do $$
declare c record; hubo text;
begin
  for c in select * from (values ('{"importe": 437.42}'::jsonb, 'importe'), ('{"importe": 437.44}', 'importe'), ('{"moneda": "USD"}', 'importe'), ('{"cuenta": "9999"}', 'cuenta'),
      ('{"cuenta": null}', 'cuenta'), ('{"fecha": "2020-01-01"}', 'fecha')) v(cambios, razon) loop
    perform pg_temp.limpio('solo');
    perform pg_temp.dice('a1', '1', 'sms');
    hubo := pg_temp.llega('1', null, c.cambios);
    assert hubo = 'por_revisar ' || c.razon, c.cambios || ': ' || hubo;
    -- Y al revés: primero el SMS.
    perform pg_temp.llega('2', null, c.cambios);
    assert pg_temp.dice('a2', '2', 'sms') ->> 'estado' = 'en_revision';
    perform pg_temp.pon('select public.confirmar_pendientes()');
    assert pg_temp.como('1', 'a1') = format('por_revisar a1 %s · a_mano · -10', c.razon) and pg_temp.como('2', 'a2') = format('por_revisar a2 %s · a_mano · -10', c.razon),
      concat(c.cambios, pg_temp.como('1', 'a1'), pg_temp.como('2', 'a2'));
  end loop;
  -- Lo dan dos.
  perform pg_temp.limpio('solo');
  perform pg_temp.dice('a1', '1'), pg_temp.dice('a2', '1');
  assert pg_temp.llega('1') = 'por_revisar varios_conductores';
  -- El teléfono dice que es de otro.
  perform pg_temp.dice('a1', '2');
  assert pg_temp.llega('2', '59431003') = 'por_revisar varios_conductores';
  -- Ya tiene otro reciente.
  perform pg_temp.limpio('solo');
  perform pg_temp.soy('ad');
  perform public.control_registrar_pago(gen_random_uuid(), pg_temp.id('a1'), 'efectivo', 437.43, 'En mano');
  perform pg_temp.dice('a1', '1');
  assert pg_temp.llega('1') = 'por_revisar doble', pg_temp.como('1', 'a1');
  -- Pasa del tope del automático.
  perform pg_temp.limpio('solo');
  perform pg_temp.pon('update public.ajustes set pago_automatico_max = 437 where unica');
  perform pg_temp.dice('a1', '1');
  assert pg_temp.llega('1') = 'por_confirmar' and pg_temp.como('1', 'a1') like '% · -10', pg_temp.como('1', 'a1');
end $$;

-- 5. «no»: el número no dice de quién es. Control ve quién lo dio y lo une una persona; mientras, trabaja.
do $$
declare f jsonb;
begin
  perform pg_temp.limpio('no');
  perform pg_temp.dice('a1', '1');
  assert pg_temp.llega('1') = 'por_revisar sin_conductor' and pg_temp.como('1', 'a1') = 'por_revisar sin_conductor · a_mano · -10', pg_temp.como('1', 'a1');
  f := pg_temp.fila('1');
  assert f #>> '{tambien,0,nombre}' = 'Cruce a1' and not f ? 'conductor' and not f ? 'puede_ser', f::text;
  perform pg_temp.llega('2');
  assert pg_temp.dice('a2', '2') ->> 'espera' = 'a_mano' and pg_temp.como('2', 'a2') = 'por_revisar sin_conductor · a_mano · -10', pg_temp.como('2', 'a2');
  perform pg_temp.pon('select public.confirmar_pendientes()');
  perform pg_temp.soy('ad');
  assert public.control_unir_pago(pg_temp.p('1'), pg_temp.marca('1'), pg_temp.id('a1')) ->> 'estado' = 'por_confirmar';
  perform public.control_confirmar_pago(pg_temp.p('1'), pg_temp.id('a1'), pg_temp.marca('1'));
  assert pg_temp.como('1', 'a1') = 'confirmado a1 · confirmado · 30' and pg_temp.como('2', 'a2') like '% · -10', pg_temp.como('1', 'a1');
  -- Lo que contradice al teléfono sigue parándolo.
  perform pg_temp.dice('a2', '3');
  assert pg_temp.llega('3', '59431003') = 'por_revisar varios_conductores', pg_temp.como('3', 'a3');
end $$;

-- 6. Ni número ni teléfono: «Puede ser de…», solo quien no dio número, por ese importe y esas fechas. Decide una persona.
do $$
declare f jsonb;
begin
  perform pg_temp.limpio('solo');
  assert pg_temp.llega('1') = 'por_revisar sin_conductor' and not pg_temp.fila('1') ? 'puede_ser', 'nadie dice que pagó';
  perform pg_temp.soy('a1');
  perform public.avisar_pago(null, md5('0430a1')::uuid, 'si');
  perform pg_temp.dice('a2', '7');
  perform pg_temp.soy('a3');
  perform public.avisar_pago(null, md5('0430a3')::uuid, 'no_se');
  f := pg_temp.fila('1');
  assert (f #>> '{puede_ser,filas,0,id}')::uuid = pg_temp.id('a3') and f #>> '{puede_ser,filas,1,nombre}' = 'Cruce a1' and f #>> '{puede_ser,filas,1,telefono}' = '+53 5 943 1001'
    and jsonb_array_length(f #> '{puede_ser,filas}') = 2 and f #> '{puede_ser,mas}' = 'false' and f #> '{puede_ser,filas,0}' ?& array['aviso', 'avisado_en'], f::text;
  assert not f ? 'conductor' and pg_temp.como('1', 'a1') = 'por_revisar sin_conductor · esperando · -10', 'solo lo propone';
  -- Avisó hace mucho, o debe otra cosa.
  perform pg_temp.pon(format('update privado.esperas_pago set empezado_en = empezado_en - interval ''20 days'', avisado_en = avisado_en - interval ''20 days'' where usuario_id = %L', pg_temp.id('a3')));
  assert jsonb_array_length(pg_temp.fila('1') #> '{puede_ser,filas}') = 1;
  assert pg_temp.llega('2', null, '{"importe": 400}') = 'por_revisar sin_conductor' and not pg_temp.fila('2') ? 'puede_ser';
  -- Lo elige una persona, y deja de proponerse para otro.
  perform pg_temp.soy('ad');
  assert public.control_unir_pago(pg_temp.p('1'), pg_temp.marca('1'), pg_temp.id('a1')) ->> 'estado' = 'por_confirmar';
  assert pg_temp.como('1', 'a1') = 'por_confirmar a1 · encontrado · -10', pg_temp.como('1', 'a1');
  assert pg_temp.llega('3') = 'por_revisar sin_conductor' and not pg_temp.fila('3') ? 'puede_ser', pg_temp.fila('3')::text;
end $$;

-- 7. Los días que vale la tarjeta vista: a la app que manda id, y solo con la tarjeta.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  r := public.mi_pago(false, md5('0430a1')::uuid);
  assert r ? 'cobro' and r -> 'tarjeta_gracia_dias' = '7', r::text;
  perform pg_temp.pon($q$update public.funciones set valores = '{"tarjeta_gracia_dias": 12}' where clave = 'pago'$q$);
  assert public.mi_pago(false, md5('0430a1')::uuid) -> 'tarjeta_gracia_dias' = '12';
  assert not public.mi_pago() ? 'tarjeta_gracia_dias', 'la app instalada recibe lo de siempre';
  perform pg_temp.pon(format('update public.licencias set hasta = now() + interval ''20 days'' where usuario_id = %L', pg_temp.id('a2')));
  perform pg_temp.soy('a2');
  r := public.mi_pago(false, md5('0430a2')::uuid);
  assert not r ?| array['cobro', 'tarjeta_gracia_dias'], r::text;
end $$;

-- 8. El ajuste, como lo dibuja control.
do $$
declare c jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('ad');
  select x into c from jsonb_array_elements(public.control_funciones() -> 'funciones') f, jsonb_array_elements(f -> 'campos') x where x ->> 'clave' = 'pago_a_mano';
  assert c ->> 'grupo' = 'El SMS' and jsonb_path_query_array(c, '$.opciones[*].valor') = '["no", "con_toque", "solo"]' and c ->> 'inicial' = 'con_toque'
    and c ->> 'que_cambia' !~ 'Todavía no', c::text;
end $$;

-- 9. Un número de la lista que no está entre los pagos es como no darlo: se propone a todos los que puedan ser, una vez a cada uno, y no lo
-- confirma nadie más que una persona. Dos con el mismo importe, y números que no existen.
do $$
declare f jsonb; antes timestamptz; hubo text;
begin
  perform pg_temp.limpio('solo');
  perform pg_temp.dice('a1', '7', 'lista');
  perform pg_temp.dice('a2', '8', 'lista');
  perform pg_temp.dice('a3', '9');
  perform pg_temp.dice('a1', '6', 'lista');
  assert pg_temp.llega('1') = 'por_revisar sin_conductor', pg_temp.como('1', 'a1');
  f := pg_temp.fila('1');
  assert jsonb_path_query_array(f, '$.puede_ser.filas[*].nombre') = '["Cruce a1", "Cruce a2"]' and f #> '{puede_ser,mas}' = 'false' and not f ? 'conductor', f::text;
  perform pg_temp.pon('select public.confirmar_pendientes()');
  assert pg_temp.como('1', 'a1') = 'por_revisar sin_conductor · esperando,esperando · -10', pg_temp.como('1', 'a1');
  -- Lo elige una persona: se cierra un aviso suyo, y el del otro sigue esperando.
  perform pg_temp.soy('ad');
  assert public.control_unir_pago(pg_temp.p('1'), pg_temp.marca('1'), pg_temp.id('a1')) ->> 'estado' = 'por_confirmar';
  assert pg_temp.como('1', 'a1') = 'por_confirmar a1 · encontrado,esperando · -10' and pg_temp.como('1', 'a2') = 'por_confirmar a1 · esperando · -10',
    pg_temp.como('1', 'a1') || pg_temp.como('1', 'a2');
  antes := pg_temp.marca('1');
  perform public.control_confirmar_pago(pg_temp.p('1'), pg_temp.id('a1'), antes);
  begin
    perform public.control_confirmar_pago(pg_temp.p('1'), pg_temp.id('a1'), antes);
  exception when others then
    hubo := sqlstate;
  end;
  assert hubo = 'PT409' and pg_temp.como('1', 'a1') = 'confirmado a1 · confirmado,esperando · 30', pg_temp.como('1', 'a1');
  -- El que ya pagó no se vuelve a proponer, aunque le quede otro aviso.
  assert pg_temp.llega('2') = 'por_revisar sin_conductor';
  assert jsonb_path_query_array(pg_temp.fila('2'), '$.puede_ser.filas[*].nombre') = '["Cruce a2"]', pg_temp.fila('2')::text;
  -- Si su número sí está entre los pagos, es de ese y no de otro.
  perform pg_temp.limpio('no');
  perform pg_temp.dice('a1', '5', 'lista');
  assert pg_temp.llega('5') = 'por_revisar sin_conductor' and pg_temp.llega('4') = 'por_revisar sin_conductor' and not pg_temp.fila('4') ? 'puede_ser', pg_temp.fila('4')::text;
end $$;

-- 10. Lo mismo cuando se sabe de quién es por su teléfono: el aviso se cierra con ese pago, en cualquier orden. Con un número escrito, como siempre.
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.dice('a1', '7', 'lista');
  perform pg_temp.dice('a2', '8');
  assert pg_temp.llega('1', '59431001') = 'confirmado' and pg_temp.llega('2', '59431002') = 'confirmado';
  assert pg_temp.como('1', 'a1') = 'confirmado a1 · confirmado · 30' and pg_temp.como('2', 'a2') = 'confirmado a2 · esperando · 30',
    pg_temp.como('1', 'a1') || pg_temp.como('2', 'a2');
  -- Repetir el aviso no abre otro ni da más días.
  assert pg_temp.dice('a1', '7', 'lista') ->> 'estado' = 'confirmado' and pg_temp.como('1', 'a1') = 'confirmado a1 · confirmado · 30', pg_temp.como('1', 'a1');
  -- Primero el pago. Avisar no lo confirma.
  perform pg_temp.limpio(null, false);
  assert pg_temp.llega('1', '59431001') = 'por_confirmar' and pg_temp.llega('2', '59431002') = 'por_confirmar';
  assert pg_temp.dice('a1', '7', 'lista') ->> 'espera' = 'encontrado' and pg_temp.dice('a2', '8') ->> 'espera' = 'esperando';
  assert pg_temp.como('1', 'a1') = 'por_confirmar a1 · encontrado · -10', pg_temp.como('1', 'a1');
  -- El rechazo de un pago de antes no se le pasa al aviso del que aún se busca.
  perform pg_temp.limpio();
  perform pg_temp.llega('1', '59431001');
  perform pg_temp.soy('ad');
  perform public.control_deshacer_pago(pg_temp.p('1'), pg_temp.marca('1'), 'No era');
  perform pg_temp.dice('a1', '7', 'lista');
  perform pg_temp.soy('ad');
  perform public.control_rechazar_pago(pg_temp.p('1'), pg_temp.marca('1'), 'No era');
  assert pg_temp.como('1', 'a1') like 'rechazado a1%· esperando · -10', pg_temp.como('1', 'a1');
end $$;

rollback;
\echo '✔ 43_cruce_sms'
