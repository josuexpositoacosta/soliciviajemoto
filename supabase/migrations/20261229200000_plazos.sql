-- Cuánto se guarda cada cosa se cambia desde control, los días por avería se avisan con su motivo y cobrar al entregar no tiene tope (S-F29).
--
-- Los plazos son los ajustes de una «función» más, «limpieza», sin interruptor, como «pago»: mismos límites, historial y formulario. Valen los
-- aprobados el 29-12-2026 (docs/07-decisiones.md). Aplicar esto no borra nada: borran las tareas de cada madrugada.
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
-- Los plazos
-- ---------------------------------------------------------------------------------------------

-- Sin desde_version, no viaja a ningún teléfono.
insert into public.funciones (clave, orden, nombre, que_hace, con_interruptor, encendida, grupos) values
  ('limpieza', 8, 'Cuánto se guarda', 'Cuánto tiempo se guarda cada cosa. Lo que pasa del plazo se borra solo y no se recupera.', false, true,
   array['Viajes y uso', 'Pagos', 'Historial de control', 'Avisos y códigos']);

-- El mínimo de cada uno es lo que necesita otra función: el mes que se cuenta para pagar y los 6 meses de la ficha (viajes y contactos), los 60
-- días para poner un código (invitados), un año de tarifa ya pagado (pagos), 30 días para casar un pago (avisos), 7 para mandar un código.
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('limpieza', 1, 'lim_viajes_meses', 'numero', 6, 60, '12', 'Viajes y uso', 'meses', 'mes', 'Viajes y pedidos, con sus ofertas',
   'Es también lo que cada uno ve en sus viajes. Lo de quien debe o tiene algo por revisar no se borra.'),
  ('limpieza', 2, 'lim_eventos_dias', 'numero', 30, 730, '90', 'Viajes y uso', 'días', 'día', 'Detalle de uso, con la posición',
   'Queda el total de cada mes, sin decir de quién.'),
  ('limpieza', 3, 'lim_posicion_dias', 'numero', 7, 365, '30', 'Viajes y uso', 'días', 'día', 'Última posición de quien no usa la app',
   'Al volver a abrirla se guarda la nueva.'),
  ('limpieza', 4, 'lim_telefonos_meses', 'numero', 3, 60, '12', 'Viajes y uso', 'meses', 'mes', 'Teléfonos que alguien ya no usa',
   'El de su licencia se queda siempre: hace falta para dar una sola prueba.'),
  ('limpieza', 5, 'lim_contactos_meses', 'numero', 6, 60, '13', 'Viajes y uso', 'meses', 'mes', 'Llamadas y SMS que se cuentan',
   'Más atrás ya no se ven en las cuentas de uso.'),
  ('limpieza', 6, 'lim_auxilios_dias', 'numero', 30, 730, '90', 'Viajes y uso', 'días', 'día', 'Ayudas entre conductores ya cerradas',
   'Dónde estaba y la nota se borran siempre a las 24 horas.'),
  ('limpieza', 7, 'lim_referidos_meses', 'numero', 3, 60, '12', 'Viajes y uso', 'meses', 'mes', 'Invitados que no llegaron a contar',
   'Los que cuentan y los premios no se borran.'),

  ('limpieza', 8, 'lim_pagos_anos', 'numero', 2, 10, '5', 'Pagos', 'años', 'año', 'Pagos y lo que se debía',
   'Queda el importe, la fecha y el número, sin decir de quién. Lo que aún se debe y lo pagado que no ha acabado no se borran.'),
  ('limpieza', 9, 'lim_esperas_meses', 'numero', 6, 60, '12', 'Pagos', 'meses', 'mes', 'Avisos de «ya pagué» ya decididos',
   'Los que esperan respuesta no se borran.'),
  ('limpieza', 10, 'lim_avisos_dias', 'numero', 60, 365, '90', 'Pagos', 'días', 'día', 'Números de pago y teléfonos sin dueño',
   'Pasado el plazo ya no se puede buscar de quién era ese pago.'),

  ('limpieza', 11, 'lim_licencias_meses', 'numero', 3, 60, '12', 'Historial de control', 'meses', 'mes', 'Cambios de cada licencia',
   'Es el historial que sale en la ficha.'),
  ('limpieza', 12, 'lim_bloque_meses', 'numero', 3, 60, '12', 'Historial de control', 'meses', 'mes', 'Bajas, tarifas y días dados a varios',
   'Lo hecho se queda hecho, pero ya no se puede deshacer.'),
  ('limpieza', 13, 'lim_ajustes_anos', 'numero', 2, 10, '5', 'Historial de control', 'años', 'año', 'Cambios de ajustes',
   'Explican lo que se cobró.'),
  ('limpieza', 14, 'lim_notas_meses', 'numero', 3, 60, '12', 'Historial de control', 'meses', 'mes', 'Notas de lo ya revisado',
   'La decisión se queda, para que no vuelva a salir.'),

  ('limpieza', 15, 'lim_novedades_dias', 'numero', 7, 90, '30', 'Avisos y códigos', 'días', 'día', 'Avisos que nadie ha abierto', 'Ya no le salen.'),
  ('limpieza', 16, 'lim_codigos_dias', 'numero', 8, 90, '30', 'Avisos y códigos', 'días', 'día', 'Códigos para comprobar un número',
   'Los números ya comprobados se quedan.'),
  ('limpieza', 17, 'lim_ayuda_dias', 'numero', 7, 365, '90', 'Avisos y códigos', 'días', 'día', 'Contactos de ayuda apagados', 'Los encendidos no se borran.');

