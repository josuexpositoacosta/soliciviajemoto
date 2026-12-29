-- Niveles, la base (8H1): contador de viajes propio, subir, bajar avisando, km de más, descuento e insignia.
-- Reglas: docs/17-ola-8.md, «7 · Niveles». Subir añade; al nuevo no se le quita nada. Solo se baja por no hacer viajes, de uno en uno y avisando.
--
-- Sigue sin desde_version, y por tanto no se puede encender: ninguna app lo entiende todavía. Apagada, los viajes se cuentan igual y nada más:
-- los viajes viejos se borran, y sin eso, al encenderla, quien más lleva empezaría de cero.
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
-- Ajustes
-- ---------------------------------------------------------------------------------------------

-- El máximo queda por debajo del mínimo de «niv_dias_inactivo»: nunca se avisa a quien acaba de hacer un viaje.
insert into privado.campos_funcion (funcion, orden, clave, tipo, minimo, maximo, inicial, grupo, unidad, unidad_una, titulo, que_cambia) values
  ('niveles', 11, 'niv_dias_aviso', 'numero', 3, 20, '15', 'Cuándo se baja', 'días', 'día', 'Días antes con que se avisa',
   'Los ya avisados conservan su fecha.');
update privado.campos_funcion c set que_cambia = n.texto
from (values
  ('niv_km_oro', 'Desde ese momento. Nunca da menos que el segundo.'),
  ('niv_descuento_plata', 'Lo que ya se debe no cambia. No se suma al de invitar: vale el mayor.'),
  ('niv_descuento_oro', 'Lo que ya se debe no cambia. Nunca da menos que el segundo, ni se suma al de invitar: vale el mayor.')) n(clave, texto)
where c.funcion = 'niveles' and c.clave = n.clave;

-- ---------------------------------------------------------------------------------------------
-- Tabla
-- ---------------------------------------------------------------------------------------------

create table privado.niveles (
  usuario_id   uuid primary key references public.perfiles (id) on delete cascade,
  viajes       integer not null default 0 check (viajes >= 0),
  ultimo_viaje timestamptz,
  nivel        integer not null default 1 check (nivel between 1 and 3),
  por          text check (por in ('viajes', 'invitados', 'inactivo')),
  desde        timestamptz,
  avisado_en   timestamptz,
  baja_en      timestamptz,
  bajado_en    timestamptz,
  check (num_nonnulls(avisado_en, baja_en) in (0, 2))
);
comment on table privado.niveles is 'Los viajes terminados de cada conductor, que no bajan al borrar los viejos, y su nivel. Solo la escribe el servidor.';
comment on column privado.niveles.nivel is '1, 2 o 3; los nombres, en «niv_nombres». El que vale ahora, con la función apagada o sin ser conductor, es privado.nivel_de().';
comment on column privado.niveles.por is 'Por qué está en él. Vacío: el de salida.';
comment on column privado.niveles.baja_en is 'La fecha que se le dijo en el último aviso. Vale mientras avisado_en sea posterior a privado.niveles_desde().';
comment on column privado.niveles.bajado_en is 'Desde que baja hasta que vuelve a subir: para eso hace falta un viaje posterior.';
alter table privado.niveles enable row level security;
revoke all on privado.niveles from public, anon, authenticated;

alter table public.perfiles add column ficha_nivel boolean not null default true;
comment on column public.perfiles.ficha_nivel is 'Su nivel sale en su ficha pública y en sus ofertas. Se cambia con ensenar_en_ficha().';

alter table public.pagos_esperados add column descuento_por text check (descuento_por in ('invitados', 'nivel'));
comment on column public.pagos_esperados.descuento_por is 'De dónde sale «descuento». Vacío, si lo hay: por invitar.';

-- ---------------------------------------------------------------------------------------------
-- Las cuentas: qué le toca, sin escribir
-- ---------------------------------------------------------------------------------------------

-- Lo que da cada nivel, del primero al tercero: p_que es «km» o «descuento». Subir nunca da menos, pongan lo que pongan.
create function privado.ventajas_nivel(v jsonb, p_que text)
returns integer[]
language sql
immutable
set search_path = ''
as $$
  select array[0, x.plata, greatest(x.plata, x.oro)]
  from (select (v ->> ('niv_' || p_que || '_plata'))::integer as plata, (v ->> ('niv_' || p_que || '_oro'))::integer as oro) x;
