#!/usr/bin/env bash
# Lo que baja de verdad en cada enviar_posicion(), con sus cabeceras: con el servidor de la API de Supabase (PostgREST) delante de la base local.
# Es la llamada que más se repite: la de las apps instaladas tiene que seguir sin cuerpo y no confundirse con la que pregunta por auxilios.
# Y el mapa del cliente (8L1 f): lo mismo que contestaba antes, letra por letra, cuánto suma «dom» y cuánto tarda con muchos conductores.
# Deja datos: solo para la base de usar y tirar de Actions, después de ejecutar.sh.
#
# Uso: SUPABASE_DB_URL=postgresql://postgres:…@127.0.0.1:54322/postgres supabase/tests/posicion_http.sh     (necesita docker, psql y curl)
set -euo pipefail
[[ ${SUPABASE_DB_URL:?} == *@127.0.0.1:* ]] || { echo "Solo contra una base local"; exit 1; }
sql() { psql "$SUPABASE_DB_URL" -X -q -At -v ON_ERROR_STOP=1 "$@"; }
yo=00000000-0000-0000-0000-0000000489a1
otro=00000000-0000-0000-0000-0000000489a2

sql <<SQL
insert into auth.users (id, email) values ('$yo', 'posicion-1@prueba.test'), ('$otro', 'posicion-2@prueba.test');
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select id, 'Posición', 'conductor', 'Posilandia', '+53 5 948 900' || right(id::text, 1), true, 'SRID=4326;POINT(-79.96 22.4)', now() from auth.users where id in ('$yo', '$otro');
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select id, 'moto', 'Jawa', 'P94890' || right(id::text, 1), 'Azul' from public.perfiles where ciudad = 'Posilandia';
insert into public.dispositivos (usuario_id, instalacion_id, version_app) values ('$yo', 'posicion-1', '0.3.0');
insert into public.licencias (usuario_id, hasta) values ('$yo', now() + interval '30 days') on conflict do nothing;
update public.perfiles set disponible = true, quiere_ayudar = true where id = '$yo';
update public.funciones set encendida = true, desde_version = '0.3.0' where clave = 'auxilio';
SQL

# La de antes de 8L1 f, sacada de su migración, y 60 conductores que llevan domicilios. $1: desde cuál; $2: hasta cuál.
sed -n '/^create function public\.transportes_en_mapa(/,/^\$\$;/p' "$(dirname "$0")/../migrations/20261222230000_conductores_cerca.sql" |
  sed 's/public\.transportes_en_mapa(/public.mapa_de_antes(/' | sql
sql -c "grant execute on function public.mapa_de_antes to authenticated"
conductores() {
  sql -v de="$1" -v a="$2" <<'SQL'
insert into auth.users (id, email)
select ('00000000-0000-0000-0064-' || lpad(n::text, 12, '0'))::uuid, 'mapa-' || n || '@prueba.test' from generate_series(:de, :a) n;
-- En espiral hasta unos 9 km.
insert into public.perfiles (id, nombre, rol, ciudad, telefono, telefono_visible, ubicacion, ubicacion_en)
select ('00000000-0000-0000-0064-' || lpad(n::text, 12, '0'))::uuid, 'Mapa', 'conductor', 'Mapalandia', '+53 5 964 0000', true,
  extensions.st_setsrid(extensions.st_makepoint(-79.96 + 0.08 * (n % 97) / 97 * cos(n), 22.4 + 0.08 * (n % 97) / 97 * sin(n)), 4326), now()
from generate_series(:de, :a) n;
insert into public.vehiculos (conductor_id, tipo, marca, chapa, color)
select p.id, 'moto', 'Jawa', 'P964000', 'Azul' from public.perfiles p where p.ciudad = 'Mapalandia' on conflict do nothing;
insert into public.dispositivos (usuario_id, instalacion_id, version_app)
select p.id, 'mapa-telefono', '0.3.0' from public.perfiles p where p.ciudad = 'Mapalandia' on conflict do nothing;
insert into public.licencias (usuario_id, hasta)
select p.id, now() + interval '30 days' from public.perfiles p where p.ciudad = 'Mapalandia' on conflict do nothing;
update public.perfiles set disponible = true where ciudad = 'Mapalandia' and not disponible;
SQL
  sql -c 'analyze'
}
conductores 1 60
domicilio() { sql -c "update public.funciones set encendida = $1, desde_version = '0.3.0' where clave = 'domicilio'"; }

secreto=$(openssl rand -hex 32)
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
cuerpo="$(printf '{"alg":"HS256","typ":"JWT"}' | b64).$(printf '{"role":"authenticated","sub":"%s","exp":%s}' "$yo" $(($(date +%s) + 600)) | b64)"
token="$cuerpo.$(printf '%s' "$cuerpo" | openssl dgst -sha256 -hmac "$secreto" -binary | b64)"
api=$(docker run -d --rm --network host -e PGRST_DB_URI="$SUPABASE_DB_URL" -e PGRST_DB_SCHEMAS=public -e PGRST_DB_ANON_ROLE=anon \
  -e PGRST_JWT_SECRET="$secreto" -e PGRST_SERVER_PORT=3999 postgrest/postgrest:v14.18)
trap 'docker logs "$api" 2>&1 | tail -n 20; docker stop "$api" >/dev/null' EXIT

