# 08 · Tareas

Forma de trabajar: **Claude propone una tarea → el usuario la aprueba → se hace → se sube al repositorio**.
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

## Fase 1 · Registro y ubicación
1.1 Tablas `perfiles` y `motos` con RLS · 1.2 Pantalla de tipo de usuario y datos de moto/teléfono ·
1.3 GPS, ciudad y confirmar / modificar ubicación · 1.4 Registro de dispositivo y evento `inicio`.

## Fase 2 · Licencias
2.1 Tablas `licencias` y `dispositivos`, prueba de 30 días automática · 2.2 `verificar_licencia()` y bloqueo por RLS ·
2.3 Pantalla de licencia en la app · 2.4 Admin: usuarios y licencias.

## Fase 3 · Pedido y ofertas
3.1 Tablas `solicitudes` y `ofertas` · 3.2 Búsqueda de cercanos (PostGIS) · 3.3 Pantalla pedir recogida ·
3.4 Solicitudes cercanas del motorista y enviar precio · 3.5 Ofertas en vivo para el cliente · 3.6 Caducidad a los 30 min.

## Fase 4 · Asignación y archivo
4.1 Aceptar oferta (transacción) · 4.2 Datos cruzados · 4.3 Archivo y «Mis motoristas» con Llamar · 4.4 Limpieza según plazos de conservación.

## Fase 5 · Supervisión → **primera entrega gratuita**
5.1 Pantalla Uso (no la usan / candidatos) · 5.2 Desactivar en bloque · 5.3 Resumen y mapa en vivo · 5.4 Actividad.

## Fase 6 · Suscripción y pagos
6.1 Tablas `suscripciones`, `pagos`, `tasas_cambio` · 6.2 Conversión de moneda · 6.3 Subir comprobante en la app ·
6.4 Admin: pagos pendientes, aprobar / rechazar · 6.5 Avisos de caducidad.

## Fase 7 · Pulido
7.1 Push FCM · 7.2 Mala conexión · 7.3 Pruebas · 7.4 APK firmadas (añadir en Google Cloud la SHA-1 de la llave definitiva en los dos clientes Android, y comprobar que la versión firmada de Admin no escribe en el registro del teléfono las respuestas de los complementos, que en depuración incluyen el token de Google).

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
