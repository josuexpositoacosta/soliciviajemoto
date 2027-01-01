-- Pagos mal rellenados (docs/18-pago-directo.md, L9): cada casilla equivocada, de principio a fin. Teléfonos, tarjetas y números inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000710' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0710-' || quien || '@prueba.test')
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
-- a1 y a2 conductores en pausa sin pagar · ad administrador
insert into auth.users (id, email) select pg_temp.id(s), 'prueba-0710-' || s || '@prueba.test' from unnest(array['a1', 'a2', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Relleno ' || s, case when s ~ '\d' then 'conductor' else 'cliente' end::public.rol_usuario, 'Rellenolandia',
       case when s ~ '\d' then '+53 5 971 000' || right(s, 1) end, s ~ '\d' from unnest(array['a1', 'a2', 'ad']) s;
insert into public.licencias (usuario_id, desde, hasta) select pg_temp.id(s), now() - interval '200 days', now() from unnest(array['a1', 'a2']) s;
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('71000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
\ir _tarjeta.sql
-- Con los días en dos partes dichos por el administrador. Los que se dan al completar: 74_reglas_del_pago.sql.
update public.funciones set valores = '{"pago_a_mano": "solo", "dos_partes": "decide_admin"}' where clave = 'pago';

-- Todo lo que se confirma solo está encendido: si algo no cuadra, ni así.
create function pg_temp.limpio() returns void language plpgsql as $$
declare todos uuid[] := array[pg_temp.id('a1'), pg_temp.id('a2')];
begin
  delete from privado.esperas_pago where usuario_id = any (todos);
  delete from public.pagos where usuario_id = any (todos) or numero like 'FALSO71%';
  delete from public.avisos_pago where usuario_id = any (todos);
  delete from public.pagos_esperados where usuario_id = any (todos);
  update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30,
    dias_aviso_previo = 15, dias_aviso = '{7,3,1}', pago_automatico = true, pago_automatico_max = null, version_minima = null;
  update public.licencias set conductor_desde = now() - interval '50 days', hasta = now() - interval '10 days', tipo = 'prueba', sin_prueba = false,
    guardado = '0', guardado_en = null where usuario_id = any (todos);
  update privado.telefonos_desde set desde = now() - interval '60 days' where usuario_id = any (todos);
  perform pg_temp.soy('ad');
end $$;
create function pg_temp.pago(n text) returns uuid language sql as $$ select md5('relleno' || n)::uuid $$;
create function pg_temp.num(n text) returns text language sql as $$ select 'FALSO71' || lpad(n, 6, '0') $$;
create function pg_temp.sms(n text, importe numeric default 500, telefono text default null, cambios jsonb default '{}') returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('id', pg_temp.pago(n), 'numero', pg_temp.num(n), 'importe', importe,
    'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333', 'telefono', telefono)) || cambios;
$$;
-- Llega a control el SMS de quien cobra: estado, de quién y qué no cuadra.
create function pg_temp.llega(uno jsonb) returns text language plpgsql as $$
declare r text;
begin
  perform pg_temp.soy('ad');
  select concat_ws(' ', x ->> 'estado', right(x ->> 'conductor', 2), (select string_agg(z, '+') from jsonb_array_elements_text(x -> 'razones') z)) into r
  from jsonb_array_elements(public.control_recibir_sms(jsonb_build_array(uno))) x;
  return r;
end $$;
-- Ese conductor abre el pago y manda lo que leyó en su SMS. [dice]: lo que no cuadra.
create function pg_temp.avisa(quien text, n text, dice jsonb default '{}', origen text default 'sms') returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy(quien);
  perform public.mi_pago(false, pg_temp.pago(quien || n));
  r := public.avisar_pago(p_numero => pg_temp.num(n), p_id => pg_temp.pago(quien || n), p_respuesta => 'si', p_origen => origen,
    p_importe => coalesce((dice ->> 'importe')::numeric, 500), p_moneda => dice ->> 'moneda', p_tarjeta_fin => dice ->> 'tarjeta');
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
create function pg_temp.lista(quien text) returns jsonb language sql as $$ select public.control_lista_espera(0, null, pg_temp.id(quien)) #> '{filas,0}' $$;
create function pg_temp.marca(p uuid) returns timestamptz language sql as $$ select cambiada_en from public.pagos where id = p $$;
create function pg_temp.confirma(p text, quien text, dias integer default null) returns jsonb language sql as $$
  select public.control_confirmar_pago(pg_temp.pago(p), pg_temp.id(quien), pg_temp.marca(pg_temp.pago(p)), dias) $$;
create function pg_temp.queda(quien text) returns interval language sql as $$
  select z.vence - now() from public.licencias l, public.ajustes a, public.plazo_licencia(l, a) z where l.usuario_id = pg_temp.id(quien);
$$;

-- 0. Sin fallos y sin «El destinatario recibe mi número»: se une por el número de su SMS, y se confirma solo si así está puesto.
do $$
begin
  perform pg_temp.limpio();
  assert pg_temp.avisa('a1', '1') ->> 'espera' = 'esperando';
  assert pg_temp.llega(pg_temp.sms('1')) = 'confirmado a1' and pg_temp.queda('a1') = '30 days';
  -- El mismo pago no sirve para otro.
  assert pg_temp.avisa('a2', '1') ->> 'estado' = 'rechazado' and pg_temp.queda('a2') = '-10 days';
  -- Sin número de nadie: no se pierde, y se propone a quien avisó de ese importe.
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.avisar_pago(null, pg_temp.pago('a1'), 'si');
  assert pg_temp.llega(pg_temp.sms('2')) = 'por_revisar sin_conductor';
  assert public.control_pagos('por_revisar') @> jsonb_build_object('filas', jsonb_build_array(jsonb_build_object('numero', pg_temp.num('2'),
    'puede_ser', jsonb_build_object('filas', jsonb_build_array(jsonb_build_object('id', pg_temp.id('a1')))))));
end $$;

-- 1. El móvil a confirmar equivocado: el dinero está, su SMS no llega a control. Se sigue buscando, lo apunta quien cobra y ya no vale para nadie más.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '10');
  r := pg_temp.lista('a1');
  assert r ->> 'estado' = 'esperando' and r ->> 'numero' = pg_temp.num('10') and not r ?| array['dice_importe', 'dice_tarjeta'], r::text;
  perform public.control_registrar_pago(pg_temp.pago('10'), pg_temp.id('a1'), 'manual', 500, 'Lo vi en mis operaciones', null, pg_temp.num('10'));
  assert pg_temp.queda('a1') = '30 days' and pg_temp.avisa('a1', '10') ->> 'estado' = 'confirmado';
  assert pg_temp.avisa('a2', '10') ->> 'estado' = 'rechazado';
  perform pg_temp.falla($q$select public.control_registrar_pago(pg_temp.pago('11'), pg_temp.id('a2'), 'manual', 500, 'Otra vez', null, pg_temp.num('10'))$q$,
    'PT409', 'numero_usado');
  -- Si su SMS aparece más tarde, es el mismo.
  assert pg_temp.llega(pg_temp.sms('10')) = 'confirmado a1' and (select count(*) from public.pagos where numero = pg_temp.num('10')) = 1;
  assert pg_temp.queda('a1') = '30 days';
end $$;

-- 2. A otra tarjeta: no se da por pagado, lo mira una persona desde el primer momento y se sabe a cuál fue.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  r := pg_temp.avisa('a1', '20', '{"tarjeta": "9999"}');
  assert r ->> 'estado' = 'en_revision' and r ->> 'espera' = 'a_mano', r::text;
  assert pg_temp.avisa('a1', '20', '{"tarjeta": "9999"}') = r, 'repetido';
  -- Otro envío del mismo número que no lo sabe no lo borra.
  assert pg_temp.avisa('a1', '20') ->> 'espera' = 'a_mano';
  r := pg_temp.lista('a1');
  assert r ->> 'dice_tarjeta' = '9999' and r ->> 'estado' = 'a_mano' and not r ?| array['dice_importe', 'dice_moneda'], r::text;
  r := pg_temp.ve('a1');
  assert r #> '{avisos,0,no_cuadra}' = '{"tarjeta": "9999"}' and not r ? 'cobro', r::text;
  assert not exists (select 1 from public.pagos where usuario_id = pg_temp.id('a1')) and pg_temp.queda('a1') = '-10 days';
  -- Pone después el del pago bueno: se ve en control, y lo de antes sigue sin aclarar hasta que ese pago llega.
  perform pg_temp.soy('a1');
  r := public.avisar_pago(pg_temp.num('21'), pg_temp.pago('a120'), 'si', 'sms', p_importe => 500);
  assert r ->> 'espera' = 'a_mano' and pg_temp.ve('a1') #> '{avisos,0,no_cuadra}' = '{"tarjeta": "9999"}', r::text;
  assert pg_temp.lista('a1') @> jsonb_build_object('numero', pg_temp.num('21'), 'dice_tarjeta', '9999'), pg_temp.lista('a1')::text;
  assert pg_temp.llega(pg_temp.sms('21')) = 'confirmado a1';
  -- La nuestra no es otra, y unas cifras que no se entienden no estropean el aviso.
  perform pg_temp.limpio();
  assert pg_temp.avisa('a1', '22', '{"tarjeta": "3333"}') ->> 'espera' = 'esperando' and pg_temp.avisa('a2', '23', '{"tarjeta": "99", "moneda": "?"}') ->> 'espera' = 'esperando';
  -- El SMS de quien cobra dice una que no es la de cobro, o ninguna: tampoco se confirma solo.
  assert pg_temp.llega(pg_temp.sms('22', cambios => '{"cuenta": "9999"}')) = 'por_revisar a1 cuenta';
  assert pg_temp.llega(pg_temp.sms('23', cambios => '{"cuenta": null}')) = 'por_revisar a2 cuenta';
end $$;

-- 3. De menos y de más, con y sin su número: consta lo que llegó, no se confirma solo y los días los dice el administrador.
do $$
declare r jsonb; cuanto numeric; con text;
begin
  foreach cuanto in array array[300, 700] loop
    foreach con in array array[null, '59710001'] loop
      perform pg_temp.limpio();
      perform pg_temp.avisa('a1', '30', jsonb_build_object('importe', cuanto));
      assert (pg_temp.lista('a1') ->> 'dice_importe')::numeric = cuanto;
      assert pg_temp.llega(pg_temp.sms('30', cuanto, con)) = 'por_revisar a1 importe', concat_ws(' ', cuanto, con);
      r := pg_temp.ve('a1') #> '{avisos,0}';
      assert (r #>> '{no_cuadra,importe}')::numeric = cuanto and not r -> 'no_cuadra' ? 'moneda' and (r ->> 'importe')::numeric = 500, r::text;
      perform pg_temp.falla($q$select pg_temp.confirma('30', 'a1')$q$, '22023', 'faltan_dias');
      perform pg_temp.confirma('30', 'a1', 18);
      assert pg_temp.queda('a1') = '18 days' and not coalesce(pg_temp.ve('a1') #> '{avisos,0}' ? 'no_cuadra', false);
    end loop;
  end loop;
  -- No leyó su SMS, pero el teléfono dice que es suyo: también se le puede decir cuánto llegó.
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.avisar_pago(null, pg_temp.pago('a1'), 'si');
  assert pg_temp.llega(pg_temp.sms('31', 300, '59710001')) = 'por_revisar a1 importe' and pg_temp.ve('a1') #>> '{avisos,0,no_cuadra,importe}' = '300';
  -- De menos, sin número de móvil y con el número de la lista, que en el otro banco es distinto: se propone por lo que dijo que pagó.
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '32', '{"importe": 300}', 'lista');
  perform pg_temp.avisa('a2', '33', '{}', 'lista');
  assert pg_temp.llega(pg_temp.sms('34', 300)) = 'por_revisar sin_conductor';
  select f into r from jsonb_array_elements(public.control_pagos('por_revisar') -> 'filas') f where f ->> 'numero' = pg_temp.num('34');
  assert jsonb_array_length(r #> '{puede_ser,filas}') = 1 and r #>> '{puede_ser,filas,0,id}' = pg_temp.id('a1')::text, r::text;
end $$;

-- 4. En otra moneda: aunque el número sea el mismo importe, ni solo ni sin que digan los días.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  assert pg_temp.avisa('a1', '40', '{"moneda": "usd"}') ->> 'espera' = 'a_mano';
  assert pg_temp.lista('a1') ->> 'dice_moneda' = 'USD';
  assert pg_temp.ve('a1') #> '{avisos,0,no_cuadra}' = '{"moneda": "USD"}';
  assert pg_temp.llega(pg_temp.sms('40', cambios => '{"moneda": "USD"}')) = 'por_revisar a1 importe';
  r := pg_temp.ve('a1') #> '{avisos,0,no_cuadra}';
  assert r = '{"importe": 500, "moneda": "USD"}', r::text;
  perform pg_temp.falla($q$select pg_temp.confirma('40', 'a1')$q$, '22023', 'faltan_dias');
  -- Sin su aviso, no se propone a quien pagó en CUP.
  perform pg_temp.limpio();
  perform pg_temp.avisa('a2', '41', '{}', 'lista');
  perform pg_temp.llega(pg_temp.sms('42', cambios => '{"moneda": "USD"}'));
  select f into r from jsonb_array_elements(public.control_pagos('por_revisar') -> 'filas') f where f ->> 'numero' = pg_temp.num('42');
  assert r #> '{razones}' ? 'sin_conductor' and not r ? 'puede_ser', r::text;
end $$;

-- 5. En dos partes: las dos constan, ninguna se confirma sola y los días se suman una vez cada una.
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '50', '{"importe": 300}');
  assert pg_temp.llega(pg_temp.sms('50', 300)) = 'por_revisar a1 importe';
  perform pg_temp.avisa('a1', '51', '{"importe": 200}');
  assert pg_temp.llega(pg_temp.sms('51', 200)) = 'por_revisar a1 importe+doble';
  perform pg_temp.confirma('50', 'a1', 18);
  perform pg_temp.confirma('51', 'a1', 12);
  assert pg_temp.queda('a1') = '30 days' and (select count(*) from public.pagos where usuario_id = pg_temp.id('a1') and estado = 'confirmado') = 2;
  -- Si nadie da el número de la segunda y no trae teléfono, tampoco se pierde.
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '52', '{"importe": 300}');
  perform pg_temp.llega(pg_temp.sms('52', 300));
  assert pg_temp.llega(pg_temp.sms('53', 200)) = 'por_revisar sin_conductor';
end $$;

-- 6. Repite el pago porque creyó que falló: uno cuenta, el otro no se confirma solo ni se pierde, y no se le da a otro.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '60');
  assert pg_temp.llega(pg_temp.sms('60')) = 'confirmado a1';
  perform pg_temp.soy('a1');
  r := public.avisar_pago(pg_temp.num('61'), pg_temp.pago('a161'), 'si', 'sms', p_importe => 500);
  assert r ->> 'estado' = 'en_revision', r::text;
  assert pg_temp.llega(pg_temp.sms('61')) = 'por_revisar a1 doble' and pg_temp.queda('a1') = '30 days';
  perform pg_temp.avisa('a2', '61');
  assert (select string_agg(x.numero || ' ' || x.estado, ',' order by x.numero) from public.pagos x where x.numero in (pg_temp.num('60'), pg_temp.num('61')))
    = pg_temp.num('60') || ' confirmado,' || pg_temp.num('61') || ' por_revisar';
  assert pg_temp.queda('a2') = '-10 days' and pg_temp.queda('a1') = '30 days';
