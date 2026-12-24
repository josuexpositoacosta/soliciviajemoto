-- Pruebas de token_corto(): quita lo que sobra, deja lo obligatorio y el rol de administrador, y solo la llama Supabase Auth.
\set ON_ERROR_STOP on
begin;
\ir _turno_compartido.sql

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-000000000e' || s)::uuid, 'catorce-' || s || '@prueba.test'
from unnest(array['c1', 'c2']) s;
insert into public.perfiles (id, nombre, rol, ciudad, registro_completo) values
  ('00000000-0000-0000-0000-000000000ec1', 'Clara', 'cliente', 'Catorcelandia', true),
  ('00000000-0000-0000-0000-000000000ec2', 'Carlos', 'cliente', 'Catorcelandia', true);

-- Lo que manda Supabase Auth al gancho, con la forma de una cuenta de Google. Todo inventado.
create function pg_temp.suceso(app jsonb default '{"provider": "google", "providers": ["google"]}') returns jsonb language sql as $$
  select jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-000000000ec1',
    'authentication_method', 'token_refresh',
    'claims', jsonb_build_object(
      'iss', 'https://abcdefghijklmnopqrst.supabase.co/auth/v1',
      'sub', '00000000-0000-0000-0000-000000000ec1',
      'aud', 'authenticated', 'exp', 1798000000, 'iat', 1797996400,
      'email', 'yunior.perez85@prueba.test', 'phone', '',
      'app_metadata', app,
      'user_metadata', jsonb_build_object(
        'iss', 'https://accounts.google.com', 'sub', '108234567890123456789', 'provider_id', '108234567890123456789',
        'name', 'Yunior Pérez Gómez', 'full_name', 'Yunior Pérez Gómez',
        'picture', 'https://lh3.googleusercontent.com/a/' || repeat('A', 54) || '=s96-c',
        'avatar_url', 'https://lh3.googleusercontent.com/a/' || repeat('A', 54) || '=s96-c',
        'email', 'yunior.perez85@prueba.test', 'email_verified', true, 'phone_verified', false,
        -- Esto lo puede escribir el propio usuario: no le hace administrador.
        'rol', 'admin'),
      'role', 'authenticated', 'aal', 'aal1',
      'amr', '[{"method": "oauth", "timestamp": 1797900000}]'::jsonb,
      'session_id', '4b938a09-5372-4177-a314-cfa292099ea2', 'is_anonymous', false));
$$;

do $$
declare
  antes jsonb := pg_temp.suceso() -> 'claims';
  salida jsonb := public.token_corto(pg_temp.suceso());
  despues jsonb := salida -> 'claims';
  clave text;
  n bigint;
begin
  assert (select array_agg(k) from jsonb_object_keys(salida) k) = array['claims'], 'Auth solo espera claims';

  -- Los obligatorios, con su valor y su tipo: sin uno, Supabase Auth no deja entrar a nadie.
  foreach clave in array array['iss', 'aud', 'exp', 'iat', 'sub', 'role', 'aal', 'session_id', 'email', 'phone', 'is_anonymous'] loop
    assert despues -> clave = antes -> clave, 'cambió ' || clave;
  end loop;
  select count(*) into n from jsonb_object_keys(despues);
  assert n = 11, 'sobra algo: ' || despues::text;
  assert length(despues::text) < length(antes::text) / 2, 'no se acortó';

  -- Algo que Supabase añada mañana sigue pasando.
  assert public.token_corto(jsonb_set(pg_temp.suceso(), '{claims,nuevo}', '"x"')) #>> '{claims,nuevo}' = 'x', 'perdió uno nuevo';

  -- Pasarlo dos veces no cambia nada.
  assert public.token_corto(salida) = salida, 'la segunda vez cambia';

  -- Con cosas raras no falla.
  assert public.token_corto('{}') = '{}', 'sin claims';
  assert public.token_corto('{"claims": null}') = '{"claims": null}', 'claims null';
  assert public.token_corto('{"claims": []}') = '{"claims": []}', 'claims que no es un objeto';
  assert public.token_corto(pg_temp.suceso('null')) = salida, 'app_metadata null';
  assert public.token_corto(pg_temp.suceso('"x"')) = salida, 'app_metadata que no es un objeto';
end;
$$;

-- El administrador lo sigue siendo, y los demás no.
do $$
declare admin jsonb := public.token_corto(pg_temp.suceso('{"provider": "google", "providers": ["google"], "rol": "admin"}')) -> 'claims';
begin
  assert admin -> 'app_metadata' = '{"rol": "admin"}', 'el rol: ' || coalesce((admin -> 'app_metadata')::text, 'nada');
  perform set_config('request.jwt.claims', admin::text, true);
  assert public.es_admin(), 'el administrador dejó de serlo';
  perform set_config('request.jwt.claims', (public.token_corto(pg_temp.suceso()) -> 'claims')::text, true);
  assert not public.es_admin(), 'un usuario se hizo administrador';
end;
$$;

-- Con el token corto cada uno sigue viendo solo lo suyo, y el administrador a todos.
set local role authenticated;
do $$
begin
  assert auth.uid() = '00000000-0000-0000-0000-000000000ec1', 'no se sabe quién es';
  assert (select array_agg(nombre) from public.perfiles where ciudad = 'Catorcelandia') = array['Clara'], 've lo de otros';
end;
$$;
reset role;
select set_config('request.jwt.claims',
  (public.token_corto(pg_temp.suceso('{"rol": "admin"}')) -> 'claims')::text, true) \g /dev/null
set local role authenticated;
do $$
begin
  assert (select count(*) from public.perfiles where ciudad = 'Catorcelandia') = 2, 'el administrador no los ve';
end;
$$;
reset role;

-- Solo la llama Supabase Auth.
do $$
declare quien text;
begin
  assert has_function_privilege('supabase_auth_admin', 'public.token_corto(jsonb)', 'execute')
    and has_schema_privilege('supabase_auth_admin', 'public', 'usage'), 'Auth no puede llamarla: nadie podría entrar';
  foreach quien in array array['anon', 'authenticated', 'service_role'] loop
    assert not has_function_privilege(quien, 'public.token_corto(jsonb)', 'execute'), quien || ' puede llamarla';
  end loop;
end;
$$;

rollback;
\echo '✔ 14_token_corto'
