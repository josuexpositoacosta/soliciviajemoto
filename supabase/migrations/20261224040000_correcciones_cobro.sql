-- Correcciones de la revisión de G1–G4 (G9). Reglas: docs/15-control-cobro-y-ayuda.md.

-- ---------------------------------------------------------------------------------------------
-- 1. La versión obligatoria mira el teléfono de la licencia
-- ---------------------------------------------------------------------------------------------

-- Como en 20261224030000, pero con la versión del teléfono de la licencia, no la del último que abrió la cuenta. Sin teléfono o sin
-- versión conocida no se frena a nadie.
create or replace function public.situacion_licencia(p_usuario uuid)
returns table (causa text, vence timestamptz, pausa timestamptz)
language sql
stable
as $$
  select case
           when l.estado = 'desactivada' then l.causa
           when a.version_minima is not null and (a.version_plazo is null or a.version_plazo <= now())
                and public.version_numero((select d.version_app from public.dispositivos d where d.id = l.dispositivo_id))
                    < public.version_numero(a.version_minima) then 'version'
           when p.rol = 'conductor' and a.cobro_desde <= now() and z.pausa <= now() then
             case when l.sin_prueba and l.tipo = 'prueba' and exists (
               select 1 from public.revisiones r
               where r.usuario_id = l.usuario_id and r.resuelta_en is null and r.tipo <> 'chapa_repetida'
             ) then 'numero_repetido' else 'sin_pagar' end
         end,
         case when d.avisado then z.vence end,
         case when d.avisado then z.pausa end
  from public.licencias l
  join public.perfiles p on p.id = l.usuario_id
  cross join public.ajustes a
  cross join lateral public.plazo_licencia(l, a) z
  cross join lateral (
    select p.rol = 'conductor' and a.cobro_desde - make_interval(days => a.dias_aviso_previo) <= now() as avisado
  ) d
  where l.usuario_id = p_usuario;
$$;

-- ---------------------------------------------------------------------------------------------
-- 2. Lo que cuenta para el mínimo: todos los viajes, y de las llamadas de un mismo cliente, una
-- ---------------------------------------------------------------------------------------------

-- Una fila por cosa que cuenta: cada viaje acordado, y una llamada por cliente entre p_desde y p_hasta (30 días al cobrar y en
-- mi_uso(), que leen de aquí los dos). La llamada del día de su viaje es para ese viaje: no suma. Un viaje cancelado no cuenta.
-- Sin «security definer» ni «set search_path» para que se integre en la consulta que la usa; solo la llaman funciones del servidor.
create or replace function public.uso_conductor(p_usuario uuid, p_desde timestamptz, p_hasta timestamptz)
returns table (cliente uuid, dia date, viaje boolean)
language sql
stable
as $$
  select s.cliente_id, (s.recogida_en at time zone 'America/Havana')::date, true
  from public.solicitudes s
  where s.conductor_id = p_usuario and s.estado in ('asignada', 'completada')
    and s.recogida_en >= p_desde and s.recogida_en < p_hasta
  union all
  select c.cliente_id, min(c.dia), false
  from public.contactos c
  where c.conductor_id = p_usuario and c.en >= p_desde and c.en < p_hasta
    and not exists (
      select 1 from public.solicitudes s
      where s.conductor_id = p_usuario and s.cliente_id = c.cliente_id and s.estado in ('asignada', 'completada')
        and s.recogida_en between c.en - interval '1 day' and c.en + interval '1 day'
        and (s.recogida_en at time zone 'America/Havana')::date = c.dia)
  group by c.cliente_id;
$$;

-- ---------------------------------------------------------------------------------------------
-- 3. El margen, al menos un día
-- ---------------------------------------------------------------------------------------------

alter table public.ajustes
  drop constraint ajustes_dias_margen_check,
  add constraint ajustes_dias_margen_check check (dias_margen between 1 and 60);

-- ---------------------------------------------------------------------------------------------
-- 5. El mes que ya le toca pagar queda decidido
-- ---------------------------------------------------------------------------------------------

alter table public.licencias add column mes_decidido timestamptz;
comment on column public.licencias.mes_decidido is
  'El vencimiento en el que ya se vio que llegó al mínimo. Borrar contactos o cuentas después no le regala ese mes.';

