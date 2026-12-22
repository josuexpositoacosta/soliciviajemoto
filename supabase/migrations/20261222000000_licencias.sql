-- Licencias (tareas 2.1 y 2.2). Docs: 05-app-admin.md (ciclo) y 03-datos.md.
-- Toda cuenta necesita licencia; la primera vez que entra desde un teléfono recibe una PRUEBA de 30 días ligada a
-- ese teléfono. Una licencia = un teléfono: otra cuenta en el mismo teléfono no recibe otra prueba.
-- El servidor es quien manda: sin licencia activa no se puede estar disponible (y en la fase 3, ni pedir ni
-- ofrecer), aunque se modifique la APK.

create type public.tipo_licencia as enum ('prueba', 'suscripcion');
create type public.estado_licencia as enum ('activa', 'desactivada', 'caducada');

create table public.licencias (
  id                   uuid primary key default gen_random_uuid(),
  usuario_id           uuid not null unique references public.perfiles (id) on delete cascade,
  -- null = sin teléfono (el admin la soltó para un cambio de teléfono: se ata al siguiente que entre).
  dispositivo_id       uuid unique references public.dispositivos (id) on delete set null,
  tipo                 public.tipo_licencia not null default 'prueba',
  estado               public.estado_licencia not null default 'activa',
  desde                timestamptz not null default now(),
  hasta                timestamptz not null,
  motivo_desactivacion text check (char_length(motivo_desactivacion) <= 200),
  notas                text check (char_length(notas) <= 1000),
  creado_en            timestamptz not null default now(),
  actualizado_en       timestamptz not null default now(),
  check (hasta > desde)
);

comment on table public.licencias is 'Una por usuario y teléfono. Prueba de 30 días automática; el admin la gestiona.';

create index licencias_hasta on public.licencias (hasta);

create trigger licencias_actualizado_en
before update on public.licencias
for each row execute function public.tocar_actualizado_en();

alter table public.licencias enable row level security;

create policy "ver la propia licencia" on public.licencias
  for select to authenticated
  using (usuario_id = (select auth.uid()));

-- Solo el admin la cambia (activar, desactivar, alargar, cambiar de teléfono). La app Admin escribe directo.
create policy "admin ve todas las licencias" on public.licencias
  for select to authenticated
  using ((select public.es_admin()));

create policy "admin cambia licencias" on public.licencias
  for update to authenticated
  using ((select public.es_admin()))
  with check ((select public.es_admin()));

create policy "admin crea licencias" on public.licencias
  for insert to authenticated
  with check ((select public.es_admin()));

revoke insert, update, delete on public.licencias from anon;
revoke delete on public.licencias from authenticated;

-- ---------------------------------------------------------------------------------------------
-- ¿Tiene licencia activa? (para las reglas del servidor)
-- ---------------------------------------------------------------------------------------------

create function public.licencia_activa(p_usuario uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.licencias l
    where l.usuario_id = p_usuario and l.estado = 'activa' and l.hasta > now()
  );
$$;

comment on function public.licencia_activa is 'true si el usuario tiene una licencia activa y sin caducar.';

revoke execute on function public.licencia_activa from public, anon;
grant execute on function public.licencia_activa to authenticated;

-- ---------------------------------------------------------------------------------------------
-- registrar_inicio(): además del teléfono y el evento, da la prueba o ata la licencia a este teléfono
-- ---------------------------------------------------------------------------------------------

