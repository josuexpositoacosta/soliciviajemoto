-- Pruebas de borrar la cuenta propia: cuándo no se puede, que no queda nada de la persona, qué se queda y que solo toca a quien llama.
-- Una tabla nueva que apunte a la cuenta hace fallar el punto 2 hasta que se siembre aquí y se decida qué pasa con ella. Datos inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (gen_random_uuid(), 'Normal', 500, 30, true) on conflict do nothing;
\ir _tarjeta.sql

-- x borra su cuenta y tiene de todo · c cliente · d conductor · ad administra · n es x cuando vuelve · l conductor nuevo de verdad
create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000680' || lpad(quien, 2, '0'))::uuid $$;
create function pg_temp.cosa(cual text) returns uuid language sql as $$ select md5('0680' || cual)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')::text, true);
$$;
create function pg_temp.falla(orden text, codigo text, detalle text default null, pista text default null) returns void language plpgsql as $$
declare hubo text; el_detalle text; la_pista text; dijo text;
begin
  begin
    execute orden;
  exception when others then
    get stacked diagnostics hubo = returned_sqlstate, el_detalle = pg_exception_detail, la_pista = pg_exception_hint, dijo = message_text;
  end;
  assert hubo is not distinct from codigo and (detalle is null or detalle = el_detalle) and (pista is null or pista = la_pista),
    format('esperaba %s %s %s y hubo %s %s %s (%s) en: %s', codigo, detalle, pista, hubo, el_detalle, la_pista, dijo, orden);
end $$;
create function pg_temp.registrar(quien text, telefono text, chapa text) returns void language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  perform public.abrir_app('borrar-0680-' || quien, 'Redmi', '0.4.0');
  perform public.completar_registro('conductor', telefono, true, 'Suzuki', chapa, 'Roja', 'moto', 1);
end $$;
-- En qué tablas aparece algo suyo, mirando la fila entera: también lo que va dentro de un texto o de un JSON, sin clave foránea.
create function pg_temp.donde_sale() returns text[] language plpgsql as $$
declare
  suyo constant text := 'Zoraida|Quintanilla|5 968 0001|59680001|P968001|borrar-0680-x|' || pg_temp.id('fa');
  t regclass; sale boolean; r text[] := '{}';
begin
  for t in select c.oid from pg_class c
           where c.relkind = 'r' and c.relnamespace::regnamespace::text in ('public', 'privado', 'auth') and has_table_privilege(c.oid, 'select')
           order by c.oid::regclass::text loop
    execute format('select exists (select 1 from %s x where x::text ~* %L)', t, suyo) into sale;
    if sale then r := r || t::text; end if;
  end loop;
  return r;
end $$;
-- Las columnas que apuntan a una persona: tabla, columna, a dónde y qué pasa al borrarla.
create view pg_temp.apuntan as
  select f.conrelid::regclass::text as tabla, a.attname::text as columna, f.confrelid::regclass::text as a_donde, f.confdeltype as al_borrar
  from pg_constraint f join pg_attribute a on a.attrelid = f.conrelid and a.attnum = f.conkey[1]
  where f.contype = 'f' and f.confrelid in ('public.perfiles'::regclass, 'auth.users'::regclass)
    and f.connamespace::regnamespace::text in ('public', 'privado');
grant execute on all functions in schema pg_temp to authenticated, anon;

insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), correo, case when s = 'ad' then '{"rol": "admin"}' else '{}' end::jsonb
from (values ('fa', 'Zoraida-0680@prueba.test'), ('c1', 'c-0680@prueba.test'), ('d1', 'd-0680@prueba.test'), ('ad', 'ad-0680@prueba.test'),
  ('e1', 'l-0680@prueba.test')) v(s, correo);