-- Como en 20261224020000, y además lo ya decidido no se vuelve a contar.
create or replace function public.llega_al_minimo(p_usuario uuid, p_vence timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(l.mes_decidido = p_vence, false)
         or l.sin_prueba and l.tipo = 'prueba'
         or (select count(*) from public.uso_conductor(p_usuario, p_vence - interval '30 days', p_vence))
            >= public.minimo_conductor(l, a)
  from public.licencias l cross join public.ajustes a
  where l.usuario_id = p_usuario;
$$;

-- Como en 20261224020000, y apunta el mes que toca pagar. Quien entró sin prueba no tiene mes que mirar. Al desactivado no se le alarga, pero también se le apunta: si no, al
-- reactivarlo un año después ya no habría con qué contar.
create or replace function public.prorrogar_sin_minimo()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
  fin timestamptz;
  le_toca boolean;
begin
  for r in
    select l.id, l.usuario_id, l.estado, z.vence
    from public.licencias l
    join public.perfiles p on p.id = l.usuario_id and p.rol = 'conductor'
    cross join public.ajustes a
    cross join lateral public.plazo_licencia(l, a) z
    where a.cobro_desde <= now() and z.vence <= now() and l.conductor_desde is not null
      and l.mes_decidido is distinct from z.vence and not (l.sin_prueba and l.tipo = 'prueba')
    for update of l skip locked
  loop
    fin := r.vence;
    le_toca := public.llega_al_minimo(r.usuario_id, fin);
    while not le_toca and fin <= now() and r.estado <> 'desactivada' loop
      fin := fin + interval '30 days';
      le_toca := fin <= now() and public.llega_al_minimo(r.usuario_id, fin);
    end loop;
    if le_toca or fin > r.vence then
      update public.licencias l
         set hasta = case when fin > r.vence then fin else l.hasta end,
             mes_decidido = case when le_toca then fin else l.mes_decidido end
      where l.id = r.id;
    end if;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- 4. Las fechas sin zona son de Cuba
-- ---------------------------------------------------------------------------------------------

-- «2027-06-23» (medianoche), «2027-06-23T08:00» o con zona («…Z», «…-04:00»). Otra cosa se rechaza.
create function public.hora_de_cuba(p_texto text)
returns timestamptz
language plpgsql
stable
set search_path = ''
as $$
begin
  if p_texto !~ '^\d{4}-\d\d-\d\d([T ]\d\d:\d\d(:\d\d(\.\d{1,6})?)?(Z|[+-]\d\d(:?\d\d)?)?)?$'
     or not pg_input_is_valid(p_texto, 'timestamptz') then
    raise exception 'Esa fecha no se entiende: usa 2027-06-23 o 2027-06-23T08:00 (hora de Cuba)'
      using errcode = 'invalid_parameter_value';
  end if;
  if p_texto ~ '[T ].*(Z|[+-]\d\d(:?\d\d)?)$' then
    return p_texto::timestamptz;
  end if;
  return p_texto::timestamp at time zone 'America/Havana';
end;
$$;
revoke execute on function public.hora_de_cuba from public, anon, authenticated;

-- Como en 20261224000000, con las fechas de Cuba (también version_plazo) y sin perder el mes ya decidido.
create or replace function public.control_cambiar_ajustes(p_cambios jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  viejos public.ajustes;
  nuevos public.ajustes;
  cambios jsonb := p_cambios;
  inicio text := p_cambios ->> 'cobro_desde';
  claves text[];
begin
  if not public.es_admin() then
    raise exception 'Solo para administradores' using errcode = 'insufficient_privilege';
  end if;
  if jsonb_typeof(p_cambios) is distinct from 'object' then
    raise exception 'Faltan los ajustes que cambian' using errcode = 'invalid_parameter_value';
  end if;

  -- De uno en uno: dos administradores a la vez no se pisan.
  select * into viejos from public.ajustes where unica for update;
  if exists (select 1 from jsonb_object_keys(p_cambios) k where k = 'unica' or not to_jsonb(viejos) ? k) then
    raise exception 'Hay un ajuste desconocido' using errcode = 'invalid_parameter_value';
  end if;
  -- Un plazo viejo ya pasado haría obligatoria la versión nueva en el acto.
  if p_cambios ? 'version_minima' and not p_cambios ? 'version_plazo' then
    raise exception 'Con la versión mínima hay que decir el plazo (vacío = desde ya)' using errcode = 'invalid_parameter_value';
  end if;

  if inicio = 'ahora' then
    -- Si ya se cobra, se queda la fecha que había: tocar dos veces no regala otro mes.
    cambios := cambios || jsonb_build_object('cobro_desde',
      case when viejos.cobro_desde <= now() then viejos.cobro_desde else now() end);
  elsif inicio is not null then
    cambios := cambios || jsonb_build_object('cobro_desde', public.hora_de_cuba(inicio));
  end if;
  if cambios ->> 'version_plazo' is not null then
    cambios := cambios || jsonb_build_object('version_plazo', public.hora_de_cuba(cambios ->> 'version_plazo'));
  end if;
  nuevos := jsonb_populate_record(viejos, cambios);
  if nuevos.cobro_desde < now() and nuevos.cobro_desde is distinct from viejos.cobro_desde then
    raise exception 'El cobro no puede empezar en el pasado: elige otra fecha o «Empezar ahora»' using errcode = 'invalid_parameter_value';
  end if;

  select array_agg(k) into claves from jsonb_object_keys(cambios) k
  where to_jsonb(viejos) -> k is distinct from to_jsonb(nuevos) -> k;
  if claves is null then
    return public.control_ajustes();
  end if;
  execute (select 'update public.ajustes set ' || string_agg(format('%1$I = ($1).%1$I', k), ', ') || ' where unica'
           from unnest(claves) k) using nuevos;
  insert into public.ajustes_cambios (clave, antes, despues, quien, correo)
  select k, to_jsonb(viejos) -> k, to_jsonb(nuevos) -> k, auth.uid(), auth.jwt() ->> 'email' from unnest(claves) k;

  -- Nunca se acorta lo ya dado: a quien ya se le había dicho su fecha y con los ajustes nuevos pararía antes, se le guarda.
  if viejos.cobro_desde - make_interval(days => viejos.dias_aviso_previo) <= now() then
    update public.licencias l
       set hasta = greatest(l.hasta, x.vence),
           -- El mes que ya le tocaba pagar sigue siendo ese.
           mes_decidido = case when l.mes_decidido = x.vence_antes then greatest(l.hasta, x.vence) else l.mes_decidido end
    from (
      select o.id, v.vence as vence_antes, v.pausa - make_interval(days => case
               when o.sin_prueba and o.tipo = 'prueba' then 0 else nuevos.dias_margen end) as vence
      from public.licencias o
      cross join lateral public.plazo_licencia(o, viejos) v
      cross join lateral public.plazo_licencia(o, nuevos) n
      where o.conductor_desde is not null and v.pausa > now() and n.pausa < v.pausa
    ) x
    where l.id = x.id;
  end if;

  return public.control_ajustes();
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- 6. El registro de las tareas programadas, una semana
-- ---------------------------------------------------------------------------------------------

select cron.schedule('limpiar-registro-tareas', '53 8 * * *',
  $$delete from cron.job_run_details where coalesce(end_time, start_time) < now() - interval '7 days'$$);

-- ---------------------------------------------------------------------------------------------
-- 7. Al cliente en pausa no se le habla de licencias
-- ---------------------------------------------------------------------------------------------

-- Solo cambia el texto de las cuatro que puede usar un cliente; lo demás de cada función, su código de error y sus permisos quedan igual.
do $$
declare
  f regprocedure;
  viejo constant text := 'Tu licencia no está activa: ';
  cambiadas integer := 0;
begin
  for f in
    select p.oid from pg_proc p
    where p.pronamespace = 'public'::regnamespace and strpos(p.prosrc, viejo) > 0
      and p.proname in ('pedir_viaje', 'aceptar_oferta', 'buscar_conductor', 'numeros_de_ficha')
  loop
    execute replace(pg_get_functiondef(f), viejo, 'Tu cuenta está en pausa: ');
    cambiadas := cambiadas + 1;
  end loop;
  if cambiadas <> 4 then
    raise exception 'Se esperaban 4 funciones y hay %', cambiadas;
  end if;
end $$;
