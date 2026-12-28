-- Funciones que se encienden, se apagan y se ajustan desde la app de control (8A1). Reglas: docs/17-ola-8.md, «Funciones y sus ajustes».
--
-- Aquí solo está la base: las seis nacen apagadas y nadie las mira todavía. Cada grupo, en su migración, pone desde_version (la primera app
-- que la entiende) y su privado.en_marcha_<clave>(). Sin desde_version no se puede encender: no habría nada que enseñar, y el día que lo
-- hubiera saldría a todos sin que nadie lo decidiera.
set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------------------------

create table public.funciones (
  clave           text primary key check (clave ~ '^[a-z][a-z_]{1,29}$'),
  nombre          text not null,
  que_hace        text not null,
  orden           integer not null,
  con_interruptor boolean not null default true,
  encendida       boolean not null default false,
  valores         jsonb not null default '{}' check (jsonb_typeof(valores) = 'object'),
  desde_version   text check (desde_version is null or public.version_numero(desde_version) is not null),
  cambiada_en     timestamptz not null default clock_timestamp(),
  check (con_interruptor or encendida)
);
comment on table public.funciones is 'Lo que se enciende y se ajusta desde control. Solo se cambia con control_cambiar_funcion().';
comment on column public.funciones.con_interruptor is 'Falso: siempre encendida, solo tiene ajustes (el pago).';
comment on column public.funciones.valores is 'Solo lo que un administrador cambió. Todos los valores, con los iniciales: privado.valores_funcion().';
comment on column public.funciones.desde_version is 'La primera app que la entiende. Vacía = todavía ninguna, y no se puede encender.';

create table privado.campos_funcion (
  funcion     text not null references public.funciones (clave),
  clave       text not null check (clave ~ '^[a-z][a-z0-9_]{1,39}$' and clave <> 'encendida'),
  orden       integer not null,
  tipo        text not null check (tipo in ('si_no', 'numero', 'texto', 'elegir', 'textos', 'fichas')),
  minimo      integer,
  maximo      integer,
  inicial     jsonb not null,
  titulo      text not null,
  que_cambia  text not null,
  al_telefono boolean not null default false,
  admite_cero boolean not null default false check (not admite_cero or tipo = 'numero'),
  mayor_que   text check (mayor_que is null or tipo = 'numero'),
  letras_min  integer,
  letras_max  integer,
  opciones    jsonb check (jsonb_typeof(opciones) = 'array'),
  dato        text check (dato is null or tipo = 'fichas'),
  patron      text check (patron is null or tipo in ('texto', 'textos') or dato is not null),
  primary key (funcion, clave),
  foreign key (funcion, mayor_que) references privado.campos_funcion (funcion, clave),
  check (case when tipo in ('si_no', 'elegir') then num_nonnulls(minimo, maximo) = 0
              else num_nulls(minimo, maximo) = 0 and minimo <= maximo end),
  check (case when tipo in ('textos', 'fichas') then num_nulls(letras_min, letras_max) = 0 and letras_min between 1 and letras_max
              else num_nonnulls(letras_min, letras_max) = 0 end),
  check ((tipo = 'elegir') = (opciones is not null))
);
comment on table privado.campos_funcion is 'Los ajustes de cada función: control dibuja con esto el formulario y el servidor comprueba los límites.';
comment on column privado.campos_funcion.minimo is 'numero: el valor, siempre entero. texto: letras. textos y fichas: cuántos; en las fichas el mínimo cuenta solo las activas.';
comment on column privado.campos_funcion.que_cambia is 'Qué pasa con lo que ya está en marcha.';
comment on column privado.campos_funcion.al_telefono is 'Viaja en abrir_app(). Lo demás solo lo usa el servidor o baja al abrir su pantalla.';
comment on column privado.campos_funcion.admite_cero is 'Vale también 0, aunque el mínimo sea mayor.';
comment on column privado.campos_funcion.mayor_que is 'Otro número de la misma función, al que este tiene que pasar.';
comment on column privado.campos_funcion.letras_min is 'De cada texto de la lista, o del nombre de cada ficha.';
comment on column privado.campos_funcion.opciones is 'De «elegir»: [{"valor", "nombre"}].';
comment on column privado.campos_funcion.dato is 'Cómo se llama el dato que llevan de más sus fichas, por ejemplo «Número». Vacío = no llevan.';
comment on column privado.campos_funcion.patron is 'Lo que tiene que cumplir entero el texto, cada texto de la lista o el dato de la ficha.';

