-- El repaso completo por teléfono de cobro (8B7). Contrato: docs/17-ola-8.md, «1 · Pago», «Cuándo se acaban las horas».
--
-- La app de control dice, por cada teléfono que cobra, desde cuándo y hasta cuándo leyó todos sus SMS. Las horas de un aviso solo se dan por
-- cumplidas si ese teléfono leyó, sin huecos, desde que se empezó a pagar hasta después de cumplirse. Si no, lo mira una persona sabiendo que
-- nadie miró, que no es lo mismo que «no aparece». El conductor trabaja igual en los dos casos.
-- Nada de aquí enciende el cobro ni toca licencias.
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

insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, titulo, que_cambia) values
  ('pago', 5, 'repaso_aviso_h', 'numero', 1, 72, '6', 'Horas sin leer los SMS de quien cobra hasta avisarte',
   'Desde ese momento. Solo avisa si hay pagos esperando.');

-- ---------------------------------------------------------------------------------------------
-- Datos
-- ---------------------------------------------------------------------------------------------

create table privado.repasos_cobro (
  telefono    text primary key check (telefono ~ '^\d{8}$'),
  -- Con la hora del servidor. Si entre dos repasos quedó un hueco, se ve.
  leido       tstzmultirange not null default '{}',
  a_medias_en timestamptz,
  avisos      integer not null default 0,
  avisado_en  timestamptz
);
comment on table privado.repasos_cobro is 'Qué ratos están leídos enteros en cada teléfono que recibe los SMS de los pagos. Ni mensajes ni cuántos.';
comment on column privado.repasos_cobro.leido is 'Vacío = nunca ha dicho que leyó todo: puede que su app de control aún no sepa decirlo.';
comment on column privado.repasos_cobro.a_medias_en is 'El último repaso que no acabó. No cuenta para nada: solo se enseña.';
comment on column privado.repasos_cobro.avisos is 'Cuántas veces se avisó de que lleva horas sin leer, desde el último repaso completo.';
alter table privado.repasos_cobro enable row level security;
revoke all on privado.repasos_cobro from public, anon, authenticated;

alter table privado.esperas_pago
  add column telefonos text[] not null default '{}',
  add column sin_leer boolean not null default false;
comment on column privado.esperas_pago.telefonos is
  'A cuáles pudo llegar el SMS de quien cobra, al avisar: aunque después cambie el teléfono de la tarjeta, ese SMS fue a estos.';
comment on column privado.esperas_pago.sin_leer is
  'Se avisó de que se cumplieron las horas, pero sin que conste que se leyeron los SMS: no se sabe si llegó.';
comment on column privado.esperas_pago.vencida_en is
  'Cuándo se avisó a los administradores de que se cumplieron las horas. Con «sin_leer», sin haberse leído los SMS.';

-- ---------------------------------------------------------------------------------------------
-- Piezas internas
-- ---------------------------------------------------------------------------------------------

-- Recibe los SMS de una tarjeta en uso, o de una retirada que aún vale.
create function privado.telefono_cobra(p_telefono text)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (select 1 from privado.tarjetas_cobro t where t.telefono = p_telefono
                   and (t.retirada_en is null or privado.vale_hasta(t) >= (now() at time zone 'America/Havana')::date));
$$;

-- El de su tarjeta. Si no se sabe cuál es, los de las que se le enseñaron en el último mes; y si no consta ninguna, los de todas.
create function privado.telefonos_de_aviso(p_usuario uuid, p_tarjeta uuid)
returns text[]
language sql
stable
set search_path = ''
as $$
  with vistas as (
    select t.telefono from privado.tarjetas_vistas v join privado.tarjetas_cobro t on t.id = v.tarjeta_id
    where p_tarjeta is null and v.usuario_id = p_usuario and v.vista_en > now() - interval '30 days' and t.telefono is not null
  )
  select coalesce(array_agg(distinct x.telefono), '{}') from (
    select t.telefono from privado.tarjetas_cobro t where t.id = p_tarjeta and t.telefono is not null
    union all
    select v.telefono from vistas v
    union all
    select t.telefono from privado.tarjetas_cobro t
    where p_tarjeta is null and not exists (select 1 from vistas) and t.telefono is not null and privado.telefono_cobra(t.telefono)) x;