-- Lo que esté antes de ese momento, se va. p_valores: otros plazos, para mirar sin guardarlos.
create function privado.limite_limpieza(p_clave text, p_valores jsonb default null)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select now() - (coalesce(p_valores, privado.valores_funcion('limpieza')) ->> p_clave)::integer
                 * case c.unidad when 'años' then interval '1 year' when 'meses' then interval '1 month' else interval '1 day' end
  from privado.campos_funcion c where c.funcion = 'limpieza' and c.clave = p_clave;
$$;

-- Quien debe, espera respuesta de un pago o tiene algo por revisar, un invitado en marcha o un premio sin sumar. Lo suyo no se borra hasta que acabe.
create function privado.con_algo_abierto()
returns uuid[]
language sql
stable
set search_path = ''
as $$
  select coalesce(array_agg(distinct x.id), '{}') from (
    select e.usuario_id as id from public.pagos_esperados e where e.estado = 'abierto'
    union all
    select y.usuario_id from privado.esperas_pago y where y.estado in ('esperando', 'encontrado', 'a_mano')
    union all
    select g.usuario_id from public.pagos g where g.estado in ('por_confirmar', 'por_revisar') or g.discrepancia
    union all
    select v.usuario_id from public.revisiones v where v.resuelta_en is null
    union all
    select p.usuario_id from privado.premios p where p.sumado_en is null and p.deshecho_en is null
    union all
    select q.id from public.referidos r cross join lateral unnest(array[r.invita_id, r.invitado_id]) q(id)
    where r.estado = 'por_revisar' or r.estado = 'apuntado' and r.hasta >= now()) x
  where x.id is not null;
$$;

