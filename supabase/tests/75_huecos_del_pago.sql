-- Lo que tiene que pasar en los casos raros del pago (docs/18-pago-directo.md, L24). Teléfonos, tarjetas y números inventados.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000750' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0750-' || quien || '@prueba.test')
    || case when quien ~ '^ad|^ae' then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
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
-- a1 y a2 conductores en pausa sin pagar · c1 cliente · ad administrador
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0750-' || s || '@prueba.test', case when s = 'ad' then '{"rol": "admin"}' else '{}' end::jsonb from unnest(array['a1', 'a2', 'c1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Hueco ' || s, case when s ~ '^a\d' then 'conductor' else 'cliente' end::public.rol_usuario, 'Huecolandia',
       case when s ~ '\d' then '+53 5 975 000' || right(s, 1) end, s ~ '\d' from unnest(array['a1', 'a2', 'c1', 'ad']) s;
insert into public.licencias (usuario_id, desde, hasta) select pg_temp.id(s), now() - interval '200 days', now() from unnest(array['a1', 'a2']) s;
update public.tarifas set general = false where general;
insert into public.tarifas (id, nombre, importe, cada_dias, general) values ('75000000-0000-0000-0000-000000000001', 'Normal', 500, 30, true);
\ir _tarjeta.sql

-- Todo lo que se confirma solo está encendido, y las reglas, como vienen.
create function pg_temp.limpio(reglas jsonb default '{}', solo boolean default true) returns void language plpgsql as $$
declare todos uuid[] := array[pg_temp.id('a1'), pg_temp.id('a2')];
begin
  delete from privado.esperas_pago where usuario_id = any (todos);
  delete from public.pagos where usuario_id = any (todos) or numero like 'FALSO75%' or to_jsonb(pagos) ->> 'numero_repetido' like 'FALSO75%';
  delete from public.avisos_pago where usuario_id = any (todos);
  delete from public.pagos_esperados where usuario_id = any (todos);
  delete from privado.plazos where usuario_id = any (todos);
  delete from privado.premios where usuario_id = any (todos);
  delete from privado.novedades where usuario_id = pg_temp.id('ad');
  delete from privado.fallos_tareas;
  delete from privado.peticiones_cobro where usuario_id = any (todos);
  update public.funciones set valores = '{"pago_a_mano": "solo"}' || reglas where clave = 'pago';
  update public.ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0, dias_margen = 5, dias_prueba = 30,
    dias_aviso_previo = 15, dias_aviso = '{7,3,1}', pago_automatico = solo, pago_automatico_max = null, version_minima = null, comprobar_numero_sms = false;
  update public.tarifas set importe = 500, cada_dias = 30 where id = '75000000-0000-0000-0000-000000000001';
  update public.licencias set conductor_desde = now() - interval '50 days', hasta = now() - interval '10 days', tipo = 'prueba', sin_prueba = false,
    guardado = '0', guardado_en = null where usuario_id = any (todos);
  update privado.telefonos_desde set desde = now() - interval '60 days' where usuario_id = any (todos);
  perform pg_temp.soy('ad');
end $$;
create function pg_temp.pago(n text) returns uuid language sql as $$ select md5('hueco' || n)::uuid $$;
create function pg_temp.num(n text) returns text language sql as $$ select 'FALSO75' || lpad(n, 6, '0') $$;
-- Llega a control el SMS de quien cobra, con el teléfono de ese conductor: estado y qué no cuadra.
create function pg_temp.llega(n text, quien text, importe numeric default 500, cambios jsonb default '{}') returns text language plpgsql as $$
declare r text;
begin
  perform pg_temp.soy('ad');
  select concat_ws(' ', x ->> 'estado', (select string_agg(z, '+') from jsonb_array_elements_text(x -> 'razones') z)) into r
  from jsonb_array_elements(public.control_recibir_sms(jsonb_build_array(jsonb_build_object('id', pg_temp.pago(n), 'numero', pg_temp.num(n), 'importe', importe,
    'fecha', (now() at time zone 'America/Havana')::date, 'cuenta', '3333', 'telefono', '5975000' || right(quien, 1)) || cambios))) x;
  return r;
