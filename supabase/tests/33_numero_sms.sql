-- Pruebas de «comprobar el número por SMS» (P7). Números inventados. «Hoy» no se mueve: se mueven las fechas guardadas.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000330' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated',
    'email', 'prueba-0330-' || quien || '@prueba.test')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;
create function pg_temp.falla(orden text, codigo text, detalle text default null) returns void language plpgsql as $$
declare hubo text; dijo text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, dijo = pg_exception_detail;
  end;
  assert hubo is not distinct from codigo and (detalle is null or dijo = detalle),
    format('esperaba %s %s y hubo %s %s en: %s', codigo, detalle, hubo, dijo, orden);
end $$;
insert into auth.users (id, email) select pg_temp.id(s), 'prueba-0330-' || s || '@prueba.test'
from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'a7', 'a8', 'c1', 'ad']) s;
insert into public.perfiles (id, nombre, ciudad) select pg_temp.id(s), 'Numera ' || s, 'Numerolandia'
from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'a7', 'a8', 'c1', 'ad']) s;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (gen_random_uuid(), 'Normal', 500, 30, true) on conflict do nothing;
update privado.datos_cobro set tarjeta = '0000111122223333', telefono = '50000000';
update public.ajustes set comprobar_numero_sms = false, cobro_desde = now() - interval '10 days', dias_prueba = 30, dias_margen = 5,
  dias_aviso_previo = 15, dias_aviso = '{7,3,1}', minimo_nuevo = 5, minimo_mes = 5, pago_automatico = false, version_minima = null;

