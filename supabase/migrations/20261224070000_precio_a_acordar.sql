-- Ofertas con «precio a acordar» y los dos permisos del conductor (T1). Reglas: docs/15-control-cobro-y-ayuda.md.
--
-- Una oferta sin precio lleva precio y moneda vacíos. La app 0.1.0 espera siempre un precio y se rompe con uno vacío: a ella no le llega
-- ninguno (entiende_sin_precio).
--
-- Donde solo cambian unas líneas de una función, se cambian sobre la que hay y no se copia entera: a algunas ya les cambió el texto
-- 20261224040000, y copiarlas de su archivo lo perdería. Si la función no es la esperada, la migración falla y no se aplica nada.
create or replace function pg_temp.cambiar(f regprocedure, viejo text, nuevo text) returns void language plpgsql as $$
declare
  cuerpo text := pg_get_functiondef(f);
begin
  if (length(cuerpo) - length(replace(cuerpo, viejo, ''))) <> length(viejo) then
    raise exception 'En % no está una sola vez: %', f, viejo;
  end if;
  execute replace(cuerpo, viejo, nuevo);
end $$;

-- ---------------------------------------------------------------------------------------------
-- Permisos: para todos en ajustes y, si se aparta, en la licencia de cada conductor
-- ---------------------------------------------------------------------------------------------

alter table public.ajustes
  add column precio_a_acordar boolean not null default true,
  add column tarifa_en_ficha  boolean not null default true;
comment on column public.ajustes.precio_a_acordar is 'Los conductores pueden ofertar sin precio. Apagarlo no toca lo ya enviado.';
comment on column public.ajustes.tarifa_en_ficha is 'La tarifa orientativa sale en la ficha pública. Apagarlo no la borra.';

alter table public.licencias
  add column precio_a_acordar boolean,
  add column tarifa_en_ficha  boolean;
comment on column public.licencias.precio_a_acordar is 'Vacío = como todos (ajustes). Se cambia con control_permisos().';
comment on column public.licencias.tarifa_en_ficha is 'Vacío = como todos (ajustes). Se cambia con control_permisos().';

create function public.permiso_conductor(p_usuario uuid, p_permiso text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case p_permiso
           when 'precio_a_acordar' then coalesce(l.precio_a_acordar, a.precio_a_acordar)
           when 'tarifa_en_ficha' then coalesce(l.tarifa_en_ficha, a.tarifa_en_ficha)
         end
  from public.ajustes a left join public.licencias l on l.usuario_id = p_usuario;
$$;

-- Vacío si puede todo, que es lo normal: así abrir_app() no gasta nada en decirlo.
create function public.mis_permisos()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select nullif(jsonb_strip_nulls(jsonb_build_object(
    'precio_a_acordar', nullif(public.permiso_conductor((select auth.uid()), 'precio_a_acordar'), true),
    'tarifa_en_ficha', nullif(public.permiso_conductor((select auth.uid()), 'tarifa_en_ficha'), true))), '{}');
$$;
comment on function public.mis_permisos is 'Lo que el conductor NO puede, como {"precio_a_acordar": false}. Vacío si puede todo.';

select pg_temp.cambiar('public.abrir_app(text, text, text)',
  $v$from public.mi_dia() d));$v$,
  $n$from public.mi_dia() d),
      'permisos', public.mis_permisos());$n$);

-- Quién y cuándo quedan en licencias_cambios, como cualquier otro cambio de la licencia, y salen en control_ficha().
select pg_temp.cambiar('public.apuntar_cambio_licencia()',
  $v$('sin_prueba', to_jsonb(old.sin_prueba), to_jsonb(new.sin_prueba))$v$,
  $n$('sin_prueba', to_jsonb(old.sin_prueba), to_jsonb(new.sin_prueba)),
    ('precio_a_acordar', to_jsonb(old.precio_a_acordar), to_jsonb(new.precio_a_acordar)),
    ('tarifa_en_ficha', to_jsonb(old.tarifa_en_ficha), to_jsonb(new.tarifa_en_ficha))$n$);
select pg_temp.cambiar('public.licencia_para_control(uuid)',
  $v$'telefono', l.dispositivo_id,$v$,
  $n$'precio_a_acordar', l.precio_a_acordar,
    'tarifa_en_ficha', l.tarifa_en_ficha,
    'telefono', l.dispositivo_id,$n$);