$$;

create function privado.nivel_merecido(v jsonb, p_viajes integer, p_invitados integer)
returns integer
language sql
immutable
set search_path = ''
as $$
  select case
    when p_viajes >= (v ->> 'niv_oro_viajes')::integer or p_invitados >= (v ->> 'niv_oro_referidos')::integer then 3
    when p_viajes >= (v ->> 'niv_plata_viajes')::integer or p_invitados >= (v ->> 'niv_plata_referidos')::integer then 2
    else 1 end;
$$;

create function privado.invitados_que_cuentan(p_usuario uuid)
returns integer
language sql
stable
set search_path = ''
as $$
  select count(*)::integer from public.referidos r where r.invita_id = p_usuario and r.estado = 'cuenta';
$$;

-- Los avisos de antes de encenderla o de cambiar los días no valen: se vuelve a avisar, con su plazo entero.
create function privado.niveles_desde()
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select coalesce(max(c.en), '-infinity') from public.funciones_cambios c
  where c.funcion = 'niveles' and c.clave in ('encendida', 'niv_dias_inactivo');
$$;

-- «sube», «avisa», «baja» o vacío. n vacía = aún sin fila. Todas las reglas están aquí: lo leen la revisión de uno y el repaso de todos.
-- Quien bajó sigue teniendo sus viajes: sin pedirle uno nuevo, volvería a subir al momento.
create function privado.paso_de_nivel(n privado.niveles, p_invitados integer, v jsonb, p_desde timestamptz)
returns text
language sql
stable
set search_path = ''
as $$
  select case
    when privado.nivel_merecido(v, coalesce(n.viajes, 0), p_invitados) > coalesce(n.nivel, 1)
         and (n.bajado_en is null or n.ultimo_viaje > n.bajado_en) then 'sube'
    when coalesce(n.nivel, 1) = 1 or (v ->> 'niv_dias_inactivo')::integer = 0 then null
    when (n.avisado_en > p_desde) is not true then
      case when greatest(n.ultimo_viaje, n.desde)
                + make_interval(days => (v ->> 'niv_dias_inactivo')::integer - (v ->> 'niv_dias_aviso')::integer) <= now() then 'avisa' end
    when n.baja_en <= now() then 'baja'
  end;
$$;

-- El que vale ahora. Apagada, el primero: ni km, ni descuento, ni insignia.
create function privado.nivel_de(p_usuario uuid)
returns integer
language sql
stable
set search_path = ''
as $$
  select coalesce((
    select n.nivel from public.funciones f join privado.niveles n on n.usuario_id = p_usuario
    where f.clave = 'niveles' and f.encendida and n.nivel > 1 and privado.puede_ganar(p_usuario)), 1);
$$;

create function privado.ventaja_nivel(p_usuario uuid, p_que text)
returns integer
language sql
stable
set search_path = ''
as $$
  select case when x.nivel = 1 then 0 else (privado.ventajas_nivel(privado.valores_funcion('niveles'), p_que))[x.nivel] end
  from (select privado.nivel_de(p_usuario) as nivel offset 0) x;
$$;

-- Lo que ven los clientes: el nombre del segundo o del tercero, si lo enseña.
create function privado.insignia_de(p_usuario uuid)
returns text
language sql
stable
set search_path = ''
as $$
  select case when x.nivel > 1 and exists (select 1 from public.perfiles p where p.id = p_usuario and p.ficha_nivel)
    then privado.valores_funcion('niveles') -> 'niv_nombres' ->> (x.nivel - 1) end
  from (select privado.nivel_de(p_usuario) as nivel offset 0) x;
$$;

-- ---------------------------------------------------------------------------------------------
-- Contar, subir, avisar y bajar
-- ---------------------------------------------------------------------------------------------

