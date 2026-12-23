-- Tarifas, a quién se le aplican, lo que debe cada conductor y los datos para pagar (P1). Reglas: docs/15-control-cobro-y-ayuda.md.
--
-- Cuándo toca pagar lo siguen diciendo plazo_licencia(), situacion_licencia() y llega_al_minimo(): aquí solo se usa. Lo que se debe
-- se copia de la tarifa al nacer la deuda: cambiar la tarifa después no lo cambia, salvo que pasen 30 días.
set local lock_timeout = '5s';

-- Cambia un trozo de una función sobre la que hay, no copiada de su archivo: otras migraciones también la tocan.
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
-- Tarifas
-- ---------------------------------------------------------------------------------------------

create table public.tarifas (
  -- Lo crea la app de control: repetir el envío no crea otra.
  id        uuid primary key,
  nombre    text not null check (char_length(nombre) between 2 and 40 and nombre = btrim(nombre)),
  importe   numeric(10, 2) not null check (importe > 0),
  moneda    text not null default 'CUP' check (moneda = 'CUP'),
  cada_dias integer not null check (cada_dias between 1 and 366),
  -- Preparada para clientes; control_guardar_tarifa() aún no lo deja.
  para      public.rol_usuario not null default 'conductor',
  general   boolean not null default false,
  archivada boolean not null default false,
  creada_en timestamptz not null default now(),
  check (not (general and archivada))
);
comment on table public.tarifas is 'Lo que se cobra y cada cuántos días. La general es la de quien no tiene otra puesta.';
create unique index tarifas_una_general on public.tarifas (para) where general;

alter table public.licencias add column tarifa_id uuid references public.tarifas (id);
comment on column public.licencias.tarifa_id is 'Vacía = la general.';
create index licencias_tarifa on public.licencias (tarifa_id) where tarifa_id is not null;

create table public.asignaciones_tarifa (
  id        uuid primary key,
  -- Vacía: volver a la general.
  tarifa_id uuid references public.tarifas (id),
  quien     uuid references auth.users (id) on delete set null,
  correo    text,
  creada_en timestamptz not null default now()
);
comment on table public.asignaciones_tarifa is 'Cada vez que se le puso una tarifa a varios: quién y cuándo.';
create index asignaciones_tarifa_creada_en on public.asignaciones_tarifa (creada_en desc);

create table public.asignaciones_tarifa_usuarios (
  asignacion_id uuid not null references public.asignaciones_tarifa (id) on delete cascade,
  usuario_id    uuid not null references public.perfiles (id) on delete cascade,
  antes         uuid references public.tarifas (id),
  deshecha_en   timestamptz,
  primary key (asignacion_id, usuario_id)
);
comment on table public.asignaciones_tarifa_usuarios is 'Qué tarifa tenía cada uno antes, para poder deshacer.';
create index asignaciones_tarifa_usuarios_usuario on public.asignaciones_tarifa_usuarios (usuario_id);

-- ---------------------------------------------------------------------------------------------
-- Lo que debe cada conductor
-- ---------------------------------------------------------------------------------------------

create table public.pagos_esperados (
  id         uuid primary key default gen_random_uuid(),
  usuario_id uuid not null references public.perfiles (id) on delete cascade,
  tarifa_id  uuid not null references public.tarifas (id),
  nombre     text not null,
  importe    numeric(10, 2) not null,
  moneda     text not null,
  dias       integer not null,
  estado     text not null default 'abierto' check (estado in ('abierto', 'pagado')),
  creado_en  timestamptz not null default now(),
  -- Cuándo dijo el conductor que ya pagó.
  avisado_en timestamptz
);
comment on table public.pagos_esperados is 'Lo que debe un conductor, copiado de su tarifa cuando le tocó o dijo que pagaba. Uno abierto por persona.';
create unique index pagos_esperados_abierto on public.pagos_esperados (usuario_id) where estado = 'abierto';
create index pagos_esperados_usuario on public.pagos_esperados (usuario_id);

