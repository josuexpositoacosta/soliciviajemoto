-- Pruebas del nombre con un solo apellido en la ficha pública. Los mismos casos están en test/nombre_publico_test.dart.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

do $$
declare c record;
begin
  for c in select * from (values
    ('Yunior', 'Yunior'),
    ('Yunior Pérez', 'Yunior Pérez'),
    ('Josué Expósito Acosta', 'Josué Expósito'),
    ('Juan Carlos Pérez', 'Juan Carlos Pérez'),
    ('Juan Carlos Pérez García', 'Juan Carlos Pérez'),
    ('Ana de la Cruz Mora', 'Ana de la Cruz'),
    ('María de la Caridad Ruiz', 'María de la Caridad Ruiz'),
    ('  JOSÉ   MARÍA  Peña Díaz ', 'JOSÉ MARÍA Peña'),
    ('Pedro Muñoz de la Rosa', 'Pedro Muñoz'),
    ('Yunior Pérez Muñoz', 'Yunior Pérez'),
    ('', '')
  ) v (entero, publico) loop
    assert public.nombre_publico(c.entero) = c.publico,
      format('%s: esperaba «%s» y salió «%s»', c.entero, c.publico, public.nombre_publico(c.entero));
  end loop;
  assert public.nombre_publico(null) = '', 'sin nombre';
end $$;

-- Nadie la llama desde fuera: solo la usan las funciones de fichas.
do $$
begin
  assert not has_function_privilege('authenticated', 'public.nombre_publico(text)', 'execute'), 'authenticated no';
  assert not has_function_privilege('anon', 'public.nombre_publico(text)', 'execute'), 'anon no';
  assert has_function_privilege('authenticated', 'public.fichas(text[])', 'execute'), 'fichas sí';
  assert has_function_privilege('authenticated', 'public.buscar_conductor(text)', 'execute'), 'buscar sí';
  assert not has_function_privilege('anon', 'public.fichas(text[])', 'execute'), 'fichas sin entrar, no';
  assert not has_function_privilege('anon', 'public.buscar_conductor(text)', 'execute'), 'buscar sin entrar, no';
end $$;

rollback;