create table public.funciones_cambios (
  id      bigint generated always as identity primary key,
  funcion text not null references public.funciones (clave),
  clave   text not null,
  antes   jsonb not null,
  despues jsonb not null,
  quien   uuid references auth.users (id) on delete set null,
  correo  text,
  en      timestamptz not null
);
comment on table public.funciones_cambios is
  'Quién cambió cada ajuste de una función y cuándo; clave «encendida» es el interruptor. Lo guardado a la vez lleva la misma hora.';

-- Ni el administrador las lee directamente: todo pasa por las dos funciones de control.
alter table public.funciones enable row level security;
alter table privado.campos_funcion enable row level security;
alter table public.funciones_cambios enable row level security;
revoke all on public.funciones, privado.campos_funcion, public.funciones_cambios from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Las seis funciones y sus ajustes
-- ---------------------------------------------------------------------------------------------

insert into public.funciones (orden, clave, nombre, que_hace) values
  (1, 'referidos', 'Referidos', 'Un conductor invita a otros y gana días de su plan.'),
  (2, 'domicilio', 'Domicilio', 'Mandar o recibir algo con un conductor, sin que viaje el cliente.'),
  (3, 'auxilio', 'Auxilio', 'Un conductor pide una mano a otro que esté cerca. No sustituye a emergencias.'),
  (4, 'negocios', 'Negocios', 'Mecánicos, poncheras, tiendas y otros sitios, con lo que venden y sus precios.'),
  (5, 'actividades', 'Actividades', 'El conductor ve dónde habrá gente: conciertos, ferias, juegos.'),
  (6, 'niveles', 'Niveles', 'Premia a quien trabaja con la app. Nunca se le quita nada a quien empieza.');

