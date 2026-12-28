-- La lista de espera del pago (8B2). Contrato: docs/17-ola-8.md, «1 · Pago» y «Si se interrumpe el pago».
--
-- Al enseñarle a dónde pagar, el servidor apunta un pago «empezado». Cuando dice que pagó, o que no sabe, pasa a la lista de espera y sigue
-- trabajando hasta que un administrador lo rechace: al cumplirse las horas solo se avisa a los administradores. Lo que manda el teléfono
-- ayuda a encontrar el pago y nunca lo confirma. Las apps ya instaladas llaman igual y reciben lo mismo: lo nuevo solo sale si mandan un id.
-- Nada de aquí enciende el cobro.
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
-- Los ajustes
-- ---------------------------------------------------------------------------------------------

insert into privado.campos_funcion (funcion, orden, clave, tipo, inicial, opciones, titulo, que_cambia) values
  ('pago', 1, 'confirmacion_sms', 'elegir', '"obligatoria"',
   '[{"valor": "obligatoria", "nombre": "Obligatoria"}, {"valor": "recomendada", "nombre": "Recomendada"}]',
   'Confirmar con el SMS del pago', 'La ven al abrir otra vez la pantalla de pago.'),
  ('pago', 3, 'pago_a_mano', 'elegir', '"con_toque"',
   '[{"valor": "no", "nombre": "No vale"}, {"valor": "con_toque", "nombre": "Vale, con un toque tuyo"}, {"valor": "solo", "nombre": "Vale solo"}]',
   'Si el conductor pega su SMS o escribe el número', 'Todavía no cambia nada: contará cuando los dos SMS se junten solos.');
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, mayor_que, titulo, que_cambia) values
  ('pago', 2, 'horas_verificacion', 'numero', 1, 168, '24', 'aviso_verificacion_h', 'Horas para encontrar un pago',
   'A los que esperan no se les acorta; si sube, se les alarga. Al cumplirse se te avisa: nadie queda en pausa solo.'),
  ('pago', 4, 'aviso_verificacion_h', 'numero', 1, 24, '4', null, 'Horas antes del final en que un pago sale como urgente', 'Desde ese momento.'),
  ('pago', 6, 'buscar_numero_h', 'numero', 1, 24, '6', null, 'Horas hasta recordarle que busque su número',
   'Los recordatorios ya puestos no cambian.'),
  ('pago', 7, 'avisos_abiertos', 'numero', 1, 10, '3', null, 'Pagos que puede tener esperando a la vez', 'Los que haya siguen.'),
  ('pago', 9, 'horas_consulta', 'numero', 0, 168, '48', null, 'Horas de más si no pudo comprobar si pagó', 'A los avisos nuevos.');
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, patron, inicial, titulo, que_cambia) values
  ('pago', 10, 'codigo_entrar', 'texto', 2, 20, '[0-9*#X]+', '"*444*40*XX#"', 'Código para entrar. XX es el número del banco',
   'Al abrir otra vez la pantalla de pago.'),
  ('pago', 11, 'codigo_transferir', 'texto', 2, 20, '[0-9*#]+', '"*444*45#"', 'Código para transferir', 'Al abrir otra vez la pantalla de pago.'),
  ('pago', 12, 'codigo_salir', 'texto', 2, 20, '[0-9*#]+', '"*444*70#"', 'Código para salir', 'Al abrir otra vez la pantalla de pago.'),
  ('pago', 13, 'codigo_operaciones', 'texto', 2, 20, '[0-9*#]+', '"*444*48#"', 'Código de las últimas operaciones',
   'Al abrir otra vez la pantalla de pago.');
insert into privado.campos_funcion
  (funcion, orden, clave, tipo, minimo, maximo, letras_min, letras_max, dato, patron, inicial, titulo, que_cambia) values
  ('pago', 14, 'pago_bancos', 'fichas', 1, 10, 2, 40, 'Número', '[0-9]{2}',
   '[{"nombre": "BPA", "dato": "01", "icono": "banco", "orden": 1, "activa": true},
     {"nombre": "BANDEC", "dato": "02", "icono": "banco", "orden": 2, "activa": true},
     {"nombre": "Metropolitano", "dato": "03", "icono": "banco", "orden": 3, "activa": true}]',
   'Bancos para pagar por código', 'Al abrir otra vez la pantalla de pago.');

create function privado.ajuste_pago(p_clave text)
returns integer
language sql
stable
set search_path = ''
as $$
  select (privado.valores_funcion('pago') ->> p_clave)::integer;
$$;

-- ---------------------------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------------------------

-- Fuera de «public»: la API no la ve.
create table privado.esperas_pago (
  -- El número corto: el que se dice por teléfono o por chat.
  n             bigint generated always as identity primary key,
  usuario_id    uuid not null references public.perfiles (id) on delete cascade,
  -- Lo crea el teléfono. Cada cuenta tiene los suyos: el de otra no dice nada.
  id            uuid not null,
  otros_ids     uuid[] not null default '{}',
  estado        text not null default 'empezado'
                check (estado in ('empezado', 'esperando', 'encontrado', 'a_mano', 'confirmado', 'rechazado')),
  -- Copiado de lo que debía: la deuda se puede borrar.
  deuda         uuid,
  importe       numeric(12, 2),
  moneda        text,
  dias          integer,
  importe_dicho numeric(12, 2),
  tarjeta_id    uuid references privado.tarjetas_cobro (id) on delete set null,
  numero        text check (numero ~ '^[A-Z0-9]{8,20}$'),
  origen        text check (origen in ('sms', 'lista', 'escrito')),
  no_sabe       boolean not null default false,
  empezado_en   timestamptz not null default now(),
  visto_en      timestamptz not null default now(),
  avisado_en    timestamptz,
  pagado_en     timestamptz,
  desde         timestamptz,
  extra_h       integer not null default 0,
  antes         timestamptz,
  vencida_en    timestamptz,
  sin_horas     boolean not null default false,
  pago_id       uuid,
  motivo        text check (char_length(motivo) <= 200),
  cambiada_en   timestamptz not null default clock_timestamp(),
  unique (usuario_id, id),
  unique (usuario_id, numero),
  check (num_nonnulls(avisado_en, desde, antes) in (0, 3)),
  check (estado <> 'empezado' or avisado_en is null),
  check (estado <> 'esperando' or avisado_en is not null),
  check (estado not in ('encontrado', 'confirmado') or pago_id is not null)
);
comment on table privado.esperas_pago is
  'Cada pago que un conductor empezó o dice que hizo. El dinero que llegó está en public.pagos: aquí, cuál es el suyo y si sigue trabajando.';
comment on column privado.esperas_pago.otros_ids is 'Otros ids del mismo pago: otro teléfono de la misma cuenta, o la app instalada otra vez.';
comment on column privado.esperas_pago.importe_dicho is 'Lo que dice el teléfono que pagó, si no es lo que debía. Solo se enseña.';
comment on column privado.esperas_pago.visto_en is 'La última vez que se le enseñó a dónde pagar.';
comment on column privado.esperas_pago.pagado_en is 'Cuándo dice el teléfono que pagó. Solo se enseña.';
comment on column privado.esperas_pago.desde is 'Desde cuándo cuentan las horas: el primer aviso de esa deuda. Avisar otra vez no las renueva.';
comment on column privado.esperas_pago.extra_h is 'Horas de más por no poder comprobarlo, una vez por deuda.';
comment on column privado.esperas_pago.vencida_en is 'Cuándo se avisó a los administradores de que se cumplieron las horas.';
comment on column privado.esperas_pago.sin_horas is 'Un administrador rechazó otro aviso de la misma deuda: se busca, pero mientras no sigue trabajando.';
comment on column privado.esperas_pago.pago_id is 'El de public.pagos con el que se unió.';
-- Uno solo sin contestar: no se acumulan.
create unique index esperas_pago_empezado on privado.esperas_pago (usuario_id) where estado = 'empezado';
create index esperas_pago_numero on privado.esperas_pago (numero);
create index esperas_pago_pago on privado.esperas_pago (pago_id);
create index esperas_pago_vivas on privado.esperas_pago (antes) where estado in ('esperando', 'encontrado', 'a_mano');

