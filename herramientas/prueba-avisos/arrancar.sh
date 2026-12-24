#!/bin/sh
# Abre «Prueba avisos» en el teléfono pasándole los valores de Firebase, sin imprimirlos ni guardarlos en el repositorio.
# Uso: arrancar.sh SERIE   (otra ruta del archivo: GOOGLE_SERVICES=/ruta/google-services.json)
[ $# -eq 1 ] || { echo "Uso: $0 SERIE   (ver: adb devices)" >&2; exit 2; }
ARCHIVO=${GOOGLE_SERVICES:-/mnt/datos/proyectos/soliciviajemoto-archivos/firebase/google-services.json}
exec python3 -I - "$1" "$ARCHIVO" <<'PY'
import json, re, subprocess, sys

serie, archivo = sys.argv[1:]
paquete = "com.josuexpositoacosta.pruebaavisos"
try:
    with open(archivo) as f:
        datos = json.load(f)
    cliente = next(c for c in datos["client"]
                   if c["client_info"]["android_client_info"]["package_name"] == paquete)
    valores = {
        "app_id": cliente["client_info"]["mobilesdk_app_id"],
        "api_key": cliente["api_key"][0]["current_key"],
        "project_id": datos["project_info"]["project_id"],
        "sender_id": datos["project_info"]["project_number"],
    }
except (OSError, ValueError, KeyError, IndexError, StopIteration) as e:
    sys.exit(f"No pude leer los valores de {archivo} ({type(e).__name__})")
# adb shell pasa la orden por una shell del teléfono: nada raro en los valores.
if not all(re.fullmatch(r"[A-Za-z0-9_:.\-]+", v) for v in valores.values()):
    sys.exit("Hay un valor con caracteres inesperados")

orden = ["adb", "-s", serie, "shell", "am", "start", "-n", f"{paquete}/.MainActivity"]
for clave, valor in valores.items():
    orden += ["--es", clave, valor]
r = subprocess.run(orden, capture_output=True, text=True)
salida = r.stdout + r.stderr
for v in valores.values():
    salida = salida.replace(v, "***")
print(salida.strip())
sys.exit(r.returncode or ("Error:" in salida))
PY
