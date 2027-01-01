#!/usr/bin/env bash
# Pruebas con dos conexiones a la vez: aceptar, pedir, ofertar y cancelar en el mismo instante.
#
# Hace falta confirmar los datos para que las dos conexiones los vean, así que NO usa la nube: crea un PostgreSQL
# temporal en esta PC (sin puerto de red) y lo borra al salir. Aplica las migraciones reales con PostGIS, Auth,
# pg_cron y Realtime imitados: aquí se prueban los bloqueos y la política del canal, no las distancias.
#
# Uso: supabase/tests/simultaneas.sh     (necesita initdb, pg_ctl y psql)
set -Eeuo pipefail
cd "$(dirname "$0")"

DIR=$(mktemp -d)
# Una orden suelta que falla corta la prueba: dice dónde y qué contestó la base, aunque su salida fuera a /dev/null o a una variable.
# Las que corren de fondo no pasan por aquí: esas las mira cada prueba.
al_fallar() {
  local codigo=$1 orden=$2 i
  [ "$BASHPID" = "$$" ] || return 0
  {
    echo "✘ Se corta aquí con código $codigo: $orden"
    for ((i = 1; i < ${#FUNCNAME[@]}; i++)); do echo "  línea ${BASH_LINENO[i - 1]}, en ${FUNCNAME[i]}"; done
    if [ -s "$DIR/error" ]; then echo "Lo último que falló en psql:"; cat "$DIR/error"; fi
    echo "Lo último que apuntó el servidor:"; tail -n 20 "$DIR/registro" || true
  } >&2
}
trap 'al_fallar "$?" "$BASH_COMMAND"' ERR
trap 'pg_ctl -D "$DIR/datos" -m immediate stop >/dev/null 2>&1 || true; rm -rf "$DIR"' EXIT
initdb -D "$DIR/datos" -U postgres -A trust --no-sync --locale=C -E UTF8 >/dev/null
pg_ctl -D "$DIR/datos" -w -l "$DIR/registro" -o "-c listen_addresses='' -k $DIR -c fsync=off -c deadlock_timeout=200ms" start >/dev/null
unset PGPASSWORD PGSERVICE PGOPTIONS
export PGHOST=$DIR PGUSER=postgres PGDATABASE=postgres PGPORT=5432
sql() { psql -X -q -At -v ON_ERROR_STOP=1 "$@"; }

sql <<'SQL'
create role anon; create role authenticated; create role service_role; create role supabase_auth_admin;
create schema extensions; create schema auth; create schema cron; create schema realtime;
grant usage on schema extensions, auth, realtime to anon, authenticated;
alter default privileges in schema public grant all on tables to anon, authenticated;
create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb, raw_app_meta_data jsonb);
create table auth.sessions (id uuid primary key, user_id uuid not null references auth.users on delete cascade);
create function auth.jwt() returns jsonb language sql stable as
  $$ select nullif(current_setting('request.jwt.claims', true), '')::jsonb $$;
create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt() ->> 'sub')::uuid $$;
create extension pg_trgm with schema extensions;
create domain extensions.geography as text;
create domain extensions.geometry as text;
create function extensions.st_makepoint(float8, float8) returns text language sql immutable as $$ select $1 || ' ' || $2 $$;
create function extensions.st_setsrid(text, integer) returns text language sql immutable as $$ select $1 $$;
create function extensions.st_snaptogrid(text, float8) returns text language sql immutable as $$ select $1 $$;
create function extensions.st_distance(text, text) returns float8 language sql immutable as $$ select 0::float8 $$;
create function extensions.st_dwithin(text, text, float8) returns boolean language sql immutable as $$ select true $$;
create function extensions.st_x(text) returns float8 language sql immutable as $$ select split_part($1, ' ', 1)::float8 $$;
create function extensions.st_y(text) returns float8 language sql immutable as $$ select split_part($1, ' ', 2)::float8 $$;
create table cron.job (jobname text primary key);
create function cron.schedule(text, text, text) returns bigint language sql as $$ insert into cron.job values ($1) on conflict do nothing returning 1::bigint $$;
create table realtime.messages (topic text, extension text, payload jsonb, event text, private boolean);
alter table realtime.messages enable row level security;
grant select, insert on realtime.messages to authenticated;
create function realtime.topic() returns text language sql stable as
  $$ select nullif(current_setting('realtime.topic', true), '') $$;
create function realtime.send(jsonb, text, text, boolean) returns void language sql as
  $$ insert into realtime.messages values ($3, 'broadcast', $1, $2, $4) $$;
SQL

datos_cobro() {
  sql -c "set request.jwt.claims = '{\"app_metadata\": {\"rol\": \"admin\"}}'" -c "select public.control_datos_cobro()"
}
for f in ../migrations/*.sql; do
  # La que usan las apps instaladas: 36_abrir_funciones.sql comprueba que la nueva les contesta lo mismo, byte por byte.
  if [[ $f == *_abrir_funciones.sql ]]; then
    sql -c "do \$\$ begin execute replace(pg_get_functiondef('public.abrir_app(text, text, text)'::regprocedure),
      'FUNCTION public.abrir_app(', 'FUNCTION public.abrir_app_de_antes('); end \$\$"
  fi
  # Con datos de cobro ya puestos, como en la base de verdad: en 11d se comprueba que pasan a ser la primera tarjeta.
  if [[ $f == *_tarjetas_cobro.sql ]]; then
    sql -c "update privado.datos_cobro set tarjeta = '0000111122223333', titular = 'Titular Inventado', telefono = '50000000', whatsapp = '5350000001'"
    cobro_antes=$(datos_cobro)
  fi
  # Novedades esperando, una ya enviada, y la abrir_app de antes del reparto (S-F20): se miran en 11g y en 41_avisos_por_app.sql.
  if [[ $f == *_avisos_por_app.sql ]]; then
    sql -c "do \$\$ begin execute replace(pg_get_functiondef('public.abrir_app(text, text, text, text, bigint)'::regprocedure),
      'FUNCTION public.abrir_app(', 'FUNCTION public.abrir_app_sin_repartir('); end \$\$"
    sql -c "insert into auth.users (id) values ('00000000-0000-0000-0000-0000000410f0')" -c "insert into privado.novedades (usuario_id, tipo, texto, enviada)
      select '00000000-0000-0000-0000-0000000410f0', t, t, n = 1
      from unnest(array['tarjeta_cobro', 'pago_en_espera', 'sms_sin_leer', 'contacto_ayuda', 'referidos', 'inventado']) with ordinality x(t, n)"
    # El fallo que arregla: la misma cola para las dos. Una app recibe el aviso de control, dice que lo tiene, y la otra ya no lo encuentra.
    se_perdia=$(sql <<'SQL' | tr '\n' ' '
begin;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000410f0", "role": "authenticated"}';
delete from privado.novedades where tipo <> 'tarjeta_cobro';
select jsonb_array_length(public.mis_novedades(0));
select public.mis_novedades(1000000000);
select coalesce(jsonb_array_length(public.mis_novedades(0)), 0);
rollback;
SQL
)
  fi
  # Las listas de antes de los domicilios (8C1): 45_domicilio.sql comprueba que la app instalada recibe lo mismo.
  if [[ $f == *100000_domicilio.sql ]]; then
    sql -c "do \$\$ begin execute replace(pg_get_functiondef('public.solicitudes_cercanas()'::regprocedure),
      'FUNCTION public.solicitudes_cercanas(', 'FUNCTION public.solicitudes_cercanas_de_antes('); end \$\$"
  fi
  # Lo que se enseña y se debe, con las funciones de antes de los premios (8D2): 50_premios.sql comprueba que sin invitados es lo mismo.
  if [[ $f == *160000_premios.sql ]]; then
    sql <<'SQL'
do $$
declare f regprocedure;
begin
  foreach f in array array['public.tarifa_de(uuid)', 'privado.esperado_ahora(uuid)', 'public.esperar_pago(uuid)', 'public.mi_pago(boolean, uuid)']::regprocedure[] loop
    execute regexp_replace(pg_get_functiondef(f), '\m(tarifa_de|esperado_ahora|esperar_pago|mi_pago)\(', '\1_de_antes(', 'g');
  end loop;
end $$;
SQL
  fi
  # Un conductor con 3 viajes terminados y uno a medias, de antes de los niveles (8H1): se mira en 11q que se contaron.
  if [[ $f == *_niveles.sql ]]; then
    sql -c "insert into auth.users (id) values ('00000000-0000-0000-0000-0000000590f0')" \
      -c "insert into perfiles (id, nombre, rol) values ('00000000-0000-0000-0000-0000000590f0', 'De antes', 'conductor')" \
      -c "insert into solicitudes (id, cliente_id, conductor_id, origen, ciudad, estado, cerrada_en) select gen_random_uuid(), '00000000-0000-0000-0000-0000000590f0',
        '00000000-0000-0000-0000-0000000590f0', '-79.96 22.4', 'Pedilandia', case when n < 4 then 'completada' else 'asignada' end::estado_solicitud, now() from generate_series(1, 4) n"
  fi
  # Las primeras no pasan la revisión con la base imitada. Las nuevas sí, y la nube las revisa: sin esto, una falló solo allí.
  revisar=off; [[ ${f##*/} < 20261229110000 ]] || revisar=on
  { echo "set check_function_bodies = $revisar;"
    sed -E -e '/^create extension/d' -e '/ using gist /d' \
        -e 's/extensions\.geography\(point(, 4326)?\)/extensions.geography/g' "$f"
  } | sql -1 -f - >/dev/null
done
niveles_antes=$(sql -c "select viajes || ' ' || nivel from privado.niveles where usuario_id = '00000000-0000-0000-0000-0000000590f0'")
del_mes=$(sql -c "select viajes from privado.niveles_clientes where conductor_id = '00000000-0000-0000-0000-0000000590f0'")
sql -c "delete from solicitudes; delete from auth.users where id = '00000000-0000-0000-0000-0000000590f0'"

# c1…c4 clientes, a1 y a2 conductores.
sql <<'SQL'
insert into auth.users (id) select ('00000000-0000-0000-0000-0000000008' || s)::uuid
from unnest(array['c1', 'c2', 'c3', 'c4', 'a1', 'a2']) s;
insert into public.perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible)
select id, right(id::text, 2), case when id::text like '%a_' then 'conductor' else 'cliente' end::public.rol_usuario,
       'Pedilandia', '-79.96 22.4', now(), '+53 5 000 0000', id::text like '%a_' from auth.users;
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select id, 'moto', 'Suzuki', 'P800001', 'Roja' from public.perfiles where rol = 'conductor';
insert into public.licencias (usuario_id, hasta) select id, now() + interval '30 days' from public.perfiles;
update public.perfiles set disponible = true where rol = 'conductor';
SQL

# hablar: psql con el SQL que le llega. Primero lo que devuelve y después lo que avisa; si falla, queda también en $DIR/error.
hablar() {
  local orden dijo="$DIR/dijo.$BASHPID" r=0
  orden=$(cat)
  sql -v VERBOSITY=verbose 2>"$dijo" <<<"$orden" || r=$?
  if [ $r != 0 ]; then { echo "código $r"; cat "$dijo"; echo "$orden"; } >"$dijo.error"; mv "$dijo.error" "$DIR/error"; fi
  cat "$dijo" || true
  rm -f "$dijo"
  return $r
}
# primera: la primera línea, leyendo hasta el final. Con «head -1» psql se quedaba a veces sin a quién escribir («could not print result
# table: Broken pipe») y salía con código 3 aunque la base hubiera contestado bien.
primera() { sed -n 1p; }
# como QUIÉN ORDEN SEGUNDOS: la ejecuta como la app, con ese usuario, y la mantiene SEGUNDOS sin confirmar.
como() {
  hablar <<SQL
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000008$1", "role": "authenticated"}';
$2;
select pg_sleep(${3:-0});
commit;
SQL
}
id() { echo "80000000-0000-0000-0000-0000000000$1"; }
pedir() { como "$1" "select id from public.pedir_viaje('$(id "$2")', 22.4, -79.96, 'Pedilandia')" "${3:-0}"; }
ofertar() { como "$1" "select id from public.enviar_oferta('$(id "$2")', '$(id "$3")', 100, 'CUP')" "${4:-0}"; }
cancelar() { como "$1" "select public.cancelar_solicitud('$(id "$2")')" "${3:-0}"; }
cancelar_viaje() { como "$1" "select public.cancelar_viaje('$(id "$2")')" "${3:-0}"; }
llegar() { como "$1" "select public.ya_llegue('$(id "$2")')" "${3:-0}"; }
# avisos CANAL: cuántos hay de cada evento en ese canal
avisos() {
  sql -c "select coalesce(string_agg(event || '=' || n, ' ' order by event), 'ninguno') from
    (select event, count(*) n from realtime.messages where topic like '$1:%$2' group by event) x"
}
aceptar() { como "$1" "select id from public.aceptar_oferta('$(id "$2")')" "${3:-0}"; }

fallos=0
# igual NOMBRE ESPERADO OBTENIDO
igual() {
  if [ "$2" = "$3" ]; then echo "✔ $1"; else echo "✘ $1: esperaba «$2» y hubo «$3»"; fallos=$((fallos + 1)); fi
}
# espera_a SUCESO: hasta 2 s a que una conexión esté parada en él (PgSleep: la primera ya hizo lo suyo).
espera_a() {
  for _ in $(seq 20); do
    [ "$(sql -c "select count(*) from pg_stat_activity where '$1' in (wait_event, wait_event_type)")" = 0 ] || return 0
    sleep 0.1
  done
}
# a_la_vez ORDEN1 ORDEN2: la segunda llega con la primera sin confirmar. Deja lo que dice cada una en $DIR/1 y $DIR/2.
a_la_vez() {
  eval "$1" >"$DIR/1" 2>&1 & local uno=$!
  espera_a PgSleep
  eval "$2" >"$DIR/2" 2>&1 & local dos=$!
  espera_a Lock
  esperando=$(sql -c "select count(*) from pg_stat_activity where wait_event_type = 'Lock'")
  wait $uno && r1=bien || r1=error
  wait $dos && r2=bien || r2=error
  codigo=$(grep -ohE 'ERROR: +[0-9A-Z]{5}' "$DIR/1" "$DIR/2" | grep -oE '[0-9A-Z]{5}$' | sort -u | tr '\n' ' ' || true)
}

# 1. El mismo pedido dos veces a la vez: uno solo, y los dos reciben la misma respuesta.
a_la_vez "pedir c1 c1 3" "pedir c1 c1"
igual "mismo pedido a la vez" "bien bien 1 1" "$r1 $r2 $esperando $(sql -c 'select count(*) from solicitudes')"

# 2. Dos pedidos distintos del mismo cliente a la vez: gana uno.
a_la_vez "pedir c2 c2 3" "pedir c2 d2"
igual "dos pedidos del mismo cliente" "bien error PT409 1" \
  "$r1 $r2 $codigo$(sql -c "select count(*) from solicitudes where cliente_id::text like '%c2'")"

# 3. La misma oferta dos veces a la vez.
a_la_vez "ofertar a1 f1 c1 3" "ofertar a1 f1 c1"
igual "misma oferta a la vez" "bien bien 1 1" "$r1 $r2 $esperando $(sql -c 'select count(*) from ofertas')"

# 4. Dos ofertas de la misma solicitud aceptadas a la vez: gana la primera.
ofertar a2 f2 c1 >/dev/null
a_la_vez "aceptar c1 f1 3" "aceptar c1 f2"
igual "dos aceptaciones de una solicitud" "bien error PT409 1 aceptada,rechazada a1" "$r1 $r2 $codigo$esperando $(sql -c \
  "select string_agg(estado::text, ',' order by id) from ofertas") $(sql -c "select right(conductor_id::text, 2) from solicitudes where estado = 'asignada'")"

# 5. Dos clientes aceptan a la vez al mismo conductor (a2, libre): solo uno se lo queda (45 min).
pedir c3 c3 >/dev/null
ofertar a2 f3 c2 >/dev/null
ofertar a2 f4 c3 >/dev/null
a_la_vez "aceptar c2 f3 3" "aceptar c3 f4"
igual "dos clientes y un conductor" "bien error PT409 1 1" "$r1 $r2 $codigo$esperando $(sql -c \
  "select count(*) from solicitudes where estado = 'asignada' and conductor_id::text like '%a2'")"

# 6. La misma aceptación dos veces a la vez: las dos reciben el viaje.
sql -c "update solicitudes set estado = 'completada' where estado = 'asignada'"
a_la_vez "aceptar c3 f4 3" "aceptar c3 f4"
igual "misma aceptación a la vez" "bien bien 1 $(id c3)" "$r1 $r2 $esperando $(head -1 "$DIR/2")"

# 7. Ofertar mientras el cliente acepta otra: llega tarde y se rechaza.
sql -c "update solicitudes set estado = 'completada' where estado = 'asignada'"
pedir c4 c4 >/dev/null
ofertar a1 f5 c4 >/dev/null
a_la_vez "aceptar c4 f5 3" "ofertar a2 f6 c4"
igual "oferta durante la aceptación" "bien error PT404 1" "$r1 $r2 $codigo$esperando"

# 8. Muchas vueltas cruzadas sin esperas: nunca hay bloqueo mutuo ni dos viajes a la vez para un conductor.
sql -c "update solicitudes set estado = 'completada' where estado = 'asignada'"
malas=0
for v in 1 2 3 4 5 6 7 8; do
  sql -c "delete from solicitudes"
  for c in 1 2 3 4; do
    pedir c$c c$c >/dev/null
    ofertar a1 a$c c$c >/dev/null
    ofertar a2 b$c c$c >/dev/null
  done
  : >"$DIR/vueltas"
  for c in 1 2 3 4; do
    aceptar c$c a$c >>"$DIR/vueltas" 2>&1 &
    aceptar c$c b$c >>"$DIR/vueltas" 2>&1 &
  done
  # Solo los de esta vuelta: el servidor no es hijo de este script.
  wait
  n=$(sql -c "select count(*) || ' ' || count(distinct conductor_id) from solicitudes where estado = 'asignada'")
  if [ "$n" != "2 2" ] || grep -q 40P01 "$DIR/vueltas"; then malas=$((malas + 1)); echo "  vuelta $v: $n"; fi
done
igual "8 vueltas de 8 aceptaciones cruzadas" 0 "$malas"

# 9. Aceptar y cancelar a la vez. Si va antes la aceptación, se cancela ya asignado y el conductor recibe los dos avisos.
preparar() {
  sql -c "delete from solicitudes; delete from realtime.messages"
  pedir c1 c1 >/dev/null; ofertar a1 f1 c1 >/dev/null; ofertar a2 f2 c1 >/dev/null
}
estado() { sql -c "select concat_ws(' ', estado, cancelada_por, right(conductor_id::text, 2)) from solicitudes"; }
preparar
a_la_vez "aceptar c1 f1 3" "cancelar c1 c1"
igual "aceptar y, a la vez, cancelar" "bien bien 1 cancelada cliente a1 · viaje=2 · ninguno" \
  "$r1 $r2 $esperando $(estado) · $(avisos conductor a1) · $(avisos conductor a2)"
preparar
a_la_vez "cancelar c1 c1 3" "aceptar c1 f1"
igual "cancelar y, a la vez, aceptar" "bien error PT409 1 cancelada cliente · ninguno" \
  "$r1 $r2 $codigo$esperando $(estado) · $(avisos conductor a1)"

# 10. Cancelan los dos a la vez: cuenta el primero, el segundo no hace nada y solo sale un aviso.
preparar; aceptar c1 f1 >/dev/null
a_la_vez "cancelar c1 c1 3" "cancelar_viaje a1 c1"
igual "cancelan los dos, primero el cliente" "bien bien 1 cancelada cliente a1 · viaje=2 · ofertas=2" \
  "$r1 $r2 $esperando $(estado) · $(avisos conductor a1) · $(avisos cliente c1)"
preparar; aceptar c1 f1 >/dev/null
a_la_vez "cancelar_viaje a1 c1 3" "cancelar c1 c1"
igual "cancelan los dos, primero el conductor" "bien bien 1 cancelada conductor a1 · viaje=1 · ofertas=2 viaje=1" \
  "$r1 $r2 $esperando $(estado) · $(avisos conductor a1) · $(avisos cliente c1)"
igual "aviso de viaje pequeño" '{"solicitud": "'"$(id c1)"'"}' \
  "$(sql -c "select distinct payload from realtime.messages where event = 'viaje'")"