create table privado.esperas_cambios (
  id     bigint generated always as identity primary key,
  espera bigint not null references privado.esperas_pago (n) on delete cascade,
  en     timestamptz not null default now(),
  quien  uuid references auth.users (id) on delete set null,
  correo text,
  hecho  text not null check (hecho in ('rechazado', 'reabierto')),
  motivo text
);
comment on table privado.esperas_cambios is 'Qué administrador rechazó o reabrió cada aviso, y cuándo.';
create index esperas_cambios_espera on privado.esperas_cambios (espera, id);

alter table privado.esperas_pago enable row level security;
alter table privado.esperas_cambios enable row level security;
revoke all on privado.esperas_pago, privado.esperas_cambios from public, anon, authenticated;

-- Los que ya habían avisado antes de haber lista.
insert into privado.esperas_pago (usuario_id, id, estado, deuda, importe, moneda, dias, empezado_en, avisado_en, desde, antes)
select e.usuario_id, gen_random_uuid(), 'esperando', e.id, e.importe, e.moneda, e.dias, e.avisado_en, e.avisado_en, now(), now() + interval '24 hours'
from public.pagos_esperados e where e.estado = 'abierto' and e.avisado_en is not null;

-- Los únicos pasos que hay. Lo demás es un error de quien lo escribe, no del conductor.
create function privado.vigilar_espera() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.estado <> 'empezado' then
      raise exception 'Un pago empieza en «empezado»' using errcode = 'check_violation';
    end if;
    return new;
  end if;
  if new.estado <> old.estado and new.estado <> all (case old.estado
       when 'empezado' then array['esperando', 'encontrado', 'a_mano', 'confirmado', 'rechazado']
       when 'esperando' then array['encontrado', 'a_mano', 'confirmado', 'rechazado']
       when 'encontrado' then array['esperando', 'a_mano', 'confirmado', 'rechazado']
       when 'a_mano' then array['esperando', 'encontrado', 'confirmado', 'rechazado']
       -- Solo si se deshace el pago.
       when 'confirmado' then array['rechazado']
       else array['esperando', 'encontrado', 'a_mano', 'confirmado'] end) then
    raise exception 'Un pago no pasa de «%» a «%»', old.estado, new.estado using errcode = 'check_violation';
  end if;
  if (new.usuario_id, new.id) is distinct from (old.usuario_id, old.id) then
    raise exception 'Un aviso no cambia de dueño' using errcode = 'check_violation';
  end if;
  new.cambiada_en := greatest(clock_timestamp(), old.cambiada_en + interval '1 microsecond');
  return new;
end;
$$;
create trigger esperas_pago_nueva before insert on privado.esperas_pago for each row execute function privado.vigilar_espera();
create trigger esperas_pago_cambia before update on privado.esperas_pago
for each row when (old.* is distinct from new.*) execute function privado.vigilar_espera();

-- ---------------------------------------------------------------------------------------------
-- Quién sigue trabajando
-- ---------------------------------------------------------------------------------------------

-- Un aviso solo deja trabajar por la deuda de la que habla. Se mira cada vez en los pagos confirmados: si se deshace el que la cerró, el aviso
-- vuelve a contar. Los que quedan de una deuda ya pagada se siguen buscando. Si la deuda ya no está, cuenta lo que se confirmó desde que avisó.
create function privado.deuda_pagada(p_usuario uuid, p_deuda uuid, p_desde timestamptz)
returns boolean
language sql
stable
as $$
  select exists (select 1 from public.pagos g where g.esperado_id = p_deuda and g.estado = 'confirmado')
      or not exists (select 1 from public.pagos_esperados e where e.id = p_deuda)
         and exists (select 1 from public.pagos g where g.usuario_id = p_usuario and g.estado = 'confirmado' and g.resuelto_en >= p_desde);
$$;

-- Llegó dinero suyo y falta decidirlo, o dijo que pagó y nadie lo ha rechazado. Sin «security definer» para que se integre en la consulta.
create or replace function public.pago_en_revision(p_usuario uuid)
returns boolean
language sql
stable
as $$
  select exists (select 1 from public.pagos g
                 where g.usuario_id = p_usuario and g.estado in ('por_confirmar', 'por_revisar') and 'deshecho' <> all (g.razones))
      or exists (select 1 from privado.esperas_pago x
                 where x.usuario_id = p_usuario and x.estado in ('esperando', 'encontrado', 'a_mano')
                   and not privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en));
$$;

create function privado.trabaja_esperando(p_usuario uuid)
returns boolean
language sql
stable
as $$
  select exists (select 1 from public.pagos g
                 where g.usuario_id = p_usuario and g.estado in ('por_confirmar', 'por_revisar') and 'deshecho' <> all (g.razones))
      or exists (select 1 from privado.esperas_pago x
                 where x.usuario_id = p_usuario and x.estado in ('esperando', 'encontrado', 'a_mano') and not x.sin_horas
                   and not privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en));
$$;

select pg_temp.cambiar('public.situacion_licencia(uuid)', $v$when public.pago_en_revision(l.usuario_id) then 'pago_en_revision'$v$,
  $n$when privado.trabaja_esperando(l.usuario_id) then null when public.pago_en_revision(l.usuario_id) then 'pago_en_revision'$n$);
-- El filtro de control sigue enseñando a todos los que tienen un pago por mirar, trabajen o no.
select pg_temp.cambiar('public.control_conductores(jsonb, text, integer)', $v$and (not f ? 'causa' or s.causa = f ->> 'causa')$v$,
  $n$and (not f ? 'causa' or s.causa = f ->> 'causa' or f ->> 'causa' = 'pago_en_revision' and public.pago_en_revision(p.id))$n$);

-- Lo que cabe al abrir la app: en qué está su pago.
create function privado.espera_de_licencia(p_usuario uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select coalesce(
    (select jsonb_strip_nulls(jsonb_build_object('estado', x.estado, 'antes', case when x.estado = 'esperando' then date_trunc('second', x.antes) end))
     from privado.esperas_pago x
     where x.usuario_id = p_usuario and x.estado in ('esperando', 'encontrado', 'a_mano') and not privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en)
     order by x.sin_horas, x.n desc limit 1),
    (select jsonb_build_object('estado', case g.estado when 'por_confirmar' then 'encontrado' else 'a_mano' end)
     from public.pagos g
     where g.usuario_id = p_usuario and g.estado in ('por_confirmar', 'por_revisar') and 'deshecho' <> all (g.razones)
     order by g.recibido_en desc, g.id limit 1),
    -- Se le pregunta una semana desde que lo vio.
    (select '{"estado": "empezado"}'::jsonb from privado.esperas_pago x
     where x.usuario_id = p_usuario and x.estado = 'empezado' and x.visto_en > now() - interval '7 days'));
$$;

