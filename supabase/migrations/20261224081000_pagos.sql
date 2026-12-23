-- El dinero que llegó, contrastado con lo que debe cada conductor (P2). Reglas: docs/15-control-cobro-y-ayuda.md.
--
-- Lo que diga el conductor no activa nada: hace falta la transferencia que recibió quien cobra, o que un administrador lo apunte a mano.
-- Todo lo que cambia un pago empieza por turno_de_cobro(): va de uno en uno.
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

create table public.pagos (
  -- Lo crea la app de control.
  id            uuid primary key,
  medio         text not null check (medio in ('transferencia', 'efectivo', 'manual')),
  estado        text not null check (estado in ('por_confirmar', 'por_revisar', 'confirmado', 'rechazado')),
  -- Por qué está por revisar.
  razones       text[] not null default '{}',
  importe       numeric(12, 2) not null check (importe > 0),
  moneda        text not null check (moneda ~ '^[A-Z]{3}$'),
  -- El mensaje de un pago apuntado a mano, si llegó después: {importe, moneda, fecha, cuenta, telefono}.
  sms           jsonb,
  -- Ese mensaje no dice lo mismo que lo apuntado, y nadie lo ha mirado aún.
  discrepancia  boolean not null default false,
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
  -- Lo que hay que devolver para decidirlo: si no coincide, cambió mientras se miraba.
  cambiada_en   timestamptz not null default clock_timestamp(),
  check ((estado in ('confirmado', 'rechazado')) = (resuelto_en is not null)),
  check (medio <> 'transferencia' or numero is not null)
);
comment on table public.pagos is 'Transferencias recibidas y pagos apuntados a mano. A los 5 años, o al borrarse la cuenta, quedan sin nada de la persona.';
create index pagos_pendientes on public.pagos (recibido_en) where estado in ('por_confirmar', 'por_revisar');
create index pagos_resueltos on public.pagos (estado, resuelto_en desc) where resuelto_en is not null;
create index pagos_usuario on public.pagos (usuario_id, recibido_en desc);
create index pagos_esperado on public.pagos (esperado_id);
create index pagos_discrepancia on public.pagos (recibido_en) where discrepancia;

-- Solo si cambia algo: volver a compararlo y que quede igual no cuenta.
create function public.tocar_pago() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.cambiada_en := clock_timestamp();
  return new;
end;
$$;
revoke execute on function public.tocar_pago from public, anon, authenticated;
create trigger pagos_cambiada_en before update on public.pagos
for each row when (old.* is distinct from new.*) execute function public.tocar_pago();

create table public.pagos_cambios (
  id      bigint generated always as identity primary key,
  pago_id uuid not null references public.pagos (id) on delete cascade,
  en      timestamptz not null default now(),
  -- Vacío: fue el servidor.
  quien   uuid references auth.users (id) on delete set null,
  correo  text,
  hecho   text not null check (hecho in ('unido', 'confirmado', 'rechazado', 'deshecho', 'aceptado')),
  -- De quién era entonces. Su nombre se lee del perfil: si borra la cuenta, desaparece también de aquí.
  de      uuid references public.perfiles (id) on delete set null,
  detalle text
);
comment on table public.pagos_cambios is 'Quién hizo qué con cada pago y cuándo.';
create index pagos_cambios_pago on public.pagos_cambios (pago_id, id);
create index pagos_cambios_de on public.pagos_cambios (de);

create table public.avisos_pago (
  usuario_id uuid not null references public.perfiles (id) on delete cascade,
  numero     text not null,
  en         timestamptz not null default now(),
  primary key (usuario_id, numero)
);
comment on table public.avisos_pago is 'Los números de transacción que dice cada conductor. Se olvidan a los 90 días.';
create index avisos_pago_numero on public.avisos_pago (numero);

-- Desde cuándo tiene cada uno su teléfono de ahora. Fuera de «public»: la API no la ve. A quien ya estaba no se sabe: desde hoy.
create table privado.telefonos_desde (
  usuario_id uuid primary key references public.perfiles (id) on delete cascade,
  telefono   text not null,
  desde      timestamptz not null default now()
);
insert into privado.telefonos_desde (usuario_id, telefono)
select p.id, coalesce(public.telefono_normal(p.telefono), '') from public.perfiles p where p.telefono is not null;

