-- Dispositivos y uso de la app (tarea 1.6). Alimentan la app Admin: quién usa la app, desde qué teléfono y
-- cuándo (los inactivos se desactivan, docs/07-decisiones.md), y en la fase 2 la regla «una licencia, un teléfono».

create type public.tipo_evento as enum ('inicio', 'solicitud', 'oferta', 'aceptacion', 'llamada');

create table public.dispositivos (
  id             uuid primary key default gen_random_uuid(),
  usuario_id     uuid not null references public.perfiles (id) on delete cascade,
  -- Identificador aleatorio que la app crea al instalarse (no es un dato del hardware).
  instalacion_id text not null check (char_length(instalacion_id) between 8 and 64),
  modelo         text check (char_length(modelo) <= 80),
  version_app    text check (char_length(version_app) <= 30),
  token_push     text,
  primer_acceso  timestamptz not null default now(),
  ultimo_acceso  timestamptz not null default now(),
  unique (usuario_id, instalacion_id)
);

comment on table public.dispositivos is 'Teléfonos desde los que entra cada usuario (uno por instalación de la app).';

create index dispositivos_ultimo_acceso on public.dispositivos (ultimo_acceso desc);

create table public.eventos_uso (
  id             bigint generated always as identity primary key,
  usuario_id     uuid not null references public.perfiles (id) on delete cascade,
  dispositivo_id uuid references public.dispositivos (id) on delete set null,
  tipo           public.tipo_evento not null,
  ubicacion      extensions.geography(point),
  momento        timestamptz not null default now()
);

comment on table public.eventos_uso is 'Registro de uso: arranques, solicitudes, ofertas, aceptaciones y llamadas.';

create index eventos_uso_usuario_momento on public.eventos_uso (usuario_id, momento desc);
create index eventos_uso_momento on public.eventos_uso (momento desc);

alter table public.dispositivos enable row level security;
alter table public.eventos_uso enable row level security;

-- Cada uno ve sus teléfonos; el admin, todo. Escribir solo con registrar_inicio() (y en fases siguientes, con
-- las funciones de cada acción): la app no puede inventarse eventos ni tocar los de otros.
create policy "ver los propios dispositivos" on public.dispositivos
  for select to authenticated
  using (usuario_id = (select auth.uid()));

create policy "admin ve todos los dispositivos" on public.dispositivos
  for select to authenticated
  using ((select public.es_admin()));

create policy "admin ve todos los eventos" on public.eventos_uso
  for select to authenticated
  using ((select public.es_admin()));

revoke insert, update, delete on public.dispositivos, public.eventos_uso from authenticated, anon;

-- Cada arranque de la app: alta o actualización del teléfono y evento «inicio». Devuelve el id del dispositivo.
create function public.registrar_inicio(
  p_instalacion_id text,
  p_modelo         text default null,
  p_version_app    text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  disp uuid;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;

  insert into public.dispositivos (usuario_id, instalacion_id, modelo, version_app)
  values (yo, p_instalacion_id, left(p_modelo, 80), left(p_version_app, 30))
  on conflict (usuario_id, instalacion_id) do update
    set modelo = excluded.modelo,
        version_app = excluded.version_app,
        ultimo_acceso = now()
  returning id into disp;

  insert into public.eventos_uso (usuario_id, dispositivo_id, tipo, ubicacion)
  select yo, disp, 'inicio', p.ubicacion from public.perfiles p where p.id = yo;

  return disp;
end;
$$;

comment on function public.registrar_inicio is 'Arranque de la app: registra el teléfono y el evento «inicio».';

revoke execute on function public.registrar_inicio from public, anon;
grant execute on function public.registrar_inicio to authenticated;
