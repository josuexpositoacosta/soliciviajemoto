-- Avisos con la app cerrada, por Firebase (7.1). Nace apagado y sin desplegar: falta saber si funciona por la red cubana.
--
-- Cuelga de public.avisar(), por donde ya pasa todo lo que se avisa en vivo. La base no habla con Google: le pasa los códigos a la función
-- «enviar-aviso» (supabase/functions) por pg_net, que sale después de confirmar y no hace esperar a nadie. Sin las claves «avisos_url» y
-- «avisos_clave» en Vault no se manda nada. Por Google solo pasa de qué tipo es: el texto lo pone la app. Cómo quitarlo: docs/03-datos.md.
set local lock_timeout = '5s';
create extension if not exists pg_net with schema extensions;

insert into public.funciones (clave, orden, nombre, que_hace, desde_version, grupos) values
  ('avisos', 9, 'Avisos con la app cerrada', 'Avisa en el teléfono aunque la app esté cerrada. Pasa por Google, sin nombres, teléfonos ni sitios.', '0.3.0',
   array['Al conductor', 'Al cliente', 'Sin internet']);
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('avisos', 1, 'avi_elegido', 'si_no', null, null, 'true', 'Al conductor', null, null, 'Te eligieron', 'Desde ese momento.'),
  ('avisos', 2, 'avi_ayuda', 'si_no', null, null, 'true', 'Al conductor', null, null, 'Alguien pide ayuda cerca', 'Desde ese momento.'),
  ('avisos', 3, 'avi_precio', 'si_no', null, null, 'true', 'Al cliente', null, null, 'Tienes un precio nuevo', 'Desde ese momento.'),
  ('avisos', 4, 'avi_llego', 'si_no', null, null, 'true', 'Al cliente', null, null, 'Tu conductor llegó', 'Desde ese momento.'),
  ('avisos', 5, 'avi_minutos', 'numero', 1, 240, '30', 'Sin internet', 'minutos', 'minuto', 'Cuánto espera un aviso a que vuelva internet',
   'Pasado ese tiempo ya no llega. Los enviados siguen con el suyo.');

-- ---------------------------------------------------------------------------------------------
-- El código de cada teléfono
-- ---------------------------------------------------------------------------------------------

-- Uno por sesión, que es una cuenta en un teléfono: al salir de ella, o al borrar la cuenta, se va con la sesión.
create table privado.codigos_aviso (
  sesion     uuid primary key references auth.sessions (id) on delete cascade,
  usuario_id uuid not null references public.perfiles (id) on delete cascade,
  codigo     text not null unique check (codigo ~ '^[A-Za-z0-9_:.-]+$' and char_length(codigo) between 20 and 1000),
  puesto_en  timestamptz not null default now()
);
comment on table privado.codigos_aviso is
  'A qué teléfono manda Firebase los avisos de cada sesión. No los lee nadie: ni su dueño ni control. Se borra al salir de la cuenta o si Firebase dice que caducó.';
create index codigos_aviso_usuario on privado.codigos_aviso (usuario_id);
alter table privado.codigos_aviso enable row level security;
revoke all on privado.codigos_aviso from public, anon, authenticated;

