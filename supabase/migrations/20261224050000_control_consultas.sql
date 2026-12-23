-- La app de control: resumen, conductores, ficha y cambios de una licencia (S2). Contrato: docs/15-control-cobro-y-ayuda.md.
--
-- Todo comprueba aquí que quien llama es administrador. Lo que baja va por páginas, sin lo vacío y con la hora sin milésimas.

-- ---------------------------------------------------------------------------------------------
-- Quién cambió cada licencia y cuándo
-- ---------------------------------------------------------------------------------------------

create table public.licencias_cambios (
  id         bigint generated always as identity primary key,
  usuario_id uuid not null references public.perfiles (id) on delete cascade,
  -- Vacío: fue el servidor.
  quien      uuid references auth.users (id) on delete set null,
  correo     text,
  en         timestamptz not null default now(),
  -- {"estado": [antes, después], …}
  cambios    jsonb not null
);
comment on table public.licencias_cambios is 'Cada cambio de una licencia. Lo escribe el servidor y sale en control_ficha().';
create index licencias_cambios_usuario on public.licencias_cambios (usuario_id, id desc);
alter table public.licencias_cambios enable row level security;
revoke all on public.licencias_cambios from anon, authenticated;

-- En la tabla y no en las funciones: así queda también lo que se escriba directamente y lo que alarga el servidor.
create function public.apuntar_cambio_licencia() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  lo_que_cambia jsonb;
begin
  -- Que un cliente cambie de teléfono, o que alguien entre por primera vez como conductor, no es un cambio de su licencia.
  if yo = new.usuario_id and old.conductor_desde is null then
    return null;
  end if;
  select jsonb_object_agg(v.clave, jsonb_build_array(v.antes, v.despues)) into lo_que_cambia
  from (values
    ('estado', to_jsonb(old.estado), to_jsonb(new.estado)),
    ('causa', to_jsonb(old.causa), to_jsonb(new.causa)),
    ('motivo', to_jsonb(old.motivo_desactivacion), to_jsonb(new.motivo_desactivacion)),
    ('tipo', to_jsonb(old.tipo), to_jsonb(new.tipo)),
    ('hasta', to_jsonb(date_trunc('second', old.hasta)), to_jsonb(date_trunc('second', new.hasta))),
    ('sin_prueba', to_jsonb(old.sin_prueba), to_jsonb(new.sin_prueba))
  ) v(clave, antes, despues)
  where v.antes is distinct from v.despues;
  if old.dispositivo_id is distinct from new.dispositivo_id then
    lo_que_cambia := coalesce(lo_que_cambia, '{}') || jsonb_build_object('telefono', jsonb_build_array(
      (select coalesce(d.modelo, '?') from public.dispositivos d where d.id = old.dispositivo_id),
      (select coalesce(d.modelo, '?') from public.dispositivos d where d.id = new.dispositivo_id)));
  end if;
  -- Al borrar una cuenta, sus teléfonos se sueltan cuando el perfil ya no está: no hay nada que apuntar.
  insert into public.licencias_cambios (usuario_id, quien, correo, cambios)
  select p.id, yo, auth.jwt() ->> 'email', lo_que_cambia
  from public.perfiles p where p.id = new.usuario_id and lo_que_cambia is not null;
  return null;
end;
$$;

create trigger licencias_apuntar_cambio
after update on public.licencias
for each row execute function public.apuntar_cambio_licencia();

create function public.no_pausarse() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.usuario_id = auth.uid() and public.es_admin() then
    raise exception 'No puedes pausar tu propia cuenta' using errcode = 'invalid_parameter_value';
  end if;
  return new;
end;
$$;

create trigger licencias_no_pausarse
before update of estado on public.licencias
for each row when (new.estado = 'desactivada' and old.estado <> 'desactivada')
execute function public.no_pausarse();

revoke execute on function public.apuntar_cambio_licencia, public.no_pausarse from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Piezas internas. Las que no llevan «set search_path» es para que se integren en la consulta: se miran por cada persona
-- ---------------------------------------------------------------------------------------------

