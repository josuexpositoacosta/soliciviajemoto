# 14 · Ruta por las calles sin internet, y optimización

Ideas del usuario, aprobadas el 22-12-2026. Tareas: [08](08-tareas.md), ola 2d. Sustituye a la regla «Sin ruta por calles» de
[12](12-mapa-y-dia-a-dia.md).

## La ruta

- **La calcula el teléfono**, con las calles de Cuba dentro de la app y el GPS. No usa internet ni ningún servicio.
- **Conductor:** camino hasta el cliente al aceptar y, tras recogerle, hasta el destino si tiene punto en el mapa.
- **Cliente:** camino hasta un lugar tocado o buscado, o hasta un conductor; con el viaje aceptado, el de quien viene.
- **Avance:** lo recorrido se quita de la línea y bajan metros y minutos. Se recalcula solo al salirse del camino.
- **Con internet solo viaja la posición, como ahora** (docs/09). La línea nunca se manda: cada teléfono dibuja la suya.
- **Privacidad como en [13](13-conductores-cerca.md):** hacia una posición redondeada el camino es aproximado, y se dice.
- Si no hay camino en el mapa, se enseña la línea recta y se dice que lo es. Los minutos son siempre «unos».
- No sabe de tráfico, baches ni calles cortadas. Sin voz por ahora.
- Los datos son de OpenStreetMap: misma atribución y licencia que el mapa.

## Optimizar sin quitar

Regla del usuario: si algo decidido gasta mucho, se busca cómo hacerlo más ligero; quitarlo no es una opción sin preguntarle.
Cada mejora lleva su medida de antes y de después.

| Qué | Tope |
|---|---|
| Abrir la app, cliente o conductor | 30 KB |
| Refresco del mapa de cercanos | 5 KB por minuto, solo con el mapa delante |
| Ver venir al conductor | 0,5 KB por posición |
| Ruta: datos de internet | 0 |
| Ruta dentro de la ciudad, en el Redmi | 300 ms, fuera del hilo que pinta |
| Memoria con el mapa abierto | No más de 40 MB sobre los 207 MB medidos con abba089 |
| Mover el mapa con conductores, «Tú» y ruta | 90 % de los fotogramas en 16 ms o menos |

Son objetivos; los que no estén medidos se marcan así hasta V2d.

### Primera ronda (O1, 22-12-2026)

Tiempos medidos en la PC con Dart, no en el Redmi, que será varias veces más lento. Lo demás es previsión hasta V2d.

| Qué gastaba | Antes | Ahora |
|---|---|---|
| Preparar el estilo del mapa (24 KB de texto) | 0,3 ms en cada reconstrucción | Una vez por tema y tamaño de letra |
| Opciones del mapa | Tras moverlo, se reenviaban al motor en cada reconstrucción | Solo si cambian |
| Inicio del cliente tapado por otra pestaña | Se rehacía cada minuto | No se rehace |
| Lectura del GPS que no cambia nada | Rehacía la pantalla | Nada |
| Conductores en el mapa, hasta 60 | Se rehacían todos con cualquier cambio | Solo los que cambian |
| Mover el mapa, o deslizarse un conductor | Se repintaban todos los marcadores | Cada uno en su capa: solo se recolocan |
| Inicio del conductor | Se rehacía con cada lectura del GPS | Solo si cambia lo que enseña |
| Cabecera `X-Client-Info` en cada petición | 192 bytes (medido en la PC) | No va |

Mirado y sin cambiar:

- **HTTP/2** evitaría repetir el token. El paquete `http2` 3.2.1 no sirve: manda las cabeceras enteras cada vez (visto en su código).
  Con `cronet_http` haría falta Google Play o sumar su motor (13,7 MB con todas las arquitecturas). Lo decide el usuario.
- **«Nada nuevo» en el refresco de cercanos** ahorraría como mucho 1,4 KB con 60 conductores, y 0,1–0,3 KB con pocos. El resto son
  cabeceras, que irían igual.
- **Latidos del canal en vivo** (cada 25 s): alargarlos tarda más en notar un corte.
- **Copia de cercanos en el teléfono**: 0,6 ms por minuto con 60 fichas. Distancias: 0,07 ms por cada 60. No compensa.
