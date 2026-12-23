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
