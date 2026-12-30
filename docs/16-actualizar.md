# 16 · Actualizar bajando solo lo que cambió

Regla del usuario (23-12-2026). Avisos, niveles y el objeto `version`: [15](15-control-cobro-y-ayuda.md). Código:
`lib/features/actualizar/`, `CanalActualizar.kt`, `ArchivosActualizar.kt` y `tool/publicar/`.

## Cómo va

1. `abrir_app` dice que hay versión nueva: no gasta otra consulta. Una tira encima de la barra inferior lo avisa.
2. Al tocarla se baja el **índice** (menos de 1 KB por parche) y se dice **cuánto pesa**. Nada más hasta tocar «Bajar».
3. Se baja el **parche** hecho para la APK exacta que hay instalada, y con las dos cosas se arma la APK nueva, igual byte a byte a la
   publicada: su firma vale.
4. Se comprueba el SHA-256, que sea esta app, con la misma firma, más nueva y de la versión anunciada, y se abre el instalador de Android.

| Si… | Entonces |
|---|---|
| no hay parche para su versión, o falla | Ofrece la app entera **sin mapa**, comprimida, diciendo lo que pesa. Otro toque para bajarla |
| se corta la descarga | Se guarda y sigue donde iba, también desde otro enlace |
| ningún enlace sabe seguir lo que hay a medias | Para y dice lo que pesa entera. Lo bajado se guarda hasta que se toque «Bajar» |
| lo bajado está mal | Lo borra, para y vuelve a decir lo que pesa. No lo baja de otro enlace por su cuenta |
| el Android es más viejo que `min_sdk` | Lo dice y no baja nada |
| mientras baja sale otra más nueva | Borra la que bajó y vuelve a mirar cuánto pesa la última |
| falla un enlace | Prueba el siguiente. Si ninguno sirve, la página de descarga (Apklis), si está entre los enlaces |
| no hay sitio | Lo dice **antes** de bajar, y cuánto liberar |
| hay un viaje acordado | Ni avisa, ni baja, ni instala. Si sale mientras baja, se para sola y se guarda |
| aún no se sabe si hay viaje | Vuelve a preguntarlo. Si sigue sin saberse, no empieza ni instala, y lo dice |
| el mapa va dentro de la instalada | Antes de bajar nada se asegura de tener la copia de fuera ([11](11-mapa-de-cuba.md)). Si no cabe, **no actualiza**, ni abre la página de descarga |

**Limpieza**: al arrancar y cada vez que se vuelve a la app, nunca mientras baja o arma. Guarda lo de la versión que se empezó a bajar (archivo
`plan`), el añadido para pasar la instalada con el mapa y, durante una hora desde el último envío, la APK armada con él.

### Abrir el instalador

La APK se le da **al instalador del sistema**, por su nombre: una app que venga con el teléfono y tenga el permiso `INSTALL_PACKAGES`, que Android
solo da a las suyas. Si no hay ninguna, no se abre nada. La otra forma era `PackageInstaller`, con una sesión propia:

| | Instalador del sistema, por su nombre | Sesión de `PackageInstaller` |
|---|---|---|
| Xiaomi | El camino de siempre, el mismo que al abrir una APK desde los archivos | Se conocen fallos en otras apps con la «optimización de MIUI»; aquí no se ha medido |
| Samsung y Android viejos (7 a 9) | Igual en todos | Igual, pero hay que atender los avisos de la sesión aunque la app se haya cerrado |

## Los enlaces de `version_enlaces`

- El que acaba en `.json` es un índice; los demás archivos se bajan de su misma carpeta. Por ejemplo
  `https://github.com/…/releases/latest/download/indice.json`.
- Cualquier otro es una página: se abre en el navegador. Ahí va Apklis, que no reparte parches.
- Un índice de una versión menor que `ultima` se salta: es un enlace que aún no se ha puesto al día.

## El parche

Un formato propio (`parche.dart`), con la misma idea que bsdiff: pasos de «copia esto de la que tienes», «copia y suma esto» y «añade
esto nuevo». Los datos van con deflate, que ya trae Dart.

| Opción | Por qué no |
|---|---|
| zstd con diccionario | Pesa más en el código compilado y hay que meter su biblioteca en la app |
| archive-patcher (Google) | Abandonado. Vuelve a comprimir en el teléfono y tiene que salir idéntico al byte: depende de su zlib |
| bsdiff tal cual | Carga la APK entera en memoria; con el mapa, 183 MB |