$$;

create function privado.anotar_telefonos() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.telefonos := privado.telefonos_de_aviso(new.usuario_id, new.tarjeta_id);
    return new;
  end if;
  if new.vencida_en is null then
    new.sin_leer := false;
  end if;
  if old.avisado_en is null and new.avisado_en is not null then
    new.telefonos := privado.telefonos_de_aviso(new.usuario_id, new.tarjeta_id);
    if new.tarjeta_id is not distinct from old.tarjeta_id then
      -- El teléfono pudo cambiar entre que la vio y avisó: vale el que hubiera en cualquiera de los dos momentos.
      new.telefonos := array(select distinct t from unnest(old.telefonos || new.telefonos) t order by t);
    end if;
  end if;
  return new;
end;
$$;
update privado.esperas_pago x set telefonos = privado.telefonos_de_aviso(x.usuario_id, x.tarjeta_id)
where x.estado in ('empezado', 'esperando', 'encontrado', 'a_mano');
create trigger esperas_pago_telefonos before insert or update on privado.esperas_pago
for each row execute function privado.anotar_telefonos();

-- Desde cuándo pudo llegar el SMS.
create function privado.leer_desde(x privado.esperas_pago)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select least(x.empezado_en, x.pagado_en, x.avisado_en);
$$;

-- Los teléfonos que no han leído todo desde que empezó a pagar hasta después de cumplirse sus horas.
create function privado.falta_leer(x privado.esperas_pago)
returns text[]
language sql
stable
set search_path = ''
as $$
  select array(select t from unnest(x.telefonos) t
               where not exists (select 1 from privado.repasos_cobro r
                                 where r.telefono = t and r.leido @> tstzrange(privado.leer_desde(x), x.antes, '[]'))
               order by t);
$$;

-- ¿Se espera a que lean? Solo si todos los que faltan cobran todavía, dicen lo que leen y aún no han leído después de cumplirse las horas.
-- Nadie espera más de una semana. Si no, esperar no arregla nada: lo tiene que mirar una persona.
create function privado.se_espera_repaso(x privado.esperas_pago)
returns boolean
language sql
stable
set search_path = ''
as $$
  select x.telefonos <> '{}' and x.antes > now() - interval '7 days' and not exists (
    select 1 from unnest(privado.falta_leer(x)) t left join privado.repasos_cobro r on r.telefono = t
    where not privado.telefono_cobra(t) or coalesce(upper(r.leido) >= x.antes, true));
$$;

-- Los avisos que necesitan que ese teléfono lea.
create function privado.esperan_a(p_telefono text)
returns setof privado.esperas_pago
language sql
stable
set search_path = ''
as $$
  select x.* from privado.esperas_pago x
  where p_telefono = any (x.telefonos) and x.estado in ('esperando', 'a_mano') and x.pago_id is null and (x.vencida_en is null or x.sin_leer)
    and not privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en);
$$;

-- El margen de la fecha cuenta desde que avisó, con la hora del servidor: da igual cuándo se lea el SMS.
create function privado.fecha_de_aviso(g public.pagos, p_usuario uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from (
      select v.en from public.avisos_pago v where v.usuario_id = p_usuario and v.numero = g.numero
      union all
      select x.avisado_en from privado.esperas_pago x
      where x.usuario_id = p_usuario and x.avisado_en is not null
        and (x.numero = g.numero or x.numero is null and (x.pago_id = g.id or x.pago_id is null and x.estado in ('esperando', 'a_mano')))) a
    where g.fecha between (a.en at time zone 'America/Havana')::date - 10 and (a.en at time zone 'America/Havana')::date + 1);
$$;
select pg_temp.cambiar('public.contrastar_pago(uuid)', 'if g.fecha not between llego - 10 and llego + 1 then',
  'if g.fecha not between llego - 10 and llego + 1 and not privado.fecha_de_aviso(g, quien) then');

-- ---------------------------------------------------------------------------------------------
-- Las horas
-- ---------------------------------------------------------------------------------------------