insert into privado.campos_funcion
  (funcion, orden, clave, tipo, minimo, maximo, inicial, al_telefono, titulo, que_cambia) values
  ('referidos', 1, 'ref_dias_codigo', 'numero', 0, 60, '7', true, 'Días para poner el código después de registrarse',
   'Nunca acorta a quien ya se registró.'),
  ('referidos', 2, 'ref_viajes', 'numero', 1, 100, '5', true, 'Viajes que tiene que terminar el invitado para contar',
   'Los ya apuntados siguen con los suyos.'),
  ('referidos', 3, 'ref_plazo', 'numero', 7, 365, '60', true, 'Días que tiene el invitado para hacer esos viajes',
   'Los ya apuntados siguen con los suyos.'),
  ('referidos', 4, 'ref_meta', 'numero', 1, 500, '10', true, 'Invitados que hay que traer para ganar días',
   'Lo ganado se queda. Si baja, quien ya la pasa gana; si sube, no se quita.'),
  ('referidos', 5, 'ref_premio_dias', 'numero', 1, 365, '30', true, 'Días gratis que se ganan', 'Lo ganado se queda.'),
  ('referidos', 6, 'ref_repetir', 'si_no', null, null, 'false', false, 'Se puede ganar más de una vez',
   'Cuenta desde el último premio.'),
  ('referidos', 7, 'ref_meta_2', 'numero', 1, 1000, '50', false, 'Invitados que hay que traer para el descuento',
   'Lo que ya se debe no cambia.'),
  ('referidos', 8, 'ref_descuento', 'numero', 0, 50, '10', false, 'Descuento por invitados, en %',
   'Lo que ya se debe no cambia. No se suma al del nivel: vale el mayor.'),
  ('referidos', 9, 'ref_clientes', 'si_no', null, null, 'false', false, 'También cuentan los clientes', 'Solo los nuevos.'),
  ('referidos', 10, 'ref_dias_negocio', 'numero', 1, 180, '30', false, 'Días publicado para que un negocio cuente', 'Solo los nuevos.'),

  ('domicilio', 1, 'dom_cobro_max', 'numero', 0, 1000000, '5000', true, 'Lo máximo que se puede cobrar al entregar, en CUP',
   'Los pedidos siguen con el suyo. Con 0 no se puede cobrar nada.'),
  ('domicilio', 2, 'dom_dias_datos', 'numero', 1, 30, '7', false, 'Días que se guardan los datos de quien recibe',
   'Se aplica en la limpieza siguiente, también a lo ya entregado.'),
  ('domicilio', 6, 'dom_sin_codigo', 'si_no', null, null, 'true', false, 'Se puede entregar sin código, con motivo',
   'Los que ya se recogieron conservan la opción.'),

  ('auxilio', 1, 'aux_km', 'numero', 1, 30, '5', true, 'A cuántos km se avisa', 'Vale para el siguiente aviso.'),
  ('auxilio', 2, 'aux_min', 'numero', 15, 240, '60', true, 'Minutos hasta que caduca', 'Los abiertos conservan su hora.'),
  ('auxilio', 3, 'aux_dia', 'numero', 1, 20, '3', false, 'Ayudas que puede pedir una persona al día', 'Desde ese momento.'),

  ('negocios', 1, 'neg_dias', 'numero', 0, 365, '90', false, 'Días que dura publicado sin renovar',
   'Nunca acorta a los publicados. Con 0 no vence.'),
  ('negocios', 2, 'neg_dias_precio', 'numero', 1, 90, '15', false, 'Días que se enseña un precio sin confirmarlo',
   'Desde ese momento; el dueño lo ve en su negocio.'),
  ('negocios', 3, 'neg_promos', 'numero', 0, 5, '1', false, 'Promociones a la vez', 'Las puestas acaban en su fecha.'),
  ('negocios', 4, 'neg_productos', 'numero', 1, 500, '100', false, 'Productos y servicios de cada negocio',
   'No borra: impide añadir.'),
  ('negocios', 5, 'neg_lista_max', 'numero', 1, 50, '20', false, 'Artículos que se pueden marcar en una lista',
   'Desde ese momento.'),
  ('negocios', 6, 'neg_por_persona', 'numero', 1, 10, '1', false, 'Negocios por persona', 'No borra: impide añadir.'),
  ('negocios', 7, 'neg_foto', 'si_no', null, null, 'true', false, 'Con foto', 'Apagado no se enseñan, pero no se borran.'),
  ('negocios', 8, 'neg_cobro', 'si_no', null, null, 'false', false, 'Los negocios pagan',
   'Al encenderlo tienen un periodo gratis entero, avisado antes.'),

  ('actividades', 1, 'act_km', 'numero', 1, 200, '30', false, 'A cuántos km se enseñan', 'Al actualizar la lista.'),
  ('actividades', 2, 'act_aviso_min', 'numero', 10, 1440, '60', false, 'Minutos antes con que se avisa',
   'Los avisos ya puestos conservan su hora.'),
  ('actividades', 3, 'act_propuestas_dia', 'numero', 0, 20, '3', false, 'Propuestas de cada conductor al día',
   'Las enviadas se revisan. Con 0 no se puede proponer.'),

  ('niveles', 2, 'niv_plata_viajes', 'numero', 1, 10000, '50', false, 'Viajes para el segundo nivel',
   'Si sube la meta, nadie baja por eso.'),
  ('niveles', 3, 'niv_plata_referidos', 'numero', 1, 10000, '10', false, 'O invitados para el segundo nivel',
   'Si sube la meta, nadie baja por eso.'),
  ('niveles', 6, 'niv_km_plata', 'numero', 0, 20, '2', false, 'Km de más en el segundo nivel', 'Desde ese momento.'),
  ('niveles', 7, 'niv_km_oro', 'numero', 0, 20, '5', false, 'Km de más en el tercer nivel', 'Desde ese momento.'),
  ('niveles', 8, 'niv_descuento_plata', 'numero', 0, 50, '0', false, 'Descuento del segundo nivel, en %',
   'Lo que ya se debe no cambia.'),
  ('niveles', 9, 'niv_descuento_oro', 'numero', 0, 50, '5', false, 'Descuento del tercer nivel, en %',
   'Lo que ya se debe no cambia.');