-- Qué se va con cada plazo, en un solo sitio para contarlo y para borrarlo. En la condición, x es la fila, $1 el límite y $2 con_algo_abierto().
-- cuenta: sus filas salen en la vista previa; las demás son lo que cuelga de ellas. Sin «accion», lo borra otra función.
create function privado.reglas_limpieza()
returns table (orden integer, clave text, cuenta boolean, tabla text, accion text, condicion text)
language sql
immutable
set search_path = ''
as $$
  values
    -- El plazo cuenta desde que entró en el archivo, igual que en viajes_de(). Sus ofertas y el conductor elegido se van con él.
    (1, 'lim_viajes_meses', true, 'public.solicitudes', 'delete from public.solicitudes x',
     $r$x.estado <> 'abierta' and coalesce(x.cerrada_en, x.recogida_en + interval '12 hours') < $1
        and x.cliente_id <> all ($2) and coalesce(x.conductor_id <> all ($2), true)
        and not exists (select 1 from public.domicilios d where d.solicitud_id = x.id and d.entrega = 'por_aclarar' and d.aclarado_en is null)$r$),
    (2, 'lim_eventos_dias', true, 'public.eventos_uso', null, 'x.momento < $1 and x.usuario_id <> all ($2)'),
    -- Cuándo fue se queda: dice cuándo usó la app por última vez. También la de quien debe: para cobrarle no hace falta.
    (3, 'lim_posicion_dias', true, 'public.perfiles', 'update public.perfiles x set ubicacion = null',
     $r$x.ubicacion is not null and coalesce(x.ubicacion_en, '-infinity') < $1
        and coalesce(public.ultimo_uso(x.id), x.creado_en) < $1$r$),
    (4, 'lim_telefonos_meses', true, 'public.dispositivos', 'delete from public.dispositivos x',
     $r$x.ultimo_acceso < $1 and x.usuario_id <> all ($2) and not exists (select 1 from public.licencias l where l.dispositivo_id = x.id)$r$),
    (5, 'lim_contactos_meses', true, 'public.contactos', 'delete from public.contactos x',
     'x.en < $1 and x.cliente_id <> all ($2) and x.conductor_id <> all ($2)'),
    (6, 'lim_auxilios_dias', true, 'public.auxilios', 'delete from public.auxilios x', 'x.cerrado_en < $1 and x.conductor_id <> all ($2)'),
    -- Lo que cuenta, cuando ya no queda ninguna de las dos cuentas.
    (7, 'lim_referidos_meses', true, 'public.referidos', 'delete from public.referidos x',
     $r$(x.invita_id is null and x.invitado_id is null
         or x.estado = 'apuntado' and x.hasta < $1
         or x.estado = 'no_cuenta' and x.cambiada_en < $1
         or x.estado = 'por_revisar' and x.invitado_id is null and x.cambiada_en < $1)
        and coalesce(x.invita_id <> all ($2), true) and coalesce(x.invitado_id <> all ($2), true)$r$),

    -- De un pago queda el número, para que no se use otra vez, y el importe.
    (8, 'lim_pagos_anos', false, 'public.pagos_cambios', 'delete from public.pagos_cambios x',
     $r$exists (select 1 from public.pagos g where g.id = x.pago_id and g.recibido_en < $1 and coalesce(g.hasta_despues, '-infinity') <= now()
                and coalesce(g.usuario_id <> all ($2), true))$r$),
    (9, 'lim_pagos_anos', true, 'public.pagos',
     'update public.pagos x set usuario_id = null, telefono = null, nota = null, motivo = null, sms = null, discrepancia = false',
     $r$x.recibido_en < $1 and num_nonnulls(x.usuario_id, x.telefono, x.nota, x.motivo, x.sms) > 0
        and coalesce(x.hasta_despues, '-infinity') <= now() and coalesce(x.usuario_id <> all ($2), true)$r$),
    (10, 'lim_pagos_anos', true, 'public.pagos_esperados', 'delete from public.pagos_esperados x',
     $r$x.estado = 'pagado' and x.creado_en < $1 and x.usuario_id <> all ($2) and not exists (
          select 1 from public.pagos g where g.esperado_id = x.id and (g.recibido_en >= $1 or g.hasta_despues > now()))$r$),
    (11, 'lim_pagos_anos', false, 'privado.plazos', 'delete from privado.plazos x',
     'x.en < $1 and x.hasta_despues <= now() and x.usuario_id <> all ($2)'),
    (12, 'lim_pagos_anos', true, 'privado.tarjetas_cobro', 'delete from privado.tarjetas_cobro x', 'x.retirada_en < $1'),
    (13, 'lim_esperas_meses', true, 'privado.esperas_pago', 'delete from privado.esperas_pago x',
     $r$x.estado in ('confirmado', 'rechazado') and coalesce(x.avisado_en, x.empezado_en) < $1 and x.usuario_id <> all ($2)$r$),
    (14, 'lim_avisos_dias', true, 'public.avisos_pago', 'delete from public.avisos_pago x', 'x.en < $1'),
    (15, 'lim_avisos_dias', true, 'privado.esperas_pago', 'delete from privado.esperas_pago x', $r$x.estado = 'empezado' and x.visto_en < $1$r$),
    (16, 'lim_avisos_dias', true, 'privado.esperas_pago', $r$update privado.esperas_pago x set numero = null, telefonos = '{}'$r$,
     $r$(x.numero is not null or x.telefonos <> '{}') and x.estado in ('confirmado', 'rechazado') and x.avisado_en < $1$r$),
    -- Dinero que no era de un conductor: el teléfono no hace falta.
    (17, 'lim_avisos_dias', true, 'public.pagos', $r$update public.pagos x set telefono = null, sms = x.sms - 'telefono'$r$,
     $r$(x.telefono is not null or x.sms ? 'telefono') and x.recibido_en < $1 and (x.estado = 'rechazado' or x.usuario_id is null)$r$),

    (18, 'lim_licencias_meses', true, 'public.licencias_cambios', 'delete from public.licencias_cambios x', 'x.en < $1 and x.usuario_id <> all ($2)'),
    -- Persona a persona: así no se va lo de quien debe. La orden, cuando ya no le queda nadie.
    (19, 'lim_bloque_meses', true, 'public.desactivaciones_usuarios', 'delete from public.desactivaciones_usuarios x',
     $r$x.usuario_id <> all ($2) and exists (select 1 from public.desactivaciones d where d.id = x.desactivacion_id and d.creada_en < $1)$r$),
    (20, 'lim_bloque_meses', false, 'public.desactivaciones', 'delete from public.desactivaciones x',
     $r$x.creada_en < $1 and not exists (select 1 from public.desactivaciones_usuarios u where u.desactivacion_id = x.id)$r$),
    (21, 'lim_bloque_meses', true, 'public.asignaciones_tarifa_usuarios', 'delete from public.asignaciones_tarifa_usuarios x',
     $r$x.usuario_id <> all ($2) and exists (select 1 from public.asignaciones_tarifa d where d.id = x.asignacion_id and d.creada_en < $1)$r$),
    (22, 'lim_bloque_meses', false, 'public.asignaciones_tarifa', 'delete from public.asignaciones_tarifa x',
     $r$x.creada_en < $1 and not exists (select 1 from public.asignaciones_tarifa_usuarios u where u.asignacion_id = x.id)$r$),
    -- Los días por avería siguen contando al deshacer un pago: solo se olvida de qué orden venían. Tampoco a quien debe le cambia nada.
    (23, 'lim_bloque_meses', false, 'privado.plazos', $r$update privado.plazos x set hecho = 'otro', dias = null, averia_id = null$r$,
     'x.averia_id in (select v.id from privado.averias v where v.dada_en < $1)'),
    (24, 'lim_bloque_meses', true, 'privado.averias_usuarios', 'delete from privado.averias_usuarios x',
     $r$exists (select 1 from privado.averias v where v.id = x.averia_id and v.dada_en < $1)$r$),
    (25, 'lim_bloque_meses', false, 'privado.averias', 'delete from privado.averias x',
     $r$x.dada_en < $1 and not exists (select 1 from privado.plazos p where p.averia_id = x.id)
        and not exists (select 1 from privado.averias_usuarios u where u.averia_id = x.id)$r$),
    (26, 'lim_ajustes_anos', true, 'public.ajustes_cambios', 'delete from public.ajustes_cambios x', 'x.en < $1'),
    (27, 'lim_ajustes_anos', true, 'public.funciones_cambios', 'delete from public.funciones_cambios x', 'x.en < $1'),
    (28, 'lim_notas_meses', true, 'public.revisiones', 'update public.revisiones x set nota = null',
     'x.nota is not null and x.resuelta_en < $1 and x.usuario_id <> all ($2)'),

    (29, 'lim_novedades_dias', true, 'privado.novedades', 'delete from privado.novedades x', 'x.creada_en < $1'),
    (30, 'lim_codigos_dias', true, 'privado.codigos_numero', 'delete from privado.codigos_numero x', 'x.creado_en < $1'),
    (31, 'lim_ayuda_dias', true, 'privado.contactos_ayuda', 'delete from privado.contactos_ayuda x', 'x.apagado_en < $1');
