-- Pruebas del aviso al conductor de lo que se decide con su pago (L17): uno por decisión, sin importes ni números, y que un fallo no impide
-- confirmar. Nada sale de verdad: pg_net espera a confirmar, y esto se deshace. Teléfonos, tarjeta y números inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000710' || quien)::uuid $$;
create function pg_temp.pago(n text) returns uuid language sql as $$ select md5('0710' || n)::uuid $$;
create function pg_temp.codigo(quien text) returns text language sql as $$ select 'codigo-de-prueba-0710-' || quien $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0710-' || quien || '@prueba.test')
    || case when quien = 'ad' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;
-- Lo que se iba a mandar desde la última vez que se miró: el tipo y a quién.
create temp table visto (id bigint);
create function pg_temp.sale() returns text language plpgsql as $$
declare r text;
begin
  select coalesce(string_agg((q.b ->> 'tipo') || ':' || (select string_agg(right(x, 2), ',' order by x) from jsonb_array_elements_text(q.b -> 'codigos') x),
      ' ' order by q.id), '') into r
  from (select id, convert_from(body, 'UTF8')::jsonb as b from net.http_request_queue where url = 'https://prueba-0710.test/'
          and id not in (select v.id from visto v)) q;
  insert into visto select id from net.http_request_queue where url = 'https://prueba-0710.test/';
  return r;
end $$;