-- Lo mismo que antes y «espera».
drop function public.verificar_licencia(text);
create function public.verificar_licencia(p_instalacion_id text)
returns table (
  estado         public.estado_licencia,
  tipo           public.tipo_licencia,
  hasta          timestamptz,
  dias_restantes integer,
  este_telefono  boolean,
  motivo         text,
  causa          text,
  pagar_antes    timestamptz,
  cobro_desde    timestamptz,
  espera         jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    case when s.causa is null then 'activa' when s.causa in ('sin_pagar', 'pago_en_revision') then 'caducada' else 'desactivada' end::public.estado_licencia,
    l.tipo,
    s.vence,
    -- Sin plazo, 30 fijos: la primera versión de la app enseña este número y con 7 o menos avisa.
    case when s.vence is null then 30
         else greatest(0, ceil(extract(epoch from (s.vence - now())) / 86400))::integer end,
    -- Una licencia, un teléfono: solo para conductores.
    p.rol = 'cliente' or coalesce(d.instalacion_id = p_instalacion_id, false),
    case when l.estado = 'desactivada' then l.motivo_desactivacion
         when s.causa = 'numero_repetido' then 'Tu número o tu teléfono ya se usó con otra cuenta y lo estamos revisando'
         when s.causa = 'numero_sin_comprobar' then 'Falta comprobar que tu número es tuyo: manda el SMS con tu código o escríbenos'
         when s.causa = 'version' then 'Hay una versión nueva obligatoria: actualiza la aplicación' end,
    s.causa,
    -- Antes de empezar el cobro, a todos los que ya estaban; después, en los últimos días y en el margen, a quien le toque pagar.
    case
      when s.causa is not null then null
      when a.cobro_desde > now() then s.vence
      -- La app sin red pone en pausa sola al pasar esta fecha, con lo que supo hasta 72 h antes: quien espera no la tiene.
      when s.vence <= now() and s.pausa < now() + interval '72 hours' and privado.trabaja_esperando(l.usuario_id) then null
      when public.le_toca_pagar(l.usuario_id)
        then case when s.vence > now() then s.vence else s.pausa end
    end,
    case when s.causa is null and s.vence is not null and a.cobro_desde > now() then a.cobro_desde end,
    case when p.rol = 'conductor' then privado.espera_de_licencia(l.usuario_id) end
  from public.licencias l
  join public.perfiles p on p.id = l.usuario_id
  cross join public.ajustes a
  cross join lateral public.situacion_licencia(l.usuario_id) s
  left join public.dispositivos d on d.id = l.dispositivo_id
  where l.usuario_id = (select auth.uid());
$$;
comment on function public.verificar_licencia is
  'Estado efectivo de la licencia propia. causa: por qué está en pausa. pagar_antes y cobro_desde, solo si hay que avisar. espera: su pago sin cerrar.';
revoke execute on function public.verificar_licencia from public, anon;
grant execute on function public.verificar_licencia to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Unir cada aviso con el dinero que llegó
-- ---------------------------------------------------------------------------------------------

-- Lo que le pasa a un pago se ve en el aviso de su dueño. No confirma nada: solo lo cuenta.
create function privado.casar_espera(g public.pagos)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  x privado.esperas_pago;
  deshecho boolean := 'deshecho' = any (g.razones) and g.estado in ('por_confirmar', 'por_revisar');
begin
  -- Otros que dicen ese número: llegó, y una persona dirá de quién es.
  update privado.esperas_pago y set estado = 'a_mano'
  where y.numero = g.numero and y.usuario_id is distinct from g.usuario_id and y.estado = 'esperando';
  if g.usuario_id is null then
    return;
  end if;
  select * into x from privado.esperas_pago y
  where y.usuario_id = g.usuario_id
    and (y.pago_id = g.id or y.pago_id is null and y.numero = g.numero
      or not deshecho and y.numero is null and y.pago_id is null and y.estado in ('empezado', 'esperando', 'a_mano')
         -- El dinero de antes no es de este pago.
         and g.fecha >= (least(y.empezado_en, y.pagado_en) at time zone 'America/Havana')::date - case when y.avisado_en is null then 1 else 10 end)
  order by coalesce(y.pago_id = g.id, false) desc, coalesce(y.numero = g.numero, false) desc, coalesce(y.deuda = g.esperado_id, false) desc,
    privado.deuda_pagada(y.usuario_id, y.deuda, y.avisado_en), y.avisado_en nulls last, y.n limit 1;
  if not found then
    return;
  end if;
  if deshecho then
    -- Se le quitó: deja de esperar por él. Si es otro aviso con ese número, lo mira una persona.
    update privado.esperas_pago y
       set estado = case when x.pago_id = g.id then 'rechazado' when x.estado = 'rechazado' then 'rechazado' else 'a_mano' end
     where y.n = x.n;
    return;
  end if;
  update privado.esperas_pago y
     set pago_id = g.id, motivo = case when g.estado = 'rechazado' then g.motivo end,
         estado = case g.estado when 'por_confirmar' then 'encontrado' when 'por_revisar' then 'a_mano' else g.estado end
   where y.n = x.n;
end;
$$;

create function privado.seguir_pago() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' or tg_op = 'UPDATE' and old.usuario_id is distinct from new.usuario_id then
    -- Ya no es suyo, o se juntó con otro. Lo confirmado se queda como estaba.
    delete from privado.esperas_pago y where y.pago_id = old.id and y.usuario_id = old.usuario_id and y.avisado_en is null and y.estado <> 'confirmado';
    update privado.esperas_pago y
       set pago_id = null, motivo = null,
           estado = case when y.vencida_en is not null or tg_op = 'UPDATE' and y.numero = new.numero then 'a_mano' else 'esperando' end
     where y.pago_id = old.id and y.usuario_id = old.usuario_id
       and (y.estado in ('encontrado', 'a_mano') or tg_op = 'DELETE' and y.estado = 'rechazado');
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  perform privado.casar_espera(new);
  return null;
end;
$$;
create trigger pagos_seguir_nuevo after insert on public.pagos for each row execute function privado.seguir_pago();
create trigger pagos_seguir after update on public.pagos
for each row when ((old.usuario_id, old.estado, old.numero, old.razones) is distinct from (new.usuario_id, new.estado, new.numero, new.razones))
execute function privado.seguir_pago();
create trigger pagos_seguir_borrado before delete on public.pagos for each row execute function privado.seguir_pago();

-- Pagó lo que se le enseñó, aunque la tarifa cambiara después: los días de entonces. Vacío si nunca vio ese importe.
create function privado.dias_vistos(p_usuario uuid, p_importe numeric, p_moneda text, p_fecha date)
returns integer
language sql
stable
set search_path = ''
as $$
  select x.dias from privado.esperas_pago x
  where x.usuario_id = p_usuario and x.importe = p_importe and x.moneda = p_moneda
    and p_fecha between (x.empezado_en at time zone 'America/Havana')::date - 1 and (x.empezado_en at time zone 'America/Havana')::date + 30
  order by x.n desc limit 1;
$$;
select pg_temp.cambiar('public.contrastar_pago(uuid)', 'elsif g.importe <> e.importe or g.moneda <> e.moneda then',
  'elsif (g.importe <> e.importe or g.moneda <> e.moneda) and privado.dias_vistos(quien, g.importe, g.moneda, g.fecha) is null then');
select pg_temp.cambiar('public.confirmar_pago(uuid, integer, boolean)',
  'if p_dias is null and visto.id is not null and (g.importe, g.moneda) is distinct from (visto.importe, visto.moneda) then',
  $n$if p_dias is null and visto.id is not null and (g.importe, g.moneda) is distinct from (visto.importe, visto.moneda) then
    p_dias := privado.dias_vistos(g.usuario_id, g.importe, g.moneda, g.fecha);
  end if;
  if p_dias is null and visto.id is not null and (g.importe, g.moneda) is distinct from (visto.importe, visto.moneda) then$n$);

-- ---------------------------------------------------------------------------------------------
-- Lo que se contesta al conductor
-- ---------------------------------------------------------------------------------------------

create function privado.espera_por_id(p_usuario uuid, p_id uuid)
returns privado.esperas_pago
language sql
stable
set search_path = ''
as $$
  select x.* from privado.esperas_pago x
  where x.usuario_id = p_usuario and (x.id = p_id or p_id = any (x.otros_ids)) order by x.id = p_id desc limit 1;
$$;

-- Los 10 últimos.
create function privado.juntar_ids(p_ids uuid[], p_mas uuid[])
returns uuid[]
language sql
immutable
set search_path = ''
as $$
  select coalesce(array_agg(z.id order by z.orden), '{}')
  from (select y.id, y.orden, row_number() over (order by y.orden desc) as fila
        from (select u.id, min(u.orden) as orden from unnest(p_ids || p_mas) with ordinality u(id, orden) where u.id is not null group by u.id) y) z
  where z.fila <= 10;
$$;

-- Se busca, pero su deuda ya está pagada. Vacío si no.
create function privado.aviso_de_mas(x privado.esperas_pago)
returns boolean
language sql
stable
set search_path = ''
as $$
  select case when x.pago_id is null and x.estado in ('esperando', 'a_mano') and privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en) then true end;
