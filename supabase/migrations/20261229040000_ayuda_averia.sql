-- Contactos de ayuda (CP4, PA7) y días por avería a muchos (CP5) (8B8). Contrato: docs/17-ola-8.md, «1 · Pago».
--
-- El WhatsApp de cobro pasa a ser el primer contacto: las apps ya instaladas lo siguen recibiendo igual, y la app de control de antes lo cambia.
-- Los días por avería se dan y se quitan siempre con vista previa. Deshacer repasa por orden lo que vino después, con la misma cuenta que
-- deshacer un pago. Nada de aquí enciende el cobro ni toca licencias al aplicarse.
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
-- Contactos de ayuda
-- ---------------------------------------------------------------------------------------------

-- Fuera de «public»: la API no la ve.
create table privado.contactos_ayuda (
  -- Lo crea la app de control.
  id         uuid primary key,
  servicio   text not null default 'pagos' check (servicio in ('pagos')),
  canal      text not null check (canal in ('whatsapp', 'telegram', 'sms', 'llamada')),
  dato       text not null,
  nombre     text check (char_length(nombre) between 2 and 40 and nombre = btrim(nombre)),
  horario    text check (char_length(horario) between 2 and 60 and horario = btrim(horario)),
  orden      integer not null,
  activo     boolean not null default true,
  apagado_en timestamptz,
  creado_en  timestamptz not null default now(),
  unique (servicio, canal, dato),
  check (activo = (apagado_en is null)),
  check (case canal when 'whatsapp' then dato ~ '^\d{10,15}$'
                    when 'telegram' then dato ~ '^(\+\d{10,15}|[a-z][a-z0-9_]{4,31})$'
                    else dato ~ '^\+\d{10,15}$' end)
);
comment on table privado.contactos_ayuda is
  'A quién escribe o llama un conductor si necesita ayuda. Solo salen los activos. Los apagados se borran a los 90 días.';
comment on column privado.contactos_ayuda.servicio is 'Para qué es. Hoy, solo «pagos» (PA7).';
comment on column privado.contactos_ayuda.dato is
  'Con el código del país: en WhatsApp sin «+» y en los demás con él. En Telegram puede ser el usuario, sin «@».';
alter table privado.contactos_ayuda enable row level security;
revoke all on privado.contactos_ayuda from public, anon, authenticated;

insert into privado.contactos_ayuda (id, canal, dato, orden)
select gen_random_uuid(), 'whatsapp', d.whatsapp, 1 from privado.datos_cobro d where d.whatsapp is not null;
alter table privado.datos_cobro
  drop column whatsapp,
  add column contactos_en timestamptz not null default clock_timestamp();
comment on column privado.datos_cobro.contactos_en is
  'Cuándo cambió la lista de contactos. Hay que devolverla para cambiarla: si no coincide, otro la tocó.';

-- El que ven las apps ya instaladas, que solo conocen uno: el primer WhatsApp activo.
create function privado.whatsapp_en_uso()
returns setof privado.contactos_ayuda
language sql
stable
set search_path = ''
as $$
  select c.* from privado.contactos_ayuda c where c.servicio = 'pagos' and c.canal = 'whatsapp' and c.activo
  order by c.orden, c.creado_en, c.id limit 1;
$$;

-- Lo justo para abrir cada uno, por su orden. Vacío si no hay ninguno.
create function privado.contactos_del_conductor()
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('canal', c.canal, 'dato', c.dato, 'nombre', c.nombre, 'horario', c.horario))
                   order by c.orden, c.creado_en, c.id)
  from privado.contactos_ayuda c where c.servicio = 'pagos' and c.activo;
$$;

-- Como se guarda lo que se escribió, o vacío si no vale. Un número de Cuba se puede poner sin el 53; el usuario de Telegram, con @ o su enlace.
create function privado.dato_de_contacto(p_canal text, p_texto text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_canal = 'whatsapp' then substring(x.numero from '^[1-9]\d{9,14}$')
              when x.numero ~ '^[1-9]\d{9,14}$' then '+' || x.numero
              when p_canal = 'telegram' then substring(x.usuario from '^[a-z][a-z0-9_]{4,31}$') end
  from (
    select case when t.t ~ '^[-+0-9 ().]+$'
                then regexp_replace(regexp_replace(public.telefono_normal(t.t), '^00', ''), '^(\d{8})$', '53\1') end as numero,
           lower(regexp_replace(t.t, '^@', '')) as usuario
    from (select regexp_replace(btrim(p_texto), '^(https?://)?(www\.)?(t|telegram)\.me/', '', 'i') as t) t) x;
$$;

-- Como se nombra en el historial y en los avisos: nunca el número entero.
create function privado.nombrar_contacto(c privado.contactos_ayuda)
returns text
language sql
immutable
set search_path = ''
as $$
  select concat_ws(', ',
    case c.canal when 'whatsapp' then 'WhatsApp' when 'telegram' then 'Telegram' when 'sms' then 'SMS' else 'Llamada' end || ' '
      || case when c.dato ~ '^\+?\d+$' then '•••• ' || right(c.dato, 4) else '@' || c.dato end,
    c.nombre, c.horario, case when not c.activo then 'apagado' end)
  where c.id is not null;
$$;

-- Mueve la marca de la lista, apunta quién y avisa a los demás administradores.
create function privado.apuntar_contacto(p_antes text, p_despues text)
returns void
language plpgsql
set search_path = ''
as $$
begin
  update privado.datos_cobro d set contactos_en = greatest(clock_timestamp(), d.contactos_en + interval '1 microsecond') where d.unica;
  insert into public.ajustes_cambios (clave, antes, despues, quien, correo)
  values ('ayuda_contacto', to_jsonb(p_antes), to_jsonb(p_despues), auth.uid(), auth.jwt() ->> 'email');
  insert into privado.novedades (usuario_id, tipo, texto)
  select u.id, 'contacto_ayuda', left(format('%s cambió los contactos de ayuda. %s → %s', coalesce(left(auth.jwt() ->> 'email', 60), 'Un administrador'),
    coalesce(p_antes, 'nada'), coalesce(p_despues, 'nada')), 200)
  from auth.users u where u.raw_app_meta_data ->> 'rol' = 'admin' and u.id is distinct from auth.uid();
end;
$$;

-- La app de control de antes solo conoce uno. Quitarlo lo borra; si había otro WhatsApp activo, pasa a ser el primero.
create function privado.poner_whatsapp(p_numero text)
returns void
language plpgsql
set search_path = ''
as $$
declare
  primero privado.contactos_ayuda;
  otro privado.contactos_ayuda;
begin
  select * into primero from privado.whatsapp_en_uso();
  if primero.dato is not distinct from p_numero then
    return;
  end if;
  select * into otro from privado.contactos_ayuda c where c.servicio = 'pagos' and c.canal = 'whatsapp' and c.dato = p_numero;
  if otro.id is not null or p_numero is null then
    delete from privado.contactos_ayuda c where c.id = primero.id;
    update privado.contactos_ayuda c set activo = true, apagado_en = null, orden = coalesce(primero.orden, c.orden) where c.id = otro.id;
  elsif primero.id is not null then
    update privado.contactos_ayuda c set dato = p_numero where c.id = primero.id;
  else
    insert into privado.contactos_ayuda (id, canal, dato, orden)
    select gen_random_uuid(), 'whatsapp', p_numero, coalesce(max(c.orden), 0) + 1 from privado.contactos_ayuda c;
  end if;
  update privado.datos_cobro d set contactos_en = greatest(clock_timestamp(), d.contactos_en + interval '1 microsecond') where d.unica;
end;
$$;

select pg_temp.cambiar('public.control_datos_cobro(jsonb)', $v$'whatsapp', d.whatsapp);$v$,
  $n$'whatsapp', (select w.dato from privado.whatsapp_en_uso() w));$n$);