-- A dónde se paga. Fuera de «public»: la API no la ve.
create table privado.datos_cobro (
  unica    boolean primary key default true check (unica),
  tarjeta  text check (tarjeta ~ '^\d{16}$'),
  titular  text check (char_length(titular) between 3 and 60),
  -- El que pide Transfermóvil para avisar a quien cobra.
  telefono text check (telefono ~ '^\d{8}$'),
  -- Con el código del país.
  whatsapp text check (whatsapp ~ '^\d{10,15}$')
);
insert into privado.datos_cobro default values;

-- Solo se leen y se escriben con las funciones de abajo.
alter table public.tarifas enable row level security;
alter table public.asignaciones_tarifa enable row level security;
alter table public.asignaciones_tarifa_usuarios enable row level security;
alter table public.pagos_esperados enable row level security;
alter table privado.datos_cobro enable row level security;
revoke all on public.tarifas, public.asignaciones_tarifa, public.asignaciones_tarifa_usuarios, public.pagos_esperados,
  privado.datos_cobro from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Piezas internas
-- ---------------------------------------------------------------------------------------------

-- Todo lo que mueve dinero, tarifas o deudas empieza por aquí, antes de tocar otra cosa: va de uno en uno y nadie se bloquea con nadie.
-- Quien solo lee los ajustes no espera.
create function public.turno_de_cobro()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform 1 from public.ajustes a where a.unica for update;
end;
$$;

-- Lo que falta para poder cobrar, haya fecha o no. Vacío: no falta nada.
create function public.falta_dato_cobro()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_agg(x.que order by x.que)
  from privado.datos_cobro d
  cross join lateral (values
    ('tarifa', exists (select 1 from public.tarifas t where t.general and t.para = 'conductor')),
    ('tarjeta', d.tarjeta is not null),
    ('telefono', d.telefono is not null)) x(que, esta)
  where not x.esta;
$$;

-- No se pone una fecha de cobro sin tener con qué pagar.
select pg_temp.cambiar('public.control_cambiar_ajustes(jsonb)', 'select array_agg(k) into claves from jsonb_object_keys(cambios) k',
  $n$if nuevos.cobro_desde is distinct from viejos.cobro_desde and nuevos.cobro_desde is not null and public.falta_dato_cobro() is not null then
    raise exception 'Antes de cobrar falta poner: %', (
      select string_agg(case x when 'tarifa' then 'la tarifa general' when 'tarjeta' then 'la tarjeta' else 'el teléfono' end, ', ')
      from jsonb_array_elements_text(public.falta_dato_cobro()) x) using errcode = 'PT409', detail = 'falta_dato_cobro';
  end if;

  select array_agg(k) into claves from jsonb_object_keys(cambios) k$n$);
-- Y si aun así falta algo, nadie para por no pagar.
select pg_temp.cambiar('public.situacion_licencia(uuid)', $v$then 'numero_repetido' else 'sin_pagar' end$v$,
  $n$then 'numero_repetido' when (select public.falta_dato_cobro()) is not null then null else 'sin_pagar' end$n$);

-- Faltó un dato con el cobro en marcha y ya está: quien no pudo pagar mientras tanto vuelve a tener los días de margen enteros.
create function public.reponer_margen()
returns void
language sql
security definer
set search_path = ''
as $$
  update public.licencias l
     set hasta = x.vence, mes_decidido = case when l.mes_decidido = x.antes then x.vence else l.mes_decidido end
  from (
    select o.id, z.vence as antes, z.vence + (now() + make_interval(days => a.dias_margen) - z.pausa) as vence
    from public.licencias o
    cross join public.ajustes a
    cross join lateral public.plazo_licencia(o, a) z
    where a.cobro_desde <= now() and o.conductor_desde is not null and z.pausa < now() + make_interval(days => a.dias_margen)
      and (select s.causa from public.situacion_licencia(o.usuario_id) s) is distinct from 'numero_repetido'
  ) x
  where l.id = x.id;
