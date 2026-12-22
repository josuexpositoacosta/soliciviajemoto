# 08 · Tareas

Forma de trabajar: hasta la fase 0, **Claude proponía cada tarea y el usuario la aprobaba**. Desde el 21-12-2026 el
usuario pidió **seguir el plan sin parar**: Claude encadena las tareas, sube cada una y la prueba tocando en el teléfono;
solo se para cuando hace falta algo del usuario.
Cada tarea es una rama `feat/…` o `chore/…` desde `develop`, con commits en español (Conventional Commits),
que se fusiona en `develop`. `main` solo recibe versiones etiquetadas. Sin firmas de IA en git.

Estado: ⬜ pendiente · 🔄 en curso · ✅ hecha

## Fase 0 · Cimientos ✅ (cerrada el 21-12-2026, probada en el teléfono)

| # | Tarea | Repo | Necesita del usuario | Estado |
|---|---|---|---|---|
| 0.1 | Cambiar `gh` a `josuexpositoacosta`, crear `soliciviajemoto` (público), `git init`, identidad local, `.gitignore` de secretos, README, subir `docs/`, ramas `main` y `develop` | soliciviajemoto | Aprobar | ✅ |
| 0.2 | Crear `soliciviajemoto-admin` (público) con lo mismo | admin | Aprobar | ✅ |
| 0.3 | Fijar Flutter 3.47.1 con FVM (`.fvmrc`; ya estaba instalado), `fvm global 3.47.1`, licencias de Android, `flutter doctor` sin problemas | soliciviajemoto | Aprobar | ✅ |
| 0.4 | Proyecto Flutter base: estructura de carpetas, tema, rutas, lints, prueba mínima | soliciviajemoto | — | ✅ |
| 0.5 | Proyecto Angular 22 + Ionic 8.8 + Capacitor 8.7 base (config de SEGUIMORBI), menú lateral con las 7 secciones, APK probado en el Redmi | admin | — | ✅ |
| 0.6 | Supabase en la nube (como kiosco): org y proyecto `soliciviajemoto-dev` (us-east-2), `supabase link`, primera migración (PostGIS, `perfiles`, `motoristas_cercanos`) con `supabase db push` y 10 pruebas SQL | soliciviajemoto | Login en Supabase | ✅ |
| 0.7 | ~~Proyecto Supabase en la nube~~ — hecho dentro de la 0.6 | — | — | ✅ |
| 0.8 | Google Sign-In: proyecto `soliciviajemoto` en Google Cloud, pantalla de consentimiento (externa, en pruebas), 3 clientes OAuth (web + 2 Android con la SHA-1 de depuración) y Google activado en Supabase | las dos | Consola de Google y panel de Supabase | ✅ |
| 0.9 | Entrar con Google en las dos apps: Flutter (`google_sign_in` + `signInWithIdToken`, crea el perfil) y Admin (`@capgo/capacitor-social-login`, solo cuentas con rol `admin`). Tema visual de Botea en las dos. Probadas tocando en el Redmi | las dos | Probar en el teléfono | ✅ |

## Diseño ✅ (aprobado el 21-12-2026)

`docs/diseno/app.lienzo.json` (v2, hecho con ui-ux-pro-max sobre un borrador de Stitch): 12 pantallas, tokens y 25
componentes, revisado a 360 dp con letra al 140 % y en tema claro y oscuro. **Es el diseño a usar**: cada tarea con
pantalla dice cuál construye («P01»…«P12») y se compara con su captura al probar en el teléfono. Reglas en
`docs/diseno/README.md`.

## Fase 1 · Registro y ubicación

| # | Tarea | Pantallas | Estado |
|---|---|---|---|
| 1.1 | Tema v2 en Flutter (tokens, Space Grotesk, oscuro y claro) y componentes base del diseño (botón, campo, chip, etiqueta, avatar, icono en círculo, hoja, ruta, barra inferior); entrada rediseñada | P01 | ✅ |
| 1.2 | Base de datos: tabla `motos`, perfil completo (teléfono, consentimiento, `registro_completo`), un motorista solo puede estar disponible con teléfono y moto; pruebas SQL | — | ✅ |
| 1.3 | Alta en 2 pasos: tipo de usuario y datos de moto/teléfono con vista previa «Así te verán»; el router no deja pasar sin completar | P02 · P03 | ✅ |
| 1.4 | GPS (`geolocator`), ciudad por geocodificación inversa (Nominatim) y confirmar ubicación con `flutter_map` (teselas CARTO oscuras/claras) | P04 | ⬜ |
| 1.5 | Inicio del cliente con mapa y motoristas cercanos; inicio del motorista con interruptor «Disponible» que comparte la posición | P05 · P10 | ⬜ |
| 1.6 | Tablas `dispositivos` y `eventos_uso`: registro del teléfono y evento `inicio` en cada arranque | — | ⬜ |

