# Diseño de la app de viajes

`app.lienzo.json` tiene las 12 pantallas principales de la app Flutter (cliente y motorista), con sus tokens y
24 componentes. Se abre con el lienzo, en el móvil o con `lienzo render`. Partió de un borrador hecho en Stitch
(proyecto «SoliciViajeMoto») y se rehízo con componentes, corrigiendo lo que fallaba en un móvil real.

## Pantallas

1. Entrada · 2. ¿Cómo vas a usar la app? · 3. Tu moto y tu teléfono · 4. Confirma tu ubicación ·
5. Inicio del cliente · 6. Pedir moto · 7. Ofertas en vivo · 8. Motorista en camino · 9. Mis motoristas ·
10. Inicio del motorista · 11. Ofrecer precio · 12. Tu prueba terminó.

Cada pantalla lleva en `notes` por qué está hecha así.

## Estilo (v2, con ui-ux-pro-max)

Perfil «Ride Hailing / Transportation»: minimalismo + vidrio, oscuro OLED, mapa en neutros, color de marca solo
para lo principal y colores de estado aparte.

- **Fondo** #0A0B0D y superficies con profundidad (sombras, hojas con esquinas de 28 dp, controles de vidrio sobre
  el mapa).
- **Letra**: Space Grotesk para titulares y cifras (precio, chapa, minutos) e Inter para el texto. Hay que añadir
  Space Grotesk a la app (`assets/fonts`).
- **Amarillo** solo para la acción principal y las cifras clave; secundarias en tonal; la ruta y «tú» en turquesa;
  disponible en verde; cancelar en rojo suave.
- **Piezas propias de una app de viajes**: ruta como línea de tiempo, chapa dibujada como una chapa real, la mejor
  oferta destacada, botón de Google blanco con su «G» oficial.

## Reglas que sigue (y que la app debe respetar)

- **Una acción principal por pantalla**, abajo y a todo el ancho: al alcance del pulgar.
- **Todo lo que se toca mide 48 dp como mínimo** (botones de 56, chips y filas de 48).
- **El texto nunca se corta con «…»**: se parte en líneas y el contenedor crece. Los cuerpos largos se desplazan;
  el pie con el botón queda fijo y sube con el teclado.
- **Las hojas sobre el mapa están ancladas abajo y crecen hacia arriba**; el mapa se centra en el hueco libre.
- **El estado nunca depende solo del color**: icono y texto además (seleccionado, disponible, más cerca).
- **Campos con la etiqueta siempre visible** y fondo oscuro (no blanco).
- **Privacidad**: en el mapa las motos no llevan nombre; el teléfono solo se ve al elegir una oferta.
- Tema oscuro y claro. Los tokens cambiaron respecto a `lib/core/theme/tema.dart`: se actualizará al construir las pantallas.

## Comprobado

- `lienzo revisar` sin problemas (estructura y maquetación medida a 360 dp, contraste, toques, recortes),
  en tema oscuro y claro (contraste AA también en claro).
- Prueba de esfuerzo: letra al 140 % (la del Redmi) y pantalla de 360 × 640 dp a la vez. Lo único que no
  cabe son los cuerpos largos (3, 7 y 12), que se desplazan.