# manda [MÁS DATOS]: código, bytes de cabeceras y bytes de cuerpo. Las cabeceras y el cuerpo, en /tmp/posicion.
manda() {
  curl -sS -i -o /tmp/posicion -w '%{http_code} %{size_header} %{size_download}' --retry 20 --retry-connrefused --retry-delay 1 \
    -H "Authorization: Bearer $token" -H 'Content-Type: application/json' -d "{\"p_lat\": 22.4, \"p_lon\": -79.96${1:-}}" http://127.0.0.1:3999/rpc/enviar_posicion
}
manda >/dev/null
instalada=$(manda); echo "  la de siempre: $instalada"; cat /tmp/posicion
ninguno=$(manda ', "p_auxilio": true'); echo "  preguntando, sin auxilios: $ninguno"; cat /tmp/posicion; echo
sql -c "insert into public.auxilios (id, conductor_id, tipo, icono, pago, punto, caduca_en)
  values (gen_random_uuid(), '$otro', 'Ponche', 'ponche', true, 'SRID=4326;POINT(-79.96 22.4)', now() + interval '1 hour')"
con_uno=$(manda ', "p_auxilio": true'); echo "  preguntando, con uno cerca: $con_uno"; cat /tmp/posicion; echo
[[ $con_uno == "200 "* ]] && grep -q '"auxilio"' /tmp/posicion || { echo "✘ con uno cerca tenía que venir"; exit 1; }
[[ $ninguno == "200 "*" 4" ]] || { echo "✘ sin auxilios tenía que venir «null»"; exit 1; }
[[ $instalada == "204 "*" 0" && $(manda) == "$instalada" ]] || { echo "✘ la app instalada tiene que recibir lo mismo de siempre, haya o no auxilios"; exit 1; }
echo "✔ la app instalada, 204 y sin cuerpo"
sql -c "delete from public.auxilios where conductor_id = '$otro'"
cerrado=$(manda ", \"p_auxilio\": false, \"p_viajes\": [\"$yo\"]"); echo "  con un viaje que ya no lleva: $cerrado"; cat /tmp/posicion; echo
grep -q '{"cerrados": \["'"$yo"'"\]}' /tmp/posicion || { echo "✘ tenía que decir que ya no lo lleva"; exit 1; }

# mapa FUNCIÓN ARCHIVO: código, bytes del cuerpo y bytes comprimido.
mapa() {
  curl -sS -o "$2" -w '%{http_code} %{size_download}' -H "Authorization: Bearer $token" -H 'Content-Type: application/json' \
    -d '{"p_ubicacion": "SRID=4326;POINT(-79.96 22.4)", "p_ciudad": "Mapalandia", "p_radio": 10000}' "http://127.0.0.1:3999/rpc/$1"
  echo " $(gzip -c "$2" | wc -c)"
}
domicilio false
echo "  el mapa de antes, 60: $(mapa mapa_de_antes /tmp/mapa_antes)"
echo "  el de ahora, apagada: $(mapa transportes_en_mapa /tmp/mapa_apagada)"
domicilio true
echo "  encendida, los 60 lo llevan: $(mapa transportes_en_mapa /tmp/mapa_encendida)"
head -c 260 /tmp/mapa_encendida; echo
cmp /tmp/mapa_antes /tmp/mapa_apagada || { echo "✘ apagada, el mapa tenía que ser el de antes"; exit 1; }
[[ $(grep -c '"dom":true' /tmp/mapa_encendida) == 60 ]] || { echo "✘ encendida, los 60 tenían que traer «dom»"; exit 1; }
sed 's/,"dom":true//' /tmp/mapa_encendida | cmp - /tmp/mapa_antes || { echo "✘ sin «dom» tenía que ser el de antes"; exit 1; }
echo "✔ el mapa, igual que antes si está apagada"

# Cuánto tarda, en ms: la mediana de 21 veces cada una, alternadas. Se enseña, no se exige: la máquina de Actions no siempre va igual.
tarda() {
  sql -c "select set_config('request.jwt.claims', '{\"sub\": \"$yo\", \"role\": \"authenticated\"}', false)" -f - <<'SQL' | tail -n 1
set role authenticated;
create temp table medidas (cual text, ms float8);
do $$
declare t timestamptz; q text[];
begin
  for vuelta in 0..21 loop
    foreach q slice 1 in array array[
      ['antes', $q$select coalesce(json_agg(x), '[]') from public.mapa_de_antes('SRID=4326;POINT(-79.96 22.4)', 'Mapalandia', null, 10000) x$q$, 'false'],
      ['apagada', $q$select public.transportes_en_mapa('SRID=4326;POINT(-79.96 22.4)', 'Mapalandia', null, 10000)$q$, 'false'],
      ['encendida', $q$select public.transportes_en_mapa('SRID=4326;POINT(-79.96 22.4)', 'Mapalandia', null, 10000)$q$, 'true']] loop
      reset role;
      update public.funciones f set encendida = q[3]::boolean where f.clave = 'domicilio';
      set local role authenticated;
      t := clock_timestamp();
      execute q[2];
      if vuelta > 0 then insert into medidas values (q[1], extract(epoch from clock_timestamp() - t) * 1000); end if;
    end loop;
  end loop;
end $$;
select string_agg(cual || ' ' || ms, ' · ' order by cual) from (
  select cual, round(percentile_cont(0.5) within group (order by ms)::numeric, 1) as ms from medidas group by cual) x;
SQL
}
echo "  ms con 60 conductores: $(tarda)"
conductores 61 500; echo "  ms con 500: $(tarda)"
conductores 501 3000; echo "  ms con 3000: $(tarda)"
