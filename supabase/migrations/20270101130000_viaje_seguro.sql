-- Que ningún viaje acordado se pierda y que quede claro con quién se acordó (docs/08-tareas.md, N1). Lo decidió Josué el 1-1-2027.
--
-- Las apps instaladas llaman igual: lo nuevo son claves de más y dos funciones con un dato más, que solo llama quien las conoce. Contrato: docs/03-datos.md, «Viaje seguro».
set local lock_timeout = '5s';

create or replace function pg_temp.cambiar(f regprocedure, viejo text, nuevo text) returns void language plpgsql as $$
declare
  cuerpo text := pg_get_functiondef(f);
begin
  if length(cuerpo) - length(replace(cuerpo, viejo, '')) <> length(viejo) then
    raise exception '% no es la esperada: %', f, viejo;
  end if;
  execute replace(cuerpo, viejo, nuevo);
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Los ajustes
-- ---------------------------------------------------------------------------------------------

-- Sin interruptor y sin desde_version, como «limpieza»: no viaja a ningún teléfono.
insert into public.funciones (clave, orden, nombre, que_hace, con_interruptor, encendida, grupos) values
  ('acuerdos', 12, 'Viajes acordados', 'Cuántos puede tener a la vez un cliente, y cuándo se le dice que su conductor lleva rato sin señal.', false, true,
   array['Al acordar un viaje']);
-- Parado, el teléfono del conductor da señal cada 10 minutos: menos de 12 avisaría de quien está bien.
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('acuerdos', 1, 'acu_maximo', 'numero', 1, 10, '3', 'Al acordar un viaje', 'viajes', 'viaje', 'Viajes acordados a la vez por cliente',
   'A los que se pidan o acepten desde ese momento. Los ya acordados siguen.'),
  ('acuerdos', 2, 'acu_sin_senal_min', 'numero', 12, 120, '20', 'Al acordar un viaje', 'minutos', 'minuto', 'Sin señal del conductor: avisar al cliente a los',
   'Desde ese momento. Solo se le dice: puede elegirlo igual.'),
  ('limpieza', 26, 'lim_rastro_dias', 'numero', 30, 365, '90', 'Viajes y uso', 'días', 'día', 'Quién llevó a quién, de cuentas borradas',
   'Ninguna app lo enseña: solo se mira en la base, a mano, si pasa algo serio.');

update public.funciones set grupos = array['Al conductor', 'Al cliente', 'A los dos', 'Sin internet'] where clave = 'avisos';
insert into privado.campos_funcion (funcion, orden, clave, tipo, inicial, grupo, titulo, que_cambia) values
  ('avisos', 7, 'avi_cancelado', 'si_no', 'true', 'A los dos', 'El otro canceló el viaje', 'Desde ese momento.');

-- ---------------------------------------------------------------------------------------------
-- 1. Cancelaron, con la app cerrada o escondida
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('privado.avisar_telefono(public.parte_viaje, uuid, text, uuid)', $v$s.conductor_id = p_usuario and s.estado = 'asignada') then 'viaje'$v$,
  $n$s.conductor_id = p_usuario and s.estado = 'asignada') then 'viaje'
      when p_evento = 'viaje' and exists (
        select 1 from public.solicitudes s where s.id = p_cosa and s.cancelada_por = 'cliente' and s.cerrada_en = now()) then 'cancelado'$n$);
select pg_temp.cambiar('privado.avisar_telefono(public.parte_viaje, uuid, text, uuid)', $v$s.llegada_en = now()) then 'llego'$v$,
  $n$s.llegada_en = now()) then 'llego'
      when p_evento = 'viaje' and exists (
        select 1 from public.solicitudes s where s.id = p_cosa and s.cancelada_por = 'conductor' and s.cerrada_en = now()) then 'cancelado'$n$);

