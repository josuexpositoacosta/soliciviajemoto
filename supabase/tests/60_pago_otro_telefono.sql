-- Pruebas de terminar el pago desde otro teléfono (8B16): se ve lo empezado en el otro, es un solo pago y la cuenta no se mueve de teléfono.
-- «uno» es el teléfono de la cuenta y «dos», el otro. Tarjetas, teléfonos y números inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000600' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0600-' || quien || '@prueba.test')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;
-- a1 conductor · ad administrador
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0600-' || s || '@prueba.test', case when s = 'ad' then '{"rol": "admin"}' else '{}' end::jsonb from unnest(array['a1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible) values
  (pg_temp.id('a1'), 'Dos teléfonos', 'conductor', 'Dosfonolandia', '+53 5 960 0001', true),
  (pg_temp.id('ad'), 'Admin', 'cliente', 'Dosfonolandia', null, false);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values (pg_temp.id('a1'), 'moto', 'Suzuki', 'P960001', 'Roja');
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('60000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
\ir _tarjeta.sql
update public.funciones set valores = '{}' where clave = 'pago';
update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30, dias_aviso_previo = 15,
  dias_aviso = '{7,3,1}', pago_automatico = false, pago_automatico_max = null, version_minima = null, comprobar_numero_sms = false where unica;

-- Un id del teléfono, y un número de transacción.
create function pg_temp.t(n text) returns uuid language sql as $$ select md5('0600' || n)::uuid $$;
create function pg_temp.num(n text) returns text language sql as $$ select 'FALSO60' || lpad(n, 6, '0') $$;
create function pg_temp.vence_en(cuanto interval) returns void language sql security definer as $$
  delete from privado.esperas_pago where usuario_id = pg_temp.id('a1');
  delete from public.pagos where usuario_id = pg_temp.id('a1');
  delete from public.avisos_pago where usuario_id = pg_temp.id('a1');
  delete from public.pagos_esperados where usuario_id = pg_temp.id('a1');
  update public.licencias set desde = now() - interval '200 days', conductor_desde = now() - interval '50 days', hasta = now() + cuanto, sin_prueba = false
  where usuario_id = pg_temp.id('a1');
$$;
create function pg_temp.lista() returns text language sql security definer as $$
  select coalesce(string_agg(concat_ws(' ', estado, ltrim(substr(numero, 8), '0')), ', ' order by n), 'nada') from privado.esperas_pago where usuario_id = pg_temp.id('a1') $$;
create function pg_temp.licencia() returns jsonb language sql security definer as $$ select to_jsonb(l) from public.licencias l where l.usuario_id = pg_temp.id('a1') $$;
create function pg_temp.en_uso() returns text language sql security definer as $$
  select d.instalacion_id from public.licencias l join public.dispositivos d on d.id = l.dispositivo_id where l.usuario_id = pg_temp.id('a1') $$;
create function pg_temp.mira(telefono text) returns jsonb language sql as $$ select to_jsonb(v) from public.verificar_licencia('otrofono-' || telefono) v $$;
create function pg_temp.marca(p uuid) returns timestamptz language sql security definer as $$ select cambiada_en from public.pagos where id = p $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;
select pg_temp.soy('a1');
select public.abrir_app('otrofono-uno', 'Redmi', '0.4.0') \g /dev/null

-- 1. El otro teléfono abre la cuenta: sabe que hay que pagar, y no se la lleva.
do $$
declare r jsonb;
begin
  perform pg_temp.vence_en('-2 days');
  r := public.abrir_app('otrofono-dos', 'Samsung', '0.4.0') -> 'licencia';
  assert r ->> 'estado' = 'activa' and not (r ->> 'este_telefono')::boolean and r ? 'pagar_antes' and not r ? 'espera', r::text;
  assert pg_temp.en_uso() = 'otrofono-uno' and (pg_temp.mira('uno') ->> 'este_telefono')::boolean;
end $$;

-- 2. Empezado en uno y terminado en el otro: un solo pago, conteste quien conteste y se repita lo que se repita.
do $$
declare r jsonb; antes jsonb := pg_temp.licencia();
begin
  perform public.mi_pago(false, pg_temp.t('uno'));
  assert pg_temp.mira('dos') -> 'espera' = '{"estado": "empezado"}', pg_temp.mira('dos')::text;
  r := public.mi_pago(false, pg_temp.t('dos'));
  assert (r #>> '{avisos,0,id}')::uuid = pg_temp.t('uno') and r ? 'cobro' and pg_temp.lista() = 'empezado', r::text;
  r := public.avisar_pago(null, pg_temp.t('dos'), 'si', null, (r ->> 'deuda')::uuid);
  assert r ->> 'espera' = 'esperando' and (r ->> 'id')::uuid = pg_temp.t('uno'), r::text;
  -- Se cortó antes de que llegara la respuesta y lo repite; el primero también lo dice.
  assert public.avisar_pago(null, pg_temp.t('dos'), 'si') = r;
  assert public.avisar_pago(null, pg_temp.t('uno'), 'si') ->> 'aviso' = r ->> 'aviso' and pg_temp.lista() = 'esperando', pg_temp.lista();
  -- Un «no» del que no sabía que el otro pagó no borra nada.
  assert public.avisar_pago(null, pg_temp.t('uno'), 'no') ->> 'estado' = 'en_revision' and pg_temp.lista() = 'esperando';
  -- Ya no se le enseña a dónde pagar, en ninguno.
  assert not public.mi_pago(false, pg_temp.t('uno')) ? 'cobro' and not public.mi_pago(false, pg_temp.t('dos')) ? 'cobro';
  assert pg_temp.licencia() = antes and pg_temp.en_uso() = 'otrofono-uno', 'pagar no toca la licencia ni la pasa de teléfono';
  assert (pg_temp.mira('uno') ->> 'este_telefono')::boolean and not (pg_temp.mira('dos') ->> 'este_telefono')::boolean;
end $$;

-- 3. El otro teléfono estaba sin internet y nunca vio el pago: su número completa el aviso que ya había. Uno distinto con su deuda dicha, no.
do $$
declare r jsonb; deuda uuid;
begin
  r := public.avisar_pago(pg_temp.num('1'), pg_temp.t('tres'), 'si', 'escrito');
  assert (r ->> 'id')::uuid = pg_temp.t('uno') and pg_temp.lista() = 'esperando 1', pg_temp.lista();
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('tres'), 'si', 'escrito');
  assert pg_temp.lista() = 'esperando 1', 'repetido';
  -- Con número ya puesto, otro número es otro pago: no lo pisa.
  perform public.avisar_pago(pg_temp.num('2'), pg_temp.t('cuatro'), 'si', 'escrito');
  assert pg_temp.lista() = 'esperando 1, esperando 2', pg_temp.lista();

  perform pg_temp.vence_en('-2 days');
  deuda := (public.mi_pago(false, pg_temp.t('uno')) ->> 'deuda')::uuid;
  perform public.avisar_pago(null, pg_temp.t('uno'), 'si', null, deuda);
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('dos'), 'si', null, deuda);
  assert pg_temp.lista() = 'esperando, esperando 1', 'quien dice la deuda, como siempre: ' || pg_temp.lista();
