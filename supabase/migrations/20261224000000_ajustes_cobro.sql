-- Ajustes que se cambian desde la app de control e inicio del cobro (G1). Reglas: docs/15-control-cobro-y-ayuda.md.
--
-- Con cobro_desde vacío o en el futuro nadie caduca. Desde ese día solo caducan los conductores: el nuevo, dias_prueba después de
-- entrar; el que ya estaba, dias_prueba después de cobro_desde. El cliente nunca caduca: solo un administrador lo bloquea.
-- Las licencias que ya contaban días dejan de hacerlo sin tocarlas: su fecha solo se mira cuando se cobra.

-- ---------------------------------------------------------------------------------------------
-- Ajustes: una sola fila, y cada cambio con quién y cuándo
-- ---------------------------------------------------------------------------------------------

create table public.ajustes (
  unica               boolean primary key default true check (unica),
  cobro_desde         timestamptz,
  dias_prueba         integer not null default 30 check (dias_prueba between 1 and 365),
  minimo_nuevo        integer not null default 5 check (minimo_nuevo between 0 and 1000),
  minimo_mes          integer not null default 5 check (minimo_mes between 0 and 1000),
  dias_margen         integer not null default 5 check (dias_margen between 0 and 60),
  dias_aviso          integer[] not null default '{7,3,1}'
    check (cardinality(dias_aviso) between 1 and 5 and array_position(dias_aviso, null) is null
           and 1 <= all (dias_aviso) and 30 >= all (dias_aviso)),
  dias_aviso_previo   integer not null default 15 check (dias_aviso_previo between 0 and 90),
  pago_automatico     boolean not null default false,
  comprobar_numero_sms boolean not null default false
);

comment on table public.ajustes is 'Una fila. Solo la cambia un administrador con control_cambiar_ajustes().';
comment on column public.ajustes.cobro_desde is 'Vacío = gratis para todos, sin cuenta atrás.';

insert into public.ajustes default values;

create table public.ajustes_cambios (
  id      bigint generated always as identity primary key,
  clave   text not null,
  antes   jsonb,
  despues jsonb,
  quien   uuid references auth.users (id) on delete set null,
  correo  text,
  en      timestamptz not null default now()
);

comment on table public.ajustes_cambios is 'Quién cambió cada ajuste y cuándo.';

alter table public.ajustes enable row level security;
alter table public.ajustes_cambios enable row level security;
revoke all on public.ajustes, public.ajustes_cambios from anon, authenticated;
grant select on public.ajustes, public.ajustes_cambios to authenticated;

create policy "admin ve los ajustes" on public.ajustes
  for select to authenticated using ((select public.es_admin()));
create policy "admin ve los cambios de ajustes" on public.ajustes_cambios
  for select to authenticated using ((select public.es_admin()));

-- ---------------------------------------------------------------------------------------------
-- Licencias: desde cuándo es conductor y por qué está desactivada
-- ---------------------------------------------------------------------------------------------

alter table public.licencias
  add column conductor_desde timestamptz,
  add column sin_prueba boolean not null default false,
  add column causa text check (causa in ('bloqueado', 'sin_uso'));

comment on column public.licencias.hasta is 'Hasta cuándo puede trabajar el conductor. Solo cuenta cuando se cobra (ajustes.cobro_desde).';
comment on column public.licencias.conductor_desde is 'La primera vez que entró como conductor: su prueba se da una sola vez.';
comment on column public.licencias.sin_prueba is 'No le toca la prueba automática.';
comment on column public.licencias.causa is 'Por qué está desactivada. Vacía si no lo está.';

update public.licencias l set conductor_desde = l.desde
from public.perfiles p where p.id = l.usuario_id and p.rol = 'conductor';
update public.licencias set causa = 'bloqueado' where estado = 'desactivada';
-- Los clientes solo se bloquean a mano: se quita el bloqueo que ponía el servidor solo.
update public.licencias l set estado = 'activa', causa = null, motivo_desactivacion = null
from public.perfiles p
where p.id = l.usuario_id and p.rol = 'cliente' and l.estado = 'desactivada'
  and l.motivo_desactivacion = 'Este teléfono ya tiene la licencia de otra cuenta';

