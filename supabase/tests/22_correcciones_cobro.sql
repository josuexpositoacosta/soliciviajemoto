-- Pruebas de las correcciones de la revisión (G9).
\set ON_ERROR_STOP on
begin;
\ir _turno.sql
-- Con qué pagar: sin tarifa, tarjeta y teléfono no se puede cobrar.
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (gen_random_uuid(), 'Normal', 500, 30, true) on conflict do nothing;
update privado.datos_cobro set tarjeta = '0000111122223333', telefono = '50000000';

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000220' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated',
    'email', 'prueba-0220-' || quien || '@prueba.test')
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
insert into auth.users (id, email)
select pg_temp.id(s), 'prueba-0220-' || s || '@prueba.test' from unnest(array['c1', 'c2', 'a1', 'a2', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible) values
  (pg_temp.id('c1'), 'Clara', 'cliente', 'Corregilandia', null, false),
  (pg_temp.id('c2'), 'Carlos', 'cliente', 'Corregilandia', null, false),
  (pg_temp.id('a1'), 'Ana', 'conductor', 'Corregilandia', '+53 5 922 0001', true),
  (pg_temp.id('a2'), 'Abel', 'conductor', 'Corregilandia', '+53 5 922 0002', true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values
  (pg_temp.id('a1'), 'moto', 'Suzuki', 'P922001', 'Roja'), (pg_temp.id('a2'), 'moto', 'MZ', 'P922002', 'Gris');

-- 1. La versión obligatoria mira el teléfono de la licencia, no el último que abrió la cuenta.
do $$
declare r jsonb;
begin
  perform pg_temp.soy('a1');
  perform public.abrir_app('corregir-telefono-1', 'Redmi', '0.9.0');
  perform pg_temp.soy('ad');
  perform public.control_cambiar_ajustes('{"version_ultima": "0.9.0", "version_minima": "0.9.0", "version_plazo": null,
    "version_enlaces": ["https://ejemplo.test/a"]}');
  perform pg_temp.soy('a1');
  -- Otro teléfono suyo, viejo y sin la licencia, entra después: no para al bueno.
  r := public.abrir_app('corregir-telefono-2', 'Viejo', '0.1.0');
  assert not (r #>> '{licencia,este_telefono}')::boolean and r #>> '{version,minima}' = '0.9.0', r::text;
  update public.dispositivos set ultimo_acceso = now() + interval '1 minute' where instalacion_id = 'corregir-telefono-2';
  assert public.licencia_activa(auth.uid()), 'el teléfono de la licencia está al día';
  update public.dispositivos set version_app = '0.8.0' where instalacion_id = 'corregir-telefono-1';
  assert not public.licencia_activa(auth.uid()), 'el de la licencia es viejo';
  update public.dispositivos set version_app = null where instalacion_id = 'corregir-telefono-1';
  assert public.licencia_activa(auth.uid()), 'sin versión conocida no se frena';
  update public.licencias set dispositivo_id = null where usuario_id = auth.uid();
  assert public.licencia_activa(auth.uid()), 'sin teléfono tampoco';
  perform pg_temp.soy('ad');
  perform public.control_cambiar_ajustes('{"version_minima": null, "version_plazo": null}');
end $$;

-- 2. De las llamadas de un cliente cuenta una en el mes; los viajes, todos. Y el conductor ve justo eso.
delete from public.licencias where usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'));
insert into public.licencias (usuario_id, desde, conductor_desde, hasta)
select pg_temp.id(s), now() - interval '100 days', now() - interval '100 days', now() - interval '70 days' from unnest(array['a1', 'a2']) s;
insert into public.contactos (id, cliente_id, conductor_id, medio, en, dia)
select gen_random_uuid(), pg_temp.id('c1'), pg_temp.id('a1'), 'llamada', now() - make_interval(days => d),
       ((now() - make_interval(days => d)) at time zone 'America/Havana')::date from generate_series(2, 25) d;
do $$
declare u jsonb;
begin
  perform pg_temp.soy('a1');
  u := public.mi_uso();
  assert u ->> 'cuenta' = '1' and jsonb_array_length(u -> 'dias') = 1, 'veinticuatro días llamando son una: ' || u;
  -- Dos viajes el mismo día con el mismo cliente son dos. La llamada de ese día es para el viaje, pero quedan las de otros días.
  insert into public.solicitudes (id, cliente_id, origen, ciudad, estado, recogida_en, cerrada_en, conductor_id)
  select gen_random_uuid(), pg_temp.id('c1'), 'SRID=4326;POINT(-79.95 22.4)', 'Corregilandia', 'completada',
         now() - interval '25 days', now() - interval '25 days', pg_temp.id('a1') from generate_series(1, 2);
  u := public.mi_uso();
  assert u ->> 'cuenta' = '3' and (select sum((d ->> 'viajes')::int) = 2 and sum((d ->> 'llamadas')::int) = 1
    from jsonb_array_elements(u -> 'dias') d), u::text;
  delete from public.contactos where conductor_id = auth.uid() and en > now() - interval '24 days 12 hours';
  assert public.mi_uso() ->> 'cuenta' = '2', 'la del día del viaje no suma: ' || public.mi_uso();
end $$;

-- 3 y 4. Margen de un día al menos. Las fechas sin zona son de Cuba y lo raro se rechaza.
do $$
declare r jsonb; mala text;
begin
  perform pg_temp.soy('ad');
  perform pg_temp.falla($q$select public.control_cambiar_ajustes('{"dias_margen": 0}')$q$, '23514');
  r := public.control_cambiar_ajustes('{"cobro_desde": "2099-06-23T08:30", "version_plazo": "2099-01-10"}');
  assert (r ->> 'cobro_desde')::timestamptz = '2099-06-23 08:30 America/Havana'
    and (r ->> 'version_plazo')::timestamptz = '2099-01-10 00:00 America/Havana', r::text;
  r := public.control_cambiar_ajustes('{"cobro_desde": "2099-06-23T08:30:00.000Z"}');
  assert (r ->> 'cobro_desde')::timestamptz = '2099-06-23 08:30 UTC', r::text;
  r := public.control_cambiar_ajustes('{"cobro_desde": "2099-06-23 08:30:00-05:00"}');
  assert (r ->> 'cobro_desde')::timestamptz = '2099-06-23 13:30 UTC', r::text;
  foreach mala in array array['', 'mañana', 'infinity', '2099-02-30', '23/06/2099', '2099-06-23T25:00', '2099-06-23T08', '5'] loop
    perform pg_temp.falla(format('select public.control_cambiar_ajustes(%L)', jsonb_build_object('cobro_desde', mala)), '22023');
  end loop;
  perform public.control_cambiar_ajustes('{"cobro_desde": null, "version_plazo": null}');
end $$;

-- 5. El mes que ya le toca pagar no se regala al borrarse sus contactos, ni a quien estaba desactivado.
create function pg_temp.vence(quien text) returns interval language sql as $$
  select z.vence - now() from public.licencias l cross join public.ajustes a cross join lateral public.plazo_licencia(l, a) z
  where l.usuario_id = pg_temp.id(quien);
$$;
update public.ajustes set cobro_desde = now() - interval '31 days', minimo_mes = 1 where unica;
insert into public.contactos (id, cliente_id, conductor_id, medio, en, dia)
select gen_random_uuid(), pg_temp.id('c2'), pg_temp.id(s), 'llamada', now() - interval '10 days', current_date - 10 from unnest(array['a1', 'a2']) s;
update public.licencias set estado = 'desactivada' where usuario_id = pg_temp.id('a2');
delete from public.solicitudes where conductor_id = pg_temp.id('a1');
do $$
begin
  perform public.prorrogar_sin_minimo();
  assert (select count(*) from public.licencias where mes_decidido = now() - interval '1 day' and usuario_id in (pg_temp.id('a1'), pg_temp.id('a2'))) = 2;
  delete from public.contactos where conductor_id in (pg_temp.id('a1'), pg_temp.id('a2'));
  update public.licencias set estado = 'activa' where usuario_id = pg_temp.id('a2');
  perform public.prorrogar_sin_minimo();
  assert pg_temp.vence('a1') = '-1 day' and pg_temp.vence('a2') = '-1 day', 'sigue debiendo ese mes';
  perform pg_temp.soy('a1');
  assert (select pagar_antes = now() + interval '4 days' from public.verificar_licencia('x')), 'y se le sigue avisando';
  -- Bajar el margen le guarda su último día y no reabre el mes.
  perform pg_temp.soy('ad');
  perform public.control_cambiar_ajustes('{"dias_margen": 1}');
  assert pg_temp.vence('a1') = '3 days' and public.llega_al_minimo(pg_temp.id('a1'), now() + interval '3 days'), pg_temp.vence('a1')::text;
end $$;

-- 6. La limpieza está programada y se puede hacer.
do $$
begin
  execute (select command from cron.job where jobname = 'limpiar-registro-tareas');
end $$;

-- 7. A un cliente bloqueado se le habla de su cuenta, no de licencias, con el mismo código.
insert into public.licencias (usuario_id, hasta, estado) values (pg_temp.id('c1'), now() + interval '30 days', 'desactivada')
on conflict (usuario_id) do update set estado = 'desactivada';
set local role authenticated;
do $$
declare orden text; codigo text; texto text;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', '00000000-0000-0000-0000-0000000220c1', 'role', 'authenticated')::text, true);
  foreach orden in array array['public.buscar_conductor(''P922001'')', 'public.numeros_de_ficha(''abcdefghijkl'')',
    'public.pedir_viaje(gen_random_uuid(), 22.4, -79.95, ''Corregilandia'')'] loop
    codigo := null;
    begin
      execute 'select ' || orden;
    exception when others then
      codigo := sqlstate; texto := sqlerrm;
    end;
    assert codigo = '23514' and texto like 'Tu cuenta está en pausa: no puedes %', concat_ws(' ', orden, codigo, texto);
  end loop;
end $$;
reset role;

rollback;
\echo '✔ 22_correcciones_cobro'
