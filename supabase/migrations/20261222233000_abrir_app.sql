-- Abrir la app con una llamada en vez de cuatro (tarea D2). Cada petición gasta unos 3 KB en cabeceras, más que sus datos.
-- Junta registrar_inicio(), el perfil propio, verificar_licencia() y el pedido en curso del cliente. Las cuatro siguen
-- existiendo: las usan las versiones anteriores, los reintentos y lo que se pide después de abrir.
--
-- «security invoker» a propósito: lee con las políticas de siempre y no da acceso a nada nuevo.
create function public.abrir_app(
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
  es_cliente boolean;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;

  -- Con los nombres que da PostgREST: la app lee igual lo que llega por aquí y por la tabla.
  select p.rol = 'cliente',
         jsonb_build_object(
           'id', p.id, 'nombre', p.nombre, 'rol', p.rol, 'telefono', p.telefono, 'telefono_visible', p.telefono_visible,
           'registro_completo', p.registro_completo, 'ciudad', p.ciudad, 'disponible', p.disponible
         ) || case when p.rol = 'conductor' then jsonb_build_object(
           'guardable', p.guardable,
           'fichas_publicas', (select jsonb_build_object('id', f.id) from public.fichas_publicas f where f.conductor_id = p.id)
         ) else '{}' end
    into es_cliente, el_perfil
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
  end if;

  -- Lo vacío no viaja: la app lo trata igual que si viniera vacío.
  return jsonb_strip_nulls(jsonb_build_object('perfil', el_perfil, 'licencia', la_licencia, 'solicitud', el_pedido));
end;
$$;

comment on function public.abrir_app is
  'Al abrir la app: registra el arranque y devuelve perfil, licencia y, si es cliente, su pedido en curso. Lo vacío no sale.';

revoke execute on function public.abrir_app from public, anon;
grant execute on function public.abrir_app to authenticated;