insert into privado.campos_funcion
  (funcion, orden, clave, tipo, minimo, maximo, inicial, admite_cero, mayor_que, titulo, que_cambia) values
  ('niveles', 4, 'niv_oro_viajes', 'numero', 1, 10000, '200', false, 'niv_plata_viajes', 'Viajes para el tercer nivel',
   'Si sube la meta, nadie baja por eso.'),
  ('niveles', 5, 'niv_oro_referidos', 'numero', 1, 10000, '50', false, 'niv_plata_referidos', 'O invitados para el tercer nivel',
   'Si sube la meta, nadie baja por eso.'),
  ('niveles', 10, 'niv_dias_inactivo', 'numero', 30, 365, '90', true, null, 'Días sin viajes para bajar un nivel',
   'Se vuelve a avisar antes de bajar. Con 0 no se baja nunca.');

-- Las palabras son las de las láminas aprobadas. Un icono que la app no conozca sale como «otros».
insert into privado.campos_funcion
  (funcion, orden, clave, tipo, minimo, maximo, letras_min, letras_max, dato, patron, inicial, titulo, que_cambia) values
  ('domicilio', 3, 'dom_tipos', 'fichas', 1, 12, 2, 30, null, null,
   '[{"nombre": "Comida", "icono": "comida", "orden": 1, "activa": true},
     {"nombre": "Medicina", "icono": "medicina", "orden": 2, "activa": true},
     {"nombre": "Papeles", "icono": "papeles", "orden": 3, "activa": true},
     {"nombre": "Paquete", "icono": "paquete", "orden": 4, "activa": true},
     {"nombre": "Otro", "icono": "otros", "orden": 5, "activa": true}]',
   'Qué se puede llevar', 'Los pedidos guardan el nombre.'),
  ('domicilio', 4, 'dom_tamanos', 'textos', 2, 5, 2, 40, null, null, '["Cabe en mochila", "Una caja", "No cabe en moto"]',
   'Tamaños', 'Los pedidos guardan el nombre.'),
  ('domicilio', 5, 'dom_no_se_lleva', 'fichas', 0, 30, 2, 60, 'Explicación', null,
   '[{"nombre": "Dinero suelto u oro", "dato": "Solo lo que se cobra al entregar", "icono": "dinero", "orden": 1, "activa": true},
     {"nombre": "Gasolina, gas o balas", "dato": "Nada que arda o explote", "icono": "fuego", "orden": 2, "activa": true},
     {"nombre": "Medicinas controladas o drogas", "dato": "Ni nada prohibido por la ley", "icono": "medicina", "orden": 3, "activa": true},
     {"nombre": "Animales vivos", "dato": "Salvo que el conductor lo acepte", "icono": "animales", "orden": 4, "activa": true}]',
   'Lo que no se lleva', 'Se ve en los nuevos.'),
  ('auxilio', 4, 'aux_tipos', 'fichas', 1, 12, 2, 30, null, null,
   '[{"nombre": "Ponche", "icono": "ponche", "orden": 1, "activa": true},
     {"nombre": "Sin gasolina", "icono": "gasolina", "orden": 2, "activa": true},
     {"nombre": "Avería", "icono": "averia", "orden": 3, "activa": true},
     {"nombre": "Remolque", "icono": "remolque", "orden": 4, "activa": true}]',
   'Tipos de ayuda', 'Los abiertos guardan el nombre.'),
  ('auxilio', 5, 'aux_emergencias', 'fichas', 1, 6, 2, 30, 'Número', '[0-9]{2,15}',
   '[{"nombre": "Policía", "dato": "106", "icono": "policia", "orden": 1, "activa": true},
     {"nombre": "Bomberos", "dato": "105", "icono": "bomberos", "orden": 2, "activa": true},
     {"nombre": "Ambulancia", "dato": "104", "icono": "ambulancia", "orden": 3, "activa": true}]',
   'Números de emergencia', 'Al volver a abrir la app.'),
  ('actividades', 4, 'act_tipos', 'fichas', 1, 12, 2, 30, null, null,
   '[{"nombre": "Música", "icono": "musica", "orden": 1, "activa": true},
     {"nombre": "Feria", "icono": "feria", "orden": 2, "activa": true},
     {"nombre": "Deporte", "icono": "deporte", "orden": 3, "activa": true},
     {"nombre": "Fiesta", "icono": "fiesta", "orden": 4, "activa": true},
     {"nombre": "Otro", "icono": "otros", "orden": 5, "activa": true}]',
   'Tipos de actividad', 'Las puestas guardan el nombre.'),
  ('niveles', 1, 'niv_nombres', 'textos', 3, 3, 2, 20, null, null, '["Bronce", "Plata", "Oro"]',
   'Nombres de los niveles, del primero al tercero', 'En todos al abrir.');