end $$;

-- 4. «No» en uno antes de que el otro mande su «sí» guardado: el «sí» llega igual.
do $$
declare r jsonb;
begin
  perform pg_temp.vence_en('-2 days');
  perform public.mi_pago(false, pg_temp.t('uno'));
  r := public.mi_pago(false, pg_temp.t('dos'));
  assert public.avisar_pago(null, pg_temp.t('uno'), 'no') ->> 'estado' = 'cerrado' and pg_temp.lista() = 'nada';
  perform public.mi_pago(false, pg_temp.t('cinco'));
  perform public.avisar_pago(pg_temp.num('1'), pg_temp.t('uno'), 'si', 'sms', (r ->> 'deuda')::uuid);
  assert pg_temp.lista() = 'esperando 1', pg_temp.lista();
end $$;

-- 5. Se confirma: una vez y un periodo, los dos lo saben, y la cuenta sigue en su teléfono.
do $$
declare p uuid := md5('sms601')::uuid; vez text;
begin
  perform pg_temp.soy('ad');
  perform public.control_recibir_sms(jsonb_build_array(jsonb_build_object('id', p, 'numero', pg_temp.num('1'), 'importe', 500,
    'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333')));
  perform public.control_confirmar_pago(p, pg_temp.id('a1'), pg_temp.marca(p));
  perform pg_temp.soy('a1');
  foreach vez in array array['uno', 'cinco'] loop
    assert public.avisar_pago(pg_temp.num('1'), pg_temp.t(vez), 'si') ->> 'estado' = 'confirmado', vez;
  end loop;
  assert pg_temp.lista() = 'confirmado 1' and jsonb_array_length(public.mi_pago() -> 'historial') = 1, pg_temp.lista();
  assert pg_temp.mira('dos') ->> 'espera' is null and pg_temp.mira('dos') ->> 'pagar_antes' is null, 'nada más que hacer en el otro';
  assert (pg_temp.mira('uno') ->> 'este_telefono')::boolean and not (pg_temp.mira('dos') ->> 'este_telefono')::boolean;
