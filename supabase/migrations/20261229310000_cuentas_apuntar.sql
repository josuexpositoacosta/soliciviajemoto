-- En qué teléfono está cada sesión, y las cuentas de conductor que trabajan desde más de uno (8K1).
--
-- Solo se apunta: ninguna llamada cambia de respuesta, se rechaza ni falla por esto, y al teléfono no baja nada. Se mira al ponerse disponible y al
-- mandar una oferta nueva, no en cada posición ni en cada consulta. Abrir la app, pagar o pedir ayuda no es trabajar.
set local lock_timeout = '5s';

create or replace function pg_temp.cambiar(f regprocedure, viejo text, nuevo text) returns void language plpgsql as $$
declare
  cuerpo text := pg_get_functiondef(f);
begin
  if length(cuerpo) - length(replace(cuerpo, viejo, '')) <> length(viejo) then
    raise exception '% no es la esperada', f;
  end if;
  execute replace(cuerpo, viejo, nuevo);
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------------------------

create table privado.sesiones_telefono (
  -- El session_id del token: el mismo al renovarlo, otro al volver a entrar.
  sesion         uuid primary key,
  usuario_id     uuid not null references public.perfiles (id) on delete cascade,
  -- Sin clave foránea: así borrar un teléfono viejo no tiene que repasar esta tabla.
  dispositivo_id uuid,
  abierta_en     timestamptz not null default now(),
  trabajo_en     timestamptz
);
comment on table privado.sesiones_telefono is
  'Con qué teléfono se registró cada sesión de un conductor y cuándo trabajó por última vez. Solo la escribe el servidor. Se borra a los «lim_cuentas_dias» sin usarse.';
create index sesiones_telefono_usuario on privado.sesiones_telefono (usuario_id);

create table privado.cuentas_varios_telefonos (
  usuario_id uuid not null references public.perfiles (id) on delete cascade,
  dia        date not null,
  veces      integer not null default 1 check (veces > 0),
  ultima_en  timestamptz not null default now(),
  primary key (usuario_id, dia)
);
comment on table privado.cuentas_varios_telefonos is
  'Qué cuentas trabajaron desde más de un teléfono, cuántas veces cada día (de Cuba) y la última. Solo es un apunte: no cambia nada a nadie. Se borra a los «lim_cuentas_dias».';

alter table privado.sesiones_telefono enable row level security;
alter table privado.cuentas_varios_telefonos enable row level security;
revoke all on privado.sesiones_telefono, privado.cuentas_varios_telefonos from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Apuntar
-- ---------------------------------------------------------------------------------------------

-- Al abrir la app. Si ya estaba con ese teléfono, no escribe.
create function privado.apuntar_sesion(p_usuario uuid, p_dispositivo uuid)
returns void
language plpgsql
security definer
set search_path = ''
set lock_timeout = '100ms'
as $$
begin
  insert into privado.sesiones_telefono as s (sesion, usuario_id, dispositivo_id)
  select (auth.jwt() ->> 'session_id')::uuid, p.id, p_dispositivo
  from public.perfiles p where p.id = p_usuario and p.rol = 'conductor' and auth.jwt() ->> 'session_id' is not null
  on conflict (sesion) do update set dispositivo_id = excluded.dispositivo_id where s.dispositivo_id is distinct from excluded.dispositivo_id;
exception when others then
  -- Es solo un apunte: abrir la app no puede fallar por él.
  raise log 'apuntar_sesion: %', sqlerrm;
end;
$$;

-- Al trabajar. Es un caso volver a un teléfono después de haber trabajado en otro: reinstalar, volver a entrar o cambiar de teléfono no tiene vuelta.
create function privado.apuntar_trabajo() returns trigger
language plpgsql
security definer
set search_path = ''
set lock_timeout = '100ms'
as $$
declare
  yo uuid;
  la_sesion uuid;
  mia record;
  el_suyo uuid;
begin
  yo := auth.uid();
  la_sesion := (auth.jwt() ->> 'session_id')::uuid;
  if la_sesion is null or yo is null or tg_table_name = 'perfiles' and new.id <> yo then
    return null;
  end if;
  insert into privado.sesiones_telefono (sesion, usuario_id) values (la_sesion, yo) on conflict do nothing;
  select * into mia from privado.sesiones_telefono s where s.sesion = la_sesion for update;
  select l.dispositivo_id into el_suyo from public.licencias l where l.usuario_id = yo;

  if exists (
       select 1 from privado.sesiones_telefono o
       where o.usuario_id = yo and o.sesion <> la_sesion
         and case when o.dispositivo_id is not distinct from mia.dispositivo_id then o.trabajo_en > mia.trabajo_en
                  -- El de su licencia es el suyo: volver a él no es un caso.
                  else mia.dispositivo_id is distinct from el_suyo and o.trabajo_en > (
                    select max(x.trabajo_en) from privado.sesiones_telefono x
                    where x.usuario_id = yo and (x.sesion = la_sesion or x.dispositivo_id = mia.dispositivo_id)) end)
     -- Recién pasada a otro teléfono desde control, el de antes puede tardar en enterarse.
     and not exists (select 1 from public.licencias_cambios c where c.usuario_id = yo and c.cambios ? 'telefono' and c.en > now() - interval '24 hours') then
    insert into privado.cuentas_varios_telefonos as v (usuario_id, dia) values (yo, (now() at time zone 'America/Havana')::date)
    on conflict (usuario_id, dia) do update set veces = v.veces + 1, ultima_en = now();
  end if;

  update privado.sesiones_telefono s set trabajo_en = now() where s.sesion = la_sesion;
  return null;