-- Última señal de vida: abrir la app, cualquier evento o la posición que manda un conductor disponible.
create function public.ultimo_uso(p_usuario uuid)
returns timestamptz
language sql
stable
as $$
  select greatest(
    (select max(d.ultimo_acceso) from public.dispositivos d where d.usuario_id = p_usuario),
    (select max(e.momento) from public.eventos_uso e where e.usuario_id = p_usuario),
    (select p.ubicacion_en from public.perfiles p where p.id = p_usuario));
$$;

-- El conductor, con la misma cuenta que mi_uso(). El cliente, sus viajes acordados y sus llamadas (una al día por conductor).
create function public.uso_de(p_usuario uuid, p_rol public.rol_usuario, p_desde timestamptz, p_hasta timestamptz)
returns table (viajes bigint, llamadas bigint)
language sql
stable
as $$
  select count(*) filter (where x.viaje), count(*) filter (where not x.viaje)
  from (
    select u.viaje from public.uso_conductor(p_usuario, p_desde, p_hasta) u where p_rol = 'conductor'
    union all
    select true from public.solicitudes s
    where p_rol = 'cliente' and s.cliente_id = p_usuario and s.estado in ('asignada', 'completada')
      and s.recogida_en >= p_desde and s.recogida_en < p_hasta
    union all
    select false from public.contactos c
    where p_rol = 'cliente' and c.cliente_id = p_usuario and c.en >= p_desde and c.en < p_hasta
  ) x;
$$;

create function public.estado_visible(p_rol public.rol_usuario, p_tipo public.tipo_licencia, p_causa text)
returns text
language sql
immutable
as $$
  select case when p_tipo is null then 'sin_licencia' when p_causa is not null then 'pausa' when p_rol = 'cliente' then 'gratis'
              when p_tipo = 'suscripcion' then 'pagando' else 'prueba' end;
$$;

-- Por qué no se le puede desactivar en bloque por no usarla; vacío si se puede.
create function public.impedimento_de_baja(p_usuario uuid, p_criterio text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p.id is null then 'no_existe'
    when p.id = auth.uid() then 'yo'
    when exists (select 1 from auth.users u where u.id = p.id and u.raw_app_meta_data ->> 'rol' = 'admin') then 'admin'
    when l.id is null then 'sin_licencia'
    when l.estado = 'desactivada' then 'ya_desactivada'
    -- Uno de hace más de 12 h quedó olvidado, como en el resto de la app.
    when exists (
      select 1 from public.solicitudes s
      where p.id in (s.cliente_id, s.conductor_id) and s.estado = 'asignada' and s.recogida_en > now() - interval '12 hours'
    ) then 'con_viaje'
    when l.tipo = 'suscripcion' and l.hasta > now() then 'suscripcion'
    when p.creado_en > now() - interval '7 days' then 'reciente'
    when p_criterio = 'nunca' and x.uso is not null
      or coalesce(x.uso, p.creado_en) > now() - make_interval(days => case p_criterio when 'sin30' then 30 else 7 end) then 'usada'
  end
  from (select p_usuario as id) q
  left join public.perfiles p on p.id = q.id
  left join public.licencias l on l.usuario_id = p.id
  left join lateral (select public.ultimo_uso(p.id) as uso) x on true;
$$;

create function public.solo_admin() returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.es_admin() then
    raise exception 'Solo para administradores' using errcode = 'insufficient_privilege';
  end if;
end;
$$;

-- vence y para, solo si hay fecha de cobro. cambiada_en es lo que hay que devolver al cambiarla.
create function public.licencia_para_control(p_usuario uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'estado', public.estado_visible(p.rol, l.tipo, s.causa),
    'causa', s.causa,
    'motivo', case when l.estado = 'desactivada' then l.motivo_desactivacion end,
    'vence', case when p.rol = 'conductor' and a.cobro_desde is not null then date_trunc('second', z.vence) end,
    'para', case when p.rol = 'conductor' and a.cobro_desde is not null then date_trunc('second', z.pausa) end,
    'sin_prueba', nullif(l.sin_prueba, false),
    'telefono', l.dispositivo_id,
    'cambiada_en', l.actualizado_en))
  from public.licencias l
  join public.perfiles p on p.id = l.usuario_id
  cross join public.ajustes a
  cross join lateral public.plazo_licencia(l, a) z
  cross join lateral public.situacion_licencia(l.usuario_id) s
  where l.usuario_id = p_usuario;
