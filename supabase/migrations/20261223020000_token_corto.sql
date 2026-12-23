-- El token de sesión sin lo que no se usa: va entero en cada petición y casi la mitad son datos de Google repetidos.
--
-- **Aplicar esto no cambia nada**: la función solo trabaja si se activa en el panel (Authentication > Hooks > Custom Access
-- Token). Cómo activarla y volver atrás: docs/09-ahorro-de-datos.md.
-- Con el gancho activado, esta función NO se puede borrar ni perder sus permisos: nadie podría entrar ni renovar su sesión.
--
-- Quita user_metadata (nombre, foto y correo de Google; la app los lee del usuario guardado, que no cambia), amr y el
-- proveedor. Deja lo que Supabase exige y app_metadata.rol, que es lo que mira es_admin(). No lee tablas ni puede fallar con
-- datos raros: si no entiende lo que llega, lo devuelve igual.
create function public.token_corto(event jsonb) returns jsonb
language sql
immutable
set search_path = ''
as $$
  select case
    when jsonb_typeof(event -> 'claims') = 'object' then jsonb_build_object('claims',
      ((event -> 'claims') - array['user_metadata', 'app_metadata', 'amr'])
      || case
           when event #> '{claims,app_metadata,rol}' is null then '{}'::jsonb
           else jsonb_build_object('app_metadata',
             jsonb_build_object('rol', event #> '{claims,app_metadata,rol}'))
         end)
    else event
  end;
$$;

comment on function public.token_corto(jsonb) is
  'Gancho Custom Access Token de Supabase Auth. No borrar mientras esté activado en el panel.';

-- Solo la usa el servidor de entrada.
revoke execute on function public.token_corto(jsonb) from public, anon, authenticated, service_role;
grant usage on schema public to supabase_auth_admin;
grant execute on function public.token_corto(jsonb) to supabase_auth_admin;