$$;
comment on function privado.reglas_limpieza is
  'Qué se borra con cada plazo de «limpieza»: lo leen contar_limpieza() y olvidar_lo_viejo(). Un plazo nuevo lleva aquí su regla y su campo en campos_funcion.';

-- Un lote de cada regla de ese plazo. Devuelve cuántas filas tocó. La fila que alguien esté usando, en la siguiente.
create function privado.olvidar_lo_viejo(p_clave text, p_tope integer default 500)
returns integer
language plpgsql
set search_path = ''
set lock_timeout = '2s'
as $$
declare
  limite timestamptz := privado.limite_limpieza(p_clave);
  ocupados uuid[] := privado.con_algo_abierto();
  r record;
  n integer;
  total integer := 0;
begin
  for r in select * from privado.reglas_limpieza() x where x.clave = p_clave and x.accion is not null order by x.orden loop
    execute format('%s where x.ctid = any (array(select x.ctid from %s x where %s limit %s for update of x skip locked))',
      r.accion, r.tabla, r.condicion, p_tope) using limite, ocupados;
    get diagnostics n = row_count;
    total := total + n;
  end loop;
  return total;
end;
$$;

-- p_cambios: solo esos plazos, como si ya valieran eso; vacío = todos, con lo que valen ahora. No borra nada.
create function privado.contar_limpieza(p_cambios jsonb default null)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  valores jsonb := privado.valores_funcion('limpieza') || coalesce(p_cambios, '{}');
  ocupados uuid[] := privado.con_algo_abierto();
  r record;
  n bigint;
  salen jsonb := '{}';