$$;

-- La que se le aplicará en su próximo pago. Sin ninguna, no devuelve nada.
create function public.tarifa_de(p_usuario uuid)
returns setof public.tarifas
language sql
stable
security definer
set search_path = ''
as $$
  select t.* from public.licencias l
  join public.tarifas t on case when l.tarifa_id is null then t.general and t.para = 'conductor' else t.id = l.tarifa_id end
  where l.usuario_id = p_usuario;
$$;

-- Lo que ve el conductor, igual aquí que en la vista previa.
create function public.mensaje_tarifa(t public.tarifas)
returns text
language sql
stable
set search_path = ''
as $$
  select format('Tu plan es «%s»: %s %s cada %s.', t.nombre, trim_scale(t.importe), t.moneda,
                case when t.cada_dias = 1 then 'día' else t.cada_dias || ' días' end);
$$;

-- ¿Se le pide ya que pague? En los últimos días, en el margen y en pausa por no pagar, si llegó al mínimo.
create function public.le_toca_pagar(p_usuario uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select a.cobro_desde <= now()
           and (s.causa is null or s.causa in ('sin_pagar', 'pago_en_revision'))
           and s.vence - make_interval(days => (select max(x) from unnest(a.dias_aviso) x)) <= now()
           and public.llega_al_minimo(p_usuario, s.vence)
           and public.falta_dato_cobro() is null
    from public.ajustes a cross join lateral public.situacion_licencia(p_usuario) s), false);
$$;

-- La regla vivía dentro de verificar_licencia(): ahora está en un solo sitio.
select pg_temp.cambiar('public.verificar_licencia(text)',
  $v$when s.vence - make_interval(days => (select max(x) from unnest(a.dias_aviso) x)) <= now()
           and public.llega_al_minimo(l.usuario_id, s.vence)$v$,
  'when public.le_toca_pagar(l.usuario_id)');

-- Lo que debe; si aún no estaba apuntado, lo apunta con la tarifa de ahora. Vacío si no hay tarifa. El precio se le guarda 30 días:
-- después, si la tarifa cambió, debe la de ahora.
create function public.esperar_pago(p_usuario uuid)
returns public.pagos_esperados
language plpgsql
security definer
set search_path = ''
as $$
declare
  e public.pagos_esperados;
begin
  select * into e from public.pagos_esperados x where x.usuario_id = p_usuario and x.estado = 'abierto';
  if found then
    if e.creado_en < now() - interval '30 days' then
      update public.pagos_esperados x
         set tarifa_id = t.id, nombre = t.nombre, importe = t.importe, moneda = t.moneda, dias = t.cada_dias, creado_en = now()
      from public.tarifa_de(p_usuario) t
      where x.id = e.id and (x.nombre, x.importe, x.moneda, x.dias) is distinct from (t.nombre, t.importe, t.moneda, t.cada_dias)
      returning x.* into e;
      if not found then
        select * into e from public.pagos_esperados x where x.usuario_id = p_usuario and x.estado = 'abierto';
      end if;
    end if;
    return e;
  end if;
  insert into public.pagos_esperados (usuario_id, tarifa_id, nombre, importe, moneda, dias)
  select p_usuario, t.id, t.nombre, t.importe, t.moneda, t.cada_dias from public.tarifa_de(p_usuario) t
  on conflict (usuario_id) where estado = 'abierto' do nothing
  returning * into e;
  if not found then
    select * into e from public.pagos_esperados x where x.usuario_id = p_usuario and x.estado = 'abierto';
  end if;
  return e;
end;
$$;

