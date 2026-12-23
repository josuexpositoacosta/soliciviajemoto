-- El dinero que llegó, contrastado con lo que debe cada conductor (P2). Reglas: docs/15-control-cobro-y-ayuda.md.
--
-- Lo que diga el conductor no activa nada: hace falta la transferencia que recibió quien cobra, o que un administrador lo apunte a mano.
-- Bloqueos, siempre en este orden: número de transacción, pago, licencia.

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

create table public.pagos (
  -- Lo crea la app de control.
  id            uuid primary key,
  medio         text not null check (medio in ('transferencia', 'efectivo', 'manual')),
  estado        text not null check (estado in ('por_confirmar', 'por_revisar', 'confirmado', 'rechazado')),
  -- Por qué está por revisar.
  razones       text[] not null default '{}',
  importe       numeric(12, 2) not null check (importe > 0),
  moneda        text not null check (moneda ~ '^[A-Z]{3}$'),
  -- Único para siempre: no se borra ni a los 5 años.
  numero        text unique check (numero ~ '^[A-Z0-9]{8,20}$'),
  telefono      text check (telefono ~ '^\d{8,15}$'),
  cuenta        text check (cuenta ~ '^\d{4}$'),
  fecha         date not null,
  recibido_en   timestamptz not null default now(),
  usuario_id    uuid references public.perfiles (id) on delete set null,
  esperado_id   uuid references public.pagos_esperados (id) on delete set null,
  -- Un administrador ya decidió de quién es, o lo deshizo: no se vuelve a decidir solo.
  a_mano        boolean not null default false,
  dias          integer check (dias between 1 and 366),
  -- La licencia antes y después de confirmarlo, para deshacer.
  tipo_antes    public.tipo_licencia,
  hasta_antes   timestamptz,
  hasta_despues timestamptz,
  nota          text check (char_length(nota) <= 300),
  -- Lo ve el conductor.
  motivo        text check (char_length(motivo) <= 200),
  resuelto_en   timestamptz,
  check ((estado in ('confirmado', 'rechazado')) = (resuelto_en is not null)),
  check (medio <> 'transferencia' or numero is not null)
);
comment on table public.pagos is 'Transferencias recibidas y pagos apuntados a mano. A los 5 años, o al borrarse la cuenta, quedan sin nada de la persona.';
create index pagos_pendientes on public.pagos (recibido_en) where estado in ('por_confirmar', 'por_revisar');
create index pagos_resueltos on public.pagos (estado, resuelto_en desc) where resuelto_en is not null;
create index pagos_usuario on public.pagos (usuario_id, recibido_en desc);
create index pagos_esperado on public.pagos (esperado_id);

create table public.pagos_cambios (
  id      bigint generated always as identity primary key,
  pago_id uuid not null references public.pagos (id) on delete cascade,
  en      timestamptz not null default now(),
  -- Vacío: fue el servidor.
  quien   uuid references auth.users (id) on delete set null,
  correo  text,
  hecho   text not null check (hecho in ('unido', 'confirmado', 'rechazado', 'deshecho')),
  detalle text
);
comment on table public.pagos_cambios is 'Quién hizo qué con cada pago y cuándo.';
create index pagos_cambios_pago on public.pagos_cambios (pago_id, id);

create table public.avisos_pago (
  usuario_id uuid not null references public.perfiles (id) on delete cascade,
  numero     text not null,
  en         timestamptz not null default now(),
  primary key (usuario_id, numero)
);
comment on table public.avisos_pago is 'Los números de transacción que dice cada conductor. Se olvidan a los 90 días.';
create index avisos_pago_numero on public.avisos_pago (numero);

-- Solo se leen y se escriben con las funciones de abajo.
alter table public.pagos enable row level security;
alter table public.pagos_cambios enable row level security;
alter table public.avisos_pago enable row level security;
revoke all on public.pagos, public.pagos_cambios, public.avisos_pago from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- La causa «pago_en_revision»
-- ---------------------------------------------------------------------------------------------

-- Hay un pago suyo sin decidir, o dijo hace menos de 3 días que pagó. Sin «security definer» para que se integre en la consulta.
create function public.pago_en_revision(p_usuario uuid)
returns boolean
language sql
stable
as $$
  select exists (select 1 from public.pagos g where g.usuario_id = p_usuario and g.estado in ('por_confirmar', 'por_revisar'))
      or exists (select 1 from public.pagos_esperados e
                 where e.usuario_id = p_usuario and e.estado = 'abierto' and e.avisado_en > now() - interval '3 days');
$$;

select pg_temp.cambiar('public.situacion_licencia(uuid)', $v$then 'numero_repetido' else 'sin_pagar' end$v$,
  $n$then 'numero_repetido' when public.pago_en_revision(l.usuario_id) then 'pago_en_revision' else 'sin_pagar' end$n$);
-- Para las apps ya instaladas es lo mismo que no haber pagado.
select pg_temp.cambiar('public.verificar_licencia(text)', $v$when s.causa = 'sin_pagar' then 'caducada'$v$,
  $n$when s.causa in ('sin_pagar', 'pago_en_revision') then 'caducada'$n$);
