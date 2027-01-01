-- Pruebas del contraste de pagos (P2). Teléfonos, tarjeta y números de transacción inventados. Se mueven las fechas, no «hoy».
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000280' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated',
    'email', 'prueba-0280-' || quien || '@prueba.test')
    || case when quien in ('ad', 'ae') then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;
create function pg_temp.falla(orden text, codigo text) returns void language plpgsql as $$
declare hubo text;
begin
  begin
    execute orden;
  exception when others then
    hubo := sqlstate;
  end;
  assert hubo is not distinct from codigo, format('esperaba %s y hubo %s en: %s', codigo, hubo, orden);
end $$;
-- a1 vence en 3 días · a2 en 20 · a3 y a4 en pausa sin pagar · a5 y a6 con el mismo teléfono · c1 cliente · ad y ae administradores
insert into auth.users (id, email)
select pg_temp.id(s), 'prueba-0280-' || s || '@prueba.test' from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'c1', 'ad', 'ae']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Pago ' || s, case when s like 'a_' and s not in ('ad', 'ae') then 'conductor' else 'cliente' end::public.rol_usuario, 'Pagolandia',
       case when s in ('a5', 'a6') then '+53 5 928 0005' when s ~ '^a\d$' then '+53 5 928 000' || right(s, 1) end, s ~ '^a\d$'
from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'c1', 'ad', 'ae']) s;
insert into public.dispositivos (usuario_id, instalacion_id) select pg_temp.id(s), 'pago-telefono-' || s from unnest(array['a1', 'a3', 'a4']) s;
insert into public.licencias (usuario_id, dispositivo_id, desde, hasta)
select p.id, d.id, now(), now() + interval '30 days' from public.perfiles p left join public.dispositivos d on d.usuario_id = p.id where p.ciudad = 'Pagolandia';
update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0 where unica;
update public.licencias l set desde = now() - interval '50 days', conductor_desde = now() - interval '50 days', sin_prueba = false, hasta = now() + v.queda
from (values ('a1', interval '3 days'), ('a2', interval '20 days'), ('a3', interval '-10 days'), ('a4', interval '-10 days'),
             ('a5', interval '3 days'), ('a6', interval '3 days')) v(s, queda) where l.usuario_id = pg_temp.id(v.s);
select public.apuntar_telefono(p.id, p.telefono) from (select * from public.perfiles where ciudad = 'Pagolandia' and rol = 'conductor' order by id) p;
update public.revisiones r set resuelta_en = now(), decision = 'dar_prueba' where r.usuario_id in (select id from public.perfiles where ciudad = 'Pagolandia');
-- Llevan su teléfono desde hace tiempo.
update privado.telefonos_desde set desde = now() - interval '50 days' where usuario_id in (select id from public.perfiles where ciudad = 'Pagolandia');
update public.tarifas set general = false where general;
\ir _tarjeta.sql
update privado.tarjetas_cobro set titular = 'Titular Inventado';
delete from privado.contactos_ayuda;
insert into privado.contactos_ayuda (id, canal, dato, orden) values (gen_random_uuid(), 'whatsapp', '5350000001', 1);
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('28000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);

-- Un mensaje: el número, quién paga y lo que cambie.
create function pg_temp.sms(n text, telefono text default null, cambios jsonb default '{}') returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('id', md5('sms' || n)::uuid, 'numero', 'FALSO' || lpad(n, 8, '0'), 'importe', 500, 'moneda', 'CUP',
    'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333', 'telefono', telefono)) || cambios;
$$;
-- Los manda ad y vuelve a quien estaba. «estado razones».
create function pg_temp.llega(lote jsonb) returns text language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_recibir_sms(case when jsonb_typeof(lote) = 'array' then lote else jsonb_build_array(lote) end);
  perform set_config('request.jwt.claims', antes, true);
  return (select string_agg(concat_ws(' ', x ->> 'estado', x ->> 'conductor', (select string_agg(z, '+') from jsonb_array_elements_text(x -> 'razones') z)), ', ' order by n)
          from jsonb_array_elements(r) with ordinality y(x, n));
end $$;
create function pg_temp.queda(quien text) returns interval language sql security definer as $$
  select z.vence - now() from public.licencias l, public.ajustes a, public.plazo_licencia(l, a) z where l.usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.tipo(quien text) returns text language sql security definer as $$ select tipo::text from public.licencias where usuario_id = pg_temp.id(quien) $$;
