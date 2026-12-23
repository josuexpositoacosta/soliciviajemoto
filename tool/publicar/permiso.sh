#!/usr/bin/env bash
# Comprueba en una APK ya compilada si pide el permiso de instalar aplicaciones. La normal lo necesita para actualizarse; la de
# Google Play no puede llevarlo (docs/16-actualizar.md).
#
#   tool/publicar/permiso.sh si|no ARCHIVO.apk
set -euo pipefail

falla() { echo "permiso: $*" >&2; exit 1; }
[ $# -eq 2 ] && [[ "$1" =~ ^(si|no)$ ]] || falla 'uso: permiso.sh si|no ARCHIVO.apk'
B=$(ls -d "${ANDROID_HOME:-$HOME/Android/Sdk}"/build-tools/*/ | sort -V | tail -1)
PERMISOS=$("${B}aapt2" dump permissions "$2")
# Toda la app lleva este: si no sale, no se está leyendo bien.
[[ "$PERMISOS" == *android.permission.INTERNET* ]] || falla "no se pueden leer los permisos de $2"
HAY=no
[[ "$PERMISOS" != *android.permission.REQUEST_INSTALL_PACKAGES* ]] || HAY=si
[ "$HAY" = "$1" ] || falla "$2: permiso de instalar: $HAY; tenía que ser: $1"
echo "permiso: $2: $HAY, como tiene que ser"