-- ---------------------------------------------------------------------------------------------
-- Lo que usan los demás: valores y cuántas cosas hay en marcha
-- ---------------------------------------------------------------------------------------------

-- Lo que cambió un administrador y, si no, el valor inicial.
create function privado.valores_funcion(p_funcion text)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select coalesce(jsonb_object_agg(c.clave, coalesce(f.valores -> c.clave, c.inicial)), '{}')
  from public.funciones f join privado.campos_funcion c on c.funcion = f.clave
  where f.clave = p_funcion;
$$;
comment on function privado.valores_funcion is 'Todos los ajustes de una función con su valor de ahora: privado.valores_funcion(''auxilio'') ->> ''aux_km''.';

-- Cada grupo crea la suya, sin tocar esta: privado.en_marcha_domicilio() returns integer, y así con cada clave. Vacío = aún no se sabe
-- contar, que no es lo mismo que 0.
create function privado.en_marcha(p_funcion text)
returns integer
language plpgsql
stable
set search_path = ''
as $$
declare
  cuantas integer;
begin
  if to_regprocedure(format('privado.%I()', 'en_marcha_' || p_funcion)) is not null then
    execute format('select privado.%I()', 'en_marcha_' || p_funcion) into cuantas;
  end if;
  return cuantas;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Límites: devuelven qué está mal, o vacío si vale
-- ---------------------------------------------------------------------------------------------