create function public.control_permisos(p_id uuid, p_cambiada_en timestamptz, p_permisos jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.licencia_a_cambiar(p_id, p_cambiada_en);
  if jsonb_typeof(p_permisos) is distinct from 'object' or p_permisos = '{}' or exists (
    select 1 from jsonb_each(p_permisos) x
    where x.key not in ('precio_a_acordar', 'tarifa_en_ficha') or jsonb_typeof(x.value) not in ('boolean', 'null')
  ) then
    raise exception 'Cada permiso es permitir, prohibir o como todos' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from public.perfiles p where p.id = p_id and p.rol = 'conductor') then
    raise exception 'Estos permisos son solo para conductores' using errcode = 'invalid_parameter_value';
  end if;
  update public.licencias l
     set precio_a_acordar = case when p_permisos ? 'precio_a_acordar'
                                 then (p_permisos ->> 'precio_a_acordar')::boolean else l.precio_a_acordar end,
         tarifa_en_ficha = case when p_permisos ? 'tarifa_en_ficha'
                                then (p_permisos ->> 'tarifa_en_ficha')::boolean else l.tarifa_en_ficha end
   where l.usuario_id = p_id;
  return public.licencia_para_control(p_id);
end;
$$;
comment on function public.control_permisos is
  'Solo admin: permite (true), prohíbe (false) o deja como todos (null) cada permiso de un conductor. Lo que no se dice no cambia.';

-- ---------------------------------------------------------------------------------------------
-- La oferta sin precio, y lo cobrado
-- ---------------------------------------------------------------------------------------------

-- Lo cobrado va aquí y no en solicitudes, que el cliente lee: las ofertas solo las leen su conductor y el administrador.
alter table public.ofertas
  alter column precio drop not null,
  alter column moneda drop not null,
  add column cobrado        numeric(10, 2) check (cobrado > 0 and cobrado <= 10000000),
  add column cobrado_moneda text check (cobrado_moneda ~ '^[A-Z]{3}$'),
  add constraint ofertas_precio_con_moneda check ((precio is null) = (moneda is null)),
  add constraint ofertas_cobrado_con_moneda check ((cobrado is null) = (cobrado_moneda is null)),
  add constraint ofertas_cobrado_sin_precio check (cobrado is null or precio is null);
comment on column public.ofertas.precio is 'Vacío, con la moneda: «a acordar».';
comment on column public.ofertas.cobrado is 'Lo que el conductor apuntó al terminar un viaje a acordar. El cliente no lo ve.';

-- La primera versión que entiende un precio vacío es la 0.2.0. Cuenta el último teléfono con el que abrió; si no se sabe, no la entiende.
create function public.entiende_sin_precio(p_usuario uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select public.version_numero(d.version_app) >= public.version_numero('0.2.0')
    from public.dispositivos d where d.usuario_id = p_usuario
    order by d.ultimo_acceso desc, d.id
    limit 1), false);
$$;

