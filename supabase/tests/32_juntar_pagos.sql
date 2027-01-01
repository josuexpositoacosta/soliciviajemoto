-- Juntar un SMS con lo apuntado a mano, lo que ve quien está al día, lo deshecho y el primer pago. Teléfonos, tarjeta y números inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000320' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated',
    'email', 'prueba-0320-' || quien || '@prueba.test')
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
  assert hubo is not distinct from codigo and (detalle is null or dijo = detalle), format('esperaba %s %s y hubo %s %s en: %s', codigo, detalle, hubo, dijo, orden);
end $$;
-- a1…a3 conductores en pausa sin pagar desde hace 10 días · ad administrador
insert into auth.users (id, email) select pg_temp.id(s), 'prueba-0320-' || s || '@prueba.test' from unnest(array['a1', 'a2', 'a3', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Junta ' || s, case when s ~ '\d' then 'conductor' else 'cliente' end::public.rol_usuario, 'Juntalandia',
       case when s ~ '\d' then '+53 5 932 000' || right(s, 1) end, s ~ '\d' from unnest(array['a1', 'a2', 'a3', 'ad']) s;
insert into public.licencias (usuario_id, desde, hasta) select pg_temp.id(s), now() - interval '200 days', now() from unnest(array['a1', 'a2', 'a3']) s;
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('32000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
\ir _tarjeta.sql
create function pg_temp.limpio() returns void language plpgsql as $$
declare todos uuid[] := array[pg_temp.id('a1'), pg_temp.id('a2'), pg_temp.id('a3')];
begin
  delete from privado.esperas_pago where usuario_id = any (todos);
  delete from public.pagos where usuario_id = any (todos) or numero like 'FALSO32%';
  delete from public.avisos_pago where usuario_id = any (todos);
  delete from public.pagos_esperados where usuario_id = any (todos);
  update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30,
    dias_aviso_previo = 15, dias_aviso = '{7,3,1}', pago_automatico = false, version_minima = null;
  update public.licencias set conductor_desde = now() - interval '50 days', hasta = now() - interval '10 days', tipo = 'prueba', sin_prueba = false,
    guardado = '0', guardado_en = null where usuario_id = any (todos);
  update privado.telefonos_desde set desde = now() - interval '60 days' where usuario_id = any (todos);
  perform pg_temp.soy('ad');
end $$;
create function pg_temp.pago(n text) returns uuid language sql as $$ select md5('junta' || n)::uuid $$;
create function pg_temp.num(n text) returns text language sql as $$ select 'FALSO32' || lpad(n, 6, '0') $$;
create function pg_temp.sms(n text, telefono text default null, cambios jsonb default '{}') returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('id', pg_temp.pago(n), 'numero', pg_temp.num(n), 'importe', 500,
    'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333', 'telefono', telefono)) || cambios;
$$;
create function pg_temp.llega(uno jsonb) returns text language sql as $$
  select concat_ws(' ', x ->> 'estado', right(x ->> 'conductor', 2), (select string_agg(z, '+') from jsonb_array_elements_text(x -> 'razones') z))
  from jsonb_array_elements(public.control_recibir_sms(jsonb_build_array(uno))) x;
$$;
create function pg_temp.marca(p uuid) returns timestamptz language sql as $$ select cambiada_en from public.pagos where id = p $$;
create function pg_temp.confirma(p text, quien text) returns jsonb language sql as $$
  select public.control_confirmar_pago(pg_temp.pago(p), pg_temp.id(quien), pg_temp.marca(pg_temp.pago(p))) $$;
create function pg_temp.rechaza(p text) returns jsonb language sql as $$ select public.control_rechazar_pago(pg_temp.pago(p), pg_temp.marca(pg_temp.pago(p)), 'Repetido') $$;
create function pg_temp.une(p text, quien text) returns jsonb language sql as $$ select public.control_unir_pago(pg_temp.pago(p), pg_temp.marca(pg_temp.pago(p)), pg_temp.id(quien)) $$;
create function pg_temp.deshace(p text) returns jsonb language sql as $$ select public.control_deshacer_pago(pg_temp.pago(p), pg_temp.marca(pg_temp.pago(p)), 'No era') $$;
create function pg_temp.junta(p text, con text) returns jsonb language sql as $$
  select public.control_juntar_pago(pg_temp.pago(p), pg_temp.marca(pg_temp.pago(p)), pg_temp.pago(con), pg_temp.marca(pg_temp.pago(con))) $$;
create function pg_temp.a_mano(p text, quien text, numero text default null, otro boolean default false) returns jsonb language sql as $$
  select public.control_registrar_pago(pg_temp.pago(p), pg_temp.id(quien), 'manual', 500, 'Captura', null, numero, otro) $$;
create function pg_temp.queda(quien text) returns interval language sql as $$
  select z.vence - now() from public.licencias l, public.ajustes a, public.plazo_licencia(l, a) z where l.usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.causa(quien text) returns text language sql as $$ select causa from public.situacion_licencia(pg_temp.id(quien)) $$;
-- Lo que ve ese conductor; al acabar vuelve el administrador.
create function pg_temp.ve(quien text, pagar boolean default false) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy(quien);
  r := public.mi_pago(pagar);
  perform pg_temp.soy('ad');
  return r;
end $$;

-- 1. Apuntado a mano sin número y luego llega su SMS: se juntan. Queda uno, con el número, y no da más días.
do $$
declare r jsonb; antes timestamptz; antes_con timestamptz;
begin
  perform pg_temp.limpio();
  perform pg_temp.a_mano('10', 'a1');
  assert pg_temp.llega(pg_temp.sms('11', '59320001')) = 'por_revisar a1 doble';
  r := public.control_pagos('por_revisar', 0, pg_temp.id('a1')) #> '{filas,0}';
  assert r #>> '{juntar_con,0,id}' = pg_temp.pago('10')::text and (r #>> '{juntar_con,0,cambiada_en}')::timestamptz = pg_temp.marca(pg_temp.pago('10'))
    and r #>> '{juntar_con,0,nota}' = 'Captura' and not r ? 'primero', r::text;
  antes := pg_temp.marca(pg_temp.pago('11'));
  antes_con := pg_temp.marca(pg_temp.pago('10'));
  -- Cualquiera de los dos pudo cambiar mientras se miraba.
  perform pg_temp.falla(format('select public.control_juntar_pago(%L, now(), %L, %L)', pg_temp.pago('11'), pg_temp.pago('10'), antes_con), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_juntar_pago(%L, %L, %L, now())', pg_temp.pago('11'), antes, pg_temp.pago('10')), 'PT409', 'cambio');
  r := pg_temp.junta('11', '10');
  assert r ->> 'id' = pg_temp.pago('10')::text and r ->> 'estado' = 'confirmado' and r ->> 'medio' = 'manual' and r ->> 'numero' = pg_temp.num('11')
    and not r ? 'discrepancia' and r #>> '{cambios,1,hecho}' = 'juntado' and r #>> '{cambios,1,detalle}' = pg_temp.num('11'), r::text;
  assert pg_temp.queda('a1') = '30 days' and (select count(*) from public.pagos where usuario_id = pg_temp.id('a1')) = 1;
  assert not pg_temp.ve('a1') ? 'estado' and jsonb_array_length(pg_temp.ve('a1') -> 'historial') = 1, pg_temp.ve('a1')::text;
  -- La misma orden otra vez, tras un corte; el mismo mensaje otra vez; y el conductor que dice su número.
  perform pg_temp.falla(format('select public.control_juntar_pago(%L, %L, %L, %L)', pg_temp.pago('11'), antes, pg_temp.pago('10'), antes_con), 'PT409', 'cambio');
  assert pg_temp.llega(pg_temp.sms('11', '59320001')) = 'confirmado a1';
  perform pg_temp.soy('a1');
  assert public.avisar_pago(pg_temp.num('11')) ->> 'estado' = 'confirmado';
  perform pg_temp.soy('ad');
  -- Si se deshace, el dinero sigue ahí: vuelve como la transferencia que era.
  r := pg_temp.deshace('10');
  assert r ->> 'estado' = 'por_revisar' and r ->> 'medio' = 'transferencia' and r ->> 'telefono' = '59320001' and pg_temp.queda('a1') = '-10 days', r::text;
end $$;

-- 2. También una ya rechazada por repetida; con otro importe queda la discrepancia; y lo que no se puede juntar.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.a_mano('20', 'a1');
  perform pg_temp.llega(pg_temp.sms('21', '59320001', '{"importe": 400}'));
  perform pg_temp.rechaza('21');
  r := pg_temp.junta('21', '20');
  assert (r #>> '{discrepancia,importe}')::numeric = 400 and (r ->> 'importe')::numeric = 500 and r #>> '{cambios,1,hecho}' = 'rechazado', r::text;
  -- Ya tiene número.
  perform pg_temp.llega(pg_temp.sms('22', '59320001'));
  perform pg_temp.falla($q$select pg_temp.junta('22', '20')$q$, 'PT409');
  assert not (public.control_pagos('por_revisar', 0, pg_temp.id('a1')) #> '{filas,0}') ? 'juntar_con';
  -- De otro, o de nadie: antes hay que decir de quién es.
  perform pg_temp.a_mano('23', 'a2');
  perform pg_temp.falla($q$select pg_temp.junta('22', '23')$q$, 'PT409', 'otra_persona');
  perform pg_temp.llega(pg_temp.sms('24'));
  perform pg_temp.falla($q$select pg_temp.junta('24', '23')$q$, 'PT409', 'otra_persona');
  perform pg_temp.une('24', 'a2');
  -- Ni consigo mismo, ni con otra transferencia, ni una confirmada.
  perform pg_temp.falla($q$select pg_temp.junta('24', '24')$q$, 'PT409');
  perform pg_temp.falla($q$select pg_temp.junta('23', '23')$q$, 'PT409');
  perform pg_temp.falla($q$select pg_temp.junta('24', '22')$q$, 'PT409');
  perform pg_temp.falla(format('select public.control_juntar_pago(%L, now(), gen_random_uuid(), now())', pg_temp.pago('24')), 'PT404');
  perform pg_temp.junta('24', '23');
  assert pg_temp.queda('a2') = '30 days';
  -- Solo un administrador.
  perform pg_temp.soy('a1');
  perform pg_temp.falla($q$select public.control_juntar_pago(gen_random_uuid(), now(), gen_random_uuid(), now())$q$, '42501');
  assert not has_function_privilege('anon', 'public.control_juntar_pago(uuid, timestamptz, uuid, timestamptz)', 'execute')
    and has_function_privilege('authenticated', 'public.control_juntar_pago(uuid, timestamptz, uuid, timestamptz)', 'execute');
end $$;

-- 3. Al día y con un pago confirmado que aún vale: el rechazo de otro no sale. Si debe, sí.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.a_mano('30', 'a1');
  perform pg_temp.llega(pg_temp.sms('31', '59320001'));
  perform pg_temp.rechaza('31');
  r := pg_temp.ve('a1');
  assert not r ?| array['estado', 'motivo', 'debe'], r::text;
  -- Pasan 26 días y le vuelve a tocar: aquel rechazo ya no cuenta, pero uno de ahora sí.
  update public.pagos set resuelto_en = resuelto_en - interval '26 days', hasta_despues = hasta_despues - interval '26 days' where usuario_id = pg_temp.id('a1');
  update public.licencias set hasta = hasta - interval '26 days' where usuario_id = pg_temp.id('a1');
  r := pg_temp.ve('a1');
  assert (r ->> 'debe')::boolean and not r ? 'estado', r::text;
  perform pg_temp.llega(pg_temp.sms('32', '59320001'));
  perform pg_temp.rechaza('32');
  r := pg_temp.ve('a1');
  assert r ->> 'estado' = 'rechazado' and r ->> 'motivo' = 'Repetido' and r ? 'cobro', r::text;
  -- Sin ningún pago que valga, sale como siempre.
  perform pg_temp.llega(pg_temp.sms('33', '59320002'));
  perform pg_temp.rechaza('33');
  assert pg_temp.ve('a2') ->> 'estado' = 'rechazado';
  -- Lo que pagó está guardado porque se aplazó el cobro: tampoco.
  perform pg_temp.a_mano('34', 'a3');
  perform pg_temp.llega(pg_temp.sms('35', '59320003'));
  perform pg_temp.rechaza('35');
  perform public.control_cambiar_ajustes('{"cobro_desde": null}');
  update public.licencias set hasta = hasta - interval '40 days' where usuario_id = pg_temp.id('a3');
  update public.pagos set hasta_despues = hasta_despues - interval '40 days' where id = pg_temp.pago('34');
  assert not pg_temp.ve('a3') ? 'estado', pg_temp.ve('a3')::text;
end $$;

-- 4. Lo deshecho no cuenta como suyo: ve que debe y cómo pagar. Al unirlo a alguien, cuenta para ese.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.llega(pg_temp.sms('40', '59320001'));
  assert pg_temp.causa('a1') is null and pg_temp.ve('a1') ->> 'estado' = 'en_revision', 'mientras se mira, trabaja';
  perform pg_temp.confirma('40', 'a1');
  perform pg_temp.deshace('40');
  assert pg_temp.causa('a1') = 'sin_pagar', pg_temp.causa('a1');
  r := pg_temp.ve('a1');
  assert (r ->> 'debe')::boolean and r ? 'cobro' and not r ? 'estado', r::text;
  -- Si dice que pagó, sí espera, y sale entre los que lo dicen y no ha llegado.
  perform pg_temp.soy('a1');
  perform public.avisar_pago();
  perform pg_temp.soy('ad');
  assert pg_temp.causa('a1') is null and jsonb_array_length(public.control_pagos('avisado', 0, pg_temp.id('a1')) -> 'filas') = 1;
  perform pg_temp.une('40', 'a2');
  assert pg_temp.causa('a2') is null and pg_temp.ve('a2') ->> 'estado' = 'en_revision';
end $$;

-- 5. primero: solo en quien no tiene otro confirmado antes.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.llega(pg_temp.sms('50', '59320001'));
  perform pg_temp.llega(pg_temp.sms('51'));
  assert public.control_pagos('por_confirmar', 0, pg_temp.id('a1')) #> '{filas,0,primero}' = 'true';
  r := (select f from jsonb_array_elements(public.control_pagos('por_revisar') -> 'filas') f where f ->> 'numero' = pg_temp.num('51'));
  assert not coalesce(r ? 'primero', false), 'no se sabe de quién es';
  assert pg_temp.confirma('50', 'a1') -> 'primero' = 'true', 'él mismo no cuenta';
  update public.pagos set resuelto_en = now() - interval '20 days' where id = pg_temp.pago('50');
  perform pg_temp.llega(pg_temp.sms('52', '59320001'));
  assert not (public.control_pagos('por_confirmar', 0, pg_temp.id('a1')) #> '{filas,0}') ? 'primero';
  perform pg_temp.confirma('52', 'a1');
  r := public.control_pagos('confirmado', 0, pg_temp.id('a1')) -> 'filas';
  assert not r -> 0 ? 'primero' and r #> '{1,primero}' = 'true' and r #>> '{1,numero}' = pg_temp.num('50'), r::text;
  perform pg_temp.deshace('52');
  perform pg_temp.rechaza('52');
  assert not (public.control_pagos('rechazado', 0, pg_temp.id('a1')) #> '{filas,0}') ? 'primero';
end $$;

-- 6. Apuntado con el número que dijo el conductor, y su SMS trae otro: también se juntan. Queda el del SMS, un pago, un aviso y los mismos días.
do $$
declare r jsonb; antes timestamptz; antes_con timestamptz;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.avisar_pago(pg_temp.num('69'), md5('0320a1')::uuid, 'si', 'lista');
  perform pg_temp.soy('ad');
  perform pg_temp.a_mano('60', 'a1', pg_temp.num('69'));
  assert pg_temp.llega(pg_temp.sms('61', '59320001')) = 'por_revisar a1 doble' and pg_temp.queda('a1') = '30 days';
  r := public.control_pagos('por_revisar', 0, pg_temp.id('a1')) #> '{filas,0,juntar_con}';
  assert jsonb_array_length(r) = 1 and r #>> '{0,id}' = pg_temp.pago('60')::text and r #>> '{0,numero}' = pg_temp.num('69'), r::text;
  antes := pg_temp.marca(pg_temp.pago('61'));
  antes_con := pg_temp.marca(pg_temp.pago('60'));
  r := pg_temp.junta('61', '60');
  assert r ->> 'id' = pg_temp.pago('60')::text and r ->> 'estado' = 'confirmado' and r ->> 'numero' = pg_temp.num('61') and not r ? 'discrepancia'
    and r #>> '{cambios,1,detalle}' = pg_temp.num('61') || ' (antes, ' || pg_temp.num('69') || ')', r::text;
  assert pg_temp.queda('a1') = '30 days' and (select count(*) from public.pagos where usuario_id = pg_temp.id('a1')) = 1;
  assert (select string_agg(x.estado || ' ' || (x.pago_id = pg_temp.pago('60')), ',') from privado.esperas_pago x where x.usuario_id = pg_temp.id('a1')) = 'confirmado true';
  -- La misma orden otra vez, el mismo SMS otra vez, y apuntarlo de nuevo con el número de antes: nada cuenta dos veces.
  perform pg_temp.falla(format('select public.control_juntar_pago(%L, %L, %L, %L)', pg_temp.pago('61'), antes, pg_temp.pago('60'), antes_con), 'PT409', 'cambio');
  assert pg_temp.llega(pg_temp.sms('61', '59320001')) = 'confirmado a1';
  perform pg_temp.falla($q$select pg_temp.a_mano('62', 'a1', pg_temp.num('69'))$q$, 'PT409', 'numero_usado');
  perform pg_temp.falla($q$select pg_temp.a_mano('62', 'a2', pg_temp.num('69'))$q$, 'PT409', 'numero_usado');
  -- Ya tiene su SMS: otro no se junta con él.
  perform pg_temp.llega(pg_temp.sms('63', '59320001'));
  perform pg_temp.falla($q$select pg_temp.junta('63', '60')$q$, 'PT409');
  perform pg_temp.rechaza('63');
  assert pg_temp.queda('a1') = '30 days';
  r := pg_temp.deshace('60');
  assert r ->> 'medio' = 'transferencia' and r ->> 'numero' = pg_temp.num('61') and pg_temp.queda('a1') = '-10 days', r::text;
  -- El número de antes sigue siendo de ese pago: a su dueño se le dice confirmado, aunque no hubiera avisado, y a otro, que ya se usó.
  perform pg_temp.limpio();
  perform pg_temp.a_mano('60', 'a1', pg_temp.num('69'));
  perform pg_temp.llega(pg_temp.sms('61', '59320001'));
  perform pg_temp.junta('61', '60');
  perform pg_temp.soy('a1');
  assert public.avisar_pago(pg_temp.num('69')) ->> 'estado' = 'confirmado' and public.avisar_pago(pg_temp.num('69'), md5('0320a1')::uuid, 'si', 'escrito') ->> 'estado' = 'confirmado';
  perform pg_temp.soy('a3');
  assert public.avisar_pago(pg_temp.num('69'), md5('0320a3')::uuid, 'si', 'lista') ->> 'estado' = 'rechazado';
  assert not exists (select 1 from privado.esperas_pago x where x.usuario_id in (pg_temp.id('a1'), pg_temp.id('a3')));
  -- Con otro aviso suyo más viejo, se cierra el que trae el número del SMS; el otro sigue esperando.
  perform pg_temp.limpio();
  perform pg_temp.a_mano('60', 'a1');
  perform pg_temp.soy('a1');
  perform public.avisar_pago(pg_temp.num('67'), md5('0320a1')::uuid, 'si', 'lista');
  perform public.avisar_pago(pg_temp.num('61'), md5('0320b1')::uuid, 'si', 'sms');
  update privado.esperas_pago x set avisado_en = x.avisado_en - interval '5 minutes' where x.numero = pg_temp.num('67');
  perform pg_temp.soy('ad');
  perform pg_temp.llega(pg_temp.sms('61', '59320001'));
  perform pg_temp.junta('61', '60');
  assert (select string_agg(right(x.numero, 2) || ' ' || x.estado, ',' order by x.n) from privado.esperas_pago x where x.usuario_id = pg_temp.id('a1')) = '67 esperando,61 confirmado';
  -- El de otra persona, no. Y uno con número de hace días no se propone: es otro pago.
  perform pg_temp.limpio();
  perform pg_temp.a_mano('64', 'a2', pg_temp.num('68'));
  perform pg_temp.llega(pg_temp.sms('65', '59320001'));
  perform pg_temp.falla($q$select pg_temp.junta('65', '64')$q$, 'PT409', 'otra_persona');
  perform pg_temp.llega(pg_temp.sms('66', '59320002'));
  assert public.control_pagos('por_revisar', 0, pg_temp.id('a2')) #> '{filas,0}' ? 'juntar_con';
  update public.pagos set fecha = fecha - 11 where id = pg_temp.pago('64');
  assert not public.control_pagos('por_revisar', 0, pg_temp.id('a2')) #> '{filas,0}' ? 'juntar_con';
end $$;

rollback;
\echo '✔ 32_juntar_pagos'
