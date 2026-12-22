# 02 · Arquitectura

## Piezas

```
┌──────────────────────────┐        ┌───────────────────────────┐
│ SoliciViajeMoto (Flutter)│        │ Admin (Angular + Ionic)   │
│ Cliente / Conductor      │        │ Licencias / Supervisión   │
└────────────┬─────────────┘        └─────────────┬─────────────┘
             │  Auth Google · REST/RPC · Realtime  │
             └──────────────┬──────────────────────┘
                            ▼
              ┌───────────────────────────────┐
              │ Supabase                      │
              │ Postgres + PostGIS · RLS      │
              │ Auth (Google) · Realtime      │
              │ Edge Functions (avisos, etc.) │
              └──────────────┬────────────────┘
                             ▼
                 Firebase Cloud Messaging (push)
```

## Tecnologías

| Parte | Elección | Por qué |
|---|---|---|
| App de viajes | **Flutter** (Android primero) | Una base de código, buen rendimiento con mapas y GPS |
| App admin | **Angular + Ionic + Capacitor** | Responsiva, sirve como APK y como web |
| Backend | **Supabase** | Postgres con **PostGIS** para «los más cercanos», auth con Google, realtime para las ofertas |
| Registro | **Google Sign-In** (cuenta del teléfono) → Supabase Auth | El usuario no escribe contraseña; nombre y foto vienen de Google |
| GPS | `geolocator` (Flutter), `@capacitor/geolocation` (admin) | Ubicación del teléfono |
| Mapas | MapLibre con el mapa de Cuba dentro del APK ([11](11-mapa-de-cuba.md)); en admin, Leaflet | Sin coste por petición |
| Ciudad | Geocodificación inversa (Nominatim o similar) al iniciar | Para saber en qué ciudad está cada uno |
| Push | Firebase Cloud Messaging | Avisar al conductor de solicitudes y al cliente de ofertas con la app cerrada |

## Seguridad

- Toda la lógica sensible se valida **en el servidor** con RLS y funciones RPC, no solo en la app.
- La **licencia se comprueba en el servidor**: sin licencia activa, las políticas impiden crear solicitudes u ofertas aunque alguien modifique la APK.
- El rol `admin` va en los metadatos del usuario (`app_metadata`), que el cliente no puede cambiar.
- La APK Admin solo deja entrar a cuentas con rol `admin`.

## Repositorios

**Dos repositorios públicos** en GitHub, cuenta **josuexpositoacosta**:

| Repositorio | Contiene |
|---|---|
| `soliciviajemoto` (Flutter) | La app de viajes |
| `soliciviajemoto-admin` (Angular + Ionic) | La app de administración |

Nombres provisionales. Pendiente decidir dónde viven `supabase/` (migraciones, RLS, funciones)
y `docs/`: propuesta, en el repositorio de Flutter, porque es el que define el negocio.

## Cuidado por ser públicos

- **Nunca** subir la clave `service_role` de Supabase, el `google-services.json` con datos sensibles, las llaves de firma del APK (`.jks`) ni ficheros `.env`. Todo eso en `.gitignore` desde el primer commit.
- La clave `anon` de Supabase sí puede ir en la app: la seguridad la ponen las políticas RLS.
- Como cualquiera puede leer el código, **la licencia tiene que comprobarse en el servidor**; lo que haga la app es solo para mostrar avisos.
