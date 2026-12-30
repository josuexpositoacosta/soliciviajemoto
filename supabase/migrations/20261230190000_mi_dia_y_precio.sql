-- «Mi día» con lo que falta por apuntar primero, y «precio» en vez de «oferta» en lo que leen el conductor y el cliente.
-- mis_viajes() no se toca: las apps instaladas la siguen llamando igual.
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
-- Los viajes de «Mi día»
-- ---------------------------------------------------------------------------------------------

-- Sale de mis_viajes(), para que cada viaje lleve lo mismo. Cambian tres cosas: solo los que hizo como conductor, delante los que aún puede
-- apuntar (las mismas reglas que apuntar_cobrado) y la marca de página, que lleva también ese «falta».
do $$
declare
  cuerpo text := pg_get_functiondef('public.mis_viajes(timestamptz, uuid, timestamptz, integer)'::regprocedure);
  c record;
begin
  for c in select * from (values
    ('FUNCTION public.mis_viajes(', 'FUNCTION public.mis_viajes_conductor('),
    ('p_cuantos integer DEFAULT 10)', 'p_cuantos integer DEFAULT 10, p_antes_falta boolean DEFAULT false)'),
    ('select v.id, v.archivado
    from yo, public.viajes_de(yo.id) v
    where (p_antes is null or (v.archivado, v.id) < (p_antes, p_antes_id))',
     'select v.id, v.archivado, f.falta
    from yo
    cross join public.viajes_de(yo.id) v
    join public.solicitudes s on s.id = v.id and s.conductor_id = yo.id
    left join public.ofertas o on o.id = s.oferta_aceptada_id
    cross join lateral (select coalesce(o.id is not null and o.precio is null and o.cobrado is null
      and s.estado = ''completada'' and s.cerrada_en >= now() - interval ''7 days'', false) as falta) f
    where (p_antes is null or (f.falta, v.archivado, v.id) < (coalesce(p_antes_falta, false), p_antes, p_antes_id))'),
    ('order by v.archivado desc, v.id desc', 'order by f.falta desc, v.archivado desc, v.id desc'),
    ('from pagina order by archivado desc, id desc', 'from pagina order by falta desc, archivado desc, id desc'),
    ('order by d.archivado desc, d.id desc', 'order by d.falta desc, d.archivado desc, d.id desc'),
    ('''archivado'', d.archivado,', '''archivado'', d.archivado,
          ''falta'', nullif(d.falta, false),')) x(viejo, nuevo)
  loop
    if length(cuerpo) - length(replace(cuerpo, c.viejo, '')) <> length(c.viejo) then
      raise exception 'mis_viajes no es la esperada: %', c.viejo;
    end if;
    cuerpo := replace(cuerpo, c.viejo, c.nuevo);
  end loop;
  execute cuerpo;
end $$;
comment on function public.mis_viajes_conductor is
  'Como mis_viajes(), solo con los que hizo como conductor y primero los que le falta apuntar («falta»). La página siguiente: p_antes, p_antes_id y p_antes_falta del último. Uno que se apunta entre medias vuelve a salir en su fecha; ninguno se salta.';
revoke execute on function public.mis_viajes_conductor from public, anon;
grant execute on function public.mis_viajes_conductor to authenticated;

-- ---------------------------------------------------------------------------------------------
-- «Precio», no «oferta». Las de los negocios sí son ofertas
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar(x.f::regprocedure, '''' || x.viejo || '''', '''' || x.nuevo || '''')
from (values
  ('public.enviar_oferta(uuid, uuid, numeric, text, integer)', 'Falta el identificador de la oferta', 'Falta el identificador del precio'),
  ('public.enviar_oferta(uuid, uuid, numeric, text, integer)', 'Para cambiar la oferta hace falta un identificador nuevo', 'Para cambiar el precio hace falta un identificador nuevo'),
  ('public.enviar_oferta(uuid, uuid, numeric, text, integer)', 'Tu licencia no está activa: no puedes ofertar', 'Tu licencia no está activa: no puedes dar precio'),
  ('public.enviar_oferta(uuid, uuid, numeric, text, integer)', 'Ahora hay que poner un precio en la oferta', 'Ahora hay que poner un precio'),
  ('public.enviar_oferta(uuid, uuid, numeric, text, integer)', 'Ponte disponible para ofertar', 'Ponte disponible para dar precio'),
  ('public.enviar_oferta(uuid, uuid, numeric, text, integer)', 'Hace falta tu ubicación reciente para ofertar', 'Hace falta tu ubicación reciente para dar precio'),
  ('public.enviar_oferta(uuid, uuid, numeric, text, integer)', 'Ya has cambiado muchas veces tu oferta para este viaje', 'Ya has cambiado muchas veces tu precio para este viaje'),
  ('public.retirar_oferta(uuid)', 'No existe esa oferta', 'No existe ese precio'),
  ('public.retirar_oferta(uuid)', 'El cliente ya aceptó esta oferta', 'El cliente ya aceptó este precio'),
  ('public.aceptar_oferta(uuid)', 'No existe esa oferta', 'No existe ese precio'),
  ('public.aceptar_oferta(uuid)', 'Ya aceptaste otra oferta para este viaje', 'Ya aceptaste otro precio para este viaje'),
  ('public.aceptar_oferta(uuid)', 'Esa oferta ya no está disponible: elige otra', 'Ese precio ya no está disponible: elige otro'),
  ('public.aceptar_oferta(uuid)', 'Tu licencia no está activa: no puedes aceptar ofertas', 'Tu licencia no está activa: no puedes aceptar precios'),
  ('public.aceptar_oferta(uuid)', 'Ese conductor ya no puede hacer el viaje: elige otra oferta', 'Ese conductor ya no puede hacer el viaje: elige otro precio'),
  ('public.aceptar_oferta(uuid)', 'Ese conductor ya tiene otro viaje a esa hora: elige otra oferta', 'Ese conductor ya tiene otro viaje a esa hora: elige otro precio')
) x(f, viejo, nuevo);

drop function pg_temp.cambiar(regprocedure, text, text);