-- Da el paso que toque, si toca alguno. De uno en uno por persona. A quien tiene una app que no lo entiende no se le mueve: no se enteraría.
create function privado.revisar_nivel(p_usuario uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  meses constant text[] := array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
  n privado.niveles;
  v jsonb;
  cuentan integer;
  merece integer;
  nuevo integer;
  dias integer;
  extra integer;
  dia date;
  texto text;
begin
  if not privado.funcion_vale(p_usuario, 'niveles') or not privado.puede_ganar(p_usuario) then
    return;
  end if;
  insert into privado.niveles (usuario_id) values (p_usuario) on conflict do nothing;
  select * into n from privado.niveles x where x.usuario_id = p_usuario for update;
  v := privado.valores_funcion('niveles');
  cuentan := privado.invitados_que_cuentan(p_usuario);
  merece := privado.nivel_merecido(v, n.viajes, cuentan);
  dias := floor(extract(epoch from now() - greatest(n.ultimo_viaje, n.desde)) / 86400);

  case privado.paso_de_nivel(n, cuentan, v, privado.niveles_desde())
    when 'sube' then
      nuevo := merece;
      n.por := case when privado.nivel_merecido(v, n.viajes, 0) = nuevo then 'viajes' else 'invitados' end;
      update privado.niveles x
         set nivel = nuevo, por = n.por, desde = now(), avisado_en = null, baja_en = null, bajado_en = null
       where x.usuario_id = p_usuario;
      texto := format('¡Ya eres %s! ', v -> 'niv_nombres' ->> (nuevo - 1)) || case
        when n.por = 'viajes' then n.viajes || case when n.viajes = 1 then ' viaje terminado.' else ' viajes terminados.' end
        else cuentan || case when cuentan = 1 then ' invitado que cuenta.' else ' invitados que cuentan.' end end;
      extra := (privado.ventajas_nivel(v, 'km'))[nuevo];
      if extra > 0 then
        texto := texto || format(' Ves solicitudes %s km más lejos.', extra);
      end if;
      extra := (privado.ventajas_nivel(v, 'descuento'))[nuevo];
      if extra > coalesce(privado.descuento_invitados(p_usuario), 0) then
        texto := texto || format(' Pagas un %s %% menos en tu próximo plan.', extra);
      end if;
    when 'avisa' then
      -- Nunca antes de lo que dice el aviso, aunque ya lleve más días.
      update privado.niveles x
         set avisado_en = now(),
             baja_en = greatest(greatest(x.ultimo_viaje, x.desde) + make_interval(days => (v ->> 'niv_dias_inactivo')::integer),
                                now() + make_interval(days => (v ->> 'niv_dias_aviso')::integer))
       where x.usuario_id = p_usuario returning (x.baja_en at time zone 'America/Havana')::date into dia;
      texto := format('Llevas %s días sin viajes. Haz uno antes del %s de %s o bajas a %s.', dias, extract(day from dia),
        meses[extract(month from dia)::integer], v -> 'niv_nombres' ->> (n.nivel - 2));
    when 'baja' then
      nuevo := n.nivel - 1;
      update privado.niveles x
         set nivel = nuevo, por = 'inactivo', desde = now(), avisado_en = null, baja_en = null, bajado_en = now()
       where x.usuario_id = p_usuario;
      texto := format('Bajaste a %s: llevas %s días sin viajes.', v -> 'niv_nombres' ->> (nuevo - 1), dias)
        || case when merece > nuevo then format(' Con un viaje vuelves a %s.', v -> 'niv_nombres' ->> (merece - 1)) else '' end;
    else
      return;
  end case;
  insert into privado.novedades (usuario_id, app, tipo, texto) values (p_usuario, 'viajes', 'niveles', texto);
end;
$$;
comment on function privado.revisar_nivel is
  'Sube, avisa o baja a esa persona si le toca, y se lo dice en una novedad. Al terminar un viaje, al abrir «Mi nivel» y una vez al día.';

-- Al terminar un viaje o entregar un domicilio, por el lado que sea: pasa de asignada a completada una sola vez, así que repetir no suma.
create function privado.contar_para_nivel() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- La hora de verdad y no la de empezar: si esperó a que el repaso le bajara, este viaje es de después.
  insert into privado.niveles as n (usuario_id, viajes, ultimo_viaje) values (new.conductor_id, 1, clock_timestamp())
  on conflict (usuario_id) do update
    set viajes = n.viajes + 1, ultimo_viaje = clock_timestamp(), avisado_en = null, baja_en = null;
  -- El viaje termina pase lo que pase con el nivel: si falla, lo da el repaso de la madrugada.
  begin
    perform privado.revisar_nivel(new.conductor_id);
  exception when others then
    raise warning 'No se pudo revisar el nivel: %', sqlerrm;
  end;
  return null;
end;
$$;

create trigger solicitudes_contar_nivel
after update of estado on public.solicitudes
for each row when (old.estado = 'asignada' and new.estado = 'completada' and new.conductor_id is not null)
execute function privado.contar_para_nivel();

-- Los que ya hay. Detrás del trigger, que tiene la tabla parada: ninguno se queda sin contar ni se cuenta dos veces.
insert into privado.niveles (usuario_id, viajes, ultimo_viaje)
select s.conductor_id, count(*), max(s.cerrada_en) from public.solicitudes s
where s.estado = 'completada' and s.conductor_id is not null group by s.conductor_id;

-- Los que tienen un paso que dar: quien llegó por sus invitados, por cambiar una meta, o lleva días sin viajes. Cada madrugada, por lotes.
create function privado.repasar_niveles(p_tope integer default 500)
returns integer
language plpgsql
set search_path = ''
set lock_timeout = '5s'
as $$
declare
  v jsonb;
  vale_desde timestamptz;
  quien uuid;
  hechos integer := 0;
begin
  if not (select f.encendida from public.funciones f where f.clave = 'niveles') then
    return 0;
  end if;
  v := privado.valores_funcion('niveles');
  vale_desde := privado.niveles_desde();
  for quien in
    select x.id from (
      select p.id, privado.paso_de_nivel(n, coalesce(r.cuentan, 0), v, vale_desde) as paso
      from public.perfiles p
      left join privado.niveles n on n.usuario_id = p.id
      left join (select i.invita_id, count(*)::integer as cuentan from public.referidos i where i.estado = 'cuenta' group by i.invita_id) r
        on r.invita_id = p.id
      where p.rol = 'conductor' offset 0) x
    where x.paso is not null and privado.funcion_vale(x.id, 'niveles') and privado.puede_ganar(x.id)
    order by x.id limit p_tope
  loop
    perform privado.revisar_nivel(quien);
    hechos := hechos + 1;
  end loop;
  return hechos;
end;
$$;

select cron.schedule('repasar-niveles', '3-58/5 8-9 * * *', 'select privado.repasar_niveles()');

-- ---------------------------------------------------------------------------------------------
-- Km de más: 10 para todos, y el nivel suma
-- ---------------------------------------------------------------------------------------------

-- Los tres deciden lo mismo: qué ve, a qué puede ofertar y si al elegirle a él puede verlo.
select pg_temp.cambiar('public.solicitudes_cercanas(uuid)', 'extensions.st_dwithin(s.origen, yo.ubicacion, 10500)',
  $n$extensions.st_dwithin(s.origen, yo.ubicacion, 10500 + 1000 * (select privado.ventaja_nivel((select auth.uid()), 'km')))$n$);
select pg_temp.cambiar('public.solicitudes_cercanas(uuid)', 'and d.m <= 10000',
  $n$and d.m <= 10000 + 1000 * (select privado.ventaja_nivel((select auth.uid()), 'km'))$n$);
comment on function public.solicitudes_cercanas is
  'Solicitudes abiertas de la ciudad y el transporte del conductor, hasta 10 km más los de su nivel, con recogida y destino redondeados a ~150 m y su última oferta; primero las que le eligieron a él (para_ti), con los segundos de ventaja que le quedan (ventaja_s). «domicilio», solo si lo es y él los lleva. De 20 en 20, las que siguen a p_tras; a las apps que no entienden domicilios, 30.';
select pg_temp.cambiar('public.enviar_oferta(uuid, uuid, numeric, text, integer)', 'and metros <= 10000',
  $n$and metros <= 10000 + 1000 * privado.ventaja_nivel(yo, 'km')$n$);
select pg_temp.cambiar('privado.crear_solicitud'::regproc::oid::regprocedure, 'and public.distancia_aproximada(sol.origen, p.ubicacion) <= 10000',
  $n$and public.distancia_aproximada(sol.origen, p.ubicacion) <= 10000 + 1000 * privado.ventaja_nivel(p.id, 'km')$n$);

-- ---------------------------------------------------------------------------------------------
-- El descuento: vale el mayor, no se suman
-- ---------------------------------------------------------------------------------------------

alter function privado.descuento_de(uuid) rename to descuento_invitados;
comment on function privado.descuento_invitados is 'El % que ganó por invitar; vacío = ninguno. El que se le aplica: privado.descuento_de().';

-- El que se le aplica ahora y de dónde sale; sin filas = ninguno. Si son iguales, el de invitar, que no se pierde al bajar.
create function privado.descuentos_de(p_usuario uuid)
returns table (porciento integer, por text)
language sql
stable
set search_path = ''
as $$
  select x.porciento, x.por
  from (values (1, privado.descuento_invitados(p_usuario), 'invitados'), (2, privado.ventaja_nivel(p_usuario, 'descuento'), 'nivel')) x(orden, porciento, por)
  where x.porciento > 0 order by x.porciento desc, x.orden limit 1;
$$;

create function privado.descuento_de(p_usuario uuid)
returns integer
language sql
stable
set search_path = ''
as $$
  select d.porciento from privado.descuentos_de(p_usuario) d;
$$;
comment on function privado.descuento_de is 'El % que le toca ahora, el mayor de los que tenga; vacío = ninguno.';

-- En «Invitar», solo el de invitar.
select pg_temp.cambiar('privado.mis_premios(uuid)', 'privado.descuento_de(p_usuario)', 'privado.descuento_invitados(p_usuario)');
select pg_temp.cambiar('public.control_referidos(jsonb, jsonb)', 'privado.descuento_de(quien)', 'privado.descuento_invitados(quien)');

drop function privado.ver_descuento(integer, numeric);
create function privado.ver_descuento(p_porciento integer, p_entero numeric, p_por text)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select case when p_porciento is not null
    then jsonb_build_object('por', coalesce(p_por, 'invitados'), 'porciento', p_porciento, 'antes', trim_scale(p_entero)) end;
$$;

-- Se copia con lo que debe, y desde ahí no cambia.
select pg_temp.cambiar('privado.esperado_ahora(uuid)', 'e.descuento := privado.descuento_de(p_usuario);',
  'select d.porciento, d.por into e.descuento, e.descuento_por from privado.descuentos_de(p_usuario) d;');
select pg_temp.cambiar('public.esperar_pago(uuid)', 'importe_entero = n.importe_entero', 'importe_entero = n.importe_entero, descuento_por = n.descuento_por');
select pg_temp.cambiar('public.esperar_pago(uuid)', 'dias, descuento, importe_entero)', 'dias, descuento, importe_entero, descuento_por)');
select pg_temp.cambiar('public.esperar_pago(uuid)', 'n.dias, n.descuento, n.importe_entero)', 'n.dias, n.descuento, n.importe_entero, n.descuento_por)');

select pg_temp.cambiar('public.mi_pago(boolean, uuid)', 'privado.ver_descuento(e.descuento, e.importe_entero)',
  'privado.ver_descuento(e.descuento, e.importe_entero, e.descuento_por)');
select pg_temp.cambiar('public.mi_pago(boolean, uuid)',
  'privado.ver_descuento(privado.descuento_de(yo), (select x.importe from public.tarifas x where x.id = t.id))',
  '(select privado.ver_descuento(dto.porciento, (select x.importe from public.tarifas x where x.id = t.id), dto.por) from privado.descuentos_de(yo) dto)');
select pg_temp.cambiar('public.pago_para_control(public.pagos)', 'privado.ver_descuento(e.descuento, e.importe_entero)',
  'privado.ver_descuento(e.descuento, e.importe_entero, e.descuento_por)');

-- ---------------------------------------------------------------------------------------------
-- La insignia
-- ---------------------------------------------------------------------------------------------

-- Se borra la anterior: con las dos, una llamada sin p_nivel sería ambigua. Las apps instaladas la llaman igual.
drop function public.ensenar_en_ficha(boolean, boolean, boolean);
create function public.ensenar_en_ficha(
  p_telefono boolean default null,
  p_chapa    boolean default null,
  p_tarifa   boolean default null,
  p_nivel    boolean default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  if p_nivel is not null then
    perform privado.exigir_funcion('niveles');
  end if;
  update public.perfiles p
     set ficha_telefono = coalesce(p_telefono, p.ficha_telefono),
         ficha_chapa = coalesce(p_chapa, p.ficha_chapa),
         ficha_tarifa = coalesce(p_tarifa, p.ficha_tarifa),
         ficha_nivel = coalesce(p_nivel, p.ficha_nivel)
   where p.id = yo;
end;
$$;
comment on function public.ensenar_en_ficha is
  'El conductor enseña u oculta en su ficha el teléfono, la chapa, la tarifa y su nivel. Lo que va vacío no cambia. Vale también con la ficha apagada.';

-- Cambian las columnas: hay que borrarlas y crearlas. Sobre las que hay, y no copiadas de su archivo.
do $$
declare
  c record;
  cuerpo text;
begin
  for c in select * from (values
    ('public.fichas(text[])', 'disponible boolean)', $v$now() - interval '30 minutes', false)$v$),
    ('public.ofertas_recibidas(uuid)', 'color text)', 'v.marca, v.color')) x(f, columnas, valores)
  loop
    cuerpo := pg_get_functiondef(c.f::regprocedure);
    if length(cuerpo) - length(replace(replace(cuerpo, c.columnas, ''), c.valores, '')) <> length(c.columnas) + length(c.valores) then
      raise exception '% no es la esperada', c.f;
    end if;
    execute 'drop function ' || c.f;
    execute replace(replace(cuerpo, c.columnas, left(c.columnas, -1) || ', nivel text)'), c.valores, c.valores || ', privado.insignia_de(p.id)');
  end loop;
end $$;
comment on function public.fichas is
  'Las fichas activas de p_ids (máximo 60), con el nombre de su nivel si es el segundo o el tercero y lo enseña. La que no sale ya no vale: el teléfono debe borrarla.';
comment on function public.ofertas_recibidas is
  'Ofertas vigentes de una solicitud propia, primero las que tienen precio y luego por cercanía, sin teléfono ni chapa. «nivel», como en fichas(): no cambia el orden. Máximo 30.';

-- ---------------------------------------------------------------------------------------------
-- Verlo
-- ---------------------------------------------------------------------------------------------

-- aviso: solo si está avisado de que baja. vuelve: el nivel que recupera con un viaje.
create function privado.ver_nivel(p_usuario uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'nivel', x.nivel, 'nombre', x.v -> 'niv_nombres' -> (x.nivel - 1), 'por', n.por, 'desde', date_trunc('second', n.desde),
    'viajes', x.viajes, 'invitados', x.invitados,
    'aviso', case when x.nivel > 1 and n.avisado_en > privado.niveles_desde() then jsonb_build_object(
      'dias', floor(extract(epoch from now() - greatest(n.ultimo_viaje, n.desde)) / 86400)::integer,
      'limite', x.v -> 'niv_dias_inactivo', 'baja', (n.baja_en at time zone 'America/Havana')::date) end,
    'vuelve', case when n.bajado_en is not null and (n.ultimo_viaje > n.bajado_en) is not true
      then nullif(greatest(x.nivel, privado.nivel_merecido(x.v, x.viajes, x.invitados)), x.nivel) end))
  from (select 1) una
  left join privado.niveles n on n.usuario_id = p_usuario
  cross join lateral (select coalesce(n.nivel, 1) as nivel, coalesce(n.viajes, 0) as viajes, privado.invitados_que_cuentan(p_usuario) as invitados,
                             privado.valores_funcion('niveles') as v offset 0) x;
