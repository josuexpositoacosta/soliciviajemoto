-- Pruebas de la tarifa orientativa en la ficha pública (T1): la que el conductor enseñe, si se le permite, y solo al abrirla.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql

create function pg_temp.id(quien text) returns uuid language sql as $$
  select ('00000000-0000-0000-0000-0000000260' || quien)::uuid;
$$;
create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(quien), 'role', 'authenticated')::text, true);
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

insert into auth.users (id, email) select pg_temp.id(s), 'prueba-0260-' || s || '@prueba.test' from unnest(array['c1', 'a1']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible) values
  (pg_temp.id('c1'), 'Clara', 'cliente', 'Tarifalandia', null, false),
  (pg_temp.id('a1'), 'Ana Ruiz', 'conductor', 'Tarifalandia', '+53 5 926 0001', true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color) values (pg_temp.id('a1'), 'moto', 'Suzuki', 'P926001', 'Roja');
insert into public.licencias (usuario_id, hasta) select id, now() + interval '30 days' from public.perfiles where ciudad = 'Tarifalandia';
update public.ajustes set tarifa_en_ficha = true, version_minima = null, cobro_desde = null;

-- Lo que ve c1 al abrir la ficha de a1. Como si la primera llamada, que solo la apunta, fuera de antes.
create function pg_temp.ve() returns jsonb language plpgsql security definer as $$
declare
  antes text := current_setting('request.jwt.claims');
  la text := (select f.id from public.fichas_publicas f where f.conductor_id = pg_temp.id('a1'));
  dice jsonb;
begin
  perform pg_temp.soy('c1');
  insert into public.fichas_abiertas (usuario_id, ficha, momento) values (pg_temp.id('c1'), la, now() - interval '1 second') on conflict do nothing;
  dice := public.numeros_de_ficha(la) - 'contada';
  perform set_config('request.jwt.claims', antes, true);
  return dice;
end $$;
create function pg_temp.permiso(general boolean, suyo boolean) returns void language sql security definer as $$
  update public.ajustes set tarifa_en_ficha = general;
  update public.licencias set tarifa_en_ficha = suyo where usuario_id = pg_temp.id('a1');
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;
set local role authenticated;

do $$
declare
  la text;
  con constant jsonb := '{"chapa": "P926001", "tarifa": {"importe": 250, "moneda": "CUP", "por": "km"}}';
begin
  -- 1. Sin tarifa, responde como antes. Con ella, sale; nunca en la lista ni al buscar.
  perform pg_temp.soy('a1');
  la := public.activar_ficha(true, false, true);
  assert pg_temp.ve() = '{"chapa": "P926001"}', pg_temp.ve()::text;
  perform public.poner_tarifa(250, 'cup', 'km');
  assert pg_temp.ve() = con, pg_temp.ve()::text;
  assert (select to_jsonb(f)::text !~ 'tarifa' from public.fichas(array[la]) f), 'en la lista no';
  assert (select (tarifa, tarifa_moneda, tarifa_por, ficha_tarifa) = (250, 'CUP', 'km', true) from public.perfiles where id = pg_temp.id('a1'));

  -- 2. Ocultarla no la borra ni toca lo demás; la app anterior llama con dos y no la cambia. Se conserva al apagar la ficha.
  perform public.ensenar_en_ficha(p_tarifa => false);
  assert pg_temp.ve() = '{"chapa": "P926001"}';
  perform public.ensenar_en_ficha(p_telefono => false, p_chapa => true);
  assert pg_temp.ve() = '{"chapa": "P926001"}', 'sigue oculta';
  perform public.ensenar_en_ficha(p_tarifa => true);
  perform public.activar_ficha(false);
  perform public.activar_ficha(true, false, true);
  assert pg_temp.ve() = con;

  -- 3. Lo que no vale.
  perform pg_temp.falla($q$select public.poner_tarifa(0, 'CUP', 'km')$q$, '23514');
  perform pg_temp.falla($q$select public.poner_tarifa('NaN', 'CUP', 'km')$q$, '23514');
  perform pg_temp.falla($q$select public.poner_tarifa(10000001, 'CUP', 'km')$q$, '23514');
  perform pg_temp.falla($q$select public.poner_tarifa(null, 'CUP', 'km')$q$, '23514');
  perform pg_temp.falla($q$select public.poner_tarifa(10, 'pesos', 'km')$q$, '23514');
  perform pg_temp.falla($q$select public.poner_tarifa(10, 'CUP', 'hora')$q$, '23514');
  perform pg_temp.falla($q$select public.poner_tarifa(10, 'CUP', null)$q$, '23514');
  perform pg_temp.falla($q$update public.perfiles set tarifa = 1 where id = auth.uid()$q$, '42501');
  assert pg_temp.ve() = con, 'nada de eso la cambió';

  -- 4. El permiso: apagado no sale ni se pone, pero se puede quitar; al encenderlo vuelve la que había.
  perform pg_temp.permiso(false, null);
  assert not pg_temp.ve() ? 'tarifa';
  perform pg_temp.falla($q$select public.poner_tarifa(300, 'CUP', 'viaje')$q$, '23514');
  perform pg_temp.permiso(false, true);
  assert pg_temp.ve() = con, 'permitido a él';
  perform pg_temp.permiso(true, false);
  assert not pg_temp.ve() ? 'tarifa', 'prohibido a él';
  perform pg_temp.permiso(true, null);
  assert pg_temp.ve() = con;
  perform pg_temp.permiso(false, null);
  perform public.poner_tarifa(null, null, null);
  perform pg_temp.permiso(true, null);
  assert not pg_temp.ve() ? 'tarifa', 'quitada';

  perform pg_temp.soy('c1');
  perform pg_temp.falla($q$select public.poner_tarifa(10, 'CUP', 'km')$q$, '23514');
end $$;

-- Sin sesión, nada.
reset role;
set local role anon;
select pg_temp.falla($q$select public.poner_tarifa(10, 'CUP', 'km')$q$, '42501');
reset role;
rollback;
\echo '✔ 26_tarifa_en_ficha'
