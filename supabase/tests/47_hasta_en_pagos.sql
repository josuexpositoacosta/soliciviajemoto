-- «hasta» en los pagos sin decidir (S-F26): el día que se enseña es el que queda al confirmar. Datos inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000280' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated',
    'email', 'prueba-0470-' || quien || '@prueba.test')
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
select pg_temp.id(s), 'prueba-0470-' || s || '@prueba.test' from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'c1', 'ad', 'ae']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Pago ' || s, case when s like 'a_' and s not in ('ad', 'ae') then 'conductor' else 'cliente' end::public.rol_usuario, 'Hastalandia',
       case when s in ('a5', 'a6') then '+53 5 947 0005' when s ~ '^a\d$' then '+53 5 947 000' || right(s, 1) end, s ~ '^a\d$'
from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'c1', 'ad', 'ae']) s;
insert into public.dispositivos (usuario_id, instalacion_id) select pg_temp.id(s), 'hasta-telefono-' || s from unnest(array['a1', 'a3', 'a4']) s;
insert into public.licencias (usuario_id, dispositivo_id, desde, hasta)
select p.id, d.id, now(), now() + interval '30 days' from public.perfiles p left join public.dispositivos d on d.usuario_id = p.id where p.ciudad = 'Hastalandia';
update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0 where unica;
update public.licencias l set desde = now() - interval '50 days', conductor_desde = now() - interval '50 days', sin_prueba = false, hasta = now() + v.queda
from (values ('a1', interval '3 days'), ('a2', interval '20 days'), ('a3', interval '-10 days'), ('a4', interval '-10 days'),
             ('a5', interval '3 days'), ('a6', interval '3 days')) v(s, queda) where l.usuario_id = pg_temp.id(v.s);
