-- Desactivar en bloque a quien no usa la app, con vista previa y deshacer (S3). La lista sale de control_conductores(), con el
-- filtro «uso». Contrato: docs/15-control-cobro-y-ayuda.md.
--
-- Las protecciones están aquí, no en la pantalla (impedimento_de_baja): nunca uno mismo, otro administrador, quien tiene un viaje
-- acordado, una suscripción vigente o menos de 7 días; hasta 100 cada vez; y el uso se vuelve a mirar al confirmar. Nada es automático.

create table public.desactivaciones (
  -- Lo crea la app de control: repetir la confirmación tras un corte de red no desactiva dos veces.
  id        uuid primary key,
  quien     uuid references auth.users (id) on delete set null,
  correo    text,
  motivo    text not null check (char_length(motivo) between 3 and 200),
  criterio  text not null check (criterio in ('sin7', 'sin30', 'nunca')),
  creada_en timestamptz not null default now()
);
comment on table public.desactivaciones is 'Cada desactivación en bloque: quién la hizo, cuándo y por qué.';
create index desactivaciones_creada_en on public.desactivaciones (creada_en desc);

create table public.desactivaciones_usuarios (
  desactivacion_id uuid not null references public.desactivaciones (id) on delete cascade,
  usuario_id       uuid not null references public.perfiles (id) on delete cascade,
  resultado        text not null,
  reactivada_en    timestamptz,
  primary key (desactivacion_id, usuario_id)
);
comment on table public.desactivaciones_usuarios is 'Qué pasó con cada persona de una desactivación en bloque.';
create index desactivaciones_usuarios_usuario on public.desactivaciones_usuarios (usuario_id);

-- Solo se leen y se escriben con las funciones de abajo.
alter table public.desactivaciones enable row level security;
alter table public.desactivaciones_usuarios enable row level security;
revoke all on public.desactivaciones, public.desactivaciones_usuarios from anon, authenticated;

create function public.comprobar_baja(p_usuarios uuid[], p_criterio text) returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  perform public.solo_admin();
  if p_criterio is null or p_criterio not in ('sin7', 'sin30', 'nunca') then
    raise exception 'Ese criterio no existe' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(cardinality(p_usuarios), 0) not between 1 and 100 then
    raise exception 'Elige entre 1 y 100 personas' using errcode = 'invalid_parameter_value';
  end if;
end;
$$;

-- A quién se desactivaría y a quién no, sin cambiar nada.
create function public.control_vista_previa_baja(p_usuarios uuid[], p_criterio text)
returns table (id uuid, nombre text, ultimo_uso timestamptz, impedimento text)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  perform public.comprobar_baja(p_usuarios, p_criterio);
  return query
    select u.id, p.nombre, date_trunc('second', public.ultimo_uso(u.id)), public.impedimento_de_baja(u.id, p_criterio)
    from (select distinct unnest(p_usuarios) as id) u
    left join public.perfiles p on p.id = u.id
    where u.id is not null
    order by p.nombre, u.id;
end;
$$;
comment on function public.control_vista_previa_baja is 'Solo admin: a quién se desactivaría y por qué no a los demás. No cambia nada.';

create function public.control_desactivar_en_bloque(p_id uuid, p_usuarios uuid[], p_criterio text, p_motivo text)
returns table (id uuid, nombre text, resultado text)
language plpgsql
security definer
set search_path = ''
-- Una fila atascada falla ella sola en vez de dejar colgado el lote.
set lock_timeout = '2s'
as $$
#variable_conflict use_column
declare
  el_motivo text := btrim(coalesce(p_motivo, ''));
  quien uuid;
  lo_que_paso text;