-- Quien desactiva sin decir la causa (la app de control escribe directo) está bloqueando.
create function public.poner_causa() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.causa := case when new.estado = 'desactivada' then coalesce(new.causa, 'bloqueado') end;
  return new;
end;
$$;
revoke execute on function public.poner_causa from public, anon, authenticated;

create trigger licencias_causa
before insert or update on public.licencias
for each row execute function public.poner_causa();

-- ---------------------------------------------------------------------------------------------
-- El plazo del conductor y su situación: aquí están todas las reglas
-- ---------------------------------------------------------------------------------------------

-- vence: cuando tiene que haber pagado. pausa: cuando deja de recibir viajes (vence + margen; sin prueba no hay margen).
-- Estas dos van sin «security definer» ni «set search_path» para que se integren en la consulta que las usa: se miran por cada
-- conductor del mapa. Solo las llaman funciones del servidor que sí los llevan; nadie más tiene permiso.
create function public.plazo_licencia(l public.licencias, a public.ajustes)
returns table (vence timestamptz, pausa timestamptz)
language sql
stable
as $$
  select v.vence,
         v.vence + make_interval(days => case
           when l.sin_prueba and l.tipo = 'prueba' and not coalesce(e.ya_estaba, false) then 0 else a.dias_margen end)
  from (select coalesce(l.conductor_desde, l.desde) < a.cobro_desde as ya_estaba) e
  cross join lateral (
    select greatest(l.hasta, case when e.ya_estaba then
      a.cobro_desde + make_interval(days => case when l.sin_prueba then 0 else a.dias_prueba end) end) as vence
  ) v;
$$;

-- causa vacía = puede trabajar. vence y pausa, solo al conductor y desde que se le avisa (dias_aviso_previo antes de cobro_desde).
create function public.situacion_licencia(p_usuario uuid)
returns table (causa text, vence timestamptz, pausa timestamptz)
language sql
stable
as $$
  select case
           when l.estado = 'desactivada' then l.causa
           when p.rol = 'conductor' and a.cobro_desde <= now() and z.pausa <= now() then 'sin_pagar'
         end,
         case when d.avisado then z.vence end,
         case when d.avisado then z.pausa end
  from public.licencias l
  join public.perfiles p on p.id = l.usuario_id
  cross join public.ajustes a
  cross join lateral public.plazo_licencia(l, a) z
  cross join lateral (
    select p.rol = 'conductor' and a.cobro_desde - make_interval(days => a.dias_aviso_previo) <= now() as avisado
  ) d
  where l.usuario_id = p_usuario;
$$;