select public.apuntar_telefono(p.id, p.telefono) from (select * from public.perfiles where ciudad = 'Hastalandia' and rol = 'conductor' order by id) p;
update public.revisiones r set resuelta_en = now(), decision = 'dar_prueba' where r.usuario_id in (select id from public.perfiles where ciudad = 'Hastalandia');
-- Llevan su teléfono desde hace tiempo.
update privado.telefonos_desde set desde = now() - interval '50 days' where usuario_id in (select id from public.perfiles where ciudad = 'Hastalandia');
update public.tarifas set general = false where general;
\ir _tarjeta.sql
update privado.tarjetas_cobro set titular = 'Titular Inventado';
delete from privado.contactos_ayuda;
insert into privado.contactos_ayuda (id, canal, dato, orden) values (gen_random_uuid(), 'whatsapp', '5350000001', 1);
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('47000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);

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

-- El pago como lo manda control_pagos a quien lo mira.
create function pg_temp.visto(n text, quien text) returns jsonb language sql as $$
  select f from jsonb_array_elements(public.control_pagos(null, 0, pg_temp.id(quien)) -> 'filas') f where f ->> 'numero' = 'FALSO' || lpad(n, 8, '0');
$$;
create function pg_temp.huella() returns text language sql security definer as $$
  select md5(concat((select string_agg(x::text, '' order by x.id) from public.pagos_esperados x),
    (select string_agg(x::text, '' order by x.id) from public.licencias x), (select string_agg(x::text, '' order by x.id) from public.pagos x)));
$$;
-- Mira, confirma sin decir días y compara. se_sabe = false: no se manda «hasta» y así no se puede confirmar.
create function pg_temp.comprueba(n text, quien text, se_sabe boolean default true) returns void language plpgsql as $$
declare antes text := pg_temp.huella(); v jsonb; r jsonb;
begin
  perform pg_temp.soy('ad');
  v := pg_temp.visto(n, quien);
  assert v is not null and pg_temp.huella() = antes, 'mirar no cambia nada: ' || n;
  assert (v ? 'hasta') = se_sabe, n || ' ' || v::text;
  if se_sabe then
    r := pg_temp.confirma(pg_temp.pago(n), pg_temp.id(quien));
    assert r ->> 'hasta' = v ->> 'hasta', format('%s: se veía %s y quedó %s', n, v ->> 'hasta', r ->> 'hasta');
    assert (select date_trunc('second', l.hasta) from pg_temp.licencia(quien) l) = (v ->> 'hasta')::timestamptz, 'la licencia, ' || n;
  else
    begin
      perform pg_temp.confirma(pg_temp.pago(n), pg_temp.id(quien));
      assert false, 'se confirmó sin saber: ' || n;
    exception when invalid_parameter_value or sqlstate 'PT412' then null;
    end;
  end if;
end $$;
create function pg_temp.licencia(quien text) returns setof public.licencias language sql security definer as $$
  select * from public.licencias where usuario_id = pg_temp.id(quien) $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- En plazo, adelantado, vencido en el margen y en pausa.
do $$
begin
  perform pg_temp.soy('ad');
  perform pg_temp.llega(jsonb_build_array(pg_temp.sms('1', '59470001'), pg_temp.sms('2', '59470002'), pg_temp.sms('3', '59470003'), pg_temp.sms('4', '59470004')));
end $$;
reset role;
update public.licencias set hasta = now() - interval '1 day' where usuario_id = pg_temp.id('a3');
set local role authenticated;
do $$
begin
  perform pg_temp.comprueba('1', 'a1');
  perform pg_temp.comprueba('2', 'a2');
  perform pg_temp.comprueba('3', 'a3');
  perform pg_temp.comprueba('4', 'a4');
  assert pg_temp.queda('a1') = '33 days' and pg_temp.queda('a2') = '50 days' and pg_temp.queda('a3') = '29 days' and pg_temp.queda('a4') = '30 days',
    concat_ws(' ', pg_temp.queda('a1'), pg_temp.queda('a2'), pg_temp.queda('a3'), pg_temp.queda('a4'));
  -- El decidido sigue igual que antes.
  assert pg_temp.visto('1', 'a1') ? 'hasta';
end $$;

-- Importe que no cuadra, bloqueado, sin conductor y rechazado.
reset role;
-- Sin decir los días, lo que no llega sería una parte: eso está en 74_reglas_del_pago.sql.
update public.funciones set valores = valores || '{"dos_partes": "decide_admin"}' where clave = 'pago';
update public.licencias set estado = 'desactivada', causa = 'bloqueado', motivo_desactivacion = 'Quejas' where usuario_id = pg_temp.id('a2');
set local role authenticated;
do $$
begin
  perform pg_temp.soy('ad');
  perform pg_temp.llega(jsonb_build_array(pg_temp.sms('11', '59470001', '{"importe": 499}'), pg_temp.sms('12', '59470002'), pg_temp.sms('13', '50009999')));
  perform pg_temp.comprueba('11', 'a1', false);
  perform pg_temp.comprueba('12', 'a2');
  assert (select f ->> 'numero' is not null and not f ? 'hasta' from jsonb_array_elements(public.control_pagos('por_revisar') -> 'filas') f
          where f ->> 'numero' = 'FALSO00000013'), 'sin conductor';
  perform pg_temp.rechaza(pg_temp.pago('11'), 'No cuadra');
  assert not pg_temp.visto('11', 'a1') ? 'hasta', 'rechazado';
end $$;

-- Pagó lo que se le enseñó antes de cambiar la tarifa: los días de entonces.
do $$
begin
  perform pg_temp.soy('a5');
  perform public.avisar_pago();
end $$;
reset role;
update public.tarifas set importe = 700, cada_dias = 20 where id = '47000000-0000-0000-0000-000000000001';
update public.pagos_esperados set importe = 700, dias = 20 where usuario_id = pg_temp.id('a5') and estado = 'abierto';
set local role authenticated;
do $$
begin
  perform pg_temp.soy('ad');
  perform pg_temp.llega(jsonb_build_array(pg_temp.sms('22') || '{"importe": 500}'));
  perform pg_temp.une(pg_temp.pago('22'), pg_temp.id('a5'));
  assert pg_temp.visto('22', 'a5') #>> '{esperado,importe}' = '700', pg_temp.visto('22', 'a5')::text;
  perform pg_temp.comprueba('22', 'a5');
  assert pg_temp.queda('a5') = '33 days', pg_temp.queda('a5')::text;
end $$;

-- Sin nada apuntado todavía, o apuntado hace más de 30 días y deshecho: la tarifa de ahora, sin apuntarla al mirar.
do $$
begin
  perform pg_temp.soy('ad');
  perform pg_temp.llega(jsonb_build_array(pg_temp.sms('31', '59470003', '{"importe": 700}'), pg_temp.sms('32', '59470004', '{"importe": 700}')));
end $$;
reset role;
update public.pagos set esperado_id = null where numero = 'FALSO00000031';
delete from public.pagos_esperados where usuario_id = pg_temp.id('a3') and estado = 'abierto';
update public.pagos set razones = '{deshecho}' where numero = 'FALSO00000032';
update public.pagos_esperados set creado_en = now() - interval '40 days', dias = 90 where usuario_id = pg_temp.id('a4') and estado = 'abierto';
set local role authenticated;
do $$
begin
  perform pg_temp.comprueba('31', 'a3');
  perform pg_temp.comprueba('32', 'a4');
  assert pg_temp.queda('a3') = '49 days' and pg_temp.queda('a4') = '50 days', concat_ws(' ', pg_temp.queda('a3'), pg_temp.queda('a4'));
end $$;

-- Con días guardados (se aplazó el cobro) y, al final, gratis para todos.
do $$
begin
  perform pg_temp.soy('ad');
  perform pg_temp.llega(jsonb_build_array(pg_temp.sms('41', '59470001'), pg_temp.sms('42', '59470002', '{"importe": 700}')));
end $$;
reset role;
update public.ajustes set cobro_desde = now() - interval '1 day' where unica;
update public.licencias set hasta = now() - interval '20 days', guardado = '40 days', guardado_en = now() where usuario_id = pg_temp.id('a1');
set local role authenticated;
do $$
begin
  assert pg_temp.queda('a1') > '40 days', pg_temp.queda('a1')::text;
  perform pg_temp.comprueba('41', 'a1');
end $$;
reset role;
update public.ajustes set cobro_desde = null where unica;
set local role authenticated;
do $$ begin perform pg_temp.comprueba('42', 'a2', false); end $$;

rollback;