$$;

revoke execute on function public.ultimo_uso, public.uso_de, public.estado_visible, public.impedimento_de_baja, public.solo_admin,
  public.licencia_para_control from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Resumen
-- ---------------------------------------------------------------------------------------------

create function public.control_resumen()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  hoy timestamptz := date_trunc('day', now() at time zone 'America/Havana') at time zone 'America/Havana';
  mes timestamptz := date_trunc('month', now() at time zone 'America/Havana') at time zone 'America/Havana';
  manana timestamptz := (date_trunc('day', now() at time zone 'America/Havana') + interval '1 day') at time zone 'America/Havana';
begin
  perform public.solo_admin();
  return (
    with personas as materialized (
      select p.rol, public.ultimo_uso(p.id) as uso, s.causa, d.version_app
      from public.perfiles p
      left join public.licencias l on l.usuario_id = p.id
      left join public.dispositivos d on d.id = l.dispositivo_id
      left join lateral public.situacion_licencia(p.id) s on true
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'gratis', coalesce(a.cobro_desde > now(), true),
      'cobro_desde', a.cobro_desde,
      'por_revisar', (select count(*) from public.revisiones r where r.resuelta_en is null),
      'activos', (
        select jsonb_object_agg(x.rol, jsonb_build_object('hoy', x.hoy, 'semana', x.semana, 'total', x.total))
        from (
          select p.rol, count(*) filter (where p.uso >= hoy) as hoy,
                 count(*) filter (where p.uso > now() - interval '7 days') as semana, count(*) as total
          from personas p group by p.rol
        ) x),
      'pausa', (
        select jsonb_object_agg(x.rol, x.causas)
        from (
          select c.rol, jsonb_object_agg(c.causa, c.n) as causas
          from (select p.rol, p.causa, count(*) as n from personas p where p.causa is not null group by p.rol, p.causa) c
          group by c.rol
        ) x),
      'hoy', (select to_jsonb(x) from (select
        (select count(*) from public.solicitudes s where s.creada_en >= hoy) as pedidos,
        (select count(*) from public.solicitudes s
         where s.estado in ('asignada', 'completada') and s.recogida_en >= hoy and s.recogida_en < manana) as viajes) x),
      'mes', (select to_jsonb(x) from (select
        (select count(*) from public.solicitudes s where s.creada_en >= mes) as pedidos,
        (select count(*) from public.solicitudes s
         where s.estado in ('asignada', 'completada') and s.recogida_en >= mes and s.recogida_en < manana) as viajes) x),
      'versiones', (
        select coalesce(jsonb_agg(jsonb_strip_nulls(to_jsonb(x)) order by x.personas desc, x.version), '[]')
        from (
          select p.version_app as version, count(*) as personas from personas p
          group by p.version_app order by count(*) desc, p.version_app limit 10
        ) x)))
    from public.ajustes a);
end;
$$;
comment on function public.control_resumen is 'Solo admin: los números de la primera pantalla. Los días son los de Cuba.';

-- ---------------------------------------------------------------------------------------------
-- La lista, con filtros y de 20 en 20
-- ---------------------------------------------------------------------------------------------