# 10a. Varios viajes acordados (N1). acordados N: N de c1, cada uno a una hora y sin nadie que los lleve.
acordados() {
  sql -c "delete from solicitudes; delete from realtime.messages" -c "insert into solicitudes (id, cliente_id, origen, ciudad, estado, recogida_en)
    select gen_random_uuid(), '00000000-0000-0000-0000-0000000008c1', '-79.96 22.4', 'Pedilandia', 'asignada', now() + make_interval(hours => 2 * n) from generate_series(1, $1) n"
}
cuantos() { sql -c "select string_agg(estado || '=' || n, ' ' order by estado) from (select estado, count(*) n from solicitudes group by 1) x"; }
acordados 2; pedir c1 c1 >/dev/null; ofertar a1 f1 c1 >/dev/null; ofertar a2 f2 c1 >/dev/null
a_la_vez "aceptar c1 f1 3" "aceptar c1 f2"
igual "el tercero, aceptado dos veces a la vez" "bien error PT409 1 asignada=3" "$r1 $r2 $codigo$esperando $(cuantos)"
# Pide otro mientras acepta el tercero: entra, pero ya no se puede aceptar.
acordados 2; pedir c1 c1 >/dev/null; ofertar a1 f1 c1 >/dev/null
a_la_vez "aceptar c1 f1 3" "pedir c1 d1"
igual "pedir otro mientras acepta el tercero" "bien bien 1 abierta=1 asignada=3" "$r1 $r2 $esperando $(cuantos)"
ofertar a2 f3 d1 >/dev/null
igual "y el cuarto no se acepta" "PT409 abierta=1 asignada=3" "$(aceptar c1 f3 | grep -oE 'PT409' | sed -n 1p) $(cuantos)"

# 10b. Rechazar solo las vistas mientras llega otra oferta: la nueva se queda.
sql -c "delete from solicitudes; delete from realtime.messages"
pedir c1 c1 >/dev/null; ofertar a1 f1 c1 >/dev/null
a_la_vez "ofertar a2 f2 c1 3" "como c1 \"select public.rechazar_ofertas('$(id c1)', array['$(id f1)']::uuid[])\""
igual "rechazar las vistas mientras llega otra" "bien bien 1 rechazada,enviada" \
  "$r1 $r2 $esperando $(sql -c "select string_agg(estado::text, ',' order by id) from ofertas")"

# 10c. «Ya llegué» dos veces a la vez: una sola hora y un solo aviso. Y a la vez que cancela el cliente.
preparar; aceptar c1 f1 >/dev/null
a_la_vez "llegar a1 c1 3" "llegar a1 c1"
igual "«Ya llegué» dos veces a la vez" "bien bien 1 iguales · ofertas=2 viaje=1" \
  "$r1 $r2 $esperando $([ "$(head -1 "$DIR/1")" = "$(head -1 "$DIR/2")" ] && echo iguales) · $(avisos cliente c1)"
preparar; aceptar c1 f1 >/dev/null
a_la_vez "cancelar c1 c1 3" "llegar a1 c1"
igual "cancelar y, a la vez, «Ya llegué»" "bien error PT409 1 cancelada cliente a1 · ofertas=2" \
  "$r1 $r2 $codigo$esperando $(estado) · $(avisos cliente c1)"

# 10d. Terminar avisa a la otra parte, una vez.
preparar; aceptar c1 f1 >/dev/null
como c1 "select public.terminar_viaje('$(id c1)')" >/dev/null; como a1 "select public.terminar_viaje('$(id c1)')" >/dev/null
igual "termina el cliente y repite el conductor" "completada a1 · viaje=2 · ofertas=2" \
  "$(estado) · $(avisos conductor a1) · $(avisos cliente c1)"
preparar; aceptar c1 f1 >/dev/null
como a1 "select public.terminar_viaje('$(id c1)')" >/dev/null
igual "termina el conductor" "completada a1 · viaje=1 · ofertas=2 viaje=1" \
  "$(estado) · $(avisos conductor a1) · $(avisos cliente c1)"

# 10e. Pedir a un conductor concreto dos veces a la vez: un pedido, un minuto y un solo aviso para él; el otro, ninguno.
sql -c "delete from solicitudes; delete from realtime.messages"
ficha=$(como a1 "select public.activar_ficha(true)" | primera)
pedir_a() { como "$1" "select preferente_hasta from public.pedir_viaje('$(id "$2")', 22.4, -79.96, 'Pedilandia', p_ficha => '$ficha')" "${3:-0}"; }
a_la_vez "pedir_a c1 c1 3" "pedir_a c1 c1"
igual "mismo pedido a un conductor, a la vez" "bien bien 1 iguales 1 · pedido=1 · ninguno" \
  "$r1 $r2 $esperando $([ -n "$(head -1 "$DIR/1")" ] && [ "$(head -1 "$DIR/1")" = "$(head -1 "$DIR/2")" ] && echo iguales) $(sql -c \
  'select count(*) from pedidos_preferidos') · $(avisos conductor a1) · $(avisos conductor a2)"
igual "los demás no ofertan en ese minuto" "PT404" "$(ofertar a2 f2 c1 | grep -oE 'PT404')"

# 10f. Activar la ficha dos veces a la vez: la misma para las dos.
como a2 "select public.activar_ficha(false)" >/dev/null
a_la_vez "como a2 'select public.activar_ficha(true)' 3" "como a2 'select public.activar_ficha(true)'"
igual "misma ficha a la vez" "bien bien 1 iguales" \
  "$r1 $r2 $esperando $([ -n "$(head -1 "$DIR/1")" ] && [ "$(head -1 "$DIR/1")" = "$(head -1 "$DIR/2")" ] && echo iguales)"

# 10g. El tope de búsquedas no se pasa buscando a la vez: con 25 gastadas, de 12 simultáneas entran 5.
buscar() { como "$1" "select public.buscar_conductor('P999999')" "${2:-0}"; }
sql -c "insert into busquedas_conductor select id, array_fill(now(), array[25]) from perfiles where id::text like '%c1'"
: >"$DIR/busquedas"
for _ in $(seq 12); do buscar c1 >>"$DIR/busquedas" 2>&1 & done
wait
igual "12 búsquedas a la vez con 5 libres" "7 rechazadas, 30 apuntadas" \
  "$(grep -c PT409 "$DIR/busquedas") rechazadas, $(sql -c "select cardinality(momentos) from busquedas_conductor") apuntadas"

# 10h. Guardar a un conductor mientras él se quita de todos: gane quien gane, no queda guardado.
preparar; aceptar c1 f1 >/dev/null; como c1 "select public.terminar_viaje('$(id c1)')" >/dev/null
a_la_vez "como c1 \"select public.guardar_conductor('$(id c1)')\" 3" "como a1 'select public.permitir_guardarme(false)'"
igual "guardar y, a la vez, no dejarse" "bien bien 1 0" "$r1 $r2 $esperando $(sql -c 'select count(*) from conductores_guardados')"
como a1 'select public.permitir_guardarme(true)' >/dev/null
a_la_vez "como a1 'select public.permitir_guardarme(false)' 3" "como c1 \"select public.guardar_conductor('$(id c1)')\""
igual "no dejarse y, a la vez, guardar" "bien error PT409 1 0" "$r1 $r2 $codigo$esperando $(sql -c 'select count(*) from conductores_guardados')"
como a1 'select public.permitir_guardarme(true)' >/dev/null
a_la_vez "como c1 \"select public.guardar_conductor('$(id c1)')\" 3" "como c1 \"select public.guardar_conductor('$(id c1)')\""
igual "guardar dos veces a la vez" "bien bien 1" "$r1 $r2 $(sql -c 'select count(*) from conductores_guardados')"
preparar; aceptar c1 f1 >/dev/null

# 11. Avisos: con las políticas reales, cada uno lee solo su canal y nadie envía.
leer() { como "$1" "set local realtime.topic = '$2:00000000-0000-0000-0000-0000000008$3'; select count(*) > 0 from realtime.messages where topic = realtime.topic()" | primera; }
igual "canal de cliente: propio, ajeno y de conductor" "t f f" \
  "$(leer c1 cliente c1) $(leer c2 cliente c1) $(leer a1 cliente c1)"
igual "canal de conductor: propio, ajeno y de cliente" "t f f" \
  "$(leer a1 conductor a1) $(leer a2 conductor a1) $(leer c1 conductor a1)"
igual "nadie envía por el canal" "1" "$(como c1 "insert into realtime.messages (topic, extension) values ('x', 'broadcast')" | grep -c 42501)"
igual "aviso de ofertas pequeño" '{"solicitud": "'"$(id c1)"'"}' "$(sql -c "select distinct payload from realtime.messages where event = 'ofertas'")"

# 11a. Domicilios (8C1): el mismo circuito, así que las mismas garantías. Encendidos solo para esto.
igual "domicilio nace apagado y ya se puede encender" "f f" "$(sql -c "select concat_ws(' ', encendida::text::char, (desde_version is null)::text::char) from funciones where clave = 'domicilio'")"
sql -c "update funciones set encendida = true, desde_version = '0.3.0' where clave = 'domicilio'" \
  -c "insert into dispositivos (usuario_id, instalacion_id, version_app) select id, 'domicilio-' || right(id::text, 2), '0.3.0' from perfiles"
domicilio() {
  como "$1" "select id from public.pedir_domicilio('$(id "$2")', 22.4, -79.96, 'Pedilandia', p_destino_lat => 22.41, p_destino_lon => -79.97,
    p_domicilio => '{\"tipo\": \"Paquete\", \"tamano\": \"Una caja\", \"recibe\": \"Marta\", \"telefono\": \"50000000\", \"paga\": \"manda\"}')" "${3:-0}"
}
hay() { sql -c "select (select count(*) from solicitudes) || ' ' || (select count(*) from domicilios)"; }
de_cero() { sql -c "delete from solicitudes; delete from realtime.messages"; }
de_cero
a_la_vez "domicilio c1 c1 1" "domicilio c1 c1"
igual "el mismo domicilio dos veces a la vez" "bien bien 1 · 1 1" "$r1 $r2 $esperando · $(hay)"
de_cero
a_la_vez "domicilio c1 c1 1" "pedir c1 d1"
igual "un domicilio y un viaje del mismo cliente a la vez" "bien error PT409 1 · 1 1" "$r1 $r2 $codigo$esperando · $(hay)"
de_cero
a_la_vez "pedir c1 d1 1" "domicilio c1 c1"
igual "y al revés, sin dejar nada a medias" "bien error PT409 1 · 1 0" "$r1 $r2 $codigo$esperando · $(hay)"
de_cero
domicilio c1 c1 >/dev/null; ofertar a1 f1 c1 >/dev/null; ofertar a2 f2 c1 >/dev/null
a_la_vez "aceptar c1 f1 1" "aceptar c1 f2"
igual "dos conductores y un domicilio" "bien error PT409 1 · asignada a1 · viaje=1 · ninguno" \
  "$r1 $r2 $codigo$esperando · $(estado) · $(avisos conductor a1) · $(avisos conductor a2)"
de_cero
domicilio c1 c1 >/dev/null; pedir c2 c2 >/dev/null; ofertar a1 f1 c1 >/dev/null; ofertar a1 f2 c2 >/dev/null
a_la_vez "aceptar c1 f1 1" "aceptar c2 f2"
igual "un conductor con un domicilio y un viaje a la vez" "bien error PT409 1 1" "$r1 $r2 $codigo$esperando $(sql -c "select count(*) from solicitudes where estado = 'asignada'")"
# Entregarlo (8C2). en_marcha: c1 lo pide y a1 lo lleva. el_codigo N: el suyo más N.
en_marcha() { de_cero; domicilio c1 c1 >/dev/null; ofertar a1 f1 c1 >/dev/null; aceptar c1 f1 >/dev/null; sql -c "delete from realtime.messages"; }
el_codigo() { sql -c "select lpad(((codigo::integer + ${1:-0}) % 10000)::text, 4, '0') from domicilios"; }
recoger() { como a1 "select public.recogido('$(id c1)')" "${1:-0}"; }
entregar() { como a1 "select public.entregar('$(id c1)', $1)" "${2:-0}"; }
quedo() { sql -c "select concat_ws(' ', s.estado, d.entrega, d.motivo, cardinality(d.codigos_mal), (d.recogido_en is not null)::text) from solicitudes s join domicilios d on d.solicitud_id = s.id"; }
en_marcha
a_la_vez "recoger 1" "recoger"
igual "recogido dos veces a la vez" "bien bien 1 · asignada true · viaje=1" "$r1 $r2 $esperando · $(quedo) · $(avisos cliente c1)"
en_marcha
a_la_vez "recoger 1" "cancelar c1 c1"
igual "recogido y, a la vez, cancelar" "bien error PT409 1 · asignada true" "$r1 $r2 $codigo$esperando · $(quedo)"
en_marcha
a_la_vez "cancelar c1 c1 1" "recoger"
igual "y al revés" "bien error PT409 1 · cancelada false" "$r1 $r2 $codigo$esperando · $(quedo)"
en_marcha
bueno=$(el_codigo) malo=$(el_codigo 1) otro_malo=$(el_codigo 2)
a_la_vez "entregar \"'$malo'\" 1" "entregar \"'$malo'\""
igual "el mismo código malo dos veces a la vez gasta un intento" "bien bien 1 · asignada 1 false" "$r1 $r2 $esperando · $(quedo)"
a_la_vez "entregar \"'$otro_malo'\" 1" "entregar \"'$bueno'\""
igual "uno malo y, a la vez, el bueno" "bien bien 1 · completada entregado 2 false · viaje=1" "$r1 $r2 $esperando · $(quedo) · $(avisos cliente c1)"
en_marcha
bueno=$(el_codigo)
a_la_vez "entregar \"'$bueno'\" 1" "entregar \"null, 'no_contesta', 60\""
igual "entregado con código y, a la vez, sin él" "bien bien 1 · completada entregado false · viaje=1" "$r1 $r2 $esperando · $(quedo) · $(avisos cliente c1)"
en_marcha
# Borrar no espera a quien lo está entregando: salta ese y lo borra en la pasada siguiente.
sql -c "update solicitudes set recogida_en = now() - interval '9 days', creada_en = now() - interval '9 days'"
entregar "null, 'no_contesta', 777600" 3 >/dev/null & lento=$!
espera_a PgSleep
r=$(sql -c "set statement_timeout = '1500ms'; select privado.olvidar_domicilios()")
wait $lento
sql -c "update solicitudes set cerrada_en = now() - interval '8 days'"
igual "borrar los datos de uno ocupado" "0 1 0" "$r $(sql -c "select privado.olvidar_domicilios()") $(sql -c "select privado.olvidar_domicilios()")"
de_cero
sql -c "update funciones set encendida = false where clave = 'domicilio'; delete from dispositivos"
for f in 45_domicilio 46_entrega_domicilio; do
  if sql -f $f.sql >"$DIR/$f" 2>&1; then grep -E '✔|bytes' "$DIR/$f"; else echo "✘ $f.sql"; cat "$DIR/$f"; fallos=$((fallos + 1)); fi
done

# 11a. Auxilio (8E1). a1 pide; a2 y a3, que solo está aquí, pueden ir. Encendido solo para esto.
igual "auxilio nace apagado y aún no se puede encender" "f t" "$(sql -c "select concat_ws(' ', encendida::text::char, (desde_version is null)::text::char) from funciones where clave = 'auxilio'")"
sql <<'SQL'
insert into auth.users (id) values ('00000000-0000-0000-0000-0000000008a3');
insert into perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible)
values ('00000000-0000-0000-0000-0000000008a3', 'a3', 'conductor', 'Pedilandia', '-79.96 22.4', now(), '+53 5 000 0000', true);
insert into vehiculos (conductor_id, tipo, marca, chapa, color) values ('00000000-0000-0000-0000-0000000008a3', 'moto', 'Suzuki', 'P800003', 'Roja');
insert into licencias (usuario_id, hasta) values ('00000000-0000-0000-0000-0000000008a3', now() + interval '30 days') on conflict do nothing;
update perfiles set disponible = true, quiere_ayudar = true, ubicacion_en = now() where rol = 'conductor';
update funciones set encendida = true, desde_version = '0.3.0', valores = '{"aux_dia": 20}' where clave = 'auxilio';
insert into dispositivos (usuario_id, instalacion_id, version_app) select id, 'auxilio-' || right(id::text, 2), '0.3.0' from perfiles where rol = 'conductor';
SQL
socorro() { como "$1" "select public.pedir_auxilio('$(id "$2")', 'Ponche', null, true, 22.4, -79.96) ->> 'estado'" "${3:-0}"; }
va() { como "$1" "select public.voy('$(id "$2")') ->> 'estado'" "${3:-0}"; }
deja() { como "$1" "select public.dejar_auxilio('$(id "$2")')" "${3:-0}"; }
cierra() { como "$1" "select public.cerrar_auxilio('$(id "$2")', p_cancelar => ${4:-false})" "${3:-0}"; }
como_va() { sql -c "select coalesce(string_agg(concat_ws(' ', estado, right(ayuda_id::text, 2)), ',' order by id), 'nada') from auxilios"; }
sin_auxilios() { sql -c "delete from auxilios; delete from realtime.messages"; }
a_la_vez "socorro a1 b1 1" "socorro a1 b1"
igual "la misma ayuda dos veces a la vez" "bien bien 1 · buscando · auxilio=1" "$r1 $r2 $esperando · $(como_va) · $(avisos conductor a2)"
a_la_vez "va a2 b1 1" "va a3 b1"
igual "dos «Voy» a la vez: gana uno" "bien error PT409 1 · en_camino a2 · auxilio=1" "$r1 $r2 $codigo$esperando · $(como_va) · $(avisos conductor a1)"
a_la_vez "deja a2 b1 1" "va a3 b1"
igual "«No puedo ir» y, a la vez, otro «Voy»" "bien bien 1 · en_camino a3" "$r1 $r2 $esperando · $(como_va)"
a_la_vez "cierra a1 b1 1 true" "deja a3 b1"
igual "cancelar y, a la vez, «No puedo ir»" "bien bien 1 · cancelado a3" "$r1 $r2 $esperando · $(como_va)"
sin_auxilios; socorro a1 b1 >/dev/null
a_la_vez "cierra a1 b1 1" "va a2 b1"
igual "cancelar y, a la vez, «Voy»" "bien error PT409 1 · cancelado" "$r1 $r2 $codigo$esperando · $(como_va)"
sin_auxilios; socorro a1 b1 >/dev/null
a_la_vez "va a2 b1 1" "socorro a2 b2"
igual "ir y pedir a la vez, la misma persona" "bien error PT409 1 · en_camino a2" "$r1 $r2 $codigo$esperando · $(como_va)"
a_la_vez "cierra a1 b1 1" "cierra a2 b1"
igual "terminan los dos a la vez, un aviso" "bien bien 1 · terminado a2 · auxilio=2" "$r1 $r2 $esperando · $(como_va) · $(avisos conductor a2)"
sin_auxilios; socorro a1 b1 >/dev/null; socorro a2 b2 >/dev/null
a_la_vez "va a3 b1 1" "va a3 b2"
igual "la misma persona a dos ayudas a la vez" "bien error PT409 1 · en_camino a3,buscando" "$r1 $r2 $codigo$esperando · $(como_va)"
# Caducar no espera a quien lo está cerrando.
sql -c "update auxilios set caduca_en = now() - interval '1 minute'"
cierra a1 b1 3 >/dev/null & lento=$!
espera_a PgSleep
r=$(sql -c "set statement_timeout = '1500ms'; select privado.caducar_auxilios()")
wait $lento
igual "caducar con uno ocupado" "1 0 · terminado a3,caducado" "$r $(sql -c "select privado.caducar_auxilios()") · $(como_va)"
sin_auxilios
sql -c "update funciones set encendida = false, desde_version = null, valores = '{}' where clave = 'auxilio'; delete from dispositivos;
  delete from auth.users where id::text like '%08a3'; update perfiles set quiere_ayudar = false"
if sql -f 48_auxilio.sql >"$DIR/48" 2>&1; then grep -E '✔|bytes' "$DIR/48"; else echo "✘ 48_auxilio.sql"; cat "$DIR/48"; fallos=$((fallos + 1)); fi