select pg_temp.cambiar('public.control_conductores(jsonb, text, integer)', $v$f ->> 'causa' not in ('sin_pagar', $v$,
  $n$f ->> 'causa' not in ('sin_pagar', 'pago_en_revision', $n$);
-- Mientras se revisa un pago, lo que debe no se olvida ni se cambia.
select pg_temp.cambiar('public.preparar_pagos()', 'and not public.le_toca_pagar(e.usuario_id)',
  'and not public.le_toca_pagar(e.usuario_id) and not public.pago_en_revision(e.usuario_id)');
select pg_temp.cambiar('public.control_deshacer_asignacion(uuid)', 'and e.avisado_en is null',
  'and e.avisado_en is null and not public.pago_en_revision(e.usuario_id)');
-- Lo que confirma el servidor solo no lo hizo quien estaba conectado.
select pg_temp.cambiar('public.apuntar_cambio_licencia()', 'yo uuid := auth.uid();',
  $n$yo uuid := case when current_setting('cobro.automatico', true) = 'si' then null else auth.uid() end;$n$);
select pg_temp.cambiar('public.apuntar_cambio_licencia()', $v$select p.id, yo, auth.jwt() ->> 'email', lo_que_cambia$v$,
  $n$select p.id, yo, case when yo is not null then auth.jwt() ->> 'email' end, lo_que_cambia$n$);

-- ---------------------------------------------------------------------------------------------
-- Piezas internas
-- ---------------------------------------------------------------------------------------------

-- Vacío si no lo parece.
create function public.numero_transaccion(p_texto text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when x.n ~ '^[A-Z0-9]{8,20}$' then x.n end from (select upper(regexp_replace(p_texto, '[[:space:].-]', '', 'g')) as n) x;
$$;

-- El SMS y el aviso del conductor pueden llegar en el mismo instante: uno espera al otro y el segundo ve lo que dejó el primero.
create function public.turno_del_numero(p_numero text)
returns void
language sql
set search_path = ''
as $$ select pg_advisory_xact_lock(hashtextextended('pago:' || p_numero, 0)) $$;

create function public.apuntar_pago(p_pago uuid, p_hecho text, p_detalle text default null, p_automatico boolean default false)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.pagos_cambios (pago_id, quien, correo, hecho, detalle)
  select p_pago, case when not p_automatico then auth.uid() end, case when not p_automatico then auth.jwt() ->> 'email' end, p_hecho, p_detalle;
$$;

-- Activa o alarga, una sola vez. Los días se suman a los que quedaban; en el margen, desde que venció; en pausa, desde hoy.
create function public.confirmar_pago(p_id uuid, p_dias integer, p_automatico boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos;
  l public.licencias;
  a public.ajustes;
  e public.pagos_esperados;
  los_dias integer;
  fin timestamptz;
begin
  select * into g from public.pagos x where x.id = p_id for update;
  if g.estado = 'confirmado' then
    return;
  end if;
  if g.usuario_id is null then
    raise exception 'Elige antes de qué conductor es' using errcode = 'invalid_parameter_value';
  end if;
  select * into l from public.licencias x where x.usuario_id = g.usuario_id for update;
  select * into a from public.ajustes;
  if l.conductor_desde is null then
    raise exception 'Solo pagan los conductores' using errcode = 'PT409';
  end if;
  if a.cobro_desde is null then
    raise exception 'Ahora es gratis para todos: no hay nada que cobrar' using errcode = 'PT412';
  end if;
  e := public.esperar_pago(g.usuario_id);
  los_dias := coalesce(p_dias, e.dias);
  if los_dias is null or los_dias not between 1 and 366 then
    raise exception 'Di cuántos días paga: de 1 a 366' using errcode = 'invalid_parameter_value';
  end if;
  select case when z.pausa > now() then z.vence else now() end + make_interval(days => los_dias) into fin
  from public.plazo_licencia(l, a) z;

  perform set_config('cobro.automatico', case when p_automatico then 'si' else '' end, true);
  update public.licencias x
     set hasta = fin, tipo = 'suscripcion',
         -- Quien paga vuelve a usarla. Un bloqueo solo lo quita un administrador.
         estado = case when l.causa = 'sin_uso' then 'activa' else l.estado end,
         motivo_desactivacion = case when l.causa = 'sin_uso' then null else l.motivo_desactivacion end
   where x.id = l.id;
  perform set_config('cobro.automatico', '', true);
  update public.pagos_esperados x set estado = 'pagado' where x.id = e.id;
  update public.pagos x
     set estado = 'confirmado', resuelto_en = now(), esperado_id = e.id, dias = los_dias, motivo = null,
         tipo_antes = l.tipo, hasta_antes = l.hasta, hasta_despues = fin
   where x.id = p_id;
  perform public.apuntar_pago(p_id, 'confirmado', null, p_automatico);
end;
$$;

-- Compara una transferencia sin decidir con lo que se debe. Si todo cuadra y está puesto el modo automático, la confirma.
create function public.contrastar_pago(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos;
  a public.ajustes;
  l public.licencias;
  e public.pagos_esperados;
  lo_dicen uuid[];
  del_telefono uuid[];
  quien uuid;
  r text[] := '{}';
  hoy date := (now() at time zone 'America/Havana')::date;
begin
  select * into g from public.pagos x where x.id = p_id for update;
  if not found or g.estado not in ('por_confirmar', 'por_revisar') then
    return;
  end if;
  select * into a from public.ajustes;

  if g.a_mano then
    quien := g.usuario_id;
  else
    select coalesce(array_agg(v.usuario_id), '{}') into lo_dicen from public.avisos_pago v where v.numero = g.numero;
    select coalesce(array_agg(p.id), '{}') into del_telefono
    from public.perfiles p where p.rol = 'conductor' and public.telefono_normal(p.telefono) = g.telefono;
    if cardinality(lo_dicen) = 1 and (del_telefono = '{}' or lo_dicen <@ del_telefono) then
      quien := lo_dicen[1];
    elsif lo_dicen = '{}' and cardinality(del_telefono) = 1 then
      quien := del_telefono[1];
    elsif lo_dicen = '{}' and del_telefono = '{}' then
      r := r || 'sin_conductor'::text;
    else
      -- El dueño del teléfono, si es uno, solo como propuesta.
      quien := case when cardinality(del_telefono) = 1 then del_telefono[1] end;
      r := r || 'varios_conductores'::text;
    end if;
    if exists (select 1 from public.telefonos_usados t where t.resumen = public.resumen(g.telefono) and t.usuario_id <> quien) then
      r := r || 'telefono_de_otro'::text;
    end if;
    if quien <> all (del_telefono) and (
      select count(*) from public.avisos_pago v
      where v.usuario_id = quien and v.en > now() - interval '30 days'
        and not exists (select 1 from public.pagos o where o.numero = v.numero and o.usuario_id = quien and o.estado = 'confirmado')
    ) > 3 then
      r := r || 'muchos_numeros'::text;
    end if;
  end if;

  if quien is not null then
    -- De uno en uno por conductor: dos pagos suyos a la vez se ven entre sí.
    select * into l from public.licencias x where x.usuario_id = quien for update;
    if l.estado = 'desactivada' and l.causa = 'bloqueado' then
      r := r || 'bloqueado'::text;
    end if;
    if not exists (select 1 from public.situacion_licencia(quien) s where s.vence is not null) then
      r := r || 'gratis'::text;
    else
      e := public.esperar_pago(quien);
      if e.id is null then
        r := r || 'sin_tarifa'::text;
      elsif g.importe <> e.importe or g.moneda <> e.moneda then
        r := r || 'importe'::text;
      end if;
    end if;
    -- Otro suyo sin decidir, o ya pagó hace menos de medio periodo: puede ser por adelantado o por error.
    if exists (
      select 1 from public.pagos o
      where o.usuario_id = quien and o.id <> g.id and (o.estado in ('por_confirmar', 'por_revisar')
        or o.estado = 'confirmado' and o.resuelto_en > now() - make_interval(days => greatest(1, coalesce(e.dias, 30) / 2)))
    ) then
      r := r || 'doble'::text;
    end if;
  end if;
  if g.cuenta is null or g.cuenta is distinct from (select right(d.tarjeta, 4) from privado.datos_cobro d) then
    r := r || 'cuenta'::text;
  end if;
  if g.fecha not between hoy - 10 and hoy + 1 then
    r := r || 'fecha'::text;
  end if;

  update public.pagos x
     set usuario_id = quien, esperado_id = e.id, dias = e.dias, razones = r,
         estado = case when r = '{}' then 'por_confirmar' else 'por_revisar' end
   where x.id = p_id;
  if r = '{}' and a.pago_automatico and not g.a_mano then
    perform public.confirmar_pago(p_id, null, true);
  end if;
end;
$$;

create function public.pago_para_control(g public.pagos)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', g.id, 'estado', g.estado, 'razones', case when g.estado = 'por_revisar' then to_jsonb(g.razones) end,
    'medio', g.medio, 'importe', trim_scale(g.importe), 'moneda', g.moneda, 'numero', g.numero, 'telefono', g.telefono, 'cuenta', g.cuenta,
    'fecha', g.fecha, 'recibido_en', date_trunc('second', g.recibido_en),
    'conductor', (select jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono) from public.perfiles p where p.id = g.usuario_id),
    'esperado', (select jsonb_build_object('nombre', e.nombre, 'importe', trim_scale(e.importe), 'moneda', e.moneda, 'dias', e.dias)
                 from public.pagos_esperados e where e.id = g.esperado_id and g.estado <> 'confirmado'),
    -- Otros que dicen que ese número es suyo.
    'tambien', (select jsonb_agg(jsonb_build_object('id', p.id, 'nombre', p.nombre) order by v.en)
                from public.avisos_pago v join public.perfiles p on p.id = v.usuario_id
                where v.numero = g.numero and v.usuario_id is distinct from g.usuario_id),
    'dias', case when g.estado = 'confirmado' then g.dias end,
    'hasta', case when g.estado = 'confirmado' then date_trunc('second', g.hasta_despues) end,
    'nota', g.nota, 'motivo', g.motivo,
    'cambios', (select jsonb_agg(jsonb_build_object('en', date_trunc('second', c.en), 'por', coalesce(c.correo, 'servidor'),
                  'hecho', c.hecho, 'detalle', c.detalle) order by c.id)
                from public.pagos_cambios c where c.pago_id = g.id)));
$$;

revoke execute on function public.pago_en_revision, public.numero_transaccion, public.turno_del_numero, public.apuntar_pago,
  public.confirmar_pago, public.contrastar_pago, public.pago_para_control from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Lo que llega de la app de control
-- ---------------------------------------------------------------------------------------------

-- Hasta 50: {"id", "numero", "importe", "moneda", "fecha": "2027-07-20", "cuenta": "1234", "telefono"}. Con cualquier otro dato se
-- rechaza el lote entero: el texto del mensaje y el saldo no tienen que salir del teléfono.
create function public.control_recibir_sms(p_lote jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  n text;
  nuevo uuid;
  nuevos uuid[] := '{}';
  s record;
begin
  perform public.solo_admin();
  if jsonb_typeof(p_lote) is distinct from 'array' or jsonb_array_length(p_lote) > 50
     or exists (select 1 from jsonb_array_elements(p_lote) x where jsonb_typeof(x) <> 'object') then
    raise exception 'El lote es una lista de hasta 50 pagos' using errcode = 'invalid_parameter_value';
  end if;
  if exists (select 1 from jsonb_array_elements(p_lote) x, jsonb_object_keys(x) k
             where k <> all (array['id', 'numero', 'importe', 'moneda', 'fecha', 'cuenta', 'telefono'])) then
    raise exception 'Sobra algún dato: solo id, numero, importe, moneda, fecha, cuenta y telefono' using errcode = 'invalid_parameter_value';
  end if;

  -- De lote en lote, los números en orden y sin que cambien las tarifas a la vez.
  perform pg_advisory_xact_lock(hashtextextended('control_recibir_sms', 0));
  perform 1 from public.ajustes a where a.unica for share;
  for n in
    select distinct public.numero_transaccion(x ->> 'numero') as num from jsonb_array_elements(p_lote) x order by num
  loop
    perform public.turno_del_numero(n);
  end loop;

  for s in
    select (x ->> 'id')::uuid as id, public.numero_transaccion(x ->> 'numero') as numero, (x ->> 'importe')::numeric as importe,
           coalesce(x ->> 'moneda', 'CUP') as moneda, (x ->> 'fecha')::date as fecha, x ->> 'cuenta' as cuenta,
           substring(public.telefono_normal(x ->> 'telefono') from '^\d{8,15}$') as telefono
    from jsonb_array_elements(p_lote) x
    where public.sms_vale(x)
  loop
    insert into public.pagos (id, medio, estado, importe, moneda, numero, telefono, cuenta, fecha)
    values (s.id, 'transferencia', 'por_revisar', s.importe, s.moneda, s.numero, s.telefono, s.cuenta, s.fecha)
    on conflict do nothing returning id into nuevo;
    if found then
      nuevos := nuevos || nuevo;
    end if;
  end loop;

  -- Las licencias que se pueden tocar, en orden fijo.
  perform 1 from public.licencias l
  where l.usuario_id in (
    select v.usuario_id from public.avisos_pago v join public.pagos g on g.numero = v.numero where g.id = any (nuevos)
    union
    select p.id from public.perfiles p join public.pagos g on g.telefono = public.telefono_normal(p.telefono)
    where p.rol = 'conductor' and g.id = any (nuevos))
  order by l.usuario_id for update;
  for nuevo in select u from unnest(nuevos) u loop
    perform public.contrastar_pago(nuevo);
  end loop;

  return (
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'id', x.v -> 'id', 'estado', coalesce(g.estado, 'no_vale'),
             'razones', case when g.estado = 'por_revisar' then to_jsonb(g.razones) end,
             -- El mismo mensaje ya se había mandado con otro id.
             'pago', case when g.id::text <> lower(x.v ->> 'id') then g.id end,
             'conductor', p.nombre)) order by x.orden), '[]')
    from jsonb_array_elements(p_lote) with ordinality x(v, orden)
    left join public.pagos g on g.numero = public.numero_transaccion(x.v ->> 'numero') and public.sms_vale(x.v)
    left join public.perfiles p on p.id = g.usuario_id);
