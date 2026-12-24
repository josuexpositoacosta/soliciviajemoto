-- Pruebas del registro (tarea 1.2): completar_registro(), vehiculos, disponibilidad y permisos por columna.
-- Todo va en una transacción que se deshace al final: no deja datos.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1', 'cliente-registro@prueba.test'),
  ('00000000-0000-0000-0000-0000000000a1', 'conductor-registro@prueba.test'),
  ('00000000-0000-0000-0000-0000000000a2', 'otro-conductor@prueba.test');

insert into public.perfiles (id, nombre) values
  ('00000000-0000-0000-0000-0000000000c1', 'Cliente'),
  ('00000000-0000-0000-0000-0000000000a1', 'Conductor'),
  ('00000000-0000-0000-0000-0000000000a2', 'Otro');

-- Licencias activas (sin ellas no se puede estar disponible; eso se prueba en 05_licencias).
insert into public.licencias (usuario_id, hasta)
select id, now() + interval '30 days' from public.perfiles
where id in ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1',
             '00000000-0000-0000-0000-0000000000a2');

-- 1. Un perfil recién creado no tiene el registro completo.
do $$
begin
  assert not (select registro_completo from public.perfiles where id = '00000000-0000-0000-0000-0000000000c1'),
    'un perfil nuevo no debería tener el registro completo';
end $$;

set local role authenticated;

-- 2. Cliente: completar_registro('cliente') lo deja completo, sin teléfono visible ni disponible.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000c1", "role": "authenticated"}', true) \g /dev/null
do $$
declare p public.perfiles;
begin
  p := public.completar_registro('cliente');
  assert p.registro_completo and p.rol = 'cliente' and not p.telefono_visible and not p.disponible,
    format('cliente: registro inesperado %s', row_to_json(p));
  assert p.registrado_en is not null, 'cliente: falta registrado_en';
end $$;

-- 3. El cliente no puede ponerse disponible ni cambiarse el rol o el registro a mano.
do $$
begin
  begin
    update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000000c1';
    assert false, 'un cliente no debería poder estar disponible';
  exception when check_violation then null;
  end;
  begin
    update public.perfiles set rol = 'conductor' where id = '00000000-0000-0000-0000-0000000000c1';
    assert false, 'el rol no debería poder cambiarse con un update directo';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.perfiles set registro_completo = false where id = '00000000-0000-0000-0000-0000000000c1';
    assert false, 'registro_completo no debería poder cambiarse con un update directo';
  exception when insufficient_privilege then null;
  end;
end $$;

-- 4. Conductor: sin teléfono, sin consentimiento o sin transporte, se rechaza.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}', true) \g /dev/null
do $$
begin
  begin
    perform public.completar_registro('conductor', null, true, 'Suzuki', 'P123456', 'Roja', 'moto', 1);
    assert false, 'conductor sin teléfono debería fallar';
  exception when check_violation then null;
  end;
  begin
    perform public.completar_registro('conductor', '+53 5 123 4567', false, 'Suzuki', 'P123456', 'Roja', 'moto', 1);
    assert false, 'conductor sin consentimiento debería fallar';
  exception when check_violation then null;
  end;
  begin
    perform public.completar_registro('conductor', '+53 5 123 4567', true, null, 'P123456', 'Roja', 'moto', 1);
    assert false, 'conductor sin marca debería fallar';
  exception when check_violation then null;
  end;
  begin
    perform public.completar_registro('conductor', '+53 5 123 4567', true, 'Suzuki', 'P1', 'Roja', 'moto', 1);
    assert false, 'una chapa de 2 caracteres debería fallar';
  exception when check_violation then null;
  end;
  begin
    perform public.completar_registro('conductor', 'llámame', true, 'Suzuki', 'P123456', 'Roja', 'moto', 1);
    assert false, 'un teléfono con letras debería fallar';
  exception when check_violation then null;
  end;
end $$;

-- 5. Conductor completo: crea el vehículo (chapa en mayúsculas) y aún no está disponible.
do $$
declare
  p public.perfiles;
  m public.vehiculos;
begin
  p := public.completar_registro('conductor', '+53 5 123 4567', true, ' Suzuki GN 125 ', 'p123456', 'Roja', 'moto', 1);
  assert p.registro_completo and p.rol = 'conductor' and p.telefono_visible and not p.disponible,
    format('conductor: registro inesperado %s', row_to_json(p));
  select * into m from public.vehiculos where conductor_id = '00000000-0000-0000-0000-0000000000a1';
  assert m.marca = 'Suzuki GN 125' and m.chapa = 'P123456' and m.color = 'Roja' and m.tipo = 'moto' and m.plazas = 1,
    format('vehículo inesperado %s', row_to_json(m));
end $$;