create function public.apuntar_telefono_desde() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into privado.telefonos_desde as t (usuario_id, telefono) values (new.id, coalesce(public.telefono_normal(new.telefono), ''))
  on conflict (usuario_id) do update set telefono = excluded.telefono, desde = now() where t.telefono <> excluded.telefono;
  return null;
end;
$$;
revoke execute on function public.apuntar_telefono_desde from public, anon, authenticated;
create trigger perfiles_telefono_desde after insert or update of telefono on public.perfiles
for each row when (new.telefono is not null) execute function public.apuntar_telefono_desde();

alter table privado.telefonos_desde enable row level security;
revoke all on privado.telefonos_desde from public, anon, authenticated;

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

select pg_temp.cambiar('public.situacion_licencia(uuid)', $v$then null else 'sin_pagar' end$v$,
  $n$then null when public.pago_en_revision(l.usuario_id) then 'pago_en_revision' else 'sin_pagar' end$n$);
-- Para las apps ya instaladas es lo mismo que no haber pagado.
select pg_temp.cambiar('public.verificar_licencia(text)', $v$when s.causa = 'sin_pagar' then 'caducada'$v$,
  $n$when s.causa in ('sin_pagar', 'pago_en_revision') then 'caducada'$n$);
select pg_temp.cambiar('public.control_conductores(jsonb, text, integer)', $v$f ->> 'causa' not in ('sin_pagar', $v$,
  $n$f ->> 'causa' not in ('sin_pagar', 'pago_en_revision', $n$);
-- Mientras se revisa un pago, lo que debe no se olvida ni se cambia.
select pg_temp.cambiar('public.preparar_pagos()', 'and not public.le_toca_pagar(e.usuario_id)',
  'and not public.le_toca_pagar(e.usuario_id) and not public.pago_en_revision(e.usuario_id)');
select pg_temp.cambiar('public.esperar_pago(uuid)', $v$if e.creado_en < now() - interval '30 days' then$v$,
  $n$if e.creado_en < now() - interval '30 days'
       and not exists (select 1 from public.pagos g where g.usuario_id = p_usuario and g.estado in ('por_confirmar', 'por_revisar')) then$n$);
select pg_temp.cambiar('public.control_deshacer_asignacion(uuid)', 'and e.avisado_en is null',
  'and e.avisado_en is null and not public.pago_en_revision(e.usuario_id)');
-- El modo automático, cerrado hasta probarlo con una transferencia real: para abrirlo, otra migración quita esto. Apagarlo se puede siempre.
alter table public.ajustes add column pago_automatico_max numeric(10, 2) check (pago_automatico_max > 0);
comment on column public.ajustes.pago_automatico_max is 'Por encima de este importe un pago no se confirma solo. Vacío = sin tope.';
select pg_temp.cambiar('public.control_cambiar_ajustes(jsonb)', 'select array_agg(k) into claves from jsonb_object_keys(cambios) k',
  $n$if nuevos.pago_automatico and not viejos.pago_automatico then
    raise exception 'Disponible más adelante' using errcode = 'PT409', detail = 'aun_no';
  end if;

  select array_agg(k) into claves from jsonb_object_keys(cambios) k$n$);
-- Lo que confirma el servidor solo no lo hizo quien estaba conectado.
select pg_temp.cambiar('public.apuntar_cambio_licencia()', 'yo uuid := auth.uid();',
  $n$yo uuid := case when current_setting('cobro.automatico', true) = 'si' then null else auth.uid() end;$n$);
select pg_temp.cambiar('public.apuntar_cambio_licencia()', $v$select p.id, yo, auth.jwt() ->> 'email', lo_que_cambia$v$,
  $n$select p.id, yo, case when yo is not null then auth.jwt() ->> 'email' end, lo_que_cambia$n$);

-- ---------------------------------------------------------------------------------------------
-- Los días pagados no se gastan mientras es gratis
-- ---------------------------------------------------------------------------------------------

alter table public.licencias
  add column guardado interval not null default '0' check (guardado >= '0'),
  add column guardado_en timestamptz;
comment on column public.licencias.guardado is
  'Lo que tenía pagado y sin gastar cuando se aplazó o se quitó la fecha de cobro: se suma a la prueba que tendrá al volver a empezar.';

-- En cuanto «hasta» se escribe a partir de aquí ya lo lleva dentro: no se suma dos veces.
select pg_temp.cambiar('public.plazo_licencia(public.licencias, public.ajustes)',
  'a.cobro_desde + make_interval(days => case when l.sin_prueba then 0 else a.dias_prueba end) end)',
  'a.cobro_desde + make_interval(days => case when l.sin_prueba then 0 else a.dias_prueba end) + l.guardado end)');

-- Lo que le queda después de lo que tendría gratis, sin pasar de lo que ha pagado.
create function public.guardar_pagado(viejos public.ajustes)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.licencias l set guardado = x.queda, guardado_en = now()
  from (
    select o.id, least(make_interval(days => p.dias), greatest(interval '0', z.vence - greatest(now(),
             greatest(o.conductor_desde, viejos.cobro_desde)
               + make_interval(days => case when o.sin_prueba then 0 else viejos.dias_prueba end)))) as queda
    from (select g.usuario_id, sum(g.dias)::integer as dias from public.pagos g
          where g.estado = 'confirmado' and g.usuario_id is not null group by g.usuario_id) p
    join public.licencias o on o.usuario_id = p.usuario_id
    cross join lateral public.plazo_licencia(o, viejos) z
    where o.conductor_desde is not null
  ) x
  where l.id = x.id;
$$;
revoke execute on function public.guardar_pagado from public, anon, authenticated;
select pg_temp.cambiar('public.control_cambiar_ajustes(jsonb)', '-- Nunca se acorta lo ya dado',
  $n$if viejos.cobro_desde is distinct from nuevos.cobro_desde and viejos.cobro_desde is not null then
    perform public.guardar_pagado(viejos);
  end if;

  -- Nunca se acorta lo ya dado$n$);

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

create function public.apuntar_pago(p_pago uuid, p_hecho text, p_detalle text default null, p_automatico boolean default false)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.pagos_cambios (pago_id, de, quien, correo, hecho, detalle)
  select p_pago, (select g.usuario_id from public.pagos g where g.id = p_pago), case when not p_automatico then auth.uid() end, case when not p_automatico then auth.jwt() ->> 'email' end, p_hecho, p_detalle;
$$;

-- Otro suyo sin decidir, o ya pagó hace menos de medio periodo: puede ser por adelantado, o el mismo pago dos veces.
create function public.tiene_otro_pago(p_usuario uuid, p_pago uuid, p_dias integer)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.pagos o
    where o.usuario_id = p_usuario and o.id <> p_pago and (o.estado in ('por_confirmar', 'por_revisar')
      or o.estado = 'confirmado' and o.resuelto_en > now() - make_interval(days => greatest(1, coalesce(p_dias, 30) / 2))));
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
  visto public.pagos_esperados;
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
  -- Vale lo que se comparó y se enseña, aunque la tarifa haya cambiado después.
  select * into visto from public.pagos_esperados x where x.id = g.esperado_id;
  if not found then
    visto := e;
  end if;
  if p_dias is null and visto.id is not null and (g.importe, g.moneda) is distinct from (visto.importe, visto.moneda) then
    raise exception 'Pagó % % y debía % %: di cuántos días le das', trim_scale(g.importe), g.moneda, trim_scale(visto.importe), visto.moneda
      using errcode = 'invalid_parameter_value', detail = 'faltan_dias';
  end if;
  los_dias := coalesce(p_dias, visto.dias);
  if los_dias is null or los_dias not between 1 and 366 then
    raise exception 'Di cuántos días paga: de 1 a 366' using errcode = 'invalid_parameter_value', detail = 'faltan_dias';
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
  -- Los demás suyos sin decidir pueden ser este mismo.
  update public.pagos x set estado = 'por_revisar', razones = x.razones || 'doble'::text
  where x.usuario_id = g.usuario_id and x.id <> p_id and x.estado in ('por_confirmar', 'por_revisar') and 'doble' <> all (x.razones);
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
  llego date;
begin
  select * into g from public.pagos x where x.id = p_id for update;
  llego := (g.recibido_en at time zone 'America/Havana')::date;
  if not found or g.estado not in ('por_confirmar', 'por_revisar') then
    return;
  end if;
  select * into a from public.ajustes;

  -- Alguien lo deshizo: no es de quien parecía. Espera a que un administrador lo una; solo se añade que otro lo pide.
  if 'deshecho' = any (g.razones) then
    if 'varios_conductores' <> all (g.razones) and exists (
      select 1 from public.avisos_pago v where v.numero = g.numero and v.usuario_id is distinct from g.usuario_id) then
      update public.pagos x set razones = x.razones || 'varios_conductores'::text where x.id = p_id;
    end if;
    return;
  end if;

  if g.a_mano then
    quien := g.usuario_id;
    if quien is null then
      r := r || 'sin_conductor'::text;
    end if;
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
    -- Cambiarse el teléfono no basta para quedarse un pago: hay que llevarlo un mes o decir el número.
    if quien = any (del_telefono) and quien <> all (lo_dicen) and not exists (
      select 1 from privado.telefonos_desde t
      where t.usuario_id = quien and t.telefono = g.telefono and t.desde <= g.recibido_en - interval '30 days') then
      r := r || 'telefono_nuevo'::text;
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
    if public.tiene_otro_pago(quien, g.id, e.dias) then
      r := r || 'doble'::text;
    end if;
  end if;
  if g.cuenta is null or g.cuenta is distinct from (select right(d.tarjeta, 4) from privado.datos_cobro d) then
    r := r || 'cuenta'::text;
  end if;
  if g.fecha not between llego - 10 and llego + 1 then
    r := r || 'fecha'::text;
  end if;

  update public.pagos x
     set usuario_id = quien, esperado_id = e.id, dias = e.dias, razones = r,
         estado = case when r <@ '{telefono_nuevo}' then 'por_confirmar' else 'por_revisar' end
   where x.id = p_id;
  if r = '{}' and a.pago_automatico and not g.a_mano and g.importe <= coalesce(a.pago_automatico_max, g.importe) then
    perform public.confirmar_pago(p_id, null, true);
  end if;
end;
$$;

-- Si uno da un error, se queda por revisar y los demás siguen.
create function public.contrastar_sin_parar(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.contrastar_pago(p_id);
exception when others then
  raise warning 'No se pudo comparar el pago %: %', p_id, sqlerrm;
  update public.pagos x set estado = 'por_revisar', razones = '{fallo}' where x.id = p_id and x.estado in ('por_confirmar', 'por_revisar');
end;
$$;

-- Llega el mensaje de un número que ya se apuntó a mano. Si lo apuntado sigue valiendo, no cuenta otra vez, pero se comparan. Si se
-- había rechazado o deshecho, el dinero sí llegó: pasa a ser esa transferencia y hay que decir de quién es.
create function public.casar_sms(p_numero text, el_sms jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos;
begin
  select * into g from public.pagos x where x.numero = p_numero for update;
  if not found or g.medio = 'transferencia' or g.sms is not null then
    return;
  end if;
  update public.pagos x
     set sms = el_sms,
         discrepancia = g.estado = 'confirmado' and (
           (el_sms ->> 'importe')::numeric <> g.importe or el_sms ->> 'moneda' <> g.moneda
           or coalesce(el_sms ->> 'telefono' <> (select public.telefono_normal(p.telefono) from public.perfiles p where p.id = g.usuario_id), false))
   where x.id = g.id;
  if g.estado <> 'confirmado' then
    perform public.volver_transferencia(g.id);
  end if;
end;
$$;

-- El dinero está: queda por revisar, con lo que dice el mensaje.
create function public.volver_transferencia(p_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.pagos x
     set medio = 'transferencia', estado = 'por_revisar', razones = '{deshecho}', a_mano = true, resuelto_en = null, motivo = null,
         importe = coalesce((x.sms ->> 'importe')::numeric, x.importe), moneda = coalesce(x.sms ->> 'moneda', x.moneda),
         fecha = coalesce((x.sms ->> 'fecha')::date, x.fecha), cuenta = coalesce(x.sms ->> 'cuenta', x.cuenta),
         telefono = coalesce(x.sms ->> 'telefono', x.telefono), sms = null, discrepancia = false
   where x.id = p_id;
$$;

create function public.pago_para_control(g public.pagos)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', g.id, 'estado', g.estado, 'cambiada_en', g.cambiada_en,
    'razones', case when g.estado in ('por_confirmar', 'por_revisar') and g.razones <> '{}' then to_jsonb(g.razones) end,
    'discrepancia', case when g.discrepancia then g.sms end,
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
                  'hecho', c.hecho, 'detalle', coalesce(c.detalle, case when c.hecho = 'unido' then
                    (select p.nombre from public.perfiles p where p.id = c.de) end)) order by c.id)
                from public.pagos_cambios c where c.pago_id = g.id)));