# 11b. Dos que se registran a la vez con el mismo número: solo uno queda por revisar.
registrarse() { como "$1" "select id from public.completar_registro('conductor', '+53 5 777 0001', true, 'MZ', 'P7$2', 'Gris', 'moto', 1)" "${3:-0}"; }
a_la_vez "registrarse c3 001 1" "registrarse c4 002"
igual "mismo número a la vez" "1 1" "$(sql -c "select (select count(*) from telefonos_usados t join perfiles p on p.id = t.usuario_id
  where p.id in ('00000000-0000-0000-0000-0000000008c3', '00000000-0000-0000-0000-0000000008c4')) || ' ' ||
  (select count(*) from revisiones where tipo = 'telefono_repetido'
   and usuario_id in ('00000000-0000-0000-0000-0000000008c3', '00000000-0000-0000-0000-0000000008c4'))")"

# 11c. La app de control: alargar dos veces a la vez cuenta una, y quien abre la app durante la desactivación en bloque se salva.
control() {
  hablar <<SQL
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000008c2", "role": "authenticated", "app_metadata": {"rol": "admin"}}';
$1;
select pg_sleep(${2:-0});
commit;
SQL
}
a1="'00000000-0000-0000-0000-0000000008a1'"
sql -c "update ajustes set cobro_desde = now(); update licencias set conductor_desde = desde where usuario_id = $a1"
alargar="select public.control_alargar($a1, '$(sql -c "select actualizado_en from licencias where usuario_id = $a1")', 10) ->> 'vence'"
a_la_vez "control \"$alargar\" 1" "control \"$alargar\""
igual "alargar dos veces a la vez" "bien error PT409 1 1" "$r1 $r2 $codigo$esperando $(sql -c "select count(*) from licencias_cambios where usuario_id = $a1")"
sql -c "update ajustes set cobro_desde = null; delete from solicitudes; delete from contactos; delete from eventos_uso; delete from dispositivos;
  update perfiles set creado_en = now() - interval '60 days', ubicacion_en = null, disponible = false"
a_la_vez "como a1 \"select public.registrar_inicio('telefono-a1')\" 1" \
  "control \"select resultado from public.control_desactivar_en_bloque(gen_random_uuid(), array[$a1]::uuid[], 'sin7', 'No la usa')\""
igual "abrir la app mientras se desactiva" "bien bien 1 usada" "$r1 $r2 $esperando $(head -1 "$DIR/2")"
sql -c "update perfiles set ubicacion_en = now(), disponible = rol = 'conductor'"

# 11c. La tarjeta que ya estaba pasa a ser la primera (8B6), y la app de control instalada recibe lo mismo, letra por letra.
igual "la tarjeta de antes, la primera" "Principal 3333 50000000 · 1 · $cobro_antes" "$(sql -c "select concat_ws(' ', nombre, cifras, telefono) || ' · ' || orden
  from privado.tarjetas_cobro where retirada_en is null") · $(datos_cobro)"

# 11d. Pagos. a1 y a2 en pausa por no pagar, con teléfonos distintos y una tarifa de 500 cada 30 días. Todo inventado.
sql >/dev/null <<'SQL'
update perfiles set telefono = '+53 5 800 000' || right(id::text, 1) where rol = 'conductor' and id::text like '%a_';
update ajustes set cobro_desde = now() - interval '60 days', minimo_nuevo = 0, minimo_mes = 0;
update privado.telefonos_desde set desde = now() - interval '60 days';
update privado.tarjetas_cobro set id = '80000000-0000-0000-0000-0000000000f3', titular = null;
delete from privado.contactos_ayuda;
insert into tarifas (id, nombre, importe, cada_dias, general) values ('80000000-0000-0000-0000-0000000000e1', 'Normal', 500, 30, true),
  ('80000000-0000-0000-0000-0000000000e2', 'Otra', 300, 30, false);
SQL
sin_pagos() {
  sql -c "update ajustes set pago_automatico = $1; delete from privado.esperas_pago; delete from pagos; delete from avisos_pago; delete from pagos_esperados;
    update licencias set tipo = 'prueba', estado = 'activa', causa = null, sin_prueba = false, desde = now() - interval '50 days',
      conductor_desde = now() - interval '50 days', hasta = now() - interval '10 days'
    where usuario_id in (select id from perfiles where rol = 'conductor'); delete from licencias_cambios"
}
# sms N [TELÉFONO]: un mensaje · llega LOTE: lo manda la app de control
sms() {
  echo "{\"id\": \"81000000-0000-0000-0000-00000000000$1\", \"numero\": \"FALSO0000000$1\", \"importe\": 500, \"fecha\": \"$(TZ=America/Havana date +%F)\", \"cuenta\": \"3333\"${2:+, \"telefono\": \"$2\"}}"
}
llega() { control "select public.control_recibir_sms('[$1]')" "${2:-0}"; }
pago() { echo "'81000000-0000-0000-0000-00000000000$1'"; }
# días que le quedan a cada uno, y cómo está cada pago
dias() { sql -c "select string_agg(right(usuario_id::text, 2) || '=' || round(extract(epoch from hasta - now()) / 86400), ' ' order by usuario_id)
  from licencias where usuario_id::text like '%8a_'"; }
pagos() { sql -c "select coalesce(string_agg(concat_ws(' ', right(numero, 1), estado, right(usuario_id::text, 2)), ', ' order by numero), 'ninguno') from pagos"; }

sin_pagos false; llega "$(sms 1 58000001)" >/dev/null
# marca N: lo que devuelve la app al decidir ese pago, tal como lo ve ahora
marca() { echo "'$(sql -c "select cambiada_en from pagos where id = $(pago "$1")")'"; }
confirma="control \"select public.control_confirmar_pago($(pago 1), $a1, $(marca 1))\""
a_la_vez "$confirma 1" "$confirma"
igual "confirmar dos veces a la vez" "bien error PT409 1 · a1=30 a2=-10 · 1" "$r1 $r2 $codigo$esperando · $(dias) · $(sql -c "select count(*) from pagos_cambios")"
deshace="control \"select public.control_deshacer_pago($(pago 1), $(marca 1), 'Sin querer')\""
a_la_vez "$deshace 1" "$deshace"
igual "deshacer dos veces a la vez" "bien error PT409 1 · a1=-10 a2=-10 · 2" "$r1 $r2 $codigo$esperando · $(dias) · $(sql -c "select count(*) from pagos_cambios")"
confirma="control \"select public.control_confirmar_pago($(pago 1), $a1, $(marca 1))\""
a_la_vez "$confirma 1" "control \"select public.control_rechazar_pago($(pago 1), $(marca 1), 'No es')\""
igual "confirmar y, a la vez, rechazar" "bien error PT409 1 · a1=30 a2=-10" "$r1 $r2 $codigo$esperando · $(dias)"

sin_pagos true
a_la_vez "llega '$(sms 1 58000001)' 1" "llega '$(sms 1 58000001)'"
igual "el mismo SMS a la vez" "bien bien 1 · 1 confirmado a1 · a1=30 a2=-10" "$r1 $r2 $esperando · $(pagos) · $(dias)"

# pago_a_mano MODO: qué vale el número que da el conductor (8B17). Sin nada, el valor inicial.
pago_a_mano() { sql -v modo="${1:-}" <<<"update funciones set valores = case when :'modo' = '' then '{}' else jsonb_build_object('pago_a_mano', :'modo') end where clave = 'pago'"; }
# El SMS no trae teléfono: solo se unen si uno ve al otro, llegue antes el que llegue.
pago_a_mano solo
sin_pagos true
a_la_vez "llega '$(sms 1)' 1" "como a1 \"select public.avisar_pago('FALSO00000001')\""
igual "SMS y, a la vez, aviso" "bien bien 1 · 1 confirmado a1 · a1=30 a2=-10" "$r1 $r2 $esperando · $(pagos) · $(dias)"
sin_pagos true
a_la_vez "como a1 \"select public.avisar_pago('FALSO00000001')\" 1" "llega '$(sms 1)'"
igual "aviso y, a la vez, SMS" "bien bien 1 · 1 confirmado a1 · a1=30 a2=-10" "$r1 $r2 $esperando · $(pagos) · $(dias)"

# El mismo número, dicho por dos: antes de llegar el SMS no es de ninguno; si ya había llegado, del primero, y al otro se le rechaza.
sin_pagos true
a_la_vez "como a1 \"select public.avisar_pago('FALSO00000001')\" 1" "como a2 \"select public.avisar_pago('FALSO00000001')\""
llega "$(sms 1)" >/dev/null
igual "un número de dos y luego el SMS" "bien bien 1 · 1 por_revisar · a1=-10 a2=-10" "$r1 $r2 $esperando · $(pagos) · $(dias)"
sin_pagos true; llega "$(sms 1)" >/dev/null
a_la_vez "como a1 \"select public.avisar_pago('FALSO00000001')\" 1" "como a2 \"select public.avisar_pago('FALSO00000001')\""
igual "el SMS y luego dos a la vez" "bien bien 1 · 1 confirmado a1 · a1=30 a2=-10 · 1" "$r1 $r2 $esperando · $(pagos) · $(dias) · $(grep -c rechazado "$DIR/2")"

# Mismo importe de dos personas, en dos teléfonos de control a la vez: cada uno, el suyo. Dos del mismo: el segundo se mira.
sin_pagos true
a_la_vez "llega '$(sms 1 58000001)' 1" "llega '$(sms 2 58000002)'"
igual "mismo importe de dos personas" "bien bien 1 · 1 confirmado a1, 2 confirmado a2 · a1=30 a2=30" "$r1 $r2 $esperando · $(pagos) · $(dias)"
sin_pagos true
a_la_vez "llega '$(sms 1 58000001)' 1" "llega '$(sms 2 58000001)'"
igual "dos pagos del mismo a la vez" "bien bien 1 · 1 confirmado a1, 2 por_revisar a1 · a1=30 a2=-10" "$r1 $r2 $esperando · $(pagos) · $(dias)"

efectivo="control \"select public.control_registrar_pago($(pago 9), $a1, 'efectivo', 500, 'En mano')\""
sin_pagos false
a_la_vez "$efectivo 1" "$efectivo"
igual "efectivo dos veces a la vez" "bien bien 1 · a1=30 a2=-10" "$r1 $r2 $esperando · $(dias)"

# El mismo pago, a mano y por mensaje a la vez: cuenta uno, llegue antes el que llegue.
sin_pagos true
a_la_vez "$efectivo 1" "llega '$(sms 1 58000001)'"
igual "a mano y, a la vez, su SMS" "bien bien 1 · 1 por_revisar a1, confirmado a1 · a1=30 a2=-10" "$r1 $r2 $esperando · $(pagos) · $(dias)"
sin_pagos true
a_la_vez "llega '$(sms 1 58000001)' 1" "$efectivo"
igual "el SMS y, a la vez, a mano" "bien error PT409 1 · 1 confirmado a1 · a1=30 a2=-10" "$r1 $r2 $codigo$esperando · $(pagos) · $(dias)"

# Juntar un SMS con lo apuntado a mano, dos toques; y juntarlo mientras otro administrador lo rechaza.
sin_pagos false; eval "$efectivo" >/dev/null; llega "$(sms 1 58000001)" >/dev/null
junta="control \"select public.control_juntar_pago($(pago 1), $(marca 1), $(pago 9), $(marca 9))\""
a_la_vez "$junta 1" "$junta"
igual "juntar dos veces a la vez" "bien error PT409 1 · 1 confirmado a1 · a1=30 a2=-10" "$r1 $r2 $codigo$esperando · $(pagos) · $(dias)"
sin_pagos false; eval "$efectivo" >/dev/null; llega "$(sms 1 58000001)" >/dev/null
junta="control \"select public.control_juntar_pago($(pago 1), $(marca 1), $(pago 9), $(marca 9))\""
a_la_vez "control \"select public.control_rechazar_pago($(pago 1), $(marca 1), 'Repetido')\" 1" "$junta"
igual "rechazar y, a la vez, juntar" "bien error PT409 1 · 1 rechazado a1, confirmado a1 · a1=30 a2=-10" "$r1 $r2 $codigo$esperando · $(pagos) · $(dias)"

# Lo mismo si se apuntó con otro número: dos administradores a la vez, y queda el del SMS.
sin_pagos false; control "select public.control_registrar_pago($(pago 9), $a1, 'manual', 500, 'Captura', null, 'FALSO00000009')" >/dev/null; llega "$(sms 1 58000001)" >/dev/null
junta="control \"select public.control_juntar_pago($(pago 1), $(marca 1), $(pago 9), $(marca 9))\""
a_la_vez "$junta 1" "$junta"
igual "juntar dos veces a la vez, apuntado con número" "bien error PT409 1 · 1 confirmado a1 · a1=30 a2=-10" "$r1 $r2 $codigo$esperando · $(pagos) · $(dias)"

# En dos partes, 300 y 200, y dos administradores a la vez: una cuenta como parte, el otro ve que cambió, y al confirmarla da los días una sola vez.
parte() { sms "$1" 58000001 | sed "s/500,/$2,/"; }
sin_pagos false; llega "$(parte 1 300)" >/dev/null; llega "$(parte 2 200)" >/dev/null
a_la_vez "control \"select public.control_confirmar_pago($(pago 1), $a1, $(marca 1))\" 1" "control \"select public.control_confirmar_pago($(pago 2), $a1, $(marca 2))\""
igual "las dos partes a la vez" "bien error PT409 1 · 1 confirmado a1, 2 por_revisar a1 · a1=-10 a2=-10" "$r1 $r2 $codigo$esperando · $(pagos) · $(dias)"
confirma="control \"select public.control_confirmar_pago($(pago 2), $a1, $(marca 2))\""
a_la_vez "$confirma 1" "$confirma"
igual "completar dos veces a la vez" "bien error PT409 1 · a1=30 a2=-10" "$r1 $r2 $codigo$esperando · $(dias)"

# A otra tarjeta: corrige el número mientras un administrador dice que siga, o mientras llega el pago bueno.
parado() { sin_pagos "$1"; como a1 "select public.avisar_pago('FALSO00000001', p_origen => 'sms', p_tarjeta_fin => '9999')" >/dev/null; }
corrige="como a1 \"select public.avisar_pago('FALSO00000002')\""
aviso() { sql -c "select concat_ws(' ', right(numero, 1), estado, tarjeta_dicha, deja_seguir::int, licencia_activa(usuario_id)::int) from privado.esperas_pago"; }
parado false
igual "a otra tarjeta" "1 a_mano 9999 0 0" "$(aviso)"
sigue="control \"select public.control_decidir_aviso($(sql -c 'select n from privado.esperas_pago'), '$(sql -c 'select cambiada_en from privado.esperas_pago')', 'seguir')\""
a_la_vez "$corrige 1" "$sigue"
igual "corregir el número y, a la vez, dejar que siga" "bien error PT409 1 · 2 a_mano 9999 0 0" "$r1 $r2 $codigo$esperando · $(aviso)"
parado true
a_la_vez "$corrige 1" "llega '$(sms 2)'"
igual "corregir el número y, a la vez, el pago bueno" "bien bien 1 · 2 confirmado a1 · a1=30 a2=-10" "$r1 $r2 $esperando · $(pagos) · $(dias)"

# El tope de números no se pasa avisando a la vez.
sin_pagos false
: >"$DIR/avisos"
for n in 1 2 3 4 5 6 7 8; do como a1 "select public.avisar_pago('FALSO0000000$n')" >>"$DIR/avisos" 2>&1 & done
wait
igual "8 números a la vez" "3 rechazados, 5 apuntados" "$(grep -c PT409 "$DIR/avisos") rechazados, $(sql -c "select count(*) from avisos_pago") apuntados"

# Una tarifa a varios, dos toques; y mientras entra un pago, que sigue valiendo lo que debía.
sin_pagos true
asigna="control \"select public.control_asignar_tarifa($(pago 8), '80000000-0000-0000-0000-0000000000e2', 2, array['$(echo "$a1" | tr -d "'")', '00000000-0000-0000-0000-0000000008a2']::uuid[])\""
a_la_vez "$asigna 1" "$asigna"
igual "poner una tarifa dos veces a la vez" "bien bien 1 · 1 2" "$r1 $r2 $esperando · $(sql -c "select (select count(*) from asignaciones_tarifa) || ' ' || (select count(*) from asignaciones_tarifa_usuarios)")"
sin_pagos true; sql -c "update licencias set tarifa_id = null; delete from asignaciones_tarifa"
a_la_vez "$asigna 1" "llega '$(sms 1 58000001)'"
igual "poner una tarifa y, a la vez, cobrar" "bien bien 1 · 1 confirmado a1 · a1=30 a2=-10" "$r1 $r2 $esperando · $(pagos) · $(dias)"

# Cruzadas y sin esperas: poner una tarifa, cobrar a mano, avisar, recibir y apuntar lo que se debe. Nunca hay bloqueo mutuo.
: >"$DIR/cruces"
for v in 1 2 3 4 5 6 7 8; do
  sin_pagos true; sql -c "update licencias set tarifa_id = null; delete from asignaciones_tarifa"
  eval "$asigna" >>"$DIR/cruces" 2>&1 &
  eval "$efectivo" >>"$DIR/cruces" 2>&1 &
  como a2 "select public.avisar_pago('FALSO00000002')" >>"$DIR/cruces" 2>&1 &
  llega "$(sms 2), $(sms 3 58000001)" >>"$DIR/cruces" 2>&1 &
  sql -c "select public.preparar_pagos()" >>"$DIR/cruces" 2>&1 &
  wait
done
igual "8 vueltas de tarifas y pagos cruzados" "0 8" "$(grep -c 40P01 "$DIR/cruces" || true) $(grep -c '"personas"' "$DIR/cruces" || true)"
sin_pagos false; pago_a_mano
sql -c "update ajustes set cobro_desde = null; update licencias set tarifa_id = null; delete from asignaciones_tarifa; delete from pagos_esperados; delete from pagos"

# 11e. Deshacer pagos al azar, con más vueltas que en la nube, donde ocuparían los ajustes.
# En tandas cortas: dentro de una misma transacción cada vuelta tarda más que la anterior.
azar=
for s in 01 02 03 04 05 06 07 08 09 10 11 12 13 14 15 16 17 18 19 20; do
  salida=$(sql -v vueltas=25 -v semilla=0.$s -f 31_deshacer_pagos.sql 2>&1) || azar="$azar 0.$s: $(grep -m1 ERROR <<<"$salida")"
done
igual "500 vueltas de pagos deshechos" "" "$azar"
# Dos pruebas de las que tocan los ajustes, a la vez: cada una espera su turno. Y una cortada a medias no deja nada bloqueado.
sql -f 31_deshacer_pagos.sql >"$DIR/1" 2>&1 & uno=$!
sql -f 32_juntar_pagos.sql >"$DIR/2" 2>&1 & dos=$!
wait $uno && r1=bien || r1=error
wait $dos && r2=bien || r2=error
igual "dos archivos de pruebas a la vez" "bien bien" "$r1 $r2$(grep -hm1 ERROR "$DIR/1" "$DIR/2" || true)"
sql >/dev/null 2>&1 <<'SQL' &
begin;
\ir _turno.sql
select pg_sleep(60);
SQL
cortada=$!
espera_a PgSleep
sql -c "select pg_terminate_backend(pid) from pg_stat_activity where wait_event = 'PgSleep'" >/dev/null
wait $cortada || true
igual "cortada a medias, el turno queda libre" "t" "$(sql -c "select pg_try_advisory_xact_lock(20261224)")"

# 11f. Comprobar el número. a1 y a2 dicen tener el mismo, los dos con su código.
numeros() {
  sql <<'SQL'
update ajustes set comprobar_numero_sms = true, cobro_desde = now() - interval '60 days';
delete from privado.codigos_numero; delete from revisiones; delete from telefonos_usados;
update perfiles set telefono = '+53 5 800 0011' where id::text like '%8a_';
update privado.telefonos_desde set comprobado_en = null;
insert into privado.codigos_numero (codigo, usuario_id, telefono) select '0000000' || right(id::text, 1), id, '58000011' from perfiles where id::text like '%8a_';
SQL
}
mensaje() { echo "{\"id\": \"81000000-0000-0000-0000-00000000000$1\", \"codigo\": \"0000000$1\", \"telefono\": \"+5358000011\", \"hace_s\": 5}"; }
llega_num() { control "select public.control_recibir_numeros('[$1]')" "${2:-0}"; }
marcas() { sql -c "select coalesce(string_agg(right(usuario_id::text, 2), ' ' order by usuario_id), 'ninguna') from privado.telefonos_desde where comprobado_en is not null"; }
dice() { grep -ohE '"estado": "[a-z_]+"' "$DIR/1" "$DIR/2" | cut -d'"' -f4 | xargs; }