-- Cada 10 minutos. No para a nadie: avisa a los administradores de lo que pasa de verdad.
create or replace function privado.avisar_esperas()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  cada_h integer := privado.ajuste_pago('repaso_aviso_h');
  s record;
begin
  perform public.turno_de_cobro();

  -- Leídos y no está, o cumplidas sin que nadie haya leído ni se espere que lea. Lo segundo pasa a lo primero si después se lee.
  for s in
    with miradas as materialized (
      select y.n, y.telefonos <> '{}' and privado.falta_leer(y) = '{}' as leido, y.vencida_en is null and not privado.se_espera_repaso(y) as sin_nadie
      from privado.esperas_pago y
      where y.estado in ('esperando', 'a_mano') and y.pago_id is null and (y.vencida_en is null or y.sin_leer) and y.antes <= now()
        and not privado.deuda_pagada(y.usuario_id, y.deuda, y.avisado_en)
    ),
    cumplidas as (
      update privado.esperas_pago y set estado = 'a_mano', vencida_en = now(), sin_leer = not m.leido
      from miradas m where y.n = m.n and (m.leido or m.sin_nadie)
      returning y.*
    )
    select c.sin_leer, count(*) as cuantos, min(left(p.nombre, 35)) as nombre, min(concat_ws(' ', trim_scale(c.importe), c.moneda)) as importe
    from cumplidas c join public.perfiles p on p.id = c.usuario_id group by c.sin_leer
  loop
    insert into privado.novedades (usuario_id, tipo, texto)
    select u.id, 'pago_en_espera', left(case
        when s.sin_leer then format('Se cumplieron las horas %s y no consta que se leyeran los SMS de quien cobra.',
          case when s.cuantos = 1 then format('del pago de %s (%s)', s.nombre, s.importe) else format('de %s pagos', s.cuantos) end)
        else case when s.cuantos = 1 then format('No aparece el pago de %s (%s).', s.nombre, s.importe) else format('No aparecen %s pagos.', s.cuantos) end
          || ' Se cumplieron las horas.' end
      || ' Míralo en la lista de espera. Mientras, sigue trabajando.', 200)
    from auth.users u where u.raw_app_meta_data ->> 'rol' = 'admin';
  end loop;

  -- Teléfonos que dejaron de leer con pagos esperando: a las horas del ajuste, a las 48 y después cada semana.
  for s in
    with callados as materialized (
      select r.telefono, upper(r.leido) as hasta, (select count(*) from privado.esperan_a(r.telefono)) as cuantos
      from privado.repasos_cobro r
      where upper(r.leido) <= now() - make_interval(hours => cada_h) and privado.telefono_cobra(r.telefono)
        and (r.avisos = 0
          or r.avisos = 1 and upper(r.leido) <= now() - interval '48 hours' and r.avisado_en <= now() - make_interval(hours => greatest(cada_h, 24))
          or r.avisado_en <= now() - interval '7 days')
    )
    update privado.repasos_cobro r set avisos = r.avisos + 1, avisado_en = now()
    from callados c where c.telefono = r.telefono and c.cuantos > 0
    returning c.*
  loop
    insert into privado.novedades (usuario_id, tipo, texto)
    select u.id, 'sms_sin_leer', format('El teléfono •••• %s lleva %s h sin leer los SMS de los pagos y hay %s esperando. Abre en él la app de control.',
      right(s.telefono, 4), floor(extract(epoch from now() - s.hasta) / 3600), case when s.cuantos = 1 then '1 pago' else s.cuantos || ' pagos' end)
    from auth.users u where u.raw_app_meta_data ->> 'rol' = 'admin';
  end loop;
end;
$$;

-- Cumplidas y sin que nadie haya leído, no hay hora que enseñar.
select pg_temp.cambiar('privado.espera_de_licencia(uuid)', $v$'antes', case when x.estado = 'esperando' then$v$,
  $n$'antes', case when x.estado = 'esperando' and x.antes > now() then$n$);
select pg_temp.cambiar('privado.respuesta_aviso(privado.esperas_pago, uuid)', $v$'antes', case when x.estado = 'esperando' then$v$,
  $n$'antes', case when x.estado = 'esperando' and x.antes > now() then$n$);