begin
  perform public.comprobar_baja(p_usuarios, p_criterio);
  if p_id is null or char_length(el_motivo) not between 3 and 200 then
    raise exception 'El motivo debe tener entre 3 y 200 letras' using errcode = 'invalid_parameter_value';
  end if;

  insert into public.desactivaciones (id, quien, correo, motivo, criterio)
  values (p_id, auth.uid(), auth.jwt() ->> 'email', el_motivo, p_criterio)
  on conflict (id) do nothing;
  -- Si ya existía, es la misma orden repetida tras un corte: se devuelve lo que pasó, sin tocar nada.
  if found then
    -- En orden fijo, para que dos lotes a la vez no se bloqueen entre sí.
    for quien in select distinct u from unnest(p_usuarios) u where u is not null order by u loop
      begin
        -- Choca con la clave ajena de cada evento, teléfono o viaje nuevo: si está abriendo la app ahora, se espera y se ve.
        perform 1 from public.perfiles p where p.id = quien for update;
        lo_que_paso := public.impedimento_de_baja(quien, p_criterio);
        if lo_que_paso is null then
          update public.licencias l set estado = 'desactivada', causa = 'sin_uso', motivo_desactivacion = el_motivo
          where l.usuario_id = quien;
          lo_que_paso := 'desactivada';
        end if;
      exception when others then
        lo_que_paso := 'error';
      end;
      insert into public.desactivaciones_usuarios (desactivacion_id, usuario_id, resultado)
      select p_id, p.id, lo_que_paso from public.perfiles p where p.id = quien;
    end loop;
  end if;

  return query
    select f.usuario_id, p.nombre, f.resultado
    from public.desactivaciones_usuarios f join public.perfiles p on p.id = f.usuario_id
    where f.desactivacion_id = p_id
    order by p.nombre, f.usuario_id;
end;
$$;
comment on function public.control_desactivar_en_bloque is
  'Solo admin: desactiva hasta 100 licencias de quien sigue sin usar la app. Cada persona va por separado; repetirla no hace nada.';

create function public.control_deshacer_baja(p_id uuid)
returns table (id uuid, nombre text, resultado text)
language plpgsql
security definer
set search_path = ''
set lock_timeout = '2s'
as $$
#variable_conflict use_column
declare
  el_motivo text;
  f record;
begin
  perform public.solo_admin();
  select d.motivo into el_motivo from public.desactivaciones d where d.id = p_id;
  if not found then
    raise exception 'Esa desactivación no existe' using errcode = 'PT404';
  end if;
  for f in
    select u.usuario_id, p.nombre, u.reactivada_en
    from public.desactivaciones_usuarios u join public.perfiles p on p.id = u.usuario_id
    where u.desactivacion_id = p_id and u.resultado = 'desactivada'
    order by u.usuario_id
    for update of u
  loop
    id := f.usuario_id;
    nombre := f.nombre;
    resultado := 'reactivada';
    if f.reactivada_en is null then
      begin
        -- Solo si sigue como la dejó el lote: lo que hiciera después un administrador manda.
        update public.licencias l set estado = 'activa', motivo_desactivacion = null
        where l.usuario_id = f.usuario_id and l.estado = 'desactivada' and l.causa = 'sin_uso' and l.motivo_desactivacion = el_motivo;
        if found then
          update public.desactivaciones_usuarios u set reactivada_en = now()
          where u.desactivacion_id = p_id and u.usuario_id = f.usuario_id;
        else
          resultado := 'cambiada';
        end if;
      exception when others then
        resultado := 'error';
      end;
    end if;
    return next;
  end loop;
end;
$$;
comment on function public.control_deshacer_baja is 'Solo admin: reactiva a quienes desactivó ese lote y siguen igual.';

create function public.control_bajas()
returns table (id uuid, creada_en timestamptz, correo text, criterio text, motivo text, desactivadas bigint, reactivadas bigint)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  perform public.solo_admin();
  return query
    select d.id, date_trunc('second', d.creada_en), d.correo, d.criterio, d.motivo, n.desactivadas, n.reactivadas
    from public.desactivaciones d
    cross join lateral (
      select count(*) filter (where u.resultado = 'desactivada') as desactivadas, count(u.reactivada_en) as reactivadas
      from public.desactivaciones_usuarios u where u.desactivacion_id = d.id
    ) n
    order by d.creada_en desc, d.id
    limit 10;
end;
$$;
comment on function public.control_bajas is 'Solo admin: las 10 últimas desactivaciones en bloque, para poder deshacerlas.';

revoke execute on function public.comprobar_baja from public, anon, authenticated;
revoke execute on function public.control_vista_previa_baja, public.control_desactivar_en_bloque, public.control_deshacer_baja,
  public.control_bajas from public, anon;
grant execute on function public.control_vista_previa_baja, public.control_desactivar_en_bloque, public.control_deshacer_baja,
  public.control_bajas to authenticated;