numeros
a_la_vez "llega_num '$(mensaje 1)' 1" "llega_num '$(mensaje 1)'"
igual "el mismo código desde dos teléfonos de control" "bien bien 1 · comprobado comprobado · a1" "$r1 $r2 $esperando · $(dice) · $(marcas)"
numeros
a_la_vez "llega_num '$(mensaje 1)' 1" "llega_num '$(mensaje 2)'"
igual "el mismo número en dos cuentas a la vez" "bien bien 1 · comprobado por_revisar · a1" "$r1 $r2 $esperando · $(dice) · $(marcas)"
cambia="como a1 \"update public.perfiles set telefono = '+53 5 800 0001' where id = auth.uid()\""
numeros
a_la_vez "$cambia 1" "llega_num '$(mensaje 1)'"
igual "cambia de número y, a la vez, llega el SMS" "bien bien 1 · caducado · ninguna" "$r1 $r2 $esperando · $(dice) · $(marcas)"
numeros
a_la_vez "llega_num '$(mensaje 1)' 1" "$cambia"
igual "llega el SMS y, a la vez, cambia de número" "bien bien 1 · comprobado · ninguna" "$r1 $r2 $esperando · $(dice) · $(marcas)"
numeros; sql -c "delete from privado.codigos_numero"
a_la_vez "como a1 \"select public.pedir_codigo_numero()\" 1" "como a1 \"select public.pedir_codigo_numero()\""
igual "pedir el código dos veces a la vez" "bien bien 1 · 1" "$r1 $r2 $esperando · $(sql -c "select count(*) from privado.codigos_numero")"
numeros
a_la_vez "control \"select public.control_cambiar_ajustes('{\\\"comprobar_numero_sms\\\": false}')\" 1" "llega_num '$(mensaje 1)'"
igual "se apaga y, a la vez, llega el SMS" "bien bien 1 · apagado · ninguna" "$r1 $r2 $esperando · $(grep -oE '"estado": "[a-z]+"' "$DIR/2" | cut -d'"' -f4) · $(marcas)"

# Cruzadas y sin esperas: SMS, cambios de número, decisiones y pagos. Nunca hay bloqueo mutuo.
: >"$DIR/cruces"
for v in 1 2 3 4 5 6 7 8; do
  numeros
  llega_num "$(mensaje 1), $(mensaje 2)" >>"$DIR/cruces" 2>&1 &
  llega_num "$(mensaje 2), $(mensaje 1)" >>"$DIR/cruces" 2>&1 &
  eval "$cambia" >>"$DIR/cruces" 2>&1 &
  como a2 "update public.perfiles set telefono = '+53 5 800 0011' where id = auth.uid()" >>"$DIR/cruces" 2>&1 &
  control "select public.control_resolver_revision(r.id, 'dar_prueba') from public.revisiones r" >>"$DIR/cruces" 2>&1 &
  llega "$(sms "$v" 58000011)" >>"$DIR/cruces" 2>&1 &
  sql -c "select public.revisar_numeros()" >>"$DIR/cruces" 2>&1 &
  wait
done
igual "8 vueltas de números cruzados" "0 16" "$(grep -c 40P01 "$DIR/cruces" || true) $(grep -c '"filas"' "$DIR/cruces" || true)"
sql -c "update ajustes set comprobar_numero_sms = false, cobro_desde = null; delete from privado.codigos_numero; delete from revisiones;
  delete from privado.esperas_pago; delete from pagos_esperados; delete from pagos; update perfiles set telefono = '+53 5 800 000' || right(id::text, 1) where id::text like '%8a_'"

# 11g. Las funciones de control (8A1). Recién aplicadas las migraciones, todas apagadas; aquí se pasa también su prueba SQL, que no usa distancias.
igual "las funciones nacen apagadas" "7 0" "$(sql -c "select count(*) || ' ' || count(*) filter (where encendida) from funciones where con_interruptor")"
if sql -f 35_funciones.sql >"$DIR/35" 2>&1; then echo "✔ 35_funciones.sql"; else
  echo "✘ 35_funciones.sql"; cat "$DIR/35"; fallos=$((fallos + 1)); fi
# Y lo que de ellas viaja al abrir la app (8A2), con lo que pesa.
igual "la abrir_app de antes está para comparar" 1 "$(sql -c "select count(*) from pg_proc where proname = 'abrir_app_de_antes'")"
if sql -f 36_abrir_funciones.sql >"$DIR/36" 2>&1; then grep -E '✔|bytes' "$DIR/36"; else
  echo "✘ 36_abrir_funciones.sql"; cat "$DIR/36"; fallos=$((fallos + 1)); fi
igual "sin el reparto por app, el aviso se perdía" "1  0 " "$se_perdia"
# Las que esperaban al aplicar el reparto por app (S-F20): siguen todas, cada una con su app y con lo de enviada como estaba.
igual "las novedades que esperaban, repartidas" \
  "tarjeta_cobro=control=true pago_en_espera=control=false sms_sin_leer=control=false contacto_ayuda=control=false referidos=viajes=false inventado=viajes=false" \
  "$(sql -c "select string_agg(concat_ws('=', tipo, app, enviada::text), ' ' order by id) from privado.novedades where usuario_id::text like '%0410f0'")"
sql -c "delete from auth.users where id::text like '%0410f0'"
igual "la abrir_app sin repartir está para comparar" 1 "$(sql -c "select count(*) from pg_proc where proname = 'abrir_app_sin_repartir'")"
if sql -f 41_avisos_por_app.sql >"$DIR/41" 2>&1; then echo "✔ 41_avisos_por_app.sql"; else
  echo "✘ 41_avisos_por_app.sql"; cat "$DIR/41"; fallos=$((fallos + 1)); fi
# ajustar CLAVE VALOR: con la hora que tenía la función al empezar.
funcion() { visto=$(sql -c "select cambiada_en from funciones where clave = 'auxilio'"); sql -c 'delete from funciones_cambios'; }
ajustar() { echo "control \"select public.control_cambiar_funcion('auxilio', '$visto', '{\\\"$1\\\": $2}')\""; }
auxilio() { sql -c "select concat_ws(' ', valores ->> 'aux_km', valores ->> 'aux_dia', (select count(*) from funciones_cambios)) from funciones where clave = 'auxilio'"; }
funcion
a_la_vez "$(ajustar aux_km 7) 1" "$(ajustar aux_dia 9)"
igual "dos administradores en la misma función" "bien error PT409 1 · 7 1" "$r1 $r2 $codigo$esperando · $(auxilio)"
funcion
a_la_vez "$(ajustar aux_km 8) 1" "$(ajustar aux_km 8)"
igual "el mismo ajuste dos veces a la vez" "bien bien 1 · 8 1" "$r1 $r2 $esperando · $(auxilio)"

# 11h. Las tarjetas de cobro (8B6), con las pruebas del cobro que no usan distancias: lo de siempre tiene que seguir igual con varias tarjetas.
for f in 27_tarifas 28_pagos 30_cobro_revision 33_numero_sms 37_tarjetas_cobro 38_lista_espera 39_repaso_cobro 40_ayuda_averia; do
  if sql -f "$f.sql" >"$DIR/$f" 2>&1; then echo "✔ $f.sql"; else echo "✘ $f.sql"; cat "$DIR/$f"; fallos=$((fallos + 1)); fi
done
# tarjeta N DATOS: la guarda un administrador con la marca que había al empezar. La f3 es la que se enseña; la f4, la segunda.
tarjetas() {
  sql -c "update ajustes set cobro_desde = now() - interval '60 days'; delete from privado.tarjetas_vistas; delete from ajustes_cambios;
    delete from privado.tarjetas_cobro where id <> '$(id f3)'; update privado.tarjetas_cobro set retirada_en = null, gracia_dias = null, orden = 1;
    insert into privado.tarjetas_cobro (id, numero, cifras, telefono, orden) values ('$(id f4)', '0000111122224444', '4444', '50000000', 2)"
  visto=$(sql -c "select tarjetas_en from privado.datos_cobro")
}
tarjeta() { echo "control \"select public.control_guardar_tarjeta('$(id "$1")', '$visto', '$(sed 's/"/\\"/g' <<<"$2")')\""; }
en_uso() { sql -c "select (select string_agg(cifras, ' ' order by orden) from privado.tarjetas_cobro where retirada_en is null) || ' · ' || (select count(*) from ajustes_cambios)"; }
otra='{"nombre": "Otra", "numero": "0000111122225555", "telefono": "50000000"}'
tarjetas
a_la_vez "$(tarjeta f5 "$otra") 1" "$(tarjeta f5 "$otra")"
igual "la misma tarjeta dos veces a la vez" "bien bien 1 · 3333 4444 5555 · 2" "$r1 $r2 $esperando · $(en_uso)"
tarjetas
a_la_vez "$(tarjeta f5 "$otra") 1" "$(tarjeta f4 '{"telefono": "50000007"}')"
igual "dos administradores en las tarjetas" "bien error PT409 1 · 3333 4444 5555 · 2" "$r1 $r2 $codigo$esperando · $(en_uso)"
tarjetas
a_la_vez "$(tarjeta f3 '{"activa": false}') 1" "$(tarjeta f4 '{"activa": false}')"
igual "cada uno retira una: queda la otra" "bien error PT409 1 · 4444 · 1" "$r1 $r2 $codigo$esperando · $(en_uso)"
tarjetas
a_la_vez "control \"select public.control_datos_cobro('{\\\"tarjeta\\\": \\\"0000111122226666\\\"}')\" 1" "$(tarjeta f3 '{"telefono": "50000007"}')"
igual "la app de control de antes y la nueva" "bien error PT409 1 · 6666 4444 · 1" "$r1 $r2 $codigo$esperando · $(en_uso)"
# Se le enseña justo mientras la retiran: le vale, aunque se retirara hace mucho.
tarjetas
a_la_vez "como a1 \"select public.mi_pago(true)\" 1" "$(tarjeta f3 '{"activa": false}')"
sql -c "update privado.tarjetas_cobro set retirada_en = now() - interval '90 days' where cifras = '3333'"
igual "se le enseña y, a la vez, la retiran" "bien bien 0 · t f" "$r1 $r2 $esperando · $(sql -c "select concat_ws(' ', privado.tarjeta_vale('3333', now()::date, $a1), privado.tarjeta_vale('3333', now()::date, '00000000-0000-0000-0000-0000000008a2'))")"
tarjetas
sql -c "delete from privado.tarjetas_cobro where cifras = '4444'; delete from ajustes_cambios; delete from pagos_esperados; update ajustes set cobro_desde = null"

# 11i. La lista de espera (8B2). aviso QUIÉN ID NÚMERO: «Ya pagué» de la app nueva; sin número, vacío.
aviso() { echo "como $1 \"select public.avisar_pago($3, '$(id "$2")', 'si')\""; }
esperas() { sql -c "select coalesce(string_agg(concat_ws(' ', right(usuario_id::text, 2), estado, right(numero, 1)), ', ' order by usuario_id, n), 'ninguna') from privado.esperas_pago"; }
sql -c "update ajustes set cobro_desde = now() - interval '60 days'"; pago_a_mano solo
sin_pagos false
a_la_vez "$(aviso a1 a7 null) 1" "$(aviso a1 a7 null)"
igual "el mismo aviso dos veces a la vez" "bien bien 1 · a1 esperando" "$r1 $r2 $esperando · $(esperas)"
sin_pagos false
a_la_vez "$(aviso a1 a7 "'FALSO00000001'") 1" "$(aviso a1 a8 "'FALSO00000001'")"
igual "el mismo número con dos ids a la vez" "bien bien 1 · a1 esperando 1" "$r1 $r2 $esperando · $(esperas)"
sin_pagos false
a_la_vez "$(aviso a1 a7 null) 1" "$(aviso a1 a8 "'FALSO00000001'")"
igual "«Ya pagué» en un teléfono y, a la vez, el número en otro" "bien bien 1 · a1 esperando 1" "$r1 $r2 $esperando · $(esperas)"
sin_pagos false
a_la_vez "$(aviso a1 a7 "'FALSO00000001'") 1" "$(aviso a2 a7 "'FALSO00000001'")"
igual "dos cuentas con el mismo id y número" "bien bien 1 · a1 esperando 1, a2 esperando 1" "$r1 $r2 $esperando · $(esperas)"
llega "$(sms 1)" >/dev/null
igual "y al llegar el SMS, lo mira una persona" "a1 a_mano 1, a2 a_mano 1 · 1 por_revisar" "$(esperas) · $(pagos)"
sin_pagos true
a_la_vez "$(aviso a1 a7 "'FALSO00000001'") 1" "llega '$(sms 1)'"
igual "aviso con id y, a la vez, su SMS" "bien bien 1 · a1 confirmado 1 · a1=30 a2=-10" "$r1 $r2 $esperando · $(esperas) · $(dias)"
sin_pagos true
a_la_vez "llega '$(sms 1)' 1" "$(aviso a1 a7 "'FALSO00000001'")"
igual "el SMS y, a la vez, aviso con id" "bien bien 1 · a1 confirmado 1 · a1=30 a2=-10" "$r1 $r2 $esperando · $(esperas) · $(dias)"
sin_pagos false
a_la_vez "como a1 \"select public.mi_pago(true, '$(id a7)')\" 1" "como a1 \"select public.mi_pago(true, '$(id a8)')\""
igual "la pantalla de pago abierta dos veces a la vez" "bien bien 1 · a1 empezado" "$r1 $r2 $esperando · $(esperas)"
# Rechazarlo mientras llega su dinero: gana el primero y no queda a medias.
sin_pagos false; eval "$(aviso a1 a7 "'FALSO00000001'")" >/dev/null
visto=$(sql -c "select n || ', ''' || cambiada_en || '''' from privado.esperas_pago")
a_la_vez "llega '$(sms 1)' 1" "control \"select public.control_decidir_aviso($visto, 'rechazar', 'No aparece')\""
igual "llega su SMS y, a la vez, lo rechazan" "bien error PT409 1 · a1 encontrado 1" "$r1 $r2 $codigo$esperando · $(esperas)"
# Confirmar uno mientras avisa otro de la misma deuda: gane quien gane, el otro no vale para el mes siguiente.
for orden in confirma avisa; do
  sin_pagos false; eval "$(aviso a1 a7 "'FALSO00000001'")" >/dev/null; llega "$(sms 1)" >/dev/null
  deuda=$(sql -c "select id from pagos_esperados where estado = 'abierto' and usuario_id = $a1")
  confirma="control \"select public.control_confirmar_pago($(pago 1), $a1, $(marca 1))\""
  avisa="como a1 \"select public.avisar_pago('FALSO00000002', '$(id a8)', 'si', null, '$deuda')\""
  if [ $orden = confirma ]; then a_la_vez "$confirma 1" "$avisa"; else a_la_vez "$avisa 1" "$confirma"; fi
  sql -c "update licencias set hasta = now() - interval '10 days' where usuario_id = $a1"
  igual "confirmar uno mientras avisa otro, primero $orden" "bien bien 1 · a1 confirmado 1, a1 esperando 2 · sin_pagar" \
    "$r1 $r2 $esperando · $(esperas) · $(sql -c "select causa from situacion_licencia($a1)")"
done
: >"$DIR/cruces"
for v in 1 2 3 4 5 6 7 8; do
  sin_pagos true
  como a1 "select public.mi_pago(true, '$(id a7)')" >>"$DIR/cruces" 2>&1 &
  eval "$(aviso a1 a8 "'FALSO00000001'")" >>"$DIR/cruces" 2>&1 &
  eval "$(aviso a2 a7 "'FALSO00000002'")" >>"$DIR/cruces" 2>&1 &
  llega "$(sms 1), $(sms 2)" >>"$DIR/cruces" 2>&1 &
  sql -c "select privado.avisar_esperas()" >>"$DIR/cruces" 2>&1 &
  wait
done
sql -c "delete from privado.esperas_pago where estado = 'empezado'"
igual "8 vueltas de avisos cruzados" "0 · a1 confirmado 1, a2 confirmado 2 · a1=30 a2=30" "$(grep -c ERROR "$DIR/cruces" || true) · $(esperas) · $(dias)"
# Lo mismo según «pago_a_mano» (8B17): con el valor inicial se encuentran y falta un toque; con «no», no dice de quién es.
for modo in con_toque no; do
  if [ $modo = no ]; then pago_a_mano no; queda="a1 a_mano 1 · 1 por_revisar"; else pago_a_mano; queda="a1 encontrado 1 · 1 por_confirmar a1"; fi
  sin_pagos true
  a_la_vez "$(aviso a1 a7 "'FALSO00000001'") 1" "llega '$(sms 1)'"
  igual "$modo: aviso y, a la vez, su SMS" "bien bien 1 · $queda · a1=-10 a2=-10" "$r1 $r2 $esperando · $(esperas) · $(pagos) · $(dias)"
  sin_pagos true
  a_la_vez "llega '$(sms 1)' 1" "$(aviso a1 a7 "'FALSO00000001'")"
  igual "$modo: el SMS y, a la vez, aviso" "bien bien 1 · $queda · a1=-10 a2=-10" "$r1 $r2 $esperando · $(esperas) · $(pagos) · $(dias)"