-- 6. Ya puede ponerse disponible, y corregir su vehículo.
do $$
begin
  update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000000a1';
  assert (select disponible from public.perfiles where id = '00000000-0000-0000-0000-0000000000a1'),
    'el conductor registrado debería poder estar disponible';
  update public.vehiculos set color = 'Azul' where conductor_id = '00000000-0000-0000-0000-0000000000a1';
  assert (select color from public.vehiculos where conductor_id = '00000000-0000-0000-0000-0000000000a1') = 'Azul',
    'el conductor debería poder corregir su vehículo';
end $$;

-- 7. Volver a llamar a completar_registro corrige el vehículo (no duplica) y lo deja no disponible.
do $$
declare n integer;
begin
  perform public.completar_registro('conductor', '+53 5 765 4321', true, 'Honda CG', 'B987654', 'Negra', 'moto', 1);
  select count(*) into n from public.vehiculos where conductor_id = '00000000-0000-0000-0000-0000000000a1';
  assert n = 1, format('debería haber 1 vehículo, hay %s', n);
  assert not (select disponible from public.perfiles where id = '00000000-0000-0000-0000-0000000000a1'),
    'tras corregir el registro el conductor no debería quedar disponible';
end $$;

-- 8. RLS de vehiculos: el otro conductor no ve ni toca esta moto, ni puede crearse una sin completar_registro.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a2", "role": "authenticated"}', true) \g /dev/null
do $$
declare n integer;
begin
  select count(*) into n from public.vehiculos;
  assert n = 0, format('el otro conductor debería ver 0 vehículos, ve %s', n);
  update public.vehiculos set color = 'Pirata' where conductor_id = '00000000-0000-0000-0000-0000000000a1';
  get diagnostics n = row_count;
  assert n = 0, 'el otro conductor no debería poder cambiar un vehículo ajeno';
  begin
    insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
    values ('00000000-0000-0000-0000-0000000000a2', 'moto', 'Suzuki', 'X123456', 'Roja');
    assert false, 'el vehículo no debería poder crearse sin completar_registro';
  exception when insufficient_privilege then null;
  end;
  -- Sin transporte ni teléfono no puede ponerse disponible (aunque su rol fuera conductor).
  begin
    update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000000a2';
    assert false, 'sin registro no debería poder estar disponible';
  exception when check_violation then null;
  end;
end $$;

-- 9. Tipos de transporte: la chapa solo es opcional en bicitaxi y otro.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}', true) \g /dev/null
do $$
declare
  t public.tipo_transporte;
  v public.vehiculos;
begin
  foreach t in array array['moto', 'motocarro', 'auto', 'furgoneta']::public.tipo_transporte[] loop
    begin
      perform public.completar_registro('conductor', '+53 5 123 4567', true, 'Marca', '  ', 'Roja', t, 2);
      raise exception 'un transporte % sin chapa debería rechazarse', t;
    exception when check_violation then null;
    end;
    perform public.completar_registro('conductor', '+53 5 123 4567', true, 'Marca', 'P123456', 'Roja', t, 2);
  end loop;
  foreach t in array array['bicitaxi', 'otro']::public.tipo_transporte[] loop
    perform public.completar_registro('conductor', '+53 5 123 4567', true, 'Techo azul', ' ', 'Azul', t, 2);
    select * into v from public.vehiculos where conductor_id = '00000000-0000-0000-0000-0000000000a1';
    assert v.tipo = t and v.chapa is null and v.plazas = 2, format('%s sin chapa inesperado: %s', t, row_to_json(v));
  end loop;
  -- Sigue sin chapa (es «otro»): no puede pasar a moto con un update directo.
  begin
    update public.vehiculos set tipo = 'moto' where conductor_id = '00000000-0000-0000-0000-0000000000a1';
    raise exception 'cambiar a moto sin chapa debería rechazarse';
  exception when check_violation then null;
  end;
  -- Un bicitaxi sin chapa también puede estar disponible.
  update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000000a1';
end $$;

-- 10. Sin tipo o con plazas fuera de rango se rechaza; sin decir plazas queda 1.
do $$
begin
  begin
    perform public.completar_registro('conductor', '+53 5 123 4567', true, 'Suzuki', 'P123456', 'Roja');
    raise exception 'sin tipo de transporte debería fallar';
  exception when check_violation then null;
  end;
  begin
    perform public.completar_registro('conductor', '+53 5 123 4567', true, 'Suzuki', 'P123456', 'Roja', 'moto', 0);
    raise exception '0 plazas debería fallar';
  exception when check_violation then null;
  end;
  perform public.completar_registro('conductor', '+53 5 123 4567', true, 'Suzuki', 'P123456', 'Roja', 'moto');
  assert (select plazas from public.vehiculos where conductor_id = '00000000-0000-0000-0000-0000000000a1') = 1,
    'sin decir plazas debería quedar 1';
end $$;

-- 11. Sin sesión no se puede completar el registro.
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true) \g /dev/null
do $$
begin
  begin
    perform public.completar_registro('cliente');
    assert false, 'anon no debería poder completar el registro';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
rollback;
