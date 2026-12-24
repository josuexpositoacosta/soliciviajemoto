-- Pruebas de teléfono y chapa en la ficha pública (D12): se ven y sirven para buscar, salvo que el conductor los oculte.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

-- c1 y c2 clientes · a1 moto con todo · a2 bicitaxi sin chapa · a3 sin ficha
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-000000000c' || s)::uuid, 'numeros-' || s || '@prueba.test'
from unnest(array['c1', 'c2', 'a1', 'a2', 'a3']) s;
insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible) values
  ('00000000-0000-0000-0000-000000000cc1', 'Clara', 'cliente', 'Numerolandia', null, null, null, false),
  ('00000000-0000-0000-0000-000000000cc2', 'Carlos', 'cliente', 'Numerolandia', null, null, null, false),
  ('00000000-0000-0000-0000-000000000ca1', 'Ana Ruiz', 'conductor', 'Numerolandia',
   'SRID=4326;POINT(-79.95037 22.40012)', now(), '+53 5 912 0011', true),
  ('00000000-0000-0000-0000-000000000ca2', 'Abel Mora', 'conductor', 'Numerolandia',
   'SRID=4326;POINT(-79.95037 22.40012)', now(), '+53 5 912 0012', true),
  ('00000000-0000-0000-0000-000000000ca3', 'Aldo Sosa', 'conductor', 'Numerolandia',
   'SRID=4326;POINT(-79.95037 22.40012)', now(), '+53 5 912 0013', true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color, plazas) values
  ('00000000-0000-0000-0000-000000000ca1', 'moto', 'Suzuki', 'P912-001', 'Roja', 1),
  ('00000000-0000-0000-0000-000000000ca2', 'bicitaxi', 'Techo azul', null, 'Azul', 2),
  ('00000000-0000-0000-0000-000000000ca3', 'moto', 'MZ', 'P912003', 'Gris', 1);
insert into public.licencias (usuario_id, hasta)
select id, now() + interval '30 days' from public.perfiles where ciudad = 'Numerolandia';
update public.perfiles set disponible = true where ciudad = 'Numerolandia' and rol = 'conductor';

create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object(
    'sub', '00000000-0000-0000-0000-000000000c' || quien, 'role', 'authenticated')::text, true);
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
create function pg_temp.ficha(quien text) returns text language sql security definer as $$
  select id from public.fichas_publicas where conductor_id = ('00000000-0000-0000-0000-000000000c' || quien)::uuid;
$$;
create function pg_temp.busca(texto text) returns text language sql as $$
  select coalesce(string_agg(x ->> 'nombre', ', ' order by n), 'nadie')
  from jsonb_array_elements(public.buscar_conductor(texto)) with ordinality as e (x, n);
$$;
-- Toda la prueba es una sola transacción: así parece que lo apuntado fue en otra anterior.
create function pg_temp.pasa(cuanto interval) returns void language sql security definer as $$
  update public.fichas_abiertas set momento = momento - cuanto where usuario_id::text like '00000000-0000-0000-0000-000000000c%';
$$;
-- Las dos llamadas de la app.
create function pg_temp.numeros(id text) returns jsonb language plpgsql as $$
begin
  if (public.numeros_de_ficha(id) ->> 'contada')::boolean is false then
    perform pg_temp.pasa('1 second');
  end if;
  return public.numeros_de_ficha(id) - 'contada';
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;

-- 1. Encendidos de fábrica. La app anterior promete que no se ven: activa con los dos ocultos.
do $$
declare una text;
begin
  perform pg_temp.soy('a1');
  assert (select ficha_telefono and ficha_chapa from public.perfiles), 'encendidos de fábrica';
  una := public.activar_ficha(true);
  assert (select not ficha_telefono and not ficha_chapa from public.perfiles), 'con la app anterior, ocultos';
  assert public.activar_ficha(true, true, true) = una, 'es la misma ficha';
  assert (select ficha_telefono and ficha_chapa from public.perfiles), 'y con la nueva se cambia';
  assert public.activar_ficha(true) = una and (select ficha_telefono and ficha_chapa from public.perfiles), 'repetir no cambia nada';
  perform pg_temp.soy('a2');
  perform public.activar_ficha(true, true, true);
  -- Solo por la función, y solo lo suyo.
  perform pg_temp.falla('update public.perfiles set ficha_telefono = true', '42501');
end $$;

