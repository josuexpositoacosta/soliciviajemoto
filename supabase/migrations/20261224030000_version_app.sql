-- Versión mínima y última de la app dentro de abrir_app() (G4). Reglas: docs/15-control-cobro-y-ayuda.md.
--
-- Tres niveles: aviso (hay una última más nueva), obligatoria con plazo y obligatoria ya. Pasado el plazo, con una versión menor no se
-- empieza nada nuevo; un viaje acordado se acaba igual, porque ninguna de sus funciones mira la licencia.

-- Solo los números de delante, y se comparan como números: 0.10.0 > 0.9.0; 1.2 = 1.2.0; «1.2.0+7» = «1.2.0-beta» = 1.2.0.
-- Vacío si no se entiende.
create function public.version_numero(p_version text)
returns integer[]
language sql
immutable
set search_path = ''
as $$
  select case when p_version ~ '^v?[0-9]{1,6}(\.[0-9]{1,6}){0,3}([-+].*)?$' then array[
    split_part(n, '.', 1)::integer,
    coalesce(nullif(split_part(n, '.', 2), ''), '0')::integer,
    coalesce(nullif(split_part(n, '.', 3), ''), '0')::integer,
    coalesce(nullif(split_part(n, '.', 4), ''), '0')::integer] end
  from (select substring(p_version from '^v?([0-9.]+)') as n) x;
$$;

create function public.enlaces_validos(p_enlaces jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case when jsonb_typeof(p_enlaces) = 'array' then jsonb_array_length(p_enlaces) <= 4 and not exists (
    select 1 from jsonb_array_elements(p_enlaces) e
    where jsonb_typeof(e) <> 'string' or (e #>> '{}') !~ '^https://[^[:space:]]{4,250}$') else false end;
$$;

alter table public.ajustes
  add column version_minima  text check (version_minima is null or public.version_numero(version_minima) is not null),
  add column version_ultima  text check (version_ultima is null or public.version_numero(version_ultima) is not null),
  add column version_plazo   timestamptz,
  add column version_enlaces jsonb not null default '[]' check (public.enlaces_validos(version_enlaces)),
  -- Exigir una versión sin decir de dónde se baja dejaría a la gente parada.
  add constraint ajustes_version_minima_con_enlace check (version_minima is null or jsonb_array_length(version_enlaces) > 0),
  add constraint ajustes_version_orden check (
    version_minima is null
    or version_ultima is not null and public.version_numero(version_minima) <= public.version_numero(version_ultima));

comment on column public.ajustes.version_minima is 'Vacía = no se exige ninguna.';
comment on column public.ajustes.version_plazo is 'Hasta cuándo se puede seguir con una menor que la mínima. Vacío = desde ya.';
comment on column public.ajustes.version_enlaces is 'De dónde bajarla, por orden: si falla uno, el siguiente.';

-- Vacío si no hay nada que decir. Sin «minima» es solo un aviso; con «minima» y «plazo», obligatoria ese día; sin «plazo», ya.
create function public.aviso_version(p_version text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
           'minima', case when v.obligatoria then a.version_minima end,
           'ultima', a.version_ultima,
           'plazo', case when v.obligatoria and a.version_plazo > now() then a.version_plazo end,
           'enlaces', a.version_enlaces))
  from public.ajustes a
  cross join lateral (
    select coalesce(public.version_numero(p_version) < public.version_numero(a.version_minima), false) as obligatoria
  ) v
  where v.obligatoria or public.version_numero(p_version) < public.version_numero(a.version_ultima);
$$;

revoke execute on function public.enlaces_validos, public.version_numero from public, anon, authenticated;
revoke execute on function public.aviso_version from public, anon;
grant execute on function public.aviso_version to authenticated;

-- Como en 20261224010000, y además la versión del último teléfono con el que entró. Sin versión conocida no se frena a nadie.
create or replace function public.situacion_licencia(p_usuario uuid)
returns table (causa text, vence timestamptz, pausa timestamptz)
language sql
stable
as $$
  select case
           when l.estado = 'desactivada' then l.causa
           when a.version_minima is not null and (a.version_plazo is null or a.version_plazo <= now())
                and public.version_numero((
                  select d.version_app from public.dispositivos d
                  where d.usuario_id = l.usuario_id order by d.ultimo_acceso desc, d.id limit 1
                )) < public.version_numero(a.version_minima) then 'version'
           when p.rol = 'conductor' and a.cobro_desde <= now() and z.pausa <= now() then
             case when l.sin_prueba and l.tipo = 'prueba' and exists (
               select 1 from public.revisiones r
               where r.usuario_id = l.usuario_id and r.resuelta_en is null and r.tipo <> 'chapa_repetida'
             ) then 'numero_repetido' else 'sin_pagar' end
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

-- Como en 20261224010000, con el motivo de «version» para las apps ya instaladas.
create or replace function public.verificar_licencia(p_instalacion_id text)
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
    case when l.estado = 'desactivada' then l.motivo_desactivacion
         when s.causa = 'numero_repetido' then 'Tu número o tu teléfono ya se usó con otra cuenta y lo estamos revisando'
         when s.causa = 'version' then 'Hay una versión nueva obligatoria: actualiza la aplicación' end,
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

-- Como en 20261224000000, y además «version», solo si hay algo que decir.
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
  return jsonb_strip_nulls(jsonb_build_object('perfil', el_perfil, 'licencia', la_licencia, 'solicitud', el_pedido,
    'version', public.aviso_version(p_version_app)) || lo_suyo);
end;
$$;

comment on function public.abrir_app is
  'Al abrir la app: registra el arranque y devuelve perfil, licencia, si hay versión nueva y, si es cliente, su pedido en curso; si es conductor, su día, que no lleva viajes y las solicitudes cerca. Lo vacío no sale.';
