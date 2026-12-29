-- A un cliente en pausa se le habla de su cuenta, no de licencias (20261224040000): la 20261229100000 partió de un pedir_viaje() anterior a eso.
do $$
declare
  cuerpo text := pg_get_functiondef('privado.crear_solicitud'::regproc);
  viejo constant text := 'Tu licencia no está activa: ';
begin
  if cuerpo not like '%' || viejo || '%' then
    raise exception 'crear_solicitud no es la esperada';
  end if;
  execute replace(cuerpo, viejo, 'Tu cuenta está en pausa: ');
end;
$$;
