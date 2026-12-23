-- Abrir como conductor con tres llamadas menos: abrir_app() trae también «Mi día», si no lleva viajes y las solicitudes cerca.
-- Solo añade claves, y solo al conductor: las apps ya instaladas no las leen y el cliente recibe lo mismo que antes.
-- viaje_actual(), mi_dia() y solicitudes_cercanas() siguen: las usan esas apps y lo que se pide después de abrir.
--
-- Mismos parámetros que la anterior: conserva sus permisos y sigue siendo «security invoker».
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

  select jsonb_build_object(
           'estado', l.estado, 'tipo', l.tipo, 'dias_restantes', l.dias_restantes, 'este_telefono', l.este_telefono,
           'motivo', l.motivo)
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

comment on function public.abrir_app is
  'Al abrir la app: registra el arranque y devuelve perfil, licencia y, si es cliente, su pedido en curso; si es conductor, su día, que no lleva viajes y las solicitudes cerca. Lo vacío no sale.';