-- Apunta lo que debe cada uno cuando le toca y olvida lo que ya no se debe (se le alargó, o dijo que pagaba por adelantado y no pagó).
create function public.preparar_pagos()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.turno_de_cobro();
  delete from public.pagos_esperados e
  where e.estado = 'abierto' and coalesce(e.avisado_en, e.creado_en) < now() - interval '7 days'
    and not public.le_toca_pagar(e.usuario_id);
  perform public.esperar_pago(l.usuario_id)
  from public.licencias l
  cross join public.ajustes a
  cross join lateral public.plazo_licencia(l, a) z
  where a.cobro_desde <= now() and l.conductor_desde is not null and l.estado <> 'desactivada'
    and z.vence - make_interval(days => (select max(x) from unnest(a.dias_aviso) x)) <= now()
    and not exists (select 1 from public.pagos_esperados e where e.usuario_id = l.usuario_id and e.estado = 'abierto')
    and public.le_toca_pagar(l.usuario_id);
end;
$$;
select cron.schedule('preparar-pagos', '5-55/10 * * * *', 'select public.preparar_pagos()');

revoke execute on function public.turno_de_cobro, public.falta_dato_cobro, public.reponer_margen, public.tarifa_de, public.mensaje_tarifa, public.le_toca_pagar, public.esperar_pago, public.preparar_pagos
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Tarifas desde la app de control
-- ---------------------------------------------------------------------------------------------

create function public.control_tarifas()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  return (
    with cuantos as (
      select l.tarifa_id, count(*) as n
      from public.licencias l join public.perfiles p on p.id = l.usuario_id and p.rol = 'conductor'
      where l.conductor_desde is not null group by l.tarifa_id
    )
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'id', t.id, 'nombre', t.nombre, 'importe', trim_scale(t.importe), 'moneda', t.moneda, 'cada_dias', t.cada_dias,
             'para', t.para, 'general', nullif(t.general, false), 'archivada', nullif(t.archivada, false),
             'personas', coalesce((select sum(c.n) from cuantos c where c.tarifa_id = t.id or t.general and c.tarifa_id is null), 0),
             'mensaje', public.mensaje_tarifa(t)))
           order by t.archivada, t.general desc, t.nombre, t.id), '[]')
    from public.tarifas t);
end;
$$;
comment on function public.control_tarifas is 'Solo admin: las tarifas y cuántos conductores tiene cada una.';

