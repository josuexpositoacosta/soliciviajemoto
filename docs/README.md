# Base de conocimiento — SoliciViajeMoto

Todo lo que hay que saber del proyecto. Antes de tocar código, leer esto.

| Documento | Qué contiene |
|---|---|
| [01-vision.md](01-vision.md) | Qué es, para quién, las dos APK |
| [02-arquitectura.md](02-arquitectura.md) | Tecnologías, estructura del repositorio, cómo se conectan las piezas |
| [03-datos.md](03-datos.md) | Modelo de datos y búsqueda por cercanía |
| [04-app-viaje.md](04-app-viaje.md) | APK de viajes (Flutter): pantallas y flujos de Cliente y Conductor |
| [05-app-admin.md](05-app-admin.md) | APK de administración (Angular + Ionic): licencias y supervisión |
| [06-fases.md](06-fases.md) | Plan por fases |
| [07-decisiones.md](07-decisiones.md) | Decisiones tomadas y provisionales |
| [08-tareas.md](08-tareas.md) | Lista de tareas paso a paso y su estado |
| [09-ahorro-de-datos.md](09-ahorro-de-datos.md) | Cómo gasta pocos datos la app y qué hace sin conexión |
| [10-comprobar-sin-telefono.md](10-comprobar-sin-telefono.md) | Comprobar la app en web cuando no hay teléfono |
| [11-mapa-de-cuba.md](11-mapa-de-cuba.md) | Mapa de Cuba dentro del APK: qué trae y cuánto ocupa |
| [12-mapa-y-dia-a-dia.md](12-mapa-y-dia-a-dia.md) | Buscar lugares sin internet, tocar el mapa, cercanos, Mis lugares y el día del conductor |
| [13-conductores-cerca.md](13-conductores-cerca.md) | Conductores cerca con y sin internet: ficha pública, distancia, búsqueda y «Mis conductores» |
| [15-control-cobro-y-ayuda.md](15-control-cobro-y-ayuda.md) | App de control en Flutter, cobro por transferencia, versión mínima y ayuda «?» |
| [16-actualizar.md](16-actualizar.md) | Actualizar la app bajando solo lo que cambió, pasarla a otro teléfono y publicar una versión |
| [17-ola-8.md](17-ola-8.md) | Ola 8 (diseño): pago con un solo SMS, domicilio, referidos, auxilio, negocios, actividades, niveles y sus ajustes |
| [18-pago-directo.md](18-pago-directo.md) | Pago más directo: qué cambia, cola liviana y cola pesada, pruebas y lo comprobado con el pago real |
| [diseno/](diseno/README.md) | Diseño de las 12 pantallas (`app.lienzo.json`) y sus reglas |
| [diagrama-casos-de-uso.png](diagrama-casos-de-uso.png) | Diagrama UML original (de `APK Moto-Taxi.pdf`) |

## Resumen en 5 líneas

1. **Dos APK responsivas, en dos repositorios**, que comparten un mismo backend (Supabase).
2. **SoliciViajeMoto (Flutter):** el cliente pide un transporte; los conductores **más cercanos** (por GPS, hasta 10 km; se cambia en control) le ofrecen precio y él elige. Los viajes quedan **archivados** para volver a llamar a ese conductor otro día.
3. **App de control (Flutter, antes Admin en Angular):** gestiona **licencias** (todos los usuarios, **una por teléfono**) y **supervisa quién usa** SoliciViajeMoto.
4. **Modelo de negocio:** se entrega gratis, se mira quién la usa, se desactiva a quien no la usa y a quien la usa se le ofrece **suscripción de pago**.
5. **Registro con la cuenta de Google** del teléfono. GitHub: cuenta **josuexpositoacosta**, repositorios **públicos** por ahora.