done
pago_a_mano
# 11j. El repaso (8B7). lee DESDE HASTA: control leyó entero el teléfono de la f3, de hace DESDE horas a hace HASTA.
lee() { echo "control \"select public.control_apuntar_repaso('50000000', $1 * 3600, $2 * 3600, true)\""; }
leido() { sql -c "select coalesce(string_agg(round(extract(epoch from now() - lower(z)) / 3600) || '-' || round(extract(epoch from now() - upper(z)) / 3600), ' ' order by z), 'nada')
  from privado.repasos_cobro r, unnest(r.leido) z"; }
# Un aviso con las horas cumplidas hace 1 h, y el teléfono leído hasta hace 2.
cumplido() {
  sin_pagos false
  sql -c "delete from privado.repasos_cobro; delete from privado.novedades"
  como a1 "select public.mi_pago(true, '$(id a7)')" >/dev/null
  eval "$(aviso a1 a7 "'FALSO00000001'")" >/dev/null
  sql -c "update privado.esperas_pago set empezado_en = empezado_en - interval '25 hours', avisado_en = avisado_en - interval '25 hours',
    desde = desde - interval '25 hours', antes = antes - interval '25 hours'"
  eval "$(lee 100 2)" >/dev/null
}
cumplido
a_la_vez "$(lee 40 1) 1" "$(lee 30 0)"
igual "dos repasos a la vez" "bien bien 1 · 100-0" "$r1 $r2 $esperando · $(leido)"
cumplido
a_la_vez "$(lee 3 0) 1" "sql -c 'select privado.avisar_esperas()'"
igual "lee y, a la vez, se miran las horas" "bien bien 1 · a1 a_mano 1 f" "$r1 $r2 $esperando · $(esperas) $(sql -c "select sin_leer from privado.esperas_pago")"
cumplido
a_la_vez "llega '$(sms 1)' 1" "$(lee 3 0)"
sql -c "select privado.avisar_esperas()"
igual "llega el SMS y, a la vez, dice que leyó todo" "bien bien 1 · a1 encontrado 1" "$r1 $r2 $esperando · $(esperas)"
: >"$DIR/cruces"
for v in 1 2 3 4 5 6 7 8; do
  cumplido
  eval "$(lee 50 0)" >>"$DIR/cruces" 2>&1 &
  eval "$(lee 60 1)" >>"$DIR/cruces" 2>&1 &
  llega "$(sms 1)" >>"$DIR/cruces" 2>&1 &
  eval "$(aviso a2 a7 "'FALSO00000002'")" >>"$DIR/cruces" 2>&1 &
  sql -c "select privado.avisar_esperas()" >>"$DIR/cruces" 2>&1 &
  sql -c "select privado.avisar_esperas()" >>"$DIR/cruces" 2>&1 &
  wait
done
igual "8 vueltas de repasos cruzados" "0 · a1 encontrado 1, a2 esperando 2 · 100-0" "$(grep -c ERROR "$DIR/cruces" || true) · $(esperas) · $(leido)"
sql -c "delete from privado.repasos_cobro; delete from privado.novedades"
# 11k. Días por avería (8B8). a1 y a2 en pausa desde hace 10 días; «huella» es lo que vio el administrador.
sin_averias() { sin_pagos false; sql -c "delete from privado.plazos; delete from privado.averias"; huella=$(control "select public.control_vista_previa_dias(3, null, '{}') ->> 'huella'" | primera); }
da() { echo "control \"select public.control_dar_dias('$(id "$1")', '$huella', 3, 'Se cayó la red', null, '{}')\""; }
quita() {
  local vista
  vista=$(control "select public.control_vista_previa_deshacer_dias('$(id "$1")') ->> 'huella'" | primera) || return
  echo "control \"select public.control_deshacer_dias('$(id "$1")', '$vista')\""
}
averias() { sql -c "select count(*) || ' ' || count(deshecha_en) from privado.averias"; }
sin_averias
a_la_vez "$(da d1) 1" "$(da d1)"
igual "la misma avería dos veces a la vez" "bien bien 1 · a1=3 a2=3 · 1 0" "$r1 $r2 $esperando · $(dias) · $(averias)"
quitar=$(quita d1)
a_la_vez "$quitar 1" "$quitar"
igual "deshacerla dos veces a la vez" "bien bien 1 · a1=-10 a2=-10 · 1 1" "$r1 $r2 $esperando · $(dias) · $(averias)"
sin_averias
a_la_vez "$(da d1) 1" "$(da d2)"
igual "dos administradores por la misma avería" "bien error PT409 1 · a1=3 a2=3 · 1 0" "$r1 $r2 $codigo$esperando · $(dias) · $(averias)"
sin_averias
a_la_vez "$efectivo 1" "$(da d1)"
igual "entra un pago justo antes de darlos" "bien error PT409 1 · a1=30 a2=-10 · 0 0" "$r1 $r2 $codigo$esperando · $(dias) · $(averias)"
sin_averias
a_la_vez "$(da d1) 1" "$efectivo"
igual "entra un pago justo después" "bien bien 1 · a1=33 a2=3 · 1 0" "$r1 $r2 $esperando · $(dias) · $(averias)"
eval "$(quita d1)" >/dev/null
igual "y al deshacerla le quedan los días pagados" "a1=30 a2=-10 · 1 1" "$(dias) · $(averias)"
sin_averias; eval "$(da d1)" >/dev/null; quitar=$(quita d1)
a_la_vez "$efectivo 1" "$quitar"
igual "entra un pago justo antes de deshacerla" "bien error PT409 1 · a1=33 a2=3 · 1 0" "$r1 $r2 $codigo$esperando · $(dias) · $(averias)"
sin_averias
alargar="select public.control_alargar($a1, '$(sql -c "select actualizado_en from licencias where usuario_id = $a1")', 10)"
a_la_vez "control \"$alargar\" 1" "$(da d1)"
igual "le alargan a uno justo antes de darlos" "bien error PT409 1 · a1=10 a2=-10 · 0 0" "$r1 $r2 $codigo$esperando · $(dias) · $(averias)"
# Quien solo abre la app o mira su pago no espera a que se den.
sin_averias
a_la_vez "$(da d1) 1" "como a1 'select public.mi_pago()'"
igual "mirar su pago mientras se dan" "bien bien 0" "$r1 $r2 $esperando"
: >"$DIR/cruces"
for v in 1 2 3 4 5 6 7 8; do
  sin_averias; eval "$(da d1)" >/dev/null; quitar=$(quita d1)
  huella=$(control "select public.control_vista_previa_dias(3, null, '{}') ->> 'huella'" | primera)
  eval "$quitar" >>"$DIR/cruces" 2>&1 &
  eval "$(da d2)" >>"$DIR/cruces" 2>&1 &
  eval "$asigna" >>"$DIR/cruces" 2>&1 &
  eval "$efectivo" >>"$DIR/cruces" 2>&1 &
  control "$(sed "s/, '2.*', 10/, (select (public.control_ficha($a1) #>> '{licencia,cambiada_en}')::timestamptz), 10/" <<<"$alargar")" >>"$DIR/cruces" 2>&1 &
  como a2 "select public.avisar_pago('FALSO00000002')" >>"$DIR/cruces" 2>&1 &
  sql -c "select public.prorrogar_sin_minimo()" >>"$DIR/cruces" 2>&1 &
  wait
done
igual "8 vueltas de averías y pagos cruzados" "0 0" "$(grep -c 40P01 "$DIR/cruces" || true) $(grep ERROR "$DIR/cruces" | grep -vcE 'PT409|22023' || true)"
sin_averias
sql -c "delete from privado.averias; update licencias set tarifa_id = null; delete from asignaciones_tarifa"
# Los contactos de ayuda: dos administradores a la vez.
contactos() { sql -c "delete from privado.contactos_ayuda; delete from ajustes_cambios"; visto=$(sql -c "select contactos_en from privado.datos_cobro"); }
contacto() { echo "control \"select public.control_guardar_contacto('$(id "$1")', '$visto', '{\\\"canal\\\": \\\"sms\\\", \\\"dato\\\": \\\"5000000$2\\\"}')\""; }
cuantos() { sql -c "select (select count(*) from privado.contactos_ayuda) || ' ' || (select count(*) from ajustes_cambios)"; }
contactos
a_la_vez "$(contacto d1 1) 1" "$(contacto d1 1)"
igual "el mismo contacto dos veces a la vez" "bien bien 1 · 1 1" "$r1 $r2 $esperando · $(cuantos)"
contactos
a_la_vez "$(contacto d1 1) 1" "$(contacto d2 2)"
igual "dos administradores en los contactos" "bien error PT409 1 · 1 1" "$r1 $r2 $codigo$esperando · $(cuantos)"
contactos
sql -c "delete from privado.novedades"
azar=
for s in 1 2 3 4 5 6 7 8; do
  salida=$(sql -v vueltas=25 -v semilla=0.$s -f 40_ayuda_averia.sql 2>&1) || azar="$azar 0.$s: $(grep -m1 ERROR <<<"$salida")"
done
igual "200 vueltas de averías deshechas" "" "$azar"
sin_pagos false
sql -c "delete from privado.tarjetas_vistas; update ajustes set cobro_desde = null"

# 11l. Lo del diseño de control (8J9), con su prueba SQL y la de «Por revisar», que sigue igual para la app instalada.
for f in 19_una_prueba 42_control_ux; do
  if sql -f "$f.sql" >"$DIR/$f" 2>&1; then echo "✔ $f.sql"; else echo "✘ $f.sql"; cat "$DIR/$f"; fallos=$((fallos + 1)); fi
done
# misma_chapa: a1 y a2 con la misma, los dos con su aviso y ninguno decidido. «quitar» es lo que mandaría quien los está viendo.
misma_chapa() {
  sql -c "delete from revisiones" -c "update vehiculos set chapa = 'P8000' || right(conductor_id::text, 2) where conductor_id::text like '%08c3'" \
    -c "update vehiculos set chapa = 'P800001' where conductor_id::text like '%08a_'"
  quitar="control \"select public.control_quitar_chapa_repetida('$(sql -c "select id::text || ''', ''' || md5(gente::text) from privado.casos_por_decidir()")')\""
}
revisiones() {
  sql -c "select (select count(*) from revisiones where resuelta_en is null) || ' ' || (select count(*) from revisiones where decision = 'visto')
    || ' ' || (select coalesce(string_agg(cardinality(gente)::text, ','), '-') from privado.casos_por_decidir())"
}
misma_chapa
igual "la misma chapa, un caso con dos avisos" "2 0 2" "$(revisiones)"
a_la_vez "$quitar 1" "$quitar"
igual "quitar la chapa repetida dos veces a la vez" "bien bien 1 · 0 2 -" "$r1 $r2 $esperando · $(revisiones)"
misma_chapa
a_la_vez "$quitar 1" "control \"select public.control_resolver_revision(id, 'visto') from public.revisiones order by id limit 1\""
igual "a la vez, uno con la app de antes" "bien bien 1 · 0 2 -" "$r1 $r2 $esperando · $(revisiones)"
misma_chapa
a_la_vez "como c3 \"update public.vehiculos set chapa = 'P800001' where conductor_id = auth.uid()\" 1" "$quitar"
igual "un tercero se la pone mientras se quita" "bien bien 0 · 1 2 3" "$r1 $r2 $esperando · $(revisiones)"
misma_chapa
a_la_vez "como a2 \"update public.vehiculos set chapa = 'P800002' where conductor_id = auth.uid()\" 1" "$quitar"
igual "uno se la quita mientras se decide" "bien bien 0 · 0 2 -" "$r1 $r2 $esperando · $(revisiones)"
if sql -f 43_cruce_sms.sql >"$DIR/43" 2>&1; then echo "✔ 43_cruce_sms.sql"; else echo "✘ 43_cruce_sms.sql"; cat "$DIR/43"; fallos=$((fallos + 1)); fi
# 11m. Dos que guardan la misma chapa a la vez (S-F23): el segundo espera, ve al primero y queda apuntado. Con otra chapa, nadie espera.
chapa() { echo "como $1 \"update public.vehiculos set chapa = '$2' where conductor_id = auth.uid()\""; }
chapas_distintas() {
  sql -c "delete from revisiones" -c "update vehiculos set chapa = 'P8000' || right(conductor_id::text, 2) where conductor_id::text like '%08__'" -c "delete from revisiones"
}
for quienes in "a1 a2" "a2 a1"; do
  read -r uno_de otro_de <<<"$quienes"
  chapas_distintas
  a_la_vez "$(chapa "$uno_de" 'P800088') 1" "$(chapa "$otro_de" 'p-800 088')"
  igual "la misma chapa guardada a la vez, primero $uno_de" "bien bien 1 · 1 0 2 · $otro_de" \
    "$r1 $r2 $esperando · $(revisiones) · $(sql -c "select string_agg(right(usuario_id::text, 2), ' ') from revisiones")"
done
chapas_distintas
a_la_vez "$(chapa a1 'P800088') 1" "$(chapa a2 'P800089')"
igual "dos chapas distintas a la vez, sin esperar" "bien bien 0 · 0 0 -" "$r1 $r2 $esperando · $(revisiones)"
: >"$DIR/cruces"
for v in 1 2 3 4 5 6 7 8; do
  chapas_distintas
  for quien in a1 a2 c3; do eval "$(chapa $quien 'P800088')" >>"$DIR/cruces" 2>&1 & done
  wait
  revisiones >>"$DIR/cruces"
done
igual "8 vueltas de tres con la misma chapa, sin esperas" "0 8" "$(grep -c ERROR "$DIR/cruces" || true) $(grep -c '^2 0 3$' "$DIR/cruces" || true)"
sql -c "delete from revisiones"
sql -c "delete from revisiones"

# 11n. Dos administradores que guardan a la vez (S-F24), con lo que veían los dos al empezar.
if sql -f 44_averia_y_ajustes.sql >"$DIR/44" 2>&1; then echo "✔ 44_averia_y_ajustes.sql"; else echo "✘ 44_averia_y_ajustes.sql"; cat "$DIR/44"; fallos=$((fallos + 1)); fi
dos_ven() {
  sql -c "update ajustes set dias_prueba = 30, minimo_mes = 5; delete from privado.contactos_ayuda; delete from ajustes_cambios; delete from tarifas where id in ('$(id e6)', '$(id e7)');
    insert into tarifas (id, nombre, importe, cada_dias) values ('$(id e6)', 'Una', 100, 30), ('$(id e7)', 'Otra', 100, 30)"
  marcas=$(sql -c "select replace(privado.marcas_ajustes()::text, '\"', '\\\"')")
  una_en=$(sql -c "select cambiada_en from tarifas where id = '$(id e6)'"); otra_en=$(sql -c "select cambiada_en from tarifas where id = '$(id e7)'")
  la_general=$(sql -c "select id from tarifas where general")
}
un_ajuste() { echo "control \"select public.control_cambiar_ajustes('{\\\"$1\\\": $2}', '$marcas')\""; }
la_tarifa() { echo "control \"select public.control_guardar_tarifa('$(id "$1")', '{\\\"$2\\\": $3}', '$4', '$la_general')\""; }
el_whatsapp() { echo "control \"select public.control_datos_cobro('{\\\"whatsapp\\\": \\\"5000000$1\\\"}', '')\""; }
quedo() {
  sql -c "select concat_ws(' ', a.dias_prueba, a.minimo_mes, (select string_agg(trim_scale(importe)::text, '+' order by id) from tarifas where id in ('$(id e6)', '$(id e7)')),
    coalesce((select right(dato, 1) from privado.contactos_ayuda), '-'), (select count(*) from ajustes_cambios)) from ajustes a"
}
dos_ven; a_la_vez "$(un_ajuste dias_prueba 31) 1" "$(un_ajuste dias_prueba 32)"
igual "dos en el mismo ajuste" "bien error PT409 1 · 31 5 100+100 - 1" "$r1 $r2 $codigo$esperando · $(quedo)"
dos_ven; a_la_vez "$(un_ajuste dias_prueba 31) 1" "$(un_ajuste dias_prueba 31)"
igual "la misma orden de ajustes dos veces" "bien bien 1 · 31 5 100+100 - 1" "$r1 $r2 $esperando · $(quedo)"
dos_ven; a_la_vez "$(un_ajuste dias_prueba 31) 1" "$(un_ajuste minimo_mes 6)"
igual "dos ajustes distintos" "bien bien 1 · 31 6 100+100 - 2" "$r1 $r2 $esperando · $(quedo)"
dos_ven; a_la_vez "$(la_tarifa e6 importe 200 "$una_en") 1" "$(la_tarifa e6 importe 300 "$una_en")"
igual "dos en la misma tarifa" "bien error PT409 1 · 30 5 200+100 - 1" "$r1 $r2 $codigo$esperando · $(quedo)"
dos_ven; a_la_vez "$(la_tarifa e6 importe 200 "$una_en") 1" "$(la_tarifa e7 importe 300 "$otra_en")"
igual "dos tarifas distintas" "bien bien 1 · 30 5 200+300 - 2" "$r1 $r2 $esperando · $(quedo)"
dos_ven; a_la_vez "$(la_tarifa e6 general true "$una_en") 1" "$(la_tarifa e7 general true "$otra_en")"
igual "cada uno pone una general" "bien error PT409 1 · t f" "$r1 $r2 $codigo$esperando · $(sql -c "select string_agg(general::text, ' ' order by id) from tarifas where id in ('$(id e6)', '$(id e7)')" | sed 's/true/t/; s/false/f/')"
sql -c "update tarifas set general = false where general" -c "update tarifas set general = true where id = '$la_general'"
dos_ven; a_la_vez "$(el_whatsapp 1) 1" "$(el_whatsapp 2)"
igual "dos en el WhatsApp de cobro" "bien error PT409 1 · 30 5 100+100 1 1" "$r1 $r2 $codigo$esperando · $(quedo)"
sql -c "delete from tarifas where id in ('$(id e6)', '$(id e7)'); delete from privado.contactos_ayuda; delete from ajustes_cambios"

# 11o. Invitar (8D1), con su prueba SQL. a1 y c3 invitan; a2 es el nuevo. Todos con su aparato y su chapa.
if sql -f 49_referidos.sql >"$DIR/49" 2>&1; then grep -E '✔|bytes' "$DIR/49"; else echo "✘ 49_referidos.sql"; cat "$DIR/49"; fallos=$((fallos + 1)); fi
sql <<'SQL'
update ajustes set cobro_desde = null;
delete from dispositivos;
insert into dispositivos (usuario_id, instalacion_id, version_app) select id, 'invitar-' || right(id::text, 2), '0.3.0' from perfiles where id::text like '%0000000008__';
update licencias set conductor_desde = now() - case when usuario_id::text like '%8a2' then interval '1 day' else interval '100 days' end;
update vehiculos set chapa = 'P8100' || right(conductor_id::text, 2);
update funciones set encendida = true, desde_version = '0.3.0' where clave = 'referidos';
insert into privado.codigos_invitar (usuario_id, codigo) values ('00000000-0000-0000-0000-0000000008a1', 'CFHJKM'), ('00000000-0000-0000-0000-0000000008c3', 'CFHJKP');
SQL
sin_invitados() { de_cero; sql -c "delete from referidos; delete from privado.premios; delete from revisiones; delete from privado.codigos_probados; delete from privado.novedades"; }
poner_codigo() { como a2 "select public.poner_codigo('$1') ->> 'estado'" "${2:-0}"; }
quitar_codigo() { como a2 "select public.quitar_codigo()" "${1:-0}"; }
terminar() { como "$1" "select public.terminar_viaje('$(id "$2")')" "${3:-0}"; }
# le_faltan N: a2 ya hizo los demás de sus 5 y tiene N en marcha: el c1 con c1 y el d1 con c2.
le_faltan() {
  sin_invitados
  sql <<SQL
insert into referidos (invita_id, invitado_id, clase, viajes, viajes_meta, puesto_en, hasta)
values ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008a2', 'conductor', 5 - $1, 5, now() - interval '1 day', now() + interval '59 days');
insert into solicitudes (id, cliente_id, conductor_id, origen, ciudad, estado, creada_en, recogida_en, cerrada_en)
select ('80000000-0000-0000-0000-0000000000' || v)::uuid, ('00000000-0000-0000-0000-0000000008' || c)::uuid, '00000000-0000-0000-0000-0000000008a2', '-79.96 22.4', 'Pedilandia',
  case when n <= $1 then 'asignada' else 'completada' end::estado_solicitud, now() - interval '5 hours', now() - interval '4 hours', case when n > $1 then now() - interval '3 hours' end
from (values (1, 'c1', 'c1'), (2, 'd1', 'c2'), (3, 'd2', 'c3'), (4, 'd3', 'c4'), (5, 'd4', 'c1')) x(n, v, c);
SQL
}
invitado() { sql -c "select coalesce((select concat_ws(' ', right(invita_id::text, 2), estado, causa, viajes) from referidos), 'nadie') || ' · ' || (select count(*) from privado.novedades)"; }
sin_invitados
a_la_vez "poner_codigo CFHJKM 1" "poner_codigo cfhjkm"
igual "el mismo código dos veces a la vez" "bien bien 1 · a1 apuntado 0 · 0" "$r1 $r2 $esperando · $(invitado)"
sin_invitados
a_la_vez "poner_codigo CFHJKM 1" "poner_codigo CFHJKP"
igual "dos códigos distintos a la vez" "bien error PT409 1 · a1 apuntado 0 · 0" "$r1 $r2 $codigo$esperando · $(invitado)"
le_faltan 1
a_la_vez "terminar a2 c1 1" "quitar_codigo"
igual "quitarlo mientras se cuenta el último viaje" "bien error PT409 1 · a1 cuenta 5 · 1" "$r1 $r2 $codigo$esperando · $(invitado)"
le_faltan 1
a_la_vez "quitar_codigo 1" "terminar a2 c1"
igual "contar el último mientras lo quita: el viaje termina igual" "bien bien 1 · nadie · 0 completada" \
  "$r1 $r2 $esperando · $(invitado) $(sql -c "select estado from solicitudes where id = '$(id c1)'")"
le_faltan 2
a_la_vez "terminar a2 c1 1" "terminar c2 d1"
igual "los dos últimos viajes a la vez" "bien bien 1 · a1 cuenta 5 · 1" "$r1 $r2 $esperando · $(invitado)"
le_faltan 1
a_la_vez "terminar a2 c1 1" "terminar c1 c1"
igual "el mismo viaje, terminado por los dos a la vez" "bien bien 1 · a1 cuenta 5 · 1" "$r1 $r2 $esperando · $(invitado)"
# Dos administradores con el mismo invitado dudoso: uno lo decide y el otro lo anula.
invitado_dudoso() {
  le_faltan 1
  sql -c "update vehiculos set chapa = 'P810000' where conductor_id::text like '%8a_'" -c "delete from revisiones"
  terminar a2 c1 >/dev/null
  decidir="control \"select public.control_resolver_revision('$(sql -c "select id from revisiones where tipo = 'referido_dudoso'")', 'cuenta')\""
  anular="control \"select public.control_anular_referido('$(sql -c "select id::text || ''', ''' || cambiada_en from referidos")', 'Prueba')\""
}
invitado_dudoso
igual "la misma chapa queda por revisar" "a1 por_revisar 5 · 0" "$(invitado)"
a_la_vez "$decidir 1" "$decidir"
igual "decidirlo dos veces a la vez" "bien bien 1 · a1 cuenta 5 · 1" "$r1 $r2 $esperando · $(invitado)"
invitado_dudoso
a_la_vez "$decidir 1" "$anular"
igual "decidirlo y, a la vez, anularlo" "bien error PT409 1 · a1 cuenta 5 · 1" "$r1 $r2 $codigo$esperando · $(invitado)"
invitado_dudoso
a_la_vez "$anular 1" "$decidir"
igual "y al revés" "bien error PT409 1 · a1 no_cuenta anulado 5 · 0" "$r1 $r2 $codigo$esperando · $(invitado)"
a_la_vez "como a2 \"select public.mis_referidos() ->> 'codigo'\" 1" "como a2 \"select public.mis_referidos() ->> 'codigo'\""
igual "crear su código dos veces a la vez" "bien bien 1 iguales" "$r1 $r2 $esperando $([ "$(primera <"$DIR/1")" = "$(primera <"$DIR/2")" ] && echo iguales)"

# 11p. Los premios por invitar (8D2), con su prueba SQL y más vueltas al azar.
if sql -f 50_premios.sql >"$DIR/50" 2>&1; then grep -E '✔|bytes|vueltas' "$DIR/50"; else echo "✘ 50_premios.sql"; cat "$DIR/50"; fallos=$((fallos + 1)); fi
azar=
for s in 01 02 03 04 05 06 07 08 09 10; do
  salida=$(sql -v vueltas=25 -v semilla=0.$s -f 50_premios.sql 2>&1) || azar="$azar 0.$s: $(grep -m1 ERROR <<<"$salida")"
done
igual "250 vueltas de premios quitados" "" "$azar"
if sql -f 51_cerca_y_solos.sql >"$DIR/51" 2>&1; then grep -E '✔|bytes' "$DIR/51"; else echo "✘ 51_cerca_y_solos.sql"; cat "$DIR/51"; fallos=$((fallos + 1)); fi
if sql -f 57_hora_de_cuba.sql >"$DIR/57" 2>&1; then grep -E '✔|bytes' "$DIR/57"; else echo "✘ 57_hora_de_cuba.sql"; cat "$DIR/57"; fallos=$((fallos + 1)); fi
# con_invitados META N: cobrando, a1 y a2 en pausa, y a a1 le faltan por contar N invitados (f1, f2…), con esa meta.
con_invitados() {
  sin_invitados; sin_pagos false
  sql -c "update ajustes set cobro_desde = now() - interval '60 days'; delete from privado.plazos; delete from licencias_cambios;
    update funciones set valores = jsonb_build_object('ref_meta', $1) where clave = 'referidos';
    insert into referidos (id, invita_id, clase, viajes_meta, puesto_en, hasta) select ('80000000-0000-0000-0000-0000000000f' || n)::uuid, $a1, 'conductor', 5,
      now() - interval '1 day', now() + interval '59 days' from generate_series(1, $2) n"
}
servidor() {
  hablar <<SQL
begin;
$1;
select pg_sleep(${2:-0});
commit;
SQL
}
cuenta() { servidor "select privado.dar_por_contado('$(id "f$1")')" "${2:-0}"; }
reparte() { servidor "select privado.repartir_premios()" "${1:-0}"; }
premios() { sql -c "select count(*) || ' de ' || coalesce(sum(invitados), 0) || ', gastados ' || (select count(*) from referidos where premio_id is not null) from privado.premios"; }
con_invitados 2 2
a_la_vez "cuenta 1 1" "cuenta 2"
igual "dos invitados llegan a la meta a la vez" "bien bien 1 · 1 de 2, gastados 2" "$r1 $r2 $esperando · $(premios)"
con_invitados 1 2
a_la_vez "cuenta 1 1" "cuenta 2"
igual "con la meta en uno, los dos a la vez: un premio" "bien bien 1 · 1 de 1, gastados 1" "$r1 $r2 $esperando · $(premios)"
a_la_vez "reparte 1" "reparte"
igual "sumarlo dos veces a la vez" "bien bien 1 · 1 0 · a1=30 a2=-10" "$r1 $r2 $esperando · $(primera <"$DIR/1") $(primera <"$DIR/2") · $(dias)"
con_invitados 1 1; cuenta 1 >/dev/null
a_la_vez "reparte 1" "$efectivo"
igual "sumarlo y, a la vez, pagar" "bien bien 1 · a1=60 a2=-10" "$r1 $r2 $esperando · $(dias)"
con_invitados 1 1; cuenta 1 >/dev/null
a_la_vez "$efectivo 1" "reparte"
igual "pagar y, a la vez, sumarlo" "bien bien 1 · a1=60 a2=-10" "$r1 $r2 $esperando · $(dias)"
# quitar: la orden de quitar el premio de a1, con lo que se ve ahora.
quitar() {
  local p; p=$(sql -c "select id from privado.premios")
  echo "control \"select public.control_deshacer_premio('$p', '$(control "select public.control_vista_previa_deshacer_premio('$p') ->> 'huella'" | primera)', 'Prueba')\""
}
con_invitados 1 1; cuenta 1 >/dev/null; quita=$(quitar)
a_la_vez "reparte 1" "$quita"
igual "quitarlo mientras se suma: hay que mirarlo otra vez" "bien error PT409 1 · a1=30 a2=-10" "$r1 $r2 $codigo$esperando · $(dias)"
quita=$(quitar)
a_la_vez "$quita 1" "$quita"
igual "quitarlo dos veces a la vez" "bien bien 1 · a1=-10 a2=-10 · 2" "$r1 $r2 $esperando · $(dias) · $(sql -c "select count(*) from licencias_cambios")"
con_invitados 1 1; cuenta 1 >/dev/null
a_la_vez "$(quitar) 1" "reparte"
igual "sumarlo mientras se quita: no se suma" "bien bien 1 · 0 · a1=-10 a2=-10" "$r1 $r2 $esperando · $(primera <"$DIR/2") · $(dias)"
# Con los pagos ocupados, el viaje que da el premio termina sin esperar.
le_faltan 1
sql -c "update vehiculos set chapa = 'P8100' || right(conductor_id::text, 2); update funciones set valores = '{\"ref_meta\": 1}' where clave = 'referidos'"
a_la_vez "servidor 'select public.turno_de_cobro()' 3" "terminar a2 c1"
igual "ganar con los pagos ocupados no espera" "bien bien 0 · 1 de 1, gastados 1" "$r1 $r2 $esperando · $(premios)"
# Cruzadas y sin esperas: contar, sumar, pagar, anular, quitar y cambiar el margen. Nunca hay bloqueo mutuo.
: >"$DIR/cruces"
for v in 1 2 3 4 5 6 7 8; do
  con_invitados 1 3; cuenta 1 >/dev/null; quita=$(quitar)
  anula="control \"select public.control_anular_referido('$(sql -c "select id::text || ''', ''' || cambiada_en from referidos where estado = 'cuenta'")', 'Prueba')\""
  cuenta 2 >>"$DIR/cruces" 2>&1 &
  reparte >>"$DIR/cruces" 2>&1 &
  cuenta 3 >>"$DIR/cruces" 2>&1 &
  eval "$efectivo" >>"$DIR/cruces" 2>&1 &
  eval "$anula" >>"$DIR/cruces" 2>&1 &
  eval "$quita" >>"$DIR/cruces" 2>&1 &
  control "select public.control_cambiar_ajustes('{\"dias_margen\": $v}')" >>"$DIR/cruces" 2>&1 &
  wait
done
igual "8 vueltas de premios cruzados" "0 1 de 1, gastados 1" "$(grep -c 40P01 "$DIR/cruces" || true) $(premios)"
sin_pagos false
sql -c "update ajustes set dias_margen = 5, cobro_desde = null; update funciones set valores = '{}' where clave = 'referidos'; delete from licencias_cambios"

# 11q. Los niveles (8H1). La prueba SQL usa distancias y va en «SQL con PostGIS»; aquí, lo de a la vez. Su nivel: nivel, viajes y novedades de a2.
igual "los viajes de antes se cuentan al aplicarla" "3 1" "$niveles_antes"
igual "y los de este mes gastan el tope con ese cliente" "3" "$del_mes"
sql -c "update funciones set encendida = true, desde_version = '0.3.0' where clave = 'niveles'"
su_nivel() { sql -c "select nivel || ' ' || viajes || ' · ' || (select count(*) from privado.novedades where tipo = 'niveles') from privado.niveles where usuario_id::text like '%8a2'"; }
repasa() { servidor "select privado.repasar_niveles()" "${1:-0}"; }
# con_nivel NIVEL VIAJES DÍAS: así está a2, con dos viajes en marcha; con más de 90 días, ya avisado y le toca bajar.
con_nivel() {
  le_faltan 2
  sql -c "delete from privado.niveles; delete from privado.niveles_clientes; insert into privado.niveles (usuario_id, nivel, viajes, ultimo_viaje, desde, avisado_en, baja_en)
    select '00000000-0000-0000-0000-0000000008a2', $1, $2, d, d, case when $3 > 90 then now() - interval '16 days' end, case when $3 > 90 then now() - interval '1 day' end
    from (select now() - interval '$3 days' as d) x"
}
con_nivel 1 48 0
a_la_vez "terminar a2 c1 1" "terminar c2 d1"
igual "dos viajes a la vez: cuentan los dos y sube una vez" "bien bien 1 · 2 50 · 1" "$r1 $r2 $esperando · $(su_nivel)"
con_nivel 1 49 0
a_la_vez "terminar a2 c1 1" "terminar c1 c1"
igual "el mismo viaje, terminado por los dos: cuenta uno" "bien bien 1 · 2 50 · 1" "$r1 $r2 $esperando · $(su_nivel)"
# Los dos con c1, que ya lleva 2 de 3 este mes (8H4).
con_nivel 1 10 0
sql -c "update solicitudes set cliente_id = '00000000-0000-0000-0000-0000000008c1' where id = '$(id d1)'; insert into privado.niveles_clientes
  values ('00000000-0000-0000-0000-0000000008a2', '00000000-0000-0000-0000-0000000008c1', date_trunc('month', now() at time zone 'America/Havana')::date, 2)"
a_la_vez "terminar a2 c1 1" "terminar c1 d1"
igual "dos viajes a la vez con el mismo cliente y sitio para uno: suma uno" "bien bien 1 · 1 11 · 0 · 3" \
  "$r1 $r2 $esperando · $(su_nivel) · $(sql -c 'select viajes from privado.niveles_clientes')"
con_nivel 1 50 0
a_la_vez "como a2 'select public.mi_nivel()' 1" "repasa"
igual "subir al mirarlo y en el repaso, a la vez" "bien bien 1 · 2 50 · 1" "$r1 $r2 $esperando · $(su_nivel)"
con_nivel 3 300 95
a_la_vez "repasa 1" "terminar a2 c1"
igual "un viaje mientras el repaso le baja: vuelve a subir" "bien bien 1 · 3 301 · 2" "$r1 $r2 $esperando · $(su_nivel)"
con_nivel 3 300 95
a_la_vez "terminar a2 c1 1" "repasa"
igual "y si el viaje va antes, no baja" "bien bien 1 · 3 301 · 0" "$r1 $r2 $esperando · $(su_nivel)"
: >"$DIR/cruces"
for v in 1 2 3 4 5 6; do
  con_nivel 3 300 95
  repasa >>"$DIR/cruces" 2>&1 &
  terminar a2 c1 >>"$DIR/cruces" 2>&1 &
  terminar c2 d1 >>"$DIR/cruces" 2>&1 &
  como a2 'select public.mi_nivel()' >>"$DIR/cruces" 2>&1 &
  como a1 'select public.mi_nivel()' >>"$DIR/cruces" 2>&1 &
  wait
done
igual "6 vueltas de viajes, repaso y «Mi nivel» cruzados" "0 3 302" "$(grep -c 'ERROR' "$DIR/cruces" || true) $(su_nivel | cut -d· -f1 | xargs)"
sql -c "update funciones set encendida = false, desde_version = null where clave = 'niveles'; delete from privado.niveles; delete from privado.niveles_clientes"
sin_invitados
sql -c "delete from privado.codigos_invitar; delete from dispositivos; update funciones set encendida = false, desde_version = null where clave = 'referidos'"

# 11r. Los negocios (8F1): el tope por persona y una categoría que se apaga mientras alguien la elige.
sql -c "update funciones set encendida = true, desde_version = '0.4.0' where clave = 'negocios'" \
  -c "insert into dispositivos (usuario_id, instalacion_id, version_app) select id, 'negocio-tel-' || right(id::text, 2), '0.4.0' from perfiles where right(id::text, 2) in ('c1', 'c2')"
negocio() { echo "00000000-0000-0000-0000-0000000541$1"; }
comida=$(sql -c "select id from negocio_categorias where nombre = 'Comida'")
a_la_vez "como c1 \"select public.guardar_negocio('$(negocio 01)', '{}')\" 1" "como c1 \"select public.guardar_negocio('$(negocio 02)', '{}')\""
igual "dos negocios a la vez, con sitio para uno" "bien error PT409 1 · 1" "$r1 $r2 $codigo$esperando · $(sql -c "select count(*) from negocios")"
apagar="control \"select public.control_categorias('{\\\"categoria\\\": {\\\"id\\\": $comida, \\\"activa\\\": false}}', (public.control_categorias() ->> 'cambiada_en')::timestamptz)\""
elegir="como c2 \"select public.guardar_negocio('$(negocio 03)', '{\\\"categoria\\\": $comida}')\""
a_la_vez "$elegir 1" "$apagar"
igual "apagar la categoría que alguien está eligiendo" "bien bien 1 · Otros" "$r1 $r2 $esperando · $(sql -c "select c.nombre from negocios n join negocio_categorias c on c.id = n.categoria_id")"
sql -c "delete from negocios" -c "update negocio_categorias set activa = true"
a_la_vez "$apagar 1" "$elegir"
igual "y elegirla cuando se está apagando" "bien error 23514 1 · 0" "$r1 $r2 $codigo$esperando · $(sql -c "select count(*) from negocios")"
sql -c "update negocio_categorias set activa = true" -c "update funciones set encendida = false, desde_version = null where clave = 'negocios'" -c "delete from dispositivos"

# 12. Si Realtime falla de verdad, cada operación queda guardada igual.
sql -c "delete from solicitudes; delete from realtime.messages"
sql <<'SQL'
create or replace function realtime.send(jsonb, text, text, boolean) returns void language plpgsql as
  $$ begin raise exception 'Realtime caído'; end $$;
SQL
con_fallo() { "$@" >"$DIR/f" 2>&1 && grep -q 'WARNING.*No se pudo mandar el aviso' "$DIR/f" && echo bien || echo mal; }
pedir c1 c1 >/dev/null
r=$(con_fallo ofertar a2 f2 c1)
r="$r $(con_fallo como a2 "select public.retirar_oferta('$(id f2)')")"
r="$r $(con_fallo ofertar a1 f1 c1) $(con_fallo aceptar c1 f1) $(estado)"
r="$r $(con_fallo cancelar_viaje a1 c1) $(estado)"
pedir c2 c2 >/dev/null
r="$r $(con_fallo ofertar a1 f3 c2) $(con_fallo aceptar c2 f3) $(con_fallo cancelar c2 c2)"
igual "operaciones con los avisos caídos" \
  "bien bien bien bien asignada a1 bien cancelada conductor a1 bien bien bien retirada,aceptada,aceptada cancelada cliente a1" \
  "$r $(sql -c "select string_agg(estado::text, ',' order by id desc) from ofertas where id <> '$(id f3)'"),$(sql -c \
  "select estado from ofertas where id = '$(id f3)'") $(sql -c "select concat_ws(' ', estado, cancelada_por, right(conductor_id::text, 2)) from solicitudes where id = '$(id c2)'")"

# 13. La app de control con muchos datos: 5.000 conductores, 5.000 clientes y 100.000 pedidos. Enseña lo que tarda y lo que baja.
sql <<'SQL'
alter table solicitudes disable trigger user; alter table perfiles disable trigger user; alter table licencias disable trigger user;
create function pg_temp.u(n bigint) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid $$;
insert into auth.users (id) select pg_temp.u(n) from generate_series(1, 10000) n;
insert into perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, creado_en)
select pg_temp.u(n), 'Persona Número ' || n, case when n <= 5000 then 'conductor' else 'cliente' end::rol_usuario, 'Ciudad ' || n % 20,
       '+53 5 ' || lpad(n::text, 7, '0'), true, now() - interval '300 days' from generate_series(1, 10000) n;
insert into vehiculos (conductor_id, tipo, marca, chapa, color)
select pg_temp.u(n), 'moto', 'Suzuki', 'P' || lpad(n::text, 6, '0'), 'Roja' from generate_series(1, 5000) n;
insert into dispositivos (usuario_id, instalacion_id, modelo, version_app, ultimo_acceso)
select pg_temp.u(n), 'telefono-' || n, 'Redmi', '0.' || n % 5 || '.0', now() - make_interval(hours => (n % 1500)::int) from generate_series(1, 10000) n;
insert into licencias (usuario_id, dispositivo_id, desde, conductor_desde, hasta)
select d.usuario_id, d.id, now() - interval '300 days', now() - interval '300 days', now() from dispositivos d where d.instalacion_id like 'telefono-%'
on conflict do nothing;
insert into eventos_uso (usuario_id, tipo, momento)
select pg_temp.u(1 + n % 10000), 'inicio', now() - make_interval(mins => (n * 2)::int) from generate_series(1, 200000) n;
insert into solicitudes (id, cliente_id, origen, ciudad, estado, creada_en, recogida_en, cerrada_en, conductor_id)
select gen_random_uuid(), pg_temp.u(5001 + n % 5000), '-79.96 22.4', 'Ciudad', 'completada', t, t, t, pg_temp.u(1 + (n * 7) % 5000)
from (select n, now() - make_interval(mins => (n * 5)::int) as t from generate_series(1, 100000) n) x;
insert into contactos (id, cliente_id, conductor_id, medio, en, dia)
select gen_random_uuid(), pg_temp.u(5001 + n % 5000), pg_temp.u(1 + (n * 3) % 5000), 'llamada', t, t::date
from (select n, now() - make_interval(mins => (n * 5)::int) as t from generate_series(1, 100000) n) x on conflict do nothing;
insert into pagos (id, medio, estado, importe, moneda, numero, telefono, cuenta, fecha, usuario_id, recibido_en, resuelto_en)
select gen_random_uuid(), 'transferencia', case when n <= 300 then 'por_revisar' else 'confirmado' end, 500, 'CUP', 'FALSO' || lpad(n::text, 8, '0'), '50000000',
       '3333', now()::date, pg_temp.u(1 + n % 5000), now() - make_interval(mins => n::int), case when n > 300 then now() - make_interval(mins => n::int) end
from generate_series(1, 60000) n;
update ajustes set cobro_desde = now() - interval '200 days';
analyze;
SQL
# medir NOMBRE LLAMADA [QUIÉN]: milisegundos y bytes. Avisa si pasa de 3 s: la petición de la app se corta a los 8.
medir() {
  local r ms
  r=$(sql <<SQL
set request.jwt.claims = '{"sub": "${3:-00000000-0000-0000-0000-0000000008c2}", "role": "authenticated", "app_metadata": {"rol": "admin"}}';
set jit = off; -- como en la nube
select clock_timestamp() as t \gset
select octet_length(($2)::text) as bytes \gset
select round(extract(epoch from clock_timestamp() - :'t') * 1000) || ' ' || :bytes;
SQL
)
  ms=${r% *}
  echo "  $1: $ms ms, ${r#* } bytes"
  [ "$ms" -lt 3000 ] || { echo "✘ $1 tarda demasiado"; fallos=$((fallos + 1)); }
}
medir "resumen" "public.control_resumen()"
medir "conductores" "public.control_conductores()"
medir "funciones" "public.control_funciones()"
medir "tarjetas de cobro" "public.control_tarjetas()"
medir "conductores por uso" "public.control_conductores('{}', 'uso')"
medir "conductores con todo" "public.control_conductores('{\"texto\": \"persona\", \"estado\": \"prueba\", \"min_viajes\": 1, \"min_llamadas\": 1}', 'uso_asc', 3)"
medir "sin usar 7 días" "public.control_conductores('{\"rol\": \"todos\", \"uso\": \"sin7\"}', 'ultimo_uso_asc')"
medir "conductores del mes" "public.control_conductores('{\"rol\": \"todos\", \"periodo\": \"mes\"}', 'uso')"
medir "clientes con pedidos" "public.control_conductores('{\"rol\": \"cliente\", \"periodo\": \"mes\", \"min_pedidos\": 1}')"
medir "tarifa a 250, vista previa" "public.control_vista_previa_tarifa(null, null, '{\"ciudad\": \"ciudad 7\"}')"
# A los 5.000 a la vez, con sus triggers, y deshacerlo.
sql -c "alter table licencias enable trigger user"
# Con las estadísticas de antes de darlos, sin ninguna avería, y con las de después: PostgreSQL no hace el mismo plan. Y con las de una tabla
# recién vaciada y sin limpiar, páginas y 0 filas, que es con las que tardaba 7 s (S-F25): el limpiador solo no llega siempre a tiempo.
sql -c "alter table privado.plazos set (autovacuum_enabled = false)"
for cuando in antes después vaciada; do
  case $cuando in antes) averia=$(id d9) ;; después) averia=$(id d8) ;; *) averia=$(id d7) ;; esac
  echo "  Con las estadísticas de $cuando:"
  sql -c "analyze"
  # «analyze» no siempre las deja así: se ponen a mano.
  [ $cuando != vaciada ] || sql -c "update pg_class set relpages = greatest(relpages, 1), reltuples = 0 where oid = 'privado.plazos'::regclass"
  huella=$(control "select public.control_vista_previa_dias(3, null, '{}') ->> 'huella'" | primera)
  medir "días por avería a todos, vista previa" "public.control_vista_previa_dias(3, null, '{}')"
  medir "días por avería a todos" "public.control_dar_dias('$averia', '$huella', 3, 'Se cayó la red', null, '{}')"
  igual "a todos los que tienen plazo" "t" "$(sql -c "select personas >= 5000 from privado.averias where id = '$averia'")"
  [ $cuando != después ] || sql -c "analyze"
  if [ $cuando = vaciada ]; then
    igual "páginas y 0 filas, según las estadísticas" "t" "$(sql -c "select relpages > 0 and reltuples = 0 from pg_class where oid = 'privado.plazos'::regclass")"
  fi
  medir "deshacerlos, vista previa" "public.control_vista_previa_deshacer_dias('$averia')"
  huella=$(control "select public.control_vista_previa_deshacer_dias('$averia') ->> 'huella'" | primera)
  medir "deshacerlos" "public.control_deshacer_dias('$averia', '$huella')"
  igual "y vuelven todos a su fecha" "0 t" "$(sql -c "select concat_ws(' ', count(*), (select deshecha_en is not null from privado.averias where id = '$averia')) from privado.averias_usuarios u join licencias l using (usuario_id), ajustes a, plazo_licencia(l, a) z where z.vence <> u.antes")"