-- p_filtros, todos opcionales y a la vez: rol («conductor» si no se dice, «cliente» o «todos»), texto (nombre, teléfono o chapa),
-- estado, causa, ciudad, tipo, uso, version ("" = desconocida), dias (periodo en que se cuentan viajes y llamadas, 30 si no se
-- dice), min_viajes y min_llamadas. p_orden: ultimo_uso, ultimo_uso_asc, uso, uso_asc o nombre.
create function public.control_conductores(
  p_filtros jsonb default '{}',
  p_orden   text default 'ultimo_uso',
  p_pagina  integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  -- Un filtro vacío es como no ponerlo.
  f jsonb := jsonb_strip_nulls(coalesce(p_filtros, '{}'));
  el_rol text := coalesce(f ->> 'rol', 'conductor');
  texto text := nullif(btrim(left(f ->> 'texto', 80)), '');
  patron text;
  cifras text;
  la_chapa text;
  la_ciudad text := public.nombre_normal(nullif(btrim(left(f ->> 'ciudad', 120)), ''));
  el_uso text := f ->> 'uso';
  sin_usar boolean := coalesce(f ->> 'uso' in ('sin7', 'sin30', 'nunca'), false);
  hoy timestamptz := date_trunc('day', now() at time zone 'America/Havana') at time zone 'America/Havana';
  dias integer;
  min_viajes integer;
  min_llamadas integer;
  contar_todos boolean;
begin
  perform public.solo_admin();
  if jsonb_typeof(f) <> 'object' or exists (
       select 1 from jsonb_object_keys(f) k where k <> all (array['rol', 'texto', 'estado', 'causa', 'ciudad', 'tipo', 'uso',
         'version', 'dias', 'min_viajes', 'min_llamadas']))
     or el_rol not in ('conductor', 'cliente', 'todos')
     or f ->> 'estado' not in ('prueba', 'pagando', 'pausa', 'gratis', 'sin_licencia')
     or f ->> 'causa' not in ('sin_pagar', 'numero_repetido', 'sin_uso', 'bloqueado', 'version')
     or el_uso not in ('hoy', 'usan7', 'usan30', 'sin7', 'sin30', 'nunca')
     or f ->> 'dias' !~ '^\d{1,4}$' or f ->> 'min_viajes' !~ '^\d{1,6}$' or f ->> 'min_llamadas' !~ '^\d{1,6}$'
     or p_orden is null or p_orden not in ('ultimo_uso', 'ultimo_uso_asc', 'uso', 'uso_asc', 'nombre') then
    raise exception 'Ese filtro o ese orden no existe' using errcode = 'invalid_parameter_value';
  end if;
  dias := least(greatest(coalesce((f ->> 'dias')::integer, 30), 1), 365);
  min_viajes := coalesce((f ->> 'min_viajes')::integer, 0);
  min_llamadas := coalesce((f ->> 'min_llamadas')::integer, 0);
  -- Contar a todos es lo caro: solo si hace falta para elegir u ordenar. Si no, a los 20 de la página.
  contar_todos := min_viajes > 0 or min_llamadas > 0 or p_orden in ('uso', 'uso_asc');
  if texto is not null then
    -- Sin comodines: lo que escriba se busca tal cual.
    patron := '%' || regexp_replace(public.nombre_normal(texto), '([\\%_])', '\\\1', 'g') || '%';
    cifras := case when texto ~ '^[-+0-9 ().]+$' then public.telefono_normal(texto) end;
    cifras := case when char_length(cifras) >= 3 then cifras end;
    la_chapa := public.chapa_normal(texto);
    la_chapa := case when char_length(la_chapa) >= 3 then la_chapa end;
  end if;

  return (
    with personas as (
      select p.id, p.nombre, p.telefono, p.ciudad, p.rol, p.creado_en, v.tipo, v.chapa, d.version_app, s.causa, l.hasta,
             public.estado_visible(p.rol, l.tipo, s.causa) as estado, coalesce(l.estado = 'desactivada', false) as desactivada,
             public.ultimo_uso(p.id) as visto
      from public.perfiles p
      left join public.vehiculos v on v.conductor_id = p.id and p.rol = 'conductor'
      left join public.licencias l on l.usuario_id = p.id
      left join public.dispositivos d on d.id = l.dispositivo_id
      left join lateral public.situacion_licencia(p.id) s on true
      where (el_rol = 'todos' or p.rol::text = el_rol)
        and (texto is null or public.nombre_normal(p.nombre) like patron
             or public.telefono_normal(p.telefono) like '%' || cifras || '%'
             or public.chapa_normal(v.chapa) like '%' || la_chapa || '%')
        and (la_ciudad is null or starts_with(public.nombre_normal(p.ciudad), la_ciudad))
        and (not f ? 'tipo' or v.tipo::text = f ->> 'tipo')
        and (not f ? 'causa' or s.causa = f ->> 'causa')
        and (not f ? 'version' or coalesce(d.version_app, '') = coalesce(f ->> 'version', ''))
    ), pagina as (
      select x.*, row_number() over (order by
          -- Al buscar quién no la usa, los ya desactivados al final: arriba, lo que falta por decidir.
          sin_usar and x.desactivada,
          case when p_orden = 'uso' then u.viajes + u.llamadas end desc,
          case when p_orden = 'uso_asc' then u.viajes + u.llamadas end,
          case when p_orden = 'ultimo_uso' then x.visto end desc nulls last,
          case when p_orden = 'ultimo_uso_asc' then coalesce(x.visto, x.creado_en) end,
          public.nombre_normal(x.nombre), x.id) as orden
      from personas x
      left join lateral public.uso_de(x.id, x.rol, now() - make_interval(days => dias), now()) u on contar_todos
      where (not f ? 'estado' or x.estado = f ->> 'estado')
        and (min_viajes = 0 or u.viajes >= min_viajes)
        and (min_llamadas = 0 or u.llamadas >= min_llamadas)
        and case el_uso
          when 'hoy' then x.visto >= hoy
          when 'usan7' then x.visto > now() - interval '7 days'
          when 'usan30' then x.visto > now() - interval '30 days'
          when 'sin7' then coalesce(x.visto, x.creado_en) <= now() - interval '7 days'
          when 'sin30' then coalesce(x.visto, x.creado_en) <= now() - interval '30 days'
          when 'nunca' then x.visto is null and x.creado_en <= now() - interval '7 days'
          else true end
      -- Una de más, para saber si hay otra página.
      order by orden offset greatest(coalesce(p_pagina, 0), 0)::bigint * 20 limit 21
    )
    select jsonb_build_object(
      'mas', count(*) > 20,
      'filas', coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
          'id', x.id, 'nombre', x.nombre, 'telefono', x.telefono, 'chapa', x.chapa, 'tipo', x.tipo, 'ciudad', x.ciudad,
          'cliente', nullif(x.rol = 'cliente', false), 'estado', x.estado, 'causa', x.causa, 'version', x.version_app,
          'ultimo_uso', date_trunc('second', x.visto),
          'creado_en', case when x.visto is null then date_trunc('second', x.creado_en) end,
          'viajes', u.viajes, 'llamadas', u.llamadas,
          'impedimento', case when sin_usar then public.impedimento_de_baja(x.id, el_uso) end
        )) order by x.orden) filter (where x.fila <= 20), '[]'))
    from (select g.*, row_number() over (order by g.orden) as fila from pagina g) x
    left join lateral public.uso_de(x.id, x.rol, now() - make_interval(days => dias), now()) u on x.fila <= 20);
