-- Invitar, la base (8D1): el código, apuntarse con él, contar los viajes, los estados y lo dudoso en «Por revisar».
-- Reglas: docs/17-ola-8.md, «3 · Referidos». Los premios, los días y el descuento van en la 8D2: aquí solo queda apuntado quién cuenta y
-- desde cuándo (estado «cuenta» y contado_en). Un solo sitio lo decide: privado.dar_por_contado().
--
-- Sigue sin desde_version, y por tanto no se puede encender: ninguna app lo entiende todavía.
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
-- Tablas
-- ---------------------------------------------------------------------------------------------

-- Se dicta y se escribe a mano: sin letras ni cifras que se confundan al verlas o al decirlas, y sin vocales para que no salgan palabras.
create table privado.codigos_invitar (
  usuario_id uuid primary key references public.perfiles (id) on delete cascade,
  codigo     text not null unique check (codigo ~ '^[CFHJKMPRTWXY34679]{6}$'),
  creado_en  timestamptz not null default now()
);
comment on table privado.codigos_invitar is 'El código de cada uno para invitar. Se crea la primera vez que abre «Invitar» y no cambia.';

create table privado.codigos_probados (
  usuario_id uuid primary key references public.perfiles (id) on delete cascade,
  momentos   timestamptz[] not null
);
comment on table privado.codigos_probados is 'Cuándo probó cada uno un código, del último día: hay un tope.';

create table public.referidos (
  id          uuid primary key default gen_random_uuid(),
  invita_id   uuid references public.perfiles (id) on delete set null,
  invitado_id uuid unique references public.perfiles (id) on delete set null,
  clase       text not null check (clase in ('conductor', 'cliente')),
  estado      text not null default 'apuntado' check (estado in ('apuntado', 'por_revisar', 'cuenta', 'no_cuenta')),
  causa       text check (causa in ('no_valido', 'anulado')),
  dudas       text[] not null default '{}' check (dudas <@ array['telefono', 'aparato', 'chapa', 'viajes']),
  viajes      integer not null default 0,
  viajes_meta integer not null check (viajes_meta > 0),
  puesto_en   timestamptz not null default now(),
  hasta       timestamptz not null,
  contado_en  timestamptz,
  cambiada_en timestamptz not null default clock_timestamp(),
  anulado_por text,
  motivo      text check (char_length(motivo) between 1 and 300),
  check (invita_id <> invitado_id),
  check (hasta > puesto_en),
  check ((estado = 'no_cuenta') = (causa is not null)),
  check (estado <> 'cuenta' or contado_en is not null),
  check (coalesce(causa = 'anulado', false) = (motivo is not null))
);
comment on table public.referidos is 'Quién invitó a quién y cómo va. Nadie la lee directamente. Al borrar una cuenta queda la fila, sin esa persona.';
comment on column public.referidos.clase is 'Qué era el invitado al apuntarse: dice qué viajes suma. Los negocios (8F2) añadirán la suya.';
comment on column public.referidos.estado is 'Lo guardado. El que se ve, con el plazo acabado o la cuenta borrada, es privado.estado_referido().';
comment on column public.referidos.dudas is 'Qué hay que mirar, si al llegar a sus viajes quedó por revisar.';
comment on column public.referidos.viajes is 'Los que lleva. Contador propio: borrar viajes o cuentas de clientes no lo baja.';
comment on column public.referidos.viajes_meta is 'Lo que valía «ref_viajes» al apuntarse, como hasta con «ref_plazo»: cambiar los ajustes no los toca.';
comment on column public.referidos.contado_en is 'Cuándo empezó a contar. Se queda aunque después se anule.';
comment on column public.referidos.cambiada_en is 'El último cambio de estado. Sumar un viaje no la mueve.';
comment on column public.referidos.anulado_por is 'El correo del administrador que lo anuló.';
create index referidos_invita_idx on public.referidos (invita_id, puesto_en desc, id desc);

alter table privado.codigos_invitar enable row level security;
alter table privado.codigos_probados enable row level security;
alter table public.referidos enable row level security;
revoke all on privado.codigos_invitar, privado.codigos_probados, public.referidos from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Piezas internas
-- ---------------------------------------------------------------------------------------------

create function privado.primer_nombre(p_nombre text)
returns text
language sql
immutable
set search_path = ''
as $$
  select left(split_part(btrim(p_nombre), ' ', 1), 30);
$$;

-- Por qué no cuenta. Vacía si cuenta o aún puede contar.
create function privado.causa_referido(p_ref public.referidos)
returns text
language sql
stable
set search_path = ''
as $$
  select case
    when p_ref.causa is not null then p_ref.causa
    when p_ref.estado = 'cuenta' then null
    when p_ref.invitado_id is null then 'cuenta_borrada'
    when p_ref.estado = 'apuntado' and p_ref.hasta < now() then 'plazo'
  end;
$$;