-- ¿Le toca pagar este mes? Se completa al contar el uso (G3).
create function public.llega_al_minimo(p_usuario uuid, p_vence timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select true $$;

create or replace function public.licencia_activa(p_usuario uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.situacion_licencia(p_usuario) s where s.causa is null);
$$;

comment on function public.licencia_activa is 'true si el usuario puede pedir, ofertar o salir en el mapa.';

-- Con columnas nuevas hay que crearla otra vez; las apps ya instaladas leen las de siempre.
drop function public.verificar_licencia(text);
create function public.verificar_licencia(p_instalacion_id text)
returns table (
  estado         public.estado_licencia,
  tipo           public.tipo_licencia,
  hasta          timestamptz,
  dias_restantes integer,
  este_telefono  boolean,
  motivo         text,
  causa          text,
  pagar_antes    timestamptz,
  cobro_desde    timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    case when s.causa is null then 'activa' when s.causa = 'sin_pagar' then 'caducada' else 'desactivada' end::public.estado_licencia,
    l.tipo,
    s.vence,
    -- Sin plazo, 30 fijos: la primera versión de la app enseña este número y con 7 o menos avisa.
    case when s.vence is null then 30
         else greatest(0, ceil(extract(epoch from (s.vence - now())) / 86400))::integer end,
    -- Una licencia, un teléfono: solo para conductores.
    p.rol = 'cliente' or coalesce(d.instalacion_id = p_instalacion_id, false),
    case when l.estado = 'desactivada' then l.motivo_desactivacion end,
    s.causa,
    -- Antes de empezar el cobro, a todos los que ya estaban; después, en los últimos días y en el margen, a quien le toque pagar.
    case
      when s.causa is not null then null
      when a.cobro_desde > now() then s.vence
      when s.vence - make_interval(days => (select max(x) from unnest(a.dias_aviso) x)) <= now()
           and public.llega_al_minimo(l.usuario_id, s.vence)
        then case when s.vence > now() then s.vence else s.pausa end
    end,
    case when s.causa is null and s.vence is not null and a.cobro_desde > now() then a.cobro_desde end
  from public.licencias l
  join public.perfiles p on p.id = l.usuario_id
  cross join public.ajustes a
  cross join lateral public.situacion_licencia(l.usuario_id) s
  left join public.dispositivos d on d.id = l.dispositivo_id
  where l.usuario_id = (select auth.uid());
$$;

comment on function public.verificar_licencia is
  'Estado efectivo de la licencia propia. causa: por qué está en pausa. pagar_antes y cobro_desde, solo si hay que avisar.';

revoke execute on function public.plazo_licencia, public.situacion_licencia, public.llega_al_minimo from public, anon, authenticated;
revoke execute on function public.verificar_licencia from public, anon;
grant execute on function public.verificar_licencia to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Entrar: la licencia al abrir la app y la prueba, una sola vez, al ser conductor
-- ---------------------------------------------------------------------------------------------

create function public.entrar_como_conductor(p_usuario uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.licencias l
     set conductor_desde = now(),
         hasta = greatest(l.hasta, now() + make_interval(days => a.dias_prueba))
  from public.perfiles p, public.ajustes a
  where l.usuario_id = p_usuario and l.conductor_desde is null
    and p.id = p_usuario and p.rol = 'conductor' and p.telefono is not null;
$$;

create function public.al_ser_conductor() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.entrar_como_conductor(new.id);
  return null;
end;
$$;

create trigger perfiles_al_ser_conductor
after insert or update of rol, telefono on public.perfiles
for each row when (new.rol = 'conductor' and new.telefono is not null)
execute function public.al_ser_conductor();

revoke execute on function public.entrar_como_conductor, public.al_ser_conductor from public, anon, authenticated;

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

  insert into public.licencias (usuario_id, dispositivo_id, hasta)
  select yo, disp, now() + make_interval(days => a.dias_prueba) from public.ajustes a
  on conflict (usuario_id) do nothing;

  -- El cliente va con el teléfono que use. El conductor se queda en el suyo hasta que un administrador lo suelte.
  update public.licencias l set dispositivo_id = disp
  where l.usuario_id = yo and l.dispositivo_id is distinct from disp
    and (l.dispositivo_id is null or l.conductor_desde is null);

  -- Si se registró como conductor antes de tener licencia.
  perform public.entrar_como_conductor(yo);

  return disp;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Ajustes desde la app de control
-- ---------------------------------------------------------------------------------------------

create function public.control_ajustes()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.es_admin() then
    raise exception 'Solo para administradores' using errcode = 'insufficient_privilege';
  end if;
  return (select to_jsonb(a) - 'unica' from public.ajustes a) || jsonb_build_object('cambios', (
    select coalesce(jsonb_agg(to_jsonb(c) - 'quien' - 'id' order by c.id desc), '[]')
    from (select * from public.ajustes_cambios order by id desc limit 20) c));
end;
$$;

comment on function public.control_ajustes is 'Solo admin: los ajustes y sus 20 últimos cambios, con quién y cuándo.';

-- p_cambios: solo las claves que cambian. cobro_desde: null, "ahora", "2027-06-23" (medianoche de Cuba) o fecha con hora.
create function public.control_cambiar_ajustes(p_cambios jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  viejos public.ajustes;
  nuevos public.ajustes;
  cambios jsonb := p_cambios;
  inicio text := p_cambios ->> 'cobro_desde';
  claves text[];
begin
  if not public.es_admin() then
    raise exception 'Solo para administradores' using errcode = 'insufficient_privilege';
  end if;
  if jsonb_typeof(p_cambios) is distinct from 'object' then
    raise exception 'Faltan los ajustes que cambian' using errcode = 'invalid_parameter_value';
  end if;

  -- De uno en uno: dos administradores a la vez no se pisan.
  select * into viejos from public.ajustes where unica for update;
  if exists (select 1 from jsonb_object_keys(p_cambios) k where k = 'unica' or not to_jsonb(viejos) ? k) then
    raise exception 'Hay un ajuste desconocido' using errcode = 'invalid_parameter_value';
  end if;
  -- Un plazo viejo ya pasado haría obligatoria la versión nueva en el acto.
  if p_cambios ? 'version_minima' and not p_cambios ? 'version_plazo' then
    raise exception 'Con la versión mínima hay que decir el plazo (vacío = desde ya)' using errcode = 'invalid_parameter_value';
  end if;

  if inicio = 'ahora' then
    -- Si ya se cobra, se queda la fecha que había: tocar dos veces no regala otro mes.
    cambios := cambios || jsonb_build_object('cobro_desde',
      case when viejos.cobro_desde <= now() then viejos.cobro_desde else now() end);
  elsif inicio ~ '^\d{4}-\d{2}-\d{2}$' then
    cambios := cambios || jsonb_build_object('cobro_desde', inicio::date::timestamp at time zone 'America/Havana');
  end if;
  nuevos := jsonb_populate_record(viejos, cambios);
  if nuevos.cobro_desde < now() and nuevos.cobro_desde is distinct from viejos.cobro_desde then
    raise exception 'El cobro no puede empezar en el pasado: elige otra fecha o «Empezar ahora»' using errcode = 'invalid_parameter_value';
  end if;

  select array_agg(k) into claves from jsonb_object_keys(cambios) k
  where to_jsonb(viejos) -> k is distinct from to_jsonb(nuevos) -> k;
  if claves is null then
    return public.control_ajustes();
  end if;
  execute (select 'update public.ajustes set ' || string_agg(format('%1$I = ($1).%1$I', k), ', ') || ' where unica'
           from unnest(claves) k) using nuevos;
  insert into public.ajustes_cambios (clave, antes, despues, quien, correo)
  select k, to_jsonb(viejos) -> k, to_jsonb(nuevos) -> k, auth.uid(), auth.jwt() ->> 'email' from unnest(claves) k;

  -- Nunca se acorta lo ya dado: a quien ya se le había dicho su fecha y con los ajustes nuevos pararía antes, se le guarda.
  if viejos.cobro_desde - make_interval(days => viejos.dias_aviso_previo) <= now() then
    update public.licencias l
       set hasta = greatest(l.hasta, x.pausa - make_interval(days => case
             when l.sin_prueba and l.tipo = 'prueba' then 0 else nuevos.dias_margen end))
    from (
      select o.id, v.pausa
      from public.licencias o
      cross join lateral public.plazo_licencia(o, viejos) v
      cross join lateral public.plazo_licencia(o, nuevos) n
      where o.conductor_desde is not null and v.pausa > now() and n.pausa < v.pausa
    ) x
    where l.id = x.id;
  end if;

  return public.control_ajustes();
end;
$$;

comment on function public.control_cambiar_ajustes is
  'Solo admin: cambia los ajustes que se le digan, apunta quién y cuándo y devuelve todos. Nunca acorta lo que alguien ya tenía.';

revoke execute on function public.control_ajustes, public.control_cambiar_ajustes from public, anon;
grant execute on function public.control_ajustes, public.control_cambiar_ajustes to authenticated;

-- ---------------------------------------------------------------------------------------------
-- abrir_app(): como en 20261223010000, y además la causa de la pausa y los avisos de pago
-- ---------------------------------------------------------------------------------------------

create or replace function public.abrir_app(
  p_instalacion_id text,
  p_modelo         text default null,
  p_version_app    text default null
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  el_perfil jsonb;
  la_licencia jsonb;
  el_pedido jsonb;
  lo_suyo jsonb := '{}';
  es_cliente boolean;
  es_conductor boolean;
  su_punto extensions.geography;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;

  -- Con los nombres que da PostgREST: la app lee igual lo que llega por aquí y por la tabla.
  select p.rol = 'cliente', p.rol = 'conductor',
         case when p.ubicacion_en >= now() - interval '30 minutes' then p.ubicacion end,
         jsonb_build_object(
           'id', p.id, 'nombre', p.nombre, 'rol', p.rol, 'telefono', p.telefono, 'telefono_visible', p.telefono_visible,
           'registro_completo', p.registro_completo, 'ciudad', p.ciudad, 'disponible', p.disponible
         ) || case when p.rol = 'conductor' then jsonb_build_object(
           'guardable', p.guardable,
           'fichas_publicas', (select jsonb_build_object('id', f.id) from public.fichas_publicas f where f.conductor_id = p.id)
         ) else '{}' end
    into es_cliente, es_conductor, su_punto, el_perfil
  from public.perfiles p where p.id = yo;

  -- La primera entrada falló a medias: aún no hay perfil. La app lo crea y sigue por el camino de siempre.
  if el_perfil is null then
    return jsonb_build_object('perfil', null);
  end if;

  -- Antes que la licencia: la primera vez es lo que da la prueba.
  perform public.registrar_inicio(p_instalacion_id, p_modelo, p_version_app);

  -- causa, pagar_antes y cobro_desde solo van si hay algo que decir; la fecha final, nunca.
  select to_jsonb(l) - 'hasta'
    into la_licencia
  from public.verificar_licencia(p_instalacion_id) l;

  if es_cliente then
    -- Un viaje asignado hace más de 12 h quedó olvidado: ya no se enseña.
    select jsonb_build_object(
             'id', s.id, 'estado', s.estado, 'caduca_en', s.caduca_en, 'punto_referencia', s.punto_referencia,
             'destino_texto', s.destino_texto, 'hora_recogida', s.hora_recogida, 'tipo', s.tipo, 'nota', s.nota,
             'cancelada_por', s.cancelada_por, 'llegada_en', s.llegada_en)
      into el_pedido
    from public.solicitudes s
    where s.cliente_id = yo
      and (s.estado = 'abierta' or (s.estado = 'asignada' and s.recogida_en > now() - interval '12 hours'))
    order by s.estado, s.creada_en desc
    limit 1;
  elsif es_conductor then
    -- Con las funciones de siempre: aquí no se repite ninguna de sus reglas.
    lo_suyo := jsonb_build_object('dia', (select coalesce(jsonb_agg(to_jsonb(d)), '[]') from public.mi_dia() d));

    -- Entre esta lectura y la conexión del canal en vivo pasan unos segundos, y lo que se avise ahí se pierde. Si algo podía
    -- cambiar (lleva un viaje o espera respuesta a una oferta), no sale: la app lo pide ya conectada, como siempre.
    if not exists (select 1 from public.viaje_actual())
       and not exists (select 1 from public.ofertas o where o.conductor_id = yo and o.estado = 'enviada') then
      lo_suyo := lo_suyo || '{"viajes": []}';
    end if;

    -- {} = disponible pero sin posición reciente: no se sabe si hay solicitudes, que no es lo mismo que ninguna.
    -- «desde» es la posición con la que se han buscado, para que la app sepa si se ha movido.
    if (el_perfil ->> 'disponible')::boolean then
      lo_suyo := lo_suyo || jsonb_build_object('solicitudes', case when su_punto is null then '{}' else jsonb_build_object(
        'desde', jsonb_build_array(round(extensions.st_y(su_punto::extensions.geometry)::numeric, 4),
                                   round(extensions.st_x(su_punto::extensions.geometry)::numeric, 4)),
        'filas', (select coalesce(jsonb_agg(to_jsonb(s)), '[]') from public.solicitudes_cercanas() s)) end);
    end if;
  end if;

  -- Lo vacío no viaja: la app lo trata igual que si viniera vacío.
  return jsonb_strip_nulls(
    jsonb_build_object('perfil', el_perfil, 'licencia', la_licencia, 'solicitud', el_pedido) || lo_suyo);
end;
$$;