select pg_temp.cambiar('public.control_datos_cobro(jsonb)', 'update privado.datos_cobro x set whatsapp = wa where x.unica;',
  'perform privado.poner_whatsapp(wa);');
select pg_temp.cambiar('public.control_datos_cobro(jsonb)', $v$'whatsapp', c.whatsapp))$v$,
  $n$'whatsapp', (select w.dato from privado.whatsapp_en_uso() w)))$n$);
select pg_temp.cambiar('public.mi_pago(boolean, uuid)', '(select d.whatsapp from privado.datos_cobro d)',
  '(select w.dato from privado.whatsapp_en_uso() w)');
-- Con id, que es como llama la app nueva: siempre, deba o no, y también en pausa.
select pg_temp.cambiar('public.mi_pago(boolean, uuid)', $v$'confirmacion', v -> 'confirmacion_sms',$v$,
  $n$'confirmacion', v -> 'confirmacion_sms',
      'contactos', privado.contactos_del_conductor(),$n$);

create function public.control_contactos()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  return (
    select jsonb_build_object(
      'cambiada_en', d.contactos_en,
      'tope', 10,
      'servicios', '[{"clave": "pagos", "nombre": "Pagos"}]'::jsonb,
      'contactos', (
        select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
            'id', c.id, 'servicio', c.servicio, 'canal', c.canal, 'dato', c.dato, 'nombre', c.nombre, 'horario', c.horario, 'activo', c.activo,
            -- El único que ven las apps que aún no conocen la lista.
            'en_apps_de_antes', case when c.id = (select w.id from privado.whatsapp_en_uso() w) then true end))
          order by c.orden, c.creado_en, c.id), '[]')
        from privado.contactos_ayuda c),
      'cambios', (
        select coalesce(jsonb_agg(to_jsonb(x) - 'quien' - 'id' order by x.id desc), '[]')
        from (select * from public.ajustes_cambios a where a.clave in ('ayuda_contacto', 'cobro_whatsapp') order by a.id desc limit 20) x))
    from privado.datos_cobro d where d.unica);
end;
$$;
comment on function public.control_contactos is 'Solo admin: los contactos de ayuda por su orden, activos o no, y los 20 últimos cambios.';

