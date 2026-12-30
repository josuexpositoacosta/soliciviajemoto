-- Quién está cerca lo dice la distancia, no el nombre de la ciudad (M3).
--
-- «ciudad» es lo que contestó Nominatim: a 500 m uno puede ser de «Velasco» y otro de «Gibara», y no se veían. Se queda como texto, para
-- enseñarla y para los filtros de control. El límite es uno para todas las reglas y se cambia desde control: 10 km, como hasta ahora, y los de
-- más de su nivel para el conductor.
-- Las firmas no cambian: las apps instaladas siguen mandando p_ciudad.
-- buscar_conductor() sigue buscando por nombre en su ciudad: por distancia diría dónde está quien no está disponible.
set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------------------------
-- Hasta dónde llega un pedido
-- ---------------------------------------------------------------------------------------------

-- Una «función» sin interruptor, como «pago»: control la dibuja sola. Viaja al teléfono para que el filtro diga la cifra de verdad; la app
-- que no la conozca no la mira.
insert into public.funciones (clave, orden, nombre, que_hace, con_interruptor, encendida, desde_version, grupos) values
  ('cercania', 10, 'Hasta dónde llega un pedido', 'A qué distancia se ven un cliente y un conductor, sean de la ciudad que sean.', false, true, '0.3.0',
   array['Distancia']);
-- Menos de 5 dejaría fuera pueblos vecinos. Más de 50 ya es otra provincia: el mapa y la lista se llenarían de quien no va a venir, y cada
-- consulta miraría a miles.
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, al_telefono, grupo, unidad, titulo, que_cambia) values
  ('cercania', 1, 'cer_km', 'numero', 5, 50, '10', true, 'Distancia', 'km', 'A qué distancia se ven',
   'Vale al momento para todos, también en los pedidos abiertos. Los km de más de cada nivel se suman a estos.');

create function privado.metros_de_cerca()
returns integer
language sql
stable
set search_path = ''
as $$
  select (privado.valores_funcion('cercania') ->> 'cer_km')::integer * 1000;
$$;
comment on function privado.metros_de_cerca is 'Hasta dónde llega un pedido, en metros. Lo miran todas las reglas, para que casen: quien lo ve puede dar precio.';
revoke execute on function privado.metros_de_cerca from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Las reglas
-- ---------------------------------------------------------------------------------------------

-- Todo en un bloque: «db push» no abre una transacción para el archivo, y nadie puede ver un pedido al que aún no puede dar precio.
do $$
declare
  c record;
  cuerpo text;
begin
  for c in select * from (values
    ('public.solicitudes_cercanas(uuid)'::regprocedure, E'\n   and s.ciudad = yo.ciudad\n', E'\n'),
    ('public.solicitudes_cercanas(uuid)', 'yo.ubicacion, 10500 + 1000 *', 'yo.ubicacion, 500 + (select privado.metros_de_cerca()) + 1000 *'),
    ('public.solicitudes_cercanas(uuid)', 'and d.m <= 10000 +', 'and d.m <= (select privado.metros_de_cerca()) +'),
    ('public.solicitudes_cercanas(uuid)', 'El límite de 10 km se mira', 'El límite se mira'),
    ('public.enviar_oferta(uuid, uuid, numeric, text, integer)', 'and metros <= 10000 +', 'and metros <= privado.metros_de_cerca() +'),
    ('public.enviar_oferta(uuid, uuid, numeric, text, integer)', E'\n      and sol.ciudad = perfil.ciudad\n', E'\n'),
    ('privado.crear_solicitud'::regproc::oid::regprocedure, E'\n          and p.ciudad = sol.ciudad\n', E'\n'),
    ('privado.crear_solicitud'::regproc::oid::regprocedure, 'p.ubicacion) <= 10000 +', 'p.ubicacion) <= privado.metros_de_cerca() +'),
    ('privado.cuantos_lo_llevan(public.solicitudes)', 'p_sol.origen, 10500)', 'p_sol.origen, 500 + (select privado.metros_de_cerca()))'),
    ('privado.cuantos_lo_llevan(public.solicitudes)', 'p.ubicacion) <= 10000', 'p.ubicacion) <= (select privado.metros_de_cerca())'),
    ('privado.cuantos_lo_llevan(public.solicitudes)', E'\n      and p.ciudad = p_sol.ciudad\n', E'\n'),
    ('privado.transportes(extensions.geography, text, public.tipo_transporte, integer)', E'\n      and p.ciudad = p_ciudad\n', E'\n'),
    ('privado.transportes(extensions.geography, text, public.tipo_transporte, integer)', 'con margen sobre los 10 km:', 'con margen:'),
    ('privado.transportes(extensions.geography, text, public.tipo_transporte, integer)', 'p_ubicacion, 10200)', 'p_ubicacion, 200 + (select privado.metros_de_cerca()))'),
    -- Una vez y no una por candidato: con miles era casi todo lo que tardaba.
    ('privado.transportes(extensions.geography, text, public.tipo_transporte, integer)', 'radio as (', 'radio as materialized ('),
    ('privado.transportes(extensions.geography, text, public.tipo_transporte, integer)', 'least(p_radio, 10000)', 'least(p_radio, (select privado.metros_de_cerca()))'),
    ('privado.transportes(extensions.geography, text, public.tipo_transporte, integer)', 'else 10000', 'else (select privado.metros_de_cerca())'),
    ('public.mi_nivel()', $v$'km_base', 10,$v$, $n$'km_base', privado.metros_de_cerca() / 1000,$n$),
    ('public.conductores_cercanos(extensions.geography, text, public.tipo_transporte, integer, integer)', 'array[2000, 5000, 10000]', 'array[2000, 5000, privado.metros_de_cerca()]'),
    ('public.conductores_cercanos(extensions.geography, text, public.tipo_transporte, integer, integer)', 'if radio = 10000 or', 'if radio = privado.metros_de_cerca() or'),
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
  'Solicitudes abiertas para el transporte del conductor, sea cual sea su ciudad, hasta privado.metros_de_cerca() más los km de su nivel, con recogida y destino redondeados a ~150 m y su última oferta; primero las que le eligieron a él (para_ti), con los segundos de ventaja que le quedan (ventaja_s). «domicilio», solo si lo es y él los lleva. De 20 en 20, las que siguen a p_tras; a las apps que no entienden domicilios, 30.';
comment on function public.conductores_cercanos is
  'INTERNA (sin permiso para la app): id y distancia exacta. Hasta 12 min primero, luego hasta 30; radio 2 → 5 → privado.metros_de_cerca().';
comment on column public.perfiles.ciudad is 'Para enseñarla, buscar por nombre y filtrar en control. Quién está cerca lo dice la distancia.';
comment on column public.solicitudes.ciudad is 'Para enseñarla y filtrar en control. Quién la ve lo dice la distancia.';
