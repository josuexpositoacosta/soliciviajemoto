#!/usr/bin/env bash
# Lo que baja de verdad en cada enviar_posicion(), con sus cabeceras: con el servidor de la API de Supabase (PostgREST) delante de la base local.
# Es la llamada que más se repite: sin auxilios tiene que pesar lo mismo que cuando no devolvía nada. Deja datos: solo para la base de usar y
# tirar de Actions, después de ejecutar.sh.
#
# Uso: SUPABASE_DB_URL=postgresql://postgres:…@127.0.0.1:54322/postgres supabase/tests/posicion_http.sh     (necesita docker, psql y curl)
set -euo pipefail
[[ ${SUPABASE_DB_URL:?} == *@127.0.0.1:* ]] || { echo "Solo contra una base local"; exit 1; }
sql() { psql "$SUPABASE_DB_URL" -X -q -At -v ON_ERROR_STOP=1 "$@"; }
yo=00000000-0000-0000-0000-0000000489a1
otro=00000000-0000-0000-0000-0000000489a2

sql <<SQL
-- La de antes no devolvía nada; esta tampoco, y pesa lo mismo.
create function public.posicion_de_antes(p_lat double precision, p_lon double precision) returns void language sql as 'select';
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

secreto=$(openssl rand -hex 32)
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
cuerpo="$(printf '{"alg":"HS256","typ":"JWT"}' | b64).$(printf '{"role":"authenticated","sub":"%s","exp":%s}' "$yo" $(($(date +%s) + 600)) | b64)"
token="$cuerpo.$(printf '%s' "$cuerpo" | openssl dgst -sha256 -hmac "$secreto" -binary | b64)"
api=$(docker run -d --rm --network host -e PGRST_DB_URI="$SUPABASE_DB_URL" -e PGRST_DB_SCHEMAS=public -e PGRST_DB_ANON_ROLE=anon \
  -e PGRST_JWT_SECRET="$secreto" -e PGRST_SERVER_PORT=3999 postgrest/postgrest:v14.18)
trap 'docker logs "$api" 2>&1 | tail -n 20; docker stop "$api" >/dev/null' EXIT

# manda FUNCIÓN: código, bytes de cabeceras y bytes de cuerpo. Las cabeceras y el cuerpo, en /tmp/posicion.
manda() {
  curl -sS -i -o /tmp/posicion -w '%{http_code} %{size_header} %{size_download}' --retry 20 --retry-connrefused --retry-delay 1 \
    -H "Authorization: Bearer $token" -H 'Content-Type: application/json' -d '{"p_lat": 22.4, "p_lon": -79.96}' "http://127.0.0.1:3999/rpc/$1"
}
manda posicion_de_antes >/dev/null
antes=$(manda posicion_de_antes); echo "  antes: $antes"; cat /tmp/posicion
ahora=$(manda enviar_posicion); echo "  ahora, sin auxilios: $ahora"; cat /tmp/posicion
sql -c "insert into public.auxilios (id, conductor_id, tipo, icono, pago, punto, caduca_en)
  values (gen_random_uuid(), '$otro', 'Ponche', 'ponche', true, 'SRID=4326;POINT(-79.96 22.4)', now() + interval '1 hour')"
con_uno=$(manda enviar_posicion); echo "  ahora, con uno cerca: $con_uno"; cat /tmp/posicion; echo
[[ $con_uno == "200 "* ]] && grep -q '"auxilio"' /tmp/posicion || { echo "✘ con uno cerca tenía que venir"; exit 1; }
[ "$ahora" = "$antes" ] || { echo "✘ sin auxilios pesa distinto que antes"; exit 1; }
echo "✔ sin auxilios, la misma respuesta que antes"
