#!/usr/bin/env bash
# Prepara el mapa de Cuba que va dentro del APK (OpenStreetMap, por Protomaps; zoom 0-15, unos 137 MB).
#
#   tool/mapa/generar.sh                    pone el mapa fijado abajo (de la copia guardada o de internet)
#   tool/mapa/generar.sh --desde RUTA       lo toma de un archivo que ya tienes
#   tool/mapa/generar.sh --nueva AAAAMMDD   baja otra fecha y dice qué valores fijar aquí
#   tool/mapa/generar.sh --quitar           lo saca: el APK se compila sin mapa
#
# Protomaps solo guarda una semana de mapas diarios. Pasado ese tiempo la fecha fijada solo se consigue de la copia
# guardada en CACHE (o con --desde): no la borres hasta fijar otra fecha.
set -euo pipefail

FECHA=20261222
SUMA=232a66f32ba7630b810ed1d2055b9d6f18fd6df6a5919fc24c0fe0d2486b67ac

ZONA=-85.0,19.7,-74.0,23.35
ZOOM=15
PMTILES_VERSION=1.31.2
PMTILES_SUMA=3ed7dbf4ec2e6dfe5e25b6f70d1ffc932729f93c86db353bf514dd71010a312f # Linux x86_64

RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
DESTINO=$RAIZ/android/app/src/main/assets/flutter_assets/mapa
CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/soliciviajemoto

falla() { echo "mapa: $*" >&2; exit 1; }
suma() { sha256sum "$1" | cut -d' ' -f1; }

bajar() { # fecha destino
  local bin=$CACHE/pmtiles-$PMTILES_VERSION
  if [ ! -x "$bin" ]; then
    local t; t=$(mktemp -d)
    curl -fsSL -o "$t/p.tgz" "https://github.com/protomaps/go-pmtiles/releases/download/v$PMTILES_VERSION/go-pmtiles_${PMTILES_VERSION}_Linux_x86_64.tar.gz"
    [ "$(suma "$t/p.tgz")" = "$PMTILES_SUMA" ] || falla 'la suma de go-pmtiles no coincide'
    tar xzf "$t/p.tgz" -C "$t" pmtiles
    mv "$t/pmtiles" "$bin"
    rm -rf "$t"
  fi
  "$bin" extract "https://build.protomaps.com/$1.pmtiles" "$2.parcial" --bbox=$ZONA --maxzoom=$ZOOM ||
    falla "no se pudo bajar el mapa del $1 (Protomaps borra los de hace más de una semana). Usa --desde o --nueva."
  mv "$2.parcial" "$2"
}

poner() { # archivo: comprueba la suma y lo deja donde lo mete Gradle
  [ "$(suma "$1")" = "$SUMA" ] || falla "$1 no es el mapa fijado ($FECHA)"
  mkdir -p "$DESTINO"
  cp --reflink=auto "$1" "$DESTINO/cuba.pmtiles.parcial"
  mv "$DESTINO/cuba.pmtiles.parcial" "$DESTINO/cuba.pmtiles"
  printf '{"fecha":"%s","bytes":%s,"sha256":"%s"}\n' "$FECHA" "$(stat -c %s "$1")" "$SUMA" >"$DESTINO/cuba.json"
  echo "mapa: listo en $DESTINO"
}

mkdir -p "$CACHE"
guardado=$CACHE/cuba-$FECHA.pmtiles
case ${1:-} in
  --quitar) rm -rf "$DESTINO"; echo 'mapa: quitado; el APK se compila sin mapa' ;;
  --desde)
    [ -f "${2:-}" ] || falla 'falta la ruta del archivo'
    poner "$2"
    [ -f "$guardado" ] || cp --reflink=auto "$2" "$guardado"
    ;;
  --nueva)
    [[ ${2:-} =~ ^[0-9]{8}$ ]] || falla 'falta la fecha AAAAMMDD'
    bajar "$2" "$CACHE/cuba-$2.pmtiles"
    echo "Cambia en este guion: FECHA=$2  SUMA=$(suma "$CACHE/cuba-$2.pmtiles")"
    echo "Después, rehaz el índice de lugares: cd tool/mapa && npm ci --ignore-scripts && node lugares.mjs && node referencias.mjs && node letras.mjs"
    ;;
  '') [ -f "$guardado" ] || bajar "$FECHA" "$guardado"; poner "$guardado" ;;
  *) falla "no conozco «$1»" ;;
esac
