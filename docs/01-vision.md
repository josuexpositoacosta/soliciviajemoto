# 01 · Visión

## Qué es

Un servicio de transporte por encargo tipo «el cliente propone el viaje y los conductores ofertan precio».
Cliente y conductor están **cerca** (hasta 10 km al empezar; se cambia en control), aunque sean de ciudades distintas; la app usa el **GPS del teléfono** para
enseñar y avisar solo a los que están **más cerca**.

No está pensado para un país concreto: la ciudad se detecta por la ubicación.

## Las dos APK

| APK | Tecnología | Para quién | Qué hace |
|---|---|---|---|
| **SoliciViajeMoto** | Flutter | Clientes y conductores | Pedir viaje, ofertar precio, elegir conductor, ver datos de recogida |
| **SoliciViajeMoto Admin** | Angular + Ionic (Capacitor) | Administradores | Licencias, supervisión de usuarios y dispositivos, uso de la app |

Las dos son **responsivas**: funcionan en móvil y en tablet. La de admin, al ser Ionic,
puede servirse además como **panel web** en el navegador con el mismo código.

## Actores (del diagrama)

- **Usuario** — se registra e inicia la app. Se especializa en:
  - **Cliente** — pide recogida, recibe ofertas, elige conductor.
  - **Conductor** — ve solicitudes cercanas, propone precio, recibe la respuesta.
- **API GPS** — actor externo: ubicación actual y destino.
- **Administrador** — *nuevo, no está en el diagrama*: usa la APK Admin.

## Modelo de negocio

1. **Entrega gratuita**: la app se reparte a los usuarios (clientes y conductores) con una **licencia de prueba**.
2. **Supervisión**: desde la APK Admin se ve quién la usa de verdad y quién no.
3. **Limpieza**: a quien **no la usa** se le **desactiva** la licencia.
4. **Suscripción**: a quien **sí la usa** se le ofrece **suscribirse** (de pago) para seguir usándola.

La licencia es para **todos los usuarios** y vale para **un solo teléfono**.

## Archivo de viajes

Las solicitudes se **archivan** 12 meses. Así el cliente puede ver los conductores con los
que ya viajó y **llamarlos otro día** directamente.

## Fuera del alcance inicial

Pago del viaje dentro de la app, seguimiento del viaje en vivo, valoraciones y chat.
Quedan apuntados en [06-fases.md](06-fases.md) como fase posterior.
