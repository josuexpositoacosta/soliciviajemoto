-- Cuánto antes de la hora se recuerda un viaje acordado, a los dos (docs/08-tareas.md, N3). El aviso lo pone el teléfono, sin internet.
set local lock_timeout = '5s';

-- «acuerdos» ya no es solo del servidor: con desde_version viaja en abrir_app(), y solo este ajuste. Las apps que no la conocen no la miran.
update public.funciones
set desde_version = '0.3.0', grupos = array['Al acordar un viaje', 'Antes del viaje'],
    que_hace = 'Cuántos puede tener a la vez un cliente, cuándo se le dice que su conductor lleva rato sin señal y cuánto antes se recuerda la hora.'
where clave = 'acuerdos';
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, admite_cero, al_telefono, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('acuerdos', 3, 'acu_recordar_min', 'numero', 5, 720, '30', true, true, 'Antes del viaje', 'minutos', 'minuto', 'Recordar el viaje antes de la hora',
   'Al cliente y al conductor. En cada teléfono, la próxima vez que abra la app, también en los ya acordados. Con 0 no se avisa.');
