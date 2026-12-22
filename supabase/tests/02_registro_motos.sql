-- Pruebas del registro (tarea 1.2): completar_registro(), motos, disponibilidad y permisos por columna.
-- Todo va en una transacción que se deshace al final: no deja datos.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1', 'cliente-registro@prueba.test'),
  ('00000000-0000-0000-0000-0000000000a1', 'motorista-registro@prueba.test'),
  ('00000000-0000-0000-0000-0000000000a2', 'otro-motorista@prueba.test');

insert into public.perfiles (id, nombre) values
  ('00000000-0000-0000-0000-0000000000c1', 'Cliente'),
  ('00000000-0000-0000-0000-0000000000a1', 'Motorista'),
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
    update public.perfiles set rol = 'motorista' where id = '00000000-0000-0000-0000-0000000000c1';
    assert false, 'el rol no debería poder cambiarse con un update directo';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.perfiles set registro_completo = false where id = '00000000-0000-0000-0000-0000000000c1';
    assert false, 'registro_completo no debería poder cambiarse con un update directo';
  exception when insufficient_privilege then null;
  end;
end $$;

-- 4. Motorista: sin teléfono, sin consentimiento o sin moto, se rechaza.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}', true) \g /dev/null
do $$
begin
  begin
    perform public.completar_registro('motorista', null, true, 'Suzuki', 'P123456', 'Roja');
    assert false, 'motorista sin teléfono debería fallar';
  exception when check_violation then null;
  end;
  begin
    perform public.completar_registro('motorista', '+53 5 123 4567', false, 'Suzuki', 'P123456', 'Roja');
    assert false, 'motorista sin consentimiento debería fallar';
  exception when check_violation then null;
  end;
  begin
    perform public.completar_registro('motorista', '+53 5 123 4567', true, null, 'P123456', 'Roja');
    assert false, 'motorista sin marca debería fallar';
  exception when check_violation then null;
  end;
  begin
    perform public.completar_registro('motorista', '+53 5 123 4567', true, 'Suzuki', 'P1', 'Roja');
    assert false, 'una chapa de 2 caracteres debería fallar';
  exception when check_violation then null;
  end;
  begin
    perform public.completar_registro('motorista', 'llámame', true, 'Suzuki', 'P123456', 'Roja');
    assert false, 'un teléfono con letras debería fallar';
  exception when check_violation then null;
  end;
end $$;

-- 5. Motorista completo: crea la moto (chapa en mayúsculas) y aún no está disponible.
do $$
declare
  p public.perfiles;
  m public.motos;
begin
  p := public.completar_registro('motorista', '+53 5 123 4567', true, ' Suzuki GN 125 ', 'p123456', 'Roja');
  assert p.registro_completo and p.rol = 'motorista' and p.telefono_visible and not p.disponible,
    format('motorista: registro inesperado %s', row_to_json(p));
  select * into m from public.motos where motorista_id = '00000000-0000-0000-0000-0000000000a1';
  assert m.marca = 'Suzuki GN 125' and m.chapa = 'P123456' and m.color = 'Roja',
    format('moto inesperada %s', row_to_json(m));
end $$;

-- 6. Ya puede ponerse disponible, y corregir su moto.
do $$
begin
  update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000000a1';
  assert (select disponible from public.perfiles where id = '00000000-0000-0000-0000-0000000000a1'),
    'el motorista registrado debería poder estar disponible';
  update public.motos set color = 'Azul' where motorista_id = '00000000-0000-0000-0000-0000000000a1';
  assert (select color from public.motos where motorista_id = '00000000-0000-0000-0000-0000000000a1') = 'Azul',
    'el motorista debería poder corregir su moto';
end $$;

-- 7. Volver a llamar a completar_registro corrige la moto (no duplica) y lo deja no disponible.
do $$
declare n integer;
begin
  perform public.completar_registro('motorista', '+53 5 765 4321', true, 'Honda CG', 'B987654', 'Negra');
  select count(*) into n from public.motos where motorista_id = '00000000-0000-0000-0000-0000000000a1';
  assert n = 1, format('debería haber 1 moto, hay %s', n);
  assert not (select disponible from public.perfiles where id = '00000000-0000-0000-0000-0000000000a1'),
    'tras corregir el registro el motorista no debería quedar disponible';
end $$;

-- 8. RLS de motos: el otro motorista no ve ni toca esta moto, ni puede crearse una sin completar_registro.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a2", "role": "authenticated"}', true) \g /dev/null
do $$
declare n integer;
begin
  select count(*) into n from public.motos;
  assert n = 0, format('el otro motorista debería ver 0 motos, ve %s', n);
  update public.motos set color = 'Pirata' where motorista_id = '00000000-0000-0000-0000-0000000000a1';
  get diagnostics n = row_count;
  assert n = 0, 'el otro motorista no debería poder cambiar una moto ajena';
  begin
    insert into public.motos (motorista_id, marca, chapa, color)
    values ('00000000-0000-0000-0000-0000000000a2', 'Suzuki', 'X123456', 'Roja');
    assert false, 'la moto no debería poder crearse sin completar_registro';
  exception when insufficient_privilege then null;
  end;
  -- Sin moto ni teléfono no puede ponerse disponible (aunque su rol fuera motorista).
  begin
    update public.perfiles set disponible = true where id = '00000000-0000-0000-0000-0000000000a2';
    assert false, 'sin registro no debería poder estar disponible';
  exception when check_violation then null;
  end;
end $$;

-- 9. Sin sesión no se puede completar el registro.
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
