# 12 · Mapa útil y día a día

Pedido del usuario (22-12-2026): que el mapa marque dónde estás, enseñe a los cercanos en el mapa o en una tarjeta, permita decir
«ir aquí» tocando, y encuentre lugares aunque se escriban mal. Aprobó las diez mejoras. Tareas: [08](08-tareas.md), ola 2b.

## Reglas

- **Sin internet siempre que se pueda.** Buscar, tocar el mapa, Mis lugares y saber la calle no gastan datos.
- **Privacidad como hasta ahora.** Antes de aceptar no hay nombres, teléfonos ni posiciones exactas: el cliente ve al conductor
  redondeado, y el conductor ve la recogida redondeada a unos 150 m. Mis lugares no sale del teléfono y se borra al salir.
- **El pedido llega a todos los cercanos**; tocar a un conductor solo enseña su tarjeta. Así responden antes y compiten en precio.
- **Sin ruta por calles.** Necesitaría otros datos y más peso: se enseña la distancia en línea recta y se dice que lo es.
- Estilo: [diseno/README.md](diseno/README.md). Una acción principal, toques de 48 dp, letra al 140 % y al 200 %, claro y oscuro,
  vertical y horizontal, nada cortado con «…», el estado nunca solo por color.

## Medido (22-12-2026, en la PC, con el mapa de Cuba a zoom 14)

62 141 nombres: 40 630 tramos de calle, 14 522 sitios y 6 989 localidades y barrios. 2,85 MB en texto, 0,76 MB comprimidos. De 20
búsquedas con faltas desde Santiago, 17 dan algo útil entre las tres primeras. «ospital provinsial» → Hospital Provincial
Saturnino Lora; «calle enramada» → José Antonio Saco (Enramadas). No salen Parque Céspedes, Teatro Heredia ni Coppelia: no
aparecieron con esos nombres (C10). **Sin medir en el Redmi**: tiempo de carga, memoria y tiempo por búsqueda.

## Reparto de la pantalla (C0)

Medido en el Redmi (letra al 140 %): la hoja fija tapaba el 60 % y, con la ciudad, la atribución y los botones encima, quedaba
libre una franja pequeña. El asa parecía que se arrastraba y no hacía nada.

- **El mapa ocupa toda la pantalla** y la hoja va encima, con tres alturas: **recogida** (al abrir), **media** y **completa**.
- **Recogida**: el asa, «¿A dónde vas?» y lo imprescindible. Con letra al 140 %, el mapa libre es al menos el 65 % del alto.
- **Arrastrar o tocar el asa** cambia la altura; mover o tocar el mapa la recoge. «Atrás» también, antes de salir.
- **Una sola tarjeta a la vez**: la del punto tocado o la del conductor sustituye al contenido de la hoja, no se añade.
- **Sobre el mapa, solo** ciudad, perfil, cercanos en una línea, centrar y la atribución en una línea (obligatoria, siempre visible).
- **«Tú» y lo elegido quedan en el hueco libre**, no detrás de la hoja; al cambiar de altura se recolocan los controles.
- En horizontal, la hoja va al lado y se puede esconder. Con lector de pantalla, el asa es un botón que dice su estado.
- Vive en `MapaConHoja`, así que vale para inicio, ubicación, elegir punto, solicitudes del conductor y viaje.

- Solo la primera vez hay otra línea: «Toca el mapa para elegir un punto». Se quita al tocarla o al tocar el mapa.

## Inicio del cliente (C1, C3, C4)

- **Tocar el mapa** pone un pin y lo centra en el hueco libre. Tarjeta: calle o lugar, metros en línea recta, «Ir aquí»,
  «Recogerme aquí» y «Guardar». La recogida elegida así no la cambia el GPS; en Pedir, «Recogerme donde estoy» vuelve a él.
- **Mapa o Lista** con la misma consulta de siempre. Tocar un marcador o una fila enseña tipo, distancia aproximada y cuándo se
  vio, y recuerda que el pedido lo ven todos.
- **Mis lugares**: Casa, Trabajo y otros (14 en total; Casa y Trabajo siempre caben) y los 5 últimos destinos pedidos. Al
  conductor le llega la dirección, nunca «Casa». Se borran al cerrar la sesión y no se pueden recuperar: no están en el servidor.
- **Pedir otra vez** repite destino y tipo de transporte; la recogida es donde esté ahora.
- Con un pedido abierto, todos los accesos llevan a ese pedido. Con un viaje ya acordado se puede pedir otro, como antes.

## Buscador (L1, C2)

- El índice se genera con `tool/mapa/` desde el mismo archivo del mapa y va comprimido en `assets/mapa/`. Una prueba vigila que
  exista, que se lea y que las búsquedas de referencia den lo esperado.
- Texto → sin tildes ni signos → letras que suenan igual (b/v, s/c/z, ll/y, qu/k, g/j, h muda) → trigramas. Se ordena por parecido y
  cercanía: primero lo que está cerca. Lo inútil para viajar (picos, costa, corrales) queda fuera.
- Escribir un tipo («hospital», «gasolinera», «parada») da los más cercanos de ese tipo.
- No depende de SQLite del sistema (Android 11 no trae trigramas): Dart puro y fuera del hilo de la pantalla.
- Si no hay resultado: «Búscalo en el mapa» y «Usar lo que escribí». El destino escrito a mano sigue valiendo.

Contrato en `lib/features/lugares/lugar.dart`: lo usan el buscador, el toque en el mapa y Mis lugares.

## Qué se reutiliza

| Pieza | Para |
|---|---|
| `MapaCuba` (`alTocar`, `marcadores`, `marcadoresTocables`) | C1, C3, C5 |
| `MapaConHoja`, `Hoja`, `Tarjeta`, `Boton`, `EnlaceAccion` | Todas las pantallas |
| `ElegirPuntoPantalla` | Corregir un punto, desde el buscador o la tarjeta |
| `borradorProvider` | «Ir aquí», «Recogerme aquí» y volver a pedir |
| `CopiaLocal` | Mis lugares |
| Canales `cliente:<id>` y `conductor:<id>` | «Ya llegué» |

## Añadir más después

Otro tipo de sitio: una entrada en `TipoLugar`. Otra acción al tocar el mapa: un botón de la misma tarjeta. Lugares de la gente
(C10): otra fuente para el mismo buscador, sin tocar las pantallas.