create function pg_temp.lic(quien text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.abrir_app('numero-telefono-' || quien) -> 'licencia';
end $$;
-- Abre la app por primera vez y se registra como conductor.
create function pg_temp.entra(quien text, telefono text) returns void language plpgsql as $$
begin
  perform pg_temp.lic(quien);
  update public.licencias set desde = now() - interval '1 minute' where usuario_id = pg_temp.id(quien);
  perform public.completar_registro('conductor', telefono, true, 'Suzuki', 'P933' || right(quien, 1) || '00', 'Roja', 'moto', 1);
end $$;
-- Como la app: con el papel de cualquiera que ha entrado.
create function pg_temp.pide(quien text) returns text language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy(quien);
  set local role authenticated;
  r := public.pedir_codigo_numero();
  reset role;
  assert r ->> 'texto' ~ '^SVM \d{8}$', r::text;
  return right(r ->> 'texto', 8);
end $$;
create function pg_temp.numero(quien text) returns text language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.mi_numero() ->> 'estado';
end $$;
create function pg_temp.llega(telefono text, codigo text, hace integer default 0, al_dia boolean default false) returns text language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy('ad');
  set local role authenticated;
  r := public.control_recibir_numeros(jsonb_build_array(jsonb_build_object('id', gen_random_uuid(), 'telefono', telefono, 'codigo', codigo, 'hace_s', hace)), al_dia);
  reset role;
  return coalesce(r #>> '{filas,0,estado}', r ->> 'estado');
end $$;
create function pg_temp.al_dia() returns void language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  assert public.control_recibir_numeros('[]', true) = '{"filas": []}';
end $$;
create function pg_temp.causa(quien text) returns text language sql as $$ select causa from public.situacion_licencia(pg_temp.id(quien)) $$;
create function pg_temp.quedan(quien text) returns interval language sql as $$ select hasta - now() from public.licencias where usuario_id = pg_temp.id(quien) $$;
create function pg_temp.pendientes(quien text) returns text language sql as $$
  select coalesce(string_agg(tipo, ',' order by tipo), '') from public.revisiones where usuario_id = pg_temp.id(quien) and resuelta_en is null and tipo <> 'chapa_repetida';
$$;
create function pg_temp.decide(quien text, que text) returns void language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  perform public.control_resolver_revision(r.id, que) from public.revisiones r
  where r.usuario_id = pg_temp.id(quien) and r.resuelta_en is null and r.tipo <> 'chapa_repetida' limit 1;
end $$;
create function pg_temp.vence_plazo(quien text) returns void language sql as $$
  update public.licencias set comprobar_antes = now() - interval '1 minute' where usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.poner(encendido boolean) returns void language plpgsql as $$
begin
  perform pg_temp.soy('ad');
  assert (public.control_cambiar_ajustes(jsonb_build_object('comprobar_numero_sms', encendido)) ->> 'comprobar_numero_sms')::boolean = encendido;
end $$;

-- 1. Apagado: nada cambia, todas contestan «apagado», y nadie que no deba las usa.
do $$
declare r jsonb;
begin
  perform pg_temp.entra('a1', '+53 5 933 0001');
  r := public.abrir_app('numero-telefono-a1');
  assert not r ? 'numero' and r -> 'licencia' = '{"estado": "activa", "tipo": "prueba", "dias_restantes": 30, "este_telefono": true}', r::text;
  assert public.mi_numero() = '{"estado": "apagado"}' and public.pedir_codigo_numero() = '{"estado": "apagado"}';
  assert not exists (select 1 from privado.codigos_numero where usuario_id = pg_temp.id('a1'));
  assert (select comprobar_antes is null from public.licencias where usuario_id = pg_temp.id('a1'));
  perform pg_temp.falla($q$select public.control_recibir_numeros('[]')$q$, '42501');
  assert pg_temp.llega('59330001', '12345678', 0, true) = 'apagado';
  assert (select leido_hasta is null from privado.lectura_numeros), 'ni se apunta que leyó';
  assert not public.control_ficha(pg_temp.id('a1')) ? 'numero_comprobado';
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.falla('select public.mi_numero()', '42501');
  perform pg_temp.falla('select public.pedir_codigo_numero()', '42501');
  -- a2, repetido: como siempre, en pausa hasta que se revise.
  perform pg_temp.entra('a2', '5933 0001');
  assert pg_temp.causa('a2') = 'numero_repetido' and pg_temp.pendientes('a2') = 'telefono_repetido', pg_temp.causa('a2');
end $$;
set local role authenticated;
do $$ begin
  perform pg_temp.falla('select * from privado.codigos_numero', '42501');
  perform pg_temp.falla('select public.revisar_numeros()', '42501');
  perform pg_temp.falla($q$select privado.recibir_numero('1', '2', now())$q$, '42501');
end $$;
reset role;

-- 2. Encender: hace falta el teléfono de los datos de cobro, y ya no se puede quitar. A los que estaban no les pasa nada.
do $$
declare antes jsonb;
begin
  perform pg_temp.soy('ad');
  update public.ajustes set cobro_desde = null;
  update privado.datos_cobro set telefono = null;
  perform pg_temp.falla($q$select public.control_cambiar_ajustes('{"comprobar_numero_sms": true}')$q$, 'PT409', 'falta_dato_cobro');
  update privado.datos_cobro set telefono = '50000000';
  perform pg_temp.poner(true);
  perform pg_temp.falla($q$select public.control_datos_cobro('{"telefono": null}')$q$, 'PT409');
  perform public.control_datos_cobro('{"telefono": "50000001"}');
  update public.ajustes set cobro_desde = now() - interval '10 days';
  perform pg_temp.al_dia();
  perform public.revisar_numeros();
  assert pg_temp.causa('a1') is null and pg_temp.pendientes('a1') = '' and pg_temp.quedan('a1') = '30 days';
  perform pg_temp.soy('a1');
  assert public.abrir_app('numero-telefono-a1') -> 'numero' = '{"estado": "sin_comprobar"}', 'se le ofrece, sin plazo';
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select public.mi_numero()', '23514');
  assert not public.abrir_app('numero-telefono-c1') ? 'numero', 'al cliente, nada';
end $$;

-- 3. El recorrido. El nuevo trabaja desde el primer momento, con su prueba entera; manda el SMS y ya está.
do $$
declare r jsonb; cod text;
begin
  perform pg_temp.entra('a3', '+53 5 933 0003');
  r := public.abrir_app('numero-telefono-a3');
  assert r #>> '{licencia,estado}' = 'activa' and r #>> '{licencia,dias_restantes}' = '30' and not r -> 'licencia' ? 'pagar_antes'
    and r #>> '{numero,estado}' = 'sin_comprobar' and (r #>> '{numero,antes}')::timestamptz = date_trunc('second', now() + interval '5 days'), r::text;
  cod := pg_temp.pide('a3');
  assert pg_temp.pide('a3') = cod, 'pedirlo otra vez da el mismo';
  r := public.mi_numero();
  assert r ->> 'estado' = 'esperando' and r ->> 'enviar_a' = '50000001' and (r ->> 'caduca')::timestamptz > now() + interval '6 days', r::text;

  -- Lo que no vale, no hace nada. El código de otro o uno al azar no comprueba a quien lo manda.
  assert pg_temp.llega('+5359330003', '1234') = 'no_vale' and pg_temp.llega('PAGOxMOVIL', cod) = 'no_vale';
  assert pg_temp.llega('+5359330003', lpad(((cod::int + 1) % 100000000)::text, 8, '0')) = 'no_coincide';
  assert pg_temp.llega('+5359330001', cod) = 'otro_numero' and pg_temp.numero('a3') = 'otro_numero' and pg_temp.numero('a1') = 'sin_comprobar';
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format($q$select public.control_recibir_numeros('[{"id": "x", "telefono": "59330003", "codigo": "%s", "hace_s": 1, "texto": "hola"}]')$q$, cod), '22023');
  perform pg_temp.falla($q$select public.control_recibir_numeros('{}')$q$, '22023');
  perform pg_temp.falla($q$select public.control_recibir_numeros((select jsonb_agg('{}'::jsonb) from generate_series(1, 51)))$q$, '22023');

  -- Desde el suyo, aunque antes llegara desde otro. Repetido, igual.
  assert pg_temp.llega('+5359330003', cod, 3600) = 'comprobado' and pg_temp.llega('59330003', cod) = 'comprobado';
  assert pg_temp.numero('a3') = 'comprobado' and not public.abrir_app('numero-telefono-a3') ? 'numero' and pg_temp.quedan('a3') = '30 days';
  perform pg_temp.soy('ad');
  assert public.control_ficha(pg_temp.id('a3')) -> 'numero_comprobado' = 'true';
  assert not exists (select 1 from public.licencias_cambios c where c.usuario_id = pg_temp.id('a3') and c.correo like '%ad@%'), 'no lo hizo el administrador';
end $$;

-- 4. Cambiar de número quita la marca, y el mensaje de antes no la devuelve. Escribirlo de otra forma no es cambiarlo.
do $$
declare cod text := (select codigo from privado.codigos_numero where usuario_id = pg_temp.id('a3') and estado = 'comprobado'); viejo text;
begin
  update public.perfiles set telefono = '5933 0003' where id = pg_temp.id('a3');
  assert pg_temp.numero('a3') = 'comprobado' and (select comprobar_antes is null from public.licencias where usuario_id = pg_temp.id('a3'));
  update public.perfiles set telefono = '+53 5 933 0033' where id = pg_temp.id('a3');
  assert pg_temp.numero('a3') = 'sin_comprobar'
    and (select comprobar_antes = now() + interval '5 days' from public.licencias where usuario_id = pg_temp.id('a3'));
  viejo := pg_temp.pide('a3');
  -- Otro cambio no da más días, y el código del número anterior deja de valer.
  update public.licencias set comprobar_antes = now() + interval '1 day' where usuario_id = pg_temp.id('a3');
  update public.perfiles set telefono = '+53 5 933 0003' where id = pg_temp.id('a3');
  assert (select comprobar_antes = now() + interval '1 day' from public.licencias where usuario_id = pg_temp.id('a3'));
  assert pg_temp.llega('59330033', viejo) = 'caducado' and pg_temp.llega('59330003', cod) = 'comprobado' and pg_temp.numero('a3') = 'sin_comprobar';
  assert pg_temp.llega('59330003', pg_temp.pide('a3')) = 'comprobado' and pg_temp.numero('a3') = 'comprobado';
end $$;

-- 5. Caducidad y tope. Un mensaje leído tarde vale si llegó a tiempo, aunque mientras pidiera otro código.
do $$
declare cod text; n integer;
begin
  cod := pg_temp.pide('a1');
  update privado.codigos_numero set creado_en = now() - interval '9 days', caduca_en = now() - interval '2 days' where codigo = cod;
  assert pg_temp.numero('a1') = 'sin_comprobar' and pg_temp.pide('a1') <> cod;
  assert pg_temp.llega('59330001', cod, 86400) = 'caducado' and pg_temp.llega('59330001', cod, 3 * 86400) = 'comprobado' and pg_temp.numero('a1') = 'comprobado';
  perform pg_temp.entra('a4', '+53 5 933 0004');
  for n in 1..5 loop
    perform pg_temp.pide('a4');
    update privado.codigos_numero set caduca_en = now() where usuario_id = pg_temp.id('a4');
  end loop;
  perform pg_temp.falla('select public.pedir_codigo_numero()', 'PT409');
  update privado.codigos_numero set creado_en = now() - interval '31 days' where usuario_id = pg_temp.id('a4');
  perform public.revisar_numeros();
  assert not exists (select 1 from privado.codigos_numero where usuario_id = pg_temp.id('a4')), 'se olvidan a los 30 días';
end $$;

-- 6. Acaba el plazo. Si el teléfono de quien cobra no ha leído después, sigue trabajando. Si leyó, en pausa y «Por revisar».
do $$
declare l jsonb; cod text := pg_temp.pide('a4');
begin
  update privado.lectura_numeros set leido_hasta = now() - interval '1 hour';
  assert public.mi_numero() -> 'sin_leer' = 'true';
  perform pg_temp.vence_plazo('a4');
  perform public.revisar_numeros();
  assert pg_temp.causa('a4') is null and pg_temp.pendientes('a4') = '', 'apagado o sin internet: no para nadie';
  perform pg_temp.al_dia();
  perform public.revisar_numeros(), public.revisar_numeros();
  l := pg_temp.lic('a4');
  assert l ->> 'causa' = 'numero_sin_comprobar' and l ->> 'motivo' is not null and l ->> 'estado' = 'desactivada' and pg_temp.pendientes('a4') = 'telefono_sin_comprobar', l::text;
  assert not public.mi_numero() ? 'sin_leer';
  perform pg_temp.soy('ad');
  assert (select x.otros = '[]' and x.en_pausa from public.control_por_revisar() x where x.usuario_id = pg_temp.id('a4'));
  assert public.control_conductores('{"causa": "numero_sin_comprobar", "ciudad": "Numerolandia"}') #>> '{filas,0,nombre}' = 'Numera a4';
  -- Aunque tarde, el SMS lo arregla en el momento y conserva su prueba.
  assert pg_temp.llega('59330004', cod) = 'comprobado' and pg_temp.causa('a4') is null and pg_temp.pendientes('a4') = '' and pg_temp.quedan('a4') = '30 days';
  -- El mismo lote trae el mensaje y dice que está al día: no llega a parar.
  perform pg_temp.entra('a5', '+53 5 933 0005');
  cod := pg_temp.pide('a5');
  perform pg_temp.vence_plazo('a5');
  assert pg_temp.llega('59330005', cod, 60, true) = 'comprobado' and pg_temp.causa('a5') is null;
end $$;

-- 7. El que esperaba la revisión solo por el número, que otro escribió sin comprobarlo, tiene su prueba al comprobarlo.
do $$
begin
  -- a1 ya lo comprobó: el número es de a1. a2 va a «Por revisar» aunque mande el SMS.
  assert pg_temp.llega('59330001', pg_temp.pide('a2')) = 'por_revisar' and pg_temp.numero('a2') = 'en_revision' and pg_temp.causa('a2') = 'numero_repetido';
  assert pg_temp.numero('a1') = 'comprobado' and public.pedir_codigo_numero() ->> 'estado' = 'comprobado';
  -- Se lo da un administrador: la marca pasa a a2.
  perform pg_temp.decide('a2', 'dar_prueba');
  assert pg_temp.causa('a2') is null and pg_temp.quedan('a2') = '30 days' and pg_temp.numero('a2') = 'comprobado' and pg_temp.numero('a1') <> 'comprobado';
  assert pg_temp.causa('a1') is null, 'a a1 no se le para';

  -- a6 entró con el ajuste apagado y un número que a7 solo escribió.
  perform pg_temp.poner(false);
  perform pg_temp.entra('a7', '+53 5 933 0007');
  perform pg_temp.entra('a6', '+53 5 933 0007');
  assert pg_temp.causa('a6') = 'numero_repetido';
  perform pg_temp.poner(true);
  assert pg_temp.causa('a6') = 'numero_repetido' and pg_temp.causa('a7') is null;
  assert pg_temp.llega('59330007', pg_temp.pide('a6')) = 'comprobado' and pg_temp.causa('a6') is null and pg_temp.quedan('a6') = '30 days' and pg_temp.pendientes('a6') = '';
  assert (select decision = 'comprobado' and resuelta_por is null from public.revisiones where usuario_id = pg_temp.id('a6') and tipo = 'telefono_repetido');
  -- Hay otro motivo: el aparato. Se comprueba el número, pero la prueba la decide un administrador.
  perform pg_temp.soy('a8');
  perform public.abrir_app('numero-telefono-a6');
  update public.licencias set desde = now() - interval '1 minute' where usuario_id = pg_temp.id('a8');
  perform public.completar_registro('conductor', '+53 5 933 0008', true, 'Suzuki', 'P933800', 'Roja', 'moto', 1);
  assert pg_temp.causa('a8') = 'numero_repetido';
  assert pg_temp.llega('59330008', pg_temp.pide('a8')) = 'comprobado' and pg_temp.causa('a8') = 'numero_repetido' and pg_temp.pendientes('a8') = 'instalacion_repetida';
end $$;

-- 8. La prueba no se repite: el número comprobado se recuerda aunque se borre la cuenta. Y «sin prueba» deja sin ella a quien no lo comprobó.
delete from auth.users where id = pg_temp.id('a5');
do $$
declare r jsonb;
begin
  insert into auth.users (id, email) values (pg_temp.id('a5'), 'prueba-0330-a5@prueba.test');
  insert into public.perfiles (id, nombre, ciudad) values (pg_temp.id('a5'), 'Numera a5', 'Numerolandia');
  perform pg_temp.entra('a5', '+53 5 933 0005');
  assert pg_temp.causa('a5') = 'numero_repetido' and pg_temp.llega('59330005', pg_temp.pide('a5')) = 'por_revisar' and pg_temp.causa('a5') = 'numero_repetido';
  perform pg_temp.decide('a5', 'sin_prueba');
  assert pg_temp.causa('a5') = 'sin_pagar' and pg_temp.numero('a5') = 'de_otra_cuenta';

  -- Un número nuevo que nadie ha usado, y no lo comprueba.
  delete from auth.users where id = pg_temp.id('a4');
  insert into auth.users (id, email) values (pg_temp.id('a4'), 'prueba-0330-a4@prueba.test');
  insert into public.perfiles (id, nombre, ciudad) values (pg_temp.id('a4'), 'Numera a4', 'Numerolandia');
  perform pg_temp.entra('a4', '+53 5 933 0044');
  perform pg_temp.vence_plazo('a4'), pg_temp.al_dia();
  perform public.revisar_numeros();
  perform pg_temp.decide('a4', 'sin_prueba');
  assert pg_temp.causa('a4') = 'sin_pagar', pg_temp.causa('a4');
  assert pg_temp.llega('59330044', pg_temp.pide('a4')) = 'comprobado' and pg_temp.causa('a4') = 'sin_pagar', 'lo decidido se queda';
end $$;

-- 9. Pagos: comprobado, ni «telefono_nuevo» ni «telefono_de_otro». Los que esperaban se vuelven a mirar. Apagado, como antes.
do $$
declare p uuid := md5('numero1')::uuid;
begin
  perform pg_temp.soy('ad');
  -- Un número que a7 escribió primero y que es de a1.
  update public.perfiles set telefono = '+53 5 933 0077' where id = pg_temp.id('a7');
  update public.perfiles set telefono = '+53 5 933 0078' where id = pg_temp.id('a7');
  update public.perfiles set telefono = '+53 5 933 0077' where id = pg_temp.id('a1');
  perform pg_temp.soy('ad');
  perform public.control_recibir_sms(jsonb_build_array(jsonb_build_object('id', p, 'numero', 'FALSO33000001', 'importe', 500,
    'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333', 'telefono', '59330077')));
  assert (select razones @> '{telefono_nuevo,telefono_de_otro}' and usuario_id = pg_temp.id('a1') from public.pagos where id = p), (select razones::text from public.pagos where id = p);
  assert pg_temp.llega('59330077', pg_temp.pide('a1')) = 'comprobado';
  assert (select not razones && '{telefono_nuevo,telefono_de_otro}' from public.pagos where id = p), (select razones::text from public.pagos where id = p);
  perform pg_temp.poner(false);
  perform public.contrastar_pago(p);
  assert (select razones @> '{telefono_nuevo,telefono_de_otro}' from public.pagos where id = p), 'apagado, la marca no cuenta';
end $$;

-- 10. Apagar suelta a quien estaba parado por esto, y volver a encender no le para de golpe.
do $$
begin
  perform pg_temp.poner(true);
  update public.licencias set sin_prueba = false, hasta = now() + interval '30 days' where usuario_id = pg_temp.id('a4');
  update public.perfiles set telefono = '+53 5 933 0045' where id = pg_temp.id('a4');
  perform pg_temp.vence_plazo('a4'), pg_temp.al_dia();
  perform public.revisar_numeros();
  assert pg_temp.causa('a4') = 'numero_sin_comprobar' and pg_temp.pendientes('a4') = 'telefono_sin_comprobar', concat(pg_temp.causa('a4'), ' ', pg_temp.pendientes('a4'));
  perform pg_temp.poner(false);
  assert pg_temp.causa('a4') is null and pg_temp.pendientes('a4') = '';
  perform pg_temp.poner(true);
  perform pg_temp.al_dia();
  assert pg_temp.causa('a4') is null;
  -- Quien paga no tiene que comprobar nada; y si se quita la fecha de cobro, nadie.
  update public.licencias set comprobar_antes = now() - interval '1 day' where usuario_id = pg_temp.id('a4');
  assert pg_temp.causa('a4') = 'numero_sin_comprobar';
  update public.licencias set tipo = 'suscripcion' where usuario_id = pg_temp.id('a4');
  assert pg_temp.causa('a4') is null;
  update public.licencias set tipo = 'prueba' where usuario_id = pg_temp.id('a4');
  update public.ajustes set cobro_desde = null;
  assert pg_temp.causa('a4') is null;
end $$;

rollback;
\echo '✔ 33_numero_sms'