insert into public.perfiles (id, nombre, email, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select pg_temp.id(s), nombre, s || '-0680@prueba.test', rol::public.rol_usuario, 'Borralandia', tel, true, 'SRID=4326;POINT(-79.95 22.4)', now()
from (values ('fa', 'Zoraida Quintanilla', 'cliente', null), ('c1', 'Cliente Uno', 'cliente', '+53 5 968 0002'),
  ('d1', 'Conductor Dos', 'conductor', '+53 5 968 0003'), ('ad', 'Quien Administra', 'cliente', null), ('e1', 'Llega Nuevo', 'cliente', null)) v(s, nombre, rol, tel);
update public.ajustes set cobro_desde = null, version_minima = null, version_ultima = null, comprobar_numero_sms = false;

set local role authenticated;
select pg_temp.soy('fa') \g /dev/null
do $$ begin
  perform public.abrir_app('borrar-0680-x', 'Redmi', '0.4.0');
  perform public.completar_registro('conductor', '+53 5 968 0001', true, 'Suzuki', 'P968001', 'Roja', 'moto', 1);
end $$;
reset role;
select set_config('request.jwt.claims', '', true) \g /dev/null

-- ---------------------------------------------------------------------------------------------
-- De todo, en cada tabla que apunta a una cuenta
-- ---------------------------------------------------------------------------------------------
do $$
declare
  x uuid := pg_temp.id('fa');
  c uuid := pg_temp.id('c1');
  d uuid := pg_temp.id('d1');
  la_tarifa uuid := (select t.id from public.tarifas t order by t.general desc limit 1);
  aqui constant extensions.geography := 'SRID=4326;POINT(-79.95 22.4)';
begin
  update public.perfiles set foto_url = 'https://foto.test/zoraida.jpg' where id = x;
  insert into auth.sessions (id, user_id) values (pg_temp.cosa('sesion'), x);
  insert into auth.identities (provider_id, user_id, identity_data, provider) values ('0680', x, '{"sub": "0680", "email": "zoraida-0680@prueba.test"}', 'google');
  insert into auth.audit_log_entries (id, payload) values (gen_random_uuid(), json_build_object('actor_id', x, 'actor_username', 'zoraida-0680@prueba.test'));
  insert into privado.codigos_aviso (sesion, usuario_id, codigo) values (pg_temp.cosa('sesion'), x, 'codigo-de-prueba-0680-zoraida');
  insert into privado.sesiones_telefono (sesion, usuario_id) values (pg_temp.cosa('sesion'), x) on conflict do nothing;
  insert into privado.cuentas_varios_telefonos (usuario_id, dia) values (x, current_date) on conflict do nothing;
  insert into public.licencias_cambios (usuario_id, cambios) values (x, '{}');

  -- Viajes: suyos como cliente, los que llevó, uno abierto suyo y un precio esperando en el de otro.
  insert into public.solicitudes (id, cliente_id, conductor_id, origen, ciudad, estado, recogida_en, cerrada_en, punto_referencia, es_domicilio) values
    (pg_temp.cosa('suyo'), x, d, aqui, 'Borralandia', 'completada', now() - interval '2 days', now() - interval '2 days', 'Casa de Zoraida', true),
    (pg_temp.cosa('llevado'), c, x, aqui, 'Borralandia', 'completada', now() - interval '1 day', now() - interval '1 day', 'El parque', false),
    (pg_temp.cosa('abierto'), x, null, aqui, 'Borralandia', 'abierta', null, null, 'Casa de Zoraida', false),
    (pg_temp.cosa('de c'), c, null, aqui, 'Borralandia', 'abierta', null, null, 'El parque', false);
  insert into public.domicilios (solicitud_id, tipo, icono, tamano, recibe_nombre, recibe_telefono, paga)
  values (pg_temp.cosa('suyo'), 'Comida', 'comida', 'Pequeño', 'Prima de Zoraida', '+53 5 968 0001', 'manda');
  insert into public.ofertas (id, solicitud_id, conductor_id, precio, moneda, distancia_m, estado) values
    (pg_temp.cosa('o1'), pg_temp.cosa('llevado'), x, 300, 'CUP', 100, 'aceptada'),
    (pg_temp.cosa('o2'), pg_temp.cosa('de c'), x, 250, 'CUP', 100, 'enviada'),
    (pg_temp.cosa('o3'), pg_temp.cosa('abierto'), d, 200, 'CUP', 100, 'enviada');
  update public.solicitudes set oferta_aceptada_id = pg_temp.cosa('o1') where id = pg_temp.cosa('llevado');
  insert into privado.viajes_acordados (solicitud_id, conductor_id, nombre) values (pg_temp.cosa('llevado'), x, 'Zoraida Quintanilla');
  insert into public.pedidos_preferidos (solicitud_id, conductor_id, hasta) values (pg_temp.cosa('de c'), x, now());
  insert into public.contactos (id, cliente_id, conductor_id, medio, en, dia) values
    (gen_random_uuid(), x, d, 'llamada', now(), current_date), (gen_random_uuid(), c, x, 'sms', now(), current_date);
  insert into public.eventos_uso (usuario_id, tipo, ubicacion) values (x, 'llamada', aqui);

  -- Conductores cerca y niveles.
  insert into public.fichas_publicas (conductor_id, id) values (x, 'ficha-0680') on conflict do nothing;
  insert into public.fichas_abiertas (usuario_id, ficha) values (x, 'otra-0680');
  insert into public.conductores_guardados (cliente_id, conductor_id) values (x, d), (c, x);
  insert into public.busquedas_conductor (usuario_id, momentos) values (x, array[now()]);
  insert into privado.niveles (usuario_id, viajes) values (x, 3) on conflict do nothing;
  insert into privado.niveles_clientes (conductor_id, cliente_id, mes, viajes) values (x, c, '2026-12-01', 1), (d, x, '2026-12-01', 1);

  -- Ayudas entre conductores, ya cerradas.
  insert into public.auxilios (id, conductor_id, tipo, icono, nota, pago, estado, caduca_en, ayuda_id, voy_en, cerrado_en) values
    (pg_temp.cosa('a1'), x, 'Goma', 'goma', 'Soy Zoraida, en la curva', false, 'terminado', now(), d, now(), now()),
    (pg_temp.cosa('a2'), d, 'Goma', 'goma', null, false, 'terminado', now(), x, now(), now());
  insert into privado.auxilio_no (auxilio_id, conductor_id) values (pg_temp.cosa('a2'), x);

  -- Dinero: uno confirmado, uno por revisar y uno con su número que aún no era de nadie.
  insert into public.pagos (id, medio, estado, razones, importe, moneda, numero, telefono, fecha, usuario_id, dias, nota, motivo, sms, resuelto_en) values
    (pg_temp.cosa('p1'), 'transferencia', 'confirmado', '{}', 500, 'CUP', 'FALSO06800001', '59680001', current_date, x, 30, 'Es de Zoraida', 'Para Zoraida',
      '{"importe": 500, "telefono": "59680001"}', now()),
    (pg_temp.cosa('p2'), 'transferencia', 'por_revisar', '{telefono_nuevo}', 400, 'CUP', 'FALSO06800002', '59680001', current_date, x, null, null, null, null, null),
    (pg_temp.cosa('p3'), 'transferencia', 'por_revisar', '{sin_conductor}', 300, 'CUP', 'FALSO06800003', '59680001', current_date, null, null, null, null, null, null);
  insert into public.pagos_cambios (pago_id, hecho, de, detalle) values (pg_temp.cosa('p1'), 'unido', x, 'Lo dijo Zoraida');
  insert into public.avisos_pago (usuario_id, numero) values (x, 'FALSO06800009');
  insert into public.pagos_esperados (usuario_id, tarifa_id, nombre, importe, moneda, dias) values (x, la_tarifa, 'Normal', 500, 'CUP', 30) on conflict do nothing;
  insert into privado.esperas_pago (usuario_id, id) values (x, gen_random_uuid());
  insert into privado.tarjetas_vistas (usuario_id, tarjeta_id) select x, t.id from privado.tarjetas_cobro t;
  insert into privado.plazos (usuario_id, hecho, hasta_antes, hasta_despues, guardado, margen) values (x, 'otro', now(), now(), '0', '0');
  insert into privado.codigos_numero (codigo, usuario_id, telefono) values ('06800680', x, '59680001');
  update public.telefonos_usados set comprobado_por = x, comprobado_en = now() where usuario_id = x;
  insert into public.revisiones (usuario_id, tipo, resumen, nota) values (x, 'chapa_repetida', '\x0680', 'La de Zoraida');

  -- Lo que hace control con varios a la vez.
  insert into public.desactivaciones (id, motivo, criterio) values (pg_temp.cosa('baja'), 'Prueba', 'sin7');
  insert into public.desactivaciones_usuarios (desactivacion_id, usuario_id, resultado) values (pg_temp.cosa('baja'), x, 'usada');
  insert into public.asignaciones_tarifa (id) values (pg_temp.cosa('tarifa'));
  insert into public.asignaciones_tarifa_usuarios (asignacion_id, usuario_id) values (pg_temp.cosa('tarifa'), x);
  insert into privado.averias (id, dias, motivo, personas) values (pg_temp.cosa('averia'), 1, 'Prueba', 1);
  insert into privado.averias_usuarios (averia_id, usuario_id, antes, despues) values (pg_temp.cosa('averia'), x, now(), now());

  -- Invitar: d la invitó y ya cuenta; ella invitó a c.
  insert into privado.codigos_invitar (usuario_id, codigo) values (x, 'CFCFCF') on conflict do nothing;
  insert into privado.codigos_probados (usuario_id, momentos) values (x, array[now()]);
  insert into public.referidos (id, invita_id, invitado_id, clase, estado, viajes, viajes_meta, puesto_en, hasta, contado_en) values
    (pg_temp.cosa('r1'), d, x, 'conductor', 'cuenta', 5, 5, now() - interval '9 days', now() + interval '9 days', now()),
    (pg_temp.cosa('r2'), x, c, 'cliente', 'apuntado', 1, 5, now(), now() + interval '9 days', null);
  insert into privado.premios (usuario_id, numero, dias, invitados) values (x, 1, 30, 10);

  -- Negocios, denuncias y actividades.
  insert into public.negocios (id, dueno_id, estado, nombre, telefono, publicado_en, foto) values
    (pg_temp.cosa('negocio'), x, 'publicado', 'Dulces Zoraida', '59680001', now(), pg_temp.cosa('foto')),
    (pg_temp.cosa('de d'), d, 'publicado', 'Taller Dos', null, now(), null);
  insert into privado.negocio_fotos (negocio_id, id, jpg) values (pg_temp.cosa('negocio'), pg_temp.cosa('foto'), decode('ffd8ff' || repeat('00', 200), 'hex'));
  insert into privado.negocio_fotos_dia (usuario_id, dia, cuantas) values (x, current_date, 1);
  insert into public.negocio_denuncias (id, negocio_id, usuario_id, motivo, nota) values
    (gen_random_uuid(), pg_temp.cosa('de d'), x, 'Ya no existe', 'Lo vio Zoraida'), (gen_random_uuid(), pg_temp.cosa('negocio'), c, 'Ya no existe', null);
  insert into public.actividades (id, estado, nombre, tipo, icono, sitio, punto, dia, desde, hasta, proponente_id)
  values (pg_temp.cosa('fiesta'), 'publicada', 'Carnaval', 'Fiesta', 'fiesta', 'El parque', aqui, current_date, '10:00', '20:00', x);

  -- Avisos por leer: suyos y los que la nombran a ella en la cuenta de otros.
  insert into privado.novedades (usuario_id, app, tipo, texto) values
    (x, 'viajes', 'negocios', 'Tu negocio ya se ve.'),
    (d, 'viajes', 'referidos', 'Zoraida ya cuenta. Te falta 1.'),
    (pg_temp.id('ad'), 'control', 'pago_en_espera', 'No aparece el pago de Zoraida Quintanilla (500 CUP). Se cumplieron las horas.');
  insert into privado.novedades (usuario_id, app, tipo, de, texto) values (pg_temp.id('ad'), 'control', 'pago_en_espera', x, 'Zoraida Quintanilla dice que pagó.');
  insert into privado.peticiones_cobro (usuario_id, minuto, cuantas) values (x, now(), 1);
  insert into privado.consultas_mapa (usuario_id, hora, cuantas) values (x, now(), 1);
  insert into privado.fallos_tareas (tarea, de, error) values ('preparar el pago', x, 'Zoraida no cuadra');
end $$;

-- 1. Permisos: con sesión y nada más, y el nombre de lo que toca no se puede cambiar por otro.
do $$
declare f constant regprocedure := 'public.borrar_mi_cuenta()';
begin
  assert has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute');
  assert (select p.prosecdef and p.proconfig = array['search_path=""'] and p.pronargs = 0 from pg_proc p where p.oid = f), 'sin argumentos y con la ruta fija';
end $$;

-- 2. Genérica: ninguna columna que apunte a una cuenta se queda sin sembrar arriba ni sin decidir qué pasa al borrarla.
do $$
declare
  a record; hay boolean; mal text[] := '{}';
  -- La fila se queda, sin la persona. Una nueva aquí: que no lleve nada suyo, y a la tabla de docs/03-datos.md.
  quedan constant text[] := array['pagos.usuario_id', 'pagos_cambios.de', 'solicitudes.conductor_id', 'auxilios.ayuda_id', 'actividades.proponente_id',
    'telefonos_usados.usuario_id', 'telefonos_usados.comprobado_por', 'referidos.invita_id', 'referidos.invitado_id'];
begin
  for a in select * from pg_temp.apuntan loop
    if a.al_borrar not in ('c', 'n') then
      mal := mal || format('%s.%s no deja borrar la cuenta', a.tabla, a.columna);
    end if;
    -- Qué administrador hizo algo: se vacía, y un administrador no se borra desde aquí.
    continue when a.a_donde = 'auth.users' and a.al_borrar = 'n';
    if a.al_borrar = 'n' and a.tabla || '.' || a.columna <> all (quedan) then
      mal := mal || format('%s.%s se queda sin haberlo decidido', a.tabla, a.columna);
    end if;
    execute format('select exists (select 1 from %s x where x.%I = %L)', a.tabla, a.columna, pg_temp.id('fa')) into hay;
    if not hay then
      mal := mal || format('%s.%s no está sembrada', a.tabla, a.columna);
    end if;
  end loop;
  -- Las que nombran a una persona sin clave foránea: nadie las borraría.
  select mal || coalesce(array_agg(format('%s.%s no lleva clave foránea', c.oid::regclass, t.attname)), '{}') into mal
  from pg_class c join pg_attribute t on t.attrelid = c.oid and t.attnum > 0 and not t.attisdropped
  where c.relkind = 'r' and c.relnamespace::regnamespace::text in ('public', 'privado') and t.atttypid in ('uuid'::regtype, 'uuid[]'::regtype)
    and t.attname ~ '(usuario|cliente|conductor|dueno|persona|quien|invita|proponente|ayuda_id)'
    and not exists (select 1 from pg_constraint f where f.contype = 'f' and f.conrelid = c.oid and t.attnum = any (f.conkey));
  assert mal = '{}', array_to_string(mal, ' · ');
  assert cardinality(pg_temp.donde_sale()) > 40, 'la búsqueda encuentra lo sembrado: ' || array_to_string(pg_temp.donde_sale(), ', ');
end $$;

-- 3. No se puede: sin sesión, administrando, o con algo en marcha. Dice qué y, a quien lo lleva, cuál.
set local role authenticated;
do $$ begin
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.falla('select public.borrar_mi_cuenta()', '42501');
  perform pg_temp.soy('ad');
  perform pg_temp.falla('select public.borrar_mi_cuenta()', 'PT409', 'admin');
end $$;
reset role;
do $$
declare
  marcha uuid := pg_temp.cosa('en marcha');
  no_deja constant text := 'select public.borrar_mi_cuenta()';
begin
  perform pg_temp.soy('fa');
  insert into public.solicitudes (id, cliente_id, conductor_id, origen, ciudad, estado, recogida_en)
  values (marcha, pg_temp.id('fa'), pg_temp.id('d1'), 'SRID=4326;POINT(-79.95 22.4)', 'Borralandia', 'asignada', now() + interval '3 hours');
  perform pg_temp.falla(no_deja, 'PT409', 'viaje', '');
  update public.solicitudes set cliente_id = pg_temp.id('c1'), conductor_id = pg_temp.id('fa') where id = marcha;
  perform pg_temp.falla(no_deja, 'PT409', 'viaje', marcha::text);
  update public.solicitudes set es_domicilio = true where id = marcha;
  perform pg_temp.falla(no_deja, 'PT409', 'domicilio', marcha::text);
  -- Entregado, con el dinero de otro encima.
  insert into public.domicilios (solicitud_id, tipo, icono, tamano, paga, cobro, entrega, entregado_en)
  values (marcha, 'Comida', 'comida', 'Pequeño', 'manda', 900, 'entregado', now());
  update public.solicitudes set estado = 'completada', cerrada_en = now() where id = marcha;
  perform pg_temp.falla(no_deja, 'PT409', 'dinero', marcha::text);
  delete from public.solicitudes where id = marcha;
  -- Una ayuda aceptada, la pidiera o vaya ella.
  insert into public.auxilios (id, conductor_id, tipo, icono, pago, punto, estado, caduca_en, ayuda_id, voy_en)
  values (marcha, pg_temp.id('fa'), 'Goma', 'goma', false, 'SRID=4326;POINT(-79.95 22.4)', 'en_camino', now() + interval '1 hour', pg_temp.id('d1'), now());
  perform pg_temp.falla(no_deja, 'PT409', 'ayuda');
  update public.auxilios set conductor_id = pg_temp.id('d1'), ayuda_id = pg_temp.id('fa') where id = marcha;
  perform pg_temp.falla(no_deja, 'PT409', 'ayuda');
  delete from public.auxilios where id = marcha;
  -- Uno olvidado hace más de 12 horas no la deja atrapada: se queda para el punto 4.
  insert into public.solicitudes (id, cliente_id, conductor_id, origen, ciudad, estado, recogida_en)
  values (marcha, pg_temp.id('fa'), pg_temp.id('d1'), 'SRID=4326;POINT(-79.95 22.4)', 'Borralandia', 'asignada', now() - interval '13 hours');
  assert exists (select 1 from public.perfiles where id = pg_temp.id('fa')), 'nada de lo anterior borró';
end $$;

-- 4. Se borra. Repetirla, como si la respuesta se hubiera perdido, no falla ni toca nada más.
set local role authenticated;
select public.borrar_mi_cuenta() \g /dev/null
select public.borrar_mi_cuenta() \g /dev/null
reset role;
set constraints all immediate;

-- 5. Genérica: no queda nada suyo en ninguna tabla, ni en las de entrar. Solo quién llevó a quién, 90 días y a la vista de nadie (76_viaje_seguro.sql).
do $$
declare a record; hay boolean;
begin
  assert pg_temp.donde_sale() = '{privado.rastro_viajes}' and (select count(*) from privado.rastro_viajes) = 3, 'queda algo suyo en: ' || array_to_string(pg_temp.donde_sale(), ', ');
  for a in select * from pg_temp.apuntan loop
    execute format('select exists (select 1 from %s x where x.%I = %L)', a.tabla, a.columna, pg_temp.id('fa')) into hay;
    assert not hay, format('queda en %s.%s', a.tabla, a.columna);
  end loop;
end $$;

-- 6. Lo que se queda: el dinero sin nombre, el viaje del otro, la invitación que cuenta, lo publicado y la marca. Los demás, enteros.
do $$
declare g public.pagos;
begin
  select * into g from public.pagos where id = pg_temp.cosa('p1');
  assert g.estado = 'confirmado' and g.importe = 500 and g.numero = 'FALSO06800001' and g.sms = '{"importe": 500}'
    and num_nonnulls(g.usuario_id, g.telefono, g.nota, g.motivo) = 0, g::text;
  assert (select x.estado = 'por_revisar' and x.importe = 400 and x.razones = '{sin_conductor}' from public.pagos x where x.id = pg_temp.cosa('p2'));
  assert (select x.importe = 300 from public.pagos x where x.id = pg_temp.cosa('p3'));
  assert (select s.estado = 'completada' and s.conductor_id is null from public.solicitudes s where s.id = pg_temp.cosa('llevado'));
  assert (select s.estado = 'abierta' from public.solicitudes s where s.id = pg_temp.cosa('de c'));
  assert not exists (select 1 from public.solicitudes s where s.id = pg_temp.cosa('abierto')), 'su pedido abierto se va';
  assert (select r.estado = 'cuenta' and r.invita_id = pg_temp.id('d1') from public.referidos r where r.id = pg_temp.cosa('r1')), 'a quien la invitó le sigue contando';
  assert (select n.texto from privado.novedades n where n.usuario_id = pg_temp.id('d1') and n.tipo = 'referidos') = 'Tu invitado ya cuenta. Te falta 1.';
  assert (select t.estado = 'publicada' from public.actividades t where t.id = pg_temp.cosa('fiesta'));
  assert (select count(*) from public.telefonos_usados t where t.usuario_id is null and t.comprobado_por is null
          and t.resumen in (public.resumen('59680001'), public.resumen('borrar-0680-x'), public.resumen('zoraida-0680@prueba.test'))) = 3, 'la marca';
  assert (select count(*) from public.perfiles p where p.id in (pg_temp.id('c1'), pg_temp.id('d1'), pg_temp.id('ad'), pg_temp.id('e1'))) = 4;
  assert (select count(*) from auth.users u where u.id::text like '00000000-0000-0000-0000-0000000680%') = 4;
end $$;

-- 7. Vuelve con su cuenta de Google: otra cuenta, vacía y sin otra prueba. A quien llega de verdad por primera vez no le cambia nada.
insert into auth.users (id, email) values (pg_temp.id('b1'), 'zoraida-0680@prueba.test');
insert into public.perfiles (id, nombre, ciudad) values (pg_temp.id('b1'), 'Zoraida Quintanilla', 'Borralandia');
set local role authenticated;
do $$ begin
  perform pg_temp.registrar('b1', '+53 5 968 0011', 'P968011');
  perform pg_temp.registrar('e1', '+53 5 968 0012', 'P968012');
end $$;
reset role;
do $$ begin
  assert (select l.sin_prueba from public.licencias l where l.usuario_id = pg_temp.id('b1')), 'no repite la prueba';
  assert (select count(*) from public.revisiones r where r.usuario_id = pg_temp.id('b1') and r.resuelta_en is null) = 1, 'lo decide control';
  assert (select not l.sin_prueba from public.licencias l where l.usuario_id = pg_temp.id('e1')), 'el nuevo tiene la suya';
end $$;

-- 8. Un cliente que nunca tuvo prueba no deja marca, y no se lleva nada de los demás.
do $$
declare antes bigint := (select count(*) from public.telefonos_usados);
begin
  perform pg_temp.soy('c1');
  perform public.borrar_mi_cuenta();
  assert not exists (select 1 from auth.users where id = pg_temp.id('c1')) and (select count(*) from public.telefonos_usados) = antes;
  assert (select count(*) from auth.users u where u.id::text like '00000000-0000-0000-0000-0000000680%') = 4;
end $$;

rollback;
\echo '✔ 68_borrar_cuenta'