-- a1 y a2 conductores en pausa sin pagar, cada uno con su teléfono · ad administrador
insert into auth.users (id, email) select pg_temp.id(s), 'prueba-0710-' || s || '@prueba.test' from unnest(array['a1', 'a2', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Avisa ' || s, case when s ~ '\d' then 'conductor' else 'cliente' end::public.rol_usuario, 'Avisapago',
       case when s ~ '\d' then '+53 5 971 000' || right(s, 1) end, s ~ '\d' from unnest(array['a1', 'a2', 'ad']) s;
insert into public.licencias (usuario_id, desde, hasta) select pg_temp.id(s), now() - interval '200 days', now() from unnest(array['a1', 'a2']) s;
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('71000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
\ir _tarjeta.sql
update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30,
  dias_aviso_previo = 15, dias_aviso = '{7,3,1}', pago_automatico = false, pago_automatico_max = null, version_minima = null, comprobar_numero_sms = false;
update public.licencias set conductor_desde = now() - interval '50 days', hasta = now() - interval '10 days', tipo = 'prueba'
where usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'));
update privado.telefonos_desde set desde = now() - interval '60 days' where usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'));
insert into auth.sessions (id, user_id) select pg_temp.pago('s' || s), pg_temp.id(s) from unnest(array['a1', 'a2']) s;
insert into privado.codigos_aviso (sesion, usuario_id, codigo) select pg_temp.pago('s' || s), pg_temp.id(s), pg_temp.codigo(s) from unnest(array['a1', 'a2']) s;
update public.funciones set encendida = true, valores = '{}' where clave = 'avisos';
delete from vault.secrets where name in ('avisos_url', 'avisos_clave');
select vault.create_secret('https://prueba-0710.test/', 'avisos_url'), vault.create_secret('clave-de-prueba', 'avisos_clave') \g /dev/null

create function pg_temp.llega(n text, quien text, dias_antes integer default 0) returns text language sql as $$
  select public.control_recibir_sms(jsonb_build_array(jsonb_build_object('id', pg_temp.pago(n), 'numero', 'FALSO71' || lpad(n, 6, '0'), 'importe', 500,
    'fecha', (now() at time zone 'America/Havana')::date - dias_antes, 'cuenta', '3333', 'telefono', '5971000' || right(quien, 1)))) #>> '{0,estado}';
$$;
create function pg_temp.marca(n text) returns timestamptz language sql as $$ select cambiada_en from public.pagos where id = pg_temp.pago(n) $$;
create function pg_temp.confirma(n text, quien text, dias integer default null) returns void language sql as $$
  select public.control_confirmar_pago(pg_temp.pago(n), pg_temp.id(quien), pg_temp.marca(n), dias) $$;
create function pg_temp.rechaza(n text) returns void language sql as $$ select public.control_rechazar_pago(pg_temp.pago(n), pg_temp.marca(n), 'No llegó') $$;
create function pg_temp.deshace(n text) returns void language sql as $$ select public.control_deshacer_pago(pg_temp.pago(n), pg_temp.marca(n), 'No era') $$;
select pg_temp.soy('ad') \g /dev/null

-- 1. Nadie pone los suyos, y nace encendido.
do $$
begin
  assert not has_function_privilege('authenticated', 'privado.avisar_pago_decidido()', 'execute');
  assert (privado.valores_funcion('avisos') ->> 'avi_pago')::boolean;
end $$;

-- 2. Confirmar avisa una vez; que llegue el SMS o repetir la orden, no. Por Google solo pasa el tipo y el día.
do $$
declare b jsonb; marca timestamptz;
begin
  perform pg_temp.llega('1', 'a1');
  assert pg_temp.sale() = '', 'llegar no es decidir';
  marca := pg_temp.marca('1');
  perform pg_temp.confirma('1', 'a1');
  select convert_from(q.body, 'UTF8')::jsonb into strict b from net.http_request_queue q where q.url = 'https://prueba-0710.test/';
  assert b = jsonb_build_object('tipo', 'pago', 'segundos', 1800, 'codigos', array[pg_temp.codigo('a1')],
    'hasta', to_char((now() + interval '30 days') at time zone 'America/Havana', 'YYYY-MM-DD')), b::text;
  assert pg_temp.sale() = 'pago:a1';
  begin
    perform public.control_confirmar_pago(pg_temp.pago('1'), pg_temp.id('a1'), marca);
  exception when sqlstate 'PT409' then null;
  end;
  perform public.confirmar_pago(pg_temp.pago('1'), null, false);
  perform pg_temp.llega('1', 'a1');
  assert pg_temp.sale() = '', 'repetir no avisa otra vez';
end $$;

-- 3. Deshacerlo avisa; rechazar después lo mismo, no. Y si se vuelve a dar por bueno, sí.
do $$
begin
  perform pg_temp.deshace('1');
  assert pg_temp.sale() = 'pago_mal:a1';
  perform pg_temp.rechaza('1');
  assert pg_temp.sale() = '', 'ya se le dijo';
  perform public.control_unir_pago(pg_temp.pago('1'), pg_temp.marca('1'), pg_temp.id('a1'));
  assert pg_temp.sale() = '', 'decir de quién es no es confirmarlo';
  perform pg_temp.confirma('1', 'a1');
  assert pg_temp.sale() = 'pago:a1';
end $$;

-- 4. Rechazar, al que le toca. Sin dueño, a nadie.
do $$
begin
  perform pg_temp.llega('2', 'a2');
  perform pg_temp.rechaza('2');
  assert pg_temp.sale() = 'pago_mal:a2';
  perform pg_temp.llega('3', 'a9');
  perform pg_temp.rechaza('3');
  assert pg_temp.sale() = '', 'sin dueño';
end $$;

-- 5. Apuntado a mano avisa; repetir la orden o juntarlo con su SMS, no.
do $$
begin
  for i in 1..2 loop
    perform public.control_registrar_pago(pg_temp.pago('4'), pg_temp.id('a2'), 'manual', 500, 'Captura', 30, 'FALSO71900004', true);
  end loop;
  assert pg_temp.sale() = 'pago:a2', 'apuntarlo dos veces avisa una';
  perform pg_temp.llega('5', 'a2');
  perform public.control_juntar_pago(pg_temp.pago('5'), pg_temp.marca('5'), pg_temp.pago('4'), pg_temp.marca('4'));
  assert (select numero from public.pagos where id = pg_temp.pago('4')) = 'FALSO71000005';
  assert pg_temp.sale() = '', 'juntar no avisa';
end $$;

-- 6. El aviso de pago que no aparece: rechazarlo avisa una vez, aunque se repita; reabrirlo, no.
do $$
declare x privado.esperas_pago;
begin
  delete from public.pagos where usuario_id = pg_temp.id('a2');
  delete from privado.esperas_pago where usuario_id = pg_temp.id('a2');
  delete from public.pagos_esperados where usuario_id = pg_temp.id('a2');
  update public.licencias set hasta = now() - interval '10 days', tipo = 'prueba' where usuario_id = pg_temp.id('a2');
  perform pg_temp.soy('a2');
  perform public.mi_pago(true, pg_temp.pago('e1'));
  perform public.avisar_pago('FALSO71000006', pg_temp.pago('e1'));
  perform pg_temp.soy('ad');
  select * into strict x from privado.esperas_pago where usuario_id = pg_temp.id('a2');
  for i in 1..2 loop
    perform public.control_decidir_aviso(x.n, x.cambiada_en, 'rechazar', 'No aparece');
  end loop;
  assert pg_temp.sale() = 'pago_mal:a2';
  perform public.control_decidir_aviso(x.n, (select cambiada_en from privado.esperas_pago where n = x.n), 'reabrir');
  assert pg_temp.sale() = '', 'reabrir no avisa';
end $$;

-- 7. Confirmado solo, también. Con el ajuste quitado o la función apagada, nada.
do $$
begin
  update public.ajustes set pago_automatico = true;
  assert pg_temp.llega('6', 'a2') = 'confirmado';
  assert pg_temp.sale() = 'pago:a2';
  update public.funciones set valores = '{"avi_pago": false}' where clave = 'avisos';
  perform pg_temp.deshace('6');
  assert pg_temp.sale() = '', 'ese está quitado';
  update public.funciones set valores = '{}', encendida = false where clave = 'avisos';
  perform pg_temp.confirma('6', 'a2');
  assert pg_temp.sale() = '', 'apagada';
  update public.funciones set encendida = true where clave = 'avisos';
end $$;

-- 8. Un «no» con el plan al día por otro pago, o con otro suyo por mirar, no es un problema. Si le falta pagar, sí.
create function pg_temp.vence(quien text, en interval) returns void language sql as $$
  update public.licencias set hasta = now() + en where usuario_id = pg_temp.id(quien);
  update public.pagos set hasta_despues = now() + en where usuario_id = pg_temp.id(quien) and estado = 'confirmado';
$$;
do $$
declare x privado.esperas_pago;
begin
  update public.ajustes set pago_automatico = false;
  assert pg_temp.sale() = '' and (select estado from public.pagos where id = pg_temp.pago('6')) = 'confirmado';
  perform pg_temp.llega('7', 'a2');
  perform pg_temp.rechaza('7');
  assert pg_temp.sale() = '', 'duplicado, con el mes pagado';

  -- El aviso de pago, igual.
  perform pg_temp.soy('a2');
  perform public.mi_pago(true, pg_temp.pago('e2'));
  perform public.avisar_pago('FALSO71000099', pg_temp.pago('e2'));
  perform pg_temp.soy('ad');
  select * into strict x from privado.esperas_pago where id = pg_temp.pago('e2');
  perform public.control_decidir_aviso(x.n, x.cambiada_en, 'rechazar', 'Es el mismo');
  assert pg_temp.sale() = '', 'aviso de más';

  -- Confirmado hace 26 días y ya le toca el mes siguiente. El que llega ahora es de ese mes; el que llegó antes de confirmar era doble.
  perform pg_temp.vence('a2', interval '4 days');
  update public.pagos set resuelto_en = now() - interval '26 days' where id = pg_temp.pago('6');
  assert public.le_toca_pagar(pg_temp.id('a2'));
  perform pg_temp.llega('8', 'a2');
  perform pg_temp.llega('9', 'a2');
  update public.pagos set recibido_en = now() - interval '27 days' where id = pg_temp.pago('9');
  perform pg_temp.rechaza('8');
  assert pg_temp.sale() = '', 'le queda otro por mirar';
  perform pg_temp.rechaza('9');
  assert pg_temp.sale() = '', 'doble del mes ya pagado';
  perform pg_temp.llega('10', 'a2');
  perform pg_temp.rechaza('10');
  assert pg_temp.sale() = 'pago_mal:a2', 'le falta pagar el mes siguiente';

  -- Deshacer uno de dos: con el otro sigue al día, hasta que le toca pagar.
  perform pg_temp.llega('11', 'a2');
  perform pg_temp.confirma('11', 'a2');
  perform pg_temp.llega('12', 'a2');
  perform pg_temp.confirma('12', 'a2');
  assert pg_temp.sale() = 'pago:a2 pago:a2';
  perform pg_temp.deshace('12');
  assert pg_temp.sale() = '', 'sigue al día';
  perform pg_temp.deshace('11');
  assert public.le_toca_pagar(pg_temp.id('a2'));
  assert pg_temp.sale() = 'pago_mal:a2', 'creía tener más días';
  perform pg_temp.confirma('11', 'a2');
  assert pg_temp.sale() = 'pago:a2';
end $$;

-- 8b. Una parte no es un problema ni un pago completo: aviso propio, uno, sin importes ni día. Completarla sí es «pago».
do $$
declare b jsonb;
begin
  perform public.control_registrar_pago(pg_temp.pago('14'), pg_temp.id('a2'), 'efectivo', 300, 'En mano', p_otro_mas => true);
  select convert_from(q.body, 'UTF8')::jsonb into strict b from net.http_request_queue q
  where q.url = 'https://prueba-0710.test/' and q.id not in (select v.id from visto v);
  assert b = jsonb_build_object('tipo', 'pago_parte', 'segundos', 1800, 'codigos', array[pg_temp.codigo('a2')]), b::text;
  assert pg_temp.sale() = 'pago_parte:a2';
  perform public.confirmar_pago(pg_temp.pago('14'), null, false);
  assert pg_temp.sale() = '', 'repetir no avisa otra vez';
  perform public.control_registrar_pago(pg_temp.pago('15'), pg_temp.id('a2'), 'efectivo', 200, 'El resto', p_otro_mas => true);
  assert pg_temp.sale() = 'pago:a2';
  update public.funciones set valores = '{"avi_pago": false}' where clave = 'avisos';
  perform public.control_registrar_pago(pg_temp.pago('16'), pg_temp.id('a2'), 'efectivo', 100, 'Del siguiente', p_otro_mas => true);
  assert (select parte from public.pagos where id = pg_temp.pago('16')) and pg_temp.sale() = '', 'quitado, tampoco';
  perform pg_temp.deshace('16');
  update public.funciones set valores = '{}' where clave = 'avisos';
end $$;

-- 9. Si mandarlo falla, o falla lo que decide si toca, el pago se confirma o se rechaza igual.
alter function public.le_toca_pagar(uuid) rename to le_toca_pagar_rota;
do $$
begin
  perform pg_temp.llega('13', 'a2');
  perform pg_temp.rechaza('13');
  assert (select estado from public.pagos where id = pg_temp.pago('13')) = 'rechazado';
  assert pg_temp.sale() = '';
end $$;
alter function public.le_toca_pagar_rota(uuid) rename to le_toca_pagar;
alter table privado.codigos_aviso rename to codigos_aviso_rota;
do $$
begin
  perform pg_temp.deshace('6');
  perform pg_temp.confirma('6', 'a2');
  assert (select estado from public.pagos where id = pg_temp.pago('6')) = 'confirmado';
  assert (select hasta > now() + interval '29 days' from public.licencias where usuario_id = pg_temp.id('a2'));
end $$;
rollback;
\echo '✔ 71 aviso de lo que se decide con un pago'