-- p_datos: lo que cambia de nombre, importe, moneda, cada_dias, para, general y archivada.
create function public.control_guardar_tarifa(p_id uuid, p_datos jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  vieja public.tarifas;
  nueva public.tarifas;
  existia boolean;
  faltaba boolean;
begin
  perform public.solo_admin();
  if p_id is null or jsonb_typeof(p_datos) is distinct from 'object' or exists (
    select 1 from jsonb_object_keys(p_datos) k
    where k <> all (array['nombre', 'importe', 'moneda', 'cada_dias', 'para', 'general', 'archivada'])) then
    raise exception 'Esa tarifa no se entiende' using errcode = 'invalid_parameter_value';
  end if;
  if p_datos ->> 'para' <> 'conductor' then
    raise exception 'Por ahora solo pagan los conductores' using errcode = 'invalid_parameter_value';
  end if;
  perform public.turno_de_cobro();
  faltaba := public.falta_dato_cobro() is not null;
  select * into vieja from public.tarifas t where t.id = p_id for update;
  existia := found;
  if not existia then
    vieja := jsonb_populate_record(null::public.tarifas, jsonb_build_object('id', p_id, 'moneda', 'CUP', 'para', 'conductor',
      'general', false, 'archivada', false, 'creada_en', now()));
  end if;
  nueva := jsonb_populate_record(vieja, p_datos);
  nueva.nombre := btrim(nueva.nombre);
  if existia and to_jsonb(vieja) = to_jsonb(nueva) then
    return public.control_tarifas();
  end if;
  if vieja.general and not nueva.general then
    raise exception 'Siempre tiene que haber una general: pon otra en su lugar' using errcode = 'PT409';
  end if;
  if nueva.archivada and exists (select 1 from public.licencias l where l.tarifa_id = p_id) then
    raise exception 'Hay conductores con esa tarifa: ponles otra antes' using errcode = 'PT409';
  end if;

  -- A quien ya le toca pagar, con lo de antes.
  perform public.preparar_pagos();
  if nueva.general and not vieja.general then
    update public.tarifas t set general = false where t.general and t.para = nueva.para;
  end if;
  insert into public.tarifas select (nueva).*
  on conflict (id) do update set nombre = excluded.nombre, importe = excluded.importe, moneda = excluded.moneda,
    cada_dias = excluded.cada_dias, para = excluded.para, general = excluded.general, archivada = excluded.archivada;
  insert into public.ajustes_cambios (clave, antes, despues, quien, correo)
  values ('tarifa', case when existia then to_jsonb(vieja) - 'id' - 'creada_en' end,
          (select to_jsonb(t) - 'id' - 'creada_en' from public.tarifas t where t.id = p_id), auth.uid(), auth.jwt() ->> 'email');
  if faltaba and public.falta_dato_cobro() is null then
    perform public.reponer_margen();
  end if;
  return public.control_tarifas();
end;
$$;
comment on function public.control_guardar_tarifa is
  'Solo admin: crea o cambia una tarifa. Vale para los pagos siguientes: lo que alguien ya debe o pagó no cambia.';

-- ---------------------------------------------------------------------------------------------
-- Poner una tarifa a varios
-- ---------------------------------------------------------------------------------------------

-- El filtro «tarifa» (su id o «general») y la página -1: todos, sin pasar de 1001. La usa personas_a_asignar().
select pg_temp.cambiar('public.control_conductores(jsonb, text, integer)', $v$'min_viajes', 'min_llamadas']))$v$,
  $n$'min_viajes', 'min_llamadas', 'tarifa']))$n$);
select pg_temp.cambiar('public.control_conductores(jsonb, text, integer)', $v$and (not f ? 'causa' or s.causa = f ->> 'causa')$v$,
  $n$and (not f ? 'causa' or s.causa = f ->> 'causa')
        and (not f ? 'tarifa' or coalesce(l.tarifa_id::text, 'general') = f ->> 'tarifa')$n$);
select pg_temp.cambiar('public.control_conductores(jsonb, text, integer)', '::bigint * 20 limit 21',
  '::bigint * 20 limit case when p_pagina = -1 then 1001 else 21 end');
select pg_temp.cambiar('public.control_conductores(jsonb, text, integer)', 'filter (where x.fila <= 20)',
  'filter (where x.fila <= 20 or p_pagina = -1)');

-- La licencia: su tarifa, si no es la general.
select pg_temp.cambiar('public.licencia_para_control(uuid)', $v$'telefono', l.dispositivo_id,$v$,
  $n$'telefono', l.dispositivo_id,
    'tarifa', (select t.nombre from public.tarifas t where t.id = l.tarifa_id),$n$);
select pg_temp.cambiar('public.apuntar_cambio_licencia()', $v$('sin_prueba', to_jsonb(old.sin_prueba), to_jsonb(new.sin_prueba))$v$,
  $n$('sin_prueba', to_jsonb(old.sin_prueba), to_jsonb(new.sin_prueba)),
    ('tarifa', (select to_jsonb(t.nombre) from public.tarifas t where t.id = old.tarifa_id),
               (select to_jsonb(t.nombre) from public.tarifas t where t.id = new.tarifa_id))$n$);

