-- Pruebas de los pasos para pagar en cada banco (L10): lo que recibe el conductor, lo que no se admite, dos administradores a la vez, el
-- historial y volver a los de fábrica. Tarjetas, teléfonos y nombres inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000720' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0720-' || quien || '@prueba.test')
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

-- a1 debe su plan · a2 todavía no · ad y ae administradores
insert into auth.users (id, email) select pg_temp.id(s), 'prueba-0720-' || s || '@prueba.test' from unnest(array['a1', 'a2', 'ad', 'ae']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Pasos ' || s, case when s ~ '\d' then 'conductor' else 'cliente' end::public.rol_usuario, 'Pasolandia',
       case when s ~ '\d' then '+53 5 972 000' || right(s, 1) end, s ~ '\d' from unnest(array['a1', 'a2', 'ad', 'ae']) s;
insert into public.licencias (usuario_id, desde, hasta) select pg_temp.id(s), now(), now() + interval '30 days' from unnest(array['a1', 'a2']) s;
update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_aviso = '{7,3,1}',
  pago_automatico = false, version_minima = null, comprobar_numero_sms = false where unica;
update public.licencias l set desde = now() - interval '50 days', conductor_desde = now() - interval '50 days', sin_prueba = false,
  hasta = now() + case when l.usuario_id = pg_temp.id('a1') then interval '1 day' else interval '25 days' end
where l.usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'));
update privado.telefonos_desde set desde = now() - interval '50 days' where usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'));
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('72000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
\ir _tarjeta.sql
update privado.pasos_banco set pasos = null;
delete from public.ajustes_cambios where clave like 'pasos\_%';

create function pg_temp.banco(b text) returns jsonb language sql as $$
  select x from jsonb_array_elements(public.control_pasos_banco() -> 'bancos') x where x ->> 'banco' = b $$;
create function pg_temp.guarda(b text, pasos jsonb) returns jsonb language sql as $$
  select public.control_guardar_pasos_banco(b, (pg_temp.banco(b) ->> 'cambiada_en')::timestamptz, pasos) $$;
create function pg_temp.no_vale(pasos jsonb, detalle text) returns void language sql as $$
  select pg_temp.falla(format('select pg_temp.guarda(%L, %L)', 'BPA', pasos), '22023', detalle) $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. Solo un administrador; las piezas de dentro, nadie. Un solo mi_pago().
do $$
declare quien text; orden text;
begin
  foreach orden in array array['public.control_pasos_banco()', 'public.control_guardar_pasos_banco(''BPA'', now(), null)'] loop
    perform pg_temp.soy('a1');
    perform pg_temp.falla('select ' || orden, '42501');
    set local role anon;
    perform pg_temp.falla('select ' || orden, '42501');
    set local role authenticated;
  end loop;
  set local role anon;
  perform pg_temp.falla('select public.mi_pago()', '42501');
  set local role authenticated;
  perform pg_temp.soy('ad');
  foreach orden in array array['* from privado.pasos_banco', 'privado.pasos_al_telefono(''0'')', 'privado.comprobar_pasos(''[]'')', 'privado.nombrar_paso(''{}'')'] loop
    perform pg_temp.falla('select ' || orden, '42501');
  end loop;
  assert (select count(*) from pg_catalog.pg_proc where proname = 'mi_pago' and pronamespace = 'public'::regnamespace) = 1, 'dos firmas';
end $$;

-- 2. Lo que recibe el conductor: los cuatro bancos de fábrica, una vez. Sin pedirlos, lo de siempre.
do $$
declare r jsonb; v text; b jsonb; p_id constant uuid := md5('07201')::uuid;
begin
  perform pg_temp.soy('a1');
  assert not public.mi_pago() ? 'pasos' and not public.mi_pago(false, p_id) ? 'pasos' and not public.mi_pago(p_pagar => true) ? 'pasos', 'la app instalada';
  r := public.mi_pago(p_id => p_id, p_pasos => '0');
  assert r - 'pasos' = public.mi_pago(p_id => p_id), 'lo demás no cambia';
  v := r #>> '{pasos,v}';
  assert v ~ '^[0-9a-f]{8}$' and not public.mi_pago(p_id => p_id, p_pasos => v) ? 'pasos', 'los que ya tiene no se repiten';
  assert public.mi_pago(p_pasos => 'otra') -> 'pasos' = r -> 'pasos', 'sin id también';
  r := r #> '{pasos,bancos}';
  assert (select string_agg(x ->> 'banco' || ':' || (x ->> 'nombre') || ':' || jsonb_array_length(x -> 'pasos'), ' ' order by n)
          from jsonb_array_elements(r) with ordinality y(x, n)) = 'BPA:BPA:8 BANDEC:BANDEC:8 METROPOLITANO:Metropolitano:8 OTRO:Otro:7', r::text;
  assert r #> '{2,pasos}' = '[
    {"tipo": "ir", "titulo": "Menú → Bancos → Metropolitano", "detalle": "No es «Monedero MiTransfer»"},
    {"tipo": "entrar", "titulo": "Autentícate", "detalle": "Con la línea de tu banco"},
    {"tipo": "operacion", "titulo": "Toca «Transferir Efectivo»", "detalle": "Está en Operaciones"},
    {"tipo": "dato", "campo": "tarjeta", "titulo": "Pega la tarjeta", "rotulo": "Tarjeta"},
    {"tipo": "dato", "campo": "monto", "titulo": "Pega el monto", "rotulo": "Monto"},
    {"tipo": "elegir", "titulo": "Elige CUP y tu cuenta", "detalle": "En Moneda y Tipo de cuenta", "rotulo": "Moneda y Tipo de cuenta", "valor": "CUP y la tuya"},
    {"tipo": "dato", "campo": "movil", "titulo": "Pega el móvil", "rotulo": "Móvil a confirmar", "marcar": "El destinatario recibe mi número de móvil"},
    {"tipo": "revisar", "titulo": "Mira bien y acepta", "rotulo": "Mira esto y toca «Aceptar»"}]', r #>> '{2,pasos}';
  assert r #>> '{1,pasos,4,rotulo}' = 'Indique el monto a transferir' and r #>> '{1,pasos,5,valor}' = 'la tuya' and r #>> '{0,pasos,2,titulo}' = 'Toca «Transferencia»'
     and r #>> '{3,pasos,0,titulo}' = 'Menú → Bancos → tu banco' and r #>> '{3,pasos,5,campo}' = 'movil', r::text;
  -- A quien no se le enseña a dónde pagar, tampoco los pasos; si adelanta el pago, sí.
  perform pg_temp.soy('a2');
  r := public.mi_pago(p_pasos => '0');
  assert not r ?| array['cobro', 'pasos'], r::text;
  assert public.mi_pago(p_pagar => true, p_pasos => '0') ?& array['cobro', 'pasos'];
end $$;

-- 3. Cambiar un banco no toca los demás, queda quién y cuándo, y el conductor recibe la versión nueva.
do $$
declare
  antes jsonb; r jsonb; marca timestamptz; v text; nuevos jsonb;
begin
  perform pg_temp.soy('a1');
  v := public.mi_pago(p_pasos => '0') #>> '{pasos,v}';
  perform pg_temp.soy('ad');
  antes := public.control_pasos_banco();
  assert antes -> 'cambios' = '[]' and (select bool_and((x ->> 'de_fabrica')::boolean) from jsonb_array_elements(antes -> 'bancos') x), antes::text;
  marca := (pg_temp.banco('BANDEC') ->> 'cambiada_en')::timestamptz;
  nuevos := jsonb_set(pg_temp.banco('BANDEC') -> 'pasos', '{2}', '{"tipo": "operacion", "titulo": "Toca «Transferir»", "detalle": null}');
  r := public.control_guardar_pasos_banco('BANDEC', marca, nuevos);
  assert pg_temp.banco('BANDEC') #> '{pasos,2}' = '{"tipo": "operacion", "titulo": "Toca «Transferir»"}' and not (pg_temp.banco('BANDEC') ->> 'de_fabrica')::boolean, r::text;
  assert r #> '{bancos,0}' = antes #> '{bancos,0}' and r #> '{bancos,2}' = antes #> '{bancos,2}' and r #> '{bancos,3}' = antes #> '{bancos,3}', 'los demás';
  assert (r #> '{cambios,0}') - 'en' = jsonb_build_object('clave', 'pasos_bandec', 'antes', '3. Toca «Transferencia» · Está en Operaciones · operacion',
    'despues', '3. Toca «Transferir» · operacion', 'correo', 'prueba-0720-ad@prueba.test') and r #>> '{cambios,0,en}' is not null, r ->> 'cambios';
  assert public.control_ajustes() #>> '{cambios,0,clave}' = 'pasos_bandec', 'también en los cambios de siempre';

  -- Repetida con la marca vieja no hace nada; otra distinta con ella, no pisa. Otro banco sí.
  assert public.control_guardar_pasos_banco('BANDEC', marca, nuevos) = r, 'repetida';
  perform pg_temp.soy('ae');
  perform pg_temp.falla(format('select public.control_guardar_pasos_banco(%L, %L, %L)', 'BANDEC', marca, jsonb_set(nuevos, '{0,titulo}', '"Otro"')), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_guardar_pasos_banco(%L, null, %L)', 'BANDEC', jsonb_set(nuevos, '{0,titulo}', '"Otro"')), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_guardar_pasos_banco(%L, %L, null)', 'BANDEC', marca), 'PT409', 'cambio');
  perform pg_temp.falla('select public.control_guardar_pasos_banco(''BFI'', now(), null)', 'PT404');
  perform public.control_guardar_pasos_banco('OTRO', (antes #>> '{bancos,3,cambiada_en}')::timestamptz, (pg_temp.banco('OTRO') -> 'pasos') - 1);
  assert jsonb_array_length(pg_temp.banco('OTRO') -> 'pasos') = 6;

  perform pg_temp.soy('a1');
  r := public.mi_pago(p_pasos => v);
  assert r #>> '{pasos,v}' <> v and r #>> '{pasos,bancos,1,pasos,2,titulo}' = 'Toca «Transferir»', r ->> 'pasos';

  -- Volver a los de fábrica, mandando nada o mandándolos: la misma versión de antes.
  perform pg_temp.soy('ae');
  r := pg_temp.guarda('BANDEC', null);
  assert (pg_temp.banco('BANDEC') ->> 'de_fabrica')::boolean and pg_temp.banco('BANDEC') -> 'pasos' = antes #> '{bancos,1,pasos}', r::text;
  assert r #>> '{cambios,0,correo}' = 'prueba-0720-ae@prueba.test' and jsonb_array_length(r -> 'cambios') = 3, r ->> 'cambios';
  assert jsonb_array_length(pg_temp.guarda('BANDEC', 'null') -> 'cambios') = 3, 'ya lo estaban';
  perform pg_temp.guarda('OTRO', antes #> '{bancos,3,pasos}');
  assert (pg_temp.banco('OTRO') ->> 'de_fabrica')::boolean;
  perform pg_temp.soy('a1');
  assert not public.mi_pago(p_pasos => v) ? 'pasos';
end $$;

-- 4. Lo que no vale, con el sitio donde está.
do $$
declare p jsonb; malo text; i integer;
begin
  perform pg_temp.soy('ad');
  p := pg_temp.banco('BPA') -> 'pasos';
  perform pg_temp.no_vale('{}', 'pasos');
  perform pg_temp.no_vale('"hola"', 'pasos');
  perform pg_temp.no_vale('[]', 'pasos');
  perform pg_temp.no_vale('[null]', 'pasos');
  perform pg_temp.no_vale('[{"tipo": "revisar", "titulo": "Mira"}]', 'pasos');
  -- 12 sí, 13 no.
  perform pg_temp.no_vale((select jsonb_agg(p -> 1) from generate_series(1, 5)) || p, 'pasos');
  perform pg_temp.guarda('BPA', (select jsonb_agg(p -> 1) from generate_series(1, 4)) || p);
  perform pg_temp.guarda('BPA', null);
  perform pg_temp.no_vale(p - 3, 'pasos');
  perform pg_temp.no_vale(p - 4, 'pasos');
  perform pg_temp.no_vale(p - 7, '7.tipo');
  perform pg_temp.no_vale(p || (p -> 7), '8.tipo');
  perform pg_temp.no_vale(jsonb_build_array(p -> 7) || (p - 7), '1.tipo');
  perform pg_temp.no_vale(jsonb_set(p, '{0,tipo}', '"saltar"'), '1.tipo');
  perform pg_temp.no_vale(p #- '{0,tipo}', '1.tipo');
  perform pg_temp.no_vale(jsonb_set(p, '{4,campo}', '"tarjeta"'), '5.campo');
  perform pg_temp.no_vale(jsonb_set(p, '{4,campo}', '"pin"'), '5.campo');
  perform pg_temp.no_vale(p #- '{4,campo}', '5.campo');
  perform pg_temp.no_vale(jsonb_set(p, '{0,campo}', '"monto"'), '1.campo');
  perform pg_temp.no_vale(jsonb_set(p, '{3,valor}', '"la tuya"'), '4.valor');
  perform pg_temp.no_vale(jsonb_set(p, '{0,enlace}', '"x"'), '1.enlace');
  perform pg_temp.no_vale(p #- '{0,titulo}', '1.titulo');
  perform pg_temp.no_vale(p #- '{3,rotulo}', '4.rotulo');
  perform pg_temp.no_vale(p #- '{5,valor}', '6.valor');
  perform pg_temp.no_vale(jsonb_set(p, '{0,titulo}', '5'), '1.titulo');
  perform pg_temp.no_vale(jsonb_set(p, '{0,titulo}', '""'), '1.titulo');
  perform pg_temp.no_vale(jsonb_set(p, '{0,titulo}', '" Menú"'), '1.titulo');
  perform pg_temp.no_vale(jsonb_set(p, '{0,titulo}', to_jsonb(repeat('a', 61))), '1.titulo');
  perform pg_temp.no_vale(jsonb_set(p, '{0,detalle}', to_jsonb(repeat('a', 101))), '1.detalle');
  foreach malo in array array['9200000000001234', '9200 0000 0000 1234', '9200-0000-0000-1234', 'al 50000000', '5 000 0000', '+53 5.000.0000', '*444*45#', 'marca *444*45', '45#'] loop
    foreach i in array array[0, 6] loop
      perform pg_temp.no_vale(jsonb_set(p, array[i::text, 'detalle'], to_jsonb(malo)), (i + 1) || '.detalle');
    end loop;
    perform pg_temp.no_vale(jsonb_set(p, '{5,valor}', to_jsonb(malo)), '6.valor');
    perform pg_temp.no_vale(jsonb_set(p, '{6,marcar}', to_jsonb(malo)), '7.marcar');
  end loop;
  assert pg_temp.banco('BPA') -> 'pasos' = p and (pg_temp.banco('BPA') ->> 'de_fabrica')::boolean, 'nada se guardó';
  perform pg_temp.guarda('BPA', jsonb_set(p, '{0,detalle}', '"Paso 1 de 8, versión 2026"'));
end $$;

rollback;
\echo '✔ 72_pasos_por_banco.sql'