$$;

-- «estado», «hasta» y «motivo», como siempre. Lo demás, solo a quien manda un id: «espera» dice en qué paso está de verdad.
create function privado.respuesta_aviso(x privado.esperas_pago, p_id uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
      'estado', case when x.estado in ('confirmado', 'rechazado') then x.estado else 'en_revision' end,
      'hasta', case when x.estado = 'confirmado' then (select date_trunc('second', g.hasta_despues) from public.pagos g where g.id = x.pago_id) end,
      'motivo', case when x.estado = 'rechazado' then coalesce(x.motivo, 'No encontramos ese pago. Escríbenos.') end)
    || case when p_id is null then '{}' else jsonb_build_object(
      'espera', case when x.estado not in ('confirmado', 'rechazado') then x.estado end,
      'antes', case when x.estado = 'esperando' then date_trunc('second', x.antes) end,
      'de_mas', privado.aviso_de_mas(x),
      'aviso', x.n,
      'id', nullif(x.id, p_id)) end);
$$;

create function privado.aviso_para_conductor(x privado.esperas_pago)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', x.id, 'aviso', x.n, 'estado', x.estado, 'numero', x.numero, 'importe', trim_scale(x.importe), 'moneda', x.moneda,
    'tarjeta', (select t.cifras from privado.tarjetas_cobro t where t.id = x.tarjeta_id),
    'en', date_trunc('second', coalesce(x.avisado_en, x.empezado_en)),
    'de_mas', privado.aviso_de_mas(x),
    'antes', case when x.estado = 'esperando' then date_trunc('second', x.antes) end,
    'hasta', case when x.estado = 'confirmado' then (select date_trunc('second', g.hasta_despues) from public.pagos g where g.id = x.pago_id) end,
    'motivo', case when x.estado = 'rechazado' then x.motivo end));
$$;

-- p_pagar: tocó «Pagar» sin que le toque, o con otro pago en revisión. Si no, los datos para pagar solo van a quien le toca.
-- p_id: el de este pago, creado por el teléfono. Con él se apunta como empezado si se le enseña a dónde pagar, y vuelve lo nuevo.
drop function public.mi_pago(boolean);
create function public.mi_pago(p_pagar boolean default false, p_id uuid default null)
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
  la_tarjeta privado.tarjetas_cobro;
  este privado.esperas_pago;
  no_vale privado.esperas_pago;
  v jsonb;
  le_toca boolean;
  revisando boolean;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from public.perfiles p where p.id = yo and p.rol = 'conductor') then
    raise exception 'Los pagos son para conductores' using errcode = 'check_violation';
  end if;
  if p_id is not null then
    perform public.turno_de_cobro();
  end if;
  revisando := public.pago_en_revision(yo);
  select * into l from public.licencias x where x.usuario_id = yo;
  select * into s from public.situacion_licencia(yo);
  select * into t from public.tarifa_de(yo);
  le_toca := public.le_toca_pagar(yo);
  if le_toca or exists (select 1 from public.pagos_esperados x where x.usuario_id = yo and x.estado = 'abierto') then
    e := public.esperar_pago(yo);
  end if;
  select * into ultimo from public.pagos g
  where g.usuario_id = yo and g.resuelto_en > now() - interval '30 days' order by g.resuelto_en desc, g.id limit 1;
  -- Si le quedan días de un pago confirmado, un rechazo no le dice nada. Cuando le vuelva a tocar, solo los de entonces.
  if ultimo.estado = 'rechazado'
     and (not le_toca or ultimo.resuelto_en < s.vence - make_interval(days => (select max(x) from public.ajustes a, unnest(a.dias_aviso) x)))
     and exists (select 1 from public.pagos g where g.usuario_id = yo and g.estado = 'confirmado' and (g.hasta_despues > now()
       -- Lo que se le guardó al aplazar el cobro, si aún es lo que cuenta.
       or l.guardado > '0' and (s.vence is null or s.vence > now() and s.vence > l.hasta))) then
    ultimo := null;
  end if;
  -- Un administrador rechazó su aviso de lo que aún debe.
  select * into no_vale from privado.esperas_pago x
  where x.usuario_id = yo and x.estado = 'rechazado' and x.deuda = e.id and e.estado = 'abierto' and x.motivo is not null order by x.n desc limit 1;

  if (le_toca and not revisando or p_pagar) and s.vence is not null
     and l.causa is distinct from 'bloqueado' and public.falta_dato_cobro() is null then
    select * into la_tarjeta from privado.tarjeta_en_uso();
    -- Con id se enseñan todas: a todas puede pagar.
    insert into privado.tarjetas_vistas (usuario_id, tarjeta_id)
    select yo, c.id from privado.tarjetas_cobro c
    where c.id = la_tarjeta.id or p_id is not null and c.retirada_en is null and num_nulls(c.numero, c.telefono) = 0 order by c.id
    on conflict (usuario_id, tarjeta_id) do update set vista_en = now();
  end if;

  if p_id is not null then
    v := privado.valores_funcion('pago');
    if la_tarjeta.id is not null then
      if e.id is null then
        e := public.esperar_pago(yo);
      end if;
      este := privado.espera_por_id(yo, p_id);
      if este.n is null then
        -- El que empezó y no contestó es este mismo, abierto otra vez. Si era de otra deuda, ya no dice nada.
        update privado.esperas_pago y set visto_en = now(), otros_ids = privado.juntar_ids(y.otros_ids, array[p_id])
        where y.usuario_id = yo and y.estado = 'empezado' and y.deuda is not distinct from e.id;
        if not found then
          delete from privado.esperas_pago y where y.usuario_id = yo and y.estado = 'empezado';
          insert into privado.esperas_pago (usuario_id, id, deuda, importe, moneda, dias, tarjeta_id)
          values (yo, p_id, e.id, e.importe, e.moneda, e.dias, la_tarjeta.id) on conflict do nothing;
        end if;
      else
        update privado.esperas_pago y set visto_en = now() where y.n = este.n and y.estado = 'empezado';
        -- Abierto otra vez cuando ya debe lo siguiente: ahora habla de esto.
        update privado.esperas_pago y set empezado_en = now(), deuda = e.id, importe = e.importe, moneda = e.moneda, dias = e.dias
        where y.n = este.n and y.estado = 'empezado' and y.deuda is distinct from e.id;
      end if;
    end if;
  end if;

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
    'estado', case when revisando then 'en_revision' when ultimo.estado = 'rechazado' or no_vale.n is not null then 'rechazado' end,
    'motivo', case when revisando then null when no_vale.n is not null then no_vale.motivo when ultimo.estado = 'rechazado' then ultimo.motivo end,
    'cobro', case when la_tarjeta.id is not null
      then jsonb_build_object('tarjeta', la_tarjeta.numero, 'titular', la_tarjeta.titular, 'telefono', la_tarjeta.telefono,
             'id', case when p_id is not null then la_tarjeta.id end, 'banco', case when p_id is not null then la_tarjeta.banco end) end,
    'whatsapp', (select d.whatsapp from privado.datos_cobro d),
    'historial', (
      select jsonb_agg(jsonb_build_object('en', date_trunc('second', g.resuelto_en), 'importe', trim_scale(g.importe), 'moneda', g.moneda,
               'medio', g.medio, 'hasta', date_trunc('second', g.hasta_despues)) order by g.resuelto_en desc, g.id)
      from (select * from public.pagos x where x.usuario_id = yo and x.estado = 'confirmado'
            order by x.resuelto_en desc, x.id limit 6) g))
    || case when p_id is null then '{}' else jsonb_build_object(
      'deuda', e.id,
      'confirmacion', v -> 'confirmacion_sms',
      'buscar_h', v -> 'buscar_numero_h',
      -- Las demás: «Pagar a otro banco».
      'tarjetas', (
        select jsonb_agg(jsonb_build_object('id', c.id, 'nombre', c.nombre, 'banco', c.banco, 'tarjeta', c.numero, 'titular', c.titular,
                 'telefono', c.telefono) order by c.orden, c.creada_en, c.id)
        from privado.tarjetas_cobro c
        where la_tarjeta.id is not null and c.id <> la_tarjeta.id and c.retirada_en is null and num_nulls(c.numero, c.telefono) = 0),
      'codigos', case when la_tarjeta.id is not null then jsonb_build_object('entrar', v -> 'codigo_entrar', 'transferir', v -> 'codigo_transferir',
        'salir', v -> 'codigo_salir', 'operaciones', v -> 'codigo_operaciones') end,
      'bancos', case when la_tarjeta.id is not null then (
        select jsonb_agg(jsonb_build_object('nombre', b -> 'nombre', 'codigo', b -> 'dato') order by (b ->> 'orden')::integer, b ->> 'nombre')
        from jsonb_array_elements(v -> 'pago_bancos') b where (b ->> 'activa')::boolean) end,
      -- Los que siguen abiertos, y el rechazado de lo que aún debe.
      'avisos', (
        select jsonb_agg(privado.aviso_para_conductor(y) order by y.n desc)
        from (select * from privado.esperas_pago z
              where z.usuario_id = yo and (z.estado in ('esperando', 'encontrado', 'a_mano') or z.n = no_vale.n
                or z.estado = 'empezado' and z.visto_en > now() - interval '7 days')
              order by z.n desc limit 10) y)) end);