end $$;

-- 6. Lo que el otro teléfono no puede: quedarse la cuenta, ni abriéndola otra vez ni a mano.
do $$
declare orden text; hubo text; n integer;
begin
  perform public.abrir_app('otrofono-dos', 'Samsung', '0.4.0');
  perform public.registrar_inicio('otrofono-dos', 'Samsung', '0.4.0');
  update public.licencias set dispositivo_id = (select id from public.dispositivos where instalacion_id = 'otrofono-dos');
  get diagnostics n = row_count;
  assert n = 0, 'su licencia no se cambia a mano';
  foreach orden in array array[
    'select public.control_telefono(auth.uid(), now(), (select id from public.dispositivos where instalacion_id = ''otrofono-dos''))',
    'select public.control_confirmar_pago(md5(''sms601'')::uuid, auth.uid(), now())'] loop
    hubo := null;
    begin
      execute orden;
    exception when others then
      hubo := sqlstate;
    end;
    assert hubo = '42501', concat_ws(' ', orden, hubo);
  end loop;
  assert pg_temp.en_uso() = 'otrofono-uno';
end $$;

-- 7. Empezó por adelantado: el otro teléfono lo ve, y con qué seguir solo si lo pide.
do $$
declare r jsonb;
begin
  perform pg_temp.vence_en('20 days');
  perform public.mi_pago(true, pg_temp.t('uno'));
  assert pg_temp.mira('dos') -> 'espera' = '{"estado": "empezado"}' and pg_temp.mira('dos') ->> 'pagar_antes' is null;
  r := public.mi_pago(false, pg_temp.t('dos'));
  assert r #>> '{avisos,0,estado}' = 'empezado' and not r ?| array['cobro', 'debe'], r::text;
  r := public.mi_pago(true, pg_temp.t('dos'));
  assert r ? 'cobro' and (r #>> '{avisos,0,id}')::uuid = pg_temp.t('uno') and pg_temp.lista() = 'empezado', r::text;
end $$;

-- 8. Sin cobro, el otro teléfono no recibe nada de pagos.
reset role;
update public.ajustes set cobro_desde = null where unica;
select pg_temp.vence_en('20 days') \g /dev/null
set local role authenticated;
do $$
begin
  assert pg_temp.mira('dos') ->> 'pagar_antes' is null and pg_temp.mira('dos') ->> 'cobro_desde' is null and pg_temp.mira('dos') ->> 'espera' is null
    and not (pg_temp.mira('dos') ->> 'este_telefono')::boolean, pg_temp.mira('dos')::text;
end $$;
reset role;

rollback;
\echo '✔ 60_pago_otro_telefono'