end;
$$;
comment on function public.control_conductores is
  'Solo admin: conductores (o clientes) con filtros y orden, de 20 en 20, con sus viajes y llamadas del periodo.';

-- ---------------------------------------------------------------------------------------------
-- La ficha de una persona
-- ---------------------------------------------------------------------------------------------

create function public.control_ficha(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  el_rol public.rol_usuario;
  empieza timestamptz := date_trunc('month', now() at time zone 'America/Havana') at time zone 'America/Havana' - interval '5 months';
begin
  perform public.solo_admin();
  select p.rol into el_rol from public.perfiles p where p.id = p_id;
  if not found then
    raise exception 'Esa cuenta ya no existe' using errcode = 'PT404';
  end if;
  return (
    with hechos as materialized (
      select 'viajes' as que, s.recogida_en at time zone 'America/Havana' as en from public.solicitudes s
      where case when el_rol = 'conductor' then s.conductor_id = p_id else s.cliente_id = p_id end
        and s.estado in ('asignada', 'completada') and s.recogida_en >= empieza and s.recogida_en <= now()
      union all
      select 'ofertas', o.creada_en at time zone 'America/Havana' from public.ofertas o
      where el_rol = 'conductor' and o.conductor_id = p_id and o.creada_en >= empieza
      union all
      select 'pedidos', s.creada_en at time zone 'America/Havana' from public.solicitudes s
      where el_rol = 'cliente' and s.cliente_id = p_id and s.creada_en >= empieza
      union all
      select 'llamadas', c.dia::timestamp from public.contactos c
      where case when el_rol = 'conductor' then c.conductor_id = p_id else c.cliente_id = p_id end and c.en >= empieza
    ), cuentas as (
      select g.cada, date_trunc(g.cada, h.en)::date as desde,
             nullif(count(*) filter (where h.que = 'viajes'), 0) as viajes,
             nullif(count(*) filter (where h.que = 'ofertas'), 0) as ofertas,
             nullif(count(*) filter (where h.que = 'pedidos'), 0) as pedidos,
             nullif(count(*) filter (where h.que = 'llamadas'), 0) as llamadas
      from hechos h cross join (values ('week'), ('month')) g(cada)
      where g.cada = 'month' or h.en >= date_trunc('week', now() at time zone 'America/Havana') - interval '7 weeks'
      group by g.cada, 2
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'id', p.id, 'nombre', p.nombre, 'rol', p.rol, 'email', p.email, 'telefono', p.telefono, 'ciudad', p.ciudad,
      'creado_en', date_trunc('second', p.creado_en),
      'ultimo_uso', date_trunc('second', public.ultimo_uso(p.id)),
      'yo', nullif(p.id = auth.uid(), false),
      'vehiculo', (select jsonb_build_object('tipo', v.tipo, 'marca', v.marca, 'chapa', v.chapa, 'color', v.color, 'plazas', v.plazas)
                   from public.vehiculos v where v.conductor_id = p.id and p.rol = 'conductor'),
      'licencia', public.licencia_para_control(p.id),
      'telefonos', (
        select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'modelo', t.modelo, 'version', t.version_app,
                 'ultimo_uso', date_trunc('second', t.ultimo_acceso)) order by t.ultimo_acceso desc, t.id), '[]')
        from (select * from public.dispositivos d where d.usuario_id = p.id order by d.ultimo_acceso desc, d.id limit 5) t),
      'semanas', (select coalesce(jsonb_agg(to_jsonb(c) - 'cada' order by c.desde desc), '[]') from cuentas c where c.cada = 'week'),
      'meses', (select coalesce(jsonb_agg(to_jsonb(c) - 'cada' order by c.desde desc), '[]') from cuentas c where c.cada = 'month'),
      'revisiones', (
        select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'tipo', r.tipo, 'creada_en', date_trunc('second', r.creada_en),
                 'decision', r.decision, 'resuelta_en', date_trunc('second', r.resuelta_en), 'nota', r.nota)
                 order by r.creada_en desc, r.id), '[]')
        from (select * from public.revisiones x where x.usuario_id = p.id order by x.creada_en desc, x.id limit 10) r))
      -- Aparte: en los cambios, el hueco de «antes» o «después» vacío dice algo y no se quita.
      ) || jsonb_build_object('cambios', (
        select coalesce(jsonb_agg(jsonb_build_object('en', date_trunc('second', c.en), 'cambios', c.cambios,
                 'por', case when c.quien = p.id then 'usuario' else coalesce(c.correo, 'servidor') end) order by c.id desc), '[]')
        from (select * from public.licencias_cambios x where x.usuario_id = p.id order by x.id desc limit 20) c))
    from public.perfiles p where p.id = p_id);