$$;

revoke execute on function public.pago_en_revision, public.numero_transaccion, public.apuntar_pago, public.tiene_otro_pago,
  public.confirmar_pago, public.contrastar_pago, public.contrastar_sin_parar, public.casar_sms, public.volver_transferencia, public.pago_para_control from public, anon, authenticated;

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

  perform public.turno_de_cobro();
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
    else
      perform public.casar_sms(s.numero, jsonb_strip_nulls(jsonb_build_object(
        'importe', trim_scale(s.importe), 'moneda', s.moneda, 'fecha', s.fecha, 'cuenta', s.cuenta, 'telefono', s.telefono)));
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
    perform public.contrastar_sin_parar(nuevo);
  end loop;

  return (
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'id', x.v -> 'id', 'estado', coalesce(g.estado, 'no_vale'),
             'razones', case when g.estado in ('por_confirmar', 'por_revisar') and g.razones <> '{}' then to_jsonb(g.razones) end,
             'discrepancia', nullif(g.discrepancia, false),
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
  if le_toca or exists (select 1 from public.pagos_esperados x where x.usuario_id = yo and x.estado = 'abierto') then
    e := public.esperar_pago(yo);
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
              where (le_toca and not revisando or p_pagar) and s.vence is not null and l.causa is distinct from 'bloqueado'
                and public.falta_dato_cobro() is null),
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

  -- Su mensaje puede llegar en este mismo instante: uno espera al otro y el segundo ve lo que dejó el primero.
  perform public.turno_de_cobro();
  if num is not null then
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
    perform public.contrastar_sin_parar(g.id);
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

