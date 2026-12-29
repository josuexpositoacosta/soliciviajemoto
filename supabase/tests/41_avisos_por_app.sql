-- Pruebas de las novedades de cada app (S-F20): con la misma cuenta en las dos, ninguna recibe ni borra las de la otra. Las llamadas son las de
-- las apps ya instaladas. simultaneas.sh la pasa también en Actions y comprueba allí el reparto de las que ya esperaban.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$ select ('00000000-0000-0000-0000-0000000410' || quien)::uuid $$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', (jsonb_build_object('sub', pg_temp.id(quien), 'role', 'authenticated', 'email', 'prueba-0410-' || quien || '@prueba.test')
    || case when quien in ('d1', 'd2', 'ad') then '{"app_metadata": {"rol": "admin"}}' else '{}' end::jsonb)::text, true);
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
-- La de viajes instalada, con novedades; la de antes, que no las pide; y la de control instalada, que solo manda p_vista.
create function pg_temp.viajes(quien text, vista bigint) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.abrir_app(p_instalacion_id => 'avisos-' || quien, p_modelo => 'Redmi', p_version_app => '0.3.0', p_funciones => '0',
    p_novedad => vista) -> 'novedades';
end $$;
create function pg_temp.viajes_de_antes(quien text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.abrir_app(p_instalacion_id => 'avisos-' || quien, p_modelo => 'Redmi', p_version_app => '0.2.0');
end $$;
create function pg_temp.control(quien text, vista bigint) returns jsonb language plpgsql as $$
begin
  perform pg_temp.soy(quien);
  return public.mis_novedades(p_vista => vista);
end $$;
create function pg_temp.textos(r jsonb) returns text language sql as $$
  select coalesce(string_agg(n ->> 'texto', ',' order by o), 'nada') from jsonb_array_elements(r) with ordinality t(n, o);
$$;
create function pg_temp.ultima(r jsonb) returns bigint language sql as $$ select (r #>> '{-1,id}')::bigint $$;
-- Mezcladas: así el último id de cada app pasa por encima de alguna de la otra.
create function pg_temp.de_nuevo(quien text) returns void language sql security definer as $$
  delete from privado.novedades where usuario_id = pg_temp.id(quien);
  insert into privado.novedades (usuario_id, app, tipo, texto) values
    (pg_temp.id(quien), 'control', 'pago_en_espera', 'c1'), (pg_temp.id(quien), 'viajes', 'referidos', 'v1'),
    (pg_temp.id(quien), 'control', 'pago_en_espera', 'c2'), (pg_temp.id(quien), 'viajes', 'referidos', 'v2'),
    (pg_temp.id(quien), 'control', 'pago_en_espera', 'c3'), (pg_temp.id(quien), 'control', 'pago_en_espera', 'c4');
$$;
create function pg_temp.quedan(quien text) returns text language sql security definer as $$
  select coalesce(string_agg(texto, ',' order by id), 'nada') from privado.novedades where usuario_id = pg_temp.id(quien) $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- d1, administrador y cliente · d2, administrador y conductor · c1, solo cliente · ad, el administrador que cambia cosas
insert into auth.users (id, email, raw_app_meta_data)
select pg_temp.id(s), 'prueba-0410-' || s || '@prueba.test', case when s = 'c1' then '{}' else '{"rol": "admin"}' end::jsonb
from unnest(array['d1', 'd2', 'c1', 'ad']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible)
select pg_temp.id(s), 'Avisos ' || s, case when s = 'd2' then 'conductor' else 'cliente' end::public.rol_usuario, 'Avisolandia',
       '+53 5 941 000' || n, s = 'd2'
from unnest(array['d1', 'd2', 'c1']) with ordinality t(s, n);
delete from privado.novedades;

-- 1. Permisos: los de antes, y una sola función para que la API sepa a cuál llama la app instalada.
set local role authenticated;
do $$
begin
  assert (select count(*) from pg_catalog.pg_proc where proname = 'mis_novedades' and pronamespace = 'public'::regnamespace) = 1, 'dos firmas';
  assert has_function_privilege('authenticated', 'public.mis_novedades(bigint, text)', 'execute')
     and not has_function_privilege('anon', 'public.mis_novedades(bigint, text)', 'execute')
     and has_function_privilege('authenticated', 'public.abrir_app(text, text, text, text, bigint)', 'execute')
     and not has_function_privilege('anon', 'public.abrir_app(text, text, text, text, bigint)', 'execute');
  perform pg_temp.soy('d1');
  perform pg_temp.falla('select * from privado.novedades', '42501');
  perform pg_temp.falla($q$insert into privado.novedades (usuario_id, app, tipo, texto) values (auth.uid(), 'viajes', 'referidos', 'x')$q$, '42501');
end $$;

-- 2. Primero la de viajes, y después la de control; y al revés. Cada una da las suyas por recibidas antes de que la otra pregunte.
do $$
declare
  quien text;
  r jsonb;
begin
  foreach quien in array array['d1', 'd2'] loop
    perform pg_temp.de_nuevo(quien);
    r := pg_temp.viajes(quien, 0);
    assert pg_temp.textos(r) = 'v1,v2', quien || ': ' || r::text;
    assert pg_temp.viajes(quien, pg_temp.ultima(r)) is null and pg_temp.quedan(quien) = 'c1,c2,c3,c4', pg_temp.quedan(quien);
    r := pg_temp.control(quien, 0);
    assert pg_temp.textos(r) = 'c1,c2,c3', quien || ': ' || r::text;
    r := pg_temp.control(quien, pg_temp.ultima(r));
    assert pg_temp.textos(r) = 'c4' and pg_temp.control(quien, pg_temp.ultima(r)) is null and pg_temp.quedan(quien) = 'nada', r::text;

    perform pg_temp.de_nuevo(quien);
    r := pg_temp.control(quien, 0);
    assert pg_temp.textos(r) = 'c1,c2,c3', quien || ': ' || r::text;
    r := pg_temp.control(quien, pg_temp.ultima(r));
    assert pg_temp.textos(r) = 'c4' and pg_temp.control(quien, pg_temp.ultima(r)) is null and pg_temp.quedan(quien) = 'v1,v2', pg_temp.quedan(quien);
    r := pg_temp.viajes(quien, 0);
    assert pg_temp.textos(r) = 'v1,v2' and pg_temp.viajes(quien, pg_temp.ultima(r)) is null and pg_temp.quedan(quien) = 'nada', r::text;
  end loop;
end $$;

-- 3. Las dos ya las recibieron y ninguna lo ha dicho: confirmar una no toca las de la otra, ni con un id que pasa por encima de todas.
do $$
declare
  v jsonb;
  c jsonb;
begin
  perform pg_temp.de_nuevo('d1');
  v := pg_temp.viajes('d1', 0);
  c := pg_temp.control('d1', 0);
  assert pg_temp.textos(pg_temp.viajes('d1', 0)) = 'v1,v2' and pg_temp.textos(pg_temp.control('d1', 0)) = 'c1,c2,c3', 'se cortó la respuesta: vuelven';
  assert pg_temp.viajes('d1', pg_temp.ultima(c) + 1000) is null and pg_temp.quedan('d1') = 'c1,c2,c3,c4', pg_temp.quedan('d1');
  assert pg_temp.viajes('d1', pg_temp.ultima(c) + 1000) is null and pg_temp.quedan('d1') = 'c1,c2,c3,c4', 'repetir la orden';
  assert pg_temp.textos(pg_temp.control('d1', pg_temp.ultima(c))) = 'c4';
  assert pg_temp.textos(pg_temp.control('d1', pg_temp.ultima(c))) = 'c4' and pg_temp.quedan('d1') = 'c4', 'repetir la orden';
end $$;

-- 4. La de viajes de antes no las pide: ni salen ni se gastan. Y decir la app a mano da lo mismo; una que no existe, nada.
do $$
declare
  antes constant text := (pg_temp.viajes_de_antes('d1') - 'novedades')::text;
begin
  perform pg_temp.de_nuevo('d1');
  assert pg_temp.viajes_de_antes('d1')::text = antes and pg_temp.quedan('d1') = 'c1,v1,c2,v2,c3,c4', pg_temp.viajes_de_antes('d1')::text;
  perform pg_temp.soy('d1');
  assert public.mis_novedades(1000000000, 'otra') is null and public.mis_novedades(1000000000, null) is null and public.mis_novedades(null) is null;
  assert pg_temp.textos(public.mis_novedades(0, 'control')) = 'c1,c2,c3' and pg_temp.textos(public.mis_novedades(0, 'viajes')) = 'v1,v2';
  assert pg_temp.quedan('d1') = 'c1,v1,c2,v2,c3,c4', pg_temp.quedan('d1');
  -- Las de otra cuenta, ni verlas ni borrarlas.
  assert pg_temp.viajes('c1', 1000000000) is null and pg_temp.control('c1', 1000000000) is null and pg_temp.quedan('d1') = 'c1,v1,c2,v2,c3,c4';
end $$;

-- 5. Sin novedades de viajes, abrir la app contesta byte por byte lo de antes, aunque esperen de control. En Actions se compara además con la
-- función de antes de este cambio, que simultaneas.sh guarda; en la nube ya no está.
do $$
declare
  quien text;
  dice text;
  antes text;
begin
  foreach quien in array array['d1', 'd2', 'c1'] loop
    perform pg_temp.soy(quien);
    perform public.mis_novedades(0, 'viajes'), public.mis_novedades(1000000000, 'viajes');
    -- La hora de Cuba llegó después: la mira 57_hora_de_cuba.sql.
    dice := (public.abrir_app('avisos-' || quien, 'Redmi', '0.3.0', '0', 0) - 'hora_cuba')::text;
    assert not dice::jsonb ? 'novedades' and dice::jsonb -> 'perfil' ->> 'nombre' = 'Avisos ' || quien, dice;
    if to_regprocedure('public.abrir_app_sin_repartir(text, text, text, text, bigint)') is not null then
      perform public.mis_novedades(0), public.mis_novedades(1000000000), public.mis_novedades(1000000000);
      execute 'select public.abrir_app_sin_repartir($1, $2, $3, $4, $5)::text' into antes using 'avisos-' || quien, 'Redmi', '0.3.0', '0', 0::bigint;
      assert dice = antes, format('%s: antes %s y ahora %s', quien, antes, dice);
    end if;
  end loop;
end $$;
reset role;

-- 6. Nadie avisa sin decir a qué app, tampoco con un tipo nuevo.
do $$
begin
  perform pg_temp.falla($q$insert into privado.novedades (usuario_id, tipo, texto) values (pg_temp.id('d1'), 'nuevo', 'x')$q$, '23502');
  perform pg_temp.falla($q$insert into privado.novedades (usuario_id, app, tipo, texto) values (pg_temp.id('d1'), 'otra', 'nuevo', 'x')$q$, '23514');
  assert not exists (select 1 from pg_catalog.pg_proc p where p.pronamespace in ('public'::regnamespace, 'privado'::regnamespace)
    and regexp_count(p.prosrc, 'into privado\.novedades') <> regexp_count(p.prosrc, 'into privado\.novedades \(usuario_id, app, ')), 'una función no la dice';
end $$;

-- 7. Los avisos de verdad a los administradores: abrir la de viajes con esa cuenta no se los lleva.
delete from privado.novedades;
do $$
begin
  perform pg_temp.soy('ad');
  perform privado.apuntar_cobro('[{"clave": "titular", "antes": "Uno", "despues": "Otro"}]');
  perform privado.apuntar_contacto(null, 'Telegram @ayuda_inventada');
end $$;
set local role authenticated;
do $$
declare r jsonb;
begin
  assert pg_temp.viajes('d1', 0) is null and pg_temp.viajes('d1', 1000000000) is null;
  r := pg_temp.control('d1', 0);
  assert r #>> '{0,tipo}' = 'tarjeta_cobro' and r #>> '{1,tipo}' = 'contacto_ayuda' and jsonb_array_length(r) = 2, r::text;
end $$;
reset role;

rollback;
\echo '✔ 41 novedades de cada app'