end;
$$;
comment on function public.control_ficha is
  'Solo admin: todo lo de una persona, conductor o cliente, con 8 semanas, 6 meses y los 20 últimos cambios de su licencia.';

-- ---------------------------------------------------------------------------------------------
-- Cambiar una licencia
-- ---------------------------------------------------------------------------------------------

-- p_cambiada_en: lo que decía la ficha. Si ya no coincide, alguien la cambió o la orden anterior sí llegó: repetirla tras un corte
-- no alarga dos veces.
create function public.licencia_a_cambiar(p_id uuid, p_cambiada_en timestamptz)
returns public.licencias
language plpgsql
security definer
set search_path = ''
as $$
declare
  lic public.licencias;
begin
  perform public.solo_admin();
  select * into lic from public.licencias l where l.usuario_id = p_id for update;
  if not found then
    raise exception 'Esa cuenta no tiene licencia' using errcode = 'PT404';
  end if;
  if lic.actualizado_en is distinct from p_cambiada_en then
    raise exception 'Cambió mientras la mirabas: vuelve a abrir la ficha' using errcode = 'PT409';
  end if;
  return lic;
end;
$$;

create function public.control_activar(p_id uuid, p_cambiada_en timestamptz)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.licencia_a_cambiar(p_id, p_cambiada_en);
  update public.licencias l set estado = 'activa', motivo_desactivacion = null where l.usuario_id = p_id;
  return public.licencia_para_control(p_id);