## Fase 2 · Licencias

| # | Tarea | Pantallas | Estado |
|---|---|---|---|
| 2.1 | Tabla `licencias` (una por usuario y teléfono) con la prueba de 30 días automática al registrar el dispositivo | — | ⬜ |
| 2.2 | `verificar_licencia()` y RLS: sin licencia activa no se puede pedir, ofrecer ni estar disponible | — | ⬜ |
| 2.3 | Pantalla de licencia (prueba terminada / desactivada) y aviso de días que quedan | P12 | ⬜ |
| 2.4 | Admin: usuarios y licencias (ver, activar, desactivar, cambiar de teléfono, alargar) | Admin | ⬜ |

## Fase 3 · Pedido y ofertas

| # | Tarea | Pantallas | Estado |
|---|---|---|---|
| 3.1 | Tablas `solicitudes` y `ofertas` con RLS y caducidad (`caduca_en` = +30 min) | — | ⬜ |
| 3.2 | RPC `pedir_moto` y `solicitudes_cercanas` (PostGIS, radio 2 → 5 → 10 km, misma ciudad) | — | ⬜ |
| 3.3 | Pedir moto: ruta, «¿Cómo te encuentra?», Ahora / Más tarde, nota opcional | P06 | ⬜ |
| 3.4 | Motorista: solicitudes cerca y enviar oferta (precio ± 10, llego en) | P10 · P11 | ⬜ |
| 3.5 | Ofertas en vivo para el cliente (Realtime), la mejor destacada, cancelar | P07 | ⬜ |
| 3.6 | Caducidad a los 30 min (`pg_cron` + comprobación al leer) | — | ⬜ |

## Fase 4 · Asignación y archivo

| # | Tarea | Pantallas | Estado |
|---|---|---|---|
| 4.1 | Aceptar oferta en una transacción (las demás se rechazan) | P07 | ⬜ |
| 4.2 | Datos cruzados tras aceptar: el cliente ve motorista y chapa, el motorista ve al cliente y la recogida; llamar y SMS | P08 | ⬜ |
| 4.3 | Archivo y «Mis motoristas» con Llamar | P09 | ⬜ |
| 4.4 | Limpieza según los plazos de conservación (`pg_cron`) | — | ⬜ |

## Fase 5 · Supervisión (app Admin) → **primera entrega gratuita**
5.1 Pantalla Uso (no la usan / candidatos) · 5.2 Desactivar en bloque · 5.3 Resumen y mapa en vivo · 5.4 Actividad.

## Fase 6 · Suscripción y pagos
6.1 Tablas `suscripciones`, `pagos`, `tasas_cambio`, `ajustes` (precio, moneda, cuenta) · 6.2 Conversión de moneda ·
6.3 Subir comprobante en la app (P12) · 6.4 Admin: pagos pendientes, aprobar / rechazar · 6.5 Avisos de caducidad.

## Fase 7 · Pulido
7.1 Push FCM (necesita crear el proyecto de Firebase: lo hace el usuario) · 7.2 Mala conexión · 7.3 Pruebas ·
7.4 APK firmadas (añadir en Google Cloud la SHA-1 de la llave definitiva en los dos clientes Android, y comprobar que
la versión firmada de Admin no escribe en el registro del teléfono las respuestas de los complementos, que en
depuración incluyen el token de Google).

## Estado de la PC (21-12-2026)

| Herramienta | Estado |
|---|---|
| Node 22 / npm 10 | ✅ |
| Java 17, Android SDK | ✅ |
| Supabase CLI 2.120 (sesión iniciada) | ✅ proyecto en la nube; Docker no hace falta (y no puede bajar las imágenes de Supabase desde esta red) |
| Flutter 3.47.1 / Dart 3.13.1 (FVM 4.3.1) | ✅ usar `fvm flutter …` en el proyecto |
| Angular / Ionic / Capacitor | por proyecto con `npx` (sin instalar global) |
| Gradle 9.3.1 | ✅ la misma en las dos apps (ya estaba en la PC) |
| Java 21 (Temurin, mise) | ✅ para la app Admin (`mise.toml`); Java 17 del sistema sin tocar |
| Red | IPv6 no funciona y GitHub (185.199.x) falla a ratos: compilar con `JAVA_TOOL_OPTIONS=-Djava.net.preferIPv4Stack=true` |
| RAM | ~2,6 GB libres: builds por la cola `turno-pesado` |
