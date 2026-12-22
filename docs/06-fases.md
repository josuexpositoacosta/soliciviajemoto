# 06 · Fases

> El orden de trabajo actual está en [08-tareas.md](08-tareas.md), por olas. Esta tabla explica qué incluye cada fase.

| Fase | Qué incluye | Resultado |
|---|---|---|
| **0. Cimientos** | Los dos repositorios públicos, `.gitignore` de secretos, proyecto Supabase, PostGIS, tablas y RLS base, login con Google en las dos apps | Las dos apps abren y entran con Google |
| **1. Registro y ubicación** | Tipo de usuario, teléfono y moto del motorista, GPS, ciudad, confirmar o modificar ubicación | Usuario registrado y ubicado |
| **2. Licencias** | Licencia de prueba ligada al teléfono, `verificar_licencia()`, bloqueo en servidor, pantallas de usuarios y licencias en Admin | Sin licencia activa no se usa la app |
| **3. Pedido y ofertas** | Solicitud, búsqueda de motoristas cercanos, ofertas en vivo, elegir o rechazar, caducidad a los 30 min | El núcleo del diagrama funciona |
| **4. Asignación y archivo** | Aceptación en una transacción, datos cruzados, archivo, «Mis motoristas» con botón Llamar | Viaje asignado y motorista guardado para otro día |
| **5. Supervisión** | Dispositivos, eventos de uso, pantalla Uso («No la usan» / «Candidatos»), desactivación en bloque, mapa en vivo | **Primera entrega gratuita a usuarios** |
| **6. Suscripción** | Ofrecer suscripción, registrar pagos, renovaciones y avisos de caducidad | Empezar a cobrar |
| **7. Pulido** | Push FCM, mala conexión, pruebas, APK firmadas de las dos apps | Listas para repartir |
| **8. Después** | Cancelar viaje, seguimiento en vivo, valoraciones, pago automático, ayuda dentro de la app | Mejoras |

Las dos apps van en repositorios distintos, así que Admin (fases 2, 5, 6) y la app de viajes
(fases 3, 4) pueden avanzar en paralelo una vez cerrada la fase 1.
