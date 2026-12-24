-- Pruebas de licencias: prueba automática, una por teléfono, verificar_licencia y reglas del servidor.
\set ON_ERROR_STOP on
begin;
\ir _turno.sql
-- Con qué pagar: sin tarifa, tarjeta y teléfono no se puede cobrar.
insert into public.tarifas (id, nombre, importe, cada_dias, general) values (gen_random_uuid(), 'Normal', 500, 30, true) on conflict do nothing;
update privado.datos_cobro set tarjeta = '0000111122223333', telefono = '50000000';

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000005a1', 'lic-conductor@prueba.test'),
  ('00000000-0000-0000-0000-0000000005c1', 'lic-cliente@prueba.test'),
  ('00000000-0000-0000-0000-0000000005c2', 'lic-otra-cuenta@prueba.test'),
  ('00000000-0000-0000-0000-0000000005ad', 'lic-admin@prueba.test');
insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible) values
  ('00000000-0000-0000-0000-0000000005a1', 'Moto', 'conductor', 'Licencialandia',
   'SRID=4326;POINT(-79.9600 22.4000)', now(), '+53 5 111 1111', true),
  ('00000000-0000-0000-0000-0000000005c1', 'Cliente', 'cliente', 'Licencialandia', null, null, null, false),
  ('00000000-0000-0000-0000-0000000005c2', 'Otra', 'cliente', 'Licencialandia', null, null, null, false),
  ('00000000-0000-0000-0000-0000000005ad', 'Admin', 'cliente', null, null, null, null, false);
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
values ('00000000-0000-0000-0000-0000000005a1', 'moto', 'Suzuki', 'L000001', 'Roja');

set local role authenticated;

-- 1. Sin licencia, el conductor no puede ponerse disponible.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000005a1", "role": "authenticated"}', true) \g /dev/null
do $$
begin
  begin
    update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000005a1';
    assert false, 'sin licencia no debería poder estar disponible';
  exception when check_violation then null;
  end;
end $$;

-- 2. El primer arranque da una prueba de 30 días ligada a este teléfono; ya puede estar disponible.
do $$
declare v record;
begin
  perform public.registrar_inicio('tel-moto-0001', 'Redmi', '0.1.0');
  select * into v from public.verificar_licencia('tel-moto-0001');
  assert v.estado = 'activa' and v.tipo = 'prueba', format('licencia inesperada: %s', row_to_json(v));
  assert v.dias_restantes = 30, format('deberían quedar 30 días, quedan %s', v.dias_restantes);
  assert v.este_telefono, 'debería ser este teléfono';
  assert not (select este_telefono from public.verificar_licencia('otro-telefono-9999')),
    'otro teléfono no debería ser el de la licencia';
  update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000005a1';
end $$;

-- 3. Arrancar otra vez no crea otra licencia ni cambia la fecha.
do $$
declare n integer;
begin
  perform public.registrar_inicio('tel-moto-0001', 'Redmi', '0.1.1');
  select count(*) into n from public.licencias;
  assert n = 1, format('debería ver 1 licencia, ve %s', n);
end $$;

-- 4. El usuario no puede alargarse ni activarse la licencia.
do $$
declare n integer;
begin
  update public.licencias set hasta = now() + interval '10 years';
  get diagnostics n = row_count;
  assert n = 0, 'el usuario no debería poder cambiar su licencia';
end $$;

-- 5. El cliente aparece al cliente en el mapa (conductor con licencia, disponible).
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000005c1", "role": "authenticated"}', true) \g /dev/null
do $$
begin
  perform public.registrar_inicio('tel-cliente-0001');
  assert (select count(*) from public.transportes_en_mapa('SRID=4326;POINT(-79.9610 22.4000)'::extensions.geography,
          'Licencialandia')) = 1, 'el conductor con licencia debería aparecer';
end $$;

-- 6. Otra cuenta de cliente en el MISMO teléfono: a los clientes solo los bloquea un administrador.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000005c2", "role": "authenticated"}', true) \g /dev/null
do $$
declare v record;
begin
  perform public.registrar_inicio('tel-cliente-0001');
  select * into v from public.verificar_licencia('tel-cliente-0001');
  assert v.estado = 'activa' and v.este_telefono, format('la segunda cuenta debería poder usarse: %s', row_to_json(v));
end $$;

-- 7. El admin desactiva la licencia del conductor: deja de aparecer a los clientes.
select set_config('request.jwt.claims',
  '{"sub": "00000000-0000-0000-0000-0000000005ad", "role": "authenticated", "app_metadata": {"rol": "admin"}}', true) \g /dev/null
do $$
declare n integer;
begin
  update public.licencias set estado = 'desactivada', motivo_desactivacion = 'No la usa'
  where usuario_id = '00000000-0000-0000-0000-0000000005a1';
  get diagnostics n = row_count;
  assert n = 1, 'el admin debería poder desactivar la licencia';
end $$;

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000005c1", "role": "authenticated"}', true) \g /dev/null
do $$
begin
  assert not exists (select 1 from public.transportes_en_mapa('SRID=4326;POINT(-79.9610 22.4000)'::extensions.geography,
          'Licencialandia')), 'un conductor con la licencia desactivada no debería aparecer';
end $$;

-- 8. Cobrando, el conductor que pasó su fecha se ve caducado; el cliente nunca caduca.
reset role;
update public.ajustes set cobro_desde = now() - interval '60 days' where unica;
update public.licencias set estado = 'activa', desde = now() - interval '40 days', conductor_desde = now() - interval '40 days',
  hasta = now() - interval '10 days'
where usuario_id in ('00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000005c1');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000005c1", "role": "authenticated"}', true) \g /dev/null
do $$
declare v record;
begin
  select * into v from public.verificar_licencia('tel-cliente-0001');
  assert v.estado = 'activa' and v.dias_restantes = 30, format('el cliente no caduca: %s', row_to_json(v));
  assert public.licencia_activa('00000000-0000-0000-0000-0000000005c1'), 'ni deja de poder pedir';
  perform set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000005a1", "role": "authenticated"}', true);
  select * into v from public.verificar_licencia('tel-moto-0001');
  assert v.estado = 'caducada' and v.dias_restantes = 0 and v.causa = 'sin_pagar', format('debería estar caducada: %s', row_to_json(v));
  assert not public.licencia_activa('00000000-0000-0000-0000-0000000005a1'), 'una licencia caducada no está activa';
end $$;

-- 9. Cambio de teléfono: el admin la suelta (dispositivo null) y se ata al siguiente teléfono que entre.
reset role;
update public.ajustes set cobro_desde = null where unica;
update public.licencias set dispositivo_id = null, estado = 'activa'
where usuario_id = '00000000-0000-0000-0000-0000000005a1';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000005a1", "role": "authenticated"}', true) \g /dev/null
do $$
begin
  perform public.registrar_inicio('tel-moto-nuevo-0002', 'Pixel', '0.1.1');
  assert (select este_telefono from public.verificar_licencia('tel-moto-nuevo-0002')),
    'la licencia debería pasar al teléfono nuevo';
end $$;

reset role;
rollback;