select pg_temp.cambiar('privado.aviso_para_conductor(privado.esperas_pago)', $v$'antes', case when x.estado = 'esperando' then$v$,
  $n$'antes', case when x.estado = 'esperando' and x.antes > now() then$n$);

-- «vencida» es que se leyó y no está. «sin_leer»: se cumplieron y faltan por leer esos teléfonos; una lista vacía es que no se sabe cuál.
select pg_temp.cambiar('privado.espera_para_control(privado.esperas_pago)', $v$'vencida', case when x.vencida_en is not null and x.pago_id is null$v$,
  $n$'sin_leer', case when x.estado in ('esperando', 'a_mano') and x.pago_id is null and x.antes <= now() and (x.vencida_en is null or x.sin_leer)
                       and privado.aviso_de_mas(x) is null and (x.telefonos = '{}' or privado.falta_leer(x) <> '{}') then to_jsonb(privado.falta_leer(x)) end,
    'vencida', case when x.vencida_en is not null and not x.sin_leer and x.pago_id is null$n$);
-- «espera_vencida» sigue contando los dos: hay que decidirlos igual. Cuántos son sin haber leído, aparte.
select pg_temp.cambiar('public.resumen_pagos()', $v$'avisado', nullif($v$, $n$'espera_sin_leer', nullif((select count(*) from privado.esperas_pago x
      where x.estado = 'a_mano' and x.vencida_en is not null and x.sin_leer and x.pago_id is null
        and not privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en)), 0),
    'avisado', nullif($n$);

-- ---------------------------------------------------------------------------------------------
-- La app de control
-- ---------------------------------------------------------------------------------------------

create function public.control_repasos()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  cada_h integer := privado.ajuste_pago('repaso_aviso_h');
begin
  perform public.solo_admin();
  return jsonb_build_object(
    'aviso_h', cada_h,
    -- Avisos de los que no se sabe a qué teléfono llegó el SMS.
    'sin_telefono', (
      select count(*) from privado.esperas_pago x
      where x.telefonos = '{}' and x.estado in ('esperando', 'a_mano') and x.pago_id is null and not privado.deuda_pagada(x.usuario_id, x.deuda, x.avisado_en)),
    'telefonos', (
      select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
          'telefono', t.telefono,
          'tarjetas', (select jsonb_agg(c.cifras order by c.retirada_en is not null, c.orden, c.cifras) from privado.tarjetas_cobro c
                       where c.telefono = t.telefono and c.cifras is not null),
          -- Falso: ninguna tarjeta que valga usa ya ese teléfono, pero hay pagos que pudieron llegarle.
          'cobra', privado.telefono_cobra(t.telefono),
          -- El último rato leído sin huecos. Vacíos si nunca ha dicho que leyó todo.
          'leido_desde', date_trunc('second', (select lower(z) from unnest(r.leido) z order by z desc limit 1)),
          'leido_hasta', date_trunc('second', upper(r.leido)),
          'a_medias_en', case when r.a_medias_en > coalesce(upper(r.leido), '-infinity') then date_trunc('second', r.a_medias_en) end,
          'esperando', e.cuantos,
          'avisar', case when e.cuantos > 0 and coalesce(upper(r.leido), e.primero) <= now() - make_interval(hours => cada_h) then true end,
          -- Desde qué momento tiene que leer para que no falte nada de lo que se busca.
          'leer_desde', date_trunc('second', e.leer_desde)))
        order by e.cuantos > 0 desc, t.telefono), '[]')
      from (select c.telefono from privado.tarjetas_cobro c where c.telefono is not null and privado.telefono_cobra(c.telefono)
            union
            select z from privado.esperas_pago x, unnest(x.telefonos) z
            where x.estado in ('esperando', 'a_mano') and exists (select 1 from privado.esperan_a(z))) t
      left join privado.repasos_cobro r on r.telefono = t.telefono
      cross join lateral (
        select count(*) as cuantos, min(x.avisado_en) as primero,
               min(privado.leer_desde(x)) filter (where r.leido is null or isempty(r.leido) or privado.leer_desde(x) < upper(r.leido)
                 and not r.leido @> tstzrange(privado.leer_desde(x), upper(r.leido), '[]')) as leer_desde
        from privado.esperan_a(t.telefono) x) e));
