-- Pruebas de las tarjetas de cobro (8B6): varias con su teléfono, la gracia de la retirada, la que se le enseñó a cada uno, el historial y el
-- aviso a los demás administradores. Tarjetas, teléfonos y nombres inventados. simultaneas.sh la pasa también en Actions.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000370' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0370-' || quien || '@prueba.test')
    || case when quien in ('ad', 'ae') then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
$$;
create function pg_temp.falla(orden text, codigo text, detalle text default null) returns void language plpgsql as $$
declare hubo text; el_detalle text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, el_detalle = pg_exception_detail;
  end;
  assert hubo is not distinct from codigo and (detalle is null or detalle = el_detalle),
    format('esperaba %s %s y hubo %s %s en: %s', codigo, detalle, hubo, el_detalle, orden);
end $$;

-- a1 a a4 deben ya su plan · c1 cliente · ad y ae administradores
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0370-' || s || '@prueba.test', case when s in ('ad', 'ae') then '{"rol": "admin"}' else '{}' end::jsonb
from unnest(array['a1', 'a2', 'a3', 'a4', 'c1', 'ad', 'ae']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Cobro ' || s, case when s ~ '^a\d$' then 'conductor' else 'cliente' end::public.rol_usuario, 'Cobrolandia',
       case when s ~ '^a\d$' then '+53 5 937 000' || right(s, 1) end, s ~ '^a\d$'
from unnest(array['a1', 'a2', 'a3', 'a4', 'c1', 'ad', 'ae']) s;
insert into public.licencias (usuario_id, desde, hasta)
select p.id, now(), now() + interval '30 days' from public.perfiles p where p.ciudad = 'Cobrolandia';
update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, pago_automatico = false,
  comprobar_numero_sms = false where unica;
update public.licencias l set desde = now() - interval '50 days', conductor_desde = now() - interval '50 days', sin_prueba = false,
  hasta = now() + interval '1 day' where l.usuario_id in (select p.id from public.perfiles p where p.ciudad = 'Cobrolandia' and p.rol = 'conductor');
select public.apuntar_telefono(p.id, p.telefono) from (select * from public.perfiles where ciudad = 'Cobrolandia' and rol = 'conductor' order by id) p;
update privado.telefonos_desde set desde = now() - interval '50 days' where usuario_id in (select id from public.perfiles where ciudad = 'Cobrolandia');
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('37000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
update public.funciones set valores = '{}' where clave = 'pago';
\ir _tarjeta.sql
update privado.tarjetas_cobro set id = '37000000-0000-0000-0000-0000000000a1', titular = 'Titular Inventado';
delete from privado.contactos_ayuda;
insert into privado.contactos_ayuda (id, canal, dato, orden) values (gen_random_uuid(), 'whatsapp', '5350000001', 1);
delete from privado.novedades;

create function pg_temp.t(n text) returns uuid language sql as $$ select ('37000000-0000-0000-0000-0000000000' || n)::uuid $$;
create function pg_temp.marca() returns timestamptz language sql security definer as $$ select tarjetas_en from privado.datos_cobro $$;
-- Como la app: con la marca de la lista que tiene delante.
create function pg_temp.guarda(n text, datos jsonb, en_lugar_de text default null) returns jsonb language sql as $$
  select public.control_guardar_tarjeta(pg_temp.t(n), pg_temp.marca(), datos, pg_temp.t(en_lugar_de)) $$;
create function pg_temp.no_guarda(n text, datos jsonb, codigo text, detalle text default null, en_lugar_de text default null) returns void language sql as $$
  select pg_temp.falla(format('select pg_temp.guarda(%L, %L, %L)', n, datos, en_lugar_de), codigo, detalle) $$;
-- «3333* 4444 -5555»: por orden, con * la que se enseña y con - las retiradas.
create function pg_temp.lista() returns text language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_tarjetas();
  perform set_config('request.jwt.claims', antes, true);
  return (select string_agg(case when (x ->> 'activa')::boolean then '' else '-' end || coalesce(x ->> 'cifras', '?')
    || case when x ? 'primera' then '*' else '' end, ' ' order by n) from jsonb_array_elements(r -> 'tarjetas') with ordinality y(x, n));
end $$;
create function pg_temp.avisos(quien text) returns text language sql security definer as $$
  select string_agg(n.texto, ' | ' order by n.id) from privado.novedades n where n.usuario_id = pg_temp.id(quien) and n.app = 'control' and n.tipo = 'tarjeta_cobro' $$;
create function pg_temp.olvida_avisos() returns void language sql security definer as $$ delete from privado.novedades $$;
create function pg_temp.historial() returns integer language sql security definer as $$
  select count(*)::integer from public.ajustes_cambios where quien in (pg_temp.id('ad'), pg_temp.id('ae')) $$;
-- La tarjeta se retiró hace unos días.
create function pg_temp.hace(cifra text, dias integer) returns void language sql security definer as $$
  update privado.tarjetas_cobro set retirada_en = now() - make_interval(days => dias) where cifras = cifra $$;
create function pg_temp.vio(quien text, dias integer) returns void language sql security definer as $$
  update privado.tarjetas_vistas set vista_en = now() - make_interval(days => dias) where usuario_id = pg_temp.id(quien) $$;
-- Llega la transferencia de ese conductor a esa tarjeta, hecha hace unos días. Dice si la tarjeta vale.
create function pg_temp.paga(n text, quien text, cifra text, dias integer default 0) returns text language plpgsql as $$
declare antes text := current_setting('request.jwt.claims', true); r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_recibir_sms(jsonb_build_array(jsonb_build_object('id', md5('0370' || n)::uuid, 'numero', 'FALSO37' || lpad(n, 6, '0'), 'importe', 500,
    'fecha', (now() at time zone 'America/Havana')::date - dias, 'cuenta', cifra, 'telefono', '5937000' || right(quien, 1))));
  perform set_config('request.jwt.claims', antes, true);
  return case when r #> '{0,razones}' ? 'cuenta' then 'no vale' else 'vale' end;
end $$;
create function pg_temp.sin_pagos() returns void language sql security definer as $$
  delete from privado.esperas_pago; delete from public.pagos where numero like 'FALSO37%'; delete from privado.tarjetas_vistas $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. Solo un administrador; las tablas y las piezas de dentro, nadie. Y todo sigue sin encender el cobro.
do $$
declare quien text; orden text;
begin
  foreach orden in array array['public.control_tarjetas()', 'public.control_guardar_tarjeta(gen_random_uuid(), now(), ''{}'')',
    'public.control_ordenar_tarjetas(now(), ''{}'')'] loop
    foreach quien in array array['a1', 'c1'] loop
      perform pg_temp.soy(quien);
      perform pg_temp.falla('select ' || orden, '42501');
    end loop;
    set local role anon;
    perform pg_temp.falla('select ' || orden, '42501');
    set local role authenticated;
  end loop;
  perform pg_temp.soy('ad');
  foreach orden in array array['* from privado.tarjetas_cobro', '* from privado.tarjetas_vistas', '* from privado.tarjeta_en_uso()',
    'privado.tarjeta_vale(''3333'', now()::date, auth.uid())', 'privado.apuntar_cobro(''[]'')', 'privado.retirar_tarjeta(auth.uid())',
    'privado.cerrar_cambio_tarjetas(null, null)'] loop
    perform pg_temp.falla('select ' || orden, '42501');
  end loop;
end $$;

-- 2. Las apps instaladas: lo mismo que antes, letra por letra, con la tarjeta de hoy.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('ad');
  assert public.control_datos_cobro() = '{"tarjeta": "0000111122223333", "titular": "Titular Inventado", "telefono": "50000000", "whatsapp": "5350000001"}',
    public.control_datos_cobro()::text;
  perform pg_temp.soy('a1');
  r := public.mi_pago();
  assert r -> 'cobro' = '{"tarjeta": "0000111122223333", "titular": "Titular Inventado", "telefono": "50000000"}' and r ->> 'whatsapp' = '5350000001', r::text;
  assert (select array_agg(k order by k) from jsonb_object_keys(r) k) = '{cobro,debe,para,plan,vence,whatsapp}', r::text;
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select public.mi_pago(true)', '23514');
end $$;

-- 3. La lista: la de hoy es la primera, y del número solo salen 4 cifras.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_tarjetas();
  assert r - 'cambios' - 'cambiada_en' = jsonb_build_object('gracia_dias', 7, 'tarjetas', jsonb_build_array(jsonb_build_object('id', pg_temp.t('a1'),
    'nombre', 'Principal', 'cifras', '3333', 'titular', 'Titular Inventado', 'telefono', '50000000', 'activa', true, 'primera', true))), r::text;
  assert (r ->> 'cambiada_en')::timestamptz = pg_temp.marca(), 'la marca llega entera';
end $$;

-- 4. Poner otra: va detrás, con su teléfono. Repetir la orden no duplica, ni con la marca ya vieja.
do $$
declare
  marca timestamptz := pg_temp.marca();
  datos constant jsonb := '{"nombre": " Segunda ", "banco": "Banco Inventado", "numero": "0000 1111-2222 4444", "titular": "Otra Inventada", "telefono": "+53 5000 0009"}';
  n integer := pg_temp.historial();
  r jsonb;
begin
  perform pg_temp.soy('ad');
  r := public.control_guardar_tarjeta(pg_temp.t('b1'), marca, datos);
  assert pg_temp.lista() = '3333* 4444' and r #> '{tarjetas,1}' = jsonb_build_object('id', pg_temp.t('b1'), 'nombre', 'Segunda', 'banco', 'Banco Inventado',
    'cifras', '4444', 'titular', 'Otra Inventada', 'telefono', '50000009', 'activa', true), r::text;
  assert public.control_guardar_tarjeta(pg_temp.t('b1'), marca, datos) = r, 'repetida';
  assert pg_temp.historial() = n + 3, 'tarjeta, teléfono y titular, una vez';
  assert pg_temp.avisos('ad') is null, 'a quien lo hizo, no';
  assert pg_temp.avisos('ae') = 'prueba-0370-ad@prueba.test cambió dónde se cobra. Tarjeta: nada → •••• 4444. Teléfono: nada → •••• 0009. Titular: nada → Otra Inventada',
    pg_temp.avisos('ae');
  assert pg_temp.avisos('a1') is null and pg_temp.avisos('c1') is null, 'a nadie más';
  -- La misma orden con otra marca, después de que otro la cambiara, no pisa.
  perform pg_temp.guarda('b1', '{"titular": "Tercera Inventada"}');
  perform pg_temp.falla(format('select public.control_guardar_tarjeta(%L, %L, %L)', pg_temp.t('b1'), marca, datos), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_guardar_tarjeta(%L, null, %L)', pg_temp.t('b1'), datos), 'PT409', 'cambio');
  -- El conductor sigue viendo la primera, y la app de control de antes también.
  assert public.control_datos_cobro() ->> 'tarjeta' = '0000111122223333';
  perform pg_temp.soy('a1');
  assert public.mi_pago() #>> '{cobro,tarjeta}' = '0000111122223333';
end $$;

-- 5. Lo que no vale.
do $$
begin
  perform pg_temp.soy('ad');
  perform pg_temp.no_guarda('b2', '{"nombre": "Otra", "numero": "000011112222555", "telefono": "50000000"}', '22023', 'numero');
  perform pg_temp.no_guarda('b2', '{"nombre": "Otra", "telefono": "50000000"}', '22023', 'numero');
  perform pg_temp.no_guarda('b2', '{"nombre": "Otra", "numero": "0000111122225555"}', '22023', 'telefono');
  perform pg_temp.no_guarda('b2', '{"numero": "0000111122225555", "telefono": "50000000"}', '22023', 'nombre');
  perform pg_temp.no_guarda('b2', '{"nombre": "0000 1111 2222 5555", "numero": "0000111122225555", "telefono": "50000000"}', '22023', 'nombre');
  perform pg_temp.no_guarda('b2', '{"nombre": "Otra", "banco": "B", "numero": "0000111122225555", "telefono": "50000000"}', '22023', 'banco');
  perform pg_temp.no_guarda('b2', '{"nombre": "Otra", "saldo": "5"}', '22023');
  perform pg_temp.no_guarda('b2', '{"nombre": "Otra", "numero": 1111222233335555, "telefono": "50000000"}', '22023');
  perform pg_temp.no_guarda('b2', '{"activa": "si"}', '22023');
  perform pg_temp.no_guarda('b2', '{"activa": false}', 'PT409', 'retirada');
  -- El SMS solo trae 4 cifras: dos iguales no se distinguirían.
  perform pg_temp.no_guarda('b2', '{"nombre": "Otra", "numero": "9999111122223333", "telefono": "50000000"}', 'PT409', 'mismas_cifras');
  perform pg_temp.no_guarda('b2', '{"nombre": "Otra", "numero": "0000111122223333", "telefono": "50000000"}', 'PT409', 'ya_esta');
  -- Una fila es una tarjeta: el número no se cambia, se pone otra en su lugar. Corregir una cifra del medio, sí.
  perform pg_temp.no_guarda('a1', '{"numero": "0000111122225555"}', 'PT409', 'otro_numero');
  perform pg_temp.no_guarda('a1', '{"numero": null}', '22023', 'numero');
  perform pg_temp.no_guarda('a1', '{"telefono": ""}', '22023', 'telefono');
  perform pg_temp.guarda('a1', '{"numero": "0000111122323333"}');
  assert public.control_tarjetas() #>> '{cambios,0,despues}' = '•••• 3333 (Principal), con el número corregido', public.control_tarjetas() ->> 'cambios';
  perform pg_temp.guarda('a1', '{"numero": "0000111122223333"}');
  assert pg_temp.lista() = '3333* 4444';
end $$;

-- 6. El orden: la primera es la que se enseña.
do $$
declare marca timestamptz;
begin
  perform pg_temp.soy('ad');
  perform pg_temp.olvida_avisos();
  marca := pg_temp.marca();
  perform public.control_ordenar_tarjetas(marca, array[pg_temp.t('b1'), pg_temp.t('a1')]);
  assert pg_temp.lista() = '4444* 3333';
  perform public.control_ordenar_tarjetas(marca, array[pg_temp.t('b1'), pg_temp.t('a1')]);
  assert pg_temp.avisos('ae') = 'prueba-0370-ad@prueba.test cambió dónde se cobra. Tarjeta: por orden, •••• 3333, •••• 4444 → por orden, •••• 4444, •••• 3333',
    pg_temp.avisos('ae');
  perform pg_temp.falla(format('select public.control_ordenar_tarjetas(%L, %L)', marca, array[pg_temp.t('a1'), pg_temp.t('b1')]), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_ordenar_tarjetas(%L, %L)', pg_temp.marca(), array[pg_temp.t('a1')]), '22023');
  perform pg_temp.falla(format('select public.control_ordenar_tarjetas(%L, %L)', pg_temp.marca(), array[pg_temp.t('a1'), pg_temp.t('a1')]), '22023');
  perform pg_temp.falla(format('select public.control_ordenar_tarjetas(%L, null)', pg_temp.marca()), '22023');
  perform pg_temp.soy('a2');
  assert public.mi_pago() -> 'cobro' = '{"tarjeta": "0000111122224444", "titular": "Tercera Inventada", "telefono": "50000009"}', public.mi_pago() ->> 'cobro';
end $$;

-- 7. Retirar. La que se retira vale unos días para cualquiera; la última en uso no se retira mientras haya fecha de cobro.
do $$
declare marca timestamptz;
begin
  perform pg_temp.sin_pagos();
  perform pg_temp.soy('ae');
  marca := pg_temp.marca();
  perform public.control_guardar_tarjeta(pg_temp.t('b1'), marca, '{"activa": false}');
  assert pg_temp.lista() = '3333* -4444';
  assert public.control_guardar_tarjeta(pg_temp.t('b1'), marca, '{"activa": false}') #>> '{cambios,0,despues}' = '•••• 4444 (Segunda, Banco Inventado), retirada';
  assert pg_temp.avisos('ad') like 'prueba-0370-ae@prueba.test %•••• 4444 → •••• 4444, retirada', pg_temp.avisos('ad');
  perform pg_temp.no_guarda('a1', '{"activa": false}', 'PT409', 'ultima_tarjeta');
  perform pg_temp.no_guarda('b1', '{"nombre": "Cambio"}', 'PT409', 'retirada');
  assert (public.control_tarjetas() #>> '{tarjetas,1,vale_hasta}')::date = (now() at time zone 'America/Havana')::date + 7, public.control_tarjetas()::text;
  assert public.control_tarjetas()::text !~ '00001111', 'el número entero no sale en la lista';

  assert pg_temp.paga('1', 'a1', '4444') = 'vale' and pg_temp.paga('2', 'a2', '3333') = 'vale' and pg_temp.paga('3', 'a3', '9999') = 'no vale';
  perform pg_temp.sin_pagos();
  perform pg_temp.hace('4444', 9);
  assert pg_temp.paga('4', 'a1', '4444', 2) = 'vale', 'el último día';
  assert pg_temp.paga('5', 'a2', '4444', 1) = 'no vale', 'al día siguiente, no';
end $$;

-- 8. A quien se le enseñó le vale aunque la gracia haya acabado, hasta que pague con ella. A los demás, no.
do $$
declare p uuid := md5('037020')::uuid; hoy date := (now() at time zone 'America/Havana')::date;
begin
  perform pg_temp.sin_pagos();
  perform pg_temp.hace('4444', 0);
  perform pg_temp.soy('ad');
  perform pg_temp.guarda('b1', '{"activa": true}');
  perform public.control_ordenar_tarjetas(pg_temp.marca(), array[pg_temp.t('b1'), pg_temp.t('a1')]);
  perform pg_temp.soy('a1');
  perform public.mi_pago();
  perform pg_temp.soy('ad');
  perform pg_temp.guarda('b1', '{"activa": false}');
  perform pg_temp.hace('4444', 20);
  perform pg_temp.vio('a1', 25);
  perform pg_temp.soy('a2');
  assert public.mi_pago() #>> '{cobro,tarjeta}' like '%3333', 'ya se enseña la otra';
  assert pg_temp.paga('20', 'a1', '4444') = 'vale', 'la que vio';
  assert pg_temp.paga('21', 'a2', '4444') = 'no vale', 'él no la vio';
  -- Sin teléfono en el SMS no se sabe de quién es: al decir una persona que es de a1, vale; de a3, no.
  perform pg_temp.soy('ad');
  perform public.control_recibir_sms(jsonb_build_array(jsonb_build_object('id', md5('037022')::uuid, 'numero', 'FALSO37000022', 'importe', 500, 'fecha', hoy, 'cuenta', '4444')));
  assert (select f -> 'razones' from jsonb_array_elements(public.control_pagos('por_revisar') -> 'filas') f where f ->> 'numero' = 'FALSO37000022') ? 'cuenta';
  assert public.control_unir_pago(md5('037022')::uuid, (select (f ->> 'cambiada_en')::timestamptz from jsonb_array_elements(public.control_pagos('por_revisar') -> 'filas') f
    where f ->> 'numero' = 'FALSO37000022'), pg_temp.id('a3')) -> 'razones' ? 'cuenta';
  assert not public.control_unir_pago(md5('037022')::uuid, (select (f ->> 'cambiada_en')::timestamptz from jsonb_array_elements(public.control_pagos('por_revisar') -> 'filas') f
    where f ->> 'numero' = 'FALSO37000022'), pg_temp.id('a1')) -> 'razones' ? 'cuenta';
  -- Pagó con ella: para el pago siguiente tiene que mirar otra vez.
  perform public.control_confirmar_pago(p, pg_temp.id('a1'), (select (f ->> 'cambiada_en')::timestamptz
    from jsonb_array_elements(public.control_pagos(null, 0, pg_temp.id('a1')) -> 'filas') f where f ->> 'id' = p::text));
  assert pg_temp.paga('23', 'a1', '4444') = 'no vale', 'ya la usó';
end $$;

-- 9. La gracia es un ajuste: si sube, alarga a las retiradas; si baja, no acorta. Una que ya acabó no vuelve.
do $$
declare
  hoy date := (now() at time zone 'America/Havana')::date;
  marca timestamptz;
begin
  perform pg_temp.sin_pagos();
  perform pg_temp.soy('ad');
  perform pg_temp.hace('4444', 0);
  marca := (select (f ->> 'cambiada_en')::timestamptz from jsonb_array_elements(public.control_funciones() -> 'funciones') f where f ->> 'clave' = 'pago');
  perform pg_temp.falla(format('select public.control_cambiar_funcion(%L, %L, %L)', 'pago', marca, '{"tarjeta_gracia_dias": 61}'), '22023', 'tarjeta_gracia_dias');
  perform pg_temp.falla(format('select public.control_cambiar_funcion(%L, %L, %L)', 'pago', marca, '{"encendida": false}'), '22023');
  perform public.control_cambiar_funcion('pago', marca, '{"tarjeta_gracia_dias": 10}');
  assert (public.control_tarjetas() #>> '{tarjetas,1,vale_hasta}')::date = hoy + 10 and public.control_tarjetas() -> 'gracia_dias' = '10', public.control_tarjetas()::text;
  marca := (select (f ->> 'cambiada_en')::timestamptz from jsonb_array_elements(public.control_funciones() -> 'funciones') f where f ->> 'clave' = 'pago');
  perform public.control_cambiar_funcion('pago', marca, '{"tarjeta_gracia_dias": 2}');
  assert (public.control_tarjetas() #>> '{tarjetas,1,vale_hasta}')::date = hoy + 10, 'no se acorta';
  perform pg_temp.hace('4444', 11);
  marca := (select (f ->> 'cambiada_en')::timestamptz from jsonb_array_elements(public.control_funciones() -> 'funciones') f where f ->> 'clave' = 'pago');
  perform public.control_cambiar_funcion('pago', marca, '{"tarjeta_gracia_dias": 60}');
  assert (public.control_tarjetas() #>> '{tarjetas,1,vale_hasta}')::date = hoy - 1, 'la que acabó, acabada';
  assert public.funciones_al_telefono('99.0.0', 'x') -> 'pago' is null, 'al conductor no le llega nada nuevo';
end $$;

-- 10. La limpieza borra el número de la retirada al acabar la gracia, y la fila a los 5 años. Quien la vio sigue cubierto mientras.
reset role;
do $$
begin
  perform pg_temp.hace('4444', 10);
  perform public.olvidar_pagos();
  assert (select numero is not null from privado.tarjetas_cobro where cifras = '4444'), 'el último día, todavía no';
  perform pg_temp.hace('4444', 11);
  insert into privado.tarjetas_vistas (usuario_id, tarjeta_id, vista_en) values (pg_temp.id('a4'), pg_temp.t('b1'), now() - interval '12 days');
  perform public.olvidar_pagos();
  assert (select num_nonnulls(numero, titular, telefono) = 0 and nombre = 'Segunda' and banco = 'Banco Inventado' from privado.tarjetas_cobro where cifras = '4444');
  assert (select num_nonnulls(numero, titular, telefono) = 3 from privado.tarjetas_cobro where cifras = '3333'), 'la que está en uso, entera';
  assert pg_temp.paga('30', 'a4', '4444') = 'vale' and pg_temp.paga('31', 'a3', '4444') = 'no vale';
  -- Volver a ponerla pide otra vez el número y el teléfono.
  perform pg_temp.soy('ad');
  perform pg_temp.no_guarda('b1', '{"activa": true}', '22023', 'numero');
  perform pg_temp.no_guarda('b9', '{"nombre": "Otra", "numero": "0000111122224444", "telefono": "50000000"}', 'PT409', 'ya_esta');
  perform pg_temp.guarda('b1', '{"activa": true, "numero": "0000111122224444", "telefono": "50000009"}');
  assert pg_temp.lista() = '3333* 4444', pg_temp.lista();
  perform pg_temp.guarda('b1', '{"activa": false}');
  perform pg_temp.hace('4444', 366 * 5 + 1);
  perform public.olvidar_pagos();
  assert pg_temp.lista() = '3333*', pg_temp.lista();
end $$;
set local role authenticated;

-- 11. Cambiar de número: la nueva ocupa el sitio y la de antes queda retirada, en un solo paso.
do $$
declare marca timestamptz;
begin
  perform pg_temp.soy('ad');
  perform pg_temp.guarda('b3', '{"nombre": "Tercera", "numero": "0000111122225555", "telefono": "50000000"}');
  marca := pg_temp.marca();
  perform pg_temp.guarda('b4', '{"nombre": "Nueva", "numero": "0000111122226666", "telefono": "50000008"}', 'a1');
  assert pg_temp.lista() = '6666* 5555 -3333', pg_temp.lista();
  perform public.control_guardar_tarjeta(pg_temp.t('b4'), marca, '{"nombre": "Nueva", "numero": "0000111122226666", "telefono": "50000008"}', pg_temp.t('a1'));
  assert pg_temp.lista() = '6666* 5555 -3333', 'repetida';
  assert public.control_tarjetas() -> 'cambios' @> '[{"clave": "cobro_tarjeta", "antes": "•••• 3333 (Principal)", "despues": "•••• 6666 (Nueva)"}]', public.control_tarjetas() ->> 'cambios';
  perform pg_temp.no_guarda('b5', '{"nombre": "Otra", "numero": "0000111122227777", "telefono": "50000008"}', '22023', 'en_lugar_de', 'a1');
  perform pg_temp.no_guarda('b5', '{"nombre": "Otra", "numero": "0000111122227777", "telefono": "50000008"}', '22023', 'en_lugar_de', 'ff');
  perform pg_temp.no_guarda('b4', '{}', '22023', null, 'b4');
end $$;

-- 12. La app de control de antes cambia la primera: la que quita queda con su gracia, y si vuelve a ella no se duplica.
do $$
declare r jsonb; n integer;
begin
  perform pg_temp.soy('ad');
  perform pg_temp.guarda('b3', '{"activa": false}');
  perform pg_temp.olvida_avisos();
  r := public.control_datos_cobro('{"tarjeta": "0000 1111 2222 7777"}');
  assert r = '{"tarjeta": "0000111122227777", "telefono": "50000008", "whatsapp": "5350000001"}', r::text;
  assert pg_temp.lista() like '7777* -%' and pg_temp.lista() like '%-6666%', pg_temp.lista();
  assert pg_temp.paga('40', 'a2', '6666') = 'vale', 'antes, cualquier cambio dejaba los pagos por revisar';
  assert pg_temp.avisos('ae') = 'prueba-0370-ad@prueba.test cambió dónde se cobra. Tarjeta: •••• 6666 → •••• 7777', pg_temp.avisos('ae');
  assert public.control_ajustes() #> '{cambios,0}' @> '{"clave": "cobro_tarjeta", "antes": "•••• 6666", "despues": "•••• 7777"}', public.control_ajustes() ->> 'cambios';
  n := pg_temp.historial();
  assert public.control_datos_cobro('{"tarjeta": "0000111122227777"}') = r and pg_temp.historial() = n, 'repetida';
  r := public.control_datos_cobro('{"tarjeta": "0000111122226666", "titular": "Titular Inventado"}');
  assert r ->> 'tarjeta' = '0000111122226666' and pg_temp.lista() ~ '^6666\* .*-7777' and pg_temp.lista() !~ '-6666', pg_temp.lista();
  -- Corregir una cifra del medio no crea otra; las 4 últimas de una retirada, con otro número, no se admiten.
  assert public.control_datos_cobro('{"tarjeta": "0000111122236666"}') ->> 'tarjeta' = '0000111122236666' and pg_temp.lista() ~ '^6666\* .*-7777';
  perform pg_temp.falla($q$select public.control_datos_cobro('{"tarjeta": "9999111122227777"}')$q$, 'PT409', 'mismas_cifras');
  perform pg_temp.falla($q$select public.control_datos_cobro('{"tarjeta": ""}')$q$, 'PT409');
  perform pg_temp.falla($q$select public.control_datos_cobro('{"telefono": null}')$q$, 'PT409');
end $$;

-- 13. Ningún número entero en historiales ni avisos, tampoco los de los teléfonos.
reset role;
do $$
begin
  assert (select count(*) from public.ajustes_cambios c where c.quien in (pg_temp.id('ad'), pg_temp.id('ae'))) > 20;
  assert not exists (select 1 from public.ajustes_cambios c where c.quien in (pg_temp.id('ad'), pg_temp.id('ae')) and concat(c.antes, c.despues) ~ '\d{5}');
  assert not exists (select 1 from privado.novedades n where n.tipo = 'tarjeta_cobro' and replace(n.texto, '0370', '') ~ '\d{5}');
end $$;

-- 14. Sin fecha de cobro, como antes: se puede poner el teléfono sin la tarjeta, y quitarla. Con la fecha puesta no se queda sin ninguna.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('ad');
  update public.ajustes set cobro_desde = null;
  delete from privado.tarjetas_cobro;
  assert public.control_datos_cobro() = '{"whatsapp": "5350000001"}' and public.control_tarjetas() -> 'tarjetas' = '[]';
  assert public.control_datos_cobro('{"telefono": "50000000"}') = '{"telefono": "50000000", "whatsapp": "5350000001"}';
  assert public.control_resumen() -> 'falta' = '["tarjeta"]' and public.control_tarjetas() #> '{tarjetas,0,incompleta}' = 'true';
  assert public.control_datos_cobro('{"tarjeta": "0000111122223333"}') ->> 'telefono' = '50000000' and pg_temp.lista() = '3333*';
  assert not public.control_resumen() ? 'falta' and (public.control_ajustes() -> 'cobro_desde') = 'null', 'tener tarjeta no enciende el cobro';
  assert public.control_datos_cobro('{"tarjeta": null}') = '{"telefono": "50000000", "whatsapp": "5350000001"}' and pg_temp.lista() = '? -3333', pg_temp.lista();
  -- La incompleta se completa desde la app nueva.
  r := public.control_tarjetas();
  perform public.control_guardar_tarjeta((r #>> '{tarjetas,0,id}')::uuid, (r ->> 'cambiada_en')::timestamptz, '{"numero": "0000111122228888"}');
  assert pg_temp.lista() = '8888* -3333', pg_temp.lista();
  r := public.control_tarjetas();
  perform public.control_guardar_tarjeta((r #>> '{tarjetas,0,id}')::uuid, (r ->> 'cambiada_en')::timestamptz, '{"activa": false}');
  assert pg_temp.lista() !~ '\*' and public.control_resumen() -> 'falta' = '["tarjeta", "telefono"]', 'sin cobro, se pueden retirar todas';
end $$;

-- 15. La migración: la tarjeta de hoy no lleva número entero fuera de su tabla, y la función «pago» nace sin interruptor.
do $$
begin
  assert (select not con_interruptor and encendida and desde_version is null from public.funciones where clave = 'pago');
  assert not exists (select 1 from information_schema.columns where table_schema = 'privado' and table_name = 'datos_cobro' and column_name in ('tarjeta', 'titular', 'telefono'));
end $$;

rollback;
\echo '✔ 37_tarjetas_cobro.sql'