end;
$$;
comment on function public.mi_pago is
  'El conductor, al abrir su pantalla de pago: qué debe, cómo pagarlo, cómo va lo que pagó y sus 6 últimos pagos. Con p_id, apunta que empezó a pagar.';

-- Sus avisos, el último primero y de 20 en 20. p_desde: el «aviso» de la última fila que tiene.
create function public.mis_avisos_pago(p_desde bigint default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from public.perfiles p where p.id = yo and p.rol = 'conductor') then
    raise exception 'Los pagos son para conductores' using errcode = 'check_violation';
  end if;
  return (
    select jsonb_strip_nulls(jsonb_build_object('mas', nullif(count(*) > 20, false),
             'filas', coalesce(jsonb_agg(privado.aviso_para_conductor(z.x) order by z.fila) filter (where z.fila <= 20), '[]')))
    from (select x, row_number() over (order by x.n desc) as fila from privado.esperas_pago x
          where x.usuario_id = yo and (p_desde is null or x.n < p_desde) order by x.n desc limit 21) z);
end;
$$;
comment on function public.mis_avisos_pago is 'El conductor: los pagos que empezó o avisó, en qué está cada uno y por qué se rechazó.';

-- ---------------------------------------------------------------------------------------------
-- «Ya pagué»
-- ---------------------------------------------------------------------------------------------