end;
$$;
comment on function public.control_repasos is
  'Solo admin: hasta cuándo leyó sus SMS cada teléfono que cobra, cuántos pagos le esperan, si hay que avisar y desde cuándo le falta leer.';

-- Cuando el servidor ya tiene todo lo leído, aunque no hubiera nada. Los segundos y no la hora: el reloj del teléfono puede ir mal.
-- p_desde_hace_s: cuánto hace del primer momento que abarca. p_hasta_hace_s: cuánto hace que empezó a leer. p_completo: sin él no cuenta.
create function public.control_apuntar_repaso(p_telefono text, p_desde_hace_s integer, p_hasta_hace_s integer default 0, p_completo boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  -- Lo que control puede leer hacia atrás, y algo más.
  tope constant integer := 120 * 86400;
  tel text := public.telefono_normal(p_telefono);
  rato tstzrange;
begin
  perform public.solo_admin();
  if p_desde_hace_s is null or p_hasta_hace_s is null or p_hasta_hace_s < 0 or p_desde_hace_s < p_hasta_hace_s or p_hasta_hace_s > tope then
    raise exception 'Ese repaso no se entiende: mira la fecha y la hora del teléfono' using errcode = 'invalid_parameter_value';
  end if;
  perform public.turno_de_cobro();
  if tel is null or not privado.telefono_cobra(tel) and not exists (select 1 from privado.esperan_a(tel)) then
    raise exception 'Ese teléfono no recibe los SMS de ninguna tarjeta' using errcode = 'PT404', detail = 'telefono';
  end if;
  if p_completo is not true then
    insert into privado.repasos_cobro as r (telefono, a_medias_en) values (tel, now())
    on conflict (telefono) do update set a_medias_en = excluded.a_medias_en;
    return public.control_repasos();
  end if;
  rato := tstzrange(now() - make_interval(secs => least(p_desde_hace_s, tope)), now() - make_interval(secs => p_hasta_hace_s), '[]');
  insert into privado.repasos_cobro as r (telefono, leido) values (tel, tstzmultirange(rato))
  on conflict (telefono) do update set
    -- Lo de hace más ya no lo mira nadie.
    leido = (r.leido + excluded.leido) * tstzmultirange(tstzrange(now() - make_interval(secs => tope), null)),
    avisos = case when upper(r.leido) >= upper(rato) then r.avisos else 0 end,
    avisado_en = case when upper(r.leido) >= upper(rato) then r.avisado_en end;
  return public.control_repasos();
end;
$$;
comment on function public.control_apuntar_repaso is
  'Solo admin: ese teléfono leyó todos sus SMS entre esos dos momentos y el servidor ya los tiene. Repetirlo no cambia nada. No confirma ni para a nadie.';

-- ---------------------------------------------------------------------------------------------
-- La limpieza y los permisos
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('public.olvidar_pagos()', 'x set numero = null', $n$x set numero = null, telefonos = '{}'$n$);
select pg_temp.cambiar('public.olvidar_pagos()', 'where x.numero is not null and x.estado', $n$where (x.numero is not null or x.telefonos <> '{}') and x.estado$n$);
select pg_temp.cambiar('public.olvidar_pagos()', 'perform public.turno_de_cobro();', $n$perform public.turno_de_cobro();
  delete from privado.repasos_cobro r
  where not privado.telefono_cobra(r.telefono) and not exists (
    select 1 from privado.esperas_pago x where r.telefono = any (x.telefonos) and x.estado in ('esperando', 'encontrado', 'a_mano'));$n$);

revoke execute on function privado.telefono_cobra, privado.telefonos_de_aviso, privado.anotar_telefonos, privado.leer_desde, privado.falta_leer,
  privado.se_espera_repaso, privado.esperan_a, privado.fecha_de_aviso from public, anon, authenticated;
revoke execute on function public.control_repasos, public.control_apuntar_repaso from public, anon;
grant execute on function public.control_repasos, public.control_apuntar_repaso to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
