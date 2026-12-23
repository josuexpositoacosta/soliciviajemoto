#!/usr/bin/env bash
# Prepara las dos APK de una versión a partir de la que compila GitHub Actions: sin mapa (la que se actualiza) y con mapa (la
# que se pasa de teléfono a teléfono).
#
#   tool/publicar/apk.sh [--pruebas] ENTRADA.apk CARPETA [MAPA.pmtiles]
#
# Deja en CARPETA `svm-VERSION.apk` y `svm-VERSION-con-mapa.apk`. Sin MAPA usa la copia de tool/mapa/generar.sh. No publica nada.
#
# Todo va SIN comprimir por dentro: así un cambio pequeño da un parche pequeño (docs/16-actualizar.md). La descarga entera no
# pesa más por eso, porque se comprime aparte.
#
# Firma: SVM_ALMACEN (archivo .jks), SVM_ALIAS y SVM_CLAVE (archivo con la contraseña, fuera del repositorio).
# Con el certificado de depuración se niega: cambia de un ordenador a otro y quien instalara esa APK no podría actualizar. Solo para
# hacer pruebas, sin publicarlas, se admite con --pruebas.
set -euo pipefail

falla() { echo "publicar: $*" >&2; exit 1; }
PRUEBAS=
[ "${1:-}" != --pruebas ] || { PRUEBAS=1; shift; }
[ $# -ge 2 ] || falla 'uso: apk.sh [--pruebas] ENTRADA.apk CARPETA [MAPA.pmtiles]'
: "${SVM_ALMACEN:?falta el almacén de claves}" "${SVM_ALIAS:?falta el alias}" "${SVM_CLAVE:?falta el archivo de la contraseña}"
CLAVE=$(keytool -list -v -keystore "$SVM_ALMACEN" -alias "$SVM_ALIAS" -storepass:file "$SVM_CLAVE") ||
  falla 'no se pudo leer la clave: revisa el almacén, el alias y la contraseña'
if [ -z "$PRUEBAS" ] && [[ "$CLAVE" == *'CN=Android Debug'* ]]; then
  falla 'es el certificado de depuración: usa la clave definitiva (o --pruebas, sin publicar lo que salga)'
fi
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
SDK=${ANDROID_HOME:-$HOME/Android/Sdk}
B=$(ls -d "$SDK"/build-tools/*/ | sort -V | tail -1)
eval "$(grep -E '^(FECHA|SUMA)=' "$RAIZ/tool/mapa/generar.sh")"
MAPA=${3:-${XDG_CACHE_HOME:-$HOME/.cache}/soliciviajemoto/cuba-$FECHA.pmtiles}
[ "$(sha256sum "$MAPA" | cut -d' ' -f1)" = "$SUMA" ] || falla "$MAPA no es el mapa fijado ($FECHA)"
VERSION=$("${B}aapt2" dump badging "$1" | sed -n "s/^package:.* versionName='\([^']*\)'.*/\1/p")
[ -n "$VERSION" ] || falla "$1 no es una APK"
mkdir -p "$2"
T=$(mktemp -d -p "$2"); trap 'rm -rf "$T"' EXIT

hacer() { # entrada salida [mapa]
  python3 -I - "$1" "$T/a.apk" "$FECHA" "$SUMA" "${@:3}" <<'PY'
import json, os, shutil, sys, zipfile
entrada, salida, fecha, suma, *mapa = sys.argv[1:]
with zipfile.ZipFile(entrada) as e, zipfile.ZipFile(salida, 'w', zipfile.ZIP_STORED) as s:
    for i in e.infolist():
        # La firma de antes ya no vale.
        if i.filename.startswith('META-INF/') and i.filename.rsplit('.', 1)[-1] in ('MF', 'SF', 'RSA', 'DSA', 'EC'):
            continue
        assert not i.filename.endswith('.pmtiles'), 'la entrada ya trae mapa'
        n = zipfile.ZipInfo(i.filename, i.date_time)
        n.external_attr = i.external_attr
        s.writestr(n, e.read(i))
    if mapa:
        fijo = (1980, 1, 1, 0, 0, 0)
        ficha = json.dumps({'fecha': fecha, 'bytes': os.path.getsize(mapa[0]), 'sha256': suma}, separators=(',', ':'))
        s.writestr(zipfile.ZipInfo('assets/flutter_assets/mapa/cuba.json', fijo), ficha + '\n')
        n = zipfile.ZipInfo('assets/flutter_assets/mapa/cuba.pmtiles', fijo)
        n.file_size = os.path.getsize(mapa[0])
        with open(mapa[0], 'rb') as m, s.open(n, 'w') as d:
            shutil.copyfileobj(m, d, 1 << 20)
PY
  "${B}zipalign" -f -P 16 4 "$T/a.apk" "$T/b.apk"
  "${B}apksigner" sign --ks "$SVM_ALMACEN" --ks-key-alias "$SVM_ALIAS" --ks-pass "file:$SVM_CLAVE" \
    --v1-signing-enabled false --v2-signing-enabled true --v3-signing-enabled true --v4-signing-enabled false \
    --out "$T/c.apk" "$T/b.apk"
  "${B}apksigner" verify "$T/c.apk"
  mv "$T/c.apk" "$2"
  echo "publicar: $2 ($(stat -c %s "$2") bytes)"
}

hacer "$1" "$2/svm-$VERSION.apk"
hacer "$1" "$2/svm-$VERSION-con-mapa.apk" "$MAPA"