-- p_id: el mismo es siempre el mismo pago; repetirlo contesta cómo está ahora. p_respuesta: «si», «no_se» o «no». Un número distinto con el
-- mismo id lo corrige; mandarlo sin número no borra el que hubiera. Lo que dice el teléfono no confirma nada.
drop function public.avisar_pago(text);
create function public.avisar_pago(
  p_numero    text default null,
  p_id        uuid default null,
  p_respuesta text default null,
  p_origen    text default null,
  p_deuda     uuid default null,
  p_importe   numeric default null,
  p_tarjeta   uuid default null,
  p_hace_s    integer default null
)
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
  -- Lo que debía al empezar.
  d public.pagos_esperados;
  x privado.esperas_pago;
  otra privado.esperas_pago;
  vio timestamptz;
  empezo boolean;
  corrige boolean;
  -- Habla de una deuda que ya se pagó.
  pagada boolean;
  castigo boolean;
  mas_horas integer := 0;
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
  if p_respuesta not in ('si', 'no', 'no_se') or p_origen not in ('sms', 'lista', 'escrito') or p_respuesta = 'no' and p_id is null then
    raise exception 'Ese aviso no se entiende' using errcode = 'invalid_parameter_value';
  end if;

  -- Su mensaje puede llegar en este mismo instante: uno espera al otro y el segundo ve lo que dejó el primero.
  perform public.turno_de_cobro();
  x := privado.espera_por_id(yo, p_id);

  -- No llegó a pagar: no queda nada. Si ya había dicho que sí, llega tarde y no cambia nada.
  if p_respuesta = 'no' then
    delete from privado.esperas_pago y where y.n = x.n and y.estado = 'empezado';
    return case when x.n is null or x.estado = 'empezado' then '{"estado": "cerrado"}' else privado.respuesta_aviso(x, p_id) end;
  end if;

  select * into d from public.pagos_esperados y where y.id = coalesce(x.deuda, p_deuda) and y.usuario_id = yo;
  pagada := d.id is not null and privado.deuda_pagada(yo, d.id, null);
  select max(y.vista_en) into vio from privado.tarjetas_vistas y where y.usuario_id = yo;
  -- Lo que empezó a pagar se apunta siempre, aunque mientras tanto se haya puesto gratis.
  empezo := x.n is not null or d.id is not null or num is not null and vio is not null;
  if not empezo and not exists (select 1 from public.situacion_licencia(yo) s where s.vence is not null) then
    raise exception 'Ahora es gratis: no tienes que pagar nada' using errcode = 'PT412';
  end if;
  if x.estado = 'confirmado' then
    return privado.respuesta_aviso(x, p_id);
  end if;

  if num is not null then
    if not exists (select 1 from public.avisos_pago v where v.usuario_id = yo and v.numero = num) then
      if (select count(*) from public.avisos_pago v where v.usuario_id = yo and v.en > now() - interval '1 day') >= 5 then
        raise exception 'Has probado muchos números: espera a mañana o escríbenos' using errcode = 'PT409', detail = 'muchos_numeros';
      end if;
      insert into public.avisos_pago (usuario_id, numero) values (yo, num);
    end if;
    select * into g from public.pagos y where y.numero = num for update;
    if g.estado in ('confirmado', 'rechazado') and g.usuario_id is distinct from yo then
      return '{"estado": "rechazado", "motivo": "Ese número de transacción ya se usó. Si es tuyo, escríbenos."}';
    end if;
    -- El mismo número es el mismo pago, venga con el id que venga.
    select * into otra from privado.esperas_pago y
    where y.usuario_id = yo and (y.numero = num or y.pago_id = g.id) order by coalesce(y.numero = num, false) desc, y.n limit 1;
    if otra.n is not null and otra.n is distinct from x.n then
      if x.pago_id is null and x.estado in ('empezado', 'esperando', 'a_mano') and not x.sin_horas then
        delete from privado.esperas_pago y where y.n = x.n;
        update privado.esperas_pago y set otros_ids = privado.juntar_ids(y.otros_ids, x.otros_ids || x.id) where y.n = otra.n;
      elsif x.n is null and p_id is not null then
        update privado.esperas_pago y set otros_ids = privado.juntar_ids(y.otros_ids, array[p_id]) where y.n = otra.n;
      end if;
      select * into x from privado.esperas_pago y where y.n = otra.n;
    end if;
    if g.estado in ('confirmado', 'rechazado') then
      if x.n is not null and x.pago_id is null and x.estado <> 'rechazado' then
        update privado.esperas_pago y set numero = num, origen = coalesce(p_origen, 'escrito') where y.n = x.n;
        perform privado.casar_espera(g);
        select * into x from privado.esperas_pago y where y.n = x.n;
      end if;
      if p_id is not null and x.pago_id = g.id then
        return privado.respuesta_aviso(x, p_id);
      end if;
      return jsonb_strip_nulls(jsonb_build_object('estado', g.estado,
        'hasta', case when g.estado = 'confirmado' then date_trunc('second', g.hasta_despues) end,
        'motivo', case when g.estado = 'rechazado' then coalesce(g.motivo, 'Ese número de transacción ya se usó. Si es tuyo, escríbenos.') end));
    end if;
  elsif (x.n is null or x.estado = 'empezado') and (pagada
    -- Sin decir de qué deuda: ya se le confirmó, no debe nada y no ha vuelto a mirar a dónde pagar.
    or d.id is null and not public.le_toca_pagar(yo)
       and not exists (select 1 from public.pagos_esperados y where y.usuario_id = yo and y.estado = 'abierto')
       and exists (select 1 from public.pagos y where y.usuario_id = yo and y.estado = 'confirmado' and y.resuelto_en >= coalesce(vio, '-infinity'))) then
    -- Llega tarde: es lo que ya se le confirmó, no la deuda siguiente.
    select * into g from public.pagos y
    where y.usuario_id = yo and y.estado = 'confirmado' and (d.id is null or y.esperado_id = d.id) order by y.resuelto_en desc, y.id limit 1;
    if x.n is not null and g.id is not null then
      update privado.esperas_pago y set estado = 'confirmado', pago_id = g.id where y.n = x.n returning * into x;
      return privado.respuesta_aviso(x, p_id);
    end if;
    return jsonb_strip_nulls(jsonb_build_object('estado', 'confirmado', 'hasta', date_trunc('second', g.hasta_despues)));
  end if;

  -- Rechazado sigue rechazado, salvo que traiga otro número.
  if x.estado = 'rechazado' and (num is null or num is not distinct from x.numero) then
    return privado.respuesta_aviso(x, p_id);
  end if;

  perform 1 from public.licencias l where l.usuario_id = yo for update;
  if x.n is null or x.estado in ('empezado', 'rechazado') then
    -- Otro pago de lo que ya está pagado: se busca, pero no es de la deuda siguiente.
    if pagada then
      e := d;
    else
      e := public.esperar_pago(yo);
    end if;
    if e.id is null and not empezo then
      raise exception 'Todavía no hay una tarifa puesta: escríbenos' using errcode = 'PT409';
    end if;
    if e.id is null then
      e := d;
    end if;
  end if;
  if x.n is null and pagada then
    -- Lo que tenga abierto sin contestar es de la siguiente: al contestarlo se apunta otra vez.
    delete from privado.esperas_pago y where y.usuario_id = yo and y.estado = 'empezado';
  elsif x.n is null then
    select * into x from privado.esperas_pago y
    where y.usuario_id = yo and (
      y.estado = 'empezado'
      -- Sin número, es el que ya se está buscando para esa deuda.
      or num is null and y.estado in ('esperando', 'encontrado', 'a_mano') and y.deuda is not distinct from e.id
      -- La app de antes no dice cuál: es el que aún no ha aparecido, y este número lo completa o lo corrige.
      or num is not null and p_id is null and y.estado in ('esperando', 'a_mano') and y.pago_id is null
         and not exists (select 1 from public.pagos z where z.numero = y.numero)
         and not privado.deuda_pagada(y.usuario_id, y.deuda, y.avisado_en))
    order by y.estado = 'empezado', y.numero is not null, y.n desc limit 1;
    if x.n is not null and p_id is not null then
      update privado.esperas_pago y set otros_ids = privado.juntar_ids(y.otros_ids, array[p_id]) where y.n = x.n returning * into x;
    end if;
  end if;
  if (x.n is null or x.estado = 'empezado') and p_id is not null and g.id is null and not pagada and (
    select count(*) from privado.esperas_pago y where y.usuario_id = yo and y.estado in ('esperando', 'a_mano') and y.pago_id is null
      and not privado.deuda_pagada(y.usuario_id, y.deuda, y.avisado_en)
  ) >= privado.ajuste_pago('avisos_abiertos') then
    raise exception 'Ya estamos buscando varios pagos tuyos: espera a que se aclaren o escríbenos' using errcode = 'PT409', detail = 'avisos_abiertos';
  end if;
  if x.n is null then
    insert into privado.esperas_pago (usuario_id, id, deuda, importe, moneda, dias)
    values (yo, coalesce(p_id, gen_random_uuid()), e.id, e.importe, e.moneda, e.dias) on conflict do nothing returning * into x;
    if x.n is null then
      -- Se abrió la pantalla de pago en este mismo instante.
      select * into x from privado.esperas_pago y where y.usuario_id = yo and y.estado = 'empezado';
    end if;
  end if;

  if x.estado in ('empezado', 'rechazado') and e.id is not null then
    -- Si lo que empezó ya no está, es de lo que debe ahora. El importe que vio sigue valiendo.
    update privado.esperas_pago y
       set deuda = e.id, importe = coalesce(y.importe, e.importe), moneda = coalesce(y.moneda, e.moneda), dias = coalesce(y.dias, e.dias)
     where y.n = x.n returning * into x;
  end if;
  update public.pagos_esperados y set avisado_en = now() where y.id = x.deuda and y.estado = 'abierto' and y.avisado_en is null;

  -- Las horas son de la deuda: otro aviso, otro id u otro teléfono no las renuevan.
  select * into otra from privado.esperas_pago y
  where y.usuario_id = yo and y.deuda = x.deuda and y.n <> x.n and y.antes is not null order by y.antes desc limit 1;
  castigo := exists (select 1 from privado.esperas_pago y
                     where y.usuario_id = yo and y.deuda = x.deuda and y.n <> x.n and (y.estado = 'rechazado' or y.sin_horas));
  if p_respuesta = 'no_se' and num is null and x.vencida_en is null and x.extra_h = 0 and not exists (
    select 1 from privado.esperas_pago y where y.usuario_id = yo and y.deuda = x.deuda and y.extra_h > 0) then
    mas_horas := privado.ajuste_pago('horas_consulta');
  end if;
  corrige := num is not null and num is distinct from x.numero and (x.estado = 'rechazado' or x.pago_id is null or x.pago_id = g.id);

  update privado.esperas_pago y
     set numero = case when corrige then num else y.numero end,
         origen = case when corrige then coalesce(p_origen, 'escrito') else y.origen end,
         no_sabe = case when x.avisado_en is null then p_respuesta is not distinct from 'no_se' and num is null
                        else y.no_sabe and num is null and p_respuesta is distinct from 'si' end,
         importe_dicho = coalesce(y.importe_dicho, case when p_importe between 0.01 and 999999999 then nullif(round(p_importe, 2), y.importe) end),
         -- Solo una que se le haya enseñado.
         tarjeta_id = case when x.avisado_en is null then coalesce((select t.tarjeta_id from privado.tarjetas_vistas t
                        where t.usuario_id = yo and t.tarjeta_id = p_tarjeta), y.tarjeta_id) else y.tarjeta_id end,
         avisado_en = coalesce(y.avisado_en, now()),
         pagado_en = coalesce(y.pagado_en, case when p_hace_s is not null then now() - make_interval(secs => least(greatest(p_hace_s, 0), 2592000)) end),
         desde = coalesce(y.desde, otra.desde, now()),
         antes = coalesce(y.antes, otra.antes, now() + make_interval(hours => privado.ajuste_pago('horas_verificacion'))) + make_interval(hours => mas_horas),
         extra_h = case when y.antes is null then coalesce(otra.extra_h, 0) else y.extra_h end + mas_horas,
         sin_horas = y.sin_horas or castigo or x.estado = 'rechazado',
         vencida_en = case when x.estado <> 'rechazado' then y.vencida_en end,
         pago_id = case when x.estado <> 'rechazado' then y.pago_id end,
         motivo = null,
         estado = case when x.estado in ('empezado', 'rechazado') or corrige and x.estado = 'a_mano' and x.pago_id is null and x.vencida_en is null
                       then 'esperando' else y.estado end
   where y.n = x.n;

  if g.id is not null then
    perform public.contrastar_sin_parar(g.id);
    select * into g from public.pagos y where y.id = g.id;
  elsif x.numero is null then
    -- Puede que su dinero ya esté, y solo falte saber que es este.
    select * into g from public.pagos y
    where y.usuario_id = yo and y.estado in ('por_confirmar', 'por_revisar') and 'deshecho' <> all (y.razones)
      and not exists (select 1 from privado.esperas_pago z where z.pago_id = y.id) and num is null
    order by y.recibido_en, y.id limit 1;
  end if;
  if g.id is not null then
    perform privado.casar_espera(g);
  end if;
  select * into x from privado.esperas_pago y where y.n = x.n;
  return privado.respuesta_aviso(x, p_id);