end $$;
-- Ese conductor abre el pago y manda lo que leyó en su SMS.
create function pg_temp.avisa(quien text, n text, tarjeta text default null, cuanto numeric default 500) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy(quien);
  perform public.mi_pago(false, pg_temp.pago(quien || n));
  r := public.avisar_pago(p_numero => pg_temp.num(n), p_id => pg_temp.pago(quien || n), p_respuesta => 'si', p_origen => 'sms', p_importe => cuanto, p_tarjeta_fin => tarjeta);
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
create function pg_temp.licencia(quien text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy(quien);
  select to_jsonb(v) into r from public.verificar_licencia('inventada') v;
  perform pg_temp.soy('ad');
  return r;
end $$;
create function pg_temp.causa(quien text) returns text language sql as $$ select coalesce(causa, 'trabaja') from public.situacion_licencia(pg_temp.id(quien)) $$;
create function pg_temp.lista(quien text) returns jsonb language sql as $$ select public.control_lista_espera(0, null, pg_temp.id(quien)) #> '{filas,0}' $$;
create function pg_temp.decide(quien text, decision text, motivo text default null) returns jsonb language sql as $$
  select public.control_decidir_aviso((f ->> 'id')::bigint, (select x.cambiada_en from privado.esperas_pago x where x.n = (f ->> 'id')::bigint), decision, motivo)
  from pg_temp.lista(quien) f;
$$;
create function pg_temp.marca(n text) returns timestamptz language sql as $$ select cambiada_en from public.pagos where id = pg_temp.pago(n) $$;
create function pg_temp.confirma(n text, quien text, dias integer default null) returns jsonb language sql as $$
  select public.control_confirmar_pago(pg_temp.pago(n), pg_temp.id(quien), pg_temp.marca(n), dias) $$;
create function pg_temp.deshace(n text) returns jsonb language sql as $$ select public.control_deshacer_pago(pg_temp.pago(n), pg_temp.marca(n), 'No era') $$;
create function pg_temp.cuota(n text) returns jsonb language sql as $$ select public.pago_para_control(g) -> 'cuota' from public.pagos g where g.id = pg_temp.pago(n) $$;
create function pg_temp.queda(quien text) returns interval language sql as $$
  select z.vence - now() from public.licencias l, public.ajustes a, public.plazo_licencia(l, a) z where l.usuario_id = pg_temp.id(quien);
$$;
create function pg_temp.novedades() returns text language sql as $$
  select coalesce(string_agg(texto, ' | ' order by id), '') from privado.novedades where usuario_id = pg_temp.id('ad') and app = 'control' $$;
create function pg_temp.plazo(quien text, hasta interval) returns void language sql as $$
  update public.licencias set hasta = now() + plazo.hasta where usuario_id = pg_temp.id(quien) $$;

-- Ese conductor abre el pago y dice que pagó, sin número.
create function pg_temp.dice(quien text, n text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.soy(quien);
  perform public.mi_pago(false, pg_temp.pago(quien || n));
  r := public.avisar_pago(p_id => pg_temp.pago(quien || n), p_respuesta => 'si');
  perform pg_temp.soy('ad');
  return r;
end $$;
create function pg_temp.rechaza(n text) returns jsonb language sql as $$ select public.control_rechazar_pago(pg_temp.pago(n), pg_temp.marca(n), 'No sé de quién es') $$;
create function pg_temp.como(n text) returns text language sql as $$
  select concat_ws(' ', g.estado, right(g.usuario_id::text, 2), nullif(array_to_string(g.razones, '+'), '')) from public.pagos g where g.id = pg_temp.pago(n) $$;
create function pg_temp.ayer() returns date language sql as $$ select (now() at time zone 'America/Havana')::date - 1 $$;
create function pg_temp.efectivo(n text, quien text, medio text default 'efectivo') returns jsonb language sql as $$
  select public.control_registrar_pago(pg_temp.pago(n), pg_temp.id(quien), medio, 500, 'En mano', p_otro_mas => true) $$;
-- Un aviso que se rechaza; días después hace la transferencia, y se le acaba otra vez.
create function pg_temp.falso(quien text, n text) returns void language plpgsql as $$
begin
  perform pg_temp.dice(quien, n);
  perform pg_temp.decide(quien, 'rechazar', 'No llegó');
  update privado.esperas_pago set avisado_en = now() - interval '4 days' where id = pg_temp.pago(quien || falso.n);
  if pg_temp.llega('9' || n, quien) <> 'confirmado' then
    perform pg_temp.confirma('9' || n, quien);
  end if;
  perform pg_temp.plazo(quien, '-10 days');
end $$;

-- 1. Una transferencia rechazada sin saber de quién era vuelve a «por revisar» cuando su conductor da el número. La confirma una persona.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  assert pg_temp.llega('10', 'a1', cambios => '{"telefono": null}') = 'por_revisar sin_conductor';
  perform pg_temp.rechaza('10');
  r := pg_temp.avisa('a1', '10');
  assert r ->> 'estado' = 'en_revision' and r ->> 'espera' = 'a_mano', r::text;
  assert pg_temp.como('10') = 'por_revisar a1 reclamado' and pg_temp.causa('a1') = 'trabaja' and pg_temp.queda('a1') = '-10 days', pg_temp.como('10');
  assert pg_temp.novedades() like '%Hueco a1%500 CUP%', pg_temp.novedades();
  perform pg_temp.avisa('a1', '10');
  assert pg_temp.novedades() not like '%|%' and pg_temp.como('10') = 'por_revisar a1 reclamado', 'repetirlo no avisa otra vez: ' || pg_temp.novedades();
  r := pg_temp.confirma('10', 'a1');
  assert pg_temp.queda('a1') = '30 days' and jsonb_path_query_array(r, '$.cambios[*].hecho') = '["rechazado", "reclamado", "confirmado"]', r::text;

  -- Rechazado ya sabiendo de quién es, se queda así.
  perform pg_temp.limpio();
  perform pg_temp.llega('11', 'a1', cambios => '{"telefono": null}');
  perform pg_temp.rechaza('11');
  perform pg_temp.avisa('a1', '11');
  perform pg_temp.rechaza('11');
  assert pg_temp.avisa('a1', '11') ->> 'estado' = 'rechazado' and pg_temp.como('11') like 'rechazado a1%' and pg_temp.causa('a1') = 'sin_pagar', pg_temp.como('11');

  -- También si ya lo habían dicho dos cuando se rechazó.
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '12');
  perform pg_temp.avisa('a2', '12');
  assert pg_temp.llega('12', 'a1', cambios => '{"telefono": null}') = 'por_revisar varios_conductores';
  update public.avisos_pago set en = now() - interval '1 hour' where numero = pg_temp.num('12');
  perform pg_temp.rechaza('12');
  assert pg_temp.avisa('a1', '12') ->> 'estado' = 'rechazado' and pg_temp.como('12') like 'rechazado%', pg_temp.como('12');

  -- El que ya se confirmó a otro no cambia.
  perform pg_temp.limpio();
  assert pg_temp.llega('13', 'a2') = 'confirmado';
  assert pg_temp.avisa('a1', '13') ->> 'estado' = 'rechazado' and pg_temp.como('13') = 'confirmado a2';
end $$;

-- 4. Con el teléfono de un conductor que no avisó, y otro esperando ese importe: lo mira una persona, que ve a los dos.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.dice('a2', '40');
  assert pg_temp.llega('40', 'a1') = 'por_revisar varios_conductores', pg_temp.como('40');
  assert pg_temp.como('40') = 'por_revisar a1 varios_conductores' and pg_temp.queda('a1') = '-10 days';
  r := public.control_pagos('por_revisar', 0, pg_temp.id('a1')) #> '{filas,0}';
  assert r #>> '{puede_ser,filas,0,id}' = pg_temp.id('a2')::text, r::text;
  perform public.control_unir_pago(pg_temp.pago('40'), pg_temp.marca('40'), pg_temp.id('a2'));
  perform pg_temp.confirma('40', 'a2');
  assert pg_temp.queda('a2') = '30 days' and pg_temp.queda('a1') = '-10 days';
end $$;
do $$
begin
  perform pg_temp.limpio(solo => false);
  assert pg_temp.llega('42', 'a1') = 'por_confirmar';
  perform pg_temp.dice('a2', '42');
  assert pg_temp.como('42') = 'por_revisar a1 varios_conductores', pg_temp.como('42');
end $$;
do $$
begin
  -- Si su dueño también está pagando, o nadie más espera ese importe, sale como siempre.
  perform pg_temp.limpio();
  perform pg_temp.dice('a2', '41');
  perform pg_temp.soy('a1');
  perform public.mi_pago(false, pg_temp.pago('a141'));
  assert pg_temp.llega('41', 'a1') = 'confirmado', pg_temp.como('41');
  perform pg_temp.limpio(solo => false);
  assert pg_temp.llega('43', 'a1') = 'por_confirmar';
  perform pg_temp.dice('a1', '43');
  assert pg_temp.como('43') = 'por_confirmar a1';
  perform pg_temp.limpio();
  perform pg_temp.avisa('a2', '44', cuanto => 300);
  assert pg_temp.llega('45', 'a1') = 'confirmado';
end $$;

do $$
declare hoy date := (now() at time zone 'America/Havana')::date;
begin
  -- Los dos mensajes llegan juntos: en cualquier orden, cada pago es del suyo.
  perform pg_temp.limpio();
  perform pg_temp.dice('a2', '46');
  perform public.control_recibir_sms(jsonb_agg(jsonb_build_object('id', pg_temp.pago('46' || q), 'numero', pg_temp.num('46' || q), 'importe', 500, 'fecha', hoy,
    'cuenta', '3333', 'telefono', '5975000' || q) order by q)) from unnest(array['1', '2']) q;
  assert pg_temp.como('461') = 'confirmado a1' and pg_temp.como('462') = 'confirmado a2', pg_temp.como('461') || ', ' || pg_temp.como('462');
  -- Y si solo llega uno, sigue la duda.
  perform pg_temp.limpio();
  perform pg_temp.dice('a2', '47');
  perform public.control_recibir_sms(jsonb_agg(jsonb_build_object('id', pg_temp.pago('47' || q), 'numero', pg_temp.num(q), 'importe', 500, 'fecha', hoy,
    'cuenta', '3333', 'telefono', '597' || q) order by q)) from unnest(array['50001', '59999']) q;
  assert pg_temp.como('4750001') = 'por_revisar a1 varios_conductores', pg_temp.como('4750001');
  -- Lo que pagó el otro llega después: ya no hay duda.
  assert pg_temp.llega('49', 'a2') = 'confirmado' and pg_temp.como('4750001') = 'confirmado a1', pg_temp.como('4750001');
  -- O su dueño dice después que pagó.
  perform pg_temp.limpio();
  perform pg_temp.dice('a2', '39');
  assert pg_temp.llega('39', 'a1') = 'por_revisar varios_conductores';
  assert pg_temp.dice('a1', '39') ->> 'estado' = 'confirmado' and pg_temp.como('39') = 'confirmado a1', pg_temp.como('39');
  -- Abrió el pago, pagó y quien cobra lo lee 8 días después.
  perform pg_temp.limpio();
  perform pg_temp.dice('a2', '48');
  perform pg_temp.soy('a1');
  perform public.mi_pago(false, pg_temp.pago('a148'));
  perform pg_temp.soy('ad');
  update privado.esperas_pago set empezado_en = now() - interval '8 days', visto_en = now() - interval '8 days' where usuario_id = pg_temp.id('a1');
  update privado.esperas_pago set avisado_en = now() - interval '6 days' where usuario_id = pg_temp.id('a2');
  assert pg_temp.llega('48', 'a1', cambios => jsonb_build_object('fecha', hoy - 7)) = 'confirmado', pg_temp.como('48');
end $$;

-- 7. Tras dos avisos que no eran verdad, el siguiente espera en pausa hasta que llega el dinero o un administrador dice que siga.
do $$
declare r jsonb;
begin
  perform pg_temp.limpio();
  perform pg_temp.falso('a1', '70');
  assert not pg_temp.dice('a1', '71') ? 'pausa' and pg_temp.causa('a1') = 'trabaja', 'uno no basta';
  delete from privado.esperas_pago where id = pg_temp.pago('a171');
  perform pg_temp.falso('a1', '71');
  -- Con días, los conserva.
  perform pg_temp.plazo('a1', '2 days');
  r := pg_temp.dice('a1', '72');
  assert r ->> 'pausa' = 'al_vencer' and r ->> 'pausa_por' = 'avisos' and pg_temp.causa('a1') = 'trabaja', r::text;
  perform pg_temp.plazo('a1', '-10 days');
  assert pg_temp.causa('a1') = 'pago_en_revision', pg_temp.causa('a1');
  r := pg_temp.licencia('a1');
  assert r ->> 'motivo' like 'Estamos buscando tu pago%' and r -> 'espera' @> '{"pausa": "ya", "pausa_por": "avisos"}', r::text;
  r := pg_temp.ve('a1') #> '{avisos,0}';
  assert r ->> 'pausa' = 'ya' and r ->> 'pausa_por' = 'avisos', r::text;
  r := pg_temp.lista('a1');
  assert r ->> 'pausa' = 'ya' and (r ->> 'urgente')::boolean and (r #>> '{conductor,avisos_falsos}')::int = 2 and not r ?| array['otra_tarjeta', 'pausa_por'], r::text;
  assert (public.resumen_pagos() ->> 'espera_avisos_falsos')::int = 1 and (public.resumen_pagos() ->> 'espera_vencida')::int >= 1, public.resumen_pagos()::text;
  assert pg_temp.novedades() like '%Hueco a1%' and pg_temp.novedades() not like '%|%', pg_temp.novedades();
  -- Un pago que no llega a lo que debe no lo levanta; lo que debe, sí.
  perform pg_temp.llega('72', 'a1', 1);
  assert pg_temp.causa('a1') = 'pago_en_revision';
  perform pg_temp.llega('73', 'a1');
  assert pg_temp.causa('a1') = 'trabaja', pg_temp.como('73');
end $$;
do $$
declare r jsonb;
begin
  -- Si además pagó a otra tarjeta, cuenta una vez, en lo de la tarjeta.
  perform pg_temp.limpio();
  perform pg_temp.falso('a1', '53'), pg_temp.falso('a1', '54');
  perform pg_temp.avisa('a1', '52', '9999');
  r := public.resumen_pagos();
  assert (r ->> 'espera_otra_tarjeta')::int = 1 and (r ->> 'espera_vencida')::int = 1 and not r ? 'espera_avisos_falsos', r::text;
  -- «Seguir», y después corregir el número: sigue.
  perform pg_temp.limpio();
  perform pg_temp.falso('a1', '74'), pg_temp.falso('a1', '75');
  perform pg_temp.dice('a1', '76');
  r := pg_temp.decide('a1', 'seguir');
  assert pg_temp.causa('a1') = 'trabaja' and not r ? 'pausa' and r #>> '{cambios,0,hecho}' = 'sigue', r::text;
  assert pg_temp.decide('a1', 'seguir') = r, 'repetido';
  perform pg_temp.soy('a1');
  perform public.avisar_pago(pg_temp.num('76'), pg_temp.pago('a176'), 'si', 'escrito');
  assert pg_temp.causa('a1') = 'trabaja';
  perform pg_temp.soy('ad');
  -- El ajuste: con 0, nunca; y los de hace más de 12 meses ya no cuentan.
  perform pg_temp.limpio();
  perform pg_temp.falso('a1', '77'), pg_temp.falso('a1', '78');
  perform pg_temp.dice('a1', '79');
  assert pg_temp.causa('a1') = 'pago_en_revision';
  perform public.control_cambiar_funcion('pago', (select cambiada_en from public.funciones where clave = 'pago'), '{"avisos_falsos": 0}');
  assert pg_temp.causa('a1') = 'trabaja';
  perform pg_temp.falla($q$select public.control_cambiar_funcion('pago', (select cambiada_en from public.funciones where clave = 'pago'), '{"avisos_falsos": 11}')$q$, '22023', 'avisos_falsos');
  update public.funciones set valores = valores || '{"avisos_falsos": 2}' where clave = 'pago';
  assert pg_temp.causa('a1') = 'pago_en_revision';
  update privado.esperas_cambios set en = now() - interval '13 months' where espera in (select n from privado.esperas_pago where usuario_id = pg_temp.id('a1'));
  assert pg_temp.causa('a1') = 'trabaja';
end $$;
do $$
begin
  -- Varios de la misma deuda cuentan una vez.
  perform pg_temp.limpio();
  perform pg_temp.dice('a1', '60');
  perform pg_temp.decide('a1', 'rechazar', 'No llegó');
  perform pg_temp.avisa('a1', '61');
  perform pg_temp.decide('a1', 'rechazar', 'No llegó');
  perform pg_temp.efectivo('e60', 'a1');
  perform pg_temp.plazo('a1', '-10 days');
  assert not pg_temp.dice('a1', '62') ? 'pausa' and pg_temp.causa('a1') = 'trabaja';
  -- No cuenta si después apareció el dinero…
  perform pg_temp.limpio();
  perform pg_temp.falso('a1', '63');
  perform pg_temp.dice('a1', '64');
  perform pg_temp.decide('a1', 'rechazar', 'No llegó');
  perform pg_temp.llega('64', 'a1');
  perform pg_temp.confirma('64', 'a1');
  perform pg_temp.plazo('a1', '-10 days');
  assert not pg_temp.dice('a1', '65') ? 'pausa' and pg_temp.causa('a1') = 'trabaja';
  -- … si ya la había pagado en efectivo y el aviso sobraba…
  perform pg_temp.limpio();
  perform pg_temp.falso('a1', '69');
  perform pg_temp.avisa('a1', '59');
  perform pg_temp.efectivo('e59', 'a1');
  update public.pagos set resuelto_en = now() - interval '1 minute' where id = pg_temp.pago('e59');
  perform pg_temp.decide('a1', 'rechazar', 'Ya pagó en mano');
  perform pg_temp.plazo('a1', '-10 days');
  assert not pg_temp.dice('a1', '58') ? 'pausa' and pg_temp.causa('a1') = 'trabaja';
  -- … si lo dio en mano y se apuntó después de rechazarlo…
  perform pg_temp.limpio();
  perform pg_temp.falso('a1', '57');
  perform pg_temp.dice('a1', '56');
  perform pg_temp.decide('a1', 'rechazar', 'No llegó');
  perform pg_temp.efectivo('e56', 'a1');
  perform pg_temp.plazo('a1', '-10 days');
  assert not pg_temp.dice('a1', '55') ? 'pausa' and pg_temp.causa('a1') = 'trabaja';
  -- … o si se reabrió.
  perform pg_temp.limpio();
  perform pg_temp.falso('a1', '66');
  perform pg_temp.dice('a1', '67');
  perform pg_temp.decide('a1', 'rechazar', 'No llegó');
  perform public.control_decidir_aviso(x.n, x.cambiada_en, 'reabrir') from privado.esperas_pago x where x.id = pg_temp.pago('a167');
  perform pg_temp.efectivo('e67', 'a1');
  perform pg_temp.plazo('a1', '-10 days');
  assert not pg_temp.dice('a1', '68') ? 'pausa' and pg_temp.causa('a1') = 'trabaja';
end $$;

-- 8. El precio que vio vale para el pago que hizo con él, no para el siguiente.
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.avisa('a1', '80');
  assert pg_temp.llega('80', 'a1') = 'confirmado';
  update public.tarifas set importe = 800 where id = '75000000-0000-0000-0000-000000000001';
  perform pg_temp.plazo('a1', '2 days');
  assert pg_temp.ve('a1') #>> '{plan,importe}' = '800';
  assert pg_temp.llega('81', 'a1') like 'por_revisar %importe%', pg_temp.como('81');
  assert pg_temp.cuota('81') @> '{"importe": 800, "falta": 300, "al_confirmar": "parte"}', pg_temp.cuota('81')::text;
end $$;
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.ve('a1');
  update public.tarifas set importe = 800 where id = '75000000-0000-0000-0000-000000000001';
  delete from public.pagos_esperados where usuario_id = pg_temp.id('a1');
  assert pg_temp.llega('82', 'a1') = 'confirmado' and pg_temp.queda('a1') = '30 days', 'lo que se le enseñó y aún no había pagado: ' || pg_temp.como('82');
end $$;

-- 10. El mismo número con otro importe o fecha es otro pago, y lo mira una persona. El mismo mensaje cuenta una vez.
do $$
declare r jsonb; otra jsonb := jsonb_build_object('id', pg_temp.pago('101'), 'fecha', pg_temp.ayer());
begin
  perform pg_temp.limpio();
  assert pg_temp.llega('100', 'a2') = 'confirmado';
  assert pg_temp.llega('100', 'a1', cambios => otra) = 'por_revisar numero_repetido', pg_temp.como('101');
  assert pg_temp.como('101') = 'por_revisar a1 numero_repetido' and pg_temp.queda('a1') = '-10 days';
  assert pg_temp.llega('100', 'a1', cambios => otra) = 'por_revisar numero_repetido' and pg_temp.llega('100', 'a2') = 'confirmado';
  assert pg_temp.llega('100', 'a1', cambios => otra || jsonb_build_object('id', pg_temp.pago('102'))) = 'por_revisar numero_repetido', 'desde otro teléfono';
  assert (select count(*) from public.pagos where usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'))) = 2;
  assert pg_temp.llega('100', 'a1', 700, jsonb_build_object('id', pg_temp.pago('103'))) like 'por_revisar %numero_repetido';
  r := public.control_pagos('por_revisar', 0, pg_temp.id('a1'));
  assert jsonb_array_length(r -> 'filas') = 2 and r #>> '{filas,0,numero}' = pg_temp.num('100') and r #>> '{filas,1,numero}' = pg_temp.num('100'), r::text;
  perform pg_temp.confirma('101', 'a1');
  assert pg_temp.queda('a1') = '30 days' and pg_temp.queda('a2') = '30 days';
end $$;
do $$
begin
  -- Apuntado a mano con su número: su mensaje es el mismo pago, también repetido; con otra fecha, no.
  perform pg_temp.limpio();
  perform public.control_registrar_pago(pg_temp.pago('104'), pg_temp.id('a1'), 'manual', 500, 'Captura', null, pg_temp.num('104'));
  assert pg_temp.llega('104', 'a1', cambios => jsonb_build_object('id', pg_temp.pago('105'))) = 'confirmado';
  assert pg_temp.llega('104', 'a1', cambios => jsonb_build_object('id', pg_temp.pago('105'))) = 'confirmado';
  assert (select count(*) from public.pagos where usuario_id = pg_temp.id('a1')) = 1;
  assert pg_temp.llega('104', 'a1', cambios => jsonb_build_object('id', pg_temp.pago('106'), 'fecha', pg_temp.ayer())) = 'por_revisar doble+numero_repetido';
  -- Y se junta con otro apuntado a mano sin perder que ya llegó.
  perform pg_temp.efectivo('107', 'a1', 'manual');
  perform public.control_juntar_pago(pg_temp.pago('106'), pg_temp.marca('106'), pg_temp.pago('107'), pg_temp.marca('107'));
  assert pg_temp.llega('104', 'a1', cambios => jsonb_build_object('id', pg_temp.pago('106'), 'fecha', pg_temp.ayer())) like 'confirmado%';
  assert (select count(*) from public.pagos where usuario_id = pg_temp.id('a1')) = 2;
end $$;

-- 12. Un tope de peticiones por persona y minuto, muy por encima de quien reintenta. Cada uno tiene el suyo.
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.soy('a1');
  perform public.mi_pago(false, pg_temp.pago('a1120'));
  update privado.peticiones_cobro set minuto = date_trunc('minute', clock_timestamp()), cuantas = 118 where usuario_id = pg_temp.id('a1');
  perform public.mi_pago(false, pg_temp.pago('a1120'));
  perform public.avisar_pago(p_id => pg_temp.pago('a1120'), p_respuesta => 'si');
  perform pg_temp.falla($q$select public.mi_pago(false, pg_temp.pago('a1120'))$q$, 'PT429', 'muchas_peticiones');
  perform pg_temp.falla($q$select public.avisar_pago(p_id => pg_temp.pago('a1120'), p_respuesta => 'si')$q$, 'PT429', 'muchas_peticiones');
  perform pg_temp.dice('a2', '120');
  update privado.peticiones_cobro set cuantas = 1000 where usuario_id = pg_temp.id('a1');
  update privado.peticiones_cobro set minuto = minuto - interval '1 minute' where usuario_id = pg_temp.id('a1');
  perform pg_temp.dice('a1', '120');
end $$;

-- Las tareas programadas del cobro: si con una persona no se puede, siguen con las demás.
create function pg_temp.no_puede() returns trigger language plpgsql as $$
begin
  if coalesce(to_jsonb(new), to_jsonb(old)) ->> 'usuario_id' = pg_temp.id('a1')::text then
    raise exception 'Prueba: con esta persona no se puede';
  end if;
  return coalesce(new, old);
end $$;
do $$
begin
  perform pg_temp.limpio();
  create trigger prueba before insert on public.pagos_esperados for each row execute function pg_temp.no_puede();
  perform public.preparar_pagos();
  assert (select array_agg(right(usuario_id::text, 2)) from public.pagos_esperados where usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'))) = '{a2}';
  -- Lo ve control, una vez al día mientras siga igual.
  assert pg_temp.novedades() like 'No se pudo preparar el pago de Hueco a1.%' and pg_temp.novedades() not like '%|%', pg_temp.novedades();
  perform public.preparar_pagos();
  assert pg_temp.novedades() not like '%|%' and (select count(*) from privado.fallos_tareas where de = pg_temp.id('a1') and error like 'Prueba:%') = 1, pg_temp.novedades();
  update privado.fallos_tareas set en = now() - interval '2 days';
  perform public.preparar_pagos();
  assert pg_temp.novedades() like '%|%';
end $$;
drop trigger prueba on public.pagos_esperados;
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.dice('a1', '130'), pg_temp.dice('a2', '130');
  update privado.esperas_pago set desde = now() - interval '3 days', antes = now() - interval '1 day' where usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'));
  create trigger prueba before update on privado.esperas_pago for each row execute function pg_temp.no_puede();
  perform privado.avisar_esperas();
  assert (select array_agg(right(usuario_id::text, 2)) from privado.esperas_pago where vencida_en is not null and usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'))) = '{a2}';
  assert pg_temp.novedades() like '%Hueco a2%' and pg_temp.novedades() like '%No se pudo revisar el aviso de pago de Hueco a1.%', pg_temp.novedades();
end $$;
drop trigger prueba on privado.esperas_pago;
do $$
begin
  perform pg_temp.limpio();
  update public.ajustes set minimo_nuevo = 5, minimo_mes = 5;
  create trigger prueba before update on public.licencias for each row execute function pg_temp.no_puede();
  perform public.prorrogar_sin_minimo();
  assert pg_temp.queda('a1') = '-10 days' and pg_temp.queda('a2') > '0', pg_temp.queda('a2')::text;
  assert pg_temp.novedades() like '%No se pudo alargar el plazo de Hueco a1.%', pg_temp.novedades();
end $$;
drop trigger prueba on public.licencias;
do $$
begin
  perform pg_temp.limpio();
  insert into privado.premios (usuario_id, numero, dias, invitados) values (pg_temp.id('a1'), 1, 30, 10), (pg_temp.id('a2'), 1, 30, 10);
  create trigger prueba before insert on privado.plazos for each row execute function pg_temp.no_puede();
  perform privado.repartir_premios();
  assert (select array_agg(right(usuario_id::text, 2)) from privado.premios where sumado_en is not null and usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'))) = '{a2}';
  assert pg_temp.novedades() like '%No se pudo sumar el premio de Hueco a1.%', pg_temp.novedades();
end $$;
drop trigger prueba on privado.plazos;
do $$
begin
  perform pg_temp.limpio();
  perform pg_temp.plazo('a2', '100 days');
  insert into public.avisos_pago (usuario_id, numero, en) values (pg_temp.id('a1'), pg_temp.num('131'), now() - interval '3 years');
  insert into privado.esperas_pago (usuario_id, id) values (pg_temp.id('a2'), pg_temp.pago('131'));
  update privado.esperas_pago set estado = 'rechazado', avisado_en = now() - interval '9 years', desde = now(), antes = now() where id = pg_temp.pago('131');
  create trigger prueba before delete on public.avisos_pago for each row execute function pg_temp.no_puede();
  perform public.olvidar_pagos();
  assert not exists (select 1 from privado.esperas_pago where id = pg_temp.pago('131')), 'lo demás se limpia';
  assert pg_temp.novedades() like '%No se pudo limpiar lo viejo: lim_avisos_dias.%', pg_temp.novedades();
end $$;
drop trigger prueba on public.avisos_pago;

-- 17. Al borrar la cuenta se van los avisos de control que la nombran, digan lo que digan, y solo los suyos.
do $$
begin
  perform pg_temp.limpio();
  update public.perfiles set nombre = 'Hueco a1 bis' where id = pg_temp.id('a2');
  perform pg_temp.avisa('a1', '170', '9999');
  perform pg_temp.dice('a2', '171');
  update privado.esperas_pago set desde = now() - interval '3 days', antes = now() - interval '1 day' where usuario_id = pg_temp.id('a2');
  perform privado.avisar_esperas();
  assert pg_temp.novedades() like '%Hueco a1 pagó%' and pg_temp.novedades() like '%Hueco a1 bis%', pg_temp.novedades();
  perform pg_temp.soy('a1');
  perform public.borrar_mi_cuenta();
  perform pg_temp.soy('ad');
  assert pg_temp.novedades() not like '%Hueco a1 pagó%' and pg_temp.novedades() like '%Hueco a1 bis%', pg_temp.novedades();
end $$;

rollback;
\echo '✔ 75_huecos_del_pago'