create or replace function public.enviar_oferta(
  p_id        uuid,
  p_solicitud uuid,
  p_precio    numeric,
  p_moneda    text,
  p_llega_min integer default null
)
returns table (id uuid, estado public.estado_oferta)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  yo uuid := auth.uid();
  perfil public.perfiles;
  transporte public.tipo_transporte;
  sol public.solicitudes;
  ofe public.ofertas;
  el_precio numeric := round(p_precio, 2);
  la_moneda text := upper(trim(p_moneda));
  a_acordar boolean := p_precio is null and p_moneda is null;
  metros integer;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if p_id is null then
    raise exception 'Falta el identificador de la oferta' using errcode = 'check_violation';
  end if;

  select * into sol from public.solicitudes s where s.id = p_solicitud for update;
  select * into ofe from public.ofertas o where o.id = p_id;

  if ofe.id is not null then
    if ofe.conductor_id <> yo or ofe.solicitud_id is distinct from p_solicitud then
      raise exception 'No se puede usar ese identificador: crea otro' using errcode = 'PT409';
    end if;
    if (ofe.precio, ofe.moneda, ofe.llega_min::integer) is distinct from (el_precio, la_moneda, p_llega_min) then
      raise exception 'Para cambiar la oferta hace falta un identificador nuevo' using errcode = 'PT409';
    end if;
    return query select ofe.id, ofe.estado;
    return;
  end if;

  if not a_acordar and (el_precio > 0 and el_precio <= 10000000) is not true then
    raise exception 'El precio tiene que ser mayor que 0 y como mucho 10 000 000' using errcode = 'check_violation';
  end if;
  if not a_acordar and (la_moneda ~ '^[A-Z]{3}$') is not true then
    raise exception 'La moneda son tres letras, por ejemplo CUP' using errcode = 'check_violation';
  end if;
  if p_llega_min not between 0 and 240 then
    raise exception 'Los minutos de llegada van de 0 a 240' using errcode = 'check_violation';
  end if;

  if not public.licencia_activa(yo) then
    raise exception 'Tu licencia no está activa: no puedes ofertar' using errcode = 'check_violation';
  end if;
  if a_acordar and not public.permiso_conductor(yo, 'precio_a_acordar') then
    raise exception 'Ahora hay que poner un precio en la oferta' using errcode = 'check_violation', detail = 'falta_precio';
  end if;
  select * into perfil from public.perfiles p where p.id = yo;
  select v.tipo into transporte from public.vehiculos v where v.conductor_id = yo;
  if (perfil.rol = 'conductor' and perfil.disponible) is not true then
    raise exception 'Ponte disponible para ofertar' using errcode = 'check_violation';
  end if;
  if (perfil.ubicacion_en >= now() - interval '30 minutes') is not true then
    raise exception 'Hace falta tu ubicación reciente para ofertar' using errcode = 'check_violation';
  end if;

  -- Mismo mensaje si no existe, ya se cerró, no le corresponde o aún la ve solo el elegido: no se cuenta nada de solicitudes ajenas.
  metros := public.distancia_aproximada(sol.origen, perfil.ubicacion);
  if (sol.estado = 'abierta'
      and sol.caduca_en > now()
      and sol.cliente_id <> yo
      and sol.ciudad = perfil.ciudad
      and (sol.tipo is null or sol.tipo = transporte)
      and metros <= 10000
      and not exists (
        select 1 from public.pedidos_preferidos x
        where x.solicitud_id = sol.id and x.conductor_id <> yo and x.hasta > now()
      )) is not true then
    raise exception 'Esa solicitud ya no está disponible' using errcode = 'PT404';
  end if;
  -- Se le dice en el momento: si no, esperaría una respuesta a algo que el cliente no ve. Su oferta anterior, si la hay, sigue.
  if a_acordar and not public.entiende_sin_precio(sol.cliente_id) then
    raise exception 'La app de este cliente es antigua y no entiende «a acordar»: ponle un precio'
      using errcode = 'check_violation', detail = 'falta_precio';
  end if;

  if (select count(*) from public.ofertas o where o.solicitud_id = sol.id and o.conductor_id = yo) >= 10 then
    raise exception 'Ya has cambiado muchas veces tu oferta para este viaje' using errcode = 'PT409';
  end if;

  update public.ofertas o set estado = 'retirada'
  where o.solicitud_id = sol.id and o.conductor_id = yo and o.estado = 'enviada';

  insert into public.ofertas (id, solicitud_id, conductor_id, precio, moneda, llega_min, distancia_m)
  values (p_id, sol.id, yo, el_precio, la_moneda, p_llega_min, metros)
  on conflict (id) do nothing
  returning * into ofe;
  if ofe.id is null then
    raise exception 'No se puede usar ese identificador: crea otro' using errcode = 'PT409';
  end if;

  insert into public.eventos_uso (usuario_id, tipo, ubicacion) values (yo, 'oferta', perfil.ubicacion);
  perform public.avisar('cliente', sol.cliente_id, 'ofertas', sol.id);

  return query select ofe.id, ofe.estado;
end;
$$;
comment on function public.enviar_oferta is
  'Envía una oferta; con un id nuevo sustituye a la anterior. Precio y moneda vacíos: «a acordar». Repetir con el mismo id y datos devuelve la misma.';

-- Con precio primero. Las que no lo tienen, solo a quien las entiende: pudo volver a un teléfono con la app antigua.
select pg_temp.cambiar('public.ofertas_recibidas(uuid)',
  $v$order by o.distancia_m, o.creada_en$v$,
  $n$  and (o.precio is not null or public.entiende_sin_precio(s.cliente_id))
  order by o.precio is null, o.distancia_m, o.creada_en$n$);
comment on function public.ofertas_recibidas is
  'Ofertas vigentes de una solicitud propia, primero las que tienen precio y luego por cercanía, sin teléfono ni chapa. Máximo 30.';

-- Un viaje acordado, o la oferta propia, no se pueden esconder a quien abre después la app antigua: allí sale «0 A ACORDAR».
select pg_temp.cambiar('public.datos_de_viaje(uuid, uuid)',
  $v$o.precio, o.moneda, o.llega_min,$v$,
  $n$case when o.precio is null and not public.entiende_sin_precio(p_usuario) then 0 else o.precio end,
         case when o.precio is null and not public.entiende_sin_precio(p_usuario) then 'A ACORDAR' else o.moneda end,
         o.llega_min,$n$);
select pg_temp.cambiar('public.solicitudes_cercanas()',
  $v$o.precio, o.moneda, o.llega_min,$v$,
  $n$case when o.id is not null and o.precio is null and not public.entiende_sin_precio(yo.id) then 0 else o.precio end,
         case when o.id is not null and o.precio is null and not public.entiende_sin_precio(yo.id) then 'A ACORDAR' else o.moneda end,
         o.llega_min,$n$);