done
sql -c "alter table privado.plazos reset (autovacuum_enabled)"
sql -c "alter table licencias disable trigger user"
medir "pagos por revisar" "public.control_pagos('por_revisar')"
medir "pagos confirmados" "public.control_pagos('confirmado', 5)"
medir "50 SMS" "public.control_recibir_sms((select jsonb_agg(jsonb_build_object('id', gen_random_uuid(), 'numero', 'NUEVO' || lpad(n::text, 8, '0'), 'importe', 500,
  'fecha', now()::date, 'cuenta', '3333', 'telefono', '5' || lpad(n::text, 7, '0'))) from generate_series(1, 50) n))"
sql -c "update ajustes set comprobar_numero_sms = true; update licencias set comprobar_antes = now() - interval '1 day', conductor_desde = now() - interval '100 days';
  insert into privado.codigos_numero (codigo, usuario_id, telefono) select lpad(n::text, 8, '0'), p.id, telefono_normal(p.telefono)
  from generate_series(1, 5000) n join perfiles p on p.id = ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid"
medir "50 números" "public.control_recibir_numeros((select jsonb_agg(jsonb_build_object('id', gen_random_uuid(), 'codigo', lpad(n::text, 8, '0'), 'telefono', '+535' || lpad(n::text, 7, '0'), 'hace_s', 60)) from generate_series(1, 50) n), true)"
medir "conductores sin comprobar" "public.control_conductores('{\"causa\": \"numero_sin_comprobar\"}')"
medir "ficha" "public.control_ficha('00000000-0000-0000-0001-000000000007')"
# Lo del diseño de control (8J9), en lo peor: los 5.000 en espera, 500 chapas de dos en dos y 1.000 teléfonos repetidos.
sql <<'SQL'
alter table vehiculos disable trigger user; alter table privado.esperas_pago disable trigger user;
delete from revisiones; delete from privado.esperas_pago; delete from pagos_esperados;
create temp table c as select n, ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid as id from generate_series(1, 5000) n;
update vehiculos v set chapa = 'R' || lpad((c.n / 2)::text, 6, '0') from c where c.id = v.conductor_id and c.n between 2 and 1001;
insert into revisiones (usuario_id, tipo, resumen, creada_en)
select c.id, 'chapa_repetida', resumen(chapa_normal(v.chapa)), now() - make_interval(mins => c.n) from c join vehiculos v on v.conductor_id = c.id where c.n between 2 and 1001;
insert into telefonos_usados (resumen, usuario_id) select resumen(telefono_normal(p.telefono)), c.id from c join perfiles p on p.id = c.id where c.n between 2001 and 3000
on conflict (resumen) do update set usuario_id = excluded.usuario_id;
insert into revisiones (usuario_id, tipo, resumen, creada_en)
select o.id, 'telefono_repetido', resumen(telefono_normal(p.telefono)), now() - make_interval(days => 1, mins => c.n)
from c join perfiles p on p.id = c.id join c o on o.n = c.n + 1000 where c.n between 2001 and 3000;
insert into pagos_esperados (id, usuario_id, tarifa_id, nombre, importe, moneda, dias, avisado_en)
select c.id, c.id, (select id from tarifas limit 1), 'Normal', 500, 'CUP', 30, now() - make_interval(hours => c.n % 50) from c;
insert into privado.esperas_pago (usuario_id, id, estado, deuda, importe, moneda, dias, empezado_en, avisado_en, desde, antes, vencida_en, sin_leer)
select c.id, c.id, case when h >= 30 then 'a_mano' else 'esperando' end, c.id, 500, 'CUP', 30, t, t, t, t + interval '24 hours', case when h >= 30 then now() end, h >= 40
from c, lateral (select c.n % 50 as h) z, lateral (select now() - make_interval(hours => h) - interval '1 minute' as t) y;
analyze;
SQL
igual "5.000 en espera, cada uno en su cuenta" "2000 1000 600 2400 · 1500" "$(sql -c "set request.jwt.claims = '{\"app_metadata\": {\"rol\": \"admin\"}}'" -c "select concat_ws(' ', r #>> '{pagos,espera_vencida}',
  r #>> '{pagos,espera_sin_leer}', r #>> '{pagos,espera_por_leer}', r #>> '{pagos,espera_a_tiempo}', '·', r ->> 'cuentas_por_decidir') from control_resumen() r")"
medir "resumen con 5.000 en espera y 1.500 cuentas por decidir" "public.control_resumen()"
medir "cuentas por decidir, teléfonos" "public.control_cuentas_por_decidir()"
medir "cuentas por decidir, chapas" "public.control_cuentas_por_decidir(jsonb_build_object('creada_en', now() - interval '1 day', 'id', gen_random_uuid()))"
medir "por revisar, el de antes" "(select jsonb_agg(x) from public.control_por_revisar() x)"
quitar=$(sql -c "select id::text || ''', ''' || md5(gente::text) from privado.casos_por_decidir() where chapa = 'R000250'")
medir "quitar una chapa repetida" "public.control_quitar_chapa_repetida('$quitar')"
igual "y queda un caso menos" "1499" "$(sql -c "select count(*) from privado.casos_por_decidir()")"
sql -c "delete from revisiones" -c "alter table vehiculos enable trigger user" -c "alter table privado.esperas_pago enable trigger user"
# «Puede ser de…» (8B17): 350 sin saber de quién son (300 y los 50 SMS de antes) y los 5.000 esperando ese importe sin dar número.
sql -c "alter table pagos disable trigger user; update pagos set usuario_id = null, razones = '{sin_conductor}' where estado = 'por_revisar'; alter table pagos enable trigger user; analyze pagos"
puede() { sql -c "select count(privado.puede_ser_de(g)) || ' de ' || count(*) from pagos g where g.estado = 'por_revisar'"; }
igual "con 5.000 posibles, propone en todos" "350 de 350" "$(puede)"
medir "pagos por revisar, 5.000 posibles" "public.control_pagos('por_revisar')"
medir "50 SMS sin saber de quién, 5.000 esperando" "public.control_recibir_sms((select jsonb_agg(jsonb_build_object('id', gen_random_uuid(), 'numero', 'CRUCE' || lpad(n::text, 8, '0'),
  'importe', 500, 'fecha', now()::date, 'cuenta', '3333')) from generate_series(1, 50) n))"