create function privado.fallo_de_texto(p_valor jsonb, p_minimo integer, p_maximo integer, p_patron text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when jsonb_typeof(p_valor) is distinct from 'string' then 'tiene que ser un texto'
    when t <> btrim(t) or t ~ '[[:cntrl:]]' then 'sobran espacios o saltos de línea'
    when char_length(t) not between p_minimo and p_maximo then format('cada texto lleva entre %s y %s letras', p_minimo, p_maximo)
    when t !~ ('^(?:' || p_patron || ')$') then format('«%s» lleva algo que no vale', t)
  end
  from (select p_valor #>> '{}' as t) x;
$$;

create function privado.fallo_de_campo(c privado.campos_funcion, p_valor jsonb)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  clase text := jsonb_typeof(p_valor);
  claves text[] := array['nombre', 'icono', 'orden', 'activa'] || case when c.dato is not null then array['dato'] else '{}' end;
  cuantos integer;
  fallo text;
  e jsonb;
begin
  if c.tipo = 'si_no' then
    return case when clase is distinct from 'boolean' then 'tiene que ser sí o no' end;
  elsif c.tipo = 'numero' then
    -- Sin decimales ni escritos como 5.0: quien los usa los lee como enteros.
    if clase is distinct from 'number' or p_valor #>> '{}' !~ '^-?[0-9]+$' then
      return 'tiene que ser un número entero';
    end if;
    return case when (p_valor #>> '{}')::numeric not between c.minimo and c.maximo and not (c.admite_cero and p_valor = '0')
      then format('tiene que estar entre %s y %s', c.minimo, c.maximo) || case when c.admite_cero then ', o ser 0' else '' end end;
  elsif c.tipo = 'texto' then
    return privado.fallo_de_texto(p_valor, c.minimo, c.maximo, c.patron);
  elsif c.tipo = 'elegir' then
    return case when not exists (select 1 from jsonb_array_elements(c.opciones) o where o -> 'valor' = p_valor)
      then 'no es una de las opciones' end;
  end if;

  if clase is distinct from 'array' then
    return 'tiene que ser una lista';
  end if;
  cuantos := jsonb_array_length(p_valor);
  if cuantos not between c.minimo and c.maximo then
    return format('tiene que haber entre %s y %s', c.minimo, c.maximo);
  end if;
  for e in select x from jsonb_array_elements(p_valor) x loop
    if c.tipo = 'textos' then
      fallo := privado.fallo_de_texto(e, c.letras_min, c.letras_max, c.patron);
    elsif jsonb_typeof(e) <> 'object' then
      fallo := 'cada ficha lleva ' || array_to_string(claves, ', ');
    elsif not e ?& claves or (select count(*) from jsonb_object_keys(e)) <> cardinality(claves) then
      fallo := 'cada ficha lleva ' || array_to_string(claves, ', ');
    elsif jsonb_typeof(e -> 'activa') <> 'boolean' or jsonb_typeof(e -> 'orden') <> 'number' or e ->> 'orden' !~ '^[0-9]{1,3}$'
          or jsonb_typeof(e -> 'icono') <> 'string' or e ->> 'icono' !~ '^[a-z][a-z_]{1,29}$' then
      fallo := 'hay una ficha con el icono, el orden o «activa» mal';
    else
      fallo := privado.fallo_de_texto(e -> 'nombre', c.letras_min, c.letras_max, null);
      if fallo is null and c.dato is not null then
        fallo := privado.fallo_de_texto(e -> 'dato', 1, 80, c.patron);
      end if;
    end if;
    if fallo is not null then
      return fallo;
    end if;
  end loop;
  if (select count(distinct lower(case when c.tipo = 'textos' then x #>> '{}' else x ->> 'nombre' end))
      from jsonb_array_elements(p_valor) x) < cuantos then
    return 'hay dos iguales';
  end if;
  if c.tipo = 'fichas' and (select count(*) from jsonb_array_elements(p_valor) x where (x ->> 'activa')::boolean) < c.minimo then
    return format('tiene que haber al menos %s sin apagar', c.minimo);
  end if;
  return null;
end;
$$;

revoke execute on function privado.valores_funcion, privado.en_marcha, privado.fallo_de_texto, privado.fallo_de_campo
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- La app de control
-- ---------------------------------------------------------------------------------------------

create function public.control_funciones()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.solo_admin();
  return (
    -- La versión del teléfono de su licencia, como en situacion_licencia().
    with versiones as materialized (
      select public.version_numero(d.version_app) as version, count(*) as conductores
      from public.perfiles p
      left join public.licencias l on l.usuario_id = p.id
      left join public.dispositivos d on d.id = l.dispositivo_id
      where p.rol = 'conductor'
      group by d.version_app
    )
    select jsonb_build_object(
      'conductores', (select coalesce(sum(v.conductores), 0) from versiones v),
      'funciones', (
        select coalesce(jsonb_agg(jsonb_build_object(
          'clave', f.clave, 'nombre', f.nombre, 'que_hace', f.que_hace, 'con_interruptor', f.con_interruptor, 'encendida', f.encendida,
          'desde_version', f.desde_version, 'cambiada_en', f.cambiada_en, 'en_marcha', privado.en_marcha(f.clave),
          'conductores', case when f.desde_version is not null then (
            select coalesce(sum(v.conductores), 0) from versiones v where v.version >= public.version_numero(f.desde_version)) end,
          'valores', privado.valores_funcion(f.clave),
          'campos', (
            select coalesce(jsonb_agg(jsonb_strip_nulls(to_jsonb(c) - 'funcion' - 'orden') order by c.orden), '[]')
            from privado.campos_funcion c where c.funcion = f.clave)
        ) order by f.orden), '[]')
        from public.funciones f),
      'cambios', (
        select coalesce(jsonb_agg(to_jsonb(c) - 'quien' - 'id' order by c.id desc), '[]')
        from (select * from public.funciones_cambios order by id desc limit 20) c)));
end;
$$;
comment on function public.control_funciones is
  'Solo admin: las funciones con sus valores y campos, cuántos conductores tienen una app que las entienda y los 20 últimos cambios.';

-- p_cambiada_en: la que traía control_funciones(), tal cual. p_cambios: solo lo que cambia; «encendida» es el interruptor. Volver al valor
-- anterior es mandar el «antes» del historial.
create function public.control_cambiar_funcion(p_clave text, p_cambiada_en timestamptz, p_cambios jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  f public.funciones;
  viejos jsonb;
  nuevos jsonb;
  claves text[];
  c privado.campos_funcion;
  fallo text;
  ahora timestamptz;
begin
  perform public.solo_admin();
  if jsonb_typeof(p_cambios) is distinct from 'object' then
    raise exception 'Faltan los ajustes que cambian' using errcode = 'invalid_parameter_value';
  end if;

  -- De uno en uno: dos administradores a la vez no se pisan.
  select * into f from public.funciones x where x.clave = p_clave for update;
  if not found then
    raise exception 'Esa función no existe' using errcode = 'PT404';
  end if;
  viejos := privado.valores_funcion(p_clave)
    || case when f.con_interruptor then jsonb_build_object('encendida', f.encendida) else '{}' end;
  if exists (select 1 from jsonb_object_keys(p_cambios) k where not viejos ? k) then
    raise exception 'Hay un ajuste desconocido' using errcode = 'invalid_parameter_value';
  end if;

  select array_agg(e.key) into claves from jsonb_each(p_cambios) e where viejos -> e.key is distinct from e.value;
  -- Ya está como se pide: se cortó la respuesta y se repite, o no se cambió nada.
  if claves is null then
    return public.control_funciones();
  end if;
  if f.cambiada_en is distinct from p_cambiada_en then
    raise exception 'Cambió mientras lo mirabas: actualiza la lista' using errcode = 'PT409', detail = 'cambio';
  end if;

  if 'encendida' = any (claves) then
    if jsonb_typeof(p_cambios -> 'encendida') <> 'boolean' then
      raise exception 'Encendida tiene que ser sí o no' using errcode = 'invalid_parameter_value', detail = 'encendida';
    end if;
    if p_cambios -> 'encendida' = 'true' and f.desde_version is null then
      raise exception 'Disponible más adelante' using errcode = 'PT409', detail = 'aun_no';
    end if;
  end if;
  for c in select x.* from privado.campos_funcion x where x.funcion = p_clave and x.clave = any (claves) order by x.orden loop
    fallo := privado.fallo_de_campo(c, p_cambios -> c.clave);
    if fallo is not null then
      raise exception '%: %', c.titulo, fallo using errcode = 'invalid_parameter_value', detail = c.clave;
    end if;
  end loop;

  nuevos := viejos || p_cambios;
  for c in select x.* from privado.campos_funcion x where x.funcion = p_clave and x.mayor_que is not null order by x.orden loop
    if (nuevos ->> c.clave)::integer <= (nuevos ->> c.mayor_que)::integer then
      raise exception '%: tiene que ser más de %', c.titulo, nuevos ->> c.mayor_que
        using errcode = 'invalid_parameter_value', detail = c.clave;
    end if;
  end loop;

  ahora := clock_timestamp();
  update public.funciones x
     set encendida = coalesce((nuevos ->> 'encendida')::boolean, x.encendida),
         valores = x.valores || (select coalesce(jsonb_object_agg(k, p_cambios -> k), '{}') from unnest(claves) k where k <> 'encendida'),
         cambiada_en = ahora
   where x.clave = p_clave;
  insert into public.funciones_cambios (funcion, clave, antes, despues, quien, correo, en)
  select p_clave, k, viejos -> k, nuevos -> k, auth.uid(), auth.jwt() ->> 'email', ahora from unnest(claves) k order by k;
  return public.control_funciones();
end;
$$;
comment on function public.control_cambiar_funcion is
  'Solo admin: enciende, apaga o ajusta una función, apunta quién y cuándo y devuelve lo mismo que control_funciones(). No corta nada en marcha.';

revoke execute on function public.control_funciones, public.control_cambiar_funcion from public, anon;
grant execute on function public.control_funciones, public.control_cambiar_funcion to authenticated;