end;
$$;
comment on function public.control_recibir_sms is
  'Solo admin: las transferencias que recibió quien cobra. Repetir el envío no duplica. Devuelve cómo quedó cada una.';

create function public.sms_vale(x jsonb)
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce(
    pg_input_is_valid(x ->> 'id', 'uuid')
    and public.numero_transaccion(x ->> 'numero') is not null
    and x ->> 'importe' ~ '^\d{1,9}(\.\d{1,2})?$' and x ->> 'importe' ~ '[1-9]'
    and coalesce(x ->> 'moneda', 'CUP') ~ '^[A-Z]{3}$'
    and x ->> 'fecha' ~ '^\d{4}-\d\d-\d\d$' and pg_input_is_valid(x ->> 'fecha', 'date')
    and coalesce(x ->> 'cuenta', '0000') ~ '^\d{4}$', false);
$$;
revoke execute on function public.sms_vale from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Lo que hace el conductor
-- ---------------------------------------------------------------------------------------------

-- p_pagar: tocó «Pagar» sin que le toque, o con otro pago en revisión. Si no, los datos para pagar solo van a quien le toca.
create function public.mi_pago(p_pagar boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  l public.licencias;
  s record;
  e public.pagos_esperados;
  t public.tarifas;
  ultimo public.pagos;
  le_toca boolean;
  revisando boolean := public.pago_en_revision(auth.uid());
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from public.perfiles p where p.id = yo and p.rol = 'conductor') then
    raise exception 'Los pagos son para conductores' using errcode = 'check_violation';
  end if;
  select * into l from public.licencias x where x.usuario_id = yo;
  select * into s from public.situacion_licencia(yo);
  select * into t from public.tarifa_de(yo);
  le_toca := public.le_toca_pagar(yo);
  if le_toca then
    e := public.esperar_pago(yo);
  else
    select * into e from public.pagos_esperados x where x.usuario_id = yo and x.estado = 'abierto';
  end if;
  select * into ultimo from public.pagos g
  where g.usuario_id = yo and g.resuelto_en > now() - interval '30 days' order by g.resuelto_en desc, g.id limit 1;

  return jsonb_strip_nulls(jsonb_build_object(
    'gratis', case when s.vence is null then true end,
    'debe', nullif(le_toca, false),
    'plan', case
      when e.id is not null then jsonb_build_object('nombre', e.nombre, 'importe', trim_scale(e.importe), 'moneda', e.moneda, 'dias', e.dias)
      when s.vence is not null and t.id is not null
        then jsonb_build_object('nombre', t.nombre, 'importe', trim_scale(t.importe), 'moneda', t.moneda, 'dias', t.cada_dias) end,
    -- Lo que debe ahora es de antes; esto es lo que pagará después.
    'despues', case when (e.nombre, e.importe, e.moneda, e.dias) is distinct from (t.nombre, t.importe, t.moneda, t.cada_dias)
                         and e.id is not null and t.id is not null then public.mensaje_tarifa(t) end,
    'vence', date_trunc('second', s.vence),
    'para', date_trunc('second', s.pausa),
    'estado', case when revisando then 'en_revision' when ultimo.estado = 'rechazado' then 'rechazado' end,
    'motivo', case when ultimo.estado = 'rechazado' and not revisando then ultimo.motivo end,
    'cobro', (select nullif(jsonb_strip_nulls(jsonb_build_object('tarjeta', d.tarjeta, 'titular', d.titular, 'telefono', d.telefono)), '{}')
              from privado.datos_cobro d
              where (le_toca and not revisando or p_pagar) and s.vence is not null and l.causa is distinct from 'bloqueado'),
    'whatsapp', (select d.whatsapp from privado.datos_cobro d),
    'historial', (
      select jsonb_agg(jsonb_build_object('en', date_trunc('second', g.resuelto_en), 'importe', trim_scale(g.importe), 'moneda', g.moneda,
               'medio', g.medio, 'hasta', date_trunc('second', g.hasta_despues)) order by g.resuelto_en desc, g.id)
      from (select * from public.pagos x where x.usuario_id = yo and x.estado = 'confirmado'
            order by x.resuelto_en desc, x.id limit 6) g)));