-- p_cambiada_en: la de control_contactos(), tal cual. p_datos: solo lo que cambia de servicio, canal, dato, nombre, horario y activo.
create function public.control_guardar_contacto(p_id uuid, p_cambiada_en timestamptz, p_datos jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  marca timestamptz;
  viejo privado.contactos_ayuda;
  nuevo privado.contactos_ayuda;
  existia boolean;
begin
  perform public.solo_admin();
  if p_id is null or jsonb_typeof(p_datos) is distinct from 'object' or exists (
    select 1 from jsonb_each(p_datos) e
    where e.key <> all (array['servicio', 'canal', 'dato', 'nombre', 'horario', 'activo'])
       or jsonb_typeof(e.value) <> all (case when e.key = 'activo' then array['boolean'] else array['string', 'null'] end)) then
    raise exception 'Ese contacto no se entiende' using errcode = 'invalid_parameter_value';
  end if;
  -- De uno en uno, sin parar los pagos.
  select d.contactos_en into marca from privado.datos_cobro d where d.unica for update;
  select * into viejo from privado.contactos_ayuda c where c.id = p_id;
  existia := found;
  nuevo := jsonb_populate_record(viejo, p_datos || jsonb_build_object('id', p_id));
  nuevo.servicio := coalesce(nuevo.servicio, 'pagos');
  nuevo.dato := privado.dato_de_contacto(nuevo.canal, nuevo.dato);
  nuevo.nombre := nullif(btrim(nuevo.nombre), '');
  nuevo.horario := nullif(btrim(nuevo.horario), '');
  nuevo.activo := coalesce(nuevo.activo, true);
  nuevo.apagado_en := case when not nuevo.activo then coalesce(viejo.apagado_en, now()) end;

  -- Ya está como se pide: se cortó la respuesta y se repite, o no se cambió nada.
  if existia and to_jsonb(nuevo) = to_jsonb(viejo) then
    return public.control_contactos();
  end if;
  if marca is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;
  if nuevo.servicio <> 'pagos' then
    raise exception 'Ese servicio no existe' using errcode = 'invalid_parameter_value', detail = 'servicio';
  elsif nuevo.canal is null or nuevo.canal not in ('whatsapp', 'telegram', 'sms', 'llamada') then
    raise exception 'Elige WhatsApp, Telegram, SMS o llamada' using errcode = 'invalid_parameter_value', detail = 'canal';
  elsif nuevo.dato is null then
    raise exception '%', case when nuevo.canal = 'telegram' then 'Escribe el usuario de Telegram o su número con el código del país'
        else 'Ese número no parece bueno: 8 cifras si es de Cuba, o con el código del país' end
      using errcode = 'invalid_parameter_value', detail = 'dato';
  elsif nuevo.nombre is not null and (privado.fallo_de_texto(to_jsonb(nuevo.nombre), 2, 40, '.*') is not null
        or regexp_replace(nuevo.nombre, '[ .()+-]', '', 'g') ~ '\d{8}') then
    raise exception 'El nombre lleva entre 2 y 40 letras, sin el número' using errcode = 'invalid_parameter_value', detail = 'nombre';
  elsif nuevo.horario is not null and (privado.fallo_de_texto(to_jsonb(nuevo.horario), 2, 60, '.*') is not null or nuevo.horario ~ '\d{6}') then
    raise exception 'El horario lleva entre 2 y 60 letras, sin el número' using errcode = 'invalid_parameter_value', detail = 'horario';
  elsif exists (select 1 from privado.contactos_ayuda c
                where (c.servicio, c.canal, c.dato) = (nuevo.servicio, nuevo.canal, nuevo.dato) and c.id <> p_id) then
    raise exception 'Ese contacto ya está en la lista' using errcode = 'PT409', detail = 'ya_esta';
  elsif not existia and (select count(*) from privado.contactos_ayuda) >= 10 then
    raise exception 'Caben 10 contactos: borra antes uno' using errcode = 'PT409', detail = 'tope';
  end if;

  if existia then
    update privado.contactos_ayuda c
       set servicio = nuevo.servicio, canal = nuevo.canal, dato = nuevo.dato, nombre = nuevo.nombre, horario = nuevo.horario,
           activo = nuevo.activo, apagado_en = nuevo.apagado_en
     where c.id = p_id;
  else
    insert into privado.contactos_ayuda (id, servicio, canal, dato, nombre, horario, activo, apagado_en, orden)
    select p_id, nuevo.servicio, nuevo.canal, nuevo.dato, nuevo.nombre, nuevo.horario, nuevo.activo, nuevo.apagado_en, coalesce(max(c.orden), 0) + 1
    from privado.contactos_ayuda c;
  end if;
  perform privado.apuntar_contacto(privado.nombrar_contacto(viejo), privado.nombrar_contacto(nuevo)
    || case when nuevo.dato ~ '^\+?\d+$' and ltrim(viejo.dato, '+') <> ltrim(nuevo.dato, '+') and right(viejo.dato, 4) = right(nuevo.dato, 4)
            then ', con el número corregido' else '' end);
  return public.control_contactos();
end;
$$;
comment on function public.control_guardar_contacto is
  'Solo admin: pone, cambia, apaga o enciende un contacto de ayuda. Repetir la misma orden no hace nada. Apunta quién y avisa a los demás administradores.';

create function public.control_borrar_contacto(p_id uuid, p_cambiada_en timestamptz)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  marca timestamptz;
  viejo privado.contactos_ayuda;
begin
  perform public.solo_admin();
  select d.contactos_en into marca from privado.datos_cobro d where d.unica for update;
  select * into viejo from privado.contactos_ayuda c where c.id = p_id;
  -- Ya no está: es la misma orden repetida.
  if not found then
    return public.control_contactos();
  end if;
  if marca is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;
  delete from privado.contactos_ayuda c where c.id = p_id;
  perform privado.apuntar_contacto(privado.nombrar_contacto(viejo), null);
  return public.control_contactos();
end;
$$;
comment on function public.control_borrar_contacto is 'Solo admin: borra un contacto de ayuda. Repetir la misma orden no hace nada.';

-- p_ids: todos, activos o no, en el orden nuevo.
create function public.control_ordenar_contactos(p_cambiada_en timestamptz, p_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  marca timestamptz;
  ahora uuid[];
  antes text;
begin
  perform public.solo_admin();
  select d.contactos_en into marca from privado.datos_cobro d where d.unica for update;
  select array_agg(c.id order by c.orden, c.creado_en, c.id), string_agg(split_part(privado.nombrar_contacto(c), ',', 1), ', ' order by c.orden, c.creado_en, c.id)
    into ahora, antes
  from privado.contactos_ayuda c;
  if ahora = p_ids then
    return public.control_contactos();
  end if;
  if marca is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;
  if (select array_agg(x order by x) from unnest(ahora) x) is distinct from (select array_agg(x order by x) from unnest(p_ids) x) then
    raise exception 'Hacen falta todos los contactos, una vez cada uno' using errcode = 'invalid_parameter_value';
  end if;
  update privado.contactos_ayuda c set orden = array_position(p_ids, c.id);
  perform privado.apuntar_contacto('por orden, ' || antes, (
    select 'por orden, ' || string_agg(split_part(privado.nombrar_contacto(c), ',', 1), ', ' order by c.orden) from privado.contactos_ayuda c));
  return public.control_contactos();
end;
$$;
comment on function public.control_ordenar_contactos is 'Solo admin: cambia el orden de los contactos de ayuda. Repetir la misma orden no hace nada.';

revoke execute on function privado.whatsapp_en_uso, privado.contactos_del_conductor, privado.dato_de_contacto, privado.nombrar_contacto,
  privado.apuntar_contacto, privado.poner_whatsapp from public, anon, authenticated;
revoke execute on function public.control_contactos, public.control_guardar_contacto, public.control_borrar_contacto, public.control_ordenar_contactos
  from public, anon;
grant execute on function public.control_contactos, public.control_guardar_contacto, public.control_borrar_contacto, public.control_ordenar_contactos
  to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Días por avería: datos
-- ---------------------------------------------------------------------------------------------

create table privado.averias (
  -- Lo crea la app de control: repetir la orden no da los días otra vez.
  id              uuid primary key,
  dias            integer not null check (dias between 1 and 30),
  motivo          text not null check (char_length(motivo) between 3 and 200),
  personas        integer not null check (personas > 0),
  quien           uuid references auth.users (id) on delete set null,
  correo          text,
  dada_en         timestamptz not null default now(),
  deshecha_en     timestamptz,
  deshecha_quien  uuid references auth.users (id) on delete set null,
  deshecha_correo text
);
comment on table privado.averias is 'Cada vez que se dieron días a varios por una avería: quién, cuándo, a cuántos y por qué. Se borra a los 12 meses.';

create table privado.averias_usuarios (
  averia_id  uuid not null references privado.averias (id) on delete cascade,
  usuario_id uuid not null references public.perfiles (id) on delete cascade,
  -- Cuándo vencía y cuándo pasó a vencer.
  antes      timestamptz not null,
  despues    timestamptz not null,
  primary key (averia_id, usuario_id)
);
comment on table privado.averias_usuarios is 'A quién se le dieron esos días. Con qué se deshace está en privado.plazos.';
create index averias_usuarios_usuario on privado.averias_usuarios (usuario_id);

alter table privado.averias enable row level security;
alter table privado.averias_usuarios enable row level security;
revoke all on privado.averias, privado.averias_usuarios from public, anon, authenticated;

-- Van en la misma cuenta por orden que ya deshace los pagos.
alter table privado.plazos add column averia_id uuid references privado.averias (id);
alter table privado.plazos drop constraint plazos_hecho_check;
alter table privado.plazos add constraint plazos_hecho_check check (hecho in ('pago', 'ajustes', 'averia', 'otro'));
alter table privado.plazos add constraint plazos_averia_check check ((hecho = 'averia') = (averia_id is not null));
comment on column privado.plazos.averia_id is 'Los días que se dieron por esa avería.';
comment on table privado.plazos is
  'Lo que movió el plazo de quien ha pagado o tiene días por avería, por orden: con esto se deshacen. Se olvida a los 5 años.';
create unique index plazos_averia on privado.plazos (averia_id, usuario_id) where averia_id is not null;

-- Quien tiene días por avería también necesita que se apunte lo que venga después, aunque nunca haya pagado.
select pg_temp.cambiar('public.apuntar_plazo()',
  $v$and exists (select 1 from public.pagos g where g.usuario_id = new.usuario_id and g.estado = 'confirmado') then$v$,
  $n$and (exists (select 1 from public.pagos g where g.usuario_id = new.usuario_id and g.estado = 'confirmado')
          or exists (select 1 from privado.plazos z where z.usuario_id = new.usuario_id and z.hecho = 'averia')) then$n$);
select pg_temp.cambiar('public.apuntar_ajustes(public.ajustes, public.ajustes)',
  $v$from (select g.usuario_id, sum(g.dias)::integer as dias from public.pagos g
        where g.estado = 'confirmado' and g.usuario_id is not null group by g.usuario_id) p$v$,
  $n$from (select q.usuario_id, sum(q.dias)::integer as dias
        from (select g.usuario_id, g.dias from public.pagos g where g.estado = 'confirmado' and g.usuario_id is not null
              union all
              select z.usuario_id, 0 from privado.plazos z where z.hecho = 'averia') q group by q.usuario_id) p$n$);
-- En la ficha, por qué se movió la fecha.
select pg_temp.cambiar('public.apuntar_cambio_licencia()', '(select to_jsonb(t.nombre) from public.tarifas t where t.id = new.tarifa_id))',
  $n$(select to_jsonb(t.nombre) from public.tarifas t where t.id = new.tarifa_id)),
    ('averia', null, to_jsonb(nullif(current_setting('cobro.averia', true), '')))$n$);

-- ---------------------------------------------------------------------------------------------
-- Quitar algo del medio
-- ---------------------------------------------------------------------------------------------

-- Cómo quedaría lo que vino después de p_orden si eso no hubiera pasado: un pago o unos días por avería. No cambia nada. La primera fila es la
-- que se quita; en la última, lo que hay de más ahora en «hasta» y en lo guardado. Cada pago empieza donde habría empezado, y de lo guardado y
-- lo alargado queda lo que habría quedado.
-- p_dias: los que se quitan, si eran pagados. p_tipo: la licencia que tenía entonces; vacío = se mira en el primer pago que vino después.
create function privado.repasar_plazos(p_orden bigint, p_dias integer default 0, p_tipo public.tipo_licencia default null)
returns table (
  n_orden bigint, n_pago uuid, n_antes timestamptz, n_despues timestamptz, n_guardado interval, n_dias integer, n_tipo public.tipo_licencia,
  de_mas interval, guardado_de_mas interval
)
language plpgsql
stable
set search_path = ''
as $$
declare
  l public.licencias;
  quitado privado.plazos;
  s privado.plazos;
  -- Lo que había de más hasta ese momento.
  sobra interval;
  guardado_sobra interval := '0';
  vence timestamptz;
  vence_sin timestamptz;
  hasta_sin timestamptz;
  guardado_sin interval;
  -- Quien entró sin prueba y aún no había pagado no tiene margen.
  a_prueba boolean;
  margen_sin interval;
  margen_nuevo_sin interval;
  tipo_sin public.tipo_licencia;
begin
  select * into quitado from privado.plazos x where x.orden = p_orden;
  if not found then
    return;
  end if;
  select * into l from public.licencias x where x.usuario_id = quitado.usuario_id;
  tipo_sin := coalesce(p_tipo, (
    select g.tipo_antes from privado.plazos x join public.pagos g on g.id = x.pago_id
    where x.usuario_id = quitado.usuario_id and x.orden > p_orden and g.tipo_antes is not null order by x.orden limit 1), l.tipo);
  sobra := quitado.hasta_despues - quitado.hasta_antes;
  n_orden := p_orden;
  de_mas := sobra;
  guardado_de_mas := guardado_sobra;
  return next;

  for s in select * from privado.plazos x where x.usuario_id = quitado.usuario_id and x.orden > p_orden order by x.orden loop
    n_orden := s.orden;
    n_pago := s.pago_id;
    n_tipo := tipo_sin;
    n_dias := s.dias;
    hasta_sin := s.hasta_antes - sobra;
    guardado_sin := s.guardado - guardado_sobra;
    n_antes := hasta_sin;
    n_guardado := guardado_sin;
    vence := greatest(s.hasta_antes, s.gratis + s.guardado);
    vence_sin := greatest(hasta_sin, s.gratis + guardado_sin);
    a_prueba := l.sin_prueba and tipo_sin = 'prueba';
    margen_sin := case when a_prueba and s.gratis is null then interval '0' else s.margen end;
    de_mas := sobra;
    guardado_de_mas := guardado_sobra;
    if s.hecho = 'pago' then
      de_mas := s.hasta_despues - make_interval(days => s.dias) - case when vence_sin + margen_sin > s.en then vence_sin else s.en end;
      tipo_sin := 'suscripcion';
    elsif s.hecho = 'ajustes' then
      n_dias := s.dias - p_dias;
      -- Lo mismo que guardar_pagado() y, después, lo que control_cambiar_ajustes() hace para no acortar.
      if s.desde is not null then
        guardado_sin := least(make_interval(days => n_dias), greatest(interval '0', vence_sin - s.desde));
        guardado_de_mas := least(make_interval(days => s.dias), greatest(interval '0', vence - s.desde)) - guardado_sin;
      end if;
      vence_sin := greatest(hasta_sin, s.gratis + guardado_sin);
      margen_nuevo_sin := case when a_prueba and s.gratis_nuevo is null then interval '0' else s.margen_nuevo end;
      if s.avisado and vence_sin + margen_sin > s.en
         and greatest(hasta_sin, s.gratis_nuevo + guardado_sin) + margen_nuevo_sin < vence_sin + margen_sin then
        hasta_sin := greatest(hasta_sin, vence_sin + margen_sin - case when a_prueba then interval '0' else s.margen_nuevo end);
      end if;
      de_mas := s.hasta_despues - hasta_sin;
    else
      -- Los mismos días de más, desde que vencía o, si ya había vencido, desde ese momento.
      de_mas := greatest(vence, s.en) - greatest(vence_sin, s.en);
    end if;
    n_despues := s.hasta_despues - de_mas;
    sobra := de_mas;
    guardado_sobra := guardado_de_mas;
    return next;
  end loop;
end;
$$;

-- Igual que antes; la cuenta, arriba.
create or replace function public.quitar_dias(g public.pagos)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  l public.licencias;
  s record;
  desde_orden bigint;
  sobra interval;
  guardado_sobra interval;
begin
  select * into l from public.licencias x where x.usuario_id = g.usuario_id for update;
  if not found then
    return;
  end if;
  select x.orden into desde_orden from privado.plazos x where x.pago_id = g.id;
  if not found then
    raise exception 'No consta cómo estaba el plazo antes de este pago' using errcode = 'PT409';
  end if;
  for s in select * from privado.repasar_plazos(desde_orden, g.dias, g.tipo_antes) loop
    sobra := s.de_mas;
    guardado_sobra := s.guardado_de_mas;
    continue when s.n_orden = desde_orden;
    update public.pagos x set hasta_antes = s.n_antes, hasta_despues = s.n_despues, tipo_antes = s.n_tipo where x.id = s.n_pago;
    update privado.plazos x set hasta_antes = s.n_antes, hasta_despues = s.n_despues, guardado = s.n_guardado, dias = s.n_dias
    where x.orden = s.n_orden;
  end loop;

  delete from privado.plazos x where x.orden = desde_orden;
  perform set_config('cobro.plazo', 'si', true);
  update public.licencias x
     set hasta = greatest(x.desde + interval '1 second', x.hasta - sobra), tipo = case
           when exists (select 1 from public.pagos o where o.usuario_id = x.usuario_id and o.id <> g.id and o.estado = 'confirmado')
             then x.tipo else g.tipo_antes end,
         guardado = greatest(interval '0', x.guardado - guardado_sobra)
   where x.id = l.id;
  perform set_config('cobro.plazo', '', true);
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Dar los días
-- ---------------------------------------------------------------------------------------------

-- Una lista o un filtro de control_conductores(), nunca los dos. Un filtro vacío son todos los conductores, sin tope.
create function privado.elegidos_averia(p_dias integer, p_usuarios uuid[], p_filtros jsonb)
returns uuid[]
language plpgsql
stable
set search_path = ''
as $$
declare
  ids uuid[] := p_usuarios;
begin
  if num_nulls(p_usuarios, p_filtros) <> 1 or p_filtros ->> 'rol' <> 'conductor' or jsonb_typeof(p_filtros) <> 'object' then
    raise exception 'Hace falta una lista o un filtro de conductores' using errcode = 'invalid_parameter_value';
  end if;
  if p_dias is null or p_dias not between 1 and 30 then
    raise exception 'Entre 1 y 30 días' using errcode = 'invalid_parameter_value', detail = 'dias';
  end if;
  if (select coalesce(a.cobro_desde > now(), true) from public.ajustes a) then
    raise exception 'Ahora es gratis para todos: no hay días que reponer' using errcode = 'PT412';
  end if;
  if jsonb_strip_nulls(p_filtros) - 'rol' = '{}' then
    return array(select p.id from public.perfiles p where p.rol = 'conductor' order by p.id);
  elsif p_filtros is not null then
    ids := array(select (f ->> 'id')::uuid from jsonb_array_elements(public.control_conductores(p_filtros, 'nombre', -1) -> 'filas') f);
  end if;
  if cardinality(ids) > 1000 then
    raise exception 'Son más de 1000: elige menos o dáselos a todos' using errcode = 'invalid_parameter_value';
  end if;
  return array(select distinct x from unnest(ids) x where x is not null order by x);
end;
$$;

-- que: por qué no le toca; vacío si se le dan. Desde que vence o, si ya venció, desde hoy: como control_alargar().
create function privado.plan_averia(p_usuarios uuid[], p_dias integer)
returns table (usuario_id uuid, que text, antes timestamptz, despues timestamptz, en_pausa boolean)
language sql
stable
set search_path = ''
as $$
  select u.id,
         case when l.conductor_desde is null or p.rol is distinct from 'conductor' then 'no_conductor'
              when l.estado = 'desactivada' then l.causa
              -- Dejarle trabajar lo decide una persona, en «Por revisar».
              when s.causa = 'numero_repetido' then s.causa end,
         z.vence, greatest(z.vence, now()) + make_interval(days => p_dias), coalesce(s.causa in ('sin_pagar', 'pago_en_revision'), false)
  from unnest(p_usuarios) u(id)
  cross join public.ajustes a
  left join public.perfiles p on p.id = u.id
  left join public.licencias l on l.usuario_id = u.id
  left join lateral public.plazo_licencia(l, a) z on l.id is not null
  left join lateral public.situacion_licencia(u.id) s on true;
$$;

-- Con qué se comprueba que se aplica lo que se vio: a quién y qué día le quedaría, en Cuba.
create function privado.huella_averia(p_dias integer, p_filas privado.averias_usuarios[])
returns text
language sql
stable
set search_path = ''
as $$
  select md5(p_dias || ':' || coalesce(string_agg(f.usuario_id || ' ' || (f.despues at time zone 'America/Havana')::date, ',' order by f.usuario_id), ''))
  from unnest(p_filas) f;
$$;

create function privado.resumen_averia(p_id uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object('id', v.id, 'dias', v.dias, 'motivo', v.motivo, 'personas', v.personas,
    'dada_en', date_trunc('second', v.dada_en), 'correo', v.correo,
    'deshecha_en', date_trunc('second', v.deshecha_en), 'deshecha_correo', v.deshecha_correo))
  from privado.averias v where v.id = p_id;
$$;

-- p_fuera: falso, a quienes se les darían; verdadero, a quienes no y por qué. Los totales y la huella son siempre los mismos.
create function public.control_vista_previa_dias(
  p_dias     integer,
  p_usuarios uuid[] default null,
  p_filtros  jsonb default null,
  p_pagina   integer default 0,
  p_fuera    boolean default false
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  ids uuid[];
begin
  perform public.solo_admin();
  ids := privado.elegidos_averia(p_dias, p_usuarios, p_filtros);
  return (
    with plan as materialized (
      select * from privado.plan_averia(ids, p_dias)
    ), pagina as (
      select x.*, p.nombre, v.chapa, row_number() over (order by public.nombre_normal(p.nombre), x.usuario_id) as fila
      from plan x
      left join public.perfiles p on p.id = x.usuario_id
      left join public.vehiculos v on v.conductor_id = x.usuario_id
      where (x.que is not null) = coalesce(p_fuera, false)
      order by fila offset greatest(coalesce(p_pagina, 0), 0)::bigint * 20 limit 21
    ), cortada as (
      select g.*, row_number() over (order by g.fila) as aqui from pagina g
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'dias', p_dias,
      'huella', privado.huella_averia(p_dias, (
        select array_agg((null, x.usuario_id, x.antes, x.despues)::privado.averias_usuarios) from plan x where x.que is null)),
      'personas', (select count(*) from plan x where x.que is null),
      -- Los que ahora están en pausa por no pagar y volverían a trabajar.
      'vuelven', (select nullif(count(*), 0) from plan x where x.que is null and x.en_pausa),
      'desde', (select date_trunc('second', min(x.despues)) from plan x where x.que is null),
      'hasta', (select date_trunc('second', max(x.despues)) from plan x where x.que is null),
      'fuera', (select jsonb_object_agg(y.que, y.n) from (select x.que, count(*) as n from plan x where x.que is not null group by x.que) y),
      'mas', (select count(*) > 20 from cortada),
      'filas', (
        select coalesce(jsonb_agg(jsonb_build_object('id', x.usuario_id, 'nombre', x.nombre, 'chapa', x.chapa, 'fuera', x.que,
                 'vence', case when x.que is null then date_trunc('second', x.antes) end,
                 'quedaria', case when x.que is null then date_trunc('second', x.despues) end,
                 'en_pausa', case when x.que is null and x.en_pausa then true end) order by x.aqui), '[]')
        from cortada x where x.aqui <= 20))));
end;
$$;
comment on function public.control_vista_previa_dias is
  'Solo admin: a cuántos conductores se les darían esos días por una avería, cómo quedaría cada uno y a quién no y por qué. No cambia nada. Para darlos hace falta su huella.';

-- p_huella: la de la vista previa. Si ya no son los mismos o a alguno le quedaría otro día, no se da nada a nadie.
create function public.control_dar_dias(
  p_id       uuid,
  p_huella   text,
  p_dias     integer,
  p_motivo   text,
  p_usuarios uuid[] default null,
  p_filtros  jsonb default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
-- Si alguien tiene ocupada una licencia, falla entera y se repite: los pagos no se quedan esperando.
set lock_timeout = '5s'
as $$
declare
  el_motivo text := btrim(coalesce(p_motivo, ''));
  ids uuid[];
  filas privado.averias_usuarios[];
begin
  perform public.solo_admin();
  if p_id is null then
    raise exception 'Falta el identificador' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(el_motivo) not between 3 and 200 then
    raise exception 'El motivo debe tener entre 3 y 200 letras' using errcode = 'invalid_parameter_value', detail = 'motivo';
  end if;
  perform public.turno_de_cobro();
  -- Ya estaba: es la misma orden repetida tras un corte.
  if exists (select 1 from privado.averias v where v.id = p_id) then
    return privado.resumen_averia(p_id);
  end if;
  ids := privado.elegidos_averia(p_dias, p_usuarios, p_filtros);
  -- En orden fijo, y las cuentas antes que las licencias, como al borrar una cuenta: nadie se bloquea con nadie.
  perform 1 from public.perfiles p where p.id = any (ids) order by p.id for key share;
  perform 1 from public.licencias l where l.usuario_id = any (ids) order by l.usuario_id for update;
  select array_agg((p_id, x.usuario_id, x.antes, x.despues)::privado.averias_usuarios order by x.usuario_id) into filas
  from privado.plan_averia(ids, p_dias) x where x.que is null;
  if privado.huella_averia(p_dias, filas) is distinct from p_huella then
    raise exception 'Cambió algo desde que lo miraste: ahora serían %. Vuelve a mirarlo',
      case when cardinality(filas) = 1 then '1 persona' else coalesce(cardinality(filas), 0) || ' personas' end using errcode = 'PT409', detail = 'cambio';
  end if;
  if filas is null then
    raise exception 'No hay nadie a quien dárselos' using errcode = 'invalid_parameter_value', detail = 'nadie';
  end if;

  insert into privado.averias (id, dias, motivo, personas, quien, correo)
  values (p_id, p_dias, el_motivo, cardinality(filas), auth.uid(), auth.jwt() ->> 'email');
  insert into privado.averias_usuarios select * from unnest(filas);
  insert into privado.plazos (usuario_id, hecho, averia_id, hasta_antes, hasta_despues, dias, gratis, guardado, margen)
  select l.usuario_id, 'averia', p_id, l.hasta, f.despues, p_dias, public.fin_prueba(l, a), l.guardado, make_interval(days => a.dias_margen)
  from unnest(filas) f join public.licencias l on l.usuario_id = f.usuario_id cross join public.ajustes a;
  perform set_config('cobro.plazo', 'si', true), set_config('cobro.averia', format('+%s días: %s', p_dias, el_motivo), true);
  update public.licencias l
     set hasta = f.despues,
         -- Si ya le tocaba pagar, le sigue tocando.
         mes_decidido = case when l.mes_decidido = f.antes then f.despues else l.mes_decidido end
  from unnest(filas) f where l.usuario_id = f.usuario_id;
  perform set_config('cobro.plazo', '', true), set_config('cobro.averia', '', true);
  return privado.resumen_averia(p_id);
end;
$$;
comment on function public.control_dar_dias is
  'Solo admin: da los días por avería que se vieron en la vista previa, a todos o a nadie. Repetir la misma orden no hace nada.';

-- ---------------------------------------------------------------------------------------------
-- Deshacerlo
-- ---------------------------------------------------------------------------------------------

create type privado.vuelta_averia as (
  usuario_id uuid,
  antes      timestamptz,
  despues    timestamptz,
  para       timestamptz,
  se_pausa   boolean,
  hasta      timestamptz,
  guardado   interval
);

-- Cómo quedaría cada uno sin esos días. se_pausa: ahora trabaja y dejaría de poder.
create function privado.plan_deshacer(p_id uuid)
returns setof privado.vuelta_averia
language sql
stable
set search_path = ''
as $$
  select l.usuario_id, z.vence, n.vence, n.pausa,
         coalesce(a.cobro_desde <= now() and n.pausa <= now() and s.causa is null and not privado.trabaja_esperando(l.usuario_id)
                  and (select public.falta_dato_cobro()) is null, false),
         (m.sin).hasta, (m.sin).guardado
  from privado.plazos x
  join public.licencias l on l.usuario_id = x.usuario_id
  cross join public.ajustes a
  cross join lateral (select y.de_mas, y.guardado_de_mas from privado.repasar_plazos(x.orden) y order by y.n_orden desc limit 1) r
  cross join lateral (
    select jsonb_populate_record(l, jsonb_build_object('hasta', greatest(l.desde + interval '1 second', l.hasta - r.de_mas),
             'guardado', greatest(interval '0', l.guardado - r.guardado_de_mas))) as sin offset 0) m
  cross join lateral public.plazo_licencia(l, a) z
  cross join lateral public.plazo_licencia(m.sin, a) n
  cross join lateral public.situacion_licencia(l.usuario_id) s
  where x.averia_id = p_id;
$$;

create function privado.huella_deshacer(p_filas privado.vuelta_averia[])
returns text
language sql
stable
set search_path = ''
as $$
  select md5(coalesce(string_agg(concat_ws(' ', f.usuario_id, (f.despues at time zone 'America/Havana')::date, f.se_pausa), ',' order by f.usuario_id), ''))
  from unnest(p_filas) f;
$$;

create function public.control_vista_previa_deshacer_dias(p_id uuid, p_pagina integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  todas privado.vuelta_averia[];
begin
  perform public.solo_admin();
  if not exists (select 1 from privado.averias v where v.id = p_id) then
    raise exception 'Esos días ya no constan' using errcode = 'PT404';
  end if;
  todas := array(select x from privado.plan_deshacer(p_id) x);
  return privado.resumen_averia(p_id) || (
    with pagina as (
      select f.*, p.nombre, v.chapa, row_number() over (order by not f.se_pausa, public.nombre_normal(p.nombre), f.usuario_id) as fila
      from unnest(todas) f
      join public.perfiles p on p.id = f.usuario_id
      left join public.vehiculos v on v.conductor_id = f.usuario_id
      order by fila offset greatest(coalesce(p_pagina, 0), 0)::bigint * 20 limit 21
    ), cortada as (
      select g.*, row_number() over (order by g.fila) as aqui from pagina g
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'huella', privado.huella_deshacer(todas),
      -- Los que aún los tienen: alguna cuenta pudo borrarse.
      'quedan', cardinality(todas),
      'se_pausan', (select nullif(count(*), 0) from unnest(todas) f where f.se_pausa),
      'mas', (select count(*) > 20 from cortada),
      'filas', (
        select coalesce(jsonb_agg(jsonb_build_object('id', x.usuario_id, 'nombre', x.nombre, 'chapa', x.chapa,
                 'vence', date_trunc('second', x.antes), 'quedaria', date_trunc('second', x.despues), 'para', date_trunc('second', x.para),
                 'se_pausa', case when x.se_pausa then true end) order by x.aqui), '[]')
        from cortada x where x.aqui <= 20))));
end;
$$;
comment on function public.control_vista_previa_deshacer_dias is
  'Solo admin: cómo quedaría cada uno al quitarle esos días, primero los que quedarían en pausa. No cambia nada. Para quitarlos hace falta su huella.';

create function public.control_deshacer_dias(p_id uuid, p_huella text)
returns jsonb
language plpgsql
security definer
set search_path = ''
set lock_timeout = '5s'
as $$
declare
  v privado.averias;
  ids uuid[];
  filas privado.vuelta_averia[];
  r record;
begin
  perform public.solo_admin();
  perform public.turno_de_cobro();
  select * into v from privado.averias x where x.id = p_id;
  if not found then
    raise exception 'Esos días ya no constan' using errcode = 'PT404';
  end if;
  if v.deshecha_en is not null then
    return privado.resumen_averia(p_id);
  end if;
  ids := array(select x.usuario_id from privado.plazos x where x.averia_id = p_id);
  perform 1 from public.perfiles p where p.id = any (ids) order by p.id for key share;
  perform 1 from public.licencias l where l.usuario_id = any (ids) order by l.usuario_id for update;
  filas := array(select x from privado.plan_deshacer(p_id) x order by x.usuario_id);
  if privado.huella_deshacer(filas) is distinct from p_huella then
    raise exception 'Cambió algo desde que lo miraste: vuelve a mirarlo' using errcode = 'PT409', detail = 'cambio';
  end if;

  -- Lo que vino después, como si no se hubieran dado. Los pagos conservan todos sus días: solo cambia entre qué fechas van.
  -- Fila a fila y por su clave: en una sola orden, con las estadísticas de antes de darlos, se cruzaban todos con todos.
  for r in
    select x.orden as quitado, y.* from privado.plazos x cross join lateral privado.repasar_plazos(x.orden) y where x.averia_id = p_id
  loop
    if r.n_orden = r.quitado then
      delete from privado.plazos x where x.orden = r.quitado;
      continue;
    end if;
    if r.n_pago is not null then
      update public.pagos g set hasta_antes = r.n_antes, hasta_despues = r.n_despues
      where g.id = r.n_pago and (g.hasta_antes, g.hasta_despues) is distinct from (r.n_antes, r.n_despues);
    end if;
    update privado.plazos x set hasta_antes = r.n_antes, hasta_despues = r.n_despues, guardado = r.n_guardado where x.orden = r.n_orden;
  end loop;
  perform set_config('cobro.plazo', 'si', true), set_config('cobro.averia', format('Se quitaron %s días: %s', v.dias, v.motivo), true);
  update public.licencias l
     set hasta = f.hasta, guardado = f.guardado, mes_decidido = case when l.mes_decidido = f.antes then f.despues else l.mes_decidido end
  from unnest(filas) f where l.usuario_id = f.usuario_id;
  perform set_config('cobro.plazo', '', true), set_config('cobro.averia', '', true);
  update privado.averias x set deshecha_en = now(), deshecha_quien = auth.uid(), deshecha_correo = auth.jwt() ->> 'email' where x.id = p_id;
  return privado.resumen_averia(p_id);
end;
$$;
comment on function public.control_deshacer_dias is
  'Solo admin: quita solo los días de esa avería, como se vio en su vista previa. Los pagos y los días dados después se quedan. Repetirla no hace nada.';

create function public.control_averias()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  return (select coalesce(jsonb_agg(privado.resumen_averia(x.id) order by x.dada_en desc, x.id), '[]')
          from (select * from privado.averias order by dada_en desc, id limit 10) x);
end;
$$;
comment on function public.control_averias is 'Solo admin: las 10 últimas veces que se dieron días por avería, para poder deshacerlas.';

-- ---------------------------------------------------------------------------------------------
-- La limpieza y los permisos
-- ---------------------------------------------------------------------------------------------

select pg_temp.cambiar('public.olvidar_pagos()', 'perform public.turno_de_cobro();', $n$perform public.turno_de_cobro();
  delete from privado.contactos_ayuda c where c.apagado_en < now() - interval '90 days';
  -- Pasado el año ya no se deshace, pero esos días siguen contando al deshacer un pago.
  update privado.plazos x set hecho = 'otro', dias = null, averia_id = null
  from privado.averias v where v.id = x.averia_id and v.dada_en < now() - interval '12 months';
  delete from privado.averias v where v.dada_en < now() - interval '12 months';$n$);

revoke usage on type privado.vuelta_averia from public;
revoke execute on function privado.repasar_plazos, privado.elegidos_averia, privado.plan_averia, privado.huella_averia, privado.resumen_averia,
  privado.plan_deshacer, privado.huella_deshacer from public, anon, authenticated;
revoke execute on function public.control_vista_previa_dias, public.control_dar_dias, public.control_vista_previa_deshacer_dias,
  public.control_deshacer_dias, public.control_averias from public, anon;
grant execute on function public.control_vista_previa_dias, public.control_dar_dias, public.control_vista_previa_deshacer_dias,
  public.control_deshacer_dias, public.control_averias to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