$$;

create function public.mi_nivel()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  yo uuid := auth.uid();
  v jsonb;
begin
  if yo is null then
    raise exception 'Hay que entrar antes' using errcode = 'insufficient_privilege';
  end if;
  perform privado.exigir_funcion('niveles');
  if not privado.puede_ganar(yo) then
    raise exception 'Los niveles son para los conductores' using errcode = 'check_violation', detail = 'rol';
  end if;
  perform privado.revisar_nivel(yo);
  v := privado.valores_funcion('niveles');
  return privado.ver_nivel(yo) || jsonb_build_object(
    'nombres', v -> 'niv_nombres',
    'metas', jsonb_build_object('viajes', jsonb_build_array(0, v -> 'niv_plata_viajes', v -> 'niv_oro_viajes'),
                                'invitados', jsonb_build_array(0, v -> 'niv_plata_referidos', v -> 'niv_oro_referidos')),
    'km', to_jsonb(privado.ventajas_nivel(v, 'km')), 'km_base', 10,
    'descuento', to_jsonb(privado.ventajas_nivel(v, 'descuento')),
    'ensena', (select p.ficha_nivel from public.perfiles p where p.id = yo));
end;
$$;
comment on function public.mi_nivel is
  'El conductor ve su nivel (1 a 3), por qué, cuánto lleva y, por nivel, nombres, metas y ventajas; «aviso» si va a bajar y «vuelve» si recupera uno con un viaje. Si ya le toca subir, sube.';