end;
$$;
comment on function public.avisar_pago is
  'El conductor dice que pagó, que no sabe o que no. Por sí solo no confirma nada. Repetirlo con el mismo id no duplica. 5 números al día.';

-- ---------------------------------------------------------------------------------------------
-- Control
-- ---------------------------------------------------------------------------------------------

create function privado.espera_para_control(x privado.esperas_pago)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', x.n, 'estado', x.estado, 'cambiada_en', x.cambiada_en,
    'conductor', (select jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono) from public.perfiles p where p.id = x.usuario_id),
    'importe', trim_scale(x.importe), 'moneda', x.moneda, 'dias', x.dias, 'dice_importe', trim_scale(x.importe_dicho),
    'numero', x.numero, 'origen', x.origen, 'no_sabe', nullif(x.no_sabe, false),
    'tarjeta', (select t.cifras from privado.tarjetas_cobro t where t.id = x.tarjeta_id),
    'avisado_en', date_trunc('second', x.avisado_en), 'pagado_en', date_trunc('second', x.pagado_en),
    'antes', date_trunc('second', x.antes),
    -- Su deuda ya se pagó con otro: se busca por si es dinero de más, sin prisa y sin que le deje trabajar.
    'de_mas', privado.aviso_de_mas(x),
    'vencida', case when x.vencida_en is not null and x.pago_id is null and x.estado = 'a_mano' and privado.aviso_de_mas(x) is null then true end,
    'urgente', case when x.vencida_en is null and x.pago_id is null and x.estado in ('esperando', 'a_mano') and privado.aviso_de_mas(x) is null
                      and x.antes <= now() + make_interval(hours => privado.ajuste_pago('aviso_verificacion_h')) then true end,
    -- Se busca, pero no le deja trabajar: se rechazó otro aviso de la misma deuda.
    'sin_horas', case when x.sin_horas and x.estado in ('esperando', 'encontrado', 'a_mano') then true end,
    'pago', x.pago_id, 'motivo', x.motivo,
    'cambios', (select jsonb_agg(jsonb_build_object('en', date_trunc('second', c.en), 'por', coalesce(c.correo, 'servidor'), 'hecho', c.hecho,
                  'motivo', c.motivo) order by c.id) from privado.esperas_cambios c where c.espera = x.n)));
$$;

-- p_estado: vacío son los que esperan, primero lo que hay que decidir antes; o «rechazado» y «confirmado», lo último primero. De 20 en 20.
create function public.control_lista_espera(p_pagina integer default 0, p_estado text default null, p_usuario uuid default null)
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
  if p_estado not in ('rechazado', 'confirmado') then
    raise exception 'Ese estado no existe' using errcode = 'invalid_parameter_value';
  end if;
  return (
    select jsonb_build_object('mas', count(*) > 20,
             'filas', coalesce(jsonb_agg(privado.espera_para_control(z.x) order by z.fila) filter (where z.fila <= salto + 20), '[]'))
    from (select x, row_number() over (order by case when p_estado is null then privado.aviso_de_mas(x) end nulls first,
                   case when p_estado is null then x.vencida_en is null end,
                   case when p_estado is null then x.antes end nulls last, x.cambiada_en desc, x.n) as fila
          from privado.esperas_pago x
          where (p_estado is null and x.estado in ('esperando', 'encontrado', 'a_mano') or x.estado = p_estado)
            and (p_usuario is null or x.usuario_id = p_usuario)
          order by fila offset salto limit 21) z);
end;
$$;
comment on function public.control_lista_espera is 'Solo admin: quién dice que pagó y falta aclararlo, de 20 en 20. Los que solo empezaron no salen.';