create function public.apuntar_codigo_aviso(p_codigo text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  la_sesion uuid := (auth.jwt() ->> 'session_id')::uuid;
begin
  if yo is null or la_sesion is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  perform privado.exigir_funcion('avisos');
  -- El mismo teléfono con otra sesión: si salió sin internet, la de antes sigue abierta y sus avisos ya no son para quien lo tiene ahora.
  delete from privado.codigos_aviso c where c.codigo = p_codigo and c.sesion <> la_sesion;
  insert into privado.codigos_aviso as c (sesion, usuario_id, codigo) values (la_sesion, yo, p_codigo)
  on conflict (sesion) do update set codigo = excluded.codigo, puesto_en = now() where c.codigo <> excluded.codigo;
end;
$$;
comment on function public.apuntar_codigo_aviso is 'A este teléfono se le pueden mandar los avisos de quien llama. PT410 con la función apagada.';

create function public.quitar_codigo_aviso()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from privado.codigos_aviso c where c.sesion = (auth.jwt() ->> 'session_id')::uuid and c.usuario_id = auth.uid();
$$;
comment on function public.quitar_codigo_aviso is 'Este teléfono ya no recibe avisos con la app cerrada. Al salir de la cuenta no hace falta: se va con la sesión.';

create function public.olvidar_codigos_aviso(p_codigos text[])
returns void
language sql
security definer
set search_path = ''
as $$
  delete from privado.codigos_aviso c where c.codigo = any (p_codigos);
$$;
comment on function public.olvidar_codigos_aviso is 'Solo la función «enviar-aviso»: los que Firebase dice que ya no valen.';

-- ---------------------------------------------------------------------------------------------
-- Mandarlo
-- ---------------------------------------------------------------------------------------------

-- Decide si lo que se acaba de avisar en vivo merece también un aviso con la app cerrada. Si algo falla, lo demás sigue igual.
create function privado.avisar_telefono(p_parte public.parte_viaje, p_usuario uuid, p_evento text, p_cosa uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  ajustes jsonb;
  codigos text[];
  tipo text;
  url text;
  clave text;
begin
  if not exists (select 1 from public.funciones f where f.clave = 'avisos' and f.encendida) then
    return;
  end if;
  select array_agg(c.codigo) into codigos from privado.codigos_aviso c where c.usuario_id = p_usuario;
  if codigos is null then
    return;
  end if;

  -- El mismo evento vale para varias cosas: lo que acaba de pasar lleva la hora de esta transacción.
  if p_parte = 'conductor' then
    tipo := case
      when p_evento = 'pedido' then 'pedido'
      when p_evento = 'viaje' and exists (
        select 1 from public.solicitudes s where s.id = p_cosa and s.conductor_id = p_usuario and s.estado = 'asignada') then 'viaje'
      when p_evento = 'auxilio' and exists (
        select 1 from public.auxilios a where a.id = p_cosa and a.estado = 'buscando' and a.conductor_id <> p_usuario) then 'ayuda'
    end;
  else
    tipo := case
      when p_evento = 'ofertas' and exists (
        select 1 from public.ofertas o where o.solicitud_id = p_cosa and o.estado = 'enviada' and o.creada_en >= now()) then 'precio'
      when p_evento = 'viaje' and exists (
        select 1 from public.solicitudes s where s.id = p_cosa and s.estado = 'asignada' and s.llegada_en = now()) then 'llego'
    end;
  end if;
  ajustes := privado.valores_funcion('avisos');
  if tipo is null or not (ajustes ->> ('avi_' || case when tipo in ('pedido', 'viaje') then 'elegido' else tipo end))::boolean then
    return;
  end if;

  select s.decrypted_secret into url from vault.decrypted_secrets s where s.name = 'avisos_url';
  select s.decrypted_secret into clave from vault.decrypted_secrets s where s.name = 'avisos_clave';
  if url is null or clave is null then
    return;
  end if;
  perform net.http_post(
    url := url,
    body := jsonb_build_object('tipo', tipo, 'segundos', (ajustes ->> 'avi_minutos')::integer * 60, 'codigos', codigos),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-avisos-clave', clave),
    timeout_milliseconds := 15000);
exception when others then
  raise warning 'No se pudo mandar el aviso con la app cerrada: %', sqlerrm;
end;
$$;

-- Va dentro de avisar(), después de lo que no le toca a una app instalada. Si no es la esperada, falla y no se aplica nada.
do $$
declare
  f constant regprocedure := 'public.avisar(public.parte_viaje, uuid, text, uuid)';
  cuerpo text := pg_get_functiondef(f);
  viejo constant text := '  perform realtime.send(';
begin
  if length(cuerpo) - length(replace(cuerpo, viejo, '')) <> length(viejo) then
    raise exception '% no es la esperada', f;
  end if;
  execute replace(cuerpo, viejo, E'  perform privado.avisar_telefono(p_parte, p_usuario, p_evento, p_solicitud);\n' || viejo);
end $$;

revoke execute on function public.apuntar_codigo_aviso, public.quitar_codigo_aviso, public.olvidar_codigos_aviso, privado.avisar_telefono
  from public, anon, authenticated;
grant execute on function public.apuntar_codigo_aviso, public.quitar_codigo_aviso to authenticated;
grant execute on function public.olvidar_codigos_aviso to service_role;
