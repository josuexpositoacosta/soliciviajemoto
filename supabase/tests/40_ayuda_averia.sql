-- Pruebas de los contactos de ayuda y de los días por avería a muchos (8B8). Teléfonos, nombres y motivos inventados. simultaneas.sh la pasa
-- también en Actions, con lo de a la vez. Otras vueltas al azar: psql -v semilla=0.5
\set ON_ERROR_STOP on
\if :{?vueltas} \else \set vueltas 25 \endif
\if :{?semilla} \else \set semilla 0.4 \endif
begin;
\ir _turno.sql
select set_config('prueba.vueltas', :'vueltas', true), setseed(:semilla) \g /dev/null

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000400' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0400-' || quien || '@prueba.test')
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

-- a1 al día · a2 en pausa · a3 en el margen · a4 bloqueado · a5 en su prueba · a6 en pausa por no usarla · a7 con el número repetido
-- e1 y e2, los de las vueltas al azar · b0 a b9 y d0 a dc, para las páginas · c1 cliente · ad y ae administradores
create temp table gente (quien text primary key, ciudad text) on commit drop;
insert into gente select s, 'Averilandia' from unnest(array['a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'a7']) s
union all select s, 'Averiazar' from unnest(array['e1', 'e2']) s
union all select 'b' || n, 'Averiamuchos' from generate_series(0, 9) n
union all select 'd' || to_hex(n), 'Averiamuchos' from generate_series(0, 12) n
union all select s, 'Averioficina' from unnest(array['c1', 'ad', 'ae']) s;
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(quien), 'prueba-0400-' || quien || '@prueba.test', case when quien in ('ad', 'ae') then '{"rol": "admin"}' else '{}' end::jsonb from gente;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(quien), 'Averia ' || quien, case when ciudad = 'Averioficina' then 'cliente' else 'conductor' end::public.rol_usuario, ciudad,
       case when ciudad <> 'Averioficina' then '+53 5 940 0' || lpad(n::text, 3, '0') end, ciudad <> 'Averioficina'
from (select *, row_number() over (order by quien) as n from gente) g;
insert into public.licencias (usuario_id, desde, hasta) select pg_temp.id(quien), now(), now() + interval '30 days' from gente;
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('40000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
\ir _tarjeta.sql
delete from privado.contactos_ayuda;
delete from privado.novedades;

create function pg_temp.empezar() returns void language plpgsql security definer as $$
begin
  perform set_config('cobro.plazo', 'si', true);
  delete from privado.esperas_pago p using gente g where p.usuario_id = pg_temp.id(g.quien);
  delete from public.revisiones r using gente g where r.usuario_id = pg_temp.id(g.quien);
  delete from public.pagos p using gente g where p.usuario_id = pg_temp.id(g.quien);
  delete from public.pagos_esperados p using gente g where p.usuario_id = pg_temp.id(g.quien);
  delete from privado.plazos p using gente g where p.usuario_id = pg_temp.id(g.quien);
  delete from privado.averias_usuarios p using gente g where p.usuario_id = pg_temp.id(g.quien);
  delete from privado.averias v where not exists (select 1 from privado.plazos p where p.averia_id = v.id);
  update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30,
    dias_aviso_previo = 15, dias_aviso = '{7,3,1}', pago_automatico = false, version_minima = null, comprobar_numero_sms = false where unica;
  update public.licencias l set desde = now() - interval '200 days', conductor_desde = case when g.ciudad <> 'Averioficina' then now() - interval '50 days' end,
    hasta = now() + case g.quien when 'a1' then interval '10 days' when 'a2' then interval '-10 days' when 'a3' then interval '-2 days'
                                 when 'a7' then interval '-1 day' else interval '20 days' end,
    tipo = 'prueba', sin_prueba = g.quien = 'a7', guardado = '0', guardado_en = null, mes_decidido = null, tarifa_id = null,
    estado = case when g.quien in ('a4', 'a6') then 'desactivada' else 'activa' end::public.estado_licencia,
    causa = case g.quien when 'a4' then 'bloqueado' when 'a6' then 'sin_uso' end,
    motivo_desactivacion = case when g.quien in ('a4', 'a6') then 'Prueba' end
  from gente g where l.usuario_id = pg_temp.id(g.quien);
  insert into public.revisiones (usuario_id, tipo, resumen) values (pg_temp.id('a7'), 'telefono_repetido', 'inventado');
  perform set_config('cobro.plazo', '', true);
end $$;
create function pg_temp.queda(quien text) returns numeric language sql security definer as $$
  select round(extract(epoch from z.vence - now()) / 86400, 3) from public.licencias l, public.ajustes a, public.plazo_licencia(l, a) z where l.usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.quedan() returns text language sql security definer as $$
  select string_agg(g.quien || '=' || trim_scale(pg_temp.queda(g.quien)), ' ' order by g.quien) from gente g where g.ciudad = 'Averilandia';
$$;
create function pg_temp.causa(quien text) returns text language sql security definer as $$ select coalesce(causa, 'trabaja') from public.situacion_licencia(pg_temp.id(quien)) $$;
create function pg_temp.v(n integer) returns uuid language sql as $$ select ('40000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.ciudad(c text default 'Averilandia') returns jsonb language sql as $$ select jsonb_build_object('ciudad', c) $$;
-- Como la app: mira y, con lo que vio, da o quita.
create function pg_temp.da(n integer, dias integer default 3, c text default 'Averilandia') returns jsonb language sql as $$
  select public.control_dar_dias(pg_temp.v(n), public.control_vista_previa_dias(dias, null, pg_temp.ciudad(c)) ->> 'huella', dias, 'Se cayó la red', null, pg_temp.ciudad(c)) $$;
create function pg_temp.quita(n integer) returns jsonb language sql as $$
  select public.control_deshacer_dias(pg_temp.v(n), public.control_vista_previa_deshacer_dias(pg_temp.v(n)) ->> 'huella') $$;
create function pg_temp.paga(quien text, dias integer default 30) returns uuid language sql as $$
  select (public.control_registrar_pago(gen_random_uuid(), pg_temp.id(quien), 'manual', 500, 'Captura', dias, null, true) ->> 'id')::uuid $$;
create function pg_temp.deshace(p uuid) returns void language sql security definer as $$
  select public.control_deshacer_pago(p, (select cambiada_en from public.pagos where id = p), 'No era') $$;
create function pg_temp.alarga(quien text, dias integer) returns void language sql security definer as $$
  select public.control_alargar(l.usuario_id, l.actualizado_en, dias) from public.licencias l where l.usuario_id = pg_temp.id(quien) $$;
create function pg_temp.marca() returns timestamptz language sql security definer as $$ select contactos_en from privado.datos_cobro $$;
create function pg_temp.guarda(n integer, datos jsonb) returns jsonb language sql as $$ select public.control_guardar_contacto(pg_temp.v(n), pg_temp.marca(), datos) $$;
create function pg_temp.no_guarda(n integer, datos jsonb, codigo text, detalle text default null) returns void language sql as $$
  select pg_temp.falla(format('select pg_temp.guarda(%s, %L)', n, datos), codigo, detalle) $$;
create function pg_temp.lista() returns text language sql as $$
  select string_agg((x ->> 'canal') || ' ' || (x ->> 'dato') || case when (x ->> 'activo')::boolean then '' else ' no' end || case when x ? 'en_apps_de_antes' then ' *' else '' end,
    ', ' order by n) from jsonb_array_elements(public.control_contactos() -> 'contactos') with ordinality y(x, n) $$;
grant select on gente to authenticated, anon;
grant execute on all functions in schema pg_temp to authenticated, anon;
select pg_temp.empezar() \g /dev/null

set local role authenticated;

-- 1. Solo un administrador; las tablas y las piezas de dentro, nadie.
do $$
declare quien text; orden text;
begin
  foreach orden in array array['public.control_contactos()', 'public.control_guardar_contacto(gen_random_uuid(), now(), ''{}'')',
    'public.control_borrar_contacto(gen_random_uuid(), now())', 'public.control_ordenar_contactos(now(), ''{}'')',
    'public.control_vista_previa_dias(3, null, ''{}'')', 'public.control_dar_dias(gen_random_uuid(), '''', 3, ''Prueba'', null, ''{}'')',
    'public.control_vista_previa_deshacer_dias(gen_random_uuid())', 'public.control_deshacer_dias(gen_random_uuid(), '''')', 'public.control_averias()'] loop
    foreach quien in array array['a1', 'c1'] loop
      perform pg_temp.soy(quien);
      perform pg_temp.falla('select ' || orden, '42501');
    end loop;
    set local role anon;
    perform pg_temp.falla('select ' || orden, '42501');
    set local role authenticated;
  end loop;
  perform pg_temp.soy('ad');
  foreach orden in array array['* from privado.contactos_ayuda', '* from privado.averias', '* from privado.averias_usuarios', '* from privado.whatsapp_en_uso()',
    'privado.contactos_del_conductor()', 'privado.poner_whatsapp(null)', '* from privado.plan_averia(''{}'', 3)', '* from privado.plan_deshacer(auth.uid())',
    '* from privado.repasar_plazos(auth.uid(), 1)', 'privado.elegidos_averia(3, null, ''{}'')'] loop
    perform pg_temp.falla('select ' || orden, '42501');
  end loop;
  -- Los contactos de ayuda, sin sesión, tampoco.
  set local role anon;
  perform pg_temp.falla('select public.mi_pago(false, gen_random_uuid())', '42501');
  set local role authenticated;
end $$;

-- 2. Poner contactos: se escriben como sea y se guardan de una sola forma.
do $$
declare r jsonb; marca timestamptz;
begin
  perform pg_temp.soy('ad');
  r := pg_temp.guarda(1, '{"canal": "whatsapp", "dato": "+53 5000-0001", "nombre": " Ana ", "horario": "Lunes a sábado, 8 a. m. a 8 p. m."}');
  assert r #> '{contactos,0}' = jsonb_build_object('id', pg_temp.v(1), 'servicio', 'pagos', 'canal', 'whatsapp', 'dato', '5350000001', 'nombre', 'Ana',
    'horario', 'Lunes a sábado, 8 a. m. a 8 p. m.', 'activo', true, 'en_apps_de_antes', true), r::text;
  marca := (r ->> 'cambiada_en')::timestamptz;
  assert marca = pg_temp.marca() and r -> 'tope' = '10' and r #>> '{servicios,0,clave}' = 'pagos';
  perform pg_temp.guarda(2, '{"canal": "telegram", "dato": "https://t.me/Ayuda_Inventada"}');
  perform pg_temp.guarda(3, '{"canal": "sms", "dato": "50000002"}');
  perform pg_temp.guarda(4, '{"canal": "llamada", "dato": "0053 50000002", "activo": false, "horario": "8-12, 13-18"}');
  assert pg_temp.lista() = 'whatsapp 5350000001 *, telegram ayuda_inventada, sms +5350000002, llamada +5350000002 no', pg_temp.lista();
  -- Repetida tras un corte, con la marca vieja: no hace nada. Un cambio con la marca vieja, sí avisa.
  r := public.control_contactos();
  assert public.control_guardar_contacto(pg_temp.v(1), marca, '{"canal": "whatsapp", "dato": "50000001", "nombre": "Ana"}') = r;
  perform pg_temp.falla(format('select public.control_guardar_contacto(%L, %L, %L)', pg_temp.v(1), marca, '{"dato": "50000009"}'), 'PT409', 'cambio');
  -- Al cambiar de canal, el mismo número se guarda como toca.
  perform pg_temp.guarda(3, '{"canal": "telegram"}');
  assert pg_temp.lista() like '%telegram +5350000002,%', pg_temp.lista();
  perform pg_temp.guarda(3, '{"canal": "sms"}');
end $$;

-- 3. Lo que no vale.
do $$
declare n integer;
begin
  perform pg_temp.soy('ad');
  perform pg_temp.no_guarda(9, '{"canal": "correo", "dato": "50000003"}', '22023', 'canal');
  perform pg_temp.no_guarda(9, '{"dato": "50000003"}', '22023', 'canal');
  perform pg_temp.no_guarda(9, '{"canal": "sms", "dato": "50000003", "servicio": "otro"}', '22023', 'servicio');
  perform pg_temp.no_guarda(9, '{"canal": "sms"}', '22023', 'dato');
  perform pg_temp.no_guarda(9, '{"canal": "sms", "dato": "123"}', '22023', 'dato');
  perform pg_temp.no_guarda(9, '{"canal": "llamada", "dato": "llama ya 50000003"}', '22023', 'dato');
  perform pg_temp.no_guarda(9, '{"canal": "whatsapp", "dato": "0000 1111 2222 3333"}', '22023', 'dato');
  perform pg_temp.no_guarda(9, '{"canal": "telegram", "dato": "https://otra.web/ayuda"}', '22023', 'dato');
  perform pg_temp.no_guarda(9, '{"canal": "telegram", "dato": "t.me/+AbCdEfGh123"}', '22023', 'dato');
  perform pg_temp.no_guarda(9, '{"canal": "sms", "dato": "50000003", "nombre": "A"}', '22023', 'nombre');
  perform pg_temp.no_guarda(9, '{"canal": "sms", "dato": "50000003", "nombre": "Ana 5000 0003"}', '22023', 'nombre');
  perform pg_temp.no_guarda(9, jsonb_build_object('canal', 'sms', 'dato', '50000003', 'horario', repeat('x', 61)), '22023', 'horario');
  perform pg_temp.no_guarda(9, jsonb_build_object('canal', 'sms', 'dato', '50000003', 'horario', E'De 8\na 12'), '22023', 'horario');
  perform pg_temp.no_guarda(9, '{"canal": "sms", "dato": "50000003", "horario": "Llama al 50000003"}', '22023', 'horario');
  perform pg_temp.no_guarda(9, '{"canal": "sms", "dato": "50000002"}', 'PT409', 'ya_esta');
  perform pg_temp.no_guarda(9, '{"canal": "sms", "dato": "50000003", "otra": "x"}', '22023');
  perform pg_temp.no_guarda(9, '{"canal": "sms", "dato": "50000003", "activo": "sí"}', '22023');
  for n in 11..16 loop
    perform pg_temp.guarda(n, jsonb_build_object('canal', 'llamada', 'dato', '500001' || n));
  end loop;
  perform pg_temp.no_guarda(17, '{"canal": "llamada", "dato": "50000017"}', 'PT409', 'tope');
  perform pg_temp.guarda(16, '{"nombre": "Con el tope, se cambia"}');
  for n in 11..16 loop
    perform public.control_borrar_contacto(pg_temp.v(n), pg_temp.marca());
  end loop;
  assert jsonb_array_length(public.control_borrar_contacto(pg_temp.v(16), '2000-01-01') -> 'contactos') = 4, 'repetida';
  perform pg_temp.falla(format('select public.control_borrar_contacto(%L, %L)', pg_temp.v(1), '2000-01-01'), 'PT409', 'cambio');
end $$;

-- 4. Al conductor, solo los activos y lo justo, deba o no, en pausa o bloqueado; y al cliente nada. La app instalada, lo de siempre.
do $$
declare
  quien text; r jsonb;
  esperado constant jsonb := '[{"canal": "whatsapp", "dato": "5350000001", "nombre": "Ana", "horario": "Lunes a sábado, 8 a. m. a 8 p. m."},
    {"canal": "telegram", "dato": "ayuda_inventada"}, {"canal": "sms", "dato": "+5350000002"}]';
begin
  foreach quien in array array['a1', 'a2', 'a4', 'a5'] loop
    perform pg_temp.soy(quien);
    r := public.mi_pago(false, gen_random_uuid());
    assert r -> 'contactos' = esperado and r ->> 'whatsapp' = '5350000001', quien || r::text;
    r := public.mi_pago();
    assert not r ? 'contactos' and r ->> 'whatsapp' = '5350000001', r::text;
  end loop;
  perform pg_temp.soy('c1');
  perform pg_temp.falla('select public.mi_pago(false, gen_random_uuid())', '23514');
end $$;

-- 5. La app de control de antes sigue cambiando el WhatsApp, y las dos ven lo mismo.
do $$
declare marca timestamptz;
begin
  perform pg_temp.soy('ad');
  assert public.control_datos_cobro() ->> 'whatsapp' = '5350000001';
  marca := pg_temp.marca();
  assert public.control_datos_cobro('{"whatsapp": "50000005"}') ->> 'whatsapp' = '5350000005' and pg_temp.marca() > marca;
  assert pg_temp.lista() like 'whatsapp 5350000005 *, %' and public.control_contactos() #>> '{contactos,0,nombre}' = 'Ana', pg_temp.lista();
  perform pg_temp.falla($q$select public.control_datos_cobro('{"whatsapp": "123"}')$q$, '23514');
  -- Otro que ya estaba, apagado: vuelve en su sitio, sin quedar dos.
  perform pg_temp.guarda(5, '{"canal": "whatsapp", "dato": "50000006", "activo": false}');
  assert public.control_datos_cobro('{"whatsapp": "50000006"}') ->> 'whatsapp' = '5350000006';
  assert pg_temp.lista() = 'whatsapp 5350000006 *, telegram ayuda_inventada, sms +5350000002, llamada +5350000002 no', pg_temp.lista();
  assert not public.control_datos_cobro('{"whatsapp": ""}') ? 'whatsapp' and pg_temp.lista() !~ 'whatsapp', pg_temp.lista();
  assert public.control_datos_cobro('{"whatsapp": "50000001"}') ->> 'whatsapp' = '5350000001';
  -- Al apagar el primero, la app instalada ve el siguiente que esté activo.
  perform pg_temp.guarda(5, '{"canal": "whatsapp", "dato": "50000006"}');
  assert public.control_datos_cobro() ->> 'whatsapp' = '5350000001';
  perform public.control_guardar_contacto((public.control_contactos() #>> '{contactos,3,id}')::uuid, pg_temp.marca(), '{"activo": false}');
  assert public.control_datos_cobro() ->> 'whatsapp' = '5350000006', pg_temp.lista();
end $$;

-- 6. El orden. Queda quién lo cambió, sin números enteros, y se avisa a los demás administradores.
do $$
declare ids uuid[]; r jsonb; marca timestamptz;
begin
  perform pg_temp.soy('ad');
  select array_agg((x ->> 'id')::uuid order by n desc) into ids from jsonb_array_elements(public.control_contactos() -> 'contactos') with ordinality y(x, n);
  marca := pg_temp.marca();
  r := public.control_ordenar_contactos(marca, ids);
  assert (r #>> '{contactos,0,id}')::uuid = ids[1] and public.control_ordenar_contactos(marca, ids) ->> 'cambiada_en' = r ->> 'cambiada_en', r::text;
  perform pg_temp.falla(format('select public.control_ordenar_contactos(%L, %L)', marca, ids[2:] || ids[1]), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_ordenar_contactos(%L, %L)', pg_temp.marca(), ids[2:]), '22023');
  perform pg_temp.guarda(2, '{"dato": "@otra_inventada"}');
  assert public.control_contactos() #> '{cambios,0}' @> '{"clave": "ayuda_contacto", "antes": "Telegram @ayuda_inventada", "despues": "Telegram @otra_inventada",
    "correo": "prueba-0400-ad@prueba.test"}', public.control_contactos() ->> 'cambios';
end $$;
reset role;
do $$
begin
  assert not exists (select 1 from public.ajustes_cambios c where c.quien = pg_temp.id('ad') and concat(c.antes, c.despues) ~ '\d{5}');
  assert not exists (select 1 from privado.novedades n where replace(n.texto, '0400', '') ~ '\d{5}');
  assert (select n.texto from privado.novedades n where n.usuario_id = pg_temp.id('ae') and n.app = 'control' order by n.id desc limit 1)
    = 'prueba-0400-ad@prueba.test cambió los contactos de ayuda. Telegram @ayuda_inventada → Telegram @otra_inventada';
  assert not exists (select 1 from privado.novedades n where n.usuario_id = pg_temp.id('ad'));
  delete from privado.novedades;
end $$;
set local role authenticated;

-- 7. La vista previa: cuántos, qué fecha tendría cada uno, y a quién no y por qué. No cambia nada.
do $$
declare r jsonb; antes text := pg_temp.quedan();
begin
  perform pg_temp.soy('ad');
  assert antes = 'a1=10 a2=-10 a3=-2 a4=20 a5=20 a6=20 a7=-1' and pg_temp.causa('a7') = 'numero_repetido', antes || pg_temp.causa('a7');
  r := public.control_vista_previa_dias(3, null, pg_temp.ciudad());
  assert r @> '{"dias": 3, "personas": 4, "vuelven": 1, "mas": false, "fuera": {"bloqueado": 1, "sin_uso": 1, "numero_repetido": 1}}', r::text;
  assert (select string_agg(right(f ->> 'nombre', 2) || ' ' || round(extract(epoch from (f ->> 'quedaria')::timestamptz - now()) / 86400) || case when f ? 'en_pausa' then ' pausa' else '' end,
    ', ' order by n) from jsonb_array_elements(r -> 'filas') with ordinality x(f, n)) = 'a1 13, a2 3 pausa, a3 3, a5 23', r ->> 'filas';
  assert (r ->> 'desde')::timestamptz = date_trunc('second', now() + interval '3 days') and (r ->> 'hasta')::timestamptz = date_trunc('second', now() + interval '23 days');
  r := public.control_vista_previa_dias(3, null, pg_temp.ciudad(), 0, true);
  assert (select string_agg(right(f ->> 'nombre', 2) || ' ' || (f ->> 'fuera'), ', ' order by n) from jsonb_array_elements(r -> 'filas') with ordinality x(f, n))
    = 'a4 bloqueado, a6 sin_uso, a7 numero_repetido' and not r -> 'filas' -> 0 ? 'quedaria', r ->> 'filas';
  assert r ->> 'huella' = public.control_vista_previa_dias(3, null, pg_temp.ciudad()) ->> 'huella';
  -- A unos cuantos, con uno que no es conductor y otro que no existe.
  r := public.control_vista_previa_dias(3, array[pg_temp.id('a1'), pg_temp.id('a1'), pg_temp.id('c1'), gen_random_uuid(), null]);
  assert r @> '{"personas": 1, "fuera": {"no_conductor": 2}}', r::text;
  -- Por partes.
  r := public.control_vista_previa_dias(3, null, pg_temp.ciudad('Averiamuchos'));
  assert r @> '{"personas": 23, "mas": true}' and jsonb_array_length(r -> 'filas') = 20, r::text;
  assert (r -> 'filas') <> (public.control_vista_previa_dias(3, null, pg_temp.ciudad('Averiamuchos'), 1) -> 'filas')
    and jsonb_array_length(public.control_vista_previa_dias(3, null, pg_temp.ciudad('Averiamuchos'), 1) -> 'filas') = 3;
  -- A todos.
  assert (public.control_vista_previa_dias(3, null, '{}') ->> 'personas')::integer >= 29;
  assert pg_temp.quedan() = antes;
end $$;

-- 8. Lo que no se admite.
do $$
declare h text;
begin
  perform pg_temp.soy('ad');
  perform pg_temp.falla('select public.control_vista_previa_dias(0, null, ''{}'')', '22023', 'dias');
  perform pg_temp.falla('select public.control_vista_previa_dias(31, null, ''{}'')', '22023', 'dias');
  perform pg_temp.falla('select public.control_vista_previa_dias(3)', '22023');
  perform pg_temp.falla('select public.control_vista_previa_dias(3, ''{}'', ''{}'')', '22023');
  perform pg_temp.falla('select public.control_vista_previa_dias(3, null, ''{"rol": "cliente"}'')', '22023');
  perform pg_temp.falla('select public.control_vista_previa_dias(3, null, ''[]'')', '22023');
  h := public.control_vista_previa_dias(3, null, pg_temp.ciudad()) ->> 'huella';
  perform pg_temp.falla(format('select public.control_dar_dias(%L, %L, 3, '' x '', null, %L)', pg_temp.v(20), h, pg_temp.ciudad()), '22023', 'motivo');
  perform pg_temp.falla(format('select public.control_dar_dias(null, %L, 3, ''Avería'', null, %L)', h, pg_temp.ciudad()), '22023');
  -- Sin haberlo mirado, o mirando otra cosa: otros días u otra gente.
  perform pg_temp.falla(format('select public.control_dar_dias(%L, null, 3, ''Avería'', null, %L)', pg_temp.v(20), pg_temp.ciudad()), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_dar_dias(%L, %L, 4, ''Avería'', null, %L)', pg_temp.v(20), h, pg_temp.ciudad()), 'PT409', 'cambio');
  perform pg_temp.falla(format('select public.control_dar_dias(%L, %L, 3, ''Avería'', null, ''{}'')', pg_temp.v(20), h), 'PT409', 'cambio');
  h := public.control_vista_previa_dias(3, array[pg_temp.id('a4')]) ->> 'huella';
  perform pg_temp.falla(format('select public.control_dar_dias(%L, %L, 3, ''Avería'', array[%L]::uuid[])', pg_temp.v(20), h, pg_temp.id('a4')), '22023', 'nadie');
  perform pg_temp.falla(format('select public.control_vista_previa_deshacer_dias(%L)', pg_temp.v(20)), 'PT404');
  perform pg_temp.falla(format('select public.control_deshacer_dias(%L, null)', pg_temp.v(20)), 'PT404');
end $$;
-- Gratis para todos, ahora o hasta una fecha: no hay nada que reponer ni que estropear.
reset role;
update public.ajustes set cobro_desde = null;
select pg_temp.falla('select public.control_vista_previa_dias(3, null, ''{}'')', 'PT412') \g /dev/null
update public.ajustes set cobro_desde = now() + interval '5 days';
select pg_temp.falla('select public.control_vista_previa_dias(3, null, ''{}'')', 'PT412') \g /dev/null
select pg_temp.falla('select public.control_dar_dias(gen_random_uuid(), '''', 3, ''Avería'', null, ''{}'')', 'PT412') \g /dev/null
select pg_temp.empezar() \g /dev/null
set local role authenticated;

-- 9. Se dan los que se vieron, una sola vez. Queda quién, cuándo, a cuántos y por qué.
do $$
declare r jsonb; h text;
begin
  perform pg_temp.soy('ad');
  h := public.control_vista_previa_dias(3, null, pg_temp.ciudad()) ->> 'huella';
  r := pg_temp.da(1);
  assert r = jsonb_build_object('id', pg_temp.v(1), 'dias', 3, 'motivo', 'Se cayó la red', 'personas', 4, 'dada_en', date_trunc('second', now()),
    'correo', 'prueba-0400-ad@prueba.test'), r::text;
  assert pg_temp.quedan() = 'a1=13 a2=3 a3=3 a4=20 a5=23 a6=20 a7=-1', pg_temp.quedan();
  assert pg_temp.causa('a2') = 'trabaja' and pg_temp.causa('a4') = 'bloqueado' and pg_temp.causa('a6') = 'sin_uso' and pg_temp.causa('a7') = 'numero_repetido';
  assert public.control_dar_dias(pg_temp.v(1), h, 3, 'Se cayó la red', null, pg_temp.ciudad()) = r and pg_temp.quedan() like 'a1=13 %', 'repetida';
  -- Otro administrador que lo miró antes: no los da otra vez.
  perform pg_temp.soy('ae');
  perform pg_temp.falla(format('select public.control_dar_dias(%L, %L, 3, ''Avería'', null, %L)', pg_temp.v(2), h, pg_temp.ciudad()), 'PT409', 'cambio');
  assert public.control_averias() -> 0 = r;
  assert public.control_ficha(pg_temp.id('a1')) #> '{cambios,0}' @> '{"por": "prueba-0400-ad@prueba.test", "cambios": {"averia": [null, "+3 días: Se cayó la red"]}}',
    public.control_ficha(pg_temp.id('a1')) ->> 'cambios';
end $$;

-- 10. Un pago confirmado, un día más o un bloqueo entre la vista previa y la orden: se dice y no se da nada.
do $$
declare h text; que text;
begin
  perform pg_temp.soy('ad');
  foreach que in array array['paga', 'alarga', 'bloquea'] loop
    perform pg_temp.empezar();
    h := public.control_vista_previa_dias(3, null, pg_temp.ciudad()) ->> 'huella';
    if que = 'paga' then perform pg_temp.paga('a2');
    elsif que = 'alarga' then perform pg_temp.alarga('a1', 1);
    else perform public.control_pausar(pg_temp.id('a1'), (public.control_ficha(pg_temp.id('a1')) #>> '{licencia,cambiada_en}')::timestamptz, 'Prueba');
    end if;
    perform pg_temp.falla(format('select public.control_dar_dias(%L, %L, 3, ''Avería'', null, %L)', pg_temp.v(3), h, pg_temp.ciudad()), 'PT409', 'cambio');
    assert pg_temp.queda('a5') = 20, que;
  end loop;
end $$;

-- 11. Deshacer: la vista previa dice quién quedaría en pausa. Se van solo esos días; lo pagado y lo que se dio después se queda.
do $$
declare r jsonb; h text; p uuid;
begin
  perform pg_temp.empezar();
  perform pg_temp.soy('ad');
  perform pg_temp.da(4);
  p := pg_temp.paga('a1');
  perform pg_temp.alarga('a5', 7);
  assert pg_temp.quedan() = 'a1=43 a2=3 a3=3 a4=20 a5=30 a6=20 a7=-1', pg_temp.quedan();
  r := public.control_vista_previa_deshacer_dias(pg_temp.v(4));
  assert r @> '{"dias": 3, "personas": 4, "quedan": 4, "se_pausan": 1, "mas": false}', r::text;
  assert (select string_agg(right(f ->> 'nombre', 2) || ' ' || round(extract(epoch from (f ->> 'quedaria')::timestamptz - now()) / 86400) || case when f ? 'se_pausa' then ' pausa' else '' end,
    ', ' order by n) from jsonb_array_elements(r -> 'filas') with ordinality x(f, n)) = 'a2 -10 pausa, a1 40, a3 -2, a5 27', r ->> 'filas';
  assert (select string_agg(right(f ->> 'nombre', 2) || ' ' || round(extract(epoch from (f ->> 'vence')::timestamptz - now()) / 86400), ', ' order by n)
    from jsonb_array_elements(r -> 'filas') with ordinality x(f, n)) = 'a2 3, a1 43, a3 3, a5 30', 'cuándo vence ahora: ' || (r ->> 'filas');
  assert pg_temp.quedan() like 'a1=43 a2=3 %', 'solo mirar no cambia nada';
  h := r ->> 'huella';
  perform pg_temp.falla(format('select public.control_deshacer_dias(%L, null)', pg_temp.v(4)), 'PT409', 'cambio');
  -- Mientras tanto a2 paga: ya no es lo que se vio.
  perform pg_temp.paga('a2');
  perform pg_temp.falla(format('select public.control_deshacer_dias(%L, %L)', pg_temp.v(4), h), 'PT409', 'cambio');
  assert not public.control_vista_previa_deshacer_dias(pg_temp.v(4)) ? 'se_pausan';
  r := pg_temp.quita(4);
  assert r ? 'deshecha_en' and r ->> 'deshecha_correo' = 'prueba-0400-ad@prueba.test' and r -> 'personas' = '4', r::text;
  -- a2 pagó en pausa si no se le hubieran dado: sus 30 días empiezan cuando pagó.
  assert pg_temp.quedan() = 'a1=40 a2=30 a3=-2 a4=20 a5=27 a6=20 a7=-1', pg_temp.quedan();
  assert public.control_deshacer_dias(pg_temp.v(4), 'otra') = r and pg_temp.quedan() like 'a1=40 a2=30 %', 'repetida';
  assert public.control_vista_previa_deshacer_dias(pg_temp.v(4)) @> '{"quedan": 0, "filas": []}';
  assert public.control_dar_dias(pg_temp.v(4), 'otra', 3, 'Avería', null, pg_temp.ciudad()) = r and pg_temp.quedan() like 'a1=40 %', 'repetir la primera orden no los vuelve a dar';
  -- El conductor ve la fecha buena en su pago, y deshacer ese pago sigue cuadrando.
  perform pg_temp.soy('a1');
  assert round(extract(epoch from (public.mi_pago() #>> '{historial,0,hasta}')::timestamptz - now()) / 86400) = 40, public.mi_pago()::text;
  perform pg_temp.soy('ad');
  perform pg_temp.deshace(p);
  assert pg_temp.queda('a1') = 10, pg_temp.queda('a1')::text;
end $$;

-- 12. Dos averías: se deshace la primera y queda la segunda; y al revés. Con un aviso de pago, no se le pausa.
do $$
begin
  perform pg_temp.soy('ad');
  for n in 1..2 loop
    perform pg_temp.empezar();
    perform pg_temp.da(5, 3);
    perform pg_temp.da(6, 10);
    assert pg_temp.quedan() like 'a1=23 a2=13 a3=13 %', pg_temp.quedan();
    perform pg_temp.quita(case n when 1 then 5 else 6 end);
    assert pg_temp.quedan() like case n when 1 then 'a1=20 a2=10 a3=10 %' else 'a1=13 a2=3 a3=3 %' end, pg_temp.quedan();
    perform pg_temp.quita(case n when 1 then 6 else 5 end);
    assert pg_temp.quedan() = 'a1=10 a2=-10 a3=-2 a4=20 a5=20 a6=20 a7=-1', pg_temp.quedan();
  end loop;
  perform pg_temp.empezar();
  perform pg_temp.soy('a2');
  perform public.avisar_pago();
  perform pg_temp.soy('ad');
  perform pg_temp.da(7);
  assert not public.control_vista_previa_deshacer_dias(pg_temp.v(7)) ? 'se_pausan';
  perform pg_temp.quita(7);
  assert pg_temp.causa('a2') = 'trabaja', pg_temp.causa('a2');
end $$;
reset role;

-- 13. A quien ya le tocaba pagar le sigue tocando: ni se le regala un mes ni se le cobra dos veces.
do $$
begin
  perform pg_temp.empezar();
  update public.licencias set mes_decidido = hasta where usuario_id = pg_temp.id('a2');
  perform pg_temp.da(8);
  assert (select mes_decidido = hasta from public.licencias where usuario_id = pg_temp.id('a2')) and public.le_toca_pagar(pg_temp.id('a2'));
  perform pg_temp.quita(8);
  assert (select mes_decidido = hasta and round(extract(epoch from hasta - now()) / 86400) = -10 from public.licencias where usuario_id = pg_temp.id('a2'));
  -- Nadie recibe novedades: la fecha nueva la ve al abrir.
  assert not exists (select 1 from privado.novedades n join gente g on n.usuario_id = pg_temp.id(g.quien) and g.ciudad = 'Averilandia');
end $$;

-- 14. Al azar: e1 lo hace todo; e2, lo mismo menos los días por avería y los pagos que luego se deshacen, en cualquier orden. Quedan igual.
create function pg_temp.limpio(nuevo boolean, repetido boolean) returns void language plpgsql as $$
begin
  perform pg_temp.empezar();
  update public.ajustes set cobro_desde = now() - case when nuevo then interval '80 days' else interval '40 days' end;
  update public.licencias set hasta = now() - interval '10 days', sin_prueba = repetido where usuario_id in (pg_temp.id('e1'), pg_temp.id('e2'));
end $$;
-- «Hoy» no se mueve: se atrasa todo lo demás.
create function pg_temp.pasan(dias integer) returns void language plpgsql as $$
declare d interval := make_interval(days => dias); dos uuid[] := array[pg_temp.id('e1'), pg_temp.id('e2')];
begin
  perform set_config('cobro.plazo', 'si', true);
  update public.ajustes set cobro_desde = cobro_desde - d;
  update public.licencias set desde = desde - d, conductor_desde = conductor_desde - d, hasta = hasta - d, guardado_en = guardado_en - d where usuario_id = any (dos);
  update public.pagos set resuelto_en = resuelto_en - d, recibido_en = recibido_en - d, hasta_antes = hasta_antes - d, hasta_despues = hasta_despues - d where usuario_id = any (dos);
  update privado.plazos set en = en - d, hasta_antes = hasta_antes - d, hasta_despues = hasta_despues - d, gratis = gratis - d, gratis_nuevo = gratis_nuevo - d, desde = desde - d
  where usuario_id = any (dos);
  perform set_config('cobro.plazo', '', true);
end $$;
do $$
declare
  vueltas constant integer := current_setting('prueba.vueltas')::integer;
  que text; n integer; malos uuid[]; averias integer[]; m text; pasos text; con public.licencias; sin public.licencias; quitadas integer := 0; siguiente integer := 100;
begin
  perform pg_temp.soy('ad');
  for v in 1..vueltas loop
    perform pg_temp.limpio(random() < 0.5, random() < 0.2);
    malos := '{}'; averias := '{}'; pasos := '';
    for paso in 1..14 loop
      que := (array['averia', 'averia', 'averia', 'averias', 'paga', 'pagan', 'pagan', 'pasan', 'pasan', 'pasan', 'pasan', 'alarga', 'quita', 'aplaza', 'empieza', 'empieza', 'prueba', 'margen'])
        [1 + floor(random() * 18)::int];
      n := 1 + floor(random() * 30)::int;
      if que = 'pasan' then perform pg_temp.pasan(n);
      elsif que = 'quita' then perform public.control_cambiar_ajustes('{"cobro_desde": null}');
      elsif que = 'aplaza' then perform public.control_cambiar_ajustes(jsonb_build_object('cobro_desde', now() + make_interval(days => n)));
      elsif que = 'empieza' then perform public.control_cambiar_ajustes('{"cobro_desde": "ahora"}');
      elsif que = 'prueba' then perform public.control_cambiar_ajustes(jsonb_build_object('dias_prueba', n));
      elsif que = 'margen' then perform public.control_cambiar_ajustes(jsonb_build_object('dias_margen', 1 + n % 9));
      elsif (select cobro_desde is null from public.ajustes) then continue;
      elsif que = 'alarga' then perform pg_temp.alarga('e1', n); perform pg_temp.alarga('e2', n);
      elsif que = 'pagan' then perform pg_temp.paga('e1', n); perform pg_temp.paga('e2', n);
      elsif que = 'paga' and cardinality(malos) < 1 then malos := malos || pg_temp.paga('e1', n);
      elsif que like 'averia%' and (select cobro_desde <= now() from public.ajustes)
            and not exists (select 1 from unnest(array['e1', 'e2']) q where pg_temp.causa(q) = 'numero_repetido') then
        siguiente := siguiente + 1;
        -- «averias» es para los dos y se queda; «averia», solo para e1 y se deshará.
        perform public.control_dar_dias(pg_temp.v(siguiente), public.control_vista_previa_dias(n, e.ids) ->> 'huella', n, 'Al azar', e.ids)
        from (select case when que = 'averia' then array[pg_temp.id('e1')] else array[pg_temp.id('e1'), pg_temp.id('e2')] end as ids) e;
        if que = 'averia' then averias := averias || siguiente; end if;
      else continue;
      end if;
      pasos := pasos || format(' %s %s', que, n);
      -- A veces se deshace todo a mitad y después sigue.
      if paso = 14 or random() < 0.1 then
        for m in select x from (select 'p' || p as x from unnest(malos) p union all select 'v' || w from unnest(averias) w) y order by random() loop
          if left(m, 1) = 'p' then perform pg_temp.deshace(substr(m, 2)::uuid); else perform pg_temp.quita(substr(m, 2)::integer); quitadas := quitadas + 1; end if;
        end loop;
        malos := '{}'; averias := '{}'; pasos := pasos || ' DESHACE';
      end if;
    end loop;
    for m in select x from (select 'p' || p as x from unnest(malos) p union all select 'v' || w from unnest(averias) w) y order by random() loop
      if left(m, 1) = 'p' then perform pg_temp.deshace(substr(m, 2)::uuid); else perform pg_temp.quita(substr(m, 2)::integer); quitadas := quitadas + 1; end if;
    end loop;
    select * into con from public.licencias where usuario_id = pg_temp.id('e1');
    select * into sin from public.licencias where usuario_id = pg_temp.id('e2');
    assert pg_temp.queda('e1') = pg_temp.queda('e2') and con.guardado = sin.guardado and con.tipo = sin.tipo,
      format('vuelta %s: quedan %s y %s, guardado %s y %s, %s y %s tras%s', v, pg_temp.queda('e1'), pg_temp.queda('e2'), con.guardado, sin.guardado, con.tipo, sin.tipo, pasos);
  end loop;
  assert quitadas > vueltas / 2, 'casi no se deshizo nada: ' || quitadas;
  raise notice '% vueltas, % averías deshechas', vueltas, quitadas;
end $$;

-- 15. La limpieza: al año ya no se deshace, pero los días siguen dados y el pago de después se deshace bien. Los contactos apagados, 90 días.
do $$
declare p uuid;
begin
  perform pg_temp.soy('ad');
  perform pg_temp.empezar();
  perform pg_temp.da(9);
  p := pg_temp.paga('a1');
  update privado.averias set dada_en = now() - interval '12 months' + interval '1 minute' where id = pg_temp.v(9);
  update privado.contactos_ayuda set activo = false, apagado_en = now() - interval '89 days' where canal = 'sms';
  perform public.olvidar_pagos();
  assert exists (select 1 from privado.averias where id = pg_temp.v(9)) and exists (select 1 from privado.contactos_ayuda where canal = 'sms');
  update privado.averias set dada_en = now() - interval '12 months' - interval '1 minute' where id = pg_temp.v(9);
  update privado.contactos_ayuda set apagado_en = now() - interval '91 days' where canal = 'sms';
  perform public.olvidar_pagos();
  assert not exists (select 1 from privado.averias where id = pg_temp.v(9)) and not exists (select 1 from privado.contactos_ayuda where canal = 'sms');
  assert pg_temp.queda('a1') = 43 and (select count(*) from privado.averias_usuarios where averia_id = pg_temp.v(9)) = 0;
  perform pg_temp.deshace(p);
  assert pg_temp.queda('a1') = 13, pg_temp.queda('a1')::text;
  -- Al borrar una cuenta se va lo suyo, y lo de los demás se deshace igual.
  perform pg_temp.empezar();
  perform pg_temp.da(10);
  delete from auth.users where id = pg_temp.id('a5');
  assert public.control_vista_previa_deshacer_dias(pg_temp.v(10)) @> '{"personas": 4, "quedan": 3}';
  perform pg_temp.quita(10);
  assert pg_temp.queda('a1') = 10;
end $$;

rollback;
\echo '✔ 40_ayuda_averia'