end;
$$;
comment on function public.mi_pago is
  'El conductor, al abrir su pantalla de pago: qué debe, cómo pagarlo, cómo va lo que pagó y sus 6 últimos pagos.';

-- «Ya pagué», con el número de su SMS si lo tiene. No activa nada: solo ayuda a encontrar su transferencia.
create function public.avisar_pago(p_numero text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  num text := public.numero_transaccion(p_numero);
  g public.pagos;
  e public.pagos_esperados;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from public.perfiles p where p.id = yo and p.rol = 'conductor') then
    raise exception 'Los pagos son para conductores' using errcode = 'check_violation';
  end if;
  if num is null and nullif(btrim(p_numero), '') is not null then
    raise exception 'Ese número de transacción no parece completo' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from public.situacion_licencia(yo) s where s.vence is not null) then
    raise exception 'Ahora es gratis: no tienes que pagar nada' using errcode = 'PT412';
  end if;

  if num is not null then
    -- Los suyos, de uno en uno: el tope no se pasa avisando a la vez.
    perform pg_advisory_xact_lock(hashtextextended('avisar:' || yo, 0));
    perform public.turno_del_numero(num);
    if not exists (select 1 from public.avisos_pago v where v.usuario_id = yo and v.numero = num) then
      if (select count(*) from public.avisos_pago v where v.usuario_id = yo and v.en > now() - interval '1 day') >= 5 then
        raise exception 'Has probado muchos números: espera a mañana o escríbenos' using errcode = 'PT409';
      end if;
      insert into public.avisos_pago (usuario_id, numero) values (yo, num);
    end if;
    select * into g from public.pagos x where x.numero = num for update;
    if g.estado in ('confirmado', 'rechazado') then
      if g.usuario_id = yo and g.estado = 'confirmado' then
        return jsonb_build_object('estado', 'confirmado', 'hasta', date_trunc('second', g.hasta_despues));
      end if;
      return jsonb_build_object('estado', 'rechazado', 'motivo', case when g.usuario_id = yo and g.motivo is not null then g.motivo
        else 'Ese número de transacción ya se usó. Si es tuyo, escríbenos.' end);
    end if;
  end if;

  perform 1 from public.licencias l where l.usuario_id = yo for update;
  e := public.esperar_pago(yo);
  if e.id is null then
    raise exception 'Todavía no hay una tarifa puesta: escríbenos' using errcode = 'PT409';
  end if;
  -- Repetirlo no alarga los 3 días que se le da por bueno.
  update public.pagos_esperados x set avisado_en = now()
  where x.id = e.id and (x.avisado_en is null or x.avisado_en < now() - interval '3 days');
  if g.id is not null then
    perform public.contrastar_pago(g.id);
    select * into g from public.pagos x where x.id = g.id;
    if g.estado = 'confirmado' and g.usuario_id = yo then
      return jsonb_build_object('estado', 'confirmado', 'hasta', date_trunc('second', g.hasta_despues));
    end if;
  end if;
  return jsonb_build_object('estado', 'en_revision');