-- 2. Se piden de una en una: la primera llamada cuenta y no enseña nada; la segunda los da.
do $$
declare la text := pg_temp.ficha('a1');
begin
  perform pg_temp.soy('c1');
  assert public.numeros_de_ficha(la) = '{"contada": false}', 'la primera no enseña nada';
  assert public.numeros_de_ficha(la) = '{"contada": false}', 'ni otra en la misma transacción';
  perform pg_temp.pasa('1 second');
  assert public.numeros_de_ficha(la) = '{"contada": true, "telefono": "+53 5 912 0011", "chapa": "P912-001"}',
    format('%s', public.numeros_de_ficha(la));
  -- Lo que apuntó uno no le sirve a otro.
  perform pg_temp.soy('c2');
  assert public.numeros_de_ficha(la) = '{"contada": false}', 'cada uno cuenta las suyas';
  perform pg_temp.soy('c1');
  assert pg_temp.numeros(pg_temp.ficha('a2')) = '{"telefono": "+53 5 912 0012"}', 'sin chapa, no sale';
  -- Nunca van en los demás sitios.
  assert to_jsonb(array(select f from public.fichas(array[la]) f))::text !~ '912', 'en fichas()';
  assert public.buscar_conductor('Ana Ruiz')::text !~ '912', 'al buscar por nombre';
  assert public.buscar_conductor('P912001')::text !~ '912', 'ni por la chapa';
  assert to_jsonb(array(select t from public.transportes_en_mapa(
    'SRID=4326;POINT(-79.96037 22.40012)'::extensions.geography, 'Numerolandia', null, 10000) t))::text !~ '912 ?00', 'en el mapa';
end $$;

-- 3. Lo oculto ni sale ni encuentra; cada uno por separado. Por el nombre, igual.
do $$
declare la text := pg_temp.ficha('a1'); nada jsonb;
begin
  perform pg_temp.soy('c1');
  assert pg_temp.busca('59120011') = 'Ana Ruiz' and pg_temp.busca('P912001') = 'Ana Ruiz', 'con los dos a la vista';
  nada := public.buscar_conductor('59129999');

  perform pg_temp.soy('a1');
  perform public.ensenar_en_ficha(p_telefono => false);
  perform pg_temp.soy('c1');
  assert pg_temp.numeros(la) = '{"chapa": "P912-001"}', format('sin teléfono: %s', pg_temp.numeros(la));
  assert public.buscar_conductor('59120011') = nada, 'el oculto, como si no existiera';
  assert pg_temp.busca('P912001') = 'Ana Ruiz' and pg_temp.busca('Ana') = 'Ana Ruiz', 'por lo demás, sí';

  perform pg_temp.soy('a1');
  perform public.ensenar_en_ficha(p_telefono => true, p_chapa => false);
  perform pg_temp.soy('c1');
  assert pg_temp.numeros(la) = '{"telefono": "+53 5 912 0011"}', format('sin chapa: %s', pg_temp.numeros(la));
  assert public.buscar_conductor('P912001') = nada and pg_temp.busca('59120011') = 'Ana Ruiz', 'solo por el teléfono';

  perform pg_temp.soy('a1');
  perform public.ensenar_en_ficha(false, false);
  perform pg_temp.soy('c1');
  assert pg_temp.numeros(la) = '{}', 'nada';
  assert public.buscar_conductor('59120011') = nada and public.buscar_conductor('P912001') = nada, 'ni por uno ni por otro';
  assert pg_temp.busca('Ana') = 'Ana Ruiz', 'por el nombre, sí';
end $$;

-- 4. Se conservan al apagarla y encenderla; la ficha apagada, inventada o de quien no la tiene no enseña nada.
do $$
declare vieja text := pg_temp.ficha('a1'); nueva text;
begin
  perform pg_temp.soy('a1');
  perform public.ensenar_en_ficha(true, false);
  perform public.activar_ficha(false);
  assert (select ficha_telefono and not ficha_chapa from public.perfiles), 'apagarla no los toca';
  perform pg_temp.soy('c1');
  assert pg_temp.numeros(vieja) = '{}', 'apagada';
  assert pg_temp.numeros('abcdefghijkl') = '{}', 'inventada';
  assert pg_temp.busca('59120013') = 'nadie' and pg_temp.busca('59120011') = 'nadie', 'sin ficha, por el teléfono tampoco';
  perform pg_temp.soy('a1');
  -- También con la ficha apagada.
  perform public.ensenar_en_ficha(p_chapa => true);
  nueva := public.activar_ficha(true, true, true);
  perform pg_temp.soy('c1');
  assert pg_temp.numeros(nueva) ->> 'chapa' = 'P912-001', 'la nueva';
  perform pg_temp.falla($q$select public.numeros_de_ficha('corta')$q$, '23514');
  perform pg_temp.falla($q$select public.numeros_de_ficha(null)$q$, '23514');