exception when others then
  -- Es solo un apunte: trabajar no puede fallar por él.
  raise log 'apuntar_trabajo: %', sqlerrm;
  return null;
end;
$$;

create trigger ofertas_apuntar_trabajo after insert on public.ofertas
for each row execute function privado.apuntar_trabajo();
create trigger perfiles_apuntar_trabajo after update of disponible on public.perfiles
for each row when (new.disponible and not old.disponible and new.rol = 'conductor') execute function privado.apuntar_trabajo();

select pg_temp.cambiar('public.registrar_inicio(text, text, text)', 'return disp;', $n$perform privado.apuntar_sesion(yo, disp);
  return disp;$n$);

-- ---------------------------------------------------------------------------------------------
-- Cuánto se guarda
-- ---------------------------------------------------------------------------------------------

insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('limpieza', 25, 'lim_cuentas_dias', 'numero', 30, 365, '90', 'Viajes y uso', 'días', 'día', 'Cuentas usadas en varios teléfonos',
   'Pasado el plazo dejan de salir en la lista. A la cuenta no le cambia nada.');
select pg_temp.cambiar('privado.reglas_limpieza()', $v$(32, 'lim_borradores_dias', true,$v$,
  $n$(41, 'lim_cuentas_dias', true, 'privado.cuentas_varios_telefonos', 'delete from privado.cuentas_varios_telefonos x',
     $r$x.dia < ($1 at time zone 'America/Havana')::date$r$),
    (42, 'lim_cuentas_dias', false, 'privado.sesiones_telefono', 'delete from privado.sesiones_telefono x', 'greatest(x.abierta_en, x.trabajo_en) < $1'),
    (32, 'lim_borradores_dias', true,$n$);
select pg_temp.cambiar('privado.olvidar_lo_demas(integer)', $v$'lim_novedades_dias', $v$, $n$'lim_novedades_dias', 'lim_cuentas_dias', $n$);

-- ---------------------------------------------------------------------------------------------
-- Control
-- ---------------------------------------------------------------------------------------------

create function public.control_varios_telefonos(p_tras jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and (pg_input_is_valid(p_tras ->> 'en', 'timestamptz') and pg_input_is_valid(p_tras ->> 'id', 'uuid')) is not true then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;
  return (
    with casos as materialized (
      select v.usuario_id as id, sum(v.veces) as veces, count(*) as dias, min(v.dia) as primera, max(v.ultima_en) as ultima
      from privado.cuentas_varios_telefonos v group by v.usuario_id
    ),
    pagina as materialized (
      select c.*, row_number() over (order by c.ultima desc, c.id desc) as fila from casos c
      where p_tras is null or (c.ultima, c.id) < ((p_tras ->> 'en')::timestamptz, (p_tras ->> 'id')::uuid)
      order by c.ultima desc, c.id desc limit 21
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'resumen', case when p_tras is null then (
        select jsonb_build_object('cuentas', count(*), 'semana', count(*) filter (where c.ultima > now() - interval '7 days'),
          'veces', coalesce(sum(c.veces), 0), 'guarda_dias', privado.valores_funcion('limpieza') -> 'lim_cuentas_dias') from casos c) end,
      'filas', coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'nombre', p.nombre, 'telefono', p.telefono, 'veces', z.veces, 'dias', z.dias,
          'primera', z.primera, 'ultima', date_trunc('second', z.ultima)) order by z.fila) filter (where z.fila <= 20), '[]'),
      'tras', case when count(*) > 20 then (select jsonb_build_object('en', u.ultima, 'id', u.id) from pagina u where u.fila = 20) end))
    from pagina z join public.perfiles p on p.id = z.id);
end;
$$;
comment on function public.control_varios_telefonos is
  'Solo admin: las cuentas que trabajaron desde más de un teléfono, la más reciente primero y de 20 en 20. En la primera página, el resumen. No cambia nada.';

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se cambian conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.apuntar_sesion, privado.apuntar_trabajo from public, anon, authenticated;
revoke execute on function public.control_varios_telefonos from public, anon;
grant execute on function public.control_varios_telefonos to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
