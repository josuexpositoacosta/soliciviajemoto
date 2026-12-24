#!/usr/bin/env bash
# Ejecuta las pruebas SQL de supabase/tests contra la base de datos de Supabase.
# Cada archivo va en una transacción que se deshace al final: no deja datos.
#
# Por defecto usa el proyecto enlazado (supabase link) en la nube, por el puerto 6543 del pooler
# (el 5432 se queda colgado desde esta red), con la contraseña de ~/.config/soliciviajemoto/db-password.
# Otra base: SUPABASE_DB_URL=postgresql://… supabase/tests/ejecutar.sh
#
# Se puede lanzar varias veces a la vez: cada archivo empieza pidiendo su turno. Las que tocan los ajustes, las tarifas o los datos de
# cobro (_turno.sql) van de una en una; las demás (_turno_compartido.sql), juntas. Una prueba nueva tiene que incluir uno de los dos.
#
# Uso: supabase/tests/ejecutar.sh            (todas)
#      supabase/tests/ejecutar.sh 01_*.sql   (algunas)
set -euo pipefail
cd "$(dirname "$0")"

if [ -z "${SUPABASE_DB_URL:-}" ]; then
  REF_FILE=../.temp/project-ref
  CLAVE_FILE="$HOME/.config/soliciviajemoto/db-password"
  [ -f "$REF_FILE" ] || { echo "Falta enlazar el proyecto: supabase link --project-ref <ref>"; exit 1; }
  [ -f "$CLAVE_FILE" ] || { echo "Falta la contraseña de la base en $CLAVE_FILE"; exit 1; }
  REF=$(cat "$REF_FILE")
  export PGPASSWORD
  PGPASSWORD=$(cat "$CLAVE_FILE")
  SUPABASE_DB_URL="postgresql://postgres.${REF}@aws-0-us-east-2.pooler.supabase.com:6543/postgres?sslmode=require"
fi

archivos=("$@")
[ ${#archivos[@]} -eq 0 ] && archivos=([0-9]*.sql)

for f in "${archivos[@]}"; do
  grep -qE '^\\ir _turno(_compartido)?\.sql$' "$f" || { echo "$f no pide turno: le falta «\\ir _turno.sql» tras «begin;»"; exit 1; }
done

fallos=0
for f in "${archivos[@]}"; do
  if ! psql "$SUPABASE_DB_URL" --quiet --no-psqlrc -v ON_ERROR_STOP=1 -f "$f"; then
    echo "✘ $f"
    fallos=$((fallos + 1))
  fi
done

[ "$fallos" -eq 0 ] && echo "Todas las pruebas SQL pasan." || { echo "$fallos archivo(s) con fallos."; exit 1; }