-- Una lista o un filtro de control_conductores(), nunca los dos. que: vacío si se le cambia. desde: su primer pago con ella.
create function public.personas_a_asignar(p_tarifa uuid, p_usuarios uuid[], p_filtros jsonb)
returns table (usuario_id uuid, antes uuid, que text, debe boolean, desde timestamptz)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  ids uuid[] := p_usuarios;
begin
  perform public.solo_admin();
  if num_nulls(p_usuarios, p_filtros) <> 1 or p_filtros ->> 'rol' <> 'conductor' then
    raise exception 'Hace falta una lista o un filtro de conductores' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from public.tarifas t
                 where case when p_tarifa is null then t.general else t.id = p_tarifa and not t.archivada end) then
    raise exception 'Esa tarifa no existe' using errcode = 'PT404';
  end if;
  if p_filtros is not null then
    select array_agg((f ->> 'id')::uuid) into ids
    from jsonb_array_elements(public.control_conductores(p_filtros, 'nombre', -1) -> 'filas') f;
  end if;
  if cardinality(ids) > 1000 then
    raise exception 'Son más de 1000: elige menos o cambia la tarifa general' using errcode = 'invalid_parameter_value';
  end if;
  return query
    select u.id, l.tarifa_id,
           case when l.conductor_desde is null or p.rol <> 'conductor' then 'no_conductor'
                when l.tarifa_id is not distinct from p_tarifa then 'ya_la_tiene' end,
           e.id is not null,
           case when a.cobro_desde is not null then
             -- Quien está en pausa empieza cuando pague.
             case when z.pausa > now() then z.vence else now() end + make_interval(days => coalesce(e.dias, 0)) end
    from (select distinct x as id from unnest(ids) x where x is not null) u
    cross join public.ajustes a
    left join public.perfiles p on p.id = u.id
    left join public.licencias l on l.usuario_id = u.id
    left join lateral public.plazo_licencia(l, a) z on l.id is not null
    left join public.pagos_esperados e on e.usuario_id = u.id and e.estado = 'abierto'
    order by u.id;
end;
$$;

create function public.control_vista_previa_tarifa(p_tarifa uuid, p_usuarios uuid[] default null, p_filtros jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  perform public.preparar_pagos();
  return (
    select jsonb_strip_nulls(jsonb_build_object(
      'personas', count(*) filter (where x.que is null),
      'ya_la_tienen', nullif(count(*) filter (where x.que = 'ya_la_tiene'), 0),
      'no_conductores', nullif(count(*) filter (where x.que = 'no_conductor'), 0),
      'deben_la_anterior', nullif(count(*) filter (where x.que is null and x.debe), 0),
      'desde', date_trunc('second', min(x.desde) filter (where x.que is null)),
      'hasta', date_trunc('second', max(x.desde) filter (where x.que is null)),
      'mensaje', (select public.mensaje_tarifa(t) from public.tarifas t
                  where case when p_tarifa is null then t.general else t.id = p_tarifa end)))
    from public.personas_a_asignar(p_tarifa, p_usuarios, p_filtros) x);
end;
$$;
comment on function public.control_vista_previa_tarifa is
  'Solo admin: a cuántos se les cambiaría la tarifa, entre qué fechas la pagarían por primera vez y qué mensaje verían.';

create function public.resumen_asignacion(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', x.id, 'creada_en', date_trunc('second', x.creada_en), 'correo', x.correo,
    'tarifa', (select t.nombre from public.tarifas t where t.id = x.tarifa_id),
    'personas', count(u.usuario_id), 'devueltas', nullif(count(u.deshecha_en), 0)))
  from public.asignaciones_tarifa x
  left join public.asignaciones_tarifa_usuarios u on u.asignacion_id = x.id
  where x.id = p_id
  group by x.id;
$$;

