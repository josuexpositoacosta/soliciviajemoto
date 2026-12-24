-- Pruebas de registrar_inicio(), dispositivos y eventos_uso.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000004c1', 'uso@prueba.test'),
  ('00000000-0000-0000-0000-0000000004c2', 'otro-uso@prueba.test');
insert into public.perfiles (id, nombre) values
  ('00000000-0000-0000-0000-0000000004c1', 'Uso'),
  ('00000000-0000-0000-0000-0000000004c2', 'Otro');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000004c1", "role": "authenticated"}', true) \g /dev/null

-- 1. Dos arranques en el mismo teléfono: un dispositivo, dos eventos, y se actualiza la versión.
do $$
declare
  d1 uuid;
  d2 uuid;
  n integer;
begin
  d1 := public.registrar_inicio('instalacion-aaaa-1111', 'Redmi Note 8', '0.1.0');
  d2 := public.registrar_inicio('instalacion-aaaa-1111', 'Redmi Note 8', '0.2.0');
  assert d1 = d2, 'el mismo teléfono debería ser el mismo dispositivo';
  select count(*) into n from public.dispositivos;
  assert n = 1, format('debería ver 1 dispositivo, ve %s', n);
  assert (select version_app from public.dispositivos where id = d1) = '0.2.0', 'la versión no se actualizó';
end $$;

-- 2. Otro teléfono: otro dispositivo.
do $$
declare n integer;
begin
  perform public.registrar_inicio('instalacion-bbbb-2222', 'Samsung', '0.2.0');
  select count(*) into n from public.dispositivos;
  assert n = 2, format('debería ver 2 dispositivos, ve %s', n);
end $$;

-- 3. El usuario no ve eventos (solo el admin) ni puede escribirlos a mano.
do $$
declare n integer;
begin
  select count(*) into n from public.eventos_uso;
  assert n = 0, format('un usuario no debería ver eventos, ve %s', n);
  begin
    insert into public.eventos_uso (usuario_id, tipo) values ('00000000-0000-0000-0000-0000000004c1', 'inicio');
    assert false, 'no debería poder escribir eventos a mano';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.dispositivos set modelo = 'pirata';
    assert false, 'no debería poder editar dispositivos a mano';
  exception when insufficient_privilege then null;
  end;
end $$;

-- 4. Otro usuario no ve los teléfonos del primero.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000004c2", "role": "authenticated"}', true) \g /dev/null
do $$
begin
  assert not exists (select 1 from public.dispositivos), 'no debería ver dispositivos ajenos';
end $$;

-- 5. El admin ve los 3 eventos «inicio» y los 2 teléfonos del primero.
select set_config('request.jwt.claims',
  '{"sub": "00000000-0000-0000-0000-0000000004c2", "role": "authenticated", "app_metadata": {"rol": "admin"}}', true) \g /dev/null
do $$
declare n integer;
begin
  select count(*) into n from public.eventos_uso
  where usuario_id = '00000000-0000-0000-0000-0000000004c1' and tipo = 'inicio';
  assert n = 3, format('admin: esperaba 3 eventos inicio, ve %s', n);
  select count(*) into n from public.dispositivos where usuario_id = '00000000-0000-0000-0000-0000000004c1';
  assert n = 2, format('admin: esperaba 2 dispositivos, ve %s', n);
end $$;

-- 6. Sin sesión no se registra nada.
reset role;
set local role anon;
do $$
begin
  begin
    perform public.registrar_inicio('instalacion-cccc-3333');
    assert false, 'anon no debería registrar inicios';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
rollback;
