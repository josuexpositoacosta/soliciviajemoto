-- El dueño ve cuántos artículos y secciones le caben con lo que diga control, no con el número de fábrica de la app.
set local lock_timeout = '5s';

-- Se cambia una línea de la que hay, sin copiarla entera. Si no es la esperada, falla y no se aplica nada.
do $$
declare
  f constant regprocedure := 'public.negocio_listas(text)';
  cuerpo text := pg_get_functiondef(f);
  viejo constant text := $v$'dias_precio', $v$;
begin
  if length(cuerpo) - length(replace(cuerpo, viejo, '')) <> length(viejo) then
    raise exception 'En % no está una sola vez: %', f, viejo;
  end if;
  execute replace(cuerpo, viejo, $n$'productos', privado.valores_funcion('negocios') -> 'neg_productos',
      'secciones', privado.valores_funcion('negocios') -> 'neg_secciones',
      'dias_precio', $n$);
end $$;