end $$;

-- 7. La app de antes, que no dice nada de esto, recibe lo mismo.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  r := public.avisar_pago(pg_temp.num('70'), pg_temp.pago('a170'), 'si', 'sms', null, 500, null, 60);
  assert r ->> 'espera' = 'esperando' and public.avisar_pago(pg_temp.num('70')) = '{"estado": "en_revision"}', r::text;
  assert not pg_temp.ve('a1') #> '{avisos,0}' ? 'no_cuadra';
  assert has_function_privilege('authenticated', 'public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)', 'execute') and not has_function_privilege('anon', 'public.avisar_pago(text, uuid, text, text, uuid, numeric, uuid, integer, text, text)', 'execute');
end $$;

-- 8. La tarjeta se retira a mitad de un pago: quien la vio pagó bien siempre, y los demás, siete días.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  delete from privado.tarjetas_vistas where usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'));
  perform pg_temp.soy('a1');
  perform public.mi_pago(false, pg_temp.pago('a180'));
  perform pg_temp.soy('ad');
  update privado.tarjetas_cobro set retirada_en = now() - interval '7 days', gracia_dias = 7 where cifras = '3333';
  insert into privado.tarjetas_cobro (id, numero, cifras, telefono) values (gen_random_uuid(), '0000111122224444', '4444', '50000000');
  assert pg_temp.ve('a1') -> 'tarjetas_valen' = '["3333"]' and pg_temp.ve('a2') #>> '{cobro,tarjeta}' = '0000111122224444';
  foreach r in array array[pg_temp.avisa('a1', '80', '{"tarjeta": "3333"}'), pg_temp.avisa('a2', '81', '{"tarjeta": "3333"}')] loop
    assert r ->> 'espera' = 'esperando', r::text;
  end loop;
  assert not pg_temp.ve('a1') #> '{avisos,0}' ? 'no_cuadra' and not pg_temp.lista('a1') ? 'dice_tarjeta';
  -- Acabados los siete días: a quien la vio le sigue valiendo; a quien no, solo si pagó antes y lo manda tarde.
  perform pg_temp.limpio();
  update privado.tarjetas_cobro set retirada_en = now() - interval '9 days' where cifras = '3333';
  assert pg_temp.avisa('a1', '82', '{"tarjeta": "3333"}') ->> 'espera' = 'esperando';
  perform pg_temp.soy('a2');
  assert not public.mi_pago(false, pg_temp.pago('a283')) ? 'tarjetas_valen';
  r := public.avisar_pago(pg_temp.num('83'), pg_temp.pago('a283'), 'si', 'sms', p_hace_s => 3 * 86400, p_tarjeta_fin => '3333');
  assert r ->> 'espera' = 'esperando', r::text;
  perform pg_temp.limpio();
  assert pg_temp.avisa('a2', '84', '{"tarjeta": "3333"}') ->> 'espera' = 'a_mano';
  assert pg_temp.ve('a2') #>> '{avisos,0,no_cuadra,tarjeta}' = '3333';
  -- Si vuelve a estar en uso, deja de decirse.
  update privado.tarjetas_cobro set retirada_en = null, gracia_dias = null where cifras = '3333';
  assert not pg_temp.ve('a2') #> '{avisos,0}' ? 'no_cuadra';
  -- La lista de operaciones no dice la tarjeta, y lo que no son cuatro cifras no cuenta.
  perform pg_temp.limpio();
  assert pg_temp.avisa('a1', '85', '{"tarjeta": "9999"}', 'lista') ->> 'espera' = 'esperando';
  assert pg_temp.avisa('a2', '86', '{"tarjeta": "9200111122229999"}') ->> 'espera' = 'esperando';
  assert not has_function_privilege('authenticated', 'privado.otra_tarjeta(privado.esperas_pago, text, date)', 'execute');
end $$;

rollback;
\echo '✔ 71_pagos_mal_rellenados'