begin
  for r in select * from privado.reglas_limpieza() x where x.cuenta and (p_cambios is null or p_cambios ? x.clave) order by x.orden loop
    execute format('select count(*) from %s x where %s', r.tabla, r.condicion) into n using privado.limite_limpieza(r.clave, valores), ocupados;
    salen := salen || jsonb_build_object(r.clave, coalesce((salen ->> r.clave)::bigint, 0) + n);
  end loop;
  return salen;
end;
$$;

create function public.control_vista_previa_limpieza(p_cambios jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  c privado.campos_funcion;
  fallo text;
begin
  perform public.solo_admin();
  if p_cambios is not null and jsonb_typeof(p_cambios) <> 'object' then
    raise exception 'Faltan los plazos que cambian' using errcode = 'invalid_parameter_value';
  end if;
  if exists (select 1 from jsonb_object_keys(p_cambios) k
             where not exists (select 1 from privado.campos_funcion x where x.funcion = 'limpieza' and x.clave = k)) then
    raise exception 'Hay un ajuste desconocido' using errcode = 'invalid_parameter_value';
  end if;
  -- Los mismos límites que al guardar.
  for c in select x.* from privado.campos_funcion x where x.funcion = 'limpieza' and p_cambios ? x.clave order by x.orden loop
    fallo := privado.fallo_de_campo(c, p_cambios -> c.clave);
    if fallo is not null then
      raise exception '%: %', c.titulo, fallo using errcode = 'invalid_parameter_value', detail = c.clave;
    end if;
  end loop;
  return privado.contar_limpieza(p_cambios);
end;
$$;
comment on function public.control_vista_previa_limpieza is
  'Solo admin: cuántas filas se irían en la limpieza siguiente con esos plazos, {"lim_viajes_meses": 6}, o con los de ahora si no se dice nada. No cambia ni borra nada.';

-- ---------------------------------------------------------------------------------------------
-- Las tareas de siempre, con esos plazos
-- ---------------------------------------------------------------------------------------------

-- Cada tarea apunta con su nombre: la lista ya no hay que ampliarla en cada migración.
alter table privado.limpiezas drop constraint limpiezas_que_check, add constraint limpiezas_que_check check (que ~ '^[a-z_]{3,40}$');

-- Borrar un teléfono vacía su dato en los eventos: sin índice, los repasa todos por cada uno.
create index eventos_uso_dispositivo on public.eventos_uso (dispositivo_id) where dispositivo_id is not null;

create or replace function privado.olvidar_viajes(p_tope integer default 500)
returns integer
language plpgsql
set search_path = ''
set lock_timeout = '2s'
as $$
declare
  borradas integer := privado.olvidar_lo_viejo('lim_viajes_meses', p_tope);
begin
  delete from privado.limpiezas l where l.en < now() - interval '30 days';
  insert into privado.limpiezas (que, filas) values ('viajes', borradas);
  return borradas;
end;
$$;

-- Los que ve cada uno: los que aún no toca borrar.
select pg_temp.cambiar('public.viajes_de(uuid)', $v$between now() - interval '12 months' and now()$v$,
  $n$between (select privado.limite_limpieza('lim_viajes_meses')) and now()$n$);

-- Esta suma antes de borrar: sigue siendo la suya, con la condición de su regla.
select pg_temp.cambiar('privado.olvidar_eventos(integer)', 'borrados integer;', $n$borrados integer;
  limite timestamptz := privado.limite_limpieza('lim_eventos_dias');
  ocupados uuid[] := privado.con_algo_abierto();$n$);
select pg_temp.cambiar('privado.olvidar_eventos(integer)', $v$e.momento < now() - interval '12 months'$v$, 'e.momento < limite and e.usuario_id <> all (ocupados)');

select pg_temp.cambiar('privado.olvidar_auxilios(integer)', $v$delete from public.auxilios a where a.id in (
    select v.id from public.auxilios v where v.cerrado_en < now() - interval '90 days' limit p_tope for update skip locked);$v$,
  $n$perform privado.olvidar_lo_viejo('lim_auxilios_dias', p_tope);$n$);
comment on function privado.olvidar_auxilios is
  'A las 24 h de cerrarse borra el punto, la nota, las gracias y quién dijo que no; la fila, a los «lim_auxilios_dias». Devuelve de cuántos borró el punto.';

create or replace function privado.olvidar_referidos(p_tope integer default 500)
returns integer
language plpgsql
set search_path = ''
set lock_timeout = '2s'
as $$
declare
  borrados integer := privado.olvidar_lo_viejo('lim_referidos_meses', p_tope);
begin
  delete from privado.codigos_probados c where not exists (select 1 from unnest(c.momentos) m where m > now() - interval '1 day');
  insert into privado.limpiezas (que, filas) values ('referidos', borrados);
  return borrados;
end;
$$;

select pg_temp.cambiar('public.revisar_numeros()', $v$delete from privado.codigos_numero c where c.creado_en < now() - interval '30 days';$v$,
  $n$perform privado.olvidar_lo_viejo('lim_codigos_dias');$n$);

-- Se cambia entera: antes, que sea la que se conoce. Todo lo que toca los pagos, con su turno y en lotes, para soltarlo pronto.
do $$
declare
  cuerpo text := pg_get_functiondef('public.olvidar_pagos()'::regprocedure);
begin
  if regexp_count(cuerpo, 'delete from ') <> 8 or regexp_count(cuerpo, 'update ') <> 5 then
    raise exception 'olvidar_pagos() no es la esperada';
  end if;
end $$;
create or replace function public.olvidar_pagos()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  k text;
begin
  perform public.turno_de_cobro();
  delete from privado.repasos_cobro r
  where not privado.telefono_cobra(r.telefono) and not exists (
    select 1 from privado.esperas_pago x where r.telefono = any (x.telefonos) and x.estado in ('esperando', 'encontrado', 'a_mano'));
  -- De una retirada, acabada la gracia, quedan nombre, banco y 4 cifras.
  update privado.tarjetas_cobro t set numero = null, titular = null, telefono = null
  where t.retirada_en is not null and num_nonnulls(t.numero, t.titular, t.telefono) > 0
    and privado.vale_hasta(t) < (now() at time zone 'America/Havana')::date;
  foreach k in array array['lim_avisos_dias', 'lim_esperas_meses', 'lim_bloque_meses', 'lim_pagos_anos', 'lim_ayuda_dias'] loop
    perform privado.olvidar_lo_viejo(k, 2000);
  end loop;
end;
$$;

-- Lo que no toca los pagos ni tenía tarea.
create function privado.olvidar_lo_demas(p_tope integer default 500)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  k text;
  n integer;
  total integer := 0;
begin
  foreach k in array array['lim_contactos_meses', 'lim_posicion_dias', 'lim_telefonos_meses', 'lim_licencias_meses', 'lim_ajustes_anos',
                           'lim_notas_meses', 'lim_novedades_dias'] loop
    n := privado.olvidar_lo_viejo(k, p_tope);
    if n > 0 then
      insert into privado.limpiezas (que, filas) values (k, n);
    end if;
    total := total + n;
  end loop;
  return total;
end;
$$;

-- Con el nombre de siempre se cambia la que hay. La de los contactos pasa a hacer también lo demás.
select cron.schedule('olvidar-contactos', '0-55/5 6-7 * * *', 'select privado.olvidar_lo_demas()');
select cron.schedule('olvidar-pagos', '17-57/10 8 * * *', 'select public.olvidar_pagos()');

comment on table public.solicitudes is
  'Viajes pedidos. Al cerrarse se archivan, y se borran con sus ofertas a los «lim_viajes_meses». Solo se escriben con funciones.';
comment on table public.eventos_uso is
  'Registro de uso: arranques, solicitudes, ofertas, aceptaciones y llamadas. Se borran a los «lim_eventos_dias»; queda privado.uso_mensual.';

-- ---------------------------------------------------------------------------------------------
-- Días por avería: se dice al abrir la app, con el motivo
-- ---------------------------------------------------------------------------------------------

-- El motivo llega a 200 letras, más lo que lleva delante.
alter table privado.novedades drop constraint novedades_texto_check,
  add constraint novedades_texto_check check (char_length(btrim(texto)) between 1 and 220),
  add column averia_id uuid;
comment on column privado.novedades.averia_id is 'Los días por avería de los que avisa: si se deshacen antes de leerlo, se quita.';

select pg_temp.cambiar('public.control_dar_dias(uuid, text, integer, text, uuid[], jsonb)',
  'insert into privado.averias_usuarios select * from unnest(filas);',
  $n$insert into privado.averias_usuarios select * from unnest(filas);
  insert into privado.novedades (usuario_id, app, tipo, texto, averia_id)
  select f.usuario_id, 'viajes', 'averia', format('Te dimos %s %s: %s', p_dias, case when p_dias = 1 then 'día' else 'días' end, el_motivo), p_id
  from unnest(filas) f;$n$);
comment on function public.control_dar_dias is
  'Solo admin: da los días por avería que se vieron en la vista previa, a todos o a nadie, y cada uno lo lee al abrir la app con el motivo. Repetir la misma orden no hace nada.';
select pg_temp.cambiar('public.control_deshacer_dias(uuid, text)', 'update privado.averias x set deshecha_en = now()',
  $n$delete from privado.novedades n where n.averia_id = p_id;
  update privado.averias x set deshecha_en = now()$n$);

-- ---------------------------------------------------------------------------------------------
-- Cobrar al entregar, sin tope
-- ---------------------------------------------------------------------------------------------

-- Un interruptor y no un número enorme: el tope que hubiera sigue escrito, y para volver a él basta apagarlo.
insert into privado.campos_funcion (funcion, orden, clave, tipo, inicial, grupo, titulo, que_cambia) values
  ('domicilio', 0, 'dom_sin_tope', 'si_no', 'true', 'La entrega', 'Cobrar al entregar sin límite',
   'Apagado, vale el máximo de abajo. Los pedidos siguen con el suyo.');
update privado.campos_funcion set que_cambia = 'Solo cuenta con «sin límite» apagado. Los pedidos siguen con el suyo. Con 0 no se puede cobrar nada.'
where funcion = 'domicilio' and clave = 'dom_cobro_max';

select pg_temp.cambiar('privado.leer_domicilio(uuid, jsonb)', $v$if d.cobro > (ajustes ->> 'dom_cobro_max')::integer then$v$,
  $n$if not (ajustes ->> 'dom_sin_tope')::boolean and d.cobro > (ajustes ->> 'dom_cobro_max')::integer then$n$);
-- Las apps instaladas necesitan un número, y sin él ponen 5.000: se les manda el mayor que dejan escribir, 7 cifras.
select pg_temp.cambiar('public.funciones_al_telefono(text, text)', 'coalesce(f.valores -> c.clave, c.inicial)',
  $n$case when c.clave = 'dom_cobro_max' and (privado.valores_funcion('domicilio') ->> 'dom_sin_tope')::boolean then '9999999'
                                              else coalesce(f.valores -> c.clave, c.inicial) end$n$);

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se cambian conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.limite_limpieza, privado.con_algo_abierto, privado.reglas_limpieza, privado.olvidar_lo_viejo,
  privado.contar_limpieza, privado.olvidar_lo_demas from public, anon, authenticated;
revoke execute on function public.control_vista_previa_limpieza from public, anon;
grant execute on function public.control_vista_previa_limpieza to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
