# 10 · Comprobar la app sin teléfono

**Con el teléfono conectado se prueba en él**; esto es la reserva para cuando no lo está. **La app publicada es solo la de Android**: la
carpeta `web/` y esta demostración son de desarrollo y no entran en el APK.

Usa datos inventados (los falsos de `test/falsos.dart`): sin Google, sin Supabase y sin salir a internet.

## Recorrido automático

```bash
node tool/comprobar_web.mjs
```

Compila `test/web/demo.dart`, la abre en un Chromium **sin ventana** y con perfil temporal, toca los botones como con
el dedo y guarda capturas de 360×760 con la letra al 100, 140 y 200 %, en claro y oscuro. Acaba con error si un botón
no lleva a donde debe o si Flutter avisa de un desborde. Necesita Node 22 y Chromium.

| Opción | Para qué |
|---|---|
| `--salida RUTA` | Dónde dejar las capturas y `informe.json` (por defecto `build/comprobar-web`, fuera de git) |
| `--solo cliente,sin-gps` | Solo esos recorridos |
| `--letra 140` · `--tema oscuro` | Solo esa letra o ese tema |
| `--sin-compilar` | Usar lo ya compilado |

## Mirarla a mano

```bash
node tool/comprobar_web.mjs --servir --puerto 8099
```

Y abrir `http://127.0.0.1:8099/?escenario=cliente&letra=1.4&tema=oscuro` (en el navegador, con la vista de móvil).

## Escenarios (`?escenario=`)

| Escenario | Qué se ve |
|---|---|
| `sin-sesion` | Entrada; al tocar el botón entra un usuario de prueba |
| `entrada-falla` | Entrada que falla con su aviso |
| `alta` | Alta sin terminar (recorridos `alta-cliente` y `alta-conductor`) |
| `cliente` | Inicio, pedir, mis viajes, perfil, cambiar ubicación y salir |
| `conductor` | Inicio, ponerse disponible y perfil; prueba a 5 días de acabar |
| `licencia-caducada` | Prueba terminada |
| `licencia-otro-telefono` | Licencia en otro teléfono |
| `sin-red` | El perfil no carga |
| `cliente-sin-red` | Se perdió la conexión después de cargar |
| `sin-gps` | Ubicación del teléfono apagada |

Una pantalla nueva necesita su escenario en `test/web/demo.dart` y su recorrido en `tool/comprobar_web.mjs`.

## Lo que NO se comprueba aquí

Queda pendiente para el teléfono:

- Entrar con Google de verdad y todo lo que hace el servidor (Supabase).
- Permisos de Android y el servicio en segundo plano.
- GPS real y las imágenes del mapa (aquí sale una cuadrícula o un fondo liso). En «Confirma tu ubicación» tampoco se
  puede arrastrar el mapa: sin imágenes se queda sin tamaño.
- Instalar y actualizar la app.
- Consumo real de datos y de batería, y la fluidez.
- El teclado del móvil, las barras del sistema y el botón «atrás» de Android.
- La letra exacta del teléfono: desde Android 14 los títulos crecen menos que aquí.
