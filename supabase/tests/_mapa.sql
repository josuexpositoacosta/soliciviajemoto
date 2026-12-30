-- La incluyen, después de su turno, las pruebas que miran el mapa: lo que contesta transportes_en_mapa(), en filas.
create function pg_temp.transportes_en_mapa(p_ubicacion extensions.geography, p_ciudad text, p_tipo public.tipo_transporte default null, p_radio integer default null)
returns table (lat double precision, lon double precision, distancia_m double precision, tipo public.tipo_transporte, hace_min integer, ficha text)
language sql as $$
  select * from json_to_recordset(public.transportes_en_mapa(p_ubicacion, p_ciudad, p_tipo, p_radio))
    as x(lat double precision, lon double precision, distancia_m double precision, tipo public.tipo_transporte, hace_min integer, ficha text);
$$;