create or replace function public.registrar_inicio(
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
  lic public.licencias;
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

  select * into lic from public.licencias where usuario_id = yo;

  if lic.id is null then
    if exists (
      select 1
      from public.licencias l
      join public.dispositivos d on d.id = l.dispositivo_id
      where d.instalacion_id = p_instalacion_id and l.usuario_id <> yo
    ) then
      -- Este teléfono ya tiene la licencia de otra cuenta: sin prueba nueva (el admin decide).
      insert into public.licencias (usuario_id, estado, hasta, motivo_desactivacion)
      values (yo, 'desactivada', now() + interval '30 days', 'Este teléfono ya tiene la licencia de otra cuenta');
    else
      insert into public.licencias (usuario_id, dispositivo_id, tipo, estado, hasta)
      values (yo, disp, 'prueba', 'activa', now() + interval '30 days');
    end if;
  elsif lic.dispositivo_id is null then
    -- El admin la soltó para un cambio de teléfono: se ata a este (si no es ya de otra licencia).
    update public.licencias set dispositivo_id = disp
    where id = lic.id
      and not exists (select 1 from public.licencias o where o.dispositivo_id = disp);
  end if;

  return disp;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- verificar_licencia(): lo que la app enseña (P12 y aviso de días)
-- ---------------------------------------------------------------------------------------------

create function public.verificar_licencia(p_instalacion_id text)
returns table (
  estado         public.estado_licencia,
  tipo           public.tipo_licencia,
  hasta          timestamptz,
  dias_restantes integer,
  este_telefono  boolean,
  motivo         text
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    case when l.estado = 'activa' and l.hasta <= now() then 'caducada'::public.estado_licencia else l.estado end,
    l.tipo,
    l.hasta,
    greatest(0, ceil(extract(epoch from (l.hasta - now())) / 86400))::integer,
    coalesce(d.instalacion_id = p_instalacion_id, false),
    l.motivo_desactivacion
  from public.licencias l
  left join public.dispositivos d on d.id = l.dispositivo_id
  where l.usuario_id = (select auth.uid());
$$;

comment on function public.verificar_licencia is
  'Estado efectivo de la licencia propia (caducada si pasó la fecha), días que quedan y si es este teléfono.';

revoke execute on function public.verificar_licencia from public, anon;
grant execute on function public.verificar_licencia to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 2.2 · Reglas: sin licencia activa no se está disponible ni se aparece a los clientes
-- ---------------------------------------------------------------------------------------------

create or replace function public.comprobar_disponible() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.disponible and (tg_op = 'INSERT' or not old.disponible) then
    if new.telefono is null or not new.telefono_visible then
      raise exception 'Para estar disponible hace falta un teléfono visible para los clientes'
        using errcode = 'check_violation';
    end if;
    if not exists (select 1 from public.motos m where m.motorista_id = new.id) then
      raise exception 'Para estar disponible hace falta registrar la moto'
        using errcode = 'check_violation';
    end if;
    if not public.licencia_activa(new.id) then
      raise exception 'Tu licencia no está activa: no puedes recibir viajes'
        using errcode = 'check_violation';
    end if;
  end if;
  return new;
end;
$$;

create or replace function public.motoristas_cercanos(
  p_ubicacion extensions.geography,
  p_ciudad    text,
  p_minimo    integer default 3,
  p_limite    integer default 20
)
returns table (motorista_id uuid, distancia_m double precision)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  radio integer;
begin
  if p_ubicacion is null or p_ciudad is null then
    return;
  end if;

  foreach radio in array array[2000, 5000, 10000] loop
    if (
      select count(*)
      from public.perfiles p
      where p.rol = 'motorista'
        and p.disponible
        and p.ciudad = p_ciudad
        and p.ubicacion_en > now() - interval '5 minutes'
        and extensions.st_dwithin(p.ubicacion, p_ubicacion, radio)
        and public.licencia_activa(p.id)
    ) >= p_minimo or radio = 10000 then
      return query
        select p.id, extensions.st_distance(p.ubicacion, p_ubicacion)
        from public.perfiles p
        where p.rol = 'motorista'
          and p.disponible
          and p.ciudad = p_ciudad
          and p.ubicacion_en > now() - interval '5 minutes'
          and extensions.st_dwithin(p.ubicacion, p_ubicacion, radio)
          and public.licencia_activa(p.id)
        order by p.ubicacion operator(extensions.<->) p_ubicacion
        limit p_limite;
      return;
    end if;
  end loop;
end;
$$;
