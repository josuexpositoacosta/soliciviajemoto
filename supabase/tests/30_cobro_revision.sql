-- Pruebas de lo que encontró la revisión del cobro: una por caso. Teléfonos, tarjeta y números inventados. «Hoy» no se mueve.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000300' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated',
    'email', 'prueba-0300-' || quien || '@prueba.test')
    || case when quien in ('ad', 'ae') then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;
-- detalle: lo que lleva «details», si importa.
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
-- a1…a4 conductores · ad y ae administradores
insert into auth.users (id, email) select pg_temp.id(s), 'prueba-0300-' || s || '@prueba.test' from unnest(array['a1', 'a2', 'a3', 'a4', 'ad', 'ae']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Revisa ' || s, case when s ~ '\d' then 'conductor' else 'cliente' end::public.rol_usuario, 'Revisalandia',
       case when s ~ '\d' then '+53 5 930 000' || right(s, 1) end, s ~ '\d' from unnest(array['a1', 'a2', 'a3', 'a4', 'ad', 'ae']) s;
insert into public.licencias (usuario_id, desde, hasta) select id, now(), now() + interval '30 days' from public.perfiles where ciudad = 'Revisalandia';
update public.licencias set conductor_desde = now() where usuario_id in (select id from public.perfiles where ciudad = 'Revisalandia' and rol = 'conductor');
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('30000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);

-- Todos en pausa sin pagar desde hace 10 días, sin pagos, con tarifa de 500 cada 30 días.
create function pg_temp.limpio(automatico boolean default false) returns void language plpgsql security definer as $$
declare todos uuid[] := (select array_agg(id) from public.perfiles where ciudad = 'Revisalandia');
begin
  delete from privado.esperas_pago where usuario_id = any (todos);
  delete from public.pagos where usuario_id = any (todos) or numero like 'FALSO3%';
  delete from public.avisos_pago where usuario_id = any (todos);
  delete from public.pagos_esperados where usuario_id = any (todos);
  update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30,
    dias_aviso_previo = 15, dias_aviso = '{7,3,1}', pago_automatico = automatico, version_minima = null;
  update public.licencias set desde = now() - interval '200 days', conductor_desde = now() - interval '50 days', hasta = now() - interval '10 days',
    tipo = 'prueba', sin_prueba = false, guardado = '0', guardado_en = null, tarifa_id = null, mes_decidido = null where usuario_id = any (todos);
  update public.funciones set valores = case when automatico then '{"pago_a_mano": "solo"}' else '{}' end::jsonb where clave = 'pago';
  update privado.telefonos_desde set desde = now() - interval '60 days' where usuario_id = any (todos);
  delete from privado.tarjetas_cobro;
  insert into privado.tarjetas_cobro (id, numero, cifras, telefono) values (gen_random_uuid(), '0000111122223333', '3333', '50000000');
  update public.tarifas set nombre = 'Normal', importe = 500, cada_dias = 30 where id = '30000000-0000-0000-0000-000000000001';
  perform pg_temp.soy('ad');
end $$;
-- Los días de quien paga en dos partes los dice el administrador. limpio() lo quita.
create function pg_temp.decide_admin() returns void language sql security definer as $$
  update public.funciones set valores = valores || '{"dos_partes": "decide_admin"}' where clave = 'pago' $$;
create function pg_temp.sms(n text, telefono text default null, cambios jsonb default '{}') returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('id', md5('rev' || n)::uuid, 'numero', 'FALSO3' || lpad(n, 7, '0'), 'importe', 500,
    'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333', 'telefono', telefono)) || cambios;
$$;
create function pg_temp.pago(n text) returns uuid language sql as $$ select md5('rev' || n)::uuid $$;
create function pg_temp.num(n text) returns text language sql as $$ select 'FALSO3' || lpad(n, 7, '0') $$;
create function pg_temp.llega(lote jsonb) returns text language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_recibir_sms(case when jsonb_typeof(lote) = 'array' then lote else jsonb_build_array(lote) end);
  perform set_config('request.jwt.claims', antes, true);
  return (select string_agg(concat_ws(' ', x ->> 'estado', right(x ->> 'conductor', 2), (select string_agg(z, '+') from jsonb_array_elements_text(x -> 'razones') z),
                   case when (x ->> 'discrepancia')::boolean then 'discrepancia' end), ', ' order by n)
          from jsonb_array_elements(r) with ordinality y(x, n));
end $$;
create function pg_temp.queda(quien text) returns interval language sql security definer as $$
  select z.vence - now() from public.licencias l, public.ajustes a, public.plazo_licencia(l, a) z where l.usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.causa(quien text) returns text language sql security definer as $$ select causa from public.situacion_licencia(pg_temp.id(quien)) $$;
create function pg_temp.estado(p uuid) returns text language sql security definer as $$
  select concat_ws(' ', g.estado, right(g.usuario_id::text, 2), nullif(array_to_string(g.razones, '+'), '')) from public.pagos g where g.id = p;
$$;
create function pg_temp.marca(p uuid) returns timestamptz language sql security definer as $$ select cambiada_en from public.pagos where id = p $$;
create function pg_temp.confirma(p uuid, quien text, dias integer default null) returns jsonb language sql as $$
  select public.control_confirmar_pago(p, pg_temp.id(quien), pg_temp.marca(p), dias) $$;
create function pg_temp.une(p uuid, quien text) returns jsonb language sql as $$ select public.control_unir_pago(p, pg_temp.marca(p), pg_temp.id(quien)) $$;
create function pg_temp.deshace(p uuid) returns jsonb language sql as $$ select public.control_deshacer_pago(p, pg_temp.marca(p), 'No era') $$;
create function pg_temp.a_mano(p text, quien text, importe numeric default 500, dias integer default null, numero text default null, otro boolean default false)
returns jsonb language sql as $$
  select public.control_registrar_pago(pg_temp.pago(p), pg_temp.id(quien), 'manual', importe, 'Captura', dias, numero, otro) $$;

-- 1. Sin tarifa, tarjeta o teléfono no se puede poner la fecha; con la fecha puesta no se quitan; y si aun así faltan, nadie para.
do $$
declare r jsonb; v interval;
begin
  perform pg_temp.limpio();
  update public.ajustes set cobro_desde = null;
  update privado.tarjetas_cobro set numero = null, cifras = null;
  update public.tarifas set general = false where general;
  assert public.control_resumen() -> 'falta' = '["tarifa", "tarjeta"]', 'también sin fecha';
  perform pg_temp.falla($q$select public.control_cambiar_ajustes('{"cobro_desde": "ahora"}')$q$, 'PT409', 'falta_dato_cobro');
  perform pg_temp.falla($q$select public.control_cambiar_ajustes('{"cobro_desde": "2099-01-01"}')$q$, 'PT409', 'falta_dato_cobro');
  assert public.control_cambiar_ajustes('{"dias_margen": 6}') ->> 'dias_margen' = '6', 'los demás ajustes, sí';
  update public.ajustes set cobro_desde = now() + interval '40 days', dias_margen = 5;
  assert public.control_cambiar_ajustes('{"cobro_desde": null}') -> 'cobro_desde' = 'null', 'quitarla, siempre';
  update public.tarifas set general = true where id = '30000000-0000-0000-0000-000000000001';
  perform public.control_datos_cobro('{"tarjeta": "0000111122223333"}');
  assert not public.control_resumen() ? 'falta';
  assert (public.control_cambiar_ajustes('{"cobro_desde": "ahora"}') ->> 'cobro_desde')::timestamptz = now();
  perform pg_temp.falla($q$select public.control_datos_cobro('{"tarjeta": null}')$q$, 'PT409');
  perform pg_temp.falla($q$select public.control_datos_cobro('{"telefono": " "}')$q$, 'PT409');
  assert public.control_datos_cobro('{"tarjeta": "0000111122224444", "telefono": "50000009"}') ->> 'tarjeta' like '%4444', 'cambiarlos, sí';
  perform public.control_datos_cobro('{"titular": null}');

  -- Falta un tiempo con el cobro en marcha: ni pausa ni aviso. Al volver, el margen entero.
  perform pg_temp.limpio();
  perform public.avisar_pago() from (select pg_temp.soy('a2')) x;
  assert pg_temp.causa('a1') = 'sin_pagar' and pg_temp.causa('a2') is null, concat(pg_temp.causa('a1'), pg_temp.causa('a2'));
  update privado.tarjetas_cobro set numero = null, cifras = null;
  assert pg_temp.causa('a1') is null and pg_temp.causa('a2') is null;
  perform pg_temp.soy('a1');
  assert not public.mi_pago(true) ?| array['debe', 'cobro'], public.mi_pago(true)::text;
  perform pg_temp.soy('ad');
  update public.licencias set hasta = now() + interval '20 days' where usuario_id = pg_temp.id('a3');
  update public.licencias set hasta = now() - interval '3 days', mes_decidido = now() - interval '3 days' where usuario_id = pg_temp.id('a4');
  perform public.control_datos_cobro('{"tarjeta": "0000111122223333"}');
  select z.pausa - now() into v from public.licencias l, public.ajustes a, public.plazo_licencia(l, a) z where l.usuario_id = pg_temp.id('a1');
  assert v = '5 days' and pg_temp.causa('a1') is null and pg_temp.queda('a3') = '20 days', v::text;
  assert (select l.mes_decidido = l.hasta and l.hasta = now() from public.licencias l where l.usuario_id = pg_temp.id('a4')), 'el mes sigue decidido';
end $$;

-- 2. Lo deshecho no vuelve solo a quien se le quitó porque otro diga el número: espera a que alguien lo una.
do $$
declare p uuid := pg_temp.pago('20');
begin
  perform pg_temp.limpio(true);
  assert pg_temp.llega(pg_temp.sms('20', '59300001')) = 'confirmado a1';
  perform pg_temp.deshace(p);
  assert pg_temp.estado(p) = 'por_revisar a1 deshecho', pg_temp.estado(p);
  perform pg_temp.soy('a2');
  perform public.avisar_pago(pg_temp.num('20'));
  perform public.avisar_pago(pg_temp.num('20'));
  assert pg_temp.estado(p) = 'por_revisar a1 deshecho+varios_conductores' and pg_temp.queda('a1') = '-10 days', pg_temp.estado(p);
  perform public.confirmar_pendientes();
  assert pg_temp.estado(p) = 'por_revisar a1 deshecho+varios_conductores', pg_temp.estado(p);
  perform pg_temp.soy('ad');
  assert pg_temp.une(p, 'a2') ->> 'estado' = 'por_confirmar' and pg_temp.estado(p) = 'por_confirmar a2', pg_temp.estado(p);
end $$;

-- 3. Vale lo que se comparó, aunque la tarifa cambie antes de confirmarlo.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.llega(jsonb_build_array(pg_temp.sms('30', '59300001'), pg_temp.sms('31', '59300001')));
  perform pg_temp.confirma(pg_temp.pago('30'), 'a1');
  perform public.control_guardar_tarifa('30000000-0000-0000-0000-000000000001', '{"importe": 900, "cada_dias": 90}');
  r := (select f from jsonb_array_elements(public.control_pagos('por_revisar', 0, pg_temp.id('a1')) -> 'filas') f);
  assert (r #>> '{esperado,dias}')::int = 30, r::text;
  assert (pg_temp.confirma(pg_temp.pago('31'), 'a1') ->> 'dias')::int = 30 and pg_temp.queda('a1') = '60 days', pg_temp.queda('a1')::text;
end $$;

-- 4. Si no pagó justo lo que debía, hay que decir cuántos días: al confirmar y al apuntarlo a mano.
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.decide_admin();
  perform pg_temp.llega(jsonb_build_array(pg_temp.sms('40', '59300001', '{"importe": 1}'), pg_temp.sms('41', '59300002', '{"moneda": "USD"}')));
  perform pg_temp.falla(format('select pg_temp.confirma(%L, %L)', pg_temp.pago('40'), 'a1'), '22023', 'faltan_dias');
  perform pg_temp.falla(format('select pg_temp.confirma(%L, %L)', pg_temp.pago('41'), 'a2'), '22023', 'faltan_dias');
  perform pg_temp.falla($q$select pg_temp.a_mano('42', 'a3', 100)$q$, '22023', 'faltan_dias');
  assert pg_temp.queda('a1') = '-10 days' and pg_temp.queda('a3') = '-10 days';
  perform pg_temp.confirma(pg_temp.pago('40'), 'a1', 3);
  perform pg_temp.a_mano('42', 'a3', 100, 6);
  assert pg_temp.queda('a1') = '3 days' and pg_temp.queda('a3') = '6 days';
end $$;

-- 5. El mismo pago, por mensaje y a mano, no cuenta dos veces sin decirlo expresamente.
do $$
begin
  perform pg_temp.limpio();
  -- Primero el mensaje, sin decidir y ya confirmado.
  perform pg_temp.llega(pg_temp.sms('50', '59300001'));
  perform pg_temp.falla($q$select pg_temp.a_mano('51', 'a1')$q$, 'PT409', 'doble');
  perform pg_temp.confirma(pg_temp.pago('50'), 'a1');
  perform pg_temp.falla($q$select pg_temp.a_mano('51', 'a1')$q$, 'PT409', 'doble');
  assert pg_temp.a_mano('51', 'a1', 500, null, null, true) ->> 'estado' = 'confirmado' and pg_temp.queda('a1') = '60 days', 'adrede';
  assert pg_temp.a_mano('51', 'a1') ->> 'estado' = 'confirmado' and pg_temp.queda('a1') = '60 days', 'repetir la orden';
  -- Primero a mano: el mensaje queda por revisar.
  perform pg_temp.a_mano('52', 'a2');
  assert pg_temp.llega(pg_temp.sms('53', '59300002')) = 'por_revisar a2 doble';
  -- Dos sin decidir: al confirmar uno, el otro queda marcado y quien lo tenía delante tiene que volver a mirar.
  perform pg_temp.llega(pg_temp.sms('54', '59300003'));
  perform pg_temp.falla($q$select pg_temp.a_mano('55', 'a3')$q$, 'PT409', 'doble');
  perform pg_temp.a_mano('55', 'a3', 500, null, null, true);
  assert pg_temp.estado(pg_temp.pago('54')) = 'por_revisar a3 doble', pg_temp.estado(pg_temp.pago('54'));
  -- Pasado medio periodo, el siguiente es normal.
  update public.pagos set resuelto_en = now() - interval '16 days' where id = pg_temp.pago('52');
  delete from public.pagos where id = pg_temp.pago('53');
  assert pg_temp.a_mano('56', 'a2') ->> 'estado' = 'confirmado';
end $$;

-- 6. Lo apuntado a mano no tapa su mensaje si dicen cosas distintas.
do $$
declare r jsonb; p uuid := pg_temp.pago('60');
begin
  perform pg_temp.limpio();
  perform pg_temp.a_mano('60', 'a1', 500, null, pg_temp.num('60'));
  perform pg_temp.a_mano('61', 'a2', 500, null, pg_temp.num('61'));
  perform pg_temp.a_mano('62', 'a3', 500, null, pg_temp.num('62'));
  assert pg_temp.llega(jsonb_build_array(pg_temp.sms('60', '59300004', '{"id": "30000000-0000-0000-0000-0000000000a0"}'),
      pg_temp.sms('61', '59300002', '{"id": "30000000-0000-0000-0000-0000000000a1", "importe": 50}'),
      pg_temp.sms('62', '59300003', '{"id": "30000000-0000-0000-0000-0000000000a2"}')))
    = 'confirmado a1 discrepancia, confirmado a2 discrepancia, confirmado a3';
  r := public.control_pagos('discrepancia', 0, pg_temp.id('a2'));
  assert (r #>> '{filas,0,discrepancia,importe}')::numeric = 50 and (public.control_resumen() #>> '{pagos,discrepancia}')::int = 2, r::text;
  -- Está bien así: deja de salir, también si el mensaje se manda otra vez.
  perform public.control_aceptar_pago(pg_temp.pago('61'), pg_temp.marca(pg_temp.pago('61')));
  assert pg_temp.llega(pg_temp.sms('61', '59300002', '{"importe": 50}')) = 'confirmado a2';
  perform pg_temp.falla(format('select public.control_aceptar_pago(%L, %L)', pg_temp.pago('61'), pg_temp.marca(pg_temp.pago('61'))), 'PT409');
  -- No lo está: al deshacerlo, el dinero del mensaje sigue ahí y se une a quien pagó.
  r := pg_temp.deshace(p);
  assert r ->> 'medio' = 'transferencia' and r ->> 'telefono' = '59300004' and not r ? 'discrepancia' and pg_temp.queda('a1') = '-10 days', r::text;
  perform pg_temp.une(p, 'a4');
  assert pg_temp.confirma(p, 'a4') ->> 'estado' = 'confirmado' and pg_temp.queda('a4') = '30 days';
  -- Se deshizo antes de llegar el mensaje: tampoco se pierde.
  perform pg_temp.limpio();
  perform pg_temp.a_mano('63', 'a1', 500, null, pg_temp.num('63'));
  assert pg_temp.deshace(pg_temp.pago('63')) ->> 'estado' = 'rechazado';
  assert pg_temp.llega(pg_temp.sms('63', '59300004', '{"id": "30000000-0000-0000-0000-0000000000a3"}')) = 'por_revisar a1 deshecho';
end $$;

-- 7. En automático, el teléfono solo vale si lo lleva un mes o dijo el número. Y se ve al confirmar a mano.
do $$
declare p uuid := pg_temp.pago('70');
begin
  perform pg_temp.limpio(true);
  perform set_config('request.jwt.claims', '', true);
  update public.perfiles set telefono = '+53 5 930 0099' where id = pg_temp.id('a1');
  assert pg_temp.llega(pg_temp.sms('70', '59300099')) = 'por_confirmar a1 telefono_nuevo' and pg_temp.queda('a1') = '-10 days', pg_temp.estado(p);
  perform pg_temp.soy('ad');
  assert public.control_pagos('por_confirmar', 0, pg_temp.id('a1')) #> '{filas,0,razones}' = '["telefono_nuevo"]';
  -- Que pase el tiempo sin decidirlo no lo da por bueno.
  update public.pagos set recibido_en = now() - interval '40 days', fecha = current_date - 40 where id = p;
  perform public.confirmar_pendientes();
  assert pg_temp.estado(p) = 'por_confirmar a1 telefono_nuevo', pg_temp.estado(p);
  -- Dice el número: vale.
  perform pg_temp.soy('a1');
  assert public.avisar_pago(pg_temp.num('70')) ->> 'estado' = 'confirmado', pg_temp.estado(p);
  -- Con el mismo teléfono de siempre, escrito de otra forma, no empieza de nuevo.
  perform set_config('request.jwt.claims', '', true);
  update public.perfiles set telefono = '+53 59300002' where id = pg_temp.id('a2');
  assert pg_temp.llega(pg_temp.sms('71', '59300002')) = 'confirmado a2', pg_temp.estado(pg_temp.pago('71'));
  update public.perfiles set telefono = '+53 5 930 000' || right(id::text, 1) where id in (pg_temp.id('a1'), pg_temp.id('a2'));
end $$;

-- 8. Aplazar o quitar la fecha no gasta lo pagado.
do $$
declare dia timestamptz;
begin
  perform pg_temp.limpio();
  perform pg_temp.a_mano('80', 'a1');
  assert pg_temp.queda('a1') = '30 days';
  perform public.control_cambiar_ajustes('{"cobro_desde": null}');
  -- Pasan 100 días gratis y se vuelve a empezar: su prueba y, después, lo que tenía pagado. A quien no pagó, solo la prueba.
  update public.licencias set hasta = hasta - interval '100 days', guardado_en = guardado_en - interval '100 days' where usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'));
  update public.pagos set resuelto_en = resuelto_en - interval '100 days', hasta_antes = hasta_antes - interval '100 days', hasta_despues = hasta_despues - interval '100 days'
  where id = pg_temp.pago('80');
  perform public.control_cambiar_ajustes('{"cobro_desde": "ahora"}');
  assert pg_temp.queda('a1') = '60 days' and pg_temp.queda('a2') = '30 days', pg_temp.queda('a1')::text;
  -- Aplazarla otra vez antes de gastarlo no lo dobla; pagar más tampoco.
  dia := now() + interval '90 days';
  perform public.control_cambiar_ajustes(jsonb_build_object('cobro_desde', dia));
  assert pg_temp.queda('a1') = '150 days', pg_temp.queda('a1')::text;
  perform public.control_cambiar_ajustes(jsonb_build_object('cobro_desde', dia + interval '10 days'));
  assert pg_temp.queda('a1') = '160 days', pg_temp.queda('a1')::text;
  perform pg_temp.a_mano('81', 'a1', 500, null, null, true);
  assert pg_temp.queda('a1') = '190 days', pg_temp.queda('a1')::text;
  -- Deshacer el que se guardó quita los suyos, y solo los suyos.
  update public.licencias set guardado_en = now() - interval '1 day' where usuario_id = pg_temp.id('a1');
  perform pg_temp.deshace(pg_temp.pago('80'));
  assert pg_temp.queda('a1') = '160 days', pg_temp.queda('a1')::text;
end $$;

-- 9 y 10. Decidir algo que cambió, o repetir una orden, no pisa lo que hizo otro.
do $$
declare p uuid := pg_temp.pago('90'); vio timestamptz; vio2 timestamptz;
begin
  perform pg_temp.limpio();
  perform pg_temp.llega(pg_temp.sms('90', '59300001'));
  vio := pg_temp.marca(p);
  assert (public.control_pagos('por_confirmar', 0, pg_temp.id('a1')) #>> '{filas,0,cambiada_en}')::timestamptz = vio, 'sale entera en la lista';
  -- Volver a compararlo y que quede igual no es un cambio.
  perform public.contrastar_pago(p);
  assert pg_temp.marca(p) = vio;
  perform pg_temp.soy('a2');
  perform public.avisar_pago(pg_temp.num('90'));
  assert pg_temp.estado(p) = 'por_revisar a1 varios_conductores', pg_temp.estado(p);
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select public.control_confirmar_pago(%L, %L, %L)', p, pg_temp.id('a1'), vio), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_confirmar_pago(%L, %L, null)', p, pg_temp.id('a1')), 'PT409', 'cambio');
  -- ad confirma y se le corta; ae lo deshace; el reintento de ad no lo vuelve a confirmar. Lo mismo con las demás órdenes.
  vio := pg_temp.marca(p);
  perform public.control_confirmar_pago(p, pg_temp.id('a1'), vio);
  vio2 := pg_temp.marca(p);
  perform pg_temp.soy('ae');
  perform public.control_deshacer_pago(p, vio2, 'No era');
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select public.control_confirmar_pago(%L, %L, %L)', p, pg_temp.id('a1'), vio), 'PT409', 'cambio');
  perform pg_temp.confirma(p, 'a1');
  perform pg_temp.falla(format('select public.control_deshacer_pago(%L, %L, %L)', p, vio2, 'No era'), 'PT409', 'cambio');
  assert pg_temp.queda('a1') = '30 days';
  perform pg_temp.deshace(p);
  vio := pg_temp.marca(p);
  perform public.control_rechazar_pago(p, vio, 'No es');
  perform pg_temp.soy('ae');
  perform pg_temp.une(p, 'a2');
  perform pg_temp.soy('ad');
  perform pg_temp.falla(format('select public.control_rechazar_pago(%L, %L, %L)', p, vio, 'No es'), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_unir_pago(%L, %L, %L)', p, vio, pg_temp.id('a1')), 'PT409', 'cambio');
  assert pg_temp.estado(p) = 'por_confirmar a2', pg_temp.estado(p);
end $$;

-- 11. Uno que da un error no para a los otros del lote.
do $$
begin
  perform pg_temp.limpio(true);
  -- Una cuenta a medias: es conductor, pero su licencia no lo sabe.
  update public.licencias set conductor_desde = null where usuario_id = pg_temp.id('a2');
  assert pg_temp.llega(jsonb_build_array(pg_temp.sms('110', '59300001'), pg_temp.sms('111', '59300002'), pg_temp.sms('112', '59300003')))
    = 'confirmado a1, por_revisar fallo, confirmado a3', pg_temp.estado(pg_temp.pago('111'));
end $$;

-- 12. El precio se guarda 30 días aunque repita «Ya pagué»; con una transferencia suya sin decidir, lo que haga falta.
do $$
declare debe text;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.avisar_pago();
  perform pg_temp.soy('a2');
  perform public.avisar_pago();
  perform pg_temp.llega(pg_temp.sms('120', '59300002'));
  perform pg_temp.soy('ad');
  perform public.control_guardar_tarifa('30000000-0000-0000-0000-000000000001', '{"importe": 900}');
  update public.pagos_esperados set creado_en = now() - interval '29 days', avisado_en = now() - interval '4 days' where usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'));
  perform pg_temp.soy('a1');
  perform public.avisar_pago();
  assert public.mi_pago() #>> '{plan,importe}' = '500', public.mi_pago()::text;
  update public.pagos_esperados set creado_en = now() - interval '31 days' where usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'));
  assert public.mi_pago() #>> '{plan,importe}' = '900', public.mi_pago()::text;
  perform pg_temp.soy('a2');
  assert public.mi_pago() #>> '{plan,importe}' = '500', public.mi_pago()::text;
end $$;

-- 13. Deshacer dos pagos hechos en pausa, en cualquier orden, la deja como estaba.
do $$
declare p1 uuid := pg_temp.pago('130'); p2 uuid := pg_temp.pago('131'); orden uuid[];
begin
  foreach orden slice 1 in array array[array[p1, p2], array[p2, p1]] loop
    perform pg_temp.limpio();
    perform pg_temp.a_mano('130', 'a1');
    perform pg_temp.a_mano('131', 'a1', 500, null, null, true);
    assert pg_temp.queda('a1') = '60 days';
    perform pg_temp.deshace(orden[1]);
    assert pg_temp.queda('a1') = '30 days', pg_temp.queda('a1')::text;
    perform pg_temp.deshace(orden[2]);
    assert pg_temp.queda('a1') = '-10 days' and pg_temp.causa('a1') = 'sin_pagar', pg_temp.queda('a1')::text;
    assert (select tipo = 'prueba' from public.licencias where usuario_id = pg_temp.id('a1'));
  end loop;
  -- El primero ya se había gastado cuando pagó el segundo, también en pausa: deshacerlo no le quita días al segundo.
  perform pg_temp.limpio();
  perform pg_temp.a_mano('130', 'a1');
  update public.pagos set resuelto_en = now() - interval '50 days', hasta_antes = hasta_antes - interval '50 days', hasta_despues = hasta_despues - interval '50 days' where id = p1;
  update public.licencias set hasta = hasta - interval '50 days' where usuario_id = pg_temp.id('a1');
  perform pg_temp.a_mano('131', 'a1');
  perform pg_temp.deshace(p1);
  assert pg_temp.queda('a1') = '30 days', pg_temp.queda('a1')::text;
  perform pg_temp.deshace(p2);
  assert pg_temp.queda('a1') <= '-20 days', pg_temp.queda('a1')::text;
end $$;

-- 14. Al borrar una cuenta, su nombre no queda en los pagos que luego se unieron a otro.
do $$
declare p uuid := pg_temp.pago('140'); r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.llega(pg_temp.sms('140'));
  perform pg_temp.une(p, 'a4');
  perform pg_temp.confirma(p, 'a4');
  perform public.control_deshacer_pago(p, pg_temp.marca(p), 'No era de Revisa a4');
  r := pg_temp.une(p, 'a1');
  assert r #>> '{cambios,0,detalle}' = 'Revisa a4' and r #>> '{cambios,3,detalle}' = 'Revisa a1', r::text;
  delete from auth.users where id = pg_temp.id('a4');
  r := public.control_pagos(null, 0, pg_temp.id('a1'));
  assert r::text not like '%Revisa a4%' and jsonb_array_length(r #> '{filas,0,cambios}') = 4, r::text;
  assert not exists (select 1 from public.pagos_cambios c where c.pago_id = p and c.detalle like '%a4%');
end $$;

-- El modo automático no se puede encender aún; el tope, ya preparado, deja sin confirmar lo que lo pasa.
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.falla($q$select public.control_cambiar_ajustes('{"pago_automatico": true}')$q$, 'PT409', 'aun_no');
  assert (public.control_cambiar_ajustes('{"pago_automatico": false, "pago_automatico_max": 499}') ->> 'pago_automatico_max')::numeric = 499;
  update public.ajustes set pago_automatico = true;
  assert pg_temp.llega(pg_temp.sms('150', '59300001')) = 'por_confirmar a1', pg_temp.estado(pg_temp.pago('150'));
  assert public.control_cambiar_ajustes('{"pago_automatico_max": 500}') ->> 'pago_automatico' = 'true', 'lo demás se puede cambiar';
  perform public.confirmar_pendientes();
  assert pg_temp.estado(pg_temp.pago('150')) = 'confirmado a1';
  assert public.control_cambiar_ajustes('{"pago_automatico": false}') ->> 'pago_automatico' = 'false', 'apagarlo, siempre';
end $$;

rollback;
\echo '✔ 30_cobro_revision'