create function pg_temp.causa(quien text) returns text language sql security definer as $$ select causa from public.situacion_licencia(pg_temp.id(quien)) $$;
create function pg_temp.estado(n text) returns text language sql security definer as $$
  select concat_ws(' ', g.estado, right(g.usuario_id::text, 2), nullif(array_to_string(g.razones, '+'), '')) from public.pagos g where g.numero = 'FALSO' || lpad(n, 8, '0');
$$;
create function pg_temp.pago(n text) returns uuid language sql as $$ select md5('sms' || n)::uuid $$;
-- Las órdenes de un administrador, con el pago como está ahora: así las manda la app.
create function pg_temp.marca(p uuid) returns timestamptz language sql security definer as $$ select cambiada_en from public.pagos where id = p $$;
create function pg_temp.confirma(p uuid, quien uuid, dias integer default null) returns jsonb language sql as $$
  select public.control_confirmar_pago(p, quien, pg_temp.marca(p), dias) $$;
create function pg_temp.rechaza(p uuid, motivo text) returns jsonb language sql as $$ select public.control_rechazar_pago(p, pg_temp.marca(p), motivo) $$;
create function pg_temp.une(p uuid, quien uuid) returns jsonb language sql as $$ select public.control_unir_pago(p, pg_temp.marca(p), quien) $$;
create function pg_temp.deshace(p uuid, motivo text) returns jsonb language sql as $$ select public.control_deshacer_pago(p, pg_temp.marca(p), motivo) $$;
-- El número del conductor vale solo: sin eso, encontrarlo por él pide un toque (43_cruce_sms.sql).
create function pg_temp.automatico(si boolean) returns void language sql security definer as $$
  update public.ajustes set pago_automatico = si where unica;
  update public.funciones set valores = valores || '{"pago_a_mano": "solo"}' where clave = 'pago';
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. Permisos: control, solo un administrador; las tablas y las piezas de dentro, nadie; el cliente no paga.
do $$
declare orden text;
begin
  foreach orden in array array['public.control_recibir_sms(''[]'')', 'public.control_pagos(''por_confirmar'')', 'public.control_confirmar_pago(auth.uid(), auth.uid(), now())',
    'public.control_rechazar_pago(auth.uid(), now(), ''Porque sí'')', 'public.control_unir_pago(auth.uid(), now(), auth.uid())', 'public.control_deshacer_pago(auth.uid(), now(), ''Porque sí'')', 'public.control_aceptar_pago(auth.uid(), now())',
    'public.control_registrar_pago(gen_random_uuid(), auth.uid(), ''efectivo'', 500, ''Porque sí'')'] loop
    perform pg_temp.soy('a1');
    perform pg_temp.falla('select ' || orden, '42501');
    set local role anon;
    perform pg_temp.falla('select ' || orden, '42501');
    set local role authenticated;
  end loop;
  foreach orden in array array['public.confirmar_pago(auth.uid(), 30, true)', 'public.contrastar_pago(auth.uid())', 'public.pago_en_revision(auth.uid())',
    'public.pago_a_cambiar(auth.uid(), now())', 'public.olvidar_pagos()', 'public.confirmar_pendientes()', 'public.resumen_pagos()', '* from public.pagos_sin_llegar()',
    '* from public.pagos', '* from public.pagos_cambios', '* from public.avisos_pago'] loop
    perform pg_temp.soy('ad');
    perform pg_temp.falla('select ' || orden, '42501');
  end loop;
  set local role anon;
  perform pg_temp.falla('select public.mi_pago()', '42501');
  perform pg_temp.falla('select public.avisar_pago()', '42501');
  set local role authenticated;
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select public.mi_pago()', '23514');
  perform pg_temp.falla('select public.avisar_pago()', '23514');
end $$;

-- 2. Lo que ve el conductor. La tarjeta, solo si le toca o la pide.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('a1');
  r := public.mi_pago();
  assert (r ->> 'debe')::boolean and r -> 'plan' = '{"nombre": "Normal", "importe": 500, "moneda": "CUP", "dias": 30}'
    and r #>> '{cobro,tarjeta}' = '0000111122223333' and r ->> 'whatsapp' = '5350000001' and not r ?| array['estado', 'historial', 'despues', 'gratis'], r::text;
  assert public.abrir_app('pago-telefono-a1')::text !~ '0000111122223333|3333|Titular', 'nada de eso al abrir';
  perform pg_temp.soy('a2');
  r := public.mi_pago();
  assert not r ?| array['debe', 'cobro'] and r ? 'plan', r::text;
  assert public.mi_pago(true) #>> '{cobro,telefono}' = '50000000', 'puede pagar antes';