end;
$$;
comment on function public.control_activar is 'Solo admin: quita la pausa que puso un administrador. Su plazo para pagar no cambia.';

create function public.control_pausar(p_id uuid, p_cambiada_en timestamptz, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  el_motivo text := btrim(coalesce(p_motivo, ''));
begin
  perform public.licencia_a_cambiar(p_id, p_cambiada_en);
  if char_length(el_motivo) not between 3 and 200 then
    raise exception 'El motivo debe tener entre 3 y 200 letras' using errcode = 'invalid_parameter_value';
  end if;
  update public.licencias l set estado = 'desactivada', causa = 'bloqueado', motivo_desactivacion = el_motivo where l.usuario_id = p_id;
  return public.licencia_para_control(p_id);
end;
$$;
comment on function public.control_pausar is 'Solo admin: pausa con un motivo, que la persona ve. No corta un viaje acordado.';

-- Desde su plazo de verdad, que puede ser posterior a «hasta»; si ya pasó, desde hoy.
create function public.control_alargar(p_id uuid, p_cambiada_en timestamptz, p_dias integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  lic public.licencias := public.licencia_a_cambiar(p_id, p_cambiada_en);
begin
  if p_dias is null or p_dias not between 1 and 365 then
    raise exception 'Entre 1 y 365 días' using errcode = 'invalid_parameter_value';
  end if;
  if lic.conductor_desde is null
     or not exists (select 1 from public.perfiles p where p.id = p_id and p.rol = 'conductor') then
    raise exception 'Solo los conductores tienen plazo' using errcode = 'invalid_parameter_value';
  end if;
  if (select a.cobro_desde is null from public.ajustes a) then
    raise exception 'Ahora es gratis para todos: no hay plazo que alargar' using errcode = 'PT409';
  end if;
  update public.licencias l set hasta = greatest(z.vence, now()) + make_interval(days => p_dias)
  from public.ajustes a cross join lateral public.plazo_licencia(lic, a) z
  where l.id = lic.id;
  return public.licencia_para_control(p_id);
end;
$$;
comment on function public.control_alargar is 'Solo admin: más días a un conductor, desde que vence o, si ya venció, desde hoy.';

create function public.control_telefono(p_id uuid, p_cambiada_en timestamptz, p_telefono uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.licencia_a_cambiar(p_id, p_cambiada_en);
  if p_telefono is not null and not exists (
    select 1 from public.dispositivos d where d.id = p_telefono and d.usuario_id = p_id
  ) then
    raise exception 'Ese teléfono no es de esta persona' using errcode = 'PT404';
  end if;
  update public.licencias l set dispositivo_id = p_telefono where l.usuario_id = p_id;
  return public.licencia_para_control(p_id);
end;
$$;
comment on function public.control_telefono is
  'Solo admin: pasa la licencia a otro de sus teléfonos o, sin decir cuál, la suelta para el próximo con el que entre.';

revoke execute on function public.licencia_a_cambiar from public, anon, authenticated;
revoke execute on function public.control_resumen, public.control_conductores, public.control_ficha, public.control_activar,
  public.control_pausar, public.control_alargar, public.control_telefono from public, anon;
grant execute on function public.control_resumen, public.control_conductores, public.control_ficha, public.control_activar,
  public.control_pausar, public.control_alargar, public.control_telefono to authenticated;