-- Para quien lleva un viaje: una respuesta gasta unos 65 bytes de cabeceras, y la app instalada sigue sin pagarlos.
create function public.enviar_posicion(p_lat double precision, p_lon double precision, p_auxilio boolean, p_viajes uuid[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  r jsonb := public.enviar_posicion(p_lat, p_lon, p_auxilio);
  cerrados jsonb;
begin
  select jsonb_agg(v.id) into cerrados from unnest(p_viajes[1:10]) v(id)
  where not exists (select 1 from public.solicitudes s where s.id = v.id and s.conductor_id = auth.uid() and s.estado = 'asignada');
  return case when cerrados is null then r else coalesce(r, '{}') || jsonb_build_object('cerrados', cerrados) end;
end;
$$;
comment on function public.enviar_posicion(double precision, double precision, boolean, uuid[]) is
  'Como la de p_auxilio y, de los viajes que el teléfono cree llevar (p_viajes, 10 como mucho), devuelve en «cerrados» los que ya no lleva. Vacía si siguen todos.';
revoke execute on function public.enviar_posicion(double precision, double precision, boolean, uuid[]) from public, anon;
grant execute on function public.enviar_posicion(double precision, double precision, boolean, uuid[]) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 2 y 11. Varios viajes acordados: todos a la vista, y con tope
-- ---------------------------------------------------------------------------------------------

-- «solicitud» es la única que miran las apps instaladas. Las demás van en «acordados», solo si las hay.
-- A medias no compila: se comprueba en el último cambio.
set local check_function_bodies = off;
select pg_temp.cambiar('public.abrir_app(text, text, text, text, bigint)', '  el_pedido jsonb;', '  los_pedidos jsonb;');
select pg_temp.cambiar('public.abrir_app(text, text, text, text, bigint)', $v$    select jsonb_build_object(
             'id', s.id, 'estado', s.estado,$v$,
  $n$    -- El que espera precios caduca en media hora: delante. Después, el acordado para la hora más cercana a la de ahora.
    select jsonb_agg(x.fila order by x.orden) into los_pedidos
    from (select row_number() over (order by s.estado, abs(extract(epoch from s.recogida_en - now()))) as orden, jsonb_build_object(
             'id', s.id, 'estado', s.estado,$n$);
select pg_temp.cambiar('public.abrir_app(text, text, text, text, bigint)', $v$
      into el_pedido
    from public.solicitudes s$v$, $n$ as fila
    from public.solicitudes s$n$);
select pg_temp.cambiar('public.abrir_app(text, text, text, text, bigint)', $v$    order by s.estado, s.creada_en desc
    limit 1;$v$, $n$    order by orden
    limit 11) x;$n$);
set local check_function_bodies = on;
select pg_temp.cambiar('public.abrir_app(text, text, text, text, bigint)', $v$'solicitud', el_pedido,$v$,
  $n$'solicitud', los_pedidos -> 0, 'acordados', nullif(los_pedidos - 0, '[]'),$n$);
comment on function public.abrir_app is
  'Al abrir la app: registra el arranque y devuelve perfil, licencia, si hay versión nueva y, si es cliente, su pedido en curso más urgente («solicitud») y los demás acordados («acordados»); si es conductor, su día, que no lleva viajes y las solicitudes cerca. Con p_funciones (la «v» que tiene, o 0), las funciones si cambiaron; con p_novedad (el último id que recibió, o 0), hasta 3 novedades. Lo vacío no sale.';

-- Los de hace más de 12 h quedaron olvidados, como en el resto de la app. Tampoco cuenta lo que no puede terminar ni cancelar: el domicilio que ya
-- recogieron y el que su app no le enseña.
create function privado.exigir_sitio(p_cliente uuid)
returns void
language plpgsql
stable
set search_path = ''
as $$
declare
  tope integer := (privado.valores_funcion('acuerdos') ->> 'acu_maximo')::integer;
begin
  if (select count(*) from public.solicitudes s
      where s.cliente_id = p_cliente and s.estado = 'asignada' and s.recogida_en > now() - interval '12 hours'
        and (not s.es_domicilio or privado.entiende_funcion(p_cliente, 'domicilio')
          and not exists (select 1 from public.domicilios d where d.solicitud_id = s.id and d.recogido_en is not null))) >= tope then
    raise exception 'Ya tienes % sin terminar: termina o cancela uno antes', case when tope = 1 then 'un viaje acordado' else tope || ' viajes acordados' end
      using errcode = 'PT409', detail = 'tope_acordados';
  end if;
end;
$$;
comment on function privado.exigir_sitio is 'PT409 «tope_acordados» si ese cliente ya tiene «acu_maximo» viajes acordados.';
revoke execute on function privado.exigir_sitio from public, anon, authenticated;

-- Al pedir, para no hacer trabajar a los conductores en balde. El que manda es el de aceptar. Solo hay un pedido abierto por cliente: no puede aceptar dos a la vez.
select pg_temp.cambiar('privado.crear_solicitud'::regproc::oid::regprocedure, '    perform public.caducar_solicitudes(yo);', $n$    perform public.caducar_solicitudes(yo);
    perform privado.exigir_sitio(yo);$n$);
select pg_temp.cambiar('public.aceptar_oferta(uuid)', '  recogida := greatest(', $n$  perform privado.exigir_sitio(yo);
  recogida := greatest($n$);

-- ---------------------------------------------------------------------------------------------
-- 3. De conductor a cliente, no con algo en marcha
-- ---------------------------------------------------------------------------------------------

-- 23514: es el código cuyo mensaje enseñan las apps instaladas al completar el registro.
select pg_temp.cambiar('public.completar_registro'::regproc::oid::regprocedure, '  perfil public.perfiles;', $n$  perfil public.perfiles;
  que text;$n$);
select pg_temp.cambiar('public.completar_registro'::regproc::oid::regprocedure, $v$  if p_rol = 'conductor' then$v$, $n$  if p_rol = 'cliente' then
    -- Bloqueado como en aceptar_oferta(): si le aceptan un viaje a la vez, aquí ya se ve.
    perform 1 from public.perfiles p where p.id = yo for no key update;
    select case when s.es_domicilio then 'domicilio' else 'viaje' end into que
    from public.solicitudes s
    where s.conductor_id = yo and s.estado = 'asignada' and s.recogida_en > now() - interval '12 hours'
    order by s.recogida_en limit 1;
    if not found then
      select 'ayuda' into que from public.auxilios a where a.cerrado_en is null and a.caduca_en > now() and yo in (a.conductor_id, a.ayuda_id) limit 1;
    end if;
    if que is not null then
      raise exception 'Tienes % en marcha: termínalo o cancélalo antes de pasar a cliente',
        case que when 'viaje' then 'un viaje' when 'domicilio' then 'un domicilio' else 'un pedido de ayuda' end
        using errcode = 'check_violation', detail = que;
    end if;
  end if;

  if p_rol = 'conductor' then$n$);

-- ---------------------------------------------------------------------------------------------
-- 5. Con quién se acordó
-- ---------------------------------------------------------------------------------------------

-- Aparte y no en solicitudes, que el cliente lee entera: lo que se ve lo deciden las funciones.
create table privado.viajes_acordados (
  solicitud_id uuid primary key references public.solicitudes (id) on delete cascade,
  conductor_id uuid not null references public.perfiles (id) on delete cascade,
  nombre       text,
  telefono     text,
  tipo         public.tipo_transporte,
  marca        text,
  chapa        text,
  color        text
);
comment on table privado.viajes_acordados is
  'Los datos del conductor al aceptarle, que son los que enseña el viaje aunque después los cambie; el teléfono, solo si ya no enseña ninguno. Se va con el viaje o con la cuenta del conductor.';
create index viajes_acordados_conductor on privado.viajes_acordados (conductor_id);
alter table privado.viajes_acordados enable row level security;
revoke all on privado.viajes_acordados from public, anon, authenticated;

create function privado.copiar_acordado(p_solicitud uuid)
returns void
language sql
set search_path = ''
as $$
  insert into privado.viajes_acordados (solicitud_id, conductor_id, nombre, telefono, tipo, marca, chapa, color)
  select s.id, p.id, p.nombre, p.telefono, v.tipo, v.marca, v.chapa, v.color
  from public.solicitudes s join public.perfiles p on p.id = s.conductor_id left join public.vehiculos v on v.conductor_id = p.id
  where s.id = p_solicitud
  on conflict do nothing;
$$;
revoke execute on function privado.copiar_acordado from public, anon, authenticated;
select pg_temp.cambiar('public.aceptar_oferta(uuid)', '  insert into public.eventos_uso (usuario_id, tipo, ubicacion) values (yo, ''aceptacion'', sol.origen);',
  $n$  perform privado.copiar_acordado(sol.id);
  insert into public.eventos_uso (usuario_id, tipo, ubicacion) values (yo, 'aceptacion', sol.origen);$n$);
-- Los que están en marcha ahora. Los ya hechos no la tienen y enseñan los datos de hoy, como hasta ahora.
select privado.copiar_acordado(s.id) from public.solicitudes s where s.estado = 'asignada';

select pg_temp.cambiar('public.datos_de_viaje(uuid, uuid)', 'left join public.vehiculos v on v.conductor_id = s.conductor_id and s.cliente_id = p_usuario',
  $n$left join public.vehiculos v on v.conductor_id = s.conductor_id and s.cliente_id = p_usuario
  left join privado.viajes_acordados ac on ac.solicitud_id = s.id and s.cliente_id = p_usuario$n$);
select pg_temp.cambiar('public.datos_de_viaje(uuid, uuid)', 's.conductor_id = p_usuario, otro.nombre,', 's.conductor_id = p_usuario, coalesce(ac.nombre, otro.nombre),');
-- El teléfono, el de ahora: si de verdad cambió de número, al de antes no le encontraría nadie.
select pg_temp.cambiar('public.datos_de_viaje(uuid, uuid)', 'case when s.cliente_id = otro.id or otro.telefono_visible then otro.telefono end,',
  'coalesce(case when s.cliente_id = otro.id or otro.telefono_visible then otro.telefono end, ac.telefono),');
select pg_temp.cambiar('public.datos_de_viaje(uuid, uuid)', 'v.tipo, v.marca, v.color, v.chapa,',
  'coalesce(ac.tipo, v.tipo), coalesce(ac.marca, v.marca), coalesce(ac.color, v.color), case when ac.solicitud_id is null then v.chapa else ac.chapa end,');

select pg_temp.cambiar('public.viaje_contacto(uuid)', 'left join public.vehiculos v on v.conductor_id = s.conductor_id and s.cliente_id = yo.id',
  $n$left join public.vehiculos v on v.conductor_id = s.conductor_id and s.cliente_id = yo.id
  left join privado.viajes_acordados ac on ac.solicitud_id = s.id and s.cliente_id = yo.id$n$);
select pg_temp.cambiar('public.viaje_contacto(uuid)', 'v.tipo, v.marca, v.color,', 'coalesce(ac.tipo, v.tipo), coalesce(ac.marca, v.marca), coalesce(ac.color, v.color),');
select pg_temp.cambiar('public.viaje_contacto(uuid)', 'case when otro.ficha_chapa then v.chapa end',
  'case when otro.ficha_chapa then case when ac.solicitud_id is null then v.chapa else ac.chapa end end');

select pg_temp.cambiar('public.mis_viajes(timestamptz, uuid, timestamptz, integer)', $v$'nombre', otro.nombre,$v$,
  $n$'nombre', coalesce((select ac.nombre from privado.viajes_acordados ac where ac.solicitud_id = s.id and s.cliente_id = yo.id), otro.nombre),$n$);

-- ---------------------------------------------------------------------------------------------
-- 4. Quién llevó a quién, al borrar la cuenta
-- ---------------------------------------------------------------------------------------------

-- Sin identificadores de cuentas: no sirve para seguir a nadie, solo para responder por un viaje.
create table privado.rastro_viajes (
  solicitud_id       uuid primary key,
  estado             public.estado_solicitud not null,
  fecha              timestamptz not null,
  conductor_nombre   text,
  conductor_telefono text,
  conductor_chapa    text,
  cliente_nombre     text,
  cliente_telefono   text,
  borrada_en         timestamptz not null default now()
);
comment on table privado.rastro_viajes is
  'Quién llevó a quién en los viajes de una cuenta borrada, por si pasó algo serio. Ninguna app ni función lo devuelve: se consulta a mano, en la base. Se borra solo a los «lim_rastro_dias».';
alter table privado.rastro_viajes enable row level security;
revoke all on privado.rastro_viajes from public, anon, authenticated;

create function privado.dejar_rastro(p_usuario uuid)
returns void
language sql
set search_path = ''
as $$
  insert into privado.rastro_viajes (solicitud_id, estado, fecha, conductor_nombre, conductor_telefono, conductor_chapa, cliente_nombre, cliente_telefono)
  select s.id, s.estado, coalesce(s.recogida_en, s.creada_en), coalesce(ac.nombre, d.nombre), coalesce(ac.telefono, d.telefono),
         case when ac.solicitud_id is null then v.chapa else ac.chapa end, c.nombre, c.telefono
  from public.solicitudes s
  join public.perfiles c on c.id = s.cliente_id
  join public.perfiles d on d.id = s.conductor_id
  left join public.vehiculos v on v.conductor_id = d.id
  left join privado.viajes_acordados ac on ac.solicitud_id = s.id
  where p_usuario in (s.cliente_id, s.conductor_id)
  on conflict do nothing;
$$;
revoke execute on function privado.dejar_rastro from public, anon, authenticated;
select pg_temp.cambiar('public.borrar_mi_cuenta()', '  update public.solicitudes set conductor_id = null, oferta_aceptada_id = null where conductor_id = yo;',
  $n$  perform privado.dejar_rastro(yo);
  update public.solicitudes set conductor_id = null, oferta_aceptada_id = null where conductor_id = yo;$n$);

select pg_temp.cambiar('privado.reglas_limpieza()', $v$(32, 'lim_borradores_dias', true,$v$,
  $n$(43, 'lim_rastro_dias', true, 'privado.rastro_viajes', 'delete from privado.rastro_viajes x', 'x.borrada_en < $1'),
    (32, 'lim_borradores_dias', true,$n$);
-- Con su propia tarea: si otra limpieza falla, esta se hace igual.
select cron.schedule('olvidar-rastro', '26,56 7 * * *', $$select privado.olvidar_lo_viejo('lim_rastro_dias', 5000)$$);

-- ---------------------------------------------------------------------------------------------
-- 7. Lo escrito a mano, solo al elegido
-- ---------------------------------------------------------------------------------------------

-- El barrio o el sitio conocido los pone el teléfono del conductor con su mapa, sin gastar datos, a partir de los dos puntos redondeados.
select pg_temp.cambiar('public.solicitudes_cercanas(uuid)', 's.punto_referencia, case when not s.es_domicilio then s.destino_texto end, s.hora_recogida, s.nota,',
  $n$s.ciudad, case when not s.es_domicilio and s.destino is null and s.destino_texto is not null then 'Lo sabrás si te elige' end, s.hora_recogida, null::text,$n$);
comment on function public.solicitudes_cercanas is
  'Solicitudes abiertas para el transporte del conductor, sea cual sea su ciudad, hasta privado.metros_de_cerca() más los km de su nivel, con recogida y destino redondeados a ~150 m y su última oferta; primero las que le eligieron a él (para_ti), con los segundos de ventaja que le quedan (ventaja_s). Nada de lo que escribió el cliente: «referencia» es la ciudad y «nota» va vacía. «domicilio», solo si lo es y él los lleva. De 20 en 20, las que siguen a p_tras; a las apps que no entienden domicilios, 30.';

-- ---------------------------------------------------------------------------------------------
-- 9. El elegido lleva rato sin señal
-- ---------------------------------------------------------------------------------------------

-- Sin valor por defecto: con él, la API no sabría a cuál de las dos llama una app instalada.
create function public.aceptar_oferta(p_id uuid, p_sin_senal boolean)
returns setof public.viaje
language plpgsql
security definer
set search_path = ''
as $$
declare
  libre boolean;
  visto timestamptz;
  hace integer;
begin
  -- Solo de una suya y sin aceptar: de lo demás ya contesta la de siempre.
  if p_sin_senal is not true then
    select p.disponible, p.ubicacion_en into libre, visto
    from public.ofertas o
    join public.solicitudes s on s.id = o.solicitud_id
    join public.perfiles p on p.id = o.conductor_id
    where o.id = p_id and o.estado = 'enviada' and s.cliente_id = auth.uid() and s.estado = 'abierta';
    if found then
      hace := floor(extract(epoch from now() - visto) / 60);
      if not libre then
        raise exception 'Ese conductor ya no está disponible. Puedes elegirlo igual o elegir otro precio'
          using errcode = 'PT409', detail = 'no_disponible', hint = coalesce(hace::text, '');
      elsif coalesce(hace >= (privado.valores_funcion('acuerdos') ->> 'acu_sin_senal_min')::integer, true) then
        raise exception 'No vemos a ese conductor desde hace %. Puedes elegirlo igual o elegir otro precio', coalesce(hace || ' min', 'rato')
          using errcode = 'PT409', detail = 'sin_senal', hint = coalesce(hace::text, '');
      end if;
    end if;
  end if;
  return query select * from public.aceptar_oferta(p_id);
end;
$$;
comment on function public.aceptar_oferta(uuid, boolean) is
  'Como aceptar_oferta(p_id), pero con p_sin_senal falso no acepta si el conductor ya no está disponible o lleva «acu_sin_senal_min» sin dar señal: PT409 con detail «no_disponible» o «sin_senal» y los minutos en hint. Con p_sin_senal cierto, el cliente ya lo sabe y acepta.';
revoke execute on function public.aceptar_oferta(uuid, boolean) from public, anon;
grant execute on function public.aceptar_oferta(uuid, boolean) to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