end $$;

-- 3. Avisar no da días: mientras se busca su pago sigue trabajando, y sale entre los que falta mirar.
do $$
begin
  perform pg_temp.soy('a3');
  assert pg_temp.causa('a3') = 'sin_pagar';
  assert public.avisar_pago() = '{"estado": "en_revision"}';
  assert pg_temp.causa('a3') is null and pg_temp.queda('a3') = '-10 days', concat(pg_temp.causa('a3'), pg_temp.queda('a3'));
  assert (public.abrir_app('pago-telefono-a3') -> 'licencia') - 'espera'
    = '{"estado": "activa", "tipo": "prueba", "dias_restantes": 0, "este_telefono": true}', public.abrir_app('pago-telefono-a3') ->> 'licencia';
  assert public.mi_pago() ->> 'estado' = 'en_revision' and not public.mi_pago() ? 'cobro', 'no tiene que pagar otra vez';
  perform pg_temp.falla($q$select public.avisar_pago('123')$q$, '22023');
  perform pg_temp.soy('ad');
  assert (public.control_pagos('avisado', 0, pg_temp.id('a3')) #>> '{filas,0,conductor,nombre}') = 'Pago a3';
  assert (public.control_resumen() #>> '{pagos,avisado}')::int >= 1;
  assert jsonb_array_length(public.control_conductores('{"causa": "pago_en_revision", "ciudad": "pagolandia"}') -> 'filas') = 1;
end $$;

-- 4. Cada comprobación, y nada se confirma solo con el modo automático apagado.
do $$
declare v text;
begin
  perform pg_temp.soy('a1');
  -- a3 también espera 500: el pago es de a1 porque lo tiene abierto.
  perform public.mi_pago(false, gen_random_uuid());
  assert pg_temp.llega(pg_temp.sms('1', '5359280001')) = 'por_confirmar Pago a1', pg_temp.estado('1');
  assert pg_temp.llega(pg_temp.sms('1', '5359280001')) = 'por_confirmar Pago a1', 'el mismo mensaje otra vez';
  assert pg_temp.llega(pg_temp.sms('1', '59280002', '{"id": "28000000-0000-0000-0000-0000000000ff"}')) = 'por_confirmar Pago a1', 'el número manda';
  assert pg_temp.queda('a1') = '3 days', pg_temp.queda('a1')::text;
  v := pg_temp.llega(jsonb_build_array(pg_temp.sms('2', '59280001'), pg_temp.sms('3', '59280002', '{"importe": 499.99}'), pg_temp.sms('4', '59280003', '{"cuenta": "9999"}'),
    pg_temp.sms('5', '59280004', '{"fecha": "2020-01-01"}'), pg_temp.sms('6', '50009999'), pg_temp.sms('7', '59280005'), pg_temp.sms('8', '59280004', '{"moneda": "USD"}')));
  -- El segundo de a1 no puede ser de a3: el suyo llega en el mismo lote.
  assert v = 'por_revisar Pago a1 doble, por_revisar Pago a2 importe, por_revisar Pago a3 cuenta, por_revisar Pago a4 fecha, por_revisar sin_conductor, '
    || 'por_revisar varios_conductores, por_revisar Pago a4 importe+doble', v;
  -- Lo que no se entiende no para a los demás; un dato de más, sí.
  assert pg_temp.llega(pg_temp.sms('9', null, '{"numero": "corto"}') || '{}') = 'no_vale';
  assert pg_temp.llega(jsonb_build_array(pg_temp.sms('9', null, '{"importe": -5}'), pg_temp.sms('9', null, '{"fecha": "2027-02-31"}'), pg_temp.sms('9', null, '{"id": 7}'), '{}'::jsonb))
    = 'no_vale, no_vale, no_vale, no_vale';
  perform pg_temp.falla($q$select pg_temp.llega(pg_temp.sms('9', null, '{"texto": "Le han transferido"}'))$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.llega(pg_temp.sms('9', null, '{"saldo": 5}'))$q$, '22023');
  perform pg_temp.falla($q$select pg_temp.llega('"x"')$q$, '22023');
  assert pg_temp.estado('9') is null;
end $$;

-- 5. Confirmar: suma a los días que quedaban, una vez aunque se repita. Queda quién.
do $$
declare r jsonb; antes timestamptz := pg_temp.marca(pg_temp.pago('1'));
begin
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select pg_temp.confirma(%L, %L)', pg_temp.pago('1'), pg_temp.id('a2')), 'PT409');
  r := pg_temp.confirma(pg_temp.pago('1'), pg_temp.id('a1'));
  assert r ->> 'estado' = 'confirmado' and pg_temp.queda('a1') = '33 days' and pg_temp.tipo('a1') = 'suscripcion', r::text;
  assert r #>> '{cambios,0,por}' = 'prueba-0280-ad@prueba.test' and r #>> '{cambios,0,hecho}' = 'confirmado', r::text;
  perform pg_temp.soy('ae');
  perform pg_temp.falla(format('select public.control_confirmar_pago(%L, %L, %L)', pg_temp.pago('1'), pg_temp.id('a1'), antes), 'PT409');
  perform pg_temp.falla(format('select pg_temp.confirma(%L, %L)', pg_temp.pago('1'), pg_temp.id('a1')), 'PT409');
  assert pg_temp.queda('a1') = '33 days', 'dos toques';
  perform pg_temp.falla(format('select pg_temp.rechaza(%L, %L)', pg_temp.pago('1'), 'Sin querer'), 'PT409');
  perform pg_temp.falla(format('select pg_temp.une(%L, %L)', pg_temp.pago('1'), pg_temp.id('a2')), 'PT409');
  perform pg_temp.falla(format('select pg_temp.confirma(%L, null)', pg_temp.pago('6')), '22023');
  perform pg_temp.falla('select pg_temp.confirma(gen_random_uuid(), null)', 'PT404');
  -- En pausa: desde hoy. De menos: los días que diga el administrador.
  perform pg_temp.confirma(pg_temp.pago('4'), pg_temp.id('a3'));
  assert pg_temp.queda('a3') = '30 days' and pg_temp.causa('a3') is null;
  perform pg_temp.confirma(pg_temp.pago('3'), pg_temp.id('a2'), 10);
  assert pg_temp.queda('a2') = '30 days', pg_temp.queda('a2')::text;
  perform pg_temp.soy('a1');
  r := public.mi_pago();
  assert not r ? 'debe' and r #>> '{historial,0,importe}' = '500' and jsonb_array_length(r -> 'historial') = 1, r::text;
  assert public.avisar_pago('falso-0000 0001') ->> 'estado' = 'confirmado', 'su número, otra vez';
end $$;

-- 6. Rechazar: el motivo le llega, el número queda usado y deja de estar en revisión.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select pg_temp.rechaza(%L, %L)', pg_temp.pago('5'), 'x'), '22023');
  perform pg_temp.rechaza(pg_temp.pago('8'), 'Esa moneda no');
  r := pg_temp.rechaza(pg_temp.pago('5'), 'Es de otro año');
  perform pg_temp.falla(format('select pg_temp.rechaza(%L, %L)', pg_temp.pago('5'), 'Otra vez'), 'PT409');
  assert r ->> 'motivo' = 'Es de otro año', r::text;
  assert pg_temp.causa('a4') = 'sin_pagar';
  perform pg_temp.falla(format('select pg_temp.confirma(%L, %L)', pg_temp.pago('5'), pg_temp.id('a4')), 'PT409');
  perform pg_temp.soy('a4');
  r := public.mi_pago();
  assert r ->> 'estado' = 'rechazado' and r ->> 'motivo' in ('Es de otro año', 'Esa moneda no') and r ? 'cobro', r::text;
  assert public.avisar_pago('FALSO00000005') = '{"estado": "rechazado", "motivo": "Es de otro año"}';
  -- El de otro, ya usado: no dice de quién.
  r := public.avisar_pago('FALSO00000001');
  assert r ->> 'estado' = 'rechazado' and r ->> 'motivo' like '%ya se usó%' and pg_temp.causa('a4') = 'sin_pagar', r::text;
end $$;

-- 7. Unir a mano y deshacer.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select pg_temp.une(%L, %L)', pg_temp.pago('6'), pg_temp.id('c1')), '22023');
  r := pg_temp.une(pg_temp.pago('6'), pg_temp.id('a4'));
  assert r ->> 'estado' = 'por_confirmar' and r #>> '{conductor,nombre}' = 'Pago a4' and pg_temp.causa('a4') is null, r::text;
  perform pg_temp.confirma(pg_temp.pago('6'), pg_temp.id('a4'));
  assert pg_temp.queda('a4') = '30 days', pg_temp.queda('a4')::text;
  -- Era de a2: a4 vuelve a como estaba y la transferencia se puede unir a otro.
  r := pg_temp.deshace(pg_temp.pago('6'), 'Me equivoqué');
  assert r ->> 'estado' = 'por_revisar' and r -> 'razones' = '["deshecho"]' and pg_temp.queda('a4') = '-10 days' and pg_temp.tipo('a4') = 'prueba', r::text;
  perform pg_temp.falla(format('select pg_temp.deshace(%L, %L)', pg_temp.pago('6'), 'Me equivoqué'), 'PT409');
  r := pg_temp.une(pg_temp.pago('6'), pg_temp.id('a2'));
  assert r -> 'razones' = '["doble"]' and pg_temp.causa('a4') = 'sin_pagar', r::text;
  perform pg_temp.confirma(pg_temp.pago('6'), pg_temp.id('a2'));
  assert pg_temp.queda('a2') = '60 days', pg_temp.queda('a2')::text;
  -- Con otro pago después, se quitan solo sus días.
  perform pg_temp.deshace(pg_temp.pago('3'), 'No era');
  assert pg_temp.queda('a2') = '50 days' and pg_temp.tipo('a2') = 'suscripcion', pg_temp.queda('a2')::text;
  assert jsonb_array_length(public.control_pagos(null, 0, pg_temp.id('a2')) -> 'filas') = 2;
end $$;

-- 8. Efectivo y a mano: con nota, una vez, y su número ya no vale para otro.
do $$
declare r jsonb; orden constant uuid := '28000000-0000-0000-0000-0000000000e1';
begin
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select public.control_registrar_pago(%L, %L, %L, 500, %L)', orden, pg_temp.id('a4'), 'efectivo', ''), '22023');
  perform pg_temp.falla(format('select public.control_registrar_pago(%L, %L, %L, 500, %L)', orden, pg_temp.id('a4'), 'transferencia', 'Nota'), '22023');
  perform pg_temp.falla(format('select public.control_registrar_pago(%L, %L, %L, 500, %L)', orden, pg_temp.id('c1'), 'efectivo', 'Nota'), 'PT409');
  perform pg_temp.falla(format('select public.control_registrar_pago(%L, %L, %L, 500, %L)', orden, pg_temp.id('ff'), 'efectivo', 'Nota'), 'PT404');
  r := public.control_registrar_pago(orden, pg_temp.id('a4'), 'manual', 500, 'Captura por WhatsApp', null, 'FALSO00000020');
  assert r ->> 'estado' = 'confirmado' and r ->> 'nota' = 'Captura por WhatsApp' and pg_temp.queda('a4') = '30 days', r::text;
  assert public.control_registrar_pago(orden, pg_temp.id('a4'), 'manual', 500, 'Captura por WhatsApp', null, 'FALSO00000020') = r and pg_temp.queda('a4') = '30 days';
  assert pg_temp.llega(pg_temp.sms('20', '59280004')) = 'confirmado Pago a4', 'su SMS llega después: ya contaba';
  perform pg_temp.falla(format('select public.control_registrar_pago(gen_random_uuid(), %L, %L, 500, %L, null, %L)', pg_temp.id('a2'), 'manual', 'Nota', 'FALSO00000020'), 'PT409');
  r := pg_temp.deshace(orden, 'No llegó');
  assert r ->> 'estado' = 'por_revisar' and r ->> 'medio' = 'transferencia' and pg_temp.queda('a4') = '-10 days', 'su dinero sí llegó: ' || r;
  perform pg_temp.rechaza(orden, 'No era suyo');
  r := public.control_registrar_pago(gen_random_uuid(), pg_temp.id('a4'), 'efectivo', 500, 'En mano');
  r := pg_temp.deshace((r ->> 'id')::uuid, 'No llegó');
  assert r ->> 'estado' = 'rechazado' and r ->> 'motivo' = 'No llegó' and pg_temp.queda('a4') = '-10 days', r::text;
end $$;

-- 9. Automático. Primero el aviso y después el SMS sin teléfono; y al revés.
do $$
declare r jsonb;
begin
  perform pg_temp.automatico(true);
  perform pg_temp.soy('a4');
  assert public.avisar_pago('FALSO00000030') ->> 'estado' = 'en_revision';
  assert pg_temp.llega(pg_temp.sms('30')) = 'confirmado Pago a4' and pg_temp.queda('a4') = '30 days', pg_temp.estado('30');
  perform pg_temp.soy('ad');
  r := public.control_ficha(pg_temp.id('a4'));
  assert r #>> '{cambios,0,por}' = 'servidor' and (public.control_pagos('confirmado', 0, pg_temp.id('a4')) #>> '{filas,0,cambios,0,por}') = 'servidor', r::text;
  perform pg_temp.soy('a5');
  assert pg_temp.llega(pg_temp.sms('31', '50008888')) = 'por_revisar sin_conductor';
  r := public.avisar_pago('FALSO00000031');
  assert r ->> 'estado' = 'confirmado' and r ? 'hasta' and pg_temp.queda('a5') = '33 days', r::text;
end $$;

-- 10. Lo dudoso no se confirma solo: teléfono de dos, número que dicen dos, el de otro conductor y demasiados números.
do $$
begin
  perform pg_temp.soy('a6');
  assert pg_temp.llega(pg_temp.sms('40', '59280005')) = 'por_revisar varios_conductores', pg_temp.estado('40');
  -- Uno de los dos dice el número, pero ese teléfono lo usó antes el otro.
  assert public.avisar_pago('FALSO00000040') ->> 'estado' = 'en_revision';
  assert pg_temp.estado('40') like 'por_revisar a6%telefono_de_otro%', pg_temp.estado('40');
  -- El teléfono es de a1 y el número lo dice a6.
  assert public.avisar_pago('FALSO00000041') = '{"estado": "en_revision"}';
  assert pg_temp.llega(pg_temp.sms('41', '59280001')) like 'por_revisar Pago a1 varios_conductores%';
  assert pg_temp.causa('a1') is null;
  -- Lo dicen dos antes de que llegue.
  perform public.avisar_pago('FALSO00000042');
  perform pg_temp.soy('a3');
  perform public.avisar_pago('FALSO00000042');
  assert pg_temp.llega(pg_temp.sms('42')) = 'por_revisar varios_conductores', pg_temp.estado('42');
  perform pg_temp.soy('ad');
  assert jsonb_array_length((select f -> 'tambien' from jsonb_array_elements(public.control_pagos('por_revisar') -> 'filas') f
                             where f ->> 'numero' = 'FALSO00000042')) = 2;
  perform pg_temp.soy('a6');
  perform public.avisar_pago('FALSO00000043');
  perform public.avisar_pago('FALSO00000044');
  perform public.avisar_pago('FALSO00000044');
  perform pg_temp.falla($q$select public.avisar_pago('FALSO00000045')$q$, 'PT409');
  assert pg_temp.llega(pg_temp.sms('44')) like '%muchos_numeros%', pg_temp.estado('44');
  assert pg_temp.queda('a6') = '3 days', 'nada se confirmó';
end $$;

-- 11. Bloqueado: se queda bloqueado y lo mira alguien. En pausa por no usarla: pagar la quita.
reset role;
update public.licencias set hasta = now() - interval '10 days', tipo = 'prueba', estado = 'desactivada', causa = 'sin_uso', motivo_desactivacion = 'No la usa' where usuario_id = pg_temp.id('a4');
update public.licencias set estado = 'desactivada', causa = 'bloqueado', motivo_desactivacion = 'Quejas' where usuario_id = pg_temp.id('a5');
delete from public.pagos where usuario_id in (pg_temp.id('a4'), pg_temp.id('a5'));
set local role authenticated;
do $$
begin
  perform pg_temp.soy('a4');
  assert pg_temp.llega(pg_temp.sms('50', '59280004')) = 'confirmado Pago a4' and pg_temp.causa('a4') is null and pg_temp.queda('a4') = '30 days', pg_temp.estado('50');
  perform pg_temp.soy('a5');
  assert not public.mi_pago(true) ? 'cobro';
  perform public.avisar_pago('FALSO00000051');
  assert pg_temp.llega(pg_temp.sms('51')) like 'por_revisar Pago a5 bloqueado%' and pg_temp.causa('a5') = 'bloqueado', pg_temp.estado('51');
end $$;

-- 12. Dos con el mismo importe a la vez: cada uno, el suyo. Y lo que ya cuadraba se confirma al encender el automático.
reset role;
update public.licencias set hasta = now() - interval '10 days', tipo = 'prueba' where usuario_id in (pg_temp.id('a3'), pg_temp.id('a4'));
delete from public.pagos where usuario_id in (pg_temp.id('a3'), pg_temp.id('a4'));
do $$
begin
  update public.ajustes set pago_automatico = false where unica;
  assert pg_temp.llega(jsonb_build_array(pg_temp.sms('60', '59280004'), pg_temp.sms('61', '59280003'))) = 'por_confirmar Pago a4, por_confirmar Pago a3';
  perform public.confirmar_pendientes();
  assert pg_temp.queda('a3') = '-10 days', pg_temp.queda('a3')::text;
  update public.ajustes set pago_automatico = true where unica;
  perform public.confirmar_pendientes();
  assert pg_temp.queda('a3') = '30 days' and pg_temp.queda('a4') = '30 days';
  assert (select count(*) from cron.job where jobname in ('confirmar-pendientes', 'olvidar-pagos')) = 2;
end $$;

-- 13. En el margen, desde que venció. Gratis para todos: no hay nada que pagar.
update public.licencias set hasta = now() - interval '2 days' where usuario_id = pg_temp.id('a3');
delete from public.pagos where usuario_id = pg_temp.id('a3');
do $$
begin
  assert pg_temp.causa('a3') is null and pg_temp.llega(pg_temp.sms('70', '59280003')) = 'confirmado Pago a3';
  assert pg_temp.queda('a3') = '28 days', pg_temp.queda('a3')::text;
  update public.ajustes set cobro_desde = null where unica;
  perform pg_temp.soy('a3');
  assert (public.mi_pago(true) ->> 'gratis')::boolean and not public.mi_pago(true) ?| array['cobro', 'debe', 'plan'], public.mi_pago(true)::text;
  perform pg_temp.falla('select public.avisar_pago()', 'PT412');
  assert pg_temp.llega(pg_temp.sms('71', '59280002')) like 'por_revisar Pago a2 gratis%';
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select pg_temp.confirma(%L, %L)', pg_temp.pago('71'), pg_temp.id('a2')), 'PT412');
end $$;

-- 14. Borrar la cuenta: queda el dinero, sin nada de la persona. Lo mismo a los 5 años; el número sigue usado.
do $$
declare g public.pagos;
begin
  delete from auth.users where id = pg_temp.id('a3');
  select * into g from public.pagos where numero = 'FALSO00000070';
  assert g.estado = 'confirmado' and g.importe = 500 and num_nonnulls(g.usuario_id, g.telefono, g.nota, g.motivo) = 0, g::text;
  assert not exists (select 1 from public.avisos_pago where usuario_id = pg_temp.id('a3'));
  update public.pagos set recibido_en = now() - interval '5 years 1 day' where numero = 'FALSO00000060';
  perform public.olvidar_pagos();
  assert (select usuario_id is not null from public.pagos where numero = 'FALSO00000060'), 'lo que pagó aún no ha acabado';
  update public.pagos set hasta_despues = now() where numero = 'FALSO00000060';
  update public.pagos set recibido_en = now() - interval '91 days' where numero in ('FALSO00000071', 'FALSO00000042');
  insert into public.pagos (id, medio, estado, importe, moneda, numero, telefono, fecha, recibido_en)
  values (gen_random_uuid(), 'transferencia', 'por_revisar', 5, 'CUP', 'FALSO00000080', '50007777', '2020-01-01', now() - interval '91 days');
  perform public.olvidar_pagos();
  select * into g from public.pagos where numero = 'FALSO00000060';
  assert num_nonnulls(g.usuario_id, g.telefono) = 0 and not exists (select 1 from public.pagos_cambios c where c.pago_id = g.id), g::text;
  assert (select telefono is null from public.pagos where numero = 'FALSO00000080') and (select telefono is not null from public.pagos where numero = 'FALSO00000071');
end $$;

rollback;
\echo '✔ 28_pagos'