-- «rechazar», con el motivo que verá el conductor: deja de trabajar por este aviso. «reabrir» lo deshace, con las horas desde cero. Lo que ya
-- tiene un pago se decide en el pago. Para darlo por bueno sin su SMS: control_registrar_pago().
create function public.control_decidir_aviso(p_id bigint, p_cambiada_en timestamptz, p_decision text, p_motivo text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  x privado.esperas_pago;
  el_motivo text := nullif(btrim(p_motivo), '');
begin
  perform public.solo_admin();
  if p_decision is null or p_decision not in ('rechazar', 'reabrir') then
    raise exception 'Esa decisión no existe' using errcode = 'invalid_parameter_value';
  end if;
  if p_decision = 'rechazar' and coalesce(char_length(el_motivo), 0) not between 3 and 200 or char_length(el_motivo) > 200 then
    raise exception 'El motivo debe tener entre 3 y 200 letras' using errcode = 'invalid_parameter_value', detail = 'motivo';
  end if;
  perform public.turno_de_cobro();
  select * into x from privado.esperas_pago y where y.n = p_id and y.estado <> 'empezado' for update;
  if not found then
    raise exception 'Ese aviso no existe' using errcode = 'PT404';
  end if;
  -- Ya está como se pide: se cortó la respuesta y se repite.
  if x.pago_id is null and (p_decision = 'rechazar' and x.estado = 'rechazado' and x.motivo = el_motivo
     or p_decision = 'reabrir' and x.estado = 'esperando'
        and (select c.hecho from privado.esperas_cambios c where c.espera = x.n order by c.id desc limit 1) = 'reabierto') then
    return privado.espera_para_control(x);
  end if;
  if x.cambiada_en is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;
  if x.pago_id is not null then
    raise exception 'Su dinero ya está en la lista de pagos: decídelo allí' using errcode = 'PT409', detail = 'tiene_pago';
  end if;
  if (p_decision = 'reabrir') <> (x.estado = 'rechazado') then
    raise exception 'Ese aviso ya no está así: actualiza la lista' using errcode = 'PT409', detail = 'estado';
  end if;

  if p_decision = 'rechazar' then
    update privado.esperas_pago y set estado = 'rechazado', motivo = el_motivo where y.n = x.n returning * into x;
    -- Deja de salir en «dicen que pagaron», salvo que tenga otro.
    update public.pagos_esperados e set avisado_en = null
    where e.id = x.deuda and e.estado = 'abierto' and not exists (
      select 1 from privado.esperas_pago y where y.usuario_id = x.usuario_id and y.deuda = x.deuda and y.estado in ('esperando', 'encontrado', 'a_mano'));
  else
    update privado.esperas_pago y set sin_horas = false where y.usuario_id = x.usuario_id and y.deuda = x.deuda and y.sin_horas;
    update privado.esperas_pago y
       set estado = 'esperando', motivo = null, vencida_en = null, sin_horas = false, desde = now(), extra_h = 0,
           antes = now() + make_interval(hours => privado.ajuste_pago('horas_verificacion'))
     where y.n = x.n returning * into x;
    update public.pagos_esperados e set avisado_en = now() where e.id = x.deuda and e.estado = 'abierto' and e.avisado_en is null;
  end if;
  insert into privado.esperas_cambios (espera, quien, correo, hecho, motivo)
  values (x.n, auth.uid(), auth.jwt() ->> 'email', case p_decision when 'rechazar' then 'rechazado' else 'reabierto' end, el_motivo);
  return privado.espera_para_control(x);
end;
$$;
comment on function public.control_decidir_aviso is
  'Solo admin: rechaza un aviso de pago con un motivo, y con eso deja de trabajar quien no pagó; o lo reabre. Queda quién y cuándo.';

select pg_temp.cambiar('public.resumen_pagos()', $v$'avisado', nullif($v$, $n$'espera_vencida', nullif((select count(*) from privado.esperas_pago x
      where x.estado = 'a_mano' and x.vencida_en is not null and x.pago_id is null
        and not privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en)), 0),
    'avisado', nullif($n$);

-- ---------------------------------------------------------------------------------------------
-- Las horas y la limpieza
-- ---------------------------------------------------------------------------------------------

-- Se cumplieron: lo mira una persona. El conductor sigue trabajando.
create function privado.avisar_esperas()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  cuantos integer;
  uno text;
begin
  perform public.turno_de_cobro();
  with cumplidas as (
    update privado.esperas_pago y set estado = 'a_mano', vencida_en = now()
    where y.estado in ('esperando', 'a_mano') and y.pago_id is null and y.vencida_en is null and y.antes <= now()
      and not privado.deuda_pagada(y.usuario_id, y.deuda, y.avisado_en)
    returning y.*
  )
  select count(*), min(format('No aparece el pago de %s (%s %s).', left(p.nombre, 60), trim_scale(c.importe), c.moneda)) into cuantos, uno
  from cumplidas c join public.perfiles p on p.id = c.usuario_id;
  if cuantos > 0 then
    insert into privado.novedades (usuario_id, tipo, texto)
    select u.id, 'pago_en_espera', case when cuantos = 1 then uno else format('No aparecen %s pagos.', cuantos) end
      || ' Se cumplieron las horas: míralo en la lista de espera. Mientras, sigue trabajando.'
    from auth.users u where u.raw_app_meta_data ->> 'rol' = 'admin';
  end if;
end;
$$;
select cron.schedule('avisar-esperas', '3-53/10 * * * *', 'select privado.avisar_esperas()');

-- Si suben las horas, a los que esperan se les alarga; si bajan, no se les acorta.
create function privado.alargar_esperas() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  horas integer := privado.ajuste_pago('horas_verificacion');
begin
  perform public.turno_de_cobro();
  update privado.esperas_pago y set antes = y.desde + make_interval(hours => horas + y.extra_h)
  where y.estado in ('esperando', 'encontrado', 'a_mano') and y.antes < y.desde + make_interval(hours => horas + y.extra_h);
  update privado.esperas_pago y
     set vencida_en = null, estado = case when y.pago_id is null and not exists (select 1 from public.pagos g where g.numero = y.numero)
                                          then 'esperando' else y.estado end
   where y.estado in ('encontrado', 'a_mano') and y.vencida_en is not null and y.antes > now();
  return null;
end;
$$;
create trigger funciones_alargar_esperas after update of valores on public.funciones
for each row when (new.clave = 'pago' and old.valores is distinct from new.valores) execute function privado.alargar_esperas();

select pg_temp.cambiar('public.olvidar_pagos()', $v$delete from public.avisos_pago v where v.en < now() - interval '90 days';$v$,
  $n$delete from public.avisos_pago v where v.en < now() - interval '90 days';
  -- Lo que solo empezó y los números, 90 días; los avisos ya decididos, 12 meses. Los que esperan, hasta que se decidan.
  delete from privado.esperas_pago x
  where x.estado = 'empezado' and x.visto_en < now() - interval '90 days'
     or x.estado in ('confirmado', 'rechazado') and coalesce(x.avisado_en, x.empezado_en) < now() - interval '12 months';
  update privado.esperas_pago x set numero = null
  where x.numero is not null and x.estado in ('confirmado', 'rechazado') and x.avisado_en < now() - interval '90 days';$n$);

revoke execute on function privado.ajuste_pago, privado.vigilar_espera, privado.deuda_pagada, privado.aviso_de_mas,
  privado.trabaja_esperando, privado.espera_de_licencia, privado.casar_espera,
  privado.seguir_pago, privado.dias_vistos, privado.espera_por_id, privado.juntar_ids, privado.respuesta_aviso, privado.aviso_para_conductor,
  privado.espera_para_control, privado.avisar_esperas, privado.alargar_esperas from public, anon, authenticated;
revoke execute on function public.mi_pago, public.avisar_pago, public.mis_avisos_pago, public.control_lista_espera, public.control_decidir_aviso
  from public, anon;
grant execute on function public.mi_pago, public.avisar_pago, public.mis_avisos_pago, public.control_lista_espera, public.control_decidir_aviso
  to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