end;
$$;
comment on function public.avisar_pago is
  'El conductor dice que pagó. Por sí solo no activa nada. 5 números al día; repetir el mismo no cuenta.';

-- ---------------------------------------------------------------------------------------------
-- Lo que decide un administrador
-- ---------------------------------------------------------------------------------------------

create function public.pago_a_cambiar(p_id uuid)
returns public.pagos
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos;
begin
  perform public.solo_admin();
  select * into g from public.pagos x where x.id = p_id for update;
  if not found then
    raise exception 'Ese pago no existe' using errcode = 'PT404';
  end if;
  return g;
end;
$$;

-- p_usuario: el conductor que enseñaba la pantalla. p_dias: solo si no son los de su tarifa (pagó de menos o de más).
create function public.control_confirmar_pago(p_id uuid, p_usuario uuid, p_dias integer default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos := public.pago_a_cambiar(p_id);
begin
  if g.estado = 'rechazado' or g.usuario_id is distinct from p_usuario then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409';
  end if;
  perform public.confirmar_pago(p_id, p_dias, false);
  return (select public.pago_para_control(x) from public.pagos x where x.id = p_id);
end;
$$;
comment on function public.control_confirmar_pago is 'Solo admin: confirma y activa o alarga la licencia, una sola vez aunque se repita.';

create function public.control_rechazar_pago(p_id uuid, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos := public.pago_a_cambiar(p_id);
  el_motivo text := btrim(coalesce(p_motivo, ''));
begin
  if g.estado = 'confirmado' then
    raise exception 'Ya está confirmado: deshazlo antes' using errcode = 'PT409';
  end if;
  if char_length(el_motivo) not between 3 and 200 then
    raise exception 'El motivo debe tener entre 3 y 200 letras' using errcode = 'invalid_parameter_value';
  end if;
  if g.estado <> 'rechazado' then
    update public.pagos x set estado = 'rechazado', resuelto_en = now(), motivo = el_motivo where x.id = p_id;
    -- Deja de estar «en revisión».
    update public.pagos_esperados e set avisado_en = null where e.usuario_id = g.usuario_id and e.estado = 'abierto';
    perform public.apuntar_pago(p_id, 'rechazado', el_motivo);
  end if;
  return (select public.pago_para_control(x) from public.pagos x where x.id = p_id);
end;
$$;
comment on function public.control_rechazar_pago is 'Solo admin: rechaza un pago con un motivo, que el conductor ve. El número queda usado.';

create function public.control_unir_pago(p_id uuid, p_usuario uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos := public.pago_a_cambiar(p_id);
begin
  if g.estado = 'confirmado' then
    raise exception 'Ya está confirmado: deshazlo antes' using errcode = 'PT409';
  end if;
  if not exists (
    select 1 from public.perfiles p join public.licencias l on l.usuario_id = p.id
    where p.id = p_usuario and p.rol = 'conductor' and l.conductor_desde is not null) then
    raise exception 'Esa persona no es un conductor' using errcode = 'invalid_parameter_value';
  end if;
  if g.estado = 'rechazado' or not g.a_mano or g.usuario_id is distinct from p_usuario then
    update public.pagos x set estado = 'por_revisar', resuelto_en = null, motivo = null, a_mano = true, usuario_id = p_usuario
    where x.id = p_id;
    perform public.apuntar_pago(p_id, 'unido', (select p.nombre from public.perfiles p where p.id = p_usuario));
    perform public.contrastar_pago(p_id);
  end if;
  return (select public.pago_para_control(x) from public.pagos x where x.id = p_id);
end;
$$;
comment on function public.control_unir_pago is
  'Solo admin: dice de qué conductor es una transferencia, también una rechazada por error. Falta confirmarla.';

-- Lo que se cobró sin SMS. p_numero, si lo trae la captura: así su SMS, si llega después, no cuenta otra vez.
create function public.control_registrar_pago(
  p_id      uuid,
  p_usuario uuid,
  p_medio   text,
  p_importe numeric,
  p_nota    text,
  p_dias    integer default null,
  p_numero  text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  num text := public.numero_transaccion(p_numero);
  la_nota text := btrim(coalesce(p_nota, ''));
begin
  perform public.solo_admin();
  if p_id is null or p_medio is null or p_medio not in ('efectivo', 'manual') or p_importe is null or char_length(la_nota) not between 3 and 300
     or num is null and nullif(btrim(p_numero), '') is not null then
    raise exception 'Faltan datos: medio, importe y una nota de 3 a 300 letras' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from public.perfiles p where p.id = p_usuario) then
    raise exception 'Esa cuenta ya no existe' using errcode = 'PT404';
  end if;
  if num is not null then
    perform public.turno_del_numero(num);
  end if;
  insert into public.pagos (id, medio, estado, importe, moneda, numero, fecha, usuario_id, a_mano, nota)
  values (p_id, p_medio, 'por_revisar', p_importe, 'CUP', num, (now() at time zone 'America/Havana')::date, p_usuario, true, la_nota)
  on conflict do nothing;
  if found then
    perform public.confirmar_pago(p_id, p_dias, false);
  elsif not exists (select 1 from public.pagos x where x.id = p_id and x.usuario_id = p_usuario and x.medio = p_medio) then
    raise exception 'Ese número de transacción ya está en la lista: búscalo y confírmalo allí' using errcode = 'PT409';
  end if;
  return (select public.pago_para_control(x) from public.pagos x where x.id = p_id);
end;
$$;
comment on function public.control_registrar_pago is
  'Solo admin: apunta y confirma un pago en efectivo o a mano, con nota. Repetir la misma orden no lo apunta dos veces.';

-- La licencia vuelve a como estaba; si cambió después, se le quitan los días de este pago.
create function public.control_deshacer_pago(p_id uuid, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos := public.pago_a_cambiar(p_id);
  el_motivo text := btrim(coalesce(p_motivo, ''));
begin
  if g.estado <> 'confirmado' then
    -- La misma orden repetida.
    if exists (select 1 from public.pagos_cambios c where c.pago_id = p_id and c.hecho = 'deshecho') then
      return public.pago_para_control(g);
    end if;
    raise exception 'Ese pago no está confirmado' using errcode = 'PT409';
  end if;
  if char_length(el_motivo) not between 3 and 200 then
    raise exception 'El motivo debe tener entre 3 y 200 letras' using errcode = 'invalid_parameter_value';
  end if;
  update public.licencias l
     set hasta = greatest(l.desde + interval '1 second',
                          case when l.hasta = g.hasta_despues then g.hasta_antes else l.hasta - make_interval(days => g.dias) end),
         tipo = case when exists (select 1 from public.pagos o where o.usuario_id = l.usuario_id and o.id <> p_id and o.estado = 'confirmado')
                     then l.tipo else g.tipo_antes end
   where l.usuario_id = g.usuario_id;
  -- Vuelve a deberlo, salvo que ya deba el siguiente.
  update public.pagos_esperados e set estado = 'abierto', avisado_en = null
  where e.id = g.esperado_id
    and not exists (select 1 from public.pagos_esperados o where o.usuario_id = e.usuario_id and o.estado = 'abierto');
  -- El dinero de una transferencia sigue ahí: hay que decir de quién es o rechazarla. Lo apuntado a mano no vale.
  update public.pagos x
     set estado = case when g.medio = 'transferencia' then 'por_revisar' else 'rechazado' end,
         resuelto_en = case when g.medio = 'transferencia' then null else now() end,
         motivo = case when g.medio = 'transferencia' then null else el_motivo end,
         razones = '{deshecho}', a_mano = true, tipo_antes = null, hasta_antes = null, hasta_despues = null
   where x.id = p_id;
  perform public.apuntar_pago(p_id, 'deshecho', el_motivo);
  return (select public.pago_para_control(x) from public.pagos x where x.id = p_id);
end;
$$;
comment on function public.control_deshacer_pago is
  'Solo admin: quita lo que dio una confirmación equivocada. La transferencia vuelve a «por revisar»; lo apuntado a mano queda rechazado.';

-- p_estado: por_confirmar, por_revisar, confirmado, rechazado o avisado (dicen que pagaron y no ha llegado nada). De 20 en 20.
create function public.control_pagos(p_estado text default null, p_pagina integer default 0, p_usuario uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  salto bigint := greatest(coalesce(p_pagina, 0), 0)::bigint * 20;
begin
  perform public.solo_admin();
  if p_estado is null and p_usuario is null
     or p_estado not in ('por_confirmar', 'por_revisar', 'confirmado', 'rechazado', 'avisado') then
    raise exception 'Ese estado no existe' using errcode = 'invalid_parameter_value';
  end if;
  if p_estado = 'avisado' then
    return (
      select jsonb_build_object('mas', count(*) > 20, 'filas', coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'estado', 'avisado', 'avisado_en', date_trunc('second', x.avisado_en), 'importe', trim_scale(x.importe), 'moneda', x.moneda,
               'dias', x.dias, 'conductor', jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono),
               'numeros', (select jsonb_agg(v.numero order by v.en desc) from public.avisos_pago v
                           where v.usuario_id = p.id and v.en >= x.avisado_en - interval '1 day')))
             order by x.orden) filter (where x.orden <= salto + 20), '[]'))
      from (
        select e.*, row_number() over (order by e.avisado_en, e.id) as orden
        from public.pagos_sin_llegar() e where p_usuario is null or e.usuario_id = p_usuario
        order by orden offset salto limit 21
      ) x
      join public.perfiles p on p.id = x.usuario_id);
  end if;
  return (
    select jsonb_build_object('mas', count(*) > 20,
             'filas', coalesce(jsonb_agg(public.pago_para_control(g) order by x.orden) filter (where x.orden <= salto + 20), '[]'))
    from (
      select y.id, row_number() over (order by
          -- Lo que falta por decidir, primero lo más antiguo; lo decidido, lo último primero.
          y.resuelto_en is not null, case when y.resuelto_en is null then y.recibido_en end, y.resuelto_en desc, y.id) as orden
      from public.pagos y
      where (p_estado is null or y.estado = p_estado) and (p_usuario is null or y.usuario_id = p_usuario)
      order by orden offset salto limit 21
    ) x
    join public.pagos g on g.id = x.id);