-- p_cambiada_en: lo que decía el pago en la lista. Si ya no coincide, alguien lo cambió, o la orden anterior sí llegó y se cortó la
-- respuesta: repetirla no pisa lo que haya hecho otro.
create function public.pago_a_cambiar(p_id uuid, p_cambiada_en timestamptz)
returns public.pagos
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos;
begin
  perform public.solo_admin();
  perform public.turno_de_cobro();
  select * into g from public.pagos x where x.id = p_id for update;
  if not found then
    raise exception 'Ese pago no existe' using errcode = 'PT404';
  end if;
  if g.cambiada_en is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;
  return g;
end;
$$;

-- p_usuario: el conductor que enseñaba la pantalla. p_dias: obligatorio si no pagó justo lo que debía; si no, solo para dar otros.
create function public.control_confirmar_pago(p_id uuid, p_usuario uuid, p_cambiada_en timestamptz, p_dias integer default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos := public.pago_a_cambiar(p_id, p_cambiada_en);
begin
  if g.estado not in ('por_confirmar', 'por_revisar') or g.usuario_id is distinct from p_usuario then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;
  perform public.confirmar_pago(p_id, p_dias, false);
  return (select public.pago_para_control(x) from public.pagos x where x.id = p_id);
end;
$$;
comment on function public.control_confirmar_pago is 'Solo admin: confirma y activa o alarga la licencia, una sola vez.';

create function public.control_rechazar_pago(p_id uuid, p_cambiada_en timestamptz, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos := public.pago_a_cambiar(p_id, p_cambiada_en);
  el_motivo text := btrim(coalesce(p_motivo, ''));
begin
  if g.estado = 'confirmado' then
    raise exception 'Ya está confirmado: deshazlo antes' using errcode = 'PT409';
  end if;
  if g.estado = 'rechazado' then
    raise exception 'Ya está rechazado' using errcode = 'PT409';
  end if;
  if char_length(el_motivo) not between 3 and 200 then
    raise exception 'El motivo debe tener entre 3 y 200 letras' using errcode = 'invalid_parameter_value';
  end if;
  update public.pagos x set estado = 'rechazado', resuelto_en = now(), motivo = el_motivo where x.id = p_id;
  -- Deja de estar «en revisión».
  update public.pagos_esperados e set avisado_en = null where e.usuario_id = g.usuario_id and e.estado = 'abierto';
  perform public.apuntar_pago(p_id, 'rechazado', el_motivo);
  return (select public.pago_para_control(x) from public.pagos x where x.id = p_id);
end;
$$;
comment on function public.control_rechazar_pago is 'Solo admin: rechaza un pago con un motivo, que el conductor ve. El número queda usado.';

create function public.control_unir_pago(p_id uuid, p_cambiada_en timestamptz, p_usuario uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos := public.pago_a_cambiar(p_id, p_cambiada_en);
begin
  if g.estado = 'confirmado' then
    raise exception 'Ya está confirmado: deshazlo antes' using errcode = 'PT409';
  end if;
  if not exists (
    select 1 from public.perfiles p join public.licencias l on l.usuario_id = p.id
    where p.id = p_usuario and p.rol = 'conductor' and l.conductor_desde is not null) then
    raise exception 'Esa persona no es un conductor' using errcode = 'invalid_parameter_value';
  end if;
  update public.pagos x
     set estado = 'por_revisar', razones = '{}', resuelto_en = null, motivo = null, a_mano = true, usuario_id = p_usuario
   where x.id = p_id;
  perform public.apuntar_pago(p_id, 'unido');
  perform public.contrastar_pago(p_id);
  return (select public.pago_para_control(x) from public.pagos x where x.id = p_id);
end;
$$;
comment on function public.control_unir_pago is
  'Solo admin: dice de qué conductor es una transferencia, también una rechazada por error. Falta confirmarla.';

-- Lo que se cobró sin SMS. p_numero, si lo trae la captura: así su SMS, si llega después, no cuenta otra vez.
-- p_otro_mas: aunque ya tenga un pago sin decidir o reciente. Sin eso, el mismo pago podría contar dos veces.
create function public.control_registrar_pago(
  p_id       uuid,
  p_usuario  uuid,
  p_medio    text,
  p_importe  numeric,
  p_nota     text,
  p_dias     integer default null,
  p_numero   text default null,
  p_otro_mas boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  num text := public.numero_transaccion(p_numero);
  la_nota text := btrim(coalesce(p_nota, ''));
  g public.pagos;
begin
  perform public.solo_admin();
  if p_id is null or p_medio is null or p_medio not in ('efectivo', 'manual') or p_importe is null or char_length(la_nota) not between 3 and 300
     or num is null and nullif(btrim(p_numero), '') is not null then
    raise exception 'Faltan datos: medio, importe y una nota de 3 a 300 letras' using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from public.perfiles p where p.id = p_usuario) then
    raise exception 'Esa cuenta ya no existe' using errcode = 'PT404';
  end if;
  perform public.turno_de_cobro();
  select * into g from public.pagos x where x.id = p_id;
  if found then
    -- La misma orden repetida: se devuelve como esté ahora.
    if g.usuario_id is distinct from p_usuario or g.numero is distinct from num then
      raise exception 'Ese identificador ya es de otro pago' using errcode = 'PT409';
    end if;
    return public.pago_para_control(g);
  end if;
  if exists (select 1 from public.pagos x where x.numero = num) then
    raise exception 'Ese número de transacción ya está en la lista: búscalo y confírmalo allí' using errcode = 'PT409', detail = 'numero_usado';
  end if;
  if p_otro_mas is not true and public.tiene_otro_pago(p_usuario, p_id, coalesce(
    (select e.dias from public.pagos_esperados e where e.usuario_id = p_usuario and e.estado = 'abierto'),
    (select t.cada_dias from public.tarifa_de(p_usuario) t))) then
    raise exception 'Ya tiene otro pago reciente o sin decidir: puede ser el mismo' using errcode = 'PT409', detail = 'doble';
  end if;
  insert into public.pagos (id, medio, estado, importe, moneda, numero, fecha, usuario_id, a_mano, nota)
  values (p_id, p_medio, 'por_revisar', p_importe, 'CUP', num, (now() at time zone 'America/Havana')::date, p_usuario, true, la_nota);
  perform public.confirmar_pago(p_id, p_dias, false);
  return (select public.pago_para_control(x) from public.pagos x where x.id = p_id);
end;
$$;
comment on function public.control_registrar_pago is
  'Solo admin: apunta y confirma un pago en efectivo o a mano, con nota. Repetir la misma orden no lo apunta dos veces.';

-- Quita de la licencia lo que dio este pago, como si no se hubiera confirmado, y corrige los que se confirmaron después: el que
-- empezó a contar donde acababa este empieza donde habría empezado sin él.
create function public.quitar_dias(g public.pagos)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  l public.licencias;
  s public.pagos;
  margen interval := (select make_interval(days => a.dias_margen) from public.ajustes a);
  empezo timestamptz := g.hasta_despues - make_interval(days => g.dias);
  quita interval;
  antes interval;
  inicio timestamptz;
  primero boolean := true;
begin
  select * into l from public.licencias x where x.usuario_id = g.usuario_id for update;
  if not found then
    return;
  end if;
  -- Lo pagó estando en pausa: contó desde ese momento. Sin él, seguiría vencido desde antes.
  if empezo = g.resuelto_en then
    empezo := least(empezo, g.hasta_antes);
  end if;
  quita := g.hasta_despues - empezo;
  for s in
    select * from public.pagos x
    where x.usuario_id = g.usuario_id and x.id <> g.id and x.estado = 'confirmado' and x.hasta_despues > g.hasta_despues
      and x.resuelto_en >= g.resuelto_en
    order by x.resuelto_en, x.hasta_despues
  loop
    inicio := s.hasta_despues - make_interval(days => s.dias);
    antes := quita;
    -- No empezó justo donde acababa este (se alargó, o se aplazó el cobro): solo se quitan sus días.
    if primero and inicio <> g.hasta_despues then
      quita := least(quita, make_interval(days => g.dias));
    end if;
    quita := case
      -- Este también se pagó en pausa: no dependía del anterior.
      when inicio = s.resuelto_en then interval '0'
      when inicio - quita + margen > s.resuelto_en then quita
      else greatest(interval '0', inicio - s.resuelto_en) end;
    update public.pagos x
       set hasta_antes = s.hasta_antes - antes, hasta_despues = s.hasta_despues - quita,
           tipo_antes = case when primero then g.tipo_antes else s.tipo_antes end
     where x.id = s.id;
    primero := false;
  end loop;
  update public.licencias x
     set hasta = greatest(x.desde + interval '1 second', case
           when not primero then x.hasta - quita
           when x.hasta = g.hasta_despues then g.hasta_antes
           else x.hasta - make_interval(days => g.dias) end),
         tipo = case when exists (select 1 from public.pagos o where o.usuario_id = x.usuario_id and o.id <> g.id and o.estado = 'confirmado')
                     then x.tipo else g.tipo_antes end,
         -- Si se aplazó el cobro después de este pago, sus días también se guardaron.
         guardado = case when g.resuelto_en <= x.guardado_en
                         then greatest(interval '0', x.guardado - make_interval(days => g.dias)) else x.guardado end
   where x.id = l.id;
end;
$$;

create function public.control_deshacer_pago(p_id uuid, p_cambiada_en timestamptz, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos := public.pago_a_cambiar(p_id, p_cambiada_en);
  el_motivo text := btrim(coalesce(p_motivo, ''));
begin
  if g.estado <> 'confirmado' then
    raise exception 'Ese pago no está confirmado' using errcode = 'PT409';
  end if;
  if char_length(el_motivo) not between 3 and 200 then
    raise exception 'El motivo debe tener entre 3 y 200 letras' using errcode = 'invalid_parameter_value';
  end if;
  perform public.quitar_dias(g);
  -- Vuelve a deberlo, salvo que ya deba el siguiente.
  update public.pagos_esperados e set estado = 'abierto', avisado_en = null
  where e.id = g.esperado_id
    and not exists (select 1 from public.pagos_esperados o where o.usuario_id = e.usuario_id and o.estado = 'abierto');
  update public.pagos x
     set estado = 'rechazado', resuelto_en = now(), motivo = el_motivo, razones = '{deshecho}', a_mano = true,
         tipo_antes = null, hasta_antes = null, hasta_despues = null
   where x.id = p_id;
  -- El dinero de una transferencia sigue ahí: hay que decir de quién es o rechazarla. Lo apuntado a mano sin mensaje no vale.
  if g.medio = 'transferencia' or g.sms is not null then
    perform public.volver_transferencia(p_id);
  end if;
  perform public.apuntar_pago(p_id, 'deshecho', el_motivo);
  return (select public.pago_para_control(x) from public.pagos x where x.id = p_id);
end;
$$;
comment on function public.control_deshacer_pago is
  'Solo admin: quita lo que dio una confirmación equivocada. La transferencia vuelve a «por revisar»; lo apuntado a mano queda rechazado.';

create function public.control_aceptar_pago(p_id uuid, p_cambiada_en timestamptz)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.pagos := public.pago_a_cambiar(p_id, p_cambiada_en);
begin
  if not g.discrepancia then
    raise exception 'Ese pago no tiene nada que aceptar' using errcode = 'PT409';
  end if;
  update public.pagos x set discrepancia = false where x.id = p_id;
  perform public.apuntar_pago(p_id, 'aceptado');
  return (select public.pago_para_control(x) from public.pagos x where x.id = p_id);
end;
$$;
comment on function public.control_aceptar_pago is
  'Solo admin: el mensaje no dice lo mismo que lo apuntado a mano, pero está bien. Si no lo está, se deshace el pago.';
revoke execute on function public.quitar_dias from public, anon, authenticated;

-- p_estado: por_confirmar, por_revisar, confirmado, rechazado, discrepancia (su mensaje no dice lo mismo) o avisado (dicen que pagaron
-- y no ha llegado nada). De 20 en 20.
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
     or p_estado not in ('por_confirmar', 'por_revisar', 'confirmado', 'rechazado', 'discrepancia', 'avisado') then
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
      where (p_estado is null or case when p_estado = 'discrepancia' then y.discrepancia else y.estado = p_estado end) and (p_usuario is null or y.usuario_id = p_usuario)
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
    'discrepancia', nullif((select count(*) from public.pagos d where d.discrepancia), 0),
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
  perform public.turno_de_cobro();
  for cual in select g.id from public.pagos g where g.estado = 'por_confirmar' and not g.a_mano order by g.usuario_id, g.id loop
    perform public.contrastar_sin_parar(cual);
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
  perform public.turno_de_cobro();
  delete from public.avisos_pago v where v.en < now() - interval '90 days';
  -- Dinero que no era de un conductor: el teléfono no hace falta.
  update public.pagos g set telefono = null, sms = g.sms - 'telefono'
  where (g.telefono is not null or g.sms ? 'telefono') and g.recibido_en < now() - interval '90 days' and (g.estado = 'rechazado' or g.usuario_id is null);
  -- A los 5 años queda el número, para que no se use otra vez, y el importe.
  with viejos as (
    update public.pagos g set usuario_id = null, telefono = null, nota = null, motivo = null, sms = null, discrepancia = false
    where g.recibido_en < now() - interval '5 years' and num_nonnulls(g.usuario_id, g.telefono, g.nota, g.motivo, g.sms) > 0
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
  -- Los pagos que son suyos, y los que lo fueron antes de unirlos a otro.
  update public.pagos_cambios c set detalle = null
  where c.detalle is not null
    and (c.de = old.id or exists (select 1 from public.pagos g where g.id = c.pago_id and g.usuario_id = old.id));
  update public.pagos g
     set usuario_id = null, telefono = null, nota = null, motivo = null, sms = g.sms - 'telefono',
         razones = case when g.estado not in ('por_confirmar', 'por_revisar') then g.razones
                        when 'deshecho' = any (g.razones) then '{deshecho,sin_conductor}' else '{sin_conductor}' end,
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
  public.control_aceptar_pago, public.control_pagos from public, anon;
grant execute on function public.control_recibir_sms, public.mi_pago, public.avisar_pago, public.control_confirmar_pago,
  public.control_rechazar_pago, public.control_unir_pago, public.control_registrar_pago, public.control_deshacer_pago,
  public.control_aceptar_pago, public.control_pagos to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