- **Aplicarlo no añade ninguna biblioteca** ni depende del teléfono, y va por trozos de 64 KB: la memoria no crece con la APK.
- La base puede ser ninguna (la app entera), la APK instalada, o la instalada **y el mapa guardado** (ver «Pasarla a otro teléfono»).
- Las APK se publican **sin comprimir por dentro** (`apk.sh`). Comprimido, un cambio pequeño cambia todo el archivo.
- Lo bajado no es de fiar: solo https, también al redirigir; tamaños máximos, nombres sin rutas, descompresión según se necesita y
  todo comprobado antes de usarlo.

### Medido (Actions, 23-12-2026, con APK de verdad; todas salieron idénticas)

| De → a | Parche | zstd sobre la APK entera |
|---|---|---|
| 8d012b8 → 6c8321a (icono y botón nuevos; antes medido 2,5 MB) | **1,5 MB** | 1,9 MB |
| 1e6fa1c → f76717d (un arreglo) | **0,74 MB** | 1,2 MB |
| 8d012b8 → f76717d (un día entero de cambios) | **1,7 MB** | 2,1 MB |
| La misma, partiendo de la que lleva el mapa | **1,7 MB** | — |
| Añadido para poder pasarla con el mapa | **1,5 KB** | — |
| Entera, sin partir de nada | **25,4 MB** | — |

- **Memoria al armar: menos de 10 MB más**, también con el mapa. Tarda 0,7 s en Actions (2,6 s la de 187 MB); en un teléfono será más: falta medirlo.
- Publicar sin comprimir por dentro ahorra hasta un 22 % de parche. A cambio la APK ocupa 50 MB en vez de 46.
- Un cambio de Flutter o de MapLibre, o del índice de calles, pesará más: falta medirlo.
- Espacio libre para actualizar: el parche, dos veces la APK y 50 MB; unos 150 MB en total.

## Pasarla a otro teléfono

Perfil → «Pasar la app a otro teléfono». Abre el menú de compartir de Android: Bluetooth y Quick Share no gastan internet.

- Si la instalada lleva el mapa, se pasa tal cual, sin copiarla antes.
- La armada se comprueba **en cada envío**: mismo paquete, misma firma y mismo código de versión que la instalada. Si no, se borra y no se pasa.
- Si ya se actualizó, no lo lleva. Con la actualización se baja un añadido pequeño que la une con el mapa guardado y da **la APK con mapa
  publicada**, con su firma. Se arma en el teléfono y necesita unos 400 MB libres. Sin ese añadido, se pasa sin mapa y se dice.

## Publicar una versión

No se ha publicado nada: lo hace el usuario, con la firma definitiva (G8). Los dos programas **se niegan con el certificado de depuración**;
para hacer pruebas, sin publicarlas, está `--pruebas`.

1. Subir `version` en `pubspec.yaml`, **también el número tras el «+»**: sin eso Android no actualiza.
2. Bajar la APK de Actions y prepararla: `tool/publicar/apk.sh app-release.apk CARPETA`. Deja la de sin mapa y la de con mapa, firmadas.
3. `dart run tool/publicar/parches.dart --nueva … --con-mapa … --mapa … --salida CARPETA ANTERIORES…`, con las **dos** APK de cada versión
   anterior: quien la instaló por primera vez tiene la del mapa. Deja los `.svmp` y `indice.json`, ya probados. El `min_sdk` del índice sale de la APK.
4. Subir a la *release* los `.svmp`, `indice.json` y las dos APK, y **después** cambiar `version_ultima` y `version_enlaces` en la app de control.

Hay que **guardar siempre las dos APK de cada versión publicada**: sin ellas no se pueden hacer parches para quien las tenga.

## Google Play

No admite el permiso de instalar aplicaciones en una app como esta. Ese permiso está solo en `android/app/src/actualizar/`, y se deja
fuera al compilar: `flutter build appbundle --android-project-arg play=true`. La app mira si lo lleva: si no, manda a Google Play. Actions compila las dos y lo comprueba en cada una (`tool/publicar/permiso.sh`). Una copia repartida
por Google Play tampoco se puede pasar a otro teléfono, porque va en trozos.

Además, la app pide `USE_EXACT_ALARM` («Avisarme antes» de una actividad), que Google Play restringe a despertadores y calendarios: si algún día
va a Google Play, hay que quitarlo o justificarlo allí. No afecta a GitHub ni a Apklis.