end;
$$;
comment on function public.control_pagos is 'Solo admin: los pagos de un estado, de una persona o las dos cosas, de 20 en 20.';

-- Dicen que pagaron y no hay ninguna transferencia suya sin decidir.
create function public.pagos_sin_llegar()
returns setof public.pagos_esperados
language sql
stable
security definer
set search_path = ''
as $$
  select e.* from public.pagos_esperados e
  where e.estado = 'abierto' and e.avisado_en is not null
    and not exists (select 1 from public.pagos g where g.usuario_id = e.usuario_id and g.estado in ('por_confirmar', 'por_revisar'));
$$;

create function public.resumen_pagos()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select nullif(jsonb_strip_nulls(jsonb_build_object(
    'por_confirmar', nullif(count(*) filter (where g.estado = 'por_confirmar'), 0),
    'por_revisar', nullif(count(*) filter (where g.estado = 'por_revisar'), 0),
    'avisado', nullif((select count(*) from public.pagos_sin_llegar()), 0))), '{}')
  from public.pagos g where g.estado in ('por_confirmar', 'por_revisar');
$$;
select pg_temp.cambiar('public.control_resumen()', $v$'cobro_desde', a.cobro_desde,$v$,
  $n$'cobro_desde', a.cobro_desde,
      'pagos', public.resumen_pagos(),$n$);

