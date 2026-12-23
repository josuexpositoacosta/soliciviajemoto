-- Archivo de viajes (tarea 4.3): cada uno ve los suyos de los últimos 12 meses, por páginas.
--
-- Un viaje es un pedido que llegó a tener conductor: terminado, cancelado después de aceptar o sin cerrar pasadas 12 h de la
-- recogida. Los pedidos que caducaron o se cancelaron sin conductor no salen.
--
-- Privacidad: la lista no lleva teléfono ni chapa (así no quedan 12 meses guardados en el teléfono). Se piden al abrir un viaje
-- con viaje_contacto(), y ahí manda lo que el conductor tenga oculto HOY. Un viaje cancelado no da contacto.

-- «archivado» es cuando entró en el archivo. Sirve de orden y de marca para bajar solo lo nuevo: no vuelve atrás.
create function public.viajes_de(p_usuario uuid)
returns table (id uuid, archivado timestamptz)
language sql
stable
set search_path = ''
as $$
  select s.id, coalesce(s.cerrada_en, s.recogida_en + interval '12 hours')
  from public.solicitudes s
  where p_usuario in (s.cliente_id, s.conductor_id)
    and (s.estado = 'completada'
         or s.estado in ('asignada', 'cancelada') and (s.conductor_id is not null or s.oferta_aceptada_id is not null))
    and coalesce(s.cerrada_en, s.recogida_en + interval '12 hours') between now() - interval '12 months' and now();
$$;

-- p_antes y p_antes_id: la página siguiente. p_desde: solo lo archivado después. Los nulos no viajan.
create function public.mis_viajes(
  p_antes    timestamptz default null,
  p_antes_id uuid default null,
  p_desde    timestamptz default null
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with yo as (select auth.uid() as id),
  pagina as (
    -- Una de más para saber si hay otra página.
    select v.id, v.archivado
    from yo, public.viajes_de(yo.id) v
    where (p_antes is null or (v.archivado, v.id) < (p_antes, p_antes_id))
      and (p_desde is null or v.archivado > p_desde)
    order by v.archivado desc, v.id desc
    limit 11
  ),
  diez as (
    select * from pagina order by archivado desc, id desc limit 10
  )
  select jsonb_build_object(
    'mas', (select count(*) > 10 from pagina),
    'viajes', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
          'id', s.id,
          'archivado', d.archivado,
          'estado', s.estado,
          'fecha', coalesce(s.recogida_en, s.creada_en),
          'conductor', nullif(s.conductor_id is not distinct from yo.id, false),
          'nombre', otro.nombre,
          'desde', coalesce(s.punto_referencia, s.ciudad),
          'destino', s.destino_texto,
          -- El punto y el transporte del pedido son del cliente: solo a él, para «Pedir otra vez».
          'lat', case when s.cliente_id = yo.id then round(extensions.st_y(s.destino::extensions.geometry)::numeric, 5) end,
          'lon', case when s.cliente_id = yo.id then round(extensions.st_x(s.destino::extensions.geometry)::numeric, 5) end,
          'tipo', case when s.cliente_id = yo.id then s.tipo end,
          'precio', o.precio,
          'moneda', o.moneda,
          'cancelada_por', s.cancelada_por
        )) order by d.archivado desc, d.id desc)
      from diez d
      cross join yo
      join public.solicitudes s on s.id = d.id
      left join public.ofertas o on o.id = s.oferta_aceptada_id
      left join public.perfiles otro
        on otro.id = case when s.conductor_id is not distinct from yo.id then s.cliente_id else s.conductor_id end
    ), '[]'::jsonb)
  );
$$;

comment on function public.mis_viajes is
  'Mis viajes pasados de los últimos 12 meses, 10 por página y el último primero. Sin teléfono ni chapa.';

-- Con quién fue, al abrir el viaje. Vacía si no es suyo, se canceló o tiene más de 12 meses.
-- El cliente: teléfono y chapa solo si el conductor los enseña. El conductor no recibe el teléfono de un viaje terminado.
create function public.viaje_contacto(p_id uuid)
returns table (
  telefono  text,
  tipo      public.tipo_transporte,
  marca     text,
  color     text,
  chapa     text,
  guardable boolean,
  guardado  boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select case when s.cliente_id = yo.id then case when otro.telefono_visible and otro.rol = 'conductor' then otro.telefono end
              when s.estado = 'asignada' then otro.telefono end,
         v.tipo, v.marca, v.color,
         case when otro.ficha_chapa then v.chapa end,
         s.cliente_id = yo.id and s.estado = 'completada' and otro.rol = 'conductor' and otro.guardable,
         exists (select 1 from public.conductores_guardados g where g.cliente_id = yo.id and g.conductor_id = otro.id)
  from (select auth.uid() as id) yo
  join public.viajes_de(yo.id) a on a.id = p_id
  join public.solicitudes s on s.id = a.id and s.estado in ('asignada', 'completada')
  join public.perfiles otro
    on otro.id = case when s.conductor_id = yo.id then s.cliente_id else s.conductor_id end
  left join public.vehiculos v on v.conductor_id = s.conductor_id and s.cliente_id = yo.id;
$$;

comment on function public.viaje_contacto is
  'Contacto de la otra parte de un viaje propio terminado o sin cerrar. Lo que el conductor oculta no sale.';

revoke execute on function public.viajes_de from public, anon, authenticated;
revoke execute on function public.mis_viajes, public.viaje_contacto from public, anon;
grant execute on function public.mis_viajes, public.viaje_contacto to authenticated;
