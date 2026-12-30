# 13 · Conductores cerca, con y sin internet

Pedido del usuario (22-12-2026): que lo último que se supo de los conductores siga sirviendo sin conexión, diciendo desde cuándo no la
hay y cuándo se vio a cada uno; una barra de distancia y el tipo de transporte; una tarjeta con su información; ir de la lista al mapa
y al revés; y buscar conductores por nombre y por números. Tareas: [08](08-tareas.md), ola 2c.

## Decidido por el usuario (22-12-2026)

1. **Cada conductor decide** si activa su ficha pública. Sin activarla, todo sigue como hoy: solo tipo, distancia y cuándo se vio.
2. **El pedido sigue llegando a todos**, pero el conductor elegido lo ve **1 minuto antes**.
3. **Se busca por nombre, por teléfono y por chapa** (los dos números; no hay número corto de conductor).
4. **Lo que sirve para buscarle, se ve** (cambio del usuario, el mismo día): la ficha enseña también teléfono y chapa, salvo que el
   conductor los oculte en su perfil, cada uno por separado. Lo oculto ni se ve ni sirve para buscarle (D12).

## Reglas

- **La ficha** enseña nombre, tipo, marca, color, teléfono y chapa. Los dos últimos se pueden ocultar por separado; antes de activarla, el
  conductor ve exactamente cómo queda. Quien la activó antes de este cambio los tiene ocultos hasta que él los encienda.
- El teléfono y la chapa se piden **al abrir una ficha, de una en una** y con tope por hora: nunca en la lista ni en el mapa, para que
  nadie se lleve los números de una ciudad entera. A quien los ocultó se le sigue viendo todo al aceptar un viaje, como siempre.
- **Teléfono y chapa, enteros y exactos** (sin espacios, guiones ni prefijo): por trozos se podría ir adivinando a quién pertenecen.
  Solo encuentran a quien activó su ficha, con un tope de búsquedas por hora. «No aparece» dice lo mismo si no existe o no la activó.
- El interruptor del conductor lo dice antes de activarse: qué se ve y que lo pueden encontrar por teléfono o chapa. Apagado de fábrica;
  al apagarlo desaparece de las consultas al momento, y de los teléfonos que lo guardaron, la próxima vez que se conecten.
- **Posición siempre redondeada** a unos 100 m y solo mientras está «Disponible». Si no lo está, su ficha dice «No disponible ahora».
- **Nombre con un solo apellido** (decidido el 23-12-2026): lo recorta el servidor (`nombre_publico`), y el segundo apellido
  tampoco sirve para buscar. Quien ya viajó con el conductor lo ve entero.
- El identificador de la ficha no es el de la cuenta.
- Lo guardado en el teléfono del cliente se borra al salir de la cuenta.

## Sin conexión

| Edad de la posición | Qué se ve |
|---|---|
| Hasta 30 min | Normal, con «visto hace N min» |
| De 30 min a 2 h | Atenuado y con «hace rato» |
| Más de 2 h | Ya no sale en el mapa ni en la lista |

- Una línea fija: «Sin conexión desde las 18:40». Al volver la red, se actualiza sola.
- El GPS no necesita datos: la distancia se recalcula desde donde esté el cliente, con la posición guardada.
- Buscar funciona entre lo ya guardado (y «Mis conductores»). Un teléfono o una chapa que no estén en el teléfono necesitan red, y se dice.
- Sin red no se puede pedir por la app. A quien está en «Mis conductores» y dio permiso, se le puede llamar o mandar un SMS.

## Datos