-- ---------------------------------------------------------------------------------------------
-- Tareas programadas y borrado
-- ---------------------------------------------------------------------------------------------

-- Al encender el modo automático, lo que ya cuadraba. Se vuelve a comparar todo; si uno falla, los demás siguen.
create function public.confirmar_pendientes()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  cual uuid;
begin
  if not (select a.pago_automatico from public.ajustes a) then
    return;
  end if;
  for cual in select g.id from public.pagos g where g.estado = 'por_confirmar' and not g.a_mano order by g.usuario_id, g.id loop
    begin
      perform public.contrastar_pago(cual);
    exception when others then
      raise warning 'No se pudo confirmar el pago %: %', cual, sqlerrm;
    end;
  end loop;
end;
$$;
select cron.schedule('confirmar-pendientes', '7-57/10 * * * *', 'select public.confirmar_pendientes()');

create function public.olvidar_pagos()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.avisos_pago v where v.en < now() - interval '90 days';
  -- Dinero que no era de un conductor: el teléfono no hace falta.
  update public.pagos g set telefono = null
  where g.telefono is not null and g.recibido_en < now() - interval '90 days' and (g.estado = 'rechazado' or g.usuario_id is null);
  -- A los 5 años queda el número, para que no se use otra vez, y el importe.
  with viejos as (
    update public.pagos g set usuario_id = null, telefono = null, nota = null, motivo = null
    where g.recibido_en < now() - interval '5 years' and num_nonnulls(g.usuario_id, g.telefono, g.nota, g.motivo) > 0
    returning g.id
  )
  delete from public.pagos_cambios c using viejos v where c.pago_id = v.id;