# Lo peor: sus deudas ya están pagadas, y hay que mirarlas todas para no proponer a nadie.
sql -c "alter table pagos disable trigger user; update pagos set esperado_id = usuario_id where estado = 'confirmado' and exists (select 1 from pagos_esperados e where e.id = pagos.usuario_id);
  alter table pagos enable trigger user; analyze pagos"
medir "pagos por revisar, 5.000 con la deuda ya pagada" "public.control_pagos('por_revisar')"
igual "y no propone a nadie" "0 de 400" "$(puede)"
# Guardar la chapa (S-F23), con 5.000 transportes: una que nadie lleva y una repetida.
sql -c "create function guardar_chapa(p_quien uuid, p_chapa text) returns text language sql volatile as
  'update public.vehiculos set chapa = p_chapa where conductor_id = p_quien returning chapa'"
medir "guardar una chapa" "guardar_chapa('00000000-0000-0000-0001-000000000007', 'Z000001')"
medir "guardar una chapa que ya lleva otro" "guardar_chapa('00000000-0000-0000-0001-000000000008', 'P004000')"
igual "y solo la repetida avisa" "1" "$(sql -c "select count(*) from revisiones")"
sql -c "delete from revisiones" -c "drop function guardar_chapa(uuid, text)"

# 14. La limpieza (4.4) no espera a quien está usando la app: salta el pedido ocupado y lo borra en la pasada siguiente.
sql -c "update solicitudes set cerrada_en = now() - interval '13 months' where id in ('$(id c1)', '$(id c2)')"
sql -c "begin; select 1 from solicitudes where id = '$(id c1)' for update; select pg_sleep(3); commit" >/dev/null &
sleep 1
r=$(sql -c "set statement_timeout = '1500ms'; select privado.olvidar_viajes()")
wait
igual "limpiar con un pedido ocupado" "1 1 0" "$r $(sql -c "select privado.olvidar_viajes()") $(sql -c "select privado.olvidar_viajes()")"
# Y una pasada llena con muchos datos.
sql -c "update solicitudes set cerrada_en = cerrada_en - interval '6 months'; update eventos_uso set momento = momento - interval '6 months'; analyze"
medir "cuánto se borraría" "public.control_vista_previa_limpieza()"
medir "cuánto se borraría con todo al mínimo" "public.control_vista_previa_limpieza((select jsonb_object_agg(c.clave, c.minimo) from privado.campos_funcion c where c.funcion = 'limpieza'))"
medir "limpiar lo que no tenía tarea" "privado.olvidar_lo_demas()"
# Los 5.000 esperan un pago: lo suyo no se toca hasta que se decide.
igual "lo de quien espera un pago se queda" "true 0" "$(sql -c "create temp table antes as select s.id from solicitudes s join privado.esperas_pago e on e.usuario_id in (s.cliente_id, s.conductor_id) and e.estado = 'esperando' where s.cerrada_en < now() - interval '12 months'" \
  -c "do \$\$ begin perform privado.olvidar_viajes(); end \$\$" -c "select (count(*) > 100) || ' ' || count(*) filter (where not exists (select 1 from solicitudes s where s.id = a.id)) from antes a")"
sql -c "alter table privado.esperas_pago disable trigger user; delete from privado.esperas_pago; alter table privado.esperas_pago enable trigger user" \
  -c "alter table pagos_esperados disable trigger user; update pagos_esperados set estado = 'pagado' where estado = 'abierto'; alter table pagos_esperados enable trigger user"
medir "limpiar 500 pedidos" "privado.olvidar_viajes()"
medir "limpiar 5000 eventos" "privado.olvidar_eventos()"
igual "pasadas apuntadas" "eventos 5000,viajes 500" "$(sql -c "select string_agg(que || ' ' || filas, ',' order by que) from privado.limpiezas where filas >= 500")"

# 15. Domicilios con los 5.000 conductores disponibles en la misma ciudad y 1.000 pedidos abiertos, la mitad domicilios. Las distancias son
# imitadas y no hay índice de posición: aquí se miran todos, que es lo peor, pero sin lo que cuesta medir de verdad cada distancia.
sql <<'SQL'
create or replace function realtime.send(jsonb, text, text, boolean) returns void language sql as
  $$ insert into realtime.messages values ($3, 'broadcast', $1, $2, $4) $$;
update ajustes set cobro_desde = null, comprobar_numero_sms = false;
update licencias set estado = 'activa', causa = null, hasta = now() + interval '30 days';
update perfiles set ciudad = 'Pedilandia', ubicacion = '-79.96 22.4', ubicacion_en = now(), disponible = rol = 'conductor' where id::text like '00000000-0000-0000-0001-%';
update dispositivos set version_app = '0.3.0';
update funciones set encendida = true, desde_version = '0.3.0' where clave = 'domicilio';
insert into solicitudes (id, cliente_id, origen, ciudad, punto_referencia, destino_texto, destino, nota, es_domicilio, creada_en)
select ('45000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid, ('00000000-0000-0000-0001-' || lpad((5000 + n)::text, 12, '0'))::uuid, '-79.96 22.4', 'Pedilandia',
  'Frente al parque', 'Calle Colón 118', '-79.97 22.41', 'Dos pares de zapatos', n % 2 = 0, now() - make_interval(secs => n) from generate_series(1, 1000) n;
insert into domicilios (solicitud_id, tipo, icono, tamano, cerca, recibe_nombre, recibe_telefono, cobro, paga)
select id, 'Paquete', 'paquete', 'Cabe en mochila', 'Calle Colón', 'Marta Inventada', '+53 5 000 0000', 1500, 'manda' from solicitudes where es_domicilio;
analyze;
SQL
persona() { echo "00000000-0000-0000-0001-$(printf %012d "$1")"; }
pedido() { echo "45000000-0000-0000-0001-$(printf %012d "$1")"; }
pide_uno="(select json_agg(x) from public.pedir_domicilio(gen_random_uuid(), 22.4, -79.96, 'Pedilandia', 'Frente al parque', 'Calle Colón 118', 22.41, -79.97, p_nota => 'Zapatos',
  p_domicilio => '{\"tipo\": \"Paquete\", \"tamano\": \"Una caja\", \"recibe\": \"Marta\", \"telefono\": \"50000000\", \"cobro\": 1500, \"paga\": \"manda\"}') x)"
cerca() { echo "(select json_agg(x) from public.solicitudes_cercanas(${1:-}) x)"; }
abrir() { echo "public.abrir_app('telefono-$1', 'Redmi', '$2', '0', 0)"; }
echo "  Domicilios:"
medir "pedir un viaje" "(select json_agg(x) from public.pedir_viaje(gen_random_uuid(), 22.4, -79.96, 'Pedilandia') x)" "$(persona 6001)"
medir "pedir un domicilio" "$pide_uno" "$(persona 6002)"
medir "solicitudes cerca, 20" "$(cerca)" "$(persona 7)"
medir "las 20 siguientes" "$(cerca "'$(pedido 500)'")" "$(persona 7)"
medir "listas del domicilio" "public.domicilio_listas()" "$(persona 6002)"
medir "no quiero domicilios" "public.acepto_domicilios(false)" "$(persona 8)"
medir "solicitudes cerca, sin domicilios" "$(cerca)" "$(persona 8)"
medir "ofertar" "(select json_agg(x) from public.enviar_oferta('$(id e1)', '$(pedido 1000)', 300, 'CUP', 8) x)" "$(persona 7)"
sql -c "insert into ofertas (id, solicitud_id, conductor_id, precio, moneda, distancia_m) select gen_random_uuid(), '$(pedido 1000)', p.id, 300, 'CUP', 500
  from perfiles p where p.id between '$(persona 100)' and '$(persona 139)'"
medir "ofertas de un domicilio, 20 de 41" "(select json_agg(x) from public.ofertas_recibidas('$(pedido 1000)') x)" "$(persona 6000)"
igual "de 20 en 20" "20" "$(sql -c "set request.jwt.claims = '{\"sub\": \"$(persona 6000)\"}'" -c "select count(*) from public.ofertas_recibidas('$(pedido 1000)')")"
medir "aceptar" "(select json_agg(x) from public.aceptar_oferta('$(id e1)') x)" "$(persona 6000)"
medir "viaje actual del conductor" "(select json_agg(x) from public.viaje_actual() x)" "$(persona 7)"
medir "abrir la app, quien lo manda" "$(abrir 6000 0.3.0)" "$(persona 6000)"
sql -c "update domicilios set codigo = '1234' where solicitud_id = '$(pedido 1000)'"
medir "recogido" "public.recogido('$(pedido 1000)')" "$(persona 7)"
medir "código que no es" "public.entregar('$(pedido 1000)', '0000')" "$(persona 7)"
medir "entregar sin código" "public.entregar('$(pedido 1000)', null, 'no_contesta')" "$(persona 7)"
medir "ya le di el dinero" "public.dinero_devuelto('$(pedido 1000)')" "$(persona 7)"
medir "archivo del conductor" "public.mis_viajes()" "$(persona 7)"
medir "abrir la app, conductor" "$(abrir 9 0.3.0)" "$(persona 9)"
medir "abrir la app instalada, conductor" "$(abrir 9 0.2.0)" "$(persona 9)"
medir "funciones, con los que hay en marcha" "public.control_funciones()"
# Lo peor al contar: ninguno la entiende y hay que mirar a los 5.000.
sql -c "update dispositivos set version_app = '0.2.0' where usuario_id < '$(persona 5001)'"
medir "pedir un domicilio que nadie puede llevar" "$pide_uno" "$(persona 6003)"