create function public.apuntar_cobrado(p_id uuid, p_importe numeric, p_moneda text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  sol public.solicitudes;
  ofe public.ofertas;
  el_importe numeric := round(p_importe, 2);
  la_moneda text := upper(trim(p_moneda));
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if (el_importe > 0 and el_importe <= 10000000) is not true then
    raise exception 'El importe tiene que ser mayor que 0 y como mucho 10 000 000' using errcode = 'check_violation';
  end if;
  if (la_moneda ~ '^[A-Z]{3}$') is not true then
    raise exception 'La moneda son tres letras, por ejemplo CUP' using errcode = 'check_violation';
  end if;
  select * into sol from public.solicitudes s where s.id = p_id and s.conductor_id = yo for update;
  if sol.id is null then
    raise exception 'No existe ese viaje' using errcode = 'PT404';
  end if;
  select * into ofe from public.ofertas o where o.id = sol.oferta_aceptada_id;
  if (ofe.cobrado, ofe.cobrado_moneda) = (el_importe, la_moneda) then
    return;
  end if;
  if ofe.cobrado is not null then
    raise exception 'Ya apuntaste lo que cobraste en ese viaje' using errcode = 'PT409';
  end if;
  if ofe.id is null or ofe.precio is not null then
    raise exception 'Ese viaje ya tiene su precio' using errcode = 'PT409';
  end if;
  if sol.estado <> 'completada' then
    raise exception 'Apunta lo que cobraste cuando termine el viaje' using errcode = 'PT409';
  end if;
  if sol.cerrada_en < now() - interval '7 days' then
    raise exception 'Solo se puede apuntar en los 7 días siguientes' using errcode = 'PT409';
  end if;
  update public.ofertas o set cobrado = el_importe, cobrado_moneda = la_moneda where o.id = ofe.id;
end;
$$;
comment on function public.apuntar_cobrado is
  'El conductor apunta lo que cobró en un viaje suyo terminado y sin precio, una vez y en 7 días. Repetirla igual no hace nada.';

-- Lo que no tiene importe va en su propia fila, la última, sin moneda y con 0: el viaje cuenta y no suma dinero.
create or replace function public.mi_dia()
returns table (
  moneda        text,
  viajes_hoy    integer,
  ganado_hoy    numeric,
  viajes_semana integer,
  ganado_semana numeric
)
language sql
stable
security definer
set search_path = ''
as $$
  with hoy as (
    select (now() at time zone 'America/Havana')::date as dia
  ),
  hechos as (
    select coalesce(o.moneda, o.cobrado_moneda) as moneda, coalesce(o.precio, o.cobrado) as importe,
           (s.cerrada_en at time zone 'America/Havana')::date as dia
    from public.solicitudes s
    join public.ofertas o on o.id = s.oferta_aceptada_id
    where s.conductor_id = (select auth.uid())
      and s.estado = 'completada'
      and s.cerrada_en > now() - interval '8 days'
  )
  select case when h.moneda is null and not public.entiende_sin_precio((select auth.uid())) then 'A ACORDAR' else h.moneda end,
         (count(*) filter (where h.dia = hoy.dia))::integer,
         coalesce(sum(h.importe) filter (where h.dia = hoy.dia), 0),
         count(*)::integer,
         coalesce(sum(h.importe), 0)
  from hechos h
  cross join hoy
  where h.dia >= date_trunc('week', hoy.dia::timestamp)::date
  group by h.moneda
  order by h.moneda is null, count(*) desc, h.moneda;
$$;
comment on function public.mi_dia is
  'Viajes terminados por el conductor y lo acordado o apuntado en ellos, hoy y esta semana (hora de Cuba): una fila por moneda y, sin moneda, los que no tienen importe.';

-- a_acordar distingue «no se fijó» de «ya no se sabe» (el conductor borró su cuenta). Lo apuntado, solo al conductor.
select pg_temp.cambiar('public.mis_viajes(timestamptz, uuid, timestamptz)',
  $v$'precio', o.precio,
          'moneda', o.moneda,$v$,
  $n$'precio', coalesce(o.precio, case when s.conductor_id = yo.id then o.cobrado end),
          'moneda', coalesce(o.moneda, case when s.conductor_id = yo.id then o.cobrado_moneda end),
          'a_acordar', nullif(o.id is not null and o.precio is null, false),$n$);

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se reemplazan conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function public.permiso_conductor, public.entiende_sin_precio from public, anon, authenticated;
revoke execute on function public.mis_permisos, public.control_permisos, public.apuntar_cobrado from public, anon;
grant execute on function public.mis_permisos, public.control_permisos, public.apuntar_cobrado to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
