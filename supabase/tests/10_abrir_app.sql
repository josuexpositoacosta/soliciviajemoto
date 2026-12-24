-- Pruebas de abrir_app() (D2): lo mismo que las cuatro llamadas a las que sustituye, y nada de otros.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

-- c1 y c2 clientes, a1 conductor con ficha, n0 sin perfil.
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-000000000b' || s)::uuid, 'abrir-' || s || '@prueba.test'
from unnest(array['c1', 'c2', 'a1', 'f0']) s;
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, registro_completo) values
  ('00000000-0000-0000-0000-000000000bc1', 'Clara', 'cliente', 'Abrilandia', null, false, true),
  ('00000000-0000-0000-0000-000000000bc2', 'Carlos', 'cliente', 'Abrilandia', null, false, true),
  ('00000000-0000-0000-0000-000000000ba1', 'Yunior', 'conductor', 'Abrilandia', '+53 5 912 0001', true, true);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color, plazas) values
  ('00000000-0000-0000-0000-000000000ba1', 'moto', 'Suzuki', 'P912001', 'Roja', 1);

create function pg_temp.soy(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object(
    'sub', '00000000-0000-0000-0000-000000000b' || quien, 'role', 'authenticated')::text, true);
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
create function pg_temp.arranques(quien text) returns bigint language sql security definer as $$
  select count(*) from public.eventos_uso
  where usuario_id = ('00000000-0000-0000-0000-000000000b' || quien)::uuid and tipo = 'inicio';
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- 1. Sin sesión no se puede.
set local role anon;
select pg_temp.falla($$select public.abrir_app('abrir-telefono-1')$$, '42501');
set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated"}', true);
select pg_temp.falla($$select public.abrir_app('abrir-telefono-1')$$, '42501');

-- 2. Cliente la primera vez: registra el arranque, da la prueba y devuelve su perfil. Lo vacío no sale.
select pg_temp.soy('c1');
do $$
declare
  r jsonb := public.abrir_app('abrir-telefono-1', 'Redmi', '1.0');
  suyo public.perfiles;
begin
  select * into suyo from public.perfiles where id = auth.uid();
  assert r -> 'perfil' = jsonb_build_object('id', suyo.id, 'nombre', 'Clara', 'rol', 'cliente', 'telefono_visible', false,
    'registro_completo', true, 'ciudad', 'Abrilandia', 'disponible', false), r::text;
  assert r -> 'licencia' = '{"estado":"activa","tipo":"prueba","dias_restantes":30,"este_telefono":true}', r::text;
  assert not r ? 'solicitud', 'sin pedido no sale: ' || r;
  assert pg_temp.arranques('c1') = 1, 'un arranque por llamada';
  assert (select count(*) from public.dispositivos where instalacion_id = 'abrir-telefono-1' and modelo = 'Redmi') = 1;
end $$;

-- 3. Bloqueada por un administrador: lo dice, con la causa y el motivo.
select pg_temp.soy('c2');
select public.abrir_app('abrir-telefono-1') \g /dev/null
reset role;
update public.licencias set estado = 'desactivada', motivo_desactivacion = 'Motivo de prueba'
where usuario_id = '00000000-0000-0000-0000-000000000bc2';
set local role authenticated;
select pg_temp.soy('c2');
do $$
declare r jsonb := public.abrir_app('abrir-telefono-1');
begin
  assert r #>> '{licencia,estado}' = 'desactivada' and r #>> '{licencia,causa}' = 'bloqueado', r::text;
  assert r #>> '{licencia,motivo}' = 'Motivo de prueba', r::text;
end $$;

-- 4. El pedido en curso: solo el propio; el abierto antes que el asignado; el olvidado y los cerrados, no.
reset role;
insert into public.solicitudes (id, cliente_id, origen, ciudad, destino_texto, estado, recogida_en, conductor_id) values
  ('b0000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000bc1', 'SRID=4326;POINT(-79.95 22.4)',
   'Abrilandia', 'Olvidado', 'asignada', now() - interval '13 hours', '00000000-0000-0000-0000-000000000ba1'),
  ('b0000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000bc1', 'SRID=4326;POINT(-79.95 22.4)',
   'Abrilandia', 'Terminado', 'completada', now(), '00000000-0000-0000-0000-000000000ba1');
set local role authenticated;
select pg_temp.soy('c1');
do $$ begin assert not public.abrir_app('abrir-telefono-1') ? 'solicitud', 'ni olvidados ni cerrados'; end $$;
reset role;
insert into public.solicitudes (id, cliente_id, origen, ciudad, destino_texto, estado, recogida_en, conductor_id) values
  ('b0000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000bc1', 'SRID=4326;POINT(-79.95 22.4)',
   'Abrilandia', 'Acordado', 'asignada', now(), '00000000-0000-0000-0000-000000000ba1');
set local role authenticated;
select pg_temp.soy('c1');
do $$ begin assert public.abrir_app('abrir-telefono-1') #>> '{solicitud,destino_texto}' = 'Acordado'; end $$;
reset role;
insert into public.solicitudes (id, cliente_id, origen, ciudad, destino_texto) values
  ('b0000000-0000-0000-0000-000000000004', '00000000-0000-0000-0000-000000000bc1', 'SRID=4326;POINT(-79.95 22.4)',
   'Abrilandia', 'Abierto');
set local role authenticated;
select pg_temp.soy('c1');
do $$
declare r jsonb := public.abrir_app('abrir-telefono-1') -> 'solicitud';
begin
  assert r ->> 'destino_texto' = 'Abierto' and r ->> 'estado' = 'abierta' and r ? 'caduca_en', r::text;
  assert not r ? 'cliente_id' and not r ? 'origen', 'solo las columnas que lee la app';
end $$;
select pg_temp.soy('c2');
do $$ begin assert not public.abrir_app('abrir-telefono-1') ? 'solicitud', 'el de otro, no'; end $$;

-- 5. Conductor: su ficha y si se deja guardar; ningún pedido, tampoco los que lleva.
select pg_temp.soy('a1');
do $$
declare r jsonb := public.abrir_app('abrir-telefono-2');
begin
  assert (r #>> '{perfil,guardable}')::boolean and not r -> 'perfil' ? 'fichas_publicas', 'apagada de fábrica: ' || r;
  assert not r ? 'solicitud', r::text;
  perform public.activar_ficha(true);
  r := public.abrir_app('abrir-telefono-2');
  assert r #>> '{perfil,fichas_publicas,id}' = (select f.id from public.fichas_publicas f), r::text;
end $$;

-- 6. Sin perfil todavía: lo dice y no registra nada.
select pg_temp.soy('f0');
do $$
begin
  assert public.abrir_app('abrir-telefono-3') = '{"perfil": null}';
  assert pg_temp.arranques('f0') = 0;
end $$;

reset role;
rollback;
\echo '✔ 10_abrir_app'