# 20.000 ya cerrados: 5.000 por aclarar, y unos 9.900 de hace más de 7 días, con los datos de quien recibe por borrar.
sql <<'SQL'
insert into solicitudes (id, cliente_id, conductor_id, origen, ciudad, nota, es_domicilio, estado, creada_en, recogida_en, cerrada_en)
select ('46000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid, ('00000000-0000-0000-0001-' || lpad((5001 + n % 5000)::text, 12, '0'))::uuid,
  ('00000000-0000-0000-0001-' || lpad((1 + n % 5000)::text, 12, '0'))::uuid, '-79.96 22.4', 'Pedilandia', 'Zapatos', true, 'completada',
  z.en, z.en, z.en from generate_series(1, 20000) n cross join lateral (select now() - make_interval(mins => n) as en) z;
insert into domicilios (solicitud_id, tipo, icono, tamano, recibe_nombre, recibe_telefono, codigo, cobro, paga, entrega, motivo, entregado_en)
select s.id, 'Paquete', 'paquete', 'Una caja', 'Marta Inventada', '+53 5 000 0000', '1234', 1500, 'manda',
  case when right(s.id::text, 1) in ('0', '4') or right(s.id::text, 2) in ('01', '21', '41', '61', '81') then 'por_aclarar' else 'entregado' end,
  case when right(s.id::text, 1) in ('0', '4') or right(s.id::text, 2) in ('01', '21', '41', '61', '81') then 'no_contesta' end, s.cerrada_en
from solicitudes s where s.id::text like '46000000-0000-0000-0001-%';
analyze;
SQL
medir "control, 20 por aclarar de 5.000" "public.control_domicilios()"
medir "borrar los datos de 500" "privado.olvidar_domicilios()"
igual "borrados de una pasada" "500" "$(sql -c "select count(*) from domicilios where solicitud_id::text like '46000000-0000-0000-0001-%' and recibe_nombre is null")"

# 16. Invitar con muchos: del 201 al 5.000 los invitó el 1. Lo que añade contar a terminar un viaje, de 100 en 100: sin invitados, a mitad, y con
# el último viaje de cada uno, que es cuando se mira todo lo suyo.
sql <<'SQL'
alter table solicitudes enable trigger user;
update dispositivos set version_app = '0.3.0';
update licencias set conductor_desde = now() - interval '300 days';
update funciones set encendida = true, desde_version = '0.3.0' where clave = 'referidos';
delete from revisiones; delete from referidos;
insert into referidos (invita_id, invitado_id, clase, viajes, viajes_meta, puesto_en, hasta)
select '00000000-0000-0000-0001-000000000001', ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid, 'conductor', case when n between 301 and 401 then 4 else 0 end, 5,
  now() - interval '700 days' + make_interval(secs => n), now() + interval '60 days' from generate_series(201, 5000) n;
insert into solicitudes (id, cliente_id, conductor_id, origen, ciudad, estado, creada_en, recogida_en, es_domicilio)
select ('47000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid, '00000000-0000-0000-0001-000000006500', ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid,
  '-79.96 22.4', 'Pedilandia', 'asignada', now() - interval '1 hour', now() - interval '1 hour', n in (100, 401) from generate_series(100, 401) n;
insert into domicilios (solicitud_id, tipo, icono, tamano, codigo, paga)
select id, 'Otro', 'otros', 'Una caja', '1234', 'manda' from solicitudes where es_domicilio and id::text like '47000000-0000-0000-0001-%';
create function terminar_uno(p uuid) returns text language sql volatile as 'select public.terminar_viaje(p)::text';
analyze;
SQL
de_la_tanda() { echo "47000000-0000-0000-0001-$(printf %012d "$1")"; }
terminar_cien() { echo "(select string_agg(terminar_uno(x.id), '') from (select id from solicitudes where id between '$(de_la_tanda "$1")' and '$(de_la_tanda "$2")' offset 0) x)"; }
echo "  Invitar:"
medir "terminar 100 viajes sin invitados" "$(terminar_cien 101 200)" "$(persona 6500)"
medir "terminar 100 viajes que suman" "$(terminar_cien 201 300)" "$(persona 6500)"
medir "terminar 100 viajes, el último de cada invitado" "$(terminar_cien 301 400)" "$(persona 6500)"
medir "entregar un domicilio, sin invitar" "public.entregar('$(de_la_tanda 100)', '1234')" "$(persona 100)"
medir "entregar un domicilio, el último de un invitado" "public.entregar('$(de_la_tanda 401)', '1234')" "$(persona 401)"
igual "suman y cuentan los que tocan" "100 101" "$(sql -c "select count(*) filter (where viajes = 1) || ' ' || count(*) filter (where estado = 'cuenta' and viajes = 5) from referidos")"
medir "«Invitar», con 4.800 invitados" "public.mis_referidos()" "$(persona 1)"
sql -c "delete from referidos where invitado_id = '$(persona 5000)'; update licencias set conductor_desde = now() - interval '1 day' where usuario_id = '$(persona 5000)'"
medir "poner un código que no es" "public.poner_codigo('CCCCCC')" "$(persona 5000)"
medir "poner el código" "public.poner_codigo('$(sql -c "select codigo from privado.codigos_invitar where usuario_id = '$(persona 1)'")')" "$(persona 5000)"
sql -c "update referidos set estado = 'por_revisar', dudas = '{viajes}' where invitado_id between '$(persona 1001)' and '$(persona 2000)'" \
  -c "insert into revisiones (usuario_id, tipo, resumen) select invitado_id, 'referido_dudoso', resumen(id::text) from referidos where estado = 'por_revisar'" -c "analyze"
medir "control, quién ha invitado" "public.control_referidos()"
medir "control, los invitados de uno" "public.control_referidos('{\"invita\": \"$(persona 1)\"}')"
medir "cuentas por decidir, con 1.000 invitados dudosos" "public.control_cuentas_por_decidir(null, true)"
medir "cuentas por decidir, la app instalada" "public.control_cuentas_por_decidir()"
medir "resumen, con 1.000 invitados dudosos" "public.control_resumen()"
sql -c "update referidos set puesto_en = now() - interval '14 months', hasta = now() - interval '13 months' where estado = 'apuntado'"
medir "limpiar 500 referidos" "privado.olvidar_referidos()"

# 17. enviar_posicion() con y sin auxilios (8E1): los 5.000 conductores mandan la suya con la de siempre, que no cambió, y preguntando por
# auxilios; tres vueltas de cada una, alternadas, y cuenta la mejor. Los bytes de la respuesta entera, con sus cabeceras, los mide posicion_http.sh.
sql <<'SQL'
update dispositivos set version_app = '0.3.0';
update licencias set estado = 'activa', causa = null, hasta = now() + interval '30 days';
delete from solicitudes where estado = 'asignada';
delete from auxilios;
update perfiles set ubicacion_en = now(), disponible = rol = 'conductor', quiere_ayudar = false;
update funciones set encendida = true, desde_version = '0.3.0' where clave = 'auxilio';
create function todos_mandan(mas text, out ms numeric, out bytes bigint) language plpgsql as $$
declare r text; t timestamptz := clock_timestamp();
begin
  bytes := 0;
  for n in 1..5000 loop
    perform set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0001-' || lpad(n::text, 12, '0') || '"}', true);
    execute 'select public.enviar_posicion(22.4, -79.96' || mas || ')::text' into r;
    bytes := bytes + coalesce(octet_length(r), 0);
  end loop;
  ms := extract(epoch from clock_timestamp() - t) * 1000;
end $$;
vacuum analyze perfiles, auxilios;
SQL
# mandan NOMBRE: µs por envío de la de siempre y preguntando, y bytes de las 5.000 respuestas (en «pesan»).
mandan() {
  local siempre='' pregunta='' r
  for _ in 1 2 3; do
    r=$(sql -c "set jit = off" -c "select round(ms / 5, 1) from todos_mandan('')"); siempre+="$r"$'\n'
    r=$(sql -c "set jit = off" -c "select round(ms / 5, 1) || ' ' || bytes from todos_mandan(', true')"); pregunta+="$r"$'\n'
  done
  pesan=$(printf '%s' "$pregunta" | sed -n '1s/.* //p')
  echo "  $1: la de siempre $(printf '%s' "$siempre" | sort -n | sed -n 1p) µs, preguntando $(printf '%s' "$pregunta" | sort -n | sed -n '1s/ .*//p') µs por envío; 5.000 respuestas, $pesan bytes"
}
abiertos() { # abiertos CUÁNTOS: los piden los últimos conductores
  sql -c "delete from auxilios" -c "insert into auxilios (id, conductor_id, tipo, icono, pago, punto, caduca_en)
    select gen_random_uuid(), ('00000000-0000-0000-0001-' || lpad((5001 - n)::text, 12, '0'))::uuid, 'Ponche', 'ponche', true, '-79.96 22.4', now() + interval '1 hour'
    from generate_series(1, $1) n" -c "analyze auxilios"
}
echo "  Auxilio:"
mandan "posición, sin ningún auxilio"
igual "sin auxilios, ni un byte" 0 "$pesan"
abiertos 1
mandan "posición, con uno abierto y nadie que quiera ayudar"
igual "solo se entera quien lo pidió" t "$(sql -c "select $pesan < 120")"
abiertos 20
sql -c "update perfiles set quiere_ayudar = true where rol = 'conductor'"
mandan "posición, con 20 abiertos y los 5.000 queriendo ayudar"
sql -c "delete from auxilios"
medir "pedir ayuda, 5.000 cerca" "public.pedir_auxilio('$(id b1)', 'Ponche', 'Rueda de atrás', true, 22.4, -79.96)" "$(persona 1)"
igual "al momento, a los 20 más cercanos" "20 20" "$(sql -c "select avisados || ' ' || (select count(*) from realtime.messages where event = 'auxilio') from auxilios")"
sql -c "update licencias set estado = 'desactivada', causa = 'bloqueado' where usuario_id between '$(persona 3)' and '$(persona 5000)'"
medir "pedir ayuda, 5.000 cerca y ninguno puede" "public.pedir_auxilio('$(id b2)', 'Ponche', null, true, 22.4, -79.96)" "$(persona 2)"
sql -c "update licencias set estado = 'activa', causa = null"
medir "el auxilio que puedo ayudar" "public.auxilio_actual()" "$(persona 3)"
medir "«Voy»" "public.voy('$(id b1)')" "$(persona 3)"
medir "«No puedo ir», y avisar a otros 20" "public.dejar_auxilio('$(id b1)')" "$(persona 3)"
# 90 días a 200 al día, los de las últimas 24 h por limpiar.
sql -c "insert into auxilios (id, conductor_id, tipo, icono, nota, pago, punto, estado, creado_en, caduca_en, cerrado_en)
  select gen_random_uuid(), ('00000000-0000-0000-0001-' || lpad((10 + n % 4000)::text, 12, '0'))::uuid, 'Ponche', 'ponche', 'La nota', true, '-79.96 22.4', 'terminado', t, t, t
  from (select n, now() - make_interval(secs => n * 432) as t from generate_series(1, 18000) n) x" -c "analyze auxilios"
mandan "posición, dos abiertos y 18.000 ya cerrados"
medir "control, auxilios de hoy" "public.control_auxilios()"
sql -c "insert into auxilios (id, conductor_id, tipo, icono, pago, punto, creado_en, caduca_en)
  select gen_random_uuid(), ('00000000-0000-0000-0001-' || lpad((4100 + n)::text, 12, '0'))::uuid, 'Ponche', 'ponche', true, '-79.96 22.4',
    now() - interval '20 minutes', now() + interval '1 hour' from generate_series(1, 200) n"
medir "control, auxilios de hoy, con 200 que siguen solos" "public.control_auxilios()"
medir "resumen, con 200 que siguen solos" "public.control_resumen()"
medir "borrar el punto de 500" "privado.olvidar_auxilios()"

# 18. Los premios con muchos: los 5.000 conductores con 50 invitados cada uno, 250.000. Todos ganan los días y todos tienen descuento.
sql <<'SQL'
alter table licencias enable trigger user;
-- Los de la sección 13 no llevan días, y uno confirmado siempre los tiene.
alter table pagos disable trigger user; update pagos set dias = 30 where estado = 'confirmado' and dias is null; alter table pagos enable trigger user;
delete from revisiones; delete from referidos; delete from pagos_esperados; delete from privado.novedades; delete from privado.codigos_invitar;
update ajustes set cobro_desde = now() - interval '200 days', minimo_mes = 0, minimo_nuevo = 0;
insert into privado.codigos_invitar (usuario_id, codigo)
select p.id, translate(lpad(to_hex(row_number() over (order by p.id)), 6, '0'), '0123456789abcdef', 'CFHJKMPRTWXY3467') from perfiles p
where p.id::text like '00000000-0000-0000-0001-%' and p.rol = 'conductor';
analyze;
SQL
echo "  Premios:"
mira_pago="public.mi_pago(true, '$(id d6)')"
medir "mi pago, sin invitados" "$mira_pago" "$(persona 9)"
medir "repasar sin nada que sumar" "privado.repartir_premios()"
medir "lo que deben los 5.000, sin invitados" "(select count(privado.esperado_ahora(id)) from perfiles where rol = 'conductor')"
invitados() { # invitados DESDE HASTA: esos más a cada uno, y ya cuentan
  sql -c "insert into referidos (invita_id, clase, estado, viajes, viajes_meta, puesto_en, hasta, contado_en)
    select c.usuario_id, 'conductor', 'cuenta', 5, 5, now() - make_interval(days => n), now(), now() from privado.codigos_invitar c, generate_series($1, $2) n" -c "analyze"
}
invitados 1 8
medir "control, quién ha invitado, con los 5.000 cerca del premio" "public.control_referidos()"
igual "salen 20" "20" "$(control "select jsonb_array_length(public.control_referidos() -> 'cerca')" | primera)"
invitados 9 50
medir "sumar los primeros 200 premios" "privado.repartir_premios()"
for _ in $(seq 23); do sql -c "select privado.repartir_premios()" >/dev/null; done
medir "sumar los últimos 200" "privado.repartir_premios()"
igual "los 5.000, uno cada uno" "0 5000 5000 5000" "$(sql -c "select privado.repartir_premios()") $(sql -c "select concat_ws(' ', count(*), count(sumado_en), count(distinct usuario_id)) from privado.premios")"
medir "repasar otra vez, con todos ya sumados" "privado.repartir_premios()"
medir "mi pago, con descuento" "$mira_pago" "$(persona 10)"
medir "lo que deben los 5.000, con descuento" "(select count(privado.esperado_ahora(id)) from perfiles where rol = 'conductor')"
igual "con el 10 % menos" "t" "$(sql -c "select e.descuento = 10 and e.importe = floor(e.importe_entero * 0.9) from privado.esperado_ahora('$(persona 10)') e")"
medir "«Invitar», con un premio" "public.mis_referidos()" "$(persona 9)"
medir "control, quién ha invitado" "public.control_referidos()"
medir "control, los premios de uno" "public.control_referidos('{\"invita\": \"$(persona 9)\"}')"
medir "ficha, con un premio" "public.control_ficha('$(persona 9)')"
otra=$(sql -c "select id from tarifas where not general and not archivada limit 1")
mil="(select array_agg(id) from (select id from perfiles where id::text like '00000000-0000-0000-0001-%' and rol = 'conductor' order by id limit 1000) x)"
medir "tarifa a 1.000 con descuento, vista previa" "public.control_vista_previa_tarifa('$otra', $mil)"
uno=$(sql -c "select id from privado.premios where usuario_id = '$(persona 9)'")
medir "quitar un premio, vista previa" "public.control_vista_previa_deshacer_premio('$uno')"
huella=$(control "select public.control_vista_previa_deshacer_premio('$uno') ->> 'huella'" | primera)
medir "quitarlo" "public.control_deshacer_premio('$uno', '$huella', 'Prueba')"
medir "quitar la fecha de cobro, con 5.000 premios" "public.control_cambiar_ajustes('{\"cobro_desde\": null}')"

# 19. Los niveles con muchos: los 5.000 suben a la vez, y lo que añaden a lo que se debe, a la lista de solicitudes y a la de control.
sql <<'SQL'
update ajustes set cobro_desde = now() - interval '200 days';
delete from pagos_esperados; delete from privado.novedades;
insert into privado.niveles (usuario_id, viajes, ultimo_viaje) select id, 300, now() from perfiles where id::text like '00000000-0000-0000-0001-%' and rol = 'conductor'
on conflict (usuario_id) do update set viajes = 300, nivel = 1;
analyze;
SQL
echo "  Niveles:"
medir "repasar, apagada" "privado.repasar_niveles()"
sql -c "update funciones set encendida = true, desde_version = '0.3.0' where clave = 'niveles'"
medir "subir a los primeros 500" "privado.repasar_niveles()"
for _ in $(seq 10); do sql -c "select privado.repasar_niveles()" >/dev/null; done
medir "repasar otra vez, sin nada que hacer" "privado.repasar_niveles()"
igual "los 5.000 en el tercero" "5000" "$(sql -c "select count(*) from privado.niveles where nivel = 3 and usuario_id::text like '00000000-0000-0000-0001-%'")"
medir "«Mi nivel»" "public.mi_nivel()" "$(persona 9)"
medir "lo que deben los 5.000, con los dos descuentos" "(select count(privado.esperado_ahora(id)) from perfiles where rol = 'conductor')"
medir "solicitudes cerca, con km de más" "$(cerca)" "$(persona 9)"
medir "control, los del tercer nivel" "public.control_conductores('{\"nivel\": \"3\"}')"

# 20. Un conductor borra su cuenta mientras un cliente acepta su precio: o hay viaje y no se borra, o se borra y no hay viaje. Con datos ya
# confirmados, y con otro viaje suyo terminado.
borrar() { como "$1" "select public.borrar_mi_cuenta()" "${2:-0}"; }
de_borrar() {
  sql <<'SQL'
delete from auth.users where right(id::text, 4) in ('08e1', '08e2') and id::text like '00000000-0000-0000-0000-%';
insert into auth.users (id) select ('00000000-0000-0000-0000-0000000008' || s)::uuid from unnest(array['e1', 'e2']) s;
insert into perfiles (id, nombre, rol, ciudad, ubicacion, ubicacion_en, telefono, telefono_visible)
select ('00000000-0000-0000-0000-0000000008' || s)::uuid, 'De paso', rol::rol_usuario, 'Borralandia', '-79.96 22.4', now(), '+53 5 000 0820', true
from (values ('e1', 'cliente'), ('e2', 'conductor')) v(s, rol);
insert into vehiculos (conductor_id, tipo, marca, chapa, color) values ('00000000-0000-0000-0000-0000000008e2', 'moto', 'Suzuki', 'P800820', 'Roja');
insert into licencias (usuario_id, hasta) select id, now() + interval '30 days' from perfiles where ciudad = 'Borralandia' on conflict do nothing;
insert into solicitudes (id, cliente_id, origen, ciudad) values
  ('80000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000008e1', '-79.96 22.4', 'Borralandia');
insert into solicitudes (id, cliente_id, conductor_id, origen, ciudad, estado, recogida_en, cerrada_en) values
  ('80000000-0000-0000-0000-0000000000e3', '00000000-0000-0000-0000-0000000008e1', '00000000-0000-0000-0000-0000000008e2', '-79.96 22.4', 'Borralandia',
   'completada', now() - interval '2 days', now() - interval '2 days');
insert into ofertas (id, solicitud_id, conductor_id, precio, moneda, distancia_m, estado) values
  ('80000000-0000-0000-0000-0000000000e2', '80000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000008e2', 100, 'CUP', 0, 'enviada'),
  ('80000000-0000-0000-0000-0000000000e4', '80000000-0000-0000-0000-0000000000e3', '00000000-0000-0000-0000-0000000008e2', 100, 'CUP', 0, 'aceptada');
update solicitudes set oferta_aceptada_id = '80000000-0000-0000-0000-0000000000e4' where id = '80000000-0000-0000-0000-0000000000e3';
SQL
}
queda() {
  sql -c "select (select estado from solicitudes where id = '$(id e1)') || ' ' || (select count(*) from auth.users where id::text like '%-0000000008e2')
    || ' ' || (select estado || ' ' || (conductor_id is null) from solicitudes where id = '$(id e3)')"
}
de_borrar
a_la_vez "aceptar e1 e2 3" "borrar e2"
igual "acepta y a la vez el conductor borra: hay viaje y no se borra" "bien error PT409 asignada 1 completada false" "$r1 $r2 $codigo$(queda)"
de_borrar
a_la_vez "borrar e2 3" "aceptar e1 e2"
igual "borra y a la vez le aceptan: no hay viaje" "bien error PT409 abierta 0 completada true" "$r1 $r2 $codigo$(queda)"

# 21. Pasa a cliente mientras le aceptan: gane quien gane, nadie se queda con un viaje que no ve (N1).
a_cliente() { como "$1" "select (public.completar_registro('cliente')).rol" "${2:-0}"; }
rol_y_viaje() { sql -c "select rol || ' ' || (select estado from solicitudes where id = '$(id e1)') from perfiles where id::text like '%-0000000008e2'"; }
de_borrar
a_la_vez "aceptar e1 e2 3" "a_cliente e2"
igual "le aceptan y, a la vez, pasa a cliente" "bien error 23514 1 conductor asignada" "$r1 $r2 $codigo$esperando $(rol_y_viaje)"
de_borrar
a_la_vez "a_cliente e2 3" "aceptar e1 e2"
igual "pasa a cliente y, a la vez, le aceptan" "bien error PT409 1 cliente abierta" "$r1 $r2 $codigo$esperando $(rol_y_viaje)"

# Lo que pide del pago y borrar la cuenta se esperan en el mismo orden: nunca hay bloqueo mutuo.
pide="como e2 \"select public.mi_pago(false, '80000000-0000-0000-0000-0000000000f8')\""
de_borrar
a_la_vez "$pide 1" "borrar e2"
igual "abre el pago y a la vez borra la cuenta" "bien bien 1 0" "$r1 $r2 $esperando $(sql -c "select count(*) from privado.peticiones_cobro where usuario_id::text like '%-0000000008e2'")"
de_borrar
a_la_vez "borrar e2 1" "$pide"
igual "borra la cuenta y a la vez abre el pago" "bien error 23503 1 0" "$r1 $r2 $codigo$esperando $(sql -c "select count(*) from privado.peticiones_cobro where usuario_id::text like '%-0000000008e2'")"

[ "$fallos" -eq 0 ] && echo "Todas las pruebas simultáneas pasan." || { echo "$fallos con fallos."; exit 1; }