-- Control: en la ficha y para filtrar, solo con la función encendida.
select pg_temp.cambiar('public.control_ficha(uuid)', $v$'premios', privado.premios_de(p.id),$v$,
  $n$'nivel', case when p.rol = 'conductor' and exists (select 1 from public.funciones f where f.clave = 'niveles' and f.encendida)
                 then privado.ver_nivel(p.id) end,
      'premios', privado.premios_de(p.id),$n$);
select pg_temp.cambiar('public.control_conductores(jsonb, text, integer)', $v$'periodo', 'min_pedidos']$v$, $n$'periodo', 'min_pedidos', 'nivel']$n$);
select pg_temp.cambiar('public.control_conductores(jsonb, text, integer)', $v$or f ->> 'periodo' not in ('hoy', 'mes')$v$,
  $n$or f ->> 'nivel' not in ('1', '2', '3') or f ->> 'periodo' not in ('hoy', 'mes')$n$);
select pg_temp.cambiar('public.control_conductores(jsonb, text, integer)', $v$and (not f ? 'tipo' or v.tipo::text = f ->> 'tipo')$v$,
  $n$and (not f ? 'tipo' or v.tipo::text = f ->> 'tipo')
        and (not f ? 'nivel' or privado.nivel_de(p.id)::text = f ->> 'nivel')$n$);