-- p_cuantos: las «personas» de la vista previa. Si ya no son las mismas, no se cambia nada.
create function public.control_asignar_tarifa(
  p_id       uuid,
  p_tarifa   uuid,
  p_cuantos  integer,
  p_usuarios uuid[] default null,
  p_filtros  jsonb default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  ids uuid[];
begin
  perform public.solo_admin();
  if p_id is null then
    raise exception 'Falta el identificador' using errcode = 'invalid_parameter_value';
  end if;
  -- Ni la archivan ni cambia la general mientras tanto.
  perform public.turno_de_cobro();
  -- Ya estaba: es la misma orden repetida tras un corte.
  if exists (select 1 from public.asignaciones_tarifa x where x.id = p_id) then
    return public.resumen_asignacion(p_id);
  end if;
  perform public.preparar_pagos();
  select coalesce(array_agg(x.usuario_id order by x.usuario_id), '{}') into ids
  from public.personas_a_asignar(p_tarifa, p_usuarios, p_filtros) x where x.que is null;
  if cardinality(ids) is distinct from p_cuantos then
    raise exception 'Ahora serían % personas: vuelve a mirarlo', cardinality(ids) using errcode = 'PT409';
  end if;
  insert into public.asignaciones_tarifa (id, tarifa_id, quien, correo) values (p_id, p_tarifa, auth.uid(), auth.jwt() ->> 'email');
  -- En orden fijo, para no bloquearse con otra orden.
  perform 1 from public.licencias l where l.usuario_id = any (ids) order by l.usuario_id for update;
  insert into public.asignaciones_tarifa_usuarios (asignacion_id, usuario_id, antes)
  select p_id, l.usuario_id, l.tarifa_id from public.licencias l where l.usuario_id = any (ids);
  update public.licencias l set tarifa_id = p_tarifa where l.usuario_id = any (ids);
  return public.resumen_asignacion(p_id);
end;
$$;
comment on function public.control_asignar_tarifa is
  'Solo admin: pone una tarifa (vacía = la general) a una lista o a un filtro, hasta 1000. Repetir la misma orden no hace nada.';

create function public.control_deshacer_asignacion(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  la public.asignaciones_tarifa;
begin
  perform public.solo_admin();
  perform public.turno_de_cobro();
  select * into la from public.asignaciones_tarifa x where x.id = p_id;
  if not found then
    raise exception 'Ese cambio de tarifa no existe' using errcode = 'PT404';
  end if;
  perform 1 from public.licencias l
  where l.usuario_id in (select u.usuario_id from public.asignaciones_tarifa_usuarios u where u.asignacion_id = p_id)
  order by l.usuario_id for update;
  -- Solo a quien sigue con ella: lo que se le pusiera después manda. Ni se vuelve a una ya archivada.
  with vuelven as (
    update public.licencias l set tarifa_id = u.antes
    from public.asignaciones_tarifa_usuarios u
    where u.asignacion_id = p_id and u.deshecha_en is null and l.usuario_id = u.usuario_id
      and l.tarifa_id is not distinct from la.tarifa_id
      and not exists (select 1 from public.tarifas t where t.id = u.antes and t.archivada)
    returning l.usuario_id
  ), marcadas as (
    update public.asignaciones_tarifa_usuarios u set deshecha_en = now()
    from vuelven v where u.asignacion_id = p_id and u.usuario_id = v.usuario_id
  )
  -- Lo que nació con la tarifa equivocada, si aún no ha dicho que pagó.
  delete from public.pagos_esperados e using vuelven v
  where e.usuario_id = v.usuario_id and e.estado = 'abierto' and e.avisado_en is null and e.creado_en > la.creada_en;
  perform public.preparar_pagos();
  return public.resumen_asignacion(p_id);
end;
$$;
comment on function public.control_deshacer_asignacion is 'Solo admin: devuelve su tarifa de antes a quienes siguen con la que puso esa orden.';

create function public.control_asignaciones()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  return (select coalesce(jsonb_agg(public.resumen_asignacion(x.id) order by x.creada_en desc, x.id), '[]')
          from (select * from public.asignaciones_tarifa order by creada_en desc, id limit 10) x);
end;
$$;
comment on function public.control_asignaciones is 'Solo admin: las 10 últimas veces que se puso una tarifa a varios, para poder deshacerlas.';

-- ---------------------------------------------------------------------------------------------
-- A dónde se paga
-- ---------------------------------------------------------------------------------------------

-- Sin p_cambios solo los devuelve. En el historial, de cada número solo sus cuatro últimas cifras.
create function public.control_datos_cobro(p_cambios jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  viejos privado.datos_cobro;
  nuevos privado.datos_cobro;
  faltaba boolean;
begin
  perform public.solo_admin();
  if p_cambios is not null then
    if jsonb_typeof(p_cambios) <> 'object' or exists (
      select 1 from jsonb_object_keys(p_cambios) k where k <> all (array['tarjeta', 'titular', 'telefono', 'whatsapp'])) then
      raise exception 'Hay un dato desconocido' using errcode = 'invalid_parameter_value';
    end if;
    perform public.turno_de_cobro();
    faltaba := public.falta_dato_cobro() is not null;
    select * into viejos from privado.datos_cobro d where d.unica for update;
    nuevos := jsonb_populate_record(viejos, p_cambios);
    nuevos.tarjeta := nullif(regexp_replace(nuevos.tarjeta, '[ -]', '', 'g'), '');
    nuevos.titular := nullif(btrim(nuevos.titular), '');
    nuevos.telefono := nullif(public.telefono_normal(nuevos.telefono), '');
    nuevos.whatsapp := nullif(regexp_replace(public.telefono_normal(nuevos.whatsapp), '^(\d{8})$', '53\1'), '');
    if (viejos.tarjeta is not null and nuevos.tarjeta is null or viejos.telefono is not null and nuevos.telefono is null)
       and (select a.cobro_desde is not null from public.ajustes a) then
      raise exception 'Con fecha de cobro puesta, la tarjeta y el teléfono se pueden cambiar pero no quitar' using errcode = 'PT409';
    end if;
    update privado.datos_cobro d
       set tarjeta = nuevos.tarjeta, titular = nuevos.titular, telefono = nuevos.telefono, whatsapp = nuevos.whatsapp
     where d.unica;
    insert into public.ajustes_cambios (clave, antes, despues, quien, correo)
    select 'cobro_' || n.key, privado.tapar(n.key, v.value), privado.tapar(n.key, n.value), auth.uid(), auth.jwt() ->> 'email'
    from jsonb_each_text(to_jsonb(nuevos)) n join jsonb_each_text(to_jsonb(viejos)) v using (key)
    where n.value is distinct from v.value;
    if faltaba and public.falta_dato_cobro() is null then
      perform public.reponer_margen();
    end if;
  end if;
  return (select jsonb_strip_nulls(to_jsonb(d) - 'unica') from privado.datos_cobro d);
end;
$$;
comment on function public.control_datos_cobro is 'Solo admin: tarjeta, titular, teléfono y WhatsApp de quien cobra; con p_cambios, los cambia.';

create function privado.tapar(p_clave text, p_valor text)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select to_jsonb(case when p_clave = 'titular' then p_valor else '•••• ' || right(p_valor, 4) end);
$$;

-- En el resumen, lo que falta por poner para poder cobrar: también antes de elegir la fecha, que sin eso no se deja poner.
select pg_temp.cambiar('public.control_resumen()', $v$'cobro_desde', a.cobro_desde,$v$,
  $n$'cobro_desde', a.cobro_desde,
      'falta', public.falta_dato_cobro(),$n$);

revoke execute on function privado.tapar, public.personas_a_asignar, public.resumen_asignacion
  from public, anon, authenticated;
revoke execute on function public.control_tarifas, public.control_guardar_tarifa, public.control_vista_previa_tarifa,
  public.control_asignar_tarifa, public.control_deshacer_asignacion, public.control_asignaciones, public.control_datos_cobro
  from public, anon;
grant execute on function public.control_tarifas, public.control_guardar_tarifa, public.control_vista_previa_tarifa,
  public.control_asignar_tarifa, public.control_deshacer_asignacion, public.control_asignaciones, public.control_datos_cobro
  to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