end $$;

-- 5. Sin licencia, ni se piden ni salen. «Mis conductores» y el viaje siguen con telefono_visible.
reset role;
update public.licencias set estado = 'desactivada' where usuario_id = '00000000-0000-0000-0000-000000000ca1';
set local role authenticated;
do $$
begin
  perform pg_temp.soy('c1');
  assert pg_temp.numeros(pg_temp.ficha('a1')) = '{}', 'la suya, caducada';
end $$;
reset role;
update public.licencias set estado = 'activa' where usuario_id = '00000000-0000-0000-0000-000000000ca1';
update public.licencias set estado = 'desactivada' where usuario_id = '00000000-0000-0000-0000-000000000cc2';
insert into public.conductores_guardados (cliente_id, conductor_id)
values ('00000000-0000-0000-0000-000000000cc1', '00000000-0000-0000-0000-000000000ca1');
set local role authenticated;
do $$
begin
  perform pg_temp.soy('c2');
  perform pg_temp.falla(format('select public.numeros_de_ficha(%L)', pg_temp.ficha('a1')), '23514');
  perform pg_temp.soy('c1');
  perform public.pedir_viaje('c0000000-0000-0000-0000-0000000000c1', 22.40012, -79.96037, 'Numerolandia');
  perform pg_temp.soy('a1');
  perform public.ensenar_en_ficha(false, false);
  perform public.enviar_oferta('c0000000-0000-0000-0000-0000000000f1', 'c0000000-0000-0000-0000-0000000000c1', 100, 'CUP');
  perform pg_temp.soy('c1');
  perform public.aceptar_oferta('c0000000-0000-0000-0000-0000000000f1');
  assert (select telefono from public.mis_conductores()) = '+53 5 912 0011', '«Mis conductores» no cambia';
  assert (select telefono = '+53 5 912 0011' and chapa = 'P912-001' from public.viaje_actual()), 'el viaje, tampoco';
end $$;

-- 6. El tope: 30 fichas distintas en una hora, existan o no; repetir una no gasta. A la hora vuelve a haber.
reset role;
delete from public.fichas_abiertas where usuario_id = '00000000-0000-0000-0000-000000000cc1';
set local role authenticated;
do $$
declare ultima text;
begin
  perform pg_temp.soy('c1');
  for i in 1..30 loop
    ultima := 'inventada' || lpad(i::text, 3, '0');
    perform public.numeros_de_ficha(ultima);
    perform public.numeros_de_ficha(ultima);
  end loop;
  perform pg_temp.falla(format('select public.numeros_de_ficha(%L)', pg_temp.ficha('a1')), 'PT409');
  perform pg_temp.pasa('1 second');
  assert (public.numeros_de_ficha(ultima) ->> 'contada')::boolean, 'las ya abiertas, sí';
  perform pg_temp.falla(format('select public.numeros_de_ficha(%L)', pg_temp.ficha('a1')), 'PT409');
  perform pg_temp.falla('select * from public.fichas_abiertas', '42501');
  perform pg_temp.falla('delete from public.fichas_abiertas', '42501');
  perform pg_temp.pasa('1 hour');
  assert public.numeros_de_ficha(ultima) = '{"contada": false}', 'pasada la hora vuelve a contar';
  perform public.numeros_de_ficha(pg_temp.ficha('a1'));
end $$;
reset role;
do $$
begin
  assert (select count(*) from public.fichas_abiertas where usuario_id = '00000000-0000-0000-0000-000000000cc1') = 2, 'las viejas se borran';
  assert (select count(*) from cron.job where jobname = 'olvidar-fichas-abiertas') = 1, 'y también solas, cada hora';
end $$;

-- 7. Sin sesión, nada.
set local role anon;
do $$
declare f text;
begin
  foreach f in array array['activar_ficha(true, true, true)', 'ensenar_en_ficha(true, true)', $f$numeros_de_ficha('abcdefghijkl')$f$] loop
    perform pg_temp.falla('select public.' || f, '42501');
  end loop;
end $$;

reset role;
rollback;
\echo '✔ 12_ficha_numeros'