- La barra (de 500 m al [límite](03-datos.md#cómo-se-emparejan-los-más-cercanos), 10 km de entrada) y los tipos filtran lo descargado: moverlos no hace peticiones. Para eso la consulta trae hasta el límite, con un
  tope de conductores que se mide antes de fijarlo.
- Nombre, marca y color se piden una vez por ficha y se guardan; en cada consulta solo viaja un identificador corto.
- Abrir la app gasta hoy 33–34 KB en el Redmi y el tope es 30 KB: D2 tiene que bajarlo, no subirlo.

## En el teléfono (D2)

| Pieza (`lib/features/cerca/`) | Para |
|---|---|
| `Cerca.vistos(ahora, yo, filtro)` | Lista ya ordenada, con distancia desde donde está, edad y ficha. Sin red |
| `FiltroCerca` y sus `paradas` | La barra y los tipos |
| `EdadPosicion` | Normal, hace rato o fuera |
| `cercaProvider`: `consultar(yo)`, `pedirFichas()` | Lo único que usa la red. `pedirFichas` lo llama la pantalla que las enseñe |
| `EstadoCerca.sinConexionDesde` y `sinConexionTexto` | «Sin conexión desde las 18:40» |
| `Cerca.buscar`, `buscarPorNombre`, `ClaseBusqueda`, `telefonoNormal` | Buscar entre lo guardado, también en «Mis conductores» |

Una ficha se guarda 7 días y solo mientras su conductor salga en la última consulta: así desaparece quien la apagó.

## Te eligió a ti (D7, conductor)

El aviso `pedido` renueva la lista al momento si está a la vista; si no, al volver a ella. `TeEligio` sale en la lista, el mapa y
«Tu oferta», con la cuenta de `ventaja_s`. Sin ese dato no enseña ninguna. En segundo plano no avisa: hace falta el push (7.1).

## Buscar (D5)

`BuscarConductorPantalla` (`Rutas.buscarConductor`). Junta lo de «Mis conductores», los cercanos y el servidor: nadie sale dos veces.
Al abrirla se piden las fichas que falten de los cercanos; al servidor se busca solo con «Buscar» (30 por hora). Lo escrito no se guarda.
Los números de cada ficha se piden con un toque, no con la lista. La chapa no está en el teléfono: sin red solo se encuentra por nombre, o por el teléfono entero de uno guardado.

## Qué se reutiliza

| Pieza | Para |
|---|---|
| `CercaniaVista` | Los que se enseñan, para contarlos en el resumen |
| `TarjetaTransporte`, `ListaCerca`, `MapaCerca` | Se amplían; no hay otra lista ni otra tarjeta |
| `MapaConHoja`, `ControlMapa` | Ir al conductor elegido |
| `texto_lugares.dart` (letras que suenan igual) | Buscar nombres con faltas |
| `Telefono` | Llamar y SMS |
| `DatosConductor` | Cómo ven los clientes a un conductor: vista previa, «Mis conductores» y la tarjeta de D4 |
| `NumerosVista`, `NumerosDeFicha` | Chapa y teléfono con Llamar y SMS: la misma pieza en la vista previa y en la ficha abierta |
| `pedir_viaje`, `solicitudes_cercanas` | Conductor preferido |

**Nuevo:** la barra de distancia, como pieza común de `lib/core/ui/` (`BarraPasos`), y las fichas.

## Pantalla del cliente (D4)

- Los filtros van en la hoja, nunca sobre el mapa. Filtran lo guardado, sin red, y se recuerdan en el teléfono.
- Tocar una fila lleva al mapa con su tarjeta; cerrarla vuelve a la lista con la fila marcada. Tocar en el mapa marca su fila.
- Bajo cada icono, «hace 2 min»: la última vez que se actualizó su ubicación. Solo en los 8 más próximos y en el elegido, para que no se tapen.
- Fichas: en la lista se piden las que falten; en el mapa, solo la del elegido. Al abrir con el mapa, ninguna.
- `avisoRedProvider` (`CanalRed.kt`) avisa de que volvió internet, solo si la última consulta falló por la red y se está
  mirando. `EsperaRed` consulta en el momento y, si aún no va, dos veces más cada 20 s. Se usa igual en «Mis conductores».
- Desde otra pantalla: `ref.read(conductorElegidoProvider.notifier).abrir(ficha)`. El inicio enseña su tarjeta.

## Pedir a uno (D7, lado del cliente)

- «Pedir a Yunior» sale con ficha y visto hace 30 min como mucho. Si no, el botón normal, a todos.
- Antes de pedir se dice que después lo ven todos, y se puede cambiar a todos.
- Reintentar manda la misma ficha con el mismo id. Cambiar de conductor es otro pedido: se cancela el anterior.
- La cuenta usa el reloj del teléfono y nunca pasa de un minuto. En la copia del pedido solo queda el primer nombre.

## Posiciones que se mueven (D8–D11, idea del usuario, 22-12-2026)

- El conductor **no manda más que ahora**: cada 300 m libre y cada 150 m con un viaje (docs/09). Se ve a saltos, no al segundo.
- **Viaje aceptado (D9):** la posición de su conductor la ve solo ese cliente, desde que acepta (si es para más tarde,
  desde 45 min antes de la recogida) hasta que toca «Ya llegué», o el viaje termina o se cancela. Al llegar ya está con él. Siempre con cuándo se actualizó. Sin red, lo último visto y su hora.
- **Cercanos (D10):** una consulta por minuto, solo con el mapa delante y la app a la vista. A los 5 min sin tocar la pantalla se para y lo
  dice; un toque o volver a la app lo reanuda; bajar los avisos, no. Previsión sin medir: 3–4 KB por consulta, si aprovecha la conexión abierta. Antes de aceptar, la posición
  sigue redondeada a unos 100 m. Sin red no se insiste.
  - Se desliza solo quien tiene ficha: a los demás no se les puede seguir de una consulta a otra, y cambian de sitio sin animación.
  - El refresco no mueve el mapa ni cierra la tarjeta. Si su conductor ya no sale, la tarjeta lo dice y quita su nombre: pudo apagar su ficha.
- **«Tú» (D11):** GPS solo mientras el mapa está a la vista y sin pausa: al alejarse 15 m, como mucho cada 10 s. No manda nada al
  servidor por moverse; las distancias se recalculan en el teléfono. La consulta de cada minuto sale desde la posición nueva.
  - Una lectura mala no sustituye a una buena y reciente: a la guardada se le suma 1,5 m por segundo (quien anda) y vale la que menos
    pueda fallar. A más de 50 m se avisa, como al pedir, y a más de 100 m la posición no se manda al servidor.
  - El mapa va detrás de «Tú» hasta que el usuario lo mueve o elige algo; «Centrar» lo vuelve a poner detrás.
  - Al abrir, una sola vez, se aleja lo justo para que el más próximo se vea entero, con «Tú» en el centro. No lo hace si ya tocó la
    pantalla o llegó desde el buscador, ni si está tan lejos que no se distinguirían las calles.
  - El punto corregido a mano manda desde que se confirma, sin esperar al GPS, igual que al pedir: si no, «Tú» y la recogida serían sitios
    distintos. Se olvida al alejarse 300 m, descontado el error de la lectura, de donde decía el GPS al corregir y también del punto.
  - No enseña ningún cuadro: no pide permiso ni pasa por los ajustes de Google. Su canal es distinto del que usa el conductor.

## Añadir más después

Otro dato en la ficha: una columna y una línea de la tarjeta. Otro filtro (precio, valoración): un botón más junto a los tipos.