end;
$$;
select cron.schedule('olvidar-pagos', '17 8 * * *', 'select public.olvidar_pagos()');

-- Al borrarse una cuenta se queda la cuenta del dinero, sin nada de la persona.
create function public.soltar_pagos() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.pagos_cambios c set detalle = null
  from public.pagos g where g.id = c.pago_id and g.usuario_id = old.id;
  update public.pagos g
     set usuario_id = null, telefono = null, nota = null, motivo = null,
         razones = case when g.estado in ('por_confirmar', 'por_revisar') then '{sin_conductor}' else g.razones end,
         estado = case when g.estado = 'por_confirmar' then 'por_revisar' else g.estado end
   where g.usuario_id = old.id;
  return old;
end;
$$;
create trigger perfiles_soltar_pagos before delete on public.perfiles for each row execute function public.soltar_pagos();

revoke execute on function public.pago_a_cambiar, public.pagos_sin_llegar, public.resumen_pagos, public.confirmar_pendientes,
  public.olvidar_pagos, public.soltar_pagos from public, anon, authenticated;
revoke execute on function public.control_recibir_sms, public.mi_pago, public.avisar_pago, public.control_confirmar_pago,
  public.control_rechazar_pago, public.control_unir_pago, public.control_registrar_pago, public.control_deshacer_pago,
  public.control_pagos from public, anon;
grant execute on function public.control_recibir_sms, public.mi_pago, public.avisar_pago, public.control_confirmar_pago,
  public.control_rechazar_pago, public.control_unir_pago, public.control_registrar_pago, public.control_deshacer_pago,
  public.control_pagos to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