select pg_temp.cambiar('public.control_conductores(jsonb, text, integer)', $v$'viajes', u.viajes, 'llamadas', u.llamadas,$v$,
  $n$'viajes', u.viajes, 'llamadas', u.llamadas, 'nivel', nullif(privado.nivel_de(x.id), 1),$n$);

-- Al ir a apagarla: cuántos dejarían de tener sus ventajas.
create function privado.en_marcha_niveles()
returns integer
language sql
stable
set search_path = ''
as $$
  select count(*)::integer from privado.niveles n join public.perfiles p on p.id = n.usuario_id where n.nivel > 1 and p.rol = 'conductor';
$$;

-- ---------------------------------------------------------------------------------------------
-- Permisos (las que se cambian por trozos conservan los suyos)
-- ---------------------------------------------------------------------------------------------

revoke execute on function privado.ventajas_nivel, privado.nivel_merecido, privado.invitados_que_cuentan, privado.niveles_desde, privado.paso_de_nivel,
  privado.nivel_de, privado.ventaja_nivel, privado.insignia_de, privado.revisar_nivel, privado.contar_para_nivel, privado.repasar_niveles,
  privado.descuentos_de, privado.descuento_de, privado.ver_descuento, privado.ver_nivel, privado.en_marcha_niveles from public, anon, authenticated;
revoke execute on function public.mi_nivel, public.ensenar_en_ficha, public.fichas, public.ofertas_recibidas from public, anon;
grant execute on function public.mi_nivel, public.ensenar_en_ficha, public.fichas, public.ofertas_recibidas to authenticated;

drop function pg_temp.cambiar(regprocedure, text, text);