create function privado.estado_referido(p_ref public.referidos)
returns text
language sql
stable
set search_path = ''
as $$
  select case when privado.causa_referido(p_ref) is null then p_ref.estado else 'no_cuenta' end;
$$;

-- Desde cuándo es nuevo: un conductor, desde la primera vez que entró como tal.
create function privado.alta_para_invitar(p_usuario uuid)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select case when p.rol = 'conductor' then coalesce(l.conductor_desde, p.registrado_en) else p.registrado_en end
  from public.perfiles p left join public.licencias l on l.usuario_id = p.id
  where p.id = p_usuario;
$$;

-- Hasta cuándo puede poner un código. Vale el mayor plazo que haya habido desde que se registró: acortarlo no le quita días a nadie.
-- Con 0 días, solo al registrarse: una hora.
create function privado.codigo_hasta(p_usuario uuid)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select a.en + greatest(interval '1 hour', make_interval(days => greatest(
    (privado.valores_funcion('referidos') ->> 'ref_dias_codigo')::integer,
    (select max((c.antes #>> '{}')::integer) from public.funciones_cambios c
     where c.funcion = 'referidos' and c.clave = 'ref_dias_codigo' and c.en > a.en))))
  from (select privado.alta_para_invitar(p_usuario) as en) a;
$$;

-- Los conductores; los clientes, con «ref_clientes» o si ya se apuntaron.
create function privado.puede_invitar(p_usuario uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
           select 1 from public.perfiles p
           where p.id = p_usuario and (p.rol = 'conductor' or (privado.valores_funcion('referidos') ->> 'ref_clientes')::boolean))
      or exists (select 1 from public.referidos r where r.invitado_id = p_usuario);
$$;

create function privado.codigo_de(p_usuario uuid)
returns text
language plpgsql
set search_path = ''
as $$
declare
  letras constant text := 'CFHJKMPRTWXY34679';
  azar bytea;
  el_codigo text;
begin
  loop
    select c.codigo into el_codigo from privado.codigos_invitar c where c.usuario_id = p_usuario;
    if found then
      return el_codigo;
    end if;
    -- gen_random_uuid() y no random(): no se puede adivinar el siguiente a partir de los anteriores.
    azar := decode(replace(gen_random_uuid()::text, '-', ''), 'hex');
    insert into privado.codigos_invitar (usuario_id, codigo)
    select p_usuario, string_agg(substr(letras, 1 + get_byte(azar, n) % length(letras), 1), '') from generate_series(0, 5) n
    on conflict do nothing;
  end loop;
end;
$$;

-- Quién le invitó y cuánto le falta. Vacía si nadie.
create function privado.mi_invitacion(p_usuario uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'estado', x.estado, 'causa', x.causa, 'nombre', x.nombre, 'viajes', x.viajes_meta,
    'faltan', case when x.estado = 'apuntado' then x.viajes_meta - x.viajes end,
    'hasta', case when x.estado = 'apuntado' then date_trunc('second', x.hasta) end))
  from (
    select r.viajes, r.viajes_meta, r.hasta, privado.estado_referido(r) as estado, privado.causa_referido(r) as causa,
           privado.primer_nombre(p.nombre) as nombre
    from public.referidos r left join public.perfiles p on p.id = r.invita_id
    where r.invitado_id = p_usuario) x;
$$;

-- ---------------------------------------------------------------------------------------------
-- El invitado: poner el código y quitarlo
-- ---------------------------------------------------------------------------------------------

-- El código que no existe no es un error: si lo fuera, se desharía el intento apuntado.
create function public.poner_codigo(p_codigo text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  tope constant integer := 10;
  yo uuid := auth.uid();
  el_codigo text := upper(regexp_replace(coalesce(p_codigo, ''), '[^A-Za-z0-9]', '', 'g'));
  ajustes jsonb := privado.valores_funcion('referidos');
  el_rol public.rol_usuario;
  mio public.referidos;
  invita uuid;
  gastados integer;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  -- De uno en uno por persona.
  select p.rol into el_rol from public.perfiles p where p.id = yo for no key update;

  select * into mio from public.referidos r where r.invitado_id = yo;
  if found then
    -- Repetir el mismo contesta igual, aunque la acaben de apagar.
    if exists (select 1 from privado.codigos_invitar c where c.usuario_id = mio.invita_id and c.codigo = el_codigo) then
      return privado.mi_invitacion(yo);
    end if;
    raise exception 'Ya pusiste un código: quítalo antes de poner otro' using errcode = 'PT409', detail = 'ya_tienes';
  end if;

  perform privado.exigir_funcion('referidos');
  if not privado.puede_invitar(yo) then
    raise exception 'Los códigos son para los conductores' using errcode = 'check_violation', detail = 'rol';
  end if;
  if (privado.codigo_hasta(yo) > now()) is not true then
    raise exception 'Ya pasó el tiempo para poner un código' using errcode = 'PT409', detail = 'tarde';
  end if;

  insert into privado.codigos_probados as c (usuario_id, momentos) values (yo, array[now()])
  on conflict (usuario_id) do update
    set momentos = array(select m from unnest(c.momentos) m where m > now() - interval '1 day') || now()
    where (select count(*) from unnest(c.momentos) m where m > now() - interval '1 day') < tope
  returning cardinality(c.momentos) into gastados;
  if gastados is null then
    raise exception 'Has probado muchos códigos: vuelve a intentarlo mañana' using errcode = 'PT409', detail = 'muchos';
  end if;

  select c.usuario_id into invita from privado.codigos_invitar c where c.codigo = el_codigo;
  if invita is null then
    return jsonb_build_object('estado', 'no_existe', 'quedan', tope - gastados);
  elsif invita = yo then
    raise exception 'Ese código es el tuyo: pon el de quien te invitó' using errcode = 'check_violation', detail = 'propio';
  elsif (privado.alta_para_invitar(invita) < privado.alta_para_invitar(yo)) is not true then
    raise exception 'Ese código es de alguien que se apuntó después que tú' using errcode = 'PT409', detail = 'despues';
  end if;

  insert into public.referidos (invita_id, invitado_id, clase, viajes_meta, hasta)
  values (invita, yo, el_rol::text, (ajustes ->> 'ref_viajes')::integer, now() + make_interval(days => (ajustes ->> 'ref_plazo')::integer));
  return privado.mi_invitacion(yo);
end;
$$;
comment on function public.poner_codigo is
  'Se apunta con el código de quien le invitó, sin distinguir mayúsculas ni espacios. Devuelve {estado, nombre, viajes, faltan, hasta}, o {estado: "no_existe", quedan}. Repetir el mismo no duplica. 10 intentos al día.';

create function public.quitar_codigo()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  mio public.referidos;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  -- Si a la vez se está contando su último viaje, espera y ve cómo quedó.
  select * into mio from public.referidos r where r.invitado_id = yo for update;
  if not found then
    return;
  end if;
  if privado.estado_referido(mio) <> 'apuntado' then
    raise exception using errcode = 'PT409', detail = privado.estado_referido(mio), message = case privado.estado_referido(mio)
      when 'cuenta' then 'Ya cuenta para quien te invitó: no se puede quitar'
      when 'por_revisar' then 'Lo estamos revisando: ahora no se puede quitar'
      else 'Ese código ya no cuenta: no hace falta quitarlo' end;
  end if;
  delete from public.referidos r where r.id = mio.id;
end;
$$;
comment on function public.quitar_codigo is
  'Quita el código que puso, mientras no cuente. Sin código no hace nada. Si pone otro, empieza de cero. Vale también con la función apagada.';

-- ---------------------------------------------------------------------------------------------
-- Quien invita: su código y su gente
-- ---------------------------------------------------------------------------------------------

-- De 20 en 20, lo último primero. p_tras: el «tras» de la respuesta anterior, tal cual; en esas solo salen las filas.
-- De cada invitado, primer nombre y estado: nada más.
create function public.mis_referidos(p_tras jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  primero jsonb := '{}';
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  perform privado.exigir_funcion('referidos');
  if not privado.puede_invitar(yo) then
    raise exception 'Invitar es para los conductores' using errcode = 'check_violation', detail = 'rol';
  end if;
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is null then
    primero := jsonb_build_object(
      'codigo', privado.codigo_de(yo),
      'cuentan', (select count(*) from public.referidos r where r.invita_id = yo and r.estado = 'cuenta'),
      'me_invito', privado.mi_invitacion(yo),
      'poner_hasta', case when privado.codigo_hasta(yo) > now() and not exists (select 1 from public.referidos r where r.invitado_id = yo)
                       then date_trunc('second', privado.codigo_hasta(yo)) end);
  elsif num_nulls(p_tras ->> 'puesto_en', p_tras ->> 'id') > 0 then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;
  return (
    with pagina as materialized (
      select r.id, r.puesto_en, r.viajes, r.viajes_meta, privado.primer_nombre(p.nombre) as nombre,
             privado.estado_referido(r) as estado, privado.causa_referido(r) as causa,
             row_number() over (order by r.puesto_en desc, r.id desc) as fila
      from public.referidos r left join public.perfiles p on p.id = r.invitado_id
      where r.invita_id = yo
        and (p_tras is null or (r.puesto_en, r.id) < ((p_tras ->> 'puesto_en')::timestamptz, (p_tras ->> 'id')::uuid))
      order by r.puesto_en desc, r.id desc limit 21
    )
    select jsonb_strip_nulls(primero || jsonb_build_object(
      'filas', coalesce(jsonb_agg(jsonb_build_object('nombre', z.nombre, 'estado', z.estado, 'causa', z.causa,
          'faltan', case when z.estado = 'apuntado' and z.viajes > 0 then z.viajes_meta - z.viajes end) order by z.fila)
        filter (where z.fila <= 20), '[]'),
      'tras', case when count(*) > 20 then (select jsonb_build_object('puesto_en', u.puesto_en, 'id', u.id) from pagina u where u.fila = 20) end))
    from pagina z);
end;
$$;
comment on function public.mis_referidos is
  'El código propio, cuántos cuentan, quién me invitó, hasta cuándo puedo poner un código y mis invitados, de 20 en 20: primer nombre, estado (apuntado, por_revisar, cuenta o no_cuenta, con su causa) y cuántos viajes le faltan si ya hizo alguno.';

-- ---------------------------------------------------------------------------------------------
-- Contar
-- ---------------------------------------------------------------------------------------------

-- El único sitio donde un invitado empieza a contar. Lo que se gane (8D2) se cuelga de aquí.
create function privado.dar_por_contado(p_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  ref public.referidos;
  faltan integer;
begin
  update public.referidos r set estado = 'cuenta', contado_en = now(), cambiada_en = clock_timestamp() where r.id = p_id returning * into ref;
  if privado.funcion_vale(ref.invita_id, 'referidos') then
    faltan := (privado.valores_funcion('referidos') ->> 'ref_meta')::integer
      - (select count(*) from public.referidos r where r.invita_id = ref.invita_id and r.estado = 'cuenta');
    insert into privado.novedades (usuario_id, app, tipo, texto)
    select ref.invita_id, 'viajes', 'referidos', coalesce(nullif(privado.primer_nombre(p.nombre), ''), 'Tu invitado') || ' ya cuenta.'
      || case when faltan = 1 then ' Te falta 1.' when faltan > 1 then ' Te faltan ' || faltan || '.' else '' end
    from public.perfiles p where p.id = ref.invitado_id;
  end if;
end;
$$;

-- Lo que tiene que mirar una persona antes de que cuente. Vacío = nada.
create function privado.dudas_referido(p_ref public.referidos)
returns text[]
language sql
stable
set search_path = ''
as $$
  with viajes as materialized (
    select case when p_ref.clase = 'conductor' then s.cliente_id else s.conductor_id end as otro, s.creada_en, s.cerrada_en
    from public.solicitudes s
    where (p_ref.clase = 'conductor' and s.conductor_id = p_ref.invitado_id or p_ref.clase = 'cliente' and s.cliente_id = p_ref.invitado_id)
      and s.estado = 'completada' and s.cerrada_en >= p_ref.puesto_en
  ),
  gente as materialized (
    select p_ref.invita_id as id union select p_ref.invitado_id union select v.otro from viajes v
  ),
  avisos as materialized (
    select v.tipo from public.revisiones v
    where v.usuario_id = p_ref.invitado_id and coalesce(v.decision, 'sin_prueba') not in ('dar_prueba', 'comprobado')
  )
  select array_remove(array[
    case when exists (select 1 from avisos a where a.tipo in ('telefono_repetido', 'telefono_sin_comprobar'))
           -- Los teléfonos de los clientes no se apuntan al entrar: se miran aquí.
           or p_ref.clase = 'cliente' and not exists (
             select 1 from public.perfiles p
             where p.id = p_ref.invitado_id and public.telefono_normal(p.telefono) <> ''
               and not exists (select 1 from public.telefonos_usados t
                 where t.resumen = public.resumen(public.telefono_normal(p.telefono)) and coalesce(t.comprobado_por, t.usuario_id) is distinct from p.id)
               and not exists (select 1 from public.referidos o join public.perfiles q on q.id = o.invitado_id
                 where o.invita_id = p_ref.invita_id and q.id <> p.id and public.telefono_normal(q.telefono) = public.telefono_normal(p.telefono)))
         then 'telefono' end,
    case when exists (select 1 from avisos a where a.tipo = 'instalacion_repetida')
           or exists (select 1 from public.dispositivos d join gente g on g.id = d.usuario_id
                      group by d.instalacion_id having count(distinct d.usuario_id) > 1)
         then 'aparato' end,
    case when exists (select 1 from public.vehiculos a join public.vehiculos b on public.chapa_normal(a.chapa) = public.chapa_normal(b.chapa)
                      where a.conductor_id = p_ref.invita_id and b.conductor_id = p_ref.invitado_id and public.chapa_normal(a.chapa) <> '')
         then 'chapa' end,
    case when (select coalesce(bool_or(v.otro = p_ref.invita_id), false)
                 or count(distinct v.otro) < least(3, (p_ref.viajes_meta + 1) / 2)
                 or max(v.cerrada_en) - min(v.creada_en) < p_ref.viajes_meta * interval '5 minutes' from viajes v)
         then 'viajes' end], null);
$$;

-- Al terminar un viaje o entregar un domicilio, sin tocar terminar_viaje() ni entregar(). A quien no está apuntado le cuesta mirar un índice.
-- No mira si la función está encendida: apagarla no corta a los apuntados.
create function privado.contar_para_referido() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  ref public.referidos;
  las_dudas text[];
  momento timestamptz := now();
begin
  if new.es_domicilio then
    -- Cuándo se entregó, aunque se supiera después.
    momento := coalesce((select d.entregado_en from public.domicilios d where d.solicitud_id = new.id), momento);
  end if;
  for ref in
    select * from public.referidos r
    where (r.invitado_id = new.conductor_id and r.clase = 'conductor' or r.invitado_id = new.cliente_id and r.clase = 'cliente')
      and r.estado = 'apuntado' and momento between r.puesto_en and r.hasta
    order by r.id for update
  loop
    update public.referidos r set viajes = r.viajes + 1 where r.id = ref.id;
    if ref.viajes + 1 >= ref.viajes_meta then
      las_dudas := privado.dudas_referido(ref);
      if las_dudas = '{}' then
        perform privado.dar_por_contado(ref.id);
      else
        update public.referidos r set estado = 'por_revisar', dudas = las_dudas, cambiada_en = clock_timestamp() where r.id = ref.id;
        insert into public.revisiones (usuario_id, tipo, resumen) values (ref.invitado_id, 'referido_dudoso', public.resumen(ref.id::text));
      end if;
    end if;
  end loop;
  return null;
end;
$$;

create trigger solicitudes_contar_referido
after update of estado on public.solicitudes
for each row when (old.estado = 'asignada' and new.estado = 'completada')
execute function privado.contar_para_referido();

-- ---------------------------------------------------------------------------------------------
-- «Por revisar»: el tipo nuevo
-- ---------------------------------------------------------------------------------------------

alter table public.revisiones
  drop constraint revisiones_tipo_check,
  add constraint revisiones_tipo_check
    check (tipo in ('telefono_repetido', 'instalacion_repetida', 'chapa_repetida', 'telefono_sin_comprobar', 'referido_dudoso')),
  drop constraint revisiones_decision_check,
  -- «cuenta» y «no_cuenta», solo de un referido.
  add constraint revisiones_decision_check
    check (decision in ('dar_prueba', 'sin_prueba', 'visto', 'comprobado', 'cuenta', 'no_cuenta')
      and (tipo = 'referido_dudoso') = (decision in ('cuenta', 'no_cuenta')));

-- No tiene nada que ver con la cuenta del invitado: ni su licencia ni sus días gratis lo miran, y decidir una cosa no cierra la otra.
select pg_temp.cambiar('public.situacion_licencia(uuid)', $v$r.tipo <> 'chapa_repetida'$v$, $n$r.tipo not in ('chapa_repetida', 'referido_dudoso')$n$);
select pg_temp.cambiar('privado.dar_por_comprobado(uuid, text)', $v$r.tipo <> 'chapa_repetida'$v$, $n$r.tipo not in ('chapa_repetida', 'referido_dudoso')$n$);

create function privado.decidir_referido(p_rev public.revisiones, p_decision text, p_nota text)
returns void
language plpgsql
set search_path = ''
as $$
declare
  el_id uuid;
begin
  if (p_decision in ('cuenta', 'no_cuenta')) is not true then
    raise exception 'Esa decisión no vale aquí' using errcode = 'invalid_parameter_value';
  end if;
  if p_rev.resuelta_en is not null then
    if p_rev.decision = p_decision then
      return;
    end if;
    raise exception 'Ya se decidió otra cosa: actualiza la lista' using errcode = 'PT409';
  end if;
  update public.revisiones r
     set resuelta_en = now(), resuelta_por = auth.uid(), correo = auth.jwt() ->> 'email', decision = p_decision, nota = nullif(btrim(p_nota), '')
   where r.id = p_rev.id;
  select r.id into el_id from public.referidos r where r.invitado_id = p_rev.usuario_id and r.estado = 'por_revisar' for update;
  if p_decision = 'cuenta' then
    perform privado.dar_por_contado(el_id);
  else
    update public.referidos r set estado = 'no_cuenta', causa = 'no_valido', cambiada_en = clock_timestamp() where r.id = el_id;
  end if;
end;
$$;

select pg_temp.cambiar('public.control_resolver_revision(uuid, text, text)', $v$  if (case when rev.tipo = 'chapa_repetida' then p_decision = 'visto'$v$,
  $n$  if rev.tipo = 'referido_dudoso' then
    perform privado.decidir_referido(rev, p_decision, p_nota);
    return;
  end if;
  if (case when rev.tipo = 'chapa_repetida' then p_decision = 'visto'$n$);
select pg_temp.cambiar('public.control_resolver_revision(uuid, text, text)', $v$r.usuario_id = rev.usuario_id and r.tipo <> 'chapa_repetida'$v$,
  $n$r.usuario_id = rev.usuario_id and r.tipo not in ('chapa_repetida', 'referido_dudoso')$n$);
comment on function public.control_resolver_revision is
  'Solo admin: decide algo de «Por revisar»: «dar_prueba» o «sin_prueba», «visto» en una chapa, y «cuenta» o «no_cuenta» en un referido. Repetirla no cambia nada.';

-- La app de control instalada enseñaría un tipo que no conoce como otra cuenta repetida, con los botones de los días gratis. Por eso no le
-- llega: ni en sus listas, ni en sus cuentas, ni en la ficha. La nueva lo pide con p_referidos.
select pg_temp.cambiar('public.control_por_revisar(integer, integer)', 'where r.resuelta_en is null',
  $n$where r.resuelta_en is null and r.tipo <> 'referido_dudoso'$n$);
select pg_temp.cambiar('public.control_resumen()', $v$from public.revisiones r where r.resuelta_en is null),$v$,
  $n$from public.revisiones r where r.resuelta_en is null and r.tipo <> 'referido_dudoso'),
      'referidos_por_decidir', nullif((select count(*) from public.revisiones r where r.resuelta_en is null and r.tipo = 'referido_dudoso'), 0),$n$);
select pg_temp.cambiar('public.control_ficha(uuid)', 'from public.revisiones x where x.usuario_id = p.id',
  $n$from public.revisiones x where x.usuario_id = p.id and x.tipo <> 'referido_dudoso'$n$);

-- Como en 20261229070000, y con p_referidos también los invitados dudosos, uno por caso.
drop function privado.casos_por_decidir();
create function privado.casos_por_decidir(p_referidos boolean default false)
returns table (id uuid, creada_en timestamptz, tipos text[], usuario_id uuid, chapa text, gente uuid[])
language sql
stable
set search_path = ''
as $$
  with pendientes as materialized (
    select r.id, r.creada_en, r.tipo, r.usuario_id, privado.chapa_de_revision(r) as la_chapa
    from public.revisiones r where r.resuelta_en is null
  ),
  chapas as materialized (
    select x.*, privado.con_la_chapa(x.la_chapa) as gente
    from (select (array_agg(p.id order by p.creada_en, p.id))[1] as id, min(p.creada_en) as creada_en, p.la_chapa
          from pendientes p where p.la_chapa is not null group by p.la_chapa) x
  )
  select c.id, c.creada_en, array['chapa_repetida'], null::uuid, c.la_chapa, c.gente from chapas c where cardinality(c.gente) > 1
  union all
  select (array_agg(p.id order by p.creada_en, p.id))[1], min(p.creada_en), array_agg(p.tipo order by p.tipo), p.usuario_id, null, null
  from pendientes p where p.tipo not in ('chapa_repetida', 'referido_dudoso') group by p.usuario_id
  union all
  select p.id, p.creada_en, array[p.tipo], p.usuario_id, null, array_remove(array[r.invita_id], null)
  from pendientes p join public.referidos r on r.invitado_id = p.usuario_id
  where p_referidos and p.tipo = 'referido_dudoso';
$$;

select pg_temp.cambiar('privado.caso_para_control(uuid, timestamptz, text[], uuid, text, uuid[])', $v$'cuantas', (select count(*) from gente),$v$,
  $n$'cuantas', (select count(*) from gente),
    'referido', case when 'referido_dudoso' = any (p_tipos) then (
      select jsonb_build_object('id', r.id, 'invita', r.invita_id, 'dudas', to_jsonb(r.dudas), 'viajes', r.viajes, 'puesto_en', date_trunc('second', r.puesto_en))
      from public.referidos r where r.invitado_id = p_usuario) end,$n$);

-- Una sola función: con dos, la API no sabría a cuál llama la app de control instalada, que solo manda p_tras o nada.
drop function public.control_cuentas_por_decidir(jsonb);
create function public.control_cuentas_por_decidir(p_tras jsonb default null, p_referidos boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and num_nulls(p_tras ->> 'creada_en', p_tras ->> 'id') > 0 then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;
  return (
    with pagina as materialized (
      select c.*, row_number() over (order by c.creada_en, c.id) as fila
      from privado.casos_por_decidir(coalesce(p_referidos, false)) c
      where p_tras is null or (c.creada_en, c.id) > ((p_tras ->> 'creada_en')::timestamptz, (p_tras ->> 'id')::uuid)
      order by c.creada_en, c.id limit 31
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'filas', coalesce(jsonb_agg(privado.caso_para_control(z.id, z.creada_en, z.tipos, z.usuario_id, z.chapa, z.gente) order by z.fila)
                          filter (where z.fila <= 30), '[]'),
      'tras', case when count(*) > 30 then (select jsonb_build_object('creada_en', u.creada_en, 'id', u.id) from pagina u where u.fila = 30) end))
    from pagina z);
end;
$$;
comment on function public.control_cuentas_por_decidir is
  'Solo admin: las cuentas repetidas o sin comprobar, una vez por caso y con todas las personas de cada uno; con p_referidos, también los invitados dudosos («referido_dudoso»: el invitado, quien le invitó y en «referido» qué mirar). Cuántos hay: control_resumen().';

-- ---------------------------------------------------------------------------------------------
-- Control: quién invitó a quién
-- ---------------------------------------------------------------------------------------------

-- Sin filtros, los que han invitado, quien más cuentan primero. Con {"invita": id}, los invitados de esa persona, y con «estado» solo esos.
-- De 20 en 20; p_tras, el «tras» de la respuesta anterior, tal cual.
create function public.control_referidos(p_filtros jsonb default '{}', p_tras jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  f jsonb := coalesce(nullif(p_filtros, 'null'), '{}');
  quien uuid;
begin
  perform public.solo_admin();
  if jsonb_typeof(f) <> 'object' or exists (select 1 from jsonb_object_keys(f) k where k not in ('invita', 'estado'))
     or f ? 'estado' and (not f ? 'invita' or f ->> 'estado' not in ('apuntado', 'por_revisar', 'cuenta', 'no_cuenta')) then
    raise exception 'Ese filtro no existe' using errcode = 'invalid_parameter_value';
  end if;
  quien := (f ->> 'invita')::uuid;
  if jsonb_typeof(p_tras) = 'null' then
    p_tras := null;
  end if;
  if p_tras is not null and num_nulls(p_tras ->> case when quien is null then 'cuentan' else 'puesto_en' end, p_tras ->> 'id') > 0 then
    raise exception 'Eso no es de una página anterior' using errcode = 'invalid_parameter_value';
  end if;

  if quien is null then
    return (
      with gente as materialized (
        select r.invita_id as id, count(*) filter (where r.estado = 'cuenta') as cuentan, count(*) as todos
        from public.referidos r where r.invita_id is not null group by r.invita_id
      ),
      pagina as materialized (
        select g.*, row_number() over (order by g.cuentan desc, g.id desc) as fila from gente g
        where p_tras is null or (g.cuentan, g.id) < ((p_tras ->> 'cuentan')::bigint, (p_tras ->> 'id')::uuid)
        order by g.cuentan desc, g.id desc limit 21
      )
      select jsonb_strip_nulls(jsonb_build_object(
        'cuantos', (select count(*) from gente),
        'filas', coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'nombre', p.nombre, 'telefono', p.telefono, 'cuentan', z.cuentan, 'todos', z.todos)
          order by z.fila) filter (where z.fila <= 20), '[]'),
        'tras', case when count(*) > 20 then (select jsonb_build_object('cuentan', u.cuentan, 'id', u.id) from pagina u where u.fila = 20) end))
      from pagina z join public.perfiles p on p.id = z.id);
  end if;

  if not exists (select 1 from public.perfiles p where p.id = quien) then
    raise exception 'Esa cuenta ya no existe' using errcode = 'PT404';
  end if;
  return (
    with suyos as materialized (
      select r.*, privado.estado_referido(r) as se_ve, privado.causa_referido(r) as por_que from public.referidos r where r.invita_id = quien
    ),
    pagina as materialized (
      select s.*, row_number() over (order by s.puesto_en desc, s.id desc) as fila from suyos s
      where (not f ? 'estado' or s.se_ve = f ->> 'estado')
        and (p_tras is null or (s.puesto_en, s.id) < ((p_tras ->> 'puesto_en')::timestamptz, (p_tras ->> 'id')::uuid))
      order by s.puesto_en desc, s.id desc limit 21
    )
    select jsonb_strip_nulls(jsonb_build_object(
      'invita', (select jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono, 'codigo', c.codigo)
                 from public.perfiles p left join privado.codigos_invitar c on c.usuario_id = p.id where p.id = quien),
      'cuantos', (select jsonb_build_object('todos', count(*), 'cuenta', count(*) filter (where s.se_ve = 'cuenta'),
                    'apuntado', count(*) filter (where s.se_ve = 'apuntado'), 'por_revisar', count(*) filter (where s.se_ve = 'por_revisar'),
                    'no_cuenta', count(*) filter (where s.se_ve = 'no_cuenta')) from suyos s),
      'filas', coalesce(jsonb_agg(jsonb_build_object(
          'id', z.id, 'clase', z.clase, 'estado', z.se_ve, 'causa', z.por_que, 'viajes', z.viajes, 'viajes_meta', z.viajes_meta,
          'dudas', case when z.dudas <> '{}' then to_jsonb(z.dudas) end,
          'puesto_en', date_trunc('second', z.puesto_en), 'hasta', date_trunc('second', z.hasta), 'contado_en', date_trunc('second', z.contado_en),
          'cambiada_en', z.cambiada_en,
          'invitado', case when p.id is not null then jsonb_build_object('id', p.id, 'nombre', p.nombre, 'telefono', p.telefono) end,
          'revision', case when z.se_ve = 'por_revisar' then (
            select v.id from public.revisiones v where v.usuario_id = z.invitado_id and v.tipo = 'referido_dudoso' and v.resuelta_en is null) end,
          'anulado', case when z.causa = 'anulado' then
            jsonb_build_object('en', date_trunc('second', z.cambiada_en), 'por', z.anulado_por, 'motivo', z.motivo) end)
        order by z.fila) filter (where z.fila <= 20), '[]'),
      'tras', case when count(*) > 20 then (select jsonb_build_object('puesto_en', u.puesto_en, 'id', u.id) from pagina u where u.fila = 20) end))
    from pagina z left join public.perfiles p on p.id = z.invitado_id);
end;
$$;
comment on function public.control_referidos is
  'Solo admin: quién ha invitado y cuántos le cuentan; con {"invita": id}, sus invitados con su estado, cuántos hay de cada uno y lo que hace falta para decidir o anular.';

-- p_cambiada_en: la que traía control_referidos(), tal cual.
create function public.control_anular_referido(p_id uuid, p_cambiada_en timestamptz, p_motivo text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  ref public.referidos;
  el_motivo text := btrim(p_motivo);
begin
  perform public.solo_admin();
  if (char_length(el_motivo) between 1 and 300) is not true then
    raise exception 'Falta el motivo, hasta 300 letras' using errcode = 'invalid_parameter_value', detail = 'motivo';
  end if;
  -- El mismo turno que control_resolver_revision(): anular y decidir a la vez, de uno en uno.
  perform public.turno_de_cobro();
  select * into ref from public.referidos r where r.id = p_id for update;
  if not found then
    raise exception 'Ese invitado ya no está: quitó el código' using errcode = 'PT404';
  end if;
  if ref.causa = 'anulado' then
    return;
  end if;
  if ref.cambiada_en is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;
  update public.referidos r
     set estado = 'no_cuenta', causa = 'anulado', motivo = el_motivo, anulado_por = auth.jwt() ->> 'email', cambiada_en = clock_timestamp()
   where r.id = p_id;
  update public.revisiones r
     set resuelta_en = now(), resuelta_por = auth.uid(), correo = auth.jwt() ->> 'email', decision = 'no_cuenta', nota = el_motivo
   where r.usuario_id = ref.invitado_id and r.tipo = 'referido_dudoso' and r.resuelta_en is null;
end;
$$;
comment on function public.control_anular_referido is
  'Solo admin: ese invitado deja de contar, con un motivo obligatorio. No quita lo que ya se ganó. Repetirla deja lo primero que se apuntó.';

-- ---------------------------------------------------------------------------------------------
-- Cuántos hay en marcha, al ir a apagarla, y la limpieza
-- ---------------------------------------------------------------------------------------------

create function privado.en_marcha_referidos()
returns integer
language sql
stable
set search_path = ''
as $$
  select count(*)::integer from public.referidos r
  where r.invitado_id is not null and (r.estado = 'por_revisar' or r.estado = 'apuntado' and r.hasta >= now());
$$;

alter table privado.limpiezas drop constraint limpiezas_que_check,
  add constraint limpiezas_que_check check (que in ('viajes', 'eventos', 'domicilios', 'auxilios', 'referidos'));

-- Lo que no llegó a contar, a los 12 meses de acabarse; lo que cuenta, cuando ya no queda ninguna de las dos cuentas.
create function privado.olvidar_referidos(p_tope integer default 500)
returns integer
language plpgsql
set search_path = ''
set lock_timeout = '2s'
as $$
declare
  borrados integer;
begin
  with viejos as materialized (
    select r.id from public.referidos r
    where r.invita_id is null and r.invitado_id is null
       or r.estado = 'apuntado' and r.hasta < now() - interval '12 months'
       or r.estado = 'no_cuenta' and r.cambiada_en < now() - interval '12 months'
       or r.estado = 'por_revisar' and r.invitado_id is null and r.cambiada_en < now() - interval '12 months'
    limit p_tope
    for update skip locked
  )
  delete from public.referidos r using viejos v where r.id = v.id;
  get diagnostics borrados = row_count;
  delete from privado.codigos_probados c where not exists (select 1 from unnest(c.momentos) m where m > now() - interval '1 day');
  insert into privado.limpiezas (que, filas) values ('referidos', borrados);
  return borrados;
end;
$$;

select cron.schedule('olvidar-referidos', '2-57/5 6-7 * * *', 'select privado.olvidar_referidos()');

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se cambian por trozos conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.primer_nombre, privado.causa_referido, privado.estado_referido, privado.alta_para_invitar, privado.codigo_hasta,
  privado.puede_invitar, privado.codigo_de, privado.mi_invitacion, privado.dar_por_contado, privado.dudas_referido, privado.contar_para_referido,
  privado.decidir_referido, privado.casos_por_decidir, privado.en_marcha_referidos, privado.olvidar_referidos from public, anon, authenticated;
revoke execute on function public.poner_codigo, public.quitar_codigo, public.mis_referidos, public.control_cuentas_por_decidir,
  public.control_referidos, public.control_anular_referido from public, anon;
grant execute on function public.poner_codigo, public.quitar_codigo, public.mis_referidos, public.control_cuentas_por_decidir,
  public.control_referidos, public.control_anular_referido to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
