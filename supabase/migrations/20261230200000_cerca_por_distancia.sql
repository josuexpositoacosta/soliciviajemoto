-- Quién está cerca lo dice la distancia, no el nombre de la ciudad (M3).
--
-- «ciudad» es lo que contestó Nominatim: a 500 m uno puede ser de «Velasco» y otro de «Gibara», y no se veían. Se queda como texto, para
-- enseñarla y para los filtros de control. Los límites son los que ya había: 10 km, y los de más de su nivel para el conductor.
-- Las firmas no cambian: las apps instaladas siguen mandando p_ciudad.
-- buscar_conductor() sigue buscando por nombre en su ciudad: por distancia diría dónde está quien no está disponible.
-- Todo en un bloque: «db push» no abre una transacción para el archivo, y nadie puede ver un pedido al que aún no puede dar precio.
do $$
declare
  c record;
  cuerpo text;
begin
  set local lock_timeout = '5s';
  for c in select * from (values
    ('public.solicitudes_cercanas(uuid)'::regprocedure, E'\n   and s.ciudad = yo.ciudad\n', E'\n'),
    ('public.enviar_oferta(uuid, uuid, numeric, text, integer)', E'\n      and sol.ciudad = perfil.ciudad\n', E'\n'),
    ('privado.crear_solicitud'::regproc::oid::regprocedure, E'\n          and p.ciudad = sol.ciudad\n', E'\n'),
    ('privado.cuantos_lo_llevan(public.solicitudes)', E'\n      and p.ciudad = p_sol.ciudad\n', E'\n'),
    ('privado.transportes(extensions.geography, text, public.tipo_transporte, integer)', E'\n      and p.ciudad = p_ciudad\n', E'\n'),
    -- La comparaba dos veces, con distinto margen.
    ('public.conductores_cercanos(extensions.geography, text, public.tipo_transporte, integer, integer)', E'\n        and p.ciudad = p_ciudad\n', E'\n'),
    ('public.conductores_cercanos(extensions.geography, text, public.tipo_transporte, integer, integer)', E'\n          and p.ciudad = p_ciudad\n', E'\n'),
    ('public.conductores_cercanos(extensions.geography, text, public.tipo_transporte, integer, integer)',
     'if p_ubicacion is null or p_ciudad is null then', 'if p_ubicacion is null then')) x(f, viejo, nuevo)
  loop
    cuerpo := pg_get_functiondef(c.f);
    if length(cuerpo) - length(replace(cuerpo, c.viejo, '')) <> length(c.viejo) then
      raise exception '% no es la esperada: %', c.f, c.viejo;
    end if;
    execute replace(cuerpo, c.viejo, c.nuevo);
  end loop;

  -- Iba por ciudad y ya no la mira nadie. Los cercanos salen de perfiles_ubicacion_idx.
  drop index public.perfiles_conductores_disponibles_idx;
end $$;

comment on function public.solicitudes_cercanas is
  'Solicitudes abiertas para el transporte del conductor, sea cual sea su ciudad, hasta 10 km más los de su nivel, con recogida y destino redondeados a ~150 m y su última oferta; primero las que le eligieron a él (para_ti), con los segundos de ventaja que le quedan (ventaja_s). «domicilio», solo si lo es y él los lleva. De 20 en 20, las que siguen a p_tras; a las apps que no entienden domicilios, 30.';
comment on column public.perfiles.ciudad is 'Para enseñarla, buscar por nombre y filtrar en control. Quién está cerca lo dice la distancia.';
comment on column public.solicitudes.ciudad is 'Para enseñarla y filtrar en control. Quién la ve lo dice la distancia.';
