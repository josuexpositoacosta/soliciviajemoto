# 08 · Tareas

Forma de trabajar: hasta la fase 0, **Claude proponía cada tarea y el usuario la aprobaba**. Desde el 21-12-2026 el
usuario pidió **seguir el plan sin parar**: Claude encadena las tareas, sube cada una y la prueba tocando en el teléfono;
solo se para cuando hace falta algo del usuario.
Cada tarea es una rama `feat/…` o `chore/…` desde `develop`, con commits en español (Conventional Commits),
que se fusiona en `develop`. `main` solo recibe versiones etiquetadas. Sin firmas de IA en git.

Estado: ⬜ pendiente · 🔄 en curso · 🧪 hecha, falta probar en el teléfono · ⏸️ en espera del usuario · ✅ hecha y probada

## Esperan a Josué (30-12-2026)

1. **Prestar el Samsung otra vez:** el 30-12 se hicieron varias rondas; queda lo que sigue en 🧪, sobre todo el conductor, el domicilio entre dos cuentas, la letra grande y lo de control visto en parte.
2. ~~**Firebase por la red cubana (ETECSA)**~~: probado el 31-12-2026 con datos móviles y sin VPN, funciona (7.1). Falta con la pantalla apagada mucho rato y con poca cobertura.
3. **Tarifa del cobro:** la pone Josué en control, Ajustes → Cobro. Sin ella no se cobra.
4. **Clave de firma (G8):** cuando se cree, Josué sube la copia cifrada a su Drive.
5. **Dos teléfonos a la vez:** falta el Xiaomi encendido.
6. **Plazos de Versiones en control:** si guardó alguno desde noviembre, mirar que la fecha sea la que quería (el fallo de la hora la adelantaba un día; ya corregido).

**Decidido por Josué el 30-12-2026:**

- Niveles: con el mismo cliente cuentan 3 viajes al mes; el tope se enciende, se apaga y se cambia en control (8H4). Un viaje basta para recuperar el nivel. Al apagar Niveles se acaba su descuento en los cobros siguientes; lo ya debido no cambia.
- Negocios: el horario y «Hago domicilios» cambian al momento. Al rechazado se le da el WhatsApp de ayuda; si está vacío, no sale (8F13).
- Cuenta abierta en otro teléfono: siguen los viajes acordados y la ayuda.
- Actividades: cambiar la hora de una que se repite la cambia en todas las semanas. La propuesta que nadie revisó sale «pasada», sin aviso.
- Repaso de seguridad: sí, por pasos; primero solo se apunta (8K1). Bloquear necesita otro sí.
- Supabase: la única entrada es Google; la de correo y contraseña está apagada desde el 30-12 y comprobada desde fuera.
- Diseños (8L0): la pantalla se adapta a lo que se elige (viaje, domicilio, negocios…): cambian la lista, el texto y el botón, sin pasar por menús.
- Pantallas claras, segunda vuelta aprobada (láminas en `docs/diseno/pantallas-claras.lienzo.json`): un solo botón «¿A dónde vas?»; el primer destino queda marcado al escribir; al conductor le sale primero quien lo eligió y luego lo más cercano. Palabras: «Dar precio», «Paso», «Referencia».

## Fase 0 · Cimientos ✅ (cerrada el 21-12-2026, probada en el teléfono)

| # | Tarea | Repo | Necesita del usuario | Estado |
|---|---|---|---|---|
| 0.1 | Cambiar `gh` a `josuexpositoacosta`, crear `soliciviajemoto` (público), `git init`, identidad local, `.gitignore` de secretos, README, subir `docs/`, ramas `main` y `develop` | soliciviajemoto | Aprobar | ✅ |
| 0.2 | Crear `soliciviajemoto-admin` (público) con lo mismo | admin | Aprobar | ✅ |
| 0.3 | Fijar Flutter 3.47.1 con FVM (`.fvmrc`; ya estaba instalado), `fvm global 3.47.1`, licencias de Android, `flutter doctor` sin problemas | soliciviajemoto | Aprobar | ✅ |
| 0.4 | Proyecto Flutter base: estructura de carpetas, tema, rutas, lints, prueba mínima | soliciviajemoto | — | ✅ |
| 0.5 | Proyecto Angular 22 + Ionic 8.8 + Capacitor 8.7 base (config de SEGUIMORBI), menú lateral con las 7 secciones, APK probado en el Redmi | admin | — | ✅ |
| 0.6 | Supabase en la nube (como kiosco): org y proyecto `soliciviajemoto-dev` (us-east-2), `supabase link`, primera migración (PostGIS, `perfiles`, `motoristas_cercanos`) con `supabase db push` y 10 pruebas SQL | soliciviajemoto | Login en Supabase | ✅ |
| 0.7 | ~~Proyecto Supabase en la nube~~ — hecho dentro de la 0.6 | — | — | ✅ |
| 0.8 | Google Sign-In: proyecto `soliciviajemoto` en Google Cloud, pantalla de consentimiento (externa, en pruebas), 3 clientes OAuth (web + 2 Android con la SHA-1 de depuración) y Google activado en Supabase | las dos | Consola de Google y panel de Supabase | ✅ |
| 0.9 | Entrar con Google en las dos apps: Flutter (`google_sign_in` + `signInWithIdToken`, crea el perfil) y Admin (`@capgo/capacitor-social-login`, solo cuentas con rol `admin`). Tema visual de Botea en las dos. Probadas tocando en el Redmi | las dos | Probar en el teléfono | ✅ |

## Diseño ✅ (aprobado el 21-12-2026)

`docs/diseno/app.lienzo.json` (v2, hecho con ui-ux-pro-max sobre un borrador de Stitch): 12 pantallas, tokens y 25
componentes, revisado a 360 dp con letra al 140 % y en tema claro y oscuro. **Es el diseño a usar**: cada tarea con
pantalla dice cuál construye («P01»…«P12») y se compara con su captura al probar en el teléfono. Reglas en
`docs/diseno/README.md`.

## Cómo se trabaja desde el 22-12-2026

- **Prioridad:** P1 = sin esto no se puede pedir un viaje con mala conexión · P2 = hace falta para repartir la app ·
  P3 = hace falta para cobrar o es mejora.
- **Peso:** 🪶 liviana (SQL, documentos, código sin compilar) · 🏋️ pesada (compilar, pruebas de Flutter o Angular, teléfono).
- **En paralelo:** las livianas de una ola van a la vez, cada una en su rama y carpeta. La carpeta se quita al unir la rama. Las pesadas pasan por la cola
  `turno-pesado`. Solo una tarea a la vez cambia la base de datos, y solo una usa el teléfono.
- **Comprobación (V):** cada ola termina con un subagente **distinto del que la hizo**: pruebas automáticas, uso en el
  Redmi, Supabase y consumo de datos. Sin su visto bueno la ola no se cierra.
- **Codespace como segunda cola** (22-12-2026, pedido por el usuario): lo pesado se prueba y compila allí, con todos los núcleos
  ocupados, y se apaga al acabar. El APK se firma en la PC, donde se le mete el mapa.
- Los números 1.x–7.x son los de las fases originales.

## Camino a la primera entrega (27-12-2026)

Todo va en la primera entrega. Este es el orden; el detalle de cada tarea está en su ola.

| Etapa | Qué | A la vez | Hace falta del usuario |
|---|---|---|---|
| 0 · Aprobar | 8.0 y 8.0b | Prueba del SMS (8B1) y aviso real de Firebase (7.1): no tocan la app | Revisar las láminas; su PIN y una transferencia pequeña; mandar un aviso desde la web de Firebase |
| 1 · Arreglar | S-F1 a S-F13 y 8B14 | 🪶 S-F1, S-F6, S-F8 y S-F9 en una rama; 🏋️ S-F2 a S-F5, S-F7 y S-F10 a S-F13 en otra (mismas pantallas). Mientras, V4 y V5 en el teléfono | Prestar el teléfono |
| 2 · Construir | Ola 8, vueltas 1 a 5 | Tres frentes: base, app y control, según la [tabla de vueltas](#orden-y-qué-va-a-la-vez). La 7.1 entra antes de la vuelta 4 | — |
| 3 · Comprobar | V6 con V8B, 8I1, 8I2, V8I y un ciclo entero de actualización | V8I y las capturas de las guías (H4) | Dos personas para V6 |
| 4 · Preparar | G8 (clave de firma), H4, copia de la base en la PC, plazos de borrado y limpieza de los datos de prueba | H4 y la limpieza | Guardar la clave; aprobar plazos y copia |
| 5 · Repartir | GitHub; Apklis (Z1) cuando el usuario se registre | — | Decidir el día y si los repositorios pasan a privados |

- **Lo que más frena:** la 8.0, la prueba del SMS (si falla, cambian PA3 y PA4) y que solo una tarea cambia la base a la vez.
- **Cobrar a los negocios (8F7 y 8F8)** no frena la entrega: empiezan gratis. Se hace cuando se vaya a cobrar, salvo que el usuario lo quiera antes.
- **G8 va antes de repartir y de encender los referidos;** cambiar la clave después obliga a desinstalar.
- **Pendientes de siempre que no frenan:** C9, C10 y G10.

## Ola 0 · Cerrar lo ya hecho

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 1.1–1.3 | Tema, base del alta, alta en dos pasos (P01–P03) | P1 | — | — | ✅ |
| 1.4 | Confirmar ubicación (P04) | P1 | 🏋️ | Redmi | 🧪 |
| 1.5 | Inicio del cliente y del conductor (P05, P10) | P1 | 🏋️ | Redmi | ✅ |
| 1.6 | Registro del teléfono y del uso | P2 | 🏋️ | Redmi | 🧪 |
| 2.1–2.2 | Licencias en el servidor | P2 | 🪶 | — | 🧪 |
| 2.3 | Pantalla de licencia (P12) y aviso de días | P2 | 🏋️ | Redmi | 🧪 |
| V0 | Comprobación de la ola | P1 | 🏋️ | todo lo anterior | 🔄 |

## Ola 1 · Pocos datos y cualquier transporte

Va antes del pedido: cambiar ahora estas bases cuesta poco; con solicitudes y ofertas encima, mucho.

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| A1 | Base: `motos` → `vehiculos` con tipo de transporte; «motorista» → «conductor» | P1 | 🪶 | — | 🧪 |
| A2 | Base: última ubicación con antigüedad (12 / 30 min), `enviar_posicion`, `transportes_en_mapa` | P1 | 🪶 | A1 | 🧪 |
| A3 | App: elegir tipo de transporte en el alta; textos e iconos según el tipo | P1 | 🏋️ | A1 | 🧪 |
| A4 | App: envío de posición por distancia, «sigo aquí» cada 10 min, solo la última al volver la red | P1 | 🏋️ | — | 🧪 |
| A5 | App: lista primero y mapa si se pide; resolución normal; sin consultas repetidas | P1 | 🏋️ | — | 🧪 |
| A6 | App: perfil y licencia guardados en el teléfono; abrir sin red | P1 | 🏋️ | 2.3 | 🧪 |
| 2.4 | Admin: usuarios y licencias (ver, activar, desactivar, cambiar de teléfono, alargar) | P2 | 🏋️ | 2.1 | 🧪 |
| M1 | Prueba corta en el Redmi: dibujar el mapa de Cuba desde un archivo del teléfono (fluidez, memoria, espacio). Ver [11](11-mapa-de-cuba.md) | P1 | 🏋️ | — | 🧪 |
| M2 | Mapa de Cuba dentro del APK, claro y oscuro, sin internet; se quitan CARTO y su caché | P1 | 🏋️ | M1, A5 | 🧪 |
| M3 | Ciudad, barrio y calle desde el propio mapa; buscar destino por nombre → se hace en L1 y C2 (ola 2b). Nominatim sigue primero para la ciudad; sin red, el índice en 146 ciudades comprobadas. Los límites de municipios ya están (L3); para quitarlo falta casar sus nombres con los de la base ([12](12-mapa-y-dia-a-dia.md)). 30-12: quién ve a quién lo decide la distancia y no el nombre de la ciudad, 10 km que se cambian desde control ([03](03-datos.md)); migración `20261230200000`, sin aplicar en la nube. Buscar un conductor por nombre sigue siendo por ciudad | P1 | 🏋️ | M2 | 🔄 |
| M4 | Mapa más limpio (pedido el 22-12-2026): que los rótulos no se pisen ni sobren, que calles y sitios vayan saliendo al acercar, como en Google Maps, y que hospitales, terminales, farmacias y demás lleven su icono. Al abrir, sin acercar, ya se ve lo principal para orientarse (barrio, avenidas, hospital, terminal, parque): ni vacío ni amontonado. Tocar un sitio abre la tarjeta de punto. Sin red, sin copiar la marca de nadie y con la letra grande. Se enseña antes y después al usuario | P1 | 🏋️ | M2 | 🧪 Aprobado el 23-12-2026 |
| V1 | Comprobación, con corte de red y medida de datos | P1 | 🏋️ | A1–A6 | ⬜ |

## Ola 2 · Pedir y ofertar

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 3.1 | Tablas `solicitudes` (con tipo de transporte) y `ofertas`, RLS, caducidad de 30 min | P1 | 🪶 | A1 | 🧪 |
| 3.2 | `pedir_viaje` y `solicitudes_cercanas`, con identificador para reintentar sin duplicar | P1 | 🪶 | 3.1, A2 | 🧪 |
| 4.1 | Aceptar oferta en una transacción | P1 | 🪶 | 3.1 | 🧪 |
| 3.6 | Caducidad (`pg_cron` y al leer) | P2 | 🪶 | 3.1 | 🧪 |
| 3.3 | Pantalla de pedir (P06), destino escrito o en el mapa | P1 | 🏋️ | 3.2 | 🧪 |
| 3.4 | Conductor: solicitudes y enviar oferta (P10, P11) | P1 | 🏋️ | 3.2 | 🧪 |
| 3.5 | Ofertas en vivo solo con la pantalla delante (P07) | P1 | 🏋️ | 3.2 | 🧪 |
| V2 | Comprobación: pedido entero con dos cuentas | P1 | 🏋️ | todo lo anterior | ⬜ |

## Ola 2b · Mapa útil y día a día (idea del usuario, 22-12-2026)

Propuesta aprobada entera por el usuario el 22-12-2026, en este orden y **sin maqueta previa**: las pantallas se construyen
directamente con el estilo aprobado (`docs/diseno/README.md`) y la skill ui-ux-pro-max. Qué hace cada una, qué reutiliza y los
contratos: [12-mapa-y-dia-a-dia.md](12-mapa-y-dia-a-dia.md). Las livianas van primero y a la vez; las pesadas, por ramas.

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| L1 | Índice de lugares sacado del mapa (94 000 lugares, < 1 MB) y buscador sin internet: trigramas, letras que suenan igual y cercanía | P1 | 🪶 | M2 | 🧪 |
| L2 | Base: `solicitudes_cercanas` con recogida aproximada y destino, «Ya llegué», terminar y cancelar como cliente, «Mi día», rechazar solo las ofertas vistas | P1 | 🪶 | 3.1 | 🧪 |
| L3 | Buscador: arriba lo de **tu municipio**, después lo de tu provincia y luego el resto de Cuba, con el municipio y la provincia a la vista. Pedido del usuario, 23-12-2026. Los límites de municipios sirven también para M3 | P1 | 🏋️ | L1 | 🧪 |
| C0 | El mapa manda: ocupa toda la pantalla y la hoja se arrastra (recogida, media, completa). Pedido del usuario, 22-12-2026: «se tapa completo» | P1 | 🏋️ | M2 | 🧪 |
| C1 | Cliente: tocar el mapa → «Ir aquí», «Recogerme aquí», «Guardar» | P1 | 🏋️ | M2, L1 | 🧪 |
| C2 | Cliente: buscador «¿A dónde vas?» por nombre o por tipo de sitio | P1 | 🏋️ | L1 | 🧪 |
| C3 | Cliente: cercanos en mapa o lista, con tarjeta al tocar. El pedido sigue llegando a todos | P1 | 🏋️ | M2 | 🧪 |
| C4 | Cliente: Mis lugares (Casa, Trabajo, recientes) en el teléfono y volver a pedir en dos toques | P2 | 🏋️ | C1, C2 | 🧪 |
| C5 | Conductor: solicitudes en el mapa, con recogida, destino y cuánto se aleja | P1 | 🏋️ | L2 | 🧪 |
| C6 | Conductor: botón «Ya llegué», y aviso al cliente (con 4.2, P08) | P1 | 🏋️ | L2 | 🧪 |
| C7 | Conductor: Mi día, viajes y ganado por moneda | P2 | 🏋️ | L2 | 🧪 |
| C8 | Compartir el viaje por SMS o WhatsApp: conductor, chapa y destino | P2 | 🏋️ | 4.2 | 🧪 |
| C9 | Precio habitual según viajes parecidos, cuando haya suficientes | P3 | 🏋️ | viajes reales | ⬜ |
| C10 | Lugares de la gente: el usuario añade lo que falta con su nombre popular y se aprueba en Admin | P3 | 🏋️ | C2, 2.4 | ⬜ |
| V2b | Comprobación en el Redmi: buscar con faltas y sin red, tocar el mapa, viaje entero con «Ya llegué», datos gastados | P1 | 🏋️ | L1–C8 | ⬜ |

## Ola 2c · Conductores cerca, con y sin internet (idea del usuario, 22-12-2026)

Propuesta aprobada por el usuario el 22-12-2026. Reglas, decisiones, reutilización y contratos: [13-conductores-cerca.md](13-conductores-cerca.md).
D1 y D2 pueden ir ya; las pantallas empiezan cuando V2b dé por bueno el inicio nuevo, porque tocan lo mismo.

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| D1 | Base: ficha pública (la activa cada conductor), búsqueda por nombre, teléfono o chapa, conductor preferido en `pedir_viaje` y «Mis conductores» | P1 | 🪶 | L2 | 🧪 |
| D2 | Teléfono: guardar fichas y posiciones, edades de cada dato, distancia recalculada sin red y filtro por distancia y tipo | P1 | 🪶 | D1 | 🧪 |
| D3 | Conductor: activar su ficha pública, con lo que enseña y cómo lo encuentran | P1 | 🏋️ | D1 | 🧪 |
| D4 | Cliente: barra de distancia, tipos, «Sin conexión desde…», tarjeta con ficha; lista y mapa enlazados en los dos sentidos | P1 | 🏋️ | D2, C3 | 🧪 |
| D5 | Cliente: buscar conductores con faltas; teléfono y chapa, enteros | P1 | 🏋️ | D2, L1 | 🧪 |
| D6 | «Mis conductores»: guardar, Llamar y SMS también sin red, borrar | P1 | 🏋️ | D1 | 🧪 |
| D7 | Pedir a un conductor: lo ve 1 min antes que los demás, y el cliente ve la cuenta | P2 | 🏋️ | D1, D4 | 🧪 |
| D8 | Mapa: bajo cada conductor, cuándo se actualizó su ubicación («hace 2 min»); al tocarlo, su ficha. Pedido del usuario, 22-12-2026 | P1 | 🪶 | D4 | 🧪 |
| D9 | Viaje aceptado: el cliente ve venir a su conductor en el mapa, con la distancia y «hace 1 min». Solo ese cliente y solo hasta que acabe el viaje | P1 | 🏋️ | 4.2, B1 | 🧪 |
| D10 | Mapa de cercanos que se actualiza solo: cada minuto con el mapa delante, y se para a los 5 min sin tocar. Los iconos se deslizan a su nueva posición | P2 | 🏋️ | D4 | 🧪 |
| D11 | «Tú» se mueve en el mapa con el GPS mientras se mira, sin gastar datos | P2 | 🏋️ | D4 | 🧪 |
| D12 | Ficha: enseña teléfono y chapa, con un interruptor para cada uno en el perfil del conductor. Lo oculto ni se ve ni sirve para buscarle. Decisión del usuario, 22-12-2026 | P1 | 🏋️ | D3, D5 | 🧪 |
| D13 | Abrir como conductor disponible por debajo de 30 KB: viajes, «Mi día» y solicitudes dentro de `abrir_app` | P1 | 🪶 | D2 | 🧪 |
| D14 | Nombre con un solo apellido en la ficha pública (decidido el 23-12-2026). Servidor aplicado; la vista previa va con U2e | P1 | 🪶 | D12 | 🧪 |
| 2.5 | La licencia reconoce el teléfono al reinstalar (decidido el 23-12-2026), y los datos de la app no se copian a Google ni a otro teléfono | P1 | 🪶 | 2.2 | 🧪 |
| V2c | Comprobación en el Redmi: todo con red y en modo sin red, bytes al abrir (≤ 30 KB) y privacidad (nada de quien no activó su ficha) | P1 | 🏋️ | D1–D7 | ⬜ |

## Ola 2d · Ruta por las calles sin internet, optimizar y rediseño (ideas del usuario, aprobadas el 22-12-2026)

Reglas, topes y reparto: [14-rutas-y-optimizacion.md](14-rutas-y-optimizacion.md). Condición del usuario: cuidar lo que baja del
servidor, lo que se pinta en el mapa y el cálculo, **sin quitar funciones ya decididas**: se investiga cómo hacerlas más ligeras.

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| R1 | Archivo de calles de Cuba para la app, y el programa que lo genera | P1 | 🏋️ | M1 | 🧪 |
| R2 | Calcular el camino en el teléfono, en otro hilo: distancia, minutos, sentido de las calles | P1 | 🏋️ | R1 | 🧪 |
| R3 | Pintar el camino y ver el avance con el GPS; al desviarse, recalcular | P1 | 🏋️ | R2, D11 | 🧪 |
| R4 | Conductor: camino hasta el cliente y después hasta el destino | P1 | 🏋️ | R3, U2 | 🧪 |
| R5 | Cliente: camino hasta un lugar o un conductor, y el de quien viene a recogerle **Unida** (`feat/r5-inicio` y `feat/u2-viaje`): camino por calles en el inicio y en «Tu pedido». Falta verlo en el celular | P1 | 🏋️ | R3, D9, U2 | 🧪 |
| O1 | Medir y aligerar lo que baja, lo que se pinta y lo que se calcula, sin quitar funciones. Primera ronda en [14](14-rutas-y-optimizacion.md#primera-ronda-o1-22-12-2026); falta medir en el Redmi | P1 | 🏋️ | D1–D13 | 🧪 |
| O2 | Token de sesión más corto (gancho de Supabase Auth): unos 800 bytes menos por petición, calculado. **Activado el 30-12-2026**; las dos apps renovaron su sesión en el Samsung y una entrada nueva con Google fue bien (31-12). Ver [09](09-ahorro-de-datos.md#token-más-corto-o2-activo) | P1 | 🪶 | O1 | ✅ |
| U1 | Experiencia de usuario en todas las pantallas, tarea por tarea, en el lienzo. El mapa actual se queda como base; lengüetas solo donde ayuden. Pedido el 22-12-2026: tomar como referencia cómo se organiza y se usa Google Maps (no su marca) y que cada pantalla lleve todo lo de hoy y lo decidido en el plan. Lo aprueba el usuario antes de construir | P1 | 🏋️ | D1–D12 | ✅ Aprobado el 23-12-2026: inicio A (buscador arriba), elegir oferta A (de un toque), conductor B (el mapa primero) |
| U2 | Construir el rediseño aprobado. Las cinco partes, construidas y unidas; falta comprobarlas (V2d) | P1 | 🏋️ | U1 | 🧪 |
| U2a | Pedir, esperar y ofertas (`feat/u2-pedir`) | — | — | — | 🧪 |
| U2b | Inicio del cliente, buscador, lugares y sin internet (`feat/u2-inicio`) | — | — | — | 🧪 |
| U2c | Conductor: mapa primero, tu oferta, mi día y turno (`feat/u2-conductor`) | — | — | — | 🧪 |
| U2d | Los dos viajes, con la ruta dentro (R3, R4 y R5) (`feat/u2-viaje`) | — | — | — | 🧪 |
| U2e | Primera vez, perfil, licencia y conductores guardados (`feat/u2-perfil`) | — | — | — | 🧪 |
| V2d | Comprobación en el Redmi: ruta en modo avión, bytes, fluidez del mapa, memoria y batería | P1 | 🏋️ | R1–R5, O1, U2 | ⬜ |

## Ola 3 · Viaje, avisos y funcionar con la pantalla apagada

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 4.2 | Datos cruzados tras aceptar, llamar y SMS (P08) | P1 | 🏋️ | 4.1 | 🧪 |
| B1 | Conductor disponible en segundo plano o con la pantalla apagada: servicio con notificación fija y permisos de Android. Ver [09](09-ahorro-de-datos.md#en-segundo-plano-b1-y-b2) | P1 | 🏋️ | A4 | 🧪 |
| B2 | Sin internet, GPS y envíos en pausa; al volver, una lectura nueva y un solo envío (idea del usuario, 22-12-2026) | P1 | 🏋️ | B1 | 🧪 |
| 7.1 | Avisos con la app cerrada. **Decidido por el usuario (23-12-2026):** primero Firebase; la conexión propia (WebSocket) solo si de verdad no funciona en Cuba. Investigado: un artículo de dos ingenieros de XETID (revista *Tono* de ETECSA, 2024) dice que en Cuba no hay acceso a las principales plataformas de avisos y elige ntfy para Platel, EnZona y Ticket; no aclara si lo que falla es la consola o la llegada al teléfono. **Visto en el Samsung, en Cuba y sin VPN (23-12-2026):** por Wi-Fi el teléfono se registró en Firebase en 3 s, se suscribió al tema y mantiene abierta la conexión de avisos (`mtalk.google.com:5228`). Falta ver llegar un aviso y repetirlo con datos móviles: ese día había LTE sin internet, ni google.com respondía. App de prueba: rama `prueba/avisos-fcm`. **Prueba que decide, en Cuba, con datos móviles y sin VPN:** (1) qué apps cubanas instaladas usan Firebase y si el teléfono mantiene la conexión de avisos de Google; (2) un aviso real a una app de prueba, con la app cerrada; (3) si nuestro servidor puede enviarlo. Si (2) o (3) falla, plan B: avisos de la propia app, solo mientras el conductor está «Disponible» o el cliente tiene un pedido abierto, midiendo antes datos y batería **29-12-2026, Samsung, en Cuba, por Wi-Fi y sin VPN:** la «Prueba 1», enviada desde la consola, llegó con la app cerrada, 0,6 s después de salir de Firebase (la consola tardó 90 s en soltarla). **Firebase sirve por Wi-Fi.** Falta: con datos móviles, con la pantalla apagada un buen rato y desde nuestro servidor. Hasta entonces, el aviso de ayuda se queda como está (hasta 10 min con la app escondida), por decisión de Josué **30-12-2026, Samsung:** la «Prueba 2» se envió con el teléfono sin internet (la SIM de datos daba señal y dirección, pero no navegaba) y llegó con la app cerrada unos 10 s después de volver el Wi-Fi: **Firebase guarda el aviso y lo entrega al volver la red.** Con datos móviles sigue sin probar: hace falta una SIM que navegue **Corrección (30-12-2026):** el Wi-Fi de esas pruebas no sale por una red cubana: Cloudflare lo ve en Puerto Rico (Starlink). O sea, **falta probar Firebase por la red de ETECSA**, por datos o por Wi-Fi de Nauta. **Decidido por Josué:** Firebase se deja armado en la app, con interruptor en control; si no sirve en Cuba, se quita. La APK de pruebas lleva un registro de cada aviso: hora, retraso, si entró por datos o Wi-Fi, operador, país de salida y lugar; Josué prueba al cambiar de lugar y Claude lo revisa **30-12-2026, app de pruebas 1.1 (`500ba64`), Samsung con datos de ETECSA y sin VPN:** a las 12:47 los datos navegaron un momento y el teléfono abrió la conexión de avisos de Firebase: **ETECSA no la bloqueaba en ese momento.** La «Prueba 3», enviada a las 12:49 con la app cerrada, no llegó por datos en 2 min y medio, pero tampoco respondían nuestro servidor ni una web cubana; llegó 8 s después de volver el Wi-Fi. Falta ver llegar un aviso por datos en un sitio con cobertura estable. **Armado (30-12-2026), rama `feat/avisos-firebase`:** app, servidor y pruebas, apagado y sin desplegar ([cómo funciona, qué falta poner y cómo quitarlo](03-datos.md#avisos-con-la-app-cerrada-71)). Falta: registrar la app en Firebase, poner los secretos, aplicar la migración, desplegar la función y probar un aviso nuestro con la app cerrada, por ETECSA **30-12-2026, nube:** migración `20261230180000` aplicada, función `enviar-aviso` publicada (sin clave o con otra responde 401) y clave en Vault. App registrada y llave puesta: Google la acepta. Falta probarlo en un teléfono. **31-12-2026, por ETECSA:** Samsung en LTE, sin Wi-Fi ni VPN, app cerrada y pantalla encendida: 4 avisos de 4, en 0,8, 0,0, 5,4 y 0,8 s, el último tras unos 9 min sin avisos; se queda Firebase. Falta un aviso de un pedido real en nuestra app, con la pantalla apagada mucho rato y con poca cobertura | P1 | 🏋️ | 3.2 | 🔄 |
| 4.3 | Archivo de viajes (P09). «Mis conductores» se adelanta: D6 (ola 2c) | P2 | 🏋️ | 4.1 | 🧪 |
| 4.4 | Limpieza por plazos (`pg_cron`) | P3 | 🪶 | 3.1 | 🧪 |
| V3 | Comprobación: viaje completo, pantalla apagada y cortes de red | P1 | 🏋️ | todo lo anterior | ⬜ |

## Ola 4 · Antes de repartir (decidido el 23-12-2026)

Reglas, ajustes y contratos de las olas 4 a 6: [15-control-cobro-y-ayuda.md](15-control-cobro-y-ayuda.md). Objetivo del usuario:
**terminar lo antes posible**. Claude solo organiza y revisa; cada tarea la hace un subagente y se prueba en GitHub Actions.
~~**Se puede repartir gratis al cerrar la ola 5**~~ (desde el 27-12-2026, al cerrar la [ola 8](#ola-8--pago-domicilio-referidos-auxilio-negocios-actividades-y-niveles)); el cobro (ola 6) no la frena.

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| G1 | Base: ajustes, inicio del cobro, gratis hasta esa fecha, clientes sin caducidad y causa de la pausa | P1 | 🪶 | 4.3 | 🧪 |
| G2 | Base: una prueba por conductor, «Por revisar» y teléfonos ya usados | P1 | 🪶 | G1 | 🧪 |
| G3 | Base: contar las llamadas (`registrar_contactos`) | P1 | 🪶 | G1 | 🧪 |
| G4 | Base: versión mínima y última dentro de `abrir_app` | P1 | 🪶 | G1 | 🧪 |
| G9 | Base: correcciones de la revisión: versión según el teléfono de la licencia, tope por cliente en las llamadas, margen mínimo de 1 día, fecha con zona, mes ya decidido y limpieza del registro de tareas | P1 | 🪶 | G4 | 🧪 |
| G5 | App: contar «Llamar» y «SMS», también sin red | P1 | 🏋️ | G3 | 🧪 |
| G6 | App: sin cuenta atrás mientras es gratis; un mensaje y un botón por causa de pausa | P1 | 🏋️ | G1 | 🧪 |
| G7 | App: aviso de versión y actualización que baja **solo lo que cambió** (regla del usuario), reanudable y comprobada; pasarla a otro teléfono. Incluye el programa que prepara los parches al publicar. Ver [16](16-actualizar.md) | P1 | 🏋️ | G4 | 🧪 |
| T1 | Base: «Precio a acordar» en la oferta, tarifa orientativa en la ficha y permisos generales o por conductor | P2 | 🪶 | G4 | 🧪 |
| G10 | Bajar un mapa de Cuba nuevo aparte, sin la app. Hoy el mapa solo se renueva instalando una APK con mapa. Hace falta la primera vez que cambie el mapa, no para repartir | P3 | 🏋️ | G7 | ⬜ |
| T2 | App: elegir precio o «a acordar», aviso al cliente antes de aceptar, apuntar lo cobrado, y tarifa en la ficha con su interruptor | P2 | 🏋️ | T1 | 🧪 |
| G8 | Clave de firma definitiva y APK ligeras (antes 7.4). En cada versión, subir el número tras el «+» de `pubspec.yaml` y guardar siempre sus dos APK, con y sin mapa: sin ellas no hay parches. El usuario guarda la copia de la clave y añade la SHA-1 en Google Cloud. **Antes de repartir:** decir desde qué versión de la app vale cada función nueva (`desde_version`): auxilio, referidos, negocios, actividades y niveles aún no la tienen y no se pueden encender desde control. **Antes de repartir**: cambiarla después obliga a desinstalar. **27-12-2026:** también antes de encender los referidos, porque al cambiar la firma cambia el identificador del teléfono; y la ola 8 usa el número de versión para saber qué funciones entiende cada app **29-12-2026, decidido por Josué:** la copia de la clave va a su Drive, cifrada con contraseña; la sube Josué y guarda la contraseña fuera de Drive | P1 | 🏋️ | usuario | ⬜ |
| H1 | Pieza común de la ayuda «?» y sus pasos como datos | P2 | 🏋️ | — | 🧪 |
| H2 | Ayuda en todas las pantallas del cliente y del conductor; recorrido la primera vez | P2 | 🏋️ | H1, G6 | 🧪 |
| V4 | Comprobación en Actions y en el teléfono | P1 | 🏋️ | todo lo anterior | ⬜ |

## Ola 5 · App de control → **primera entrega gratuita**

Repositorio privado `soliciviajemoto-supervision`, en Flutter. Va **a la vez** que la ola 4. Sustituye a 5.1–5.4 en Angular.

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| S1 | Proyecto base: tema, rutas, Actions, icono del escudo, entrar con Google solo con rol `admin` | P1 | 🏋️ | — | 🧪 |
| S2 | Base: resumen, conductores con filtros y por páginas, ficha con su actividad | P1 | 🪶 | G3 | 🧪 |
| S3 | Base: quién no la usa y desactivar en bloque, con deshacer (ya ensayado) | P2 | 🪶 | G1 | 🧪 |
| S4 | Resumen, Conductores y ficha; activar, pausar, alargar y cambiar de teléfono | P1 | 🏋️ | S1, S2 | 🧪 |
| S5 | Por revisar y Ajustes, con «Inicio del cobro» y versiones | P1 | 🏋️ | S1, G1, G2, G4 | 🧪 |
| S7 | Interruptores del precio del conductor: para todos en Ajustes y para uno en su ficha | P2 | 🏋️ | T1, S4, S5 | 🧪 |
| S6 | Quién no la usa: vista previa, desactivar y deshacer | P2 | 🏋️ | S3, S4 | 🧪 |
| V5 | Comprobación en Actions y en el teléfono | P1 | 🏋️ | todo lo anterior | ⬜ |

## Ola 6 · Cobrar

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| P1 | Base: tarifas, a quién se aplican, pagos esperados y mínimos | P2 | 🪶 | G1, G3 | 🧪 |
| P2 | Base: contrastar el SMS con el pago esperado, confirmar y modo automático | P2 | 🪶 | P1 | 🧪 |
| P3 | Control: tarifas; filtrar, seleccionar, ver a quién afecta y deshacer | P2 | 🏋️ | P1, S4 | 🧪 |
| P4 | Control: leer los SMS de `PAGOxMOVIL`, pagos por confirmar, efectivo y a mano | P2 | 🏋️ | P2, S4 | 🧪 |
| P5 | App: «Pagar mi plan», copiar la tarjeta, abrir Transfermóvil, pegar el SMS y WhatsApp. **27-12-2026:** cambia con el grupo B (ola 8): confirmar con un solo SMS pasa a ser obligatorio, aunque llegue tarde; se añade pagar por código, y «Ya pagué» entra en una lista de espera mientras el conductor trabaja. Pegar el SMS queda para `confirmacion_sms` = `recomendada` | P2 | 🏋️ | P2, G6 | 🧪 |
| P6 | Avisos antes de vencer y días de margen | P2 | 🏋️ | P1, G6 | 🧪 |
| P7 | Comprobar el número por SMS, apagado hasta que el usuario lo active | P3 | 🏋️ | P4 | 🧪 |
| V6 | Comprobación con una transferencia real pequeña entre dos personas | P2 | 🏋️ | P1–P6 | ⬜ |

## Ola 7 · Cierre

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| H3 | Ayuda «?» en la app de control | P2 | 🏋️ | H1, S6, P4 | 🧪 |
| H4 | Dos guías en PDF para personas no técnicas (viajes, con cliente y conductor, y control; pedido de Josué, 31-12-2026), por un subagente, con lo que hay que tocar marcado en cada foto, con capturas reales y datos inventados. **27-12-2026:** esperan a los grupos de la ola 8 que vayan en la primera entrega, para no repetir capturas; cada grupo posterior añade su capítulo | P2 | 🏋️ | H2, H3, V6, V8B, V8C, V8D, V8J | 🔄 |
| Z2 | **Recordar al usuario** ver lo de Firebase y los avisos (7.1, ola 3) cuando todo lo demás esté terminado. Lo pidió el 23-12-2026. **27-12-2026:** se adelanta a antes del grupo E (ola 8): con la app cerrada, el auxilio depende de estos avisos | P2 | 🪶 | V8D | ⬜ |
| Z1 | Publicar en Apklis Antes: `USE_EXACT_ALARM` (actividades, «Avisarme antes») está restringido en Google Play; no afecta a GitHub ni a Apklis | P3 | 🪶 | G8, registro del usuario | ⏸️ |

## Ola 8 · Pago, domicilio, referidos, auxilio, negocios, actividades y niveles

Propuesta del usuario y su socio, 27-12-2026. Recorridos, reglas, ajustes y contratos: [17-ola-8.md](17-ola-8.md). **Aprobadas las pantallas el 28-12-2026: se programa.** También las del pago.

**Todo lleva prueba (usuario, 28-12-2026):** cada tarea, también las de base y de control, dice cómo se prueba en un celular. Acabada en el código y con sus
pruebas automáticas en verde queda en 🧪; solo pasa a ✅ después de probarla en un celular real.
**Decidido por el usuario (27-12-2026): todo va en la primera entrega.** La app se reparte al cerrar esta ola, no al cerrar la 5. Las prioridades de los grupos F a H marcan el orden, no que sobren.
Cada función sale apagada y se enciende desde control. Cada tarea de app lleva dentro su ayuda «?» y sus pruebas al 200 % de letra.

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8.0 | **El usuario aprueba las pantallas** (37 ids del encargo) y contestan lo que queda por decidir en [17](17-ola-8.md) . **27-12-2026: el usuario aprueba las pantallas de control (segunda pasada).** **28-12-2026: la app de viajes le parece bastante bien; pide ampliar Negocios con productos y servicios** (NE5 y NE6). **El mismo día aprueba el diseño de la app de viajes, con esas pantallas.** **Dice también que no hace falta el visto bueno de su socio:** **ve los recorridos arreglados, aprueba los iconos y ayudas y da el sí para programar.** Falta que vea las del pago, rehechas para cuando se interrumpe. **Aprobadas también las del pago (28-12-2026)** | P1 | 🪶 | Pantallas dibujadas | ✅ |
| 8.0b | **28-12-2026: láminas corregidas en las dos apps.** Marca de «oculto» hecha y app de viajes unida; falta control. Corregir las láminas con lo que se apruebe: en control, al revisar un negocio, volver a enseñar el teléfono y si hace domicilios; mismo importe de ejemplo en las dos apps; [valores iniciales](17-ola-8.md#valores-iniciales-los-que-mandan) y el interruptor de domicilios en Perfil. Unir después las dos ramas `diseno/ola-8` | P1 | 🪶 | 8.0 | ⬜ |

### Grupo A · Funciones y ajustes

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8A0a | App: pieza común de lista que carga solo lo que se ve y por páginas ([regla 8](17-ola-8.md#reglas-comunes)), con su prueba de 1 000 filas. Pasar a ella las que ya existen y pueden crecer: archivo, Mis conductores, Mi día, buscar conductor, buscar lugar, Mis lugares y ofertas. **Hecha y en verde (28-12-2026):** `lib/core/ui/lista_por_partes.dart`; `test/listas_vigiladas_test.dart` avisa si aparece una lista nueva sin ella. En el celular: más de 10 viajes pasados, que lleguen solos y «Reintentar» sin red; Mis conductores, quitar y deshacer; buscar conductor y lugar con letra grande. **Visto en el Redmi:** 13 viajes que llegan solos, posición, buscadores y Mis lugares; 1,4 % de cuadros lentos. Falta quitar y «Deshacer», y «Reintentar» sin red | P2 | 🏋️ | etapa 1 | 🧪 |
| 8A0c | Lo que queda de la regla 8, corto hoy: solicitudes del conductor y lista de «cerca» (hasta 30, dentro de la hoja del mapa: toca `mapa_con_hoja.dart`), y en la base páginas de 20 en `mis_viajes` y por partes en `mis_conductores` (hoy hasta 100 de una vez). En control, la base da de una vez o con tope fijo `control_tarifas`, `pago_para_control`, `control_bajas`, `control_asignaciones`, `control_ficha`, `control_ajustes` y `control_funciones`; y `control_por_revisar` pide de 30 en 30 | P3 | 🏋️ | 8A0a, 8A2 | 🧪 |
| 8A0b | Control: la misma pieza. Hoy `core/ui/pantalla.dart` construye todas las filas; pasar Conductores, Pagos, Por revisar e historial. **Hecha y en verde (28-12-2026)**, con la hora «4:12 p. m.». En el celular: Conductores, Pagos, Por revisar y Quién no la usa hasta el final y sin red; volver de una ficha; el «?» en listas largas | P2 | 🏋️ | 8.0 | 🧪 |
| 8A1 | Base: funciones, campos con límites, historial, `control_funciones` y `control_cambiar_funcion`. **Hecha y aplicada en la nube (28-12-2026);** prueba 35 en verde también allí. Sin `desde_version` una función no se puede encender: cada grupo la pone en su migración, con su `privado.en_marcha_<clave>()`. Se ve en el celular con 8A4 | P2 | 🪶 | 8.0 | 🧪 |
| 8A2 | Base: `funciones` y `novedades` en `abrir_app`, solo si cambió, y `funcion_vale` según la versión de la app. **Hecha y en verde (28-12-2026).** Una app ya instalada recibe lo mismo byte por byte. **Aplicada en la nube:** 10, 13, 21, 34, 35 y 36 en verde allí | P2 | 🪶 | 8A1 | 🧪 |
| 8A3 | App: leer, guardar y aplicar las funciones; novedades; iconos con clave y «Otros». **Hecha y en verde (28-12-2026).** `funcionesProvider`; en el celular: el inicio igual que antes, y con una novedad de prueba, la tira y «Entendido» con letra grande. **Visto en el Redmi (28-12):** el inicio como cliente igual que antes. Falta como conductor y la novedad | P2 | 🏋️ | 8A2 | 🧪 |
| 8A4 | Control: CF1 y CF2, con el formulario que se dibuja con lo que dice el servidor. **Hecha y en verde (28-12-2026),** en Más → Funciones. En el celular: cambiar un número, una lista y unas fichas con el teclado abierto, deshacer, historial, sin red y letra grande. Encender se prueba en V8A | P2 | 🏋️ | 8A1 | 🧪 |
| V8A | Comprobación: encender, apagar con algo en marcha, límites, app vieja igual byte por byte y bytes al abrir | P2 | 🏋️ | 8A1–8A4 | ⬜ |

### Grupo B · Pago

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8B1 | Adelantada a la 8.0 por el usuario. **27-12-2026: leer un solo SMS de PAGOxMOVIL funciona** con consultas de saldo. **28-12-2026: con una transferencia real también, en quien paga y en quien cobra, y los dos traen el número de transacción.** **Las últimas operaciones también contestan por SMS, con el número entero.** Quien cobra lo recibe igual sin la casilla, pero sin teléfono (tardó 31 min). Faltan: por código y sin datos. **Prueba que decide**, en el teléfono y con una transferencia real: los ocho puntos de [17](17-ola-8.md#leer-un-solo-sms-qué-dice-google). Si falla, `obligatoria` no se enciende y decide el usuario | P2 | 🏋️ | usuario | 🔄 |
| 8B6 | Base: varias tarjetas de cobro con su teléfono, gracia de la retirada y aviso a los demás administradores. La de hoy pasa a ser la primera. **Hecha y aplicada en la nube (28-12-2026):** `control_tarjetas`, `control_guardar_tarjeta`, `control_ordenar_tarjetas`; 16 pruebas en verde allí. En el celular: que «Datos para cobrar» de control siga igual | P2 | 🪶 | 8A2 | 🧪 |
| 8B2 | Base: ajustes del pago y **lista de espera**: avisos con id, estados, una espera por pago y `situacion_licencia` que deja trabajar mientras tanto. **Hecha y aplicada en la nube (28-12-2026), con las 38 pruebas en verde allí.** Un aviso solo deja trabajar por la deuda de la que habla; los que sobran salen con `de_mas`. `XX` en el código de entrar son las dos cifras del banco | P2 | 🪶 | 8B6 | 🧪 |
| 8B7 | Base: repaso completo por teléfono de cobro; las horas no se cumplen sin él; el margen de fechas cuenta desde el aviso. **Hecha y aplicada en la nube (28-12-2026), con las 39 pruebas en verde allí.** Hasta que control mande el repaso (8B11), las horas se cumplen igual, pero dice que nadie leyó los SMS | P2 | 🪶 | 8B2 | 🧪 |
| 8B8 | Base: contactos de ayuda, y días por avería a muchos con vista previa y deshacer. **Hecha y aplicada en la nube (28-12-2026).** El WhatsApp de cobro pasa a ser el primer contacto y las apps de antes lo ven igual. Aún sin pantallas (8B10 y 8B13). En el celular: que «Datos de cobro» abra y deje cambiar el WhatsApp | P2 | 🪶 | 8B2 | 🧪 |
| 8B3 | App: esperar el SMS (Kotlin) y PA3, con el «no», el tiempo agotado y sin servicios de Google. **Hecha y en verde (28-12-2026).** La parte de Android no tiene pruebas automáticas: **decide el teléfono**, con una cuenta a la que le toque pagar: permitir, no permitir, con la app detrás, quitada de recientes (sobre todo en el Redmi), un SMS de saldo mientras espera, y más de 5 minutos | P2 | 🏋️ | 8B1, 8B2 | 🧪 |
| 8B4 | App: PA1, PA2 y PA4: códigos en el marcador, QR y «No encuentro mi número». **Primera parte unida (28-12-2026):** avisar y mirar cada pago con su id. **Pantallas hechas y unidas (28-12-2026), con Actions en verde.** El QR pasa a 8B10. En el celular, con una cuenta a la que le toque pagar: copiar los tres datos, volver de Transfermóvil sin pagar, cerrar la app a mitad, que el marcador lleve el «#» final sin llamar, modo avión, letra grande, y con una transferencia real el SMS y las últimas operaciones | P2 | 🏋️ | 8B1, 8B2, 8A3 | 🧪 |
| 8B9 | App: aviso guardado sin red que sale solo, PA5 y PA6, recordatorio de buscar el número y aviso al salir de la cuenta. **Hecha y unida (28-12-2026), con Actions en verde.** Un recordatorio por pago, nunca de 9 de la noche a 9 de la mañana. Con la app cerrada del todo el aviso no sale hasta abrirla. En el celular: «No sé» con red y sin ella, que llegue el recordatorio con la app cerrada (sobre todo en el Redmi), avisar en modo avión y que salga solo al volver la red, salir de la cuenta y entrar con otra, y «Mis pagos» | P2 | 🏋️ | 8B7, 8B4 | 🧪 |
| 8B10 | App: PA7, y la tarjeta guardada con «vista hace…», y el QR. **Hecha y unida (28-12-2026), con Actions en verde.** ETECSA no documenta el formato del QR: **si Transfermóvil no lo lee, se quita.** En el celular: escanear el QR con Transfermóvil desde otro teléfono y salir sin pagar, abrir cada canal de ayuda sin que se envíe nada, la tarjeta «vista hace…» en modo avión, y entrar con otra cuenta | P2 | 🏋️ | 8B8, 8B4 | 🧪 |
| 8B5 | Control: CP1, y bancos y códigos en Cobro. **Hecha y unida (28-12-2026), con Actions en verde.** Falta verla en un teléfono **Samsung, 29/30-12-2026:** visto en la app de control, bien | P2 | 🏋️ | 8B2, 8A4 | ✅ |
| 8B11 | Control: CP2, avisar del repaso, «Leer desde» una fecha y aviso de horas sin leer. **Hecha y unida (28-12-2026), con Actions en verde.** Un SMS que no se entendió deja ese rato «sin leer», nunca «no aparece». En el celular: elegir qué teléfono es cada SIM, «Leer ahora», «Leer desde una fecha» sin repetidos, en modo avión, y con la hora cambiada. La parte de Android no tiene pruebas automáticas **Samsung, 29/30-12-2026:** no se pudo ver | P2 | 🏋️ | 8B7, 8B5 | 🧪 |
| 8B12 | Control: CP3, escribiendo el número dos veces. Enseña también las novedades (`mis_novedades`), que hoy control no lee. **Hecha y en verde (28-12-2026).** «Cobrar en esta tarjeta» retira la anterior; para dejarla de reserva, las flechas. En el celular: que la segunda casilla no deje pegar, letra grande, sin red, y la tira al cambiarla otro administrador **Samsung, 29/30-12-2026:** visto en la app de control, bien | P2 | 🏋️ | 8B6, 8A4 | 🧪 |
| 8B13 | Control: CP4 y CP5, ya con el diseño nuevo de control. **Hecha y unida (29-12-2026).** En el celular: «Probar» con los cuatro canales sin mandar ni llamar, letra grande en la vista previa y al elegir varios, y cortar internet justo al dar los días **Samsung, 29/30-12-2026:** visto solo en parte | P2 | 🏋️ | 8B8, 8A4, 8J1 | 🧪 |
| 8B14 | App: tiempo sin red medido con el contador interno de Android además de la hora, y su mensaje. **Hecho y en verde.** Si la hora no cuadra se sigue trabajando y se pregunta al servidor cada 5 min. En el celular, sin red: cambiar la hora adelante y atrás, y reiniciar; sigue trabajando, y al volver la red todo normal. Queda para el pago la lámina de la hora con «Abrir los ajustes». **Visto en el Redmi:** atrasada 3 horas y 400 días sigue funcionando, también al reabrir. **Al devolver la fecha, Mis viajes entra bien** | P2 | 🪶 | 8.0 | ✅ |
| 8B15 | App: **diario del pago**: escribir y comprobar cada paso antes de darlo; no se pierde al salir, con la memoria llena ni al actualizar. Va antes que 8B3. **Hecha y en verde (28-12-2026).** `pagoGuardadoProvider`; falta mandar el id cuando esté 8B2. En el celular, con una cuenta a la que le toque pagar: forzar el cierre a mitad, salir y entrar, avisar sin red y actualizar con un pago a medias | P2 | 🏋️ | 8.0 | 🧪 |
| 8B16 | App y base: «Mi pago» también en «Tu cuenta está en otro teléfono». **Hecha, unida y aplicada (29-12-2026).** Falta verla con dos teléfonos | P2 | 🏋️ | 8B2, 8B4 | 🧪 |
| 8B17 | Base: cruce del SMS de quien cobra con el número del conductor, y ajuste `pago_a_mano`. Además, `mi_pago` manda `tarjeta_gracia_dias`: hoy la app usa 7 días fijos. **Hecha y aplicada en la nube (29-12-2026), 43 de 43 pruebas.** En el celular: «Tu pago» con internet y sin él, y el texto de `pago_a_mano` en control. Control ya pinta «Puede ser de…» (con 8J8) **Samsung, 29/30-12-2026:** la parte de control, bien; falta «Tu pago» con internet y sin él | P2 | 🪶 | 8B2 | 🧪 |
| 8B18 | Control: leer y enviar con la app cerrada. Hecho en `f24fd76`; falta verlo en el celular con un SMS real de Transfermóvil | P3 | 🏋️ | 8B11 | 🧪 |
| V8B | Comprobación con una transferencia real: permitir, negar, tarde, sin datos y viaje en marcha al cumplirse las horas. Además: teléfono de cobro apagado más horas que el tope, pago cortado a mitad, dos pagos, tarjeta cambiada, control reinstalado y app vieja. Se hace junto a V6 | P2 | 🏋️ | 8B1–8B13 | ⬜ |

### Grupo C · Domicilio

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8C1 | Base: pedir un domicilio, verlo y ofertar, aceptar o no domicilios, y apps viejas sin ellos. **Hecha y aplicada en la nube (29-12-2026), 44 de 44 pruebas**; apagada y sin poder encenderse hasta la 8C2. En el celular: que la app instalada siga pidiendo y ofertando igual | P2 | 🪶 | 8A2 | 🧪 |
| 8C2 | Base: recogido, entregar con y sin código, por aclarar, archivo y borrado de los datos de quien recibe. **Hecha y en la nube (29-12-2026)** | P2 | 🪶 | 8C1 | 🧪 |
| 8C3 | App: DO1, y mandar el código. **Hecha y unida (29-12-2026).** En el celular, con uno de prueba: las fichas de lado y el teclado en el paso 2, qué calle sale en «se entrega por…», que SMS y WhatsApp abran con el número y el texto, y cortar la red al mandar, cerrar y volver. Falta: con letra al 200 % en una pantalla de 640 de alto, la de ofertas se desborda **Samsung, 30-12-2026:** domicilio de punta a punta como cliente, bien; falta cortar la red al mandar | P2 | 🏋️ | 8C1, 8A3 | 🧪 |
| 8C4 | App: DO2 en la lista, el mapa y «Tu oferta»; interruptor del perfil. **Hecha y unida (29-12-2026).** En el celular: con domicilio apagado, que lista, mapa y ofertas sigan igual y que pasar del mapa a la lista quede en la misma solicitud; con uno de prueba, leerlo en el mapa y en «Tu oferta», y el interruptor con y sin internet | P2 | 🏋️ | 8C1, 8A3 | 🧪 |
| 8C5 | App: DO3 y DO4 de los dos, con la entrega sin red; archivo y «Mi día». **Falta ver en el celular:** en modo avión, recoger, entregar, cerrar la app, abrirla y volver a poner internet; tres códigos malos seguidos; el teclado del código con letra grande; que a quien manda le cambie la pantalla sola al recoger y al entregar | P2 | 🏋️ | 8C2, 8C3, 8C4 | 🧪 |
| 8C6 | Control: CD1. **Hecha y unida (29-12-2026):** Funciones → Domicilio → «Entregas por aclarar». En el celular: verla con letra grande y aclarar una de prueba. Falta: cuántas hay, si `control_resumen` lo manda **Samsung, 29/30-12-2026:** visto solo en parte | P2 | 🏋️ | 8C2, 8A4 | 🧪 |
| V8C | Comprobación con dos cuentas: entrega en modo avión, sin código, función apagada a mitad y borrado a los días puestos | P2 | 🏋️ | 8C1–8C6 | ⬜ |

### Grupo D · Referidos

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8D1 | Base: código, apuntarse, contar viajes, estados y Por revisar. En la nube, apagada: no encenderla hasta que esté instalada la app de control con 8D4 | P2 | 🪶 | 8A2 | 🧪 |
| 8D2 | Base: premios guardados mientras es gratis, días y descuento en lo que debe, y deshacer. En la nube, apagada; se ve en el celular con 8D5 y 8D6 | P2 | 🪶 | 8D1, 8B2 | 🧪 |
| 8D3 | App: RE1 y RE2. «Premio ganado» y la segunda meta esperan a la 8D2. **Falta ver en el celular:** que «Mandar por WhatsApp» deje elegir a quién; que «¿Te invitó alguien?» salga al registrarse, después de la ubicación; las dos en claro y oscuro con letra grande | P2 | 🏋️ | 8D1, 8A3 | 🧪 |
| 8D4 | Control: CF3 y el tipo nuevo en Por revisar. Unida; los premios, el buscador y «Cerca del premio» de la lámina esperan a la 8D2. **Falta ver en el celular:** Funciones → Invitar, anular uno, decidir un dudoso, y las dos con letra grande **Samsung, 29/30-12-2026:** no se pudo ver | P2 | 🏋️ | 8D2, 8A4 | 🧪 |
| 8D5 | App: el premio ganado, la segunda meta con su descuento y el importe rebajado en «Mi pago». Unida. **Falta ver en el celular:** Invitar con un premio en cada estado, la fila de Perfil, y «Tu pago» con descuento, con red y sin ella y con letra grande | P2 | 🏋️ | 8D2, 8D3 | 🧪 |
| 8D6 | Control: los premios de cada uno, quitar uno con motivo, y el descuento en Pagos, la ficha y Tarifas. Unida. **Falta ver en el celular:** Invitar → Quién invitó a quién → uno con premio → Sus premios → Quitar; su ficha y su historial; y un pago con descuento | P2 | 🏋️ | 8D2, 8D4 | 🧪 |
| 8D7 | Base: quien ya ganó el descuento por invitar lo conserva si se apaga «Invitar» (decidido por Josué el 29-12-2026) | P2 | 🪶 | 8D2 | ✅ |
| 8D8 | Base y control: «Cerca del premio», a quien le faltan 2 invitados o menos (decidido el 29-12-2026). Los clientes también invitan. Hecha y unida. **Falta ver en el celular:** la lista en Invitar, con letra grande | P3 | 🪶 | 8D2, 8D6 | 🧪 |
| V8D | Comprobación: del código al premio, gratis y cobrando, cambio de meta a mitad y borrar una cuenta | P2 | 🏋️ | 8D1–8D4 | ⬜ |

### Grupo E · Auxilio

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8E1 | Base: pedir, avisar a los de cerca, «Voy» (gana uno), cerrar, caducar y limpieza; aviso dentro de `enviar_posicion`. En la nube, apagada; se ve en el celular con 8E2 y 8E3 | P2 | 🪶 | 8A2 | 🧪 |
| 8E2 | App: AU1 y AU3, con los números de emergencia sin red. Unida. «¿Le pagas?» viene en «Sí, pago» (decidido el 29-12-2026). **Falta ver en el celular:** el botón en el mapa y en la hoja; en modo avión, pedir, el SMS y el marcador con el 104, y volver la red; cerrar la app y abrirla; con dos teléfonos, «Voy», «No puedo ir», cancelar y las gracias **Samsung, 30-12-2026:** pedir ayuda, «Voy», llegar y las gracias, bien; falta sin red y cerrar la app a mitad | P2 | 🏋️ | 8E1, 8A3 | 🧪 |
| 8E3 | App: AU2, «Quiero ayudar» y su notificación con la pantalla apagada. Unida. **Falta ver en dos celulares:** con la pantalla apagada, que suene una vez a quien está cerca y al tocarla se abra; que quien pide reciba «va», «ya llegó» y «ya no puede ir»; ir a ayudar sin estar disponible y que lo vean venir; y que no estorbe a una solicitud de viaje. Con la pantalla apagada y parado, el aviso puede tardar hasta 10 min | P2 | 🏋️ | 8E1, 8A3 | 🧪 |
| 8E4 | Control: CX1. Unida. De la lámina no están lo que el servidor no da: calle y km, «Quedan 35» y las pestañas «Ahora / Terminados hoy» (sale todo en una lista, lo más nuevo primero). **Falta ver en el celular:** Funciones → Ayuda entre conductores, y llamar, WhatsApp y la ficha desde una ayuda **Samsung, 29/30-12-2026:** no se pudo ver | P3 | 🏋️ | 8E1, 8A4 | 🧪 |
| 8E5 | Base y control: en «Ayudas de hoy», primero quien sigue solo, y una línea en Inicio a los 10 min sin que nadie vaya: visible y sin molestar. Diseño aprobado (CX2): si es una sola persona, la fila abre directo su ayuda; si son varias, la lista. Hecha y unida. **Falta ver en el celular:** la fila roja con letra grande, en claro y oscuro, y «Llamar a…» | P2 | 🪶 | 8E1, 8E4 | 🧪 |
| V8E | Comprobación con dos teléfonos: pantalla apagada, dos «Voy» a la vez, sin red y cuánto tarda el aviso. Con la app cerrada, solo si la 7.1 está hecha | P2 | 🏋️ | 8E1–8E4 | ⬜ |

### Grupo F · Negocios

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8F1 | Base: categorías, ficha, estados, revisión y «papeles vistos». Hecha en `feat/negocios-base`. Decidido el 29-12-2026: teléfono, WhatsApp y descripción de uno publicado se ven al momento **Aplicada en la nube (29-12-2026), apagada.** | P3 | 🪶 | 8A2 | 🧪 |
| 8F2 | Base: buscar por páginas, productos con fecha, visitas y llamadas, denuncias, vencer, limpieza, y que cuente como referido. Y que el dueño pueda borrar su negocio, confirmando antes (decidido el 29-12-2026). Hecha en `feat/negocios-buscar` **Aplicada en la nube (29-12-2026), apagada.** | P3 | 🪶 | 8F1, 8D1 | 🧪 |
| 8F3 | App: NE1 y NE2, y «Pedir domicilio» desde la ficha. **Hecha y unida (29-12-2026)**, con «Pedir domicilio» como botón propio en el inicio, «Más servicios» que abre Negocios, y el Perfil del conductor con lo que quiere recibir e Invitar arriba. En el celular: cuánto mapa queda, también con letra grande **Samsung, 30-12-2026:** lista y ficha con letra al 200 %, bien | P3 | 🏋️ | 8F2, 8A3, 8C3 | 🧪 |
| 8F4 | App: NE3 con borrador, y NE4. **Hecha y unida (29-12-2026)**, con las ofertas. En el celular: los 4 pasos con teclado, cerrar la app a mitad, mandar con mala conexión, el mapa y los calendarios **Samsung, 30-12-2026:** alta, sin red, borrador tras cerrar, rechazo, corrección y publicación, bien; falta repetir los arreglos menores de esa ronda | P3 | 🏋️ | 8F2, 8A3 | 🧪 |
| 8F5 | Base y app: foto opcional, ligera y borrada con el negocio | P3 | 🏋️ | 8F4 | 🧪 |
| 8F6 | Control: CN1, CN2 y CN3 **Unida (29-12-2026).** Falta verla en el celular **Samsung, 30-12-2026:** rechazar y publicar, bien; falta ver las categorías | P3 | 🏋️ | 8F2, 8A4 | 🧪 |
| 8F7 | Base: tarifa de negocio y poder deber dos cosas a la vez (plan y negocio) | P3 | 🪶 | 8F2, 8D2, V6 | ⬜ |
| 8F8 | App y control: pagar y cobrar el negocio. `neg_cobro` no se enciende antes | P3 | 🏋️ | 8F7, V8B | ⬜ |
| 8F9 | Base: [productos y servicios](17-ola-8.md#lo-que-vende-y-los-servicios-que-ofrece-ne5-y-ne6): clase, sección, unidad, «Hay», por páginas, buscar por producto y ocultar uno. También las ofertas de la ficha («Poner una oferta»), que estaban dibujadas sin tarea **Aplicada en la nube (29-12-2026), apagada.** | P3 | 🪶 | 8F2 | 🧪 |
| 8F10 | App: NE5, el producto en la fila de NE1, «Ver todo» en NE2, y marcar uno o varios artículos para preguntar o pedir a domicilio, sin cobro. **Hecha y unida (29-12-2026).** En el celular: el mensaje entero con 20 artículos, volver de WhatsApp y pedir a domicilio con la lista | P3 | 🏋️ | 8F3, 8F9, 8A0a | 🧪 |
| 8F11 | App: NE6, añadir y cambiar artículos, «Hay» de un toque y cambios guardados sin red. **Hecha y unida (29-12-2026).** En el celular: sin datos, tocar «No hay», cambiar un precio, cerrar, abrir y volver a poner datos; «Deshacer»; más de 30 artículos **Samsung, 30-12-2026:** «No hay» y un precio sin internet llegan solos al volver; faltan «Deshacer» y más de 30 artículos | P3 | 🏋️ | 8F4, 8F9, 8A0a | 🧪 |
| 8F12 | Control: ver el catálogo en CN2 y ocultar un artículo con su motivo. **Hecha y unida (29-12-2026).** En el celular: ocultar, deshacer, quitar una oferta y llegar desde una denuncia **Samsung, 30-12-2026:** ocultar un artículo y enseñarlo, bien; faltan quitar una oferta y llegar desde una denuncia | P3 | 🪶 | 8F6, 8F9, 8A0b | 🧪 |
| 8F13 | App: botón al WhatsApp de ayuda en un negocio rechazado | P3 | 🪶 | 8F4 | 🧪 |
| V8F | Comprobación: alta, rechazo, publicación, precio viejo, vencimiento, categoría nueva sin cambiar la app, negocio con 300 artículos, agotar uno sin red, mandar una lista de varios y bytes por página. 8F7 y 8F8 no la frenan: se comprueban aparte | P3 | 🏋️ | 8F1–8F6, 8F9–8F12 | ⬜ |

### Grupo G · Actividades

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8G1 | Base: actividades, repetición semanal, propuestas y limpieza | P3 | 🪶 | 8A2 | 🧪 |
| 8G2 | App: AC1, AC2, proponer, capa del mapa y «Avisarme antes». **Hecha y unida (29-12-2026).** En el celular: que el aviso salga una sola vez y a su hora con la app cerrada, tras reiniciar y tras cambiar la hora; que el del pago siga igual; proponer sin datos; y el mapa fluido con la capa **Samsung, 30-12-2026:** publicar, ver y proponer sin datos, bien; «Avisarme antes» sonó 8 min tarde. Arreglado (`b761a71`), falta repetirlo | P3 | 🏋️ | 8G1, 8A3 | 🧪 |
| 8G3 | Control: CA1. Hecha **Samsung, 30-12-2026:** publicar una propuesta, crear una y no publicar con motivo, bien; falta quitar | P3 | 🏋️ | 8G1, 8A4 | 🧪 |
| V8G | Comprobación: aviso sin red y con la app cerrada, repetir, borrar sola, y mapa sin gasto con la capa apagada | P3 | 🏋️ | 8G1–8G3 | ⬜ |

### Grupo H · Niveles

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8H1 | Base: contador de viajes propio, subir, bajar avisando, km de más, descuento e insignia. **Hecha y aplicada (29-12-2026)**, apagada | P3 | 🪶 | 8D2, 8C2 | 🧪 |
| 8H2 | App: NI1, aviso de subida e insignia en la ficha y la oferta. **Hecha y unida (29-12-2026).** En el celular: las tres columnas con letra grande y que la insignia no empuje el precio **Samsung, 30-12-2026:** «Mi nivel», subir y ocultar la insignia, bien; la barra a cero parecía llena, arreglado (`3c9bea8`) y sin repetir | P3 | 🏋️ | 8H1, 8A3 | 🧪 |
| 8H3 | Control: nivel y su porqué en la ficha del conductor, y filtro. **Hecha y unida (29-12-2026).** En el celular: la ficha, el filtro y cambiar los tres nombres **Samsung, 30-12-2026:** el filtro y el nivel en la ficha, bien | P3 | 🏋️ | 8H1, 8A4 | 🧪 |
| 8H4 | Base y pantallas: tope de viajes que cuentan con el mismo cliente (3 al mes; se enciende, se apaga y se cambia en control), de dónde sale el descuento en la ficha de control, contar aparte los descuentos por nivel y por invitar en la vista previa de una tarifa, y el nivel al buscar un conductor. **Antes de encender Niveles** | P3 | 🏋️ | 8H1–8H3 | 🧪 |
| V8H | Comprobación: subir por viajes y por referidos, bajar, cambiar metas y que al nuevo no se le quite nada | P3 | 🏋️ | 8H1–8H3 | ⬜ |

### Grupo K · Cuentas

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8K1 | Base: primer paso del repaso de seguridad de las cuentas, solo apuntar; control lo ve. No cambia nada para nadie. Antes de cobrar | P1 | 🏋️ | 8B16 | 🧪 |
| 8K2 | Control: ver la foto de un negocio antes de aprobarla y motivo «La foto no es del negocio»; lista de cuentas de la 8K1; «Ver más» en los historiales; y lo que deje la 8H4. **La foto, antes de encender Negocios** | P2 | 🏋️ | 8F5, 8A0c, 8H4, 8K1 | 🧪 |
| 8K3 | «Borrar mi cuenta» al final de Perfil, para los dos: base (`20261230210000`, aplicada), pantalla y pruebas ([03](03-datos.md#borrar-la-cuenta)). En el celular: con una cuenta de prueba, borrar, volver a entrar con el mismo Google y que un segundo teléfono salga solo | P1 | 🏋️ | 8K1 | 🧪 |
| 8K4 | **Las dos apps ofrecen seguir trabajando con la app cerrada, con un botón que abre el ajuste** (pedido de Josué, 31-12-2026). Hoy solo hay texto y, en viajes, un botón a los ajustes generales de la app. Una lista con lo que falta en ese teléfono y su botón: batería «Sin restricciones» (se puede saber si está puesta) y, en Xiaomi, «Inicio automático» (si no se puede saber, se pregunta «Ya lo activé»). Si la pantalla del fabricante no existe, abre los ajustes de la app. Sale donde hace falta y no tapa nada: en viajes, al ponerse disponible; en control, al encender la lectura de SMS, y en Ajustes | P1 | 🏋️ | 8B18 | ⬜ |
| 8K5 | Control: el formulario de la tarjeta se queda en «Sin conexión: no se puede guardar» aunque vuelva internet, porque solo mira la última consulta. Visto en el Redmi (31-12-2026). Que se refresque solo al volver la red y sin perder lo escrito; revisar también contactos de ayuda, ajustes de funciones y las demás pantallas que apagan botones con esa copia | P1 | 🪶 | — | ⬜ |
| 8K6 | **Pago más directo y sin equivocarse de sitio** (pedido de Josué, 31-12-2026, visto pagando de verdad). a) Decir el camino entero: menú → Bancos → tu banco → Operaciones → «Transferir Efectivo»; Transfermóvil abre en «Monedero MiTransfer», que tiene un botón con el mismo nombre. b) Avisar antes de empezar: autentícate en tu banco, si no, al aceptar sale «Debe autenticarse». c) Con dos SIM: autenticarse por la línea registrada en el banco; por la otra, la pantalla dice «solicitud procesada» y el SMS dice «Usuario no registrado», así que manda el SMS, no la pantalla. d) Rellenar solo: compartir a Transfermóvil el texto del QR de transferencia **no sirve**, abre «Pago en Línea» vacío; queda por probar leer nuestro QR desde el botón de su formulario. e) Autenticarse hace falta para casi todo, también para consultar las últimas 10 (comprobado por código y dicho por Josué), y desde la línea a la que está anclado Transfermóvil: decirlo en pagar y en «Buscar mi pago», y en la guía de control para quien cobra. f) Los formularios **cambian según el banco** (lo avisó Josué; leídos en Transfermóvil 1.260416, 31-12-2026). En Operaciones: Metropolitano «Transferir Efectivo»; BPA y BANDEC «Transferencia». Campos de BPA y Metropolitano, en orden: tarjeta, monto, moneda, tipo de cuenta, móvil. BANDEC: tarjeta, «Indique el monto a transferir», interruptor «Tipo de cuenta a operar», móvil; **no tiene moneda**. «El destinatario recibe mi número de móvil» sale en Metropolitano solo después de escribir el móvil; en los otros dos, sin comprobar. Los pasos van por banco y se cambian desde control, porque Transfermóvil se actualiza. Mirar también MiTransfer y qué pasa al aceptar en cada uno. g) Objetivo de Josué (31-12-2026): pagar tiene que ser lo más intuitivo, directo y fácil posible. h) La sesión del banco caduca sola; Josué cree que a la media hora, **sin comprobar: medirlo**. La app lo dice si pasó un rato desde que empezó. i) El SMS de autenticarse o el del pago puede tardar o no llegar: la pantalla de espera dice qué hacer en cada caso (esperar, autenticarse otra vez, buscar el pago) y nunca invita a pagar dos veces. En la prueba, el SMS a quien cobra tardó 8 min. j) Rehacer el recorrido con menos pasos y enseñárselo a Josué antes de programarlo. Cambiar también la guía | P1 | 🪶 | — | ⬜ |
| 8K7 | **Consultas por código sin pasos a mano** (idea de Josué, 31-12-2026): que «Buscar mi pago» haga sola la consulta `*444*48#` (últimas 10), que no mueve dinero, y la app diga si falta autenticarse. También **pagar por código desde nuestra app, opcional** (pedido de Josué, 31-12-2026); Transfermóvil sigue siendo lo principal. El PIN se escribe en la ventana de la operadora, no en una pantalla nuestra. Antes, mirar: permiso de llamar que pide Android, elegir la SIM del banco cuando hay dos, qué devuelve cada marca y que el PIN y la transferencia sigan siendo siempre de la persona. Códigos contrastados el 31-12-2026 en la guía de BANDEC (portal.bandec.cu) y en rodnye/ussd-codes-cuba: entrar BANDEC `*444*40*02#`, Metropolitano `*444*40*03#`; BPA `*444*40*01#` solo en prensa; transferir `*444*45#`, últimas 10 `*444*48#`, salir `*444*70#`. Ninguna fuente dice qué va preguntando la transferencia, cuánto dura la sesión ni qué pasa con dos SIM: **se comprueba en el teléfono**. La sesión del Metropolitano seguía viva a los 53 min (la de BANDEC, a los 19). En el Metropolitano `*444*48#` pregunta tipo de operación y moneda, y el SMS llegó en 12 s; en BANDEC no pregunta nada y no llegó. Sin contestar, la ventana del código caduca en menos de 2 min. **La lista pone 01/01/2027 a una transferencia cuyo SMS dice 31/12/2026**: al buscar el pago manda el número, no la fecha. La ventana «Info de la operadora» hay que aceptarla: avisarlo en los pasos. Dos consultas de BANDEC dijeron «espere un sms» y no llegó a tiempo. Visto en el Redmi: pregunta la SIM y contesta «Debe autenticarse» | P1 | 🏋️ | 8K6 | ⬜ |
| 8K8 | **El SMS del pago llegó y Android no lo enseñó** (pago real, 31-12-2026, Samsung). La app esperaba el SMS y llegó a los 15 s de renovar la espera, pero Google contestó «No matching message is found» y no salió «Permitir». **Causa muy probable: pedimos marcar «Omitir saldo restante en el SMS».** Google solo enseña mensajes con una palabra de 4 a 10 letras o cifras con algún número; el número de transacción tiene 13, y lo que cumplía en la transferencia del 28-12 (sí salió, misma versión de Play services) era la línea del saldo, que hoy no venía. La espera estaba viva (18:55:12 a 19:00:21). El mismo día, con la app de prueba, las últimas 10 del Metropolitano sí salieron. **Falta la prueba directa: otra transferencia sin marcar esa casilla.** Corregir también docs/17, que dice que con 13 sale igual. Si se confirma, Josué decide: no pedir la casilla (Android enseña el saldo solo al conductor y la app lo quita antes de usarlo) o seguir pidiéndola y pegar el SMS. Mirar también los huecos: la espera dura 5 min y a veces tarda en renovarse, y los SMS de autenticarse vienen del mismo remitente. «Pegar mi SMS» es la salida | P0 | 🏋️ | — | ⬜ |
| 8K9 | **El conductor no ve lo que pasa por dentro** (pedido de Josué, 31-12-2026): si paga sin conexión, la app lo registra y lo manda sola al volver internet, sin contarle que no salió ni que no hay pasarela. Hoy lo dicen: «Guardado en tu teléfono. Se manda solo cuando vuelva internet», «No salió todavía», «Mandar ahora», «Ahora falta ver tu pago» y «Una persona está mirando tu pago». Un solo mensaje corto: que el pago quedó registrado, que siga trabajando y que no pague otra vez. Dos límites: no decir «confirmado» hasta que lo esté, y avisar si de verdad tiene que hacer algo. Textos a aprobar por Josué | P1 | 🪶 | 8K6 | ⬜ |
| 8K10 | **Reconocer el pago cuando el número no coincide**: la lista de BANDEC cruzaba los números de las operaciones, control no proponía de quién era el pago y un pago apuntado a mano no se podía juntar con su SMS. Encontrado en el pago real del 31-12-2026. Orden y colas de 8K4 a 8K10: [18](18-pago-directo.md) | P0 | 🏋️ | — | 🔄 |

### Grupo J · Control fácil de entender y con recorrido

Pedido del usuario (28-12-2026): «quiero que uses ux-ui pro max y mejores la experiencia y ui de la apk de control, está muy poco intuitiva, y esta también lleva un recorrido».
Lo visto en el teléfono: en el inicio todo pesa igual y no se sabe qué toca hacer; en Pagos hay siete filtros iguales; el cobro está en cuatro sitios; «Cambiar la tarifa a todos»
está junto a filtrar y ordenar; Por revisar repite cada pareja; los ajustes del pago son una lista larga sin grupos; y el «?» describe piezas, no enseña a hacer las cosas.
**Reglas:** ninguna función se pierde; un solo nombre para cada cosa; una acción principal por pantalla; lo que afecta a todos, apartado y con vista previa. Cambia cómo se ve y se llega, no
las reglas del negocio. Las piezas y su reparto se ajustan con el diseño aprobado.

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8J0 | Diseño con ui-ux-pro-max: tareas y toques de antes y después, menú, pantallas con vacío, cargando, sin internet y error, recorrido, y textos nuevos. **Lo aprueba el usuario antes de programar.** **Aprobado el 28-12-2026.** Menú de 4 (Inicio, Pagos, Conductores, Ajustes); «Por revisar» sale en Inicio y Conductores solo si hay; una chapa repetida se quita de las dos cuentas con un toque; las funciones se llaman como las ve el conductor. Está en el repositorio de control, `docs/diseno/control-ux.md` | P1 | 🪶 | 8B5 | ✅ |
| 8J1 | Control: menú nuevo, cada pantalla en su sitio, un solo nombre para cada cosa y las piezas comunes que usan las demás. **Hecha y unida (28-12-2026), con Actions en verde.** En el celular: las 4 pestañas con letra grande, que en Conductores se vea ya la primera persona aunque haya cuentas por decidir, el botón Atrás desde lo más hondo de Cobro, y Cobro sin internet **Samsung, 29/30-12-2026:** visto en la app de control, bien | P1 | 🏋️ | 8J0, 8B11 | ✅ |
| 8J9 | Base: lo que pide el diseño de control. El resumen dice cuántos pagos en espera pasaron de su tiempo, cuántos no y el más viejo; una sola decisión para dos cuentas con la misma chapa; grupo y unidad de cada ajuste; y los nombres «Invitar» y «Ayuda entre conductores». **Hecha y aplicada en la nube (28-12-2026).** En el celular: la app de control ya instalada sigue igual y un conductor puede guardar su chapa | P1 | 🪶 | 8J0, S-F20 | 🧪 |
| 8J2 | Control: inicio que diga si todo va bien o qué toca hacer, con los números detrás. Ajusta el aviso de que falta para cobrar (S-F22). **Hecha y unida (29-12-2026), con Actions en verde.** En el celular: el botón de arriba sin bajar con letra al 140 %, modo avión (nunca «Todo al día»), tocar cada tarea y volver, y quitar el permiso de SMS con la lectura encendida **Samsung, 29/30-12-2026:** visto en la app de control, bien | P1 | 🏋️ | 8J1, 8J9 | ✅ |
| 8J3 | Control: Pagos, con un solo nivel de filtros y la lectura de los SMS a la vista (S-F22). **Hecha y unida (29-12-2026), 485 pruebas.** En el celular: el aviso de los SMS va primero y la lista asoma, también con letra grande; abrir un grupo de abajo; confirmar y «Deshacer»; el marcador no llama solo; sin internet no se decide **Samsung, 29/30-12-2026:** visto solo en parte | P1 | 🏋️ | 8J1 | 🧪 |
| 8J4 | Control: Conductores y su ficha: buscar al escribir (S-F21), elegir varios sin mantener pulsado, y los cambios a muchos aparte. **Hecha y unida (29-12-2026), con Actions en verde.** En el celular: buscar escribiendo y dejar de escribir, elegir varios con letra grande, la ficha entera y llamar desde ella sin internet **Samsung, 29/30-12-2026:** visto en la app de control, bien | P1 | 🏋️ | 8J1 | ✅ |
| 8J5 | Control: cuentas por revisar, una vez por pareja, y qué pasa al tocar cada botón. **Hecha y unida (29-12-2026), con Actions en verde.** En el celular: quitar una chapa de dos con un toque y que baje el número en Inicio y en Conductores, tarjetas con letra grande, modo avión, y dos administradores a la vez **Samsung, 29/30-12-2026:** visto solo en parte | P2 | 🏋️ | 8J1, 8J9 | 🧪 |
| 8J6 | Control: todo el cobro junto (tarifas, tarjetas, teléfono que lee los SMS e inicio), y ajustes de las funciones por grupos. **Hecha y unida (29-12-2026), con Actions en verde.** En el celular: «Leídos hasta…» con la lectura encendida y al quitar el permiso, editar una tarifa con gente y cancelar, llegar a «¿Seguro?» en la fecha y volver sin guardar, y Domicilio con letra grande **Samsung, 29/30-12-2026:** visto solo en parte | P1 | 🏋️ | 8J1, 8J9 | 🧪 |
| 8J7 | Control: guía de la primera vez, que pone en marcha el cobro haciendo las cosas de verdad: con su avance, se deja, se retoma y se repite. **Hecha y unida (29-12-2026).** En el celular: aceptar y negar el permiso de SMS, dos SIM, la lectura encendida desde otro teléfono, dejarla a medias y retomarla **Samsung, 29/30-12-2026:** visto solo en parte | P1 | 🏋️ | 8J2, 8J3, 8J6 | 🧪 |
| 8J8 | Control: el «?» de cada pantalla, reescrito: qué hago aquí y qué pasa si toco esto. **Hecha y unida (29-12-2026)**, con «Lo decidió: …» en la ficha. En el celular: abrir los «?» de Pagos, de un pago y de «Cómo se busca un pago», con letra grande **Samsung, 29/30-12-2026:** visto solo en parte | P2 | 🪶 | 8J2 a 8J6 | 🧪 |
| V8J | Comprobación en un celular, por alguien que no la hizo: cada tarea de la 8J0 sin ayuda y contando toques, la guía desde cero y dejada a medias, letra al 200 %, claro y oscuro, sin internet, y que no falta ninguna función. Con ella se cierra V5 | P1 | 🏋️ | 8J1–8J8 | ⬜ |

### Grupo L · Pantallas principales más claras

Pedido por Josué el 30-12-2026: «quiero que lo que va a hacer cada pantalla sea lo primero […] al momento ubicarme y decirme quienes hay cerca en una bandeja o algo. Porque el problema es que las personas no leen mucho». Y: «ninguna funcion o cosas por hacer o hecha debe quedar excluida, simplemente mejorada».

Lo que se ve hoy: al abrir como cliente, la hoja enseña «Pedir viaje» y una pregunta sobre la ubicación, pero no quién hay cerca.

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8L0 | Láminas: tres opciones del inicio del cliente, y «hoy → ahora» de las demás pantallas principales de cliente y conductor, con una tabla que diga dónde queda cada función. **Lo aprueba Josué antes de programar** | P1 | 🪶 | — | ✅ |
| 8L1 | App: lo aprobado, por piezas: a) inicio del cliente y conductor tocado; b) pedir, buscar destino y domicilio; c) esperar, elegir y viaje; d) inicio del conductor y dar precio; e) viaje del conductor, Mi día, Conductores y perfiles; f) base: quién lleva domicilios; g) negocios en la hoja, tras a) | P1 | 🏋️ | 8L0 | 🧪 |
| V8L | Comprobación en un celular con alguien que no conozca la app: pedir un conductor sin ayuda, contando toques **30-12-2026, Samsung:** el cliente entero, bien: pedir a uno, 3 toques más escribir el destino; a todos con destino repetido, 2. Conductor, domicilio, negocios y letra al 200 %, vistos en el Samsung el mismo día. Falta la persona que no conozca la app | P1 | 🏋️ | 8L1 | 🔄 |

### Grupo I · Cierre

| # | Tarea | Prioridad | Peso | Depende de | Estado |
|---|---|---|---|---|---|
| 8I1 | Medir con todo encendido: abrir (≤ 30 KB), un domicilio entero, negocios, fluidez del inicio y del mapa, y memoria al recorrer listas de 1 000 filas | P2 | 🏋️ | Grupos publicados | ⬜ |
| 8I2 | Poner al día 03, 09 y 15 con lo construido y medido **30-12-2026:** 03, 09 y 15 puestos al día con lo construido. Falta lo medido, que espera a 8I1 | P2 | 🪶 | 8I1 | 🔄 |
| V8I | Comprobación final: todo encendido, todo apagado y app vieja | P2 | 🏋️ | 8I1, 8I2 | ⬜ |

### Orden y qué va a la vez

Una sola tarea cambia la base y una sola usa el teléfono. Lo 🏋️ pasa por la cola. Cada V la hace un subagente que no construyó el grupo.

| Vuelta | Base (de una en una) | A la vez, en ramas aparte | Teléfono |
|---|---|---|---|
| 1 | 8A1 → 8A2 (después de la etapa 1) | Primero 8A0a y 8A0b, que no tocan la base. Después, 8A4 al acabar 8A1; 8A3 al acabar 8A2 | 8B1, después V8A |
| 2 | 8B6 → 8B2 → 8B7 → 8B8 → S-F20 → 8J9 → 8B17 → 8C1 → 8C2 | App: 8B3 → 8B4 → 8B9 → 8B10. Control: 8B12, 8B5 → 8B11 → 8J1 → 8J2 a 8J6 y 8B13 → 8J7 y 8J8; la 8J0, mientras. Aparte, 8C3 y 8C4 al acabar 8C1 | V8B, V8J |
| 3 | 8D1 → 8D2 | 8C5 y 8C6; 8D3 y 8D4 | V8C, después V8D |
| 4 | 8E1 → 8F1 → 8F2 → 8F9 | 8E2, 8E3 y 8E4; 8F3, 8F4 y 8F6 al acabar 8F2 | V8E |
| 5 | 8G1 → 8H1 | 8F5 (su parte de base espera turno); 8F10, 8F11 y 8F12; 8G2 y 8G3; 8H2 y 8H3 | V8F, V8G, V8H |
| 6 | 8F7, cuando se quiera cobrar a negocios | 8F8; 8I1 → 8I2 | V8I |

- 8B3, 8B4, 8B9 y 8B10 tocan la misma pantalla: van en ese orden. Igual 8C4 con 8E3 en el inicio del conductor, y 8D3 con 8H2 en el perfil.
- Control: 8J1 va sola porque mueve todas las pantallas; 8J2 a 8J6 van a la vez, cada una en su pantalla. Lo de control que viene después (8C6, 8D4, 8E4, 8F6, 8G3, 8H3) ya nace con el diseño nuevo.
- Base, por turno: 8B8 → S-F20 (avisos que se lleva la otra app) → 8J9 → 8B17 → 8C1.
- Domicilio y referidos no esperan a V8B; solo 8D2 necesita 8B2.
- Cada migración entra antes que la app que la usa. Un grupo se enciende con su V en verde; los demás no lo esperan.

## Fallos vistos en el Samsung (app 0.2.0, 23-12-2026, como cliente)

Funciona: buscar, también con faltas; pedir con destino y nota; ofertas con precio y «a acordar»; el viaje entero; Mis viajes. Sin arreglar:

| # | Fallo | Dónde | Estado |
|---|---|---|---|
| S-F1 | «parque cespedes»: en «Resto de Cuba» sale antes un Parque Infantil a 307 km que un Parque Céspedes a 71 km | `lugares/indice_lugares.dart` | ✅ Redmi, 28-12 |
| S-F2 | El mismo conductor sale a distancias distintas (200 y 400 m): unas en línea recta y otras por calles. Ya coinciden mapa, tarjeta, resumen, lista y oferta | `inicio/resumen_cerca.dart`, `inicio/tarjetas_mapa.dart | ✅ Redmi, 28-12 |
| S-F3 | La ciudad queda desalineada en la tarjeta de un punto | `inicio/tarjetas_mapa.dart` | ✅ Redmi, 28-12 |
| S-F4 | La hora y los iconos del teléfono se montan sobre los rótulos del mapa | `inicio/cliente_inicio.dart` | ✅ Redmi, 28-12 |
| S-F5 | Uso: cuatro botones parecidos en un punto del mapa; «La ubicación está apagada» tres veces; «Va a por ti» debe ser «Va por ti»; al terminar queda abierta la ficha del conductor | `inicio/`, `pedidos/viaje_pantalla.dart` | ✅ Redmi, 28-12 |
| S-F6 | «Mi plan» dice que las llamadas cuentan «una por cliente y día»; la regla ([15](15-control-cobro-y-ayuda.md#contar-el-uso)) es una por cliente cada 30 días. Parece que cuenta de más | `uso/mi_uso.dart` | ✅ Redmi, 28-12 |
| S-F7 | La primera vez como conductor, el mapa abre con toda Cuba hasta ponerse disponible | inicio del conductor | ✅ Redmi, 28-12 |
| S-F8 | «Mostrar mi teléfono a mis clientes» es obligatoria y viene sin marcar: el primer «Guardar» falla. Explicarlo antes de tocar, no después | alta del conductor | ✅ Redmi, 28-12 |
| S-F9 | Redmi, letra al 140 %: la pestaña «Conductores» se parte en «Conductore / s» | `archivo/pestana_conductores.dart` | ✅ Redmi, 28-12 |
| S-F10 | Redmi, letra al 140 %: «Trabajo» queda tapado por el botón de filtros en el inicio del cliente | `inicio/` | ✅ Redmi, 28-12 |
| S-F11 | Con el GPS encendido e impreciso, tras corregir el punto y confirmar, el inicio sigue con «Tú» en el sitio del GPS y «GPS impreciso · corregir»; el pedido sí recoge en el punto corregido. Falta la causa y saber con qué punto se pide después de reabrir (se parece a F5) | `inicio/cliente_consultas.dart` | ✅ Redmi, 28-12 |
| S-F12 | Tarjeta de un punto: repite el barrio («… (Veguita de Galo), Veguita de Galo») y con letra grande el segundo botón queda bajo la barra | `inicio/tarjetas_mapa.dart` | ✅ Redmi, 28-12 |
| S-F13 | Al encender la ubicación con la app delante sigue diciendo «apagada» hasta tocar «Buscar mi ubicación». Visto encendiéndola por adb; repetir desde los ajustes. Arreglado en el inicio y «Tu pedido»; y en «Mi ubicación», también con un punto ya encontrado | `inicio/` | ✅ Redmi, 28-12 |
| S-F14 | Letra al 140 %: con un punto guardado y la ubicación apagada, «Pedir viaje» queda escondido bajo la barra | `inicio/cliente_inicio.dart` | ✅ Redmi, 28-12 |
| S-F15 | Menores: minutos distintos en la lista y la tarjeta; tras cancelar sigue abierta la lista; «corregir» abre un momento toda Cuba | `inicio/`, `ubicacion/` | ✅ Redmi, 28-12 |
| S-F16 | «Ver la lista» solo abre la primera vez: tras volver al mapa o cancelar un pedido hecho desde ella, la hoja no se mueve hasta reiniciar la app | `core/ui/mapa_con_hoja.dart`, `inicio/cliente_acciones.dart` | ✅ Redmi, 28-12 |
| S-F17 | Menores: si se apaga la ubicación con el inicio abierto no avisa hasta tocar «Actualizar»; la tarjeta dice «Unos 1 minutos» al lector de pantalla; «© OpenStreetMap» tapa la etiqueta «Tú»; al 140 % la hora se parte en dos líneas en «Va por ti» y, con el aviso rojo de «Mi ubicación», «Escribir mi calle» queda bajo la pantalla. También la píldora «2 cerca», que tapaba «Tú» con la hoja a media altura | `inicio/`, `ubicacion/`, `pedidos/viaje_pantalla.dart` | ✅ Redmi, 28-12 |
| S-F18 | Menor: con una fecha de otro año («28 dic 2026, 3:35 p. m.») el precio baja a otra línea en unas tarjetas de Mis viajes y en otras no. Se verá al cambiar de año. **Hecha y en verde (28-12-2026):** con letra normal al lado, con letra grande debajo en todas | `archivo/lista_viajes.dart` | 🧪 |
| S-F19 | Control: con letra al 200 %, la fila de un conductor de nombre largo ocupa casi dos pantallas en las pruebas. **Hecha:** con la letra de la app, de 678 a 560 puntos como mucho | `conductores_pantalla.dart` | 🧪 |
| S-F20 | Las dos apps leen la misma cola de novedades de la cuenta: con una cuenta que es administradora y usuaria, una app puede llevarse y borrar el aviso que iba para la otra. Cada aviso tiene que decir para qué app es, y cada app borrar solo los suyos. **Hecho y aplicado en la nube (28-12-2026);** las apps instaladas no cambian. En el celular, con una cuenta administradora en las dos apps: otro administrador cambia un contacto de ayuda; abrir viajes no lo enseña ni lo borra, y control sí lo enseña | base, `mis_novedades`, después de 8B8 | 🧪 |
| S-F21 | Control: buscar en Conductores no filtra al dejar de escribir, solo al tocar la lupa del teclado **Samsung, 29/30-12-2026:** visto en la app de control, bien | `conductores_pantalla.dart`, con 8J4 | ✅ |
| S-F22 | Control, menores: el «?» de «Pago» habla de una función apagada y siempre está encendida; en Pagos, las dos filas de botones se ven iguales y no se nota que la segunda filtra la primera; el Resumen no dice que el teléfono para cobrar se pone en la tarjeta **Samsung, 29/30-12-2026:** visto en la app de control, bien | Con 8J2, 8J3 y 8J8 | ✅ |
| S-F23 | Si dos conductores guardan la misma chapa en el mismo instante, puede que ninguno vea al otro y no salga el aviso de chapa repetida. Comprobado con una prueba a la vez y arreglado: el segundo espera al primero. Aplicado en la nube con 8B17 | Con 8B17 | ✅ |
| S-F24 | Control: dos administradores que guardan el mismo ajuste, tarifa o WhatsApp de cobro casi a la vez pueden pisarse. La app ya mira justo antes de guardar; para cerrarlo del todo tiene que comprobarlo el servidor, como ya hace con funciones y tarjetas. **Base hecha y en la nube (29-12-2026).** La app ya lo usa. En el celular: cambiar el mismo plazo o la misma tarifa desde dos teléfonos | Base, después de 8B17 | 🧪 |
| S-F25 | Deshacer los días dados por una avería a 5.000 conductores tardó una vez 7,4 s, cerca del corte de 8 s; lo normal es de 0,4 a 2,1 s. Buscar por qué y que no dependa del plan que elija la base. **Hecha y en la nube (29-12-2026)** | Base, después de 8B17 | ✅ |
| S-F26 | Pagos de control: «Puede ser de…» ya se enseña (con 8J8); falta, en el botón de la lista, hasta qué día quedaría pagado (falta que `control_pagos` mande `hasta` en los pendientes). **Hecha y en la nube (29-12-2026).** En el celular: el botón de un pago de un toque dice «Confirmar con N días, hasta el …», y al confirmar queda ese día **Samsung, 29/30-12-2026:** no se pudo ver | Con 8J8; la base, después de 8C1 | 🧪 |
| S-F27 | Actions no pasa las pruebas SQL con distancias (07 a 17, 22 y 25), y por eso un texto perdido en 8C1 solo se vio en la nube. Pasarlas con PostGIS de verdad. **Hecha (29-12-2026):** trabajo «SQL con PostGIS», 1 min 27 s | Base, después de S-F24 | ✅ |
| S-F28 | Base: arreglos del repaso de seguridad del cobro (29-12-2026). El detalle no va en este repositorio. Además, el teléfono de un conductor en pausa no lo ven los clientes que lo guardaron, y los cancelados que cuentan como uso cuentan también para el descuento (decidido el 29-12-2026). Hecha en `fix/repaso-cobro`, sin aplicar **Aplicado en la nube (29-12-2026).** | `supabase/` | 🧪 |
| S-F29 | Base y control: plazos de borrado aprobados y cambiables desde control; los días por avería se avisan al conductor con su motivo; sin tope al cobrar una entrega (decidido el 29-12-2026). La base, en `feat/plazos-configurables`, sin aplicar. Control ya dice cuánto se borraría antes de acortar uno. **Falta verlo en el celular** con la migración puesta **Aplicado en la nube (29-12-2026).** | `supabase/`, control | 🧪 |
| S-F30 | El conductor bajo techo no podía ponerse disponible. Ahora dice dónde está en el mapa, el cliente lo ve, y se le pregunta si sigue ahí. Además, aviso para mejorar la ubicación y «Borrar mi cuenta» en la pausa (30-12-2026). En `feat/conductor-aqui`. **La migración `20261230230000` va antes que la app.** En el celular: bajo techo, con el mapa abierto al llegar el GPS, y «Sigo aquí» desde la notificación | `lib/features/inicio/`, `supabase/` | 🧪 |

Visto como conductor el 27-12-2026: funcionan pasar a conductor, «Disponible» con su notificación, la ficha, la tarifa y volver a Cliente, sin cierres. Falta el pedido con ofertas hasta cobrar, «Mi día», la letra al 140 % y 200 % y el tema claro (V4).

## Fallos vistos en el Redmi (22-12-2026, como cliente) y en web

Funciona: alta de cliente, permiso y GPS, registro del teléfono, prueba de 30 días, P12 y avisos de días.

| # | Fallo | Arreglo |
|---|---|---|
| F1 | CARTO pide clave: el mapa no se ve | M1 y M2 (mapa de Cuba propio) |
| F2 | Entrar con Google sin red no avisa | Distinguir falta de red de «cancelado» |
| F3 | «Volver a comprobar» sin red no avisa | Mensaje en P12 |
| F4 | Inicio en horizontal se desborda | Contenido desplazable |
| F5 | Al reabrir, el GPS pisa el punto corregido a mano | Mantener la corrección hasta que el GPS se aleje 300 m de donde se corrigió |
| F6 | Ciudad cortada («Santi…»), con sitio libre | Reparto del ancho |
| F7 | Abrir sin red deja fuera de la app | A6 |
| F8 | Cualquier error del servidor se enseña como «sin conexión» | Separar los dos casos |
| F9 | En el alta del conductor, el error queda tapado por el pie | Desplazar al primer error |
| F10 | Poco contraste: interruptor apagado y «Reintentar» en claro | Colores del tema |
| F11 | Avisos que tapan botones o siguen al cambiar de pestaña | Aviso dentro de la pantalla |
| F12 | «Atrás» en otra pestaña sale de la app | Volver antes a Inicio |
| F13 | Alta promete cambiar de tipo en el perfil, y no existe | Añadir la opción o quitar el texto |
| F14 | Sigue diciendo «ubicación apagada» al volver de ajustes; «Aquí no hay una ciudad» mientras busca | Comprobar al volver; mensaje «Buscando…» |

Segunda vuelta (`abba089`). Arreglados en el código y **pendientes de repetir en el Redmi**; pruebas en `test/fallos_redmi_2_test.dart`:

| # | Fallo | Arreglo |
|---|---|---|
| F15 | Con el GPS a ±500 m, «Tú» salta 700 m, las distancias cambian y nada avisa | Una lectura mala no quita una buena y reciente ni olvida el punto corregido; círculo del tamaño de la precisión; aviso desde 50 m, como al pedir; «Centrar» busca otra lectura |
| F16 | «Sin conexión» sigue más de 1 min después de volver la red, y «No se pudo quitar» en «Mis conductores» | `EsperaRed`: al volver la red consulta ya, sin leer antes el GPS, hasta 3 veces. Se sueltan las conexiones de la red de antes |
| F17 | «Salir» borra casa, trabajo y destinos sin preguntar | Pregunta y lo dice, en los tres sitios donde se puede salir |
| F18 | «Sin conexión · 2 conductores ahora mismo» | Si la consulta falló, «hace un momento» |
| F19 | Al pasar a «Lista», la lista queda fuera de la vista | Se desplaza hasta ella |
| F20 | En horizontal, el botón del panel pisa «400 m» y «© OpenStreetMap» tapa «Tú» | El botón va entre lo de arriba y lo de abajo; la atribución cambia de lado |
| F21 | Mapa: el icono del conductor elegido tapa la hora de otro que está a menos de 100 m | Junto al elegido (500 m), quien queda al norte lleva el letrero encima; si el más próximo queda al sur, lo lleva encima el elegido. Los iconos no se mueven. Sin repetir en el Redmi; prueba en `test/fallos_redmi_3_test.dart`, como F22 y F23. En el Redmi ya no chocan; queda que la franja «N conductores cerca» puede tapar un letrero |
| F22 | Al abrir, el conductor más próximo queda cortado en el borde del mapa | Una vez, al abrir, el mapa se aleja lo justo para que se vea entero, con «Tú» en el centro. Con lo guardado no espera a la red. Si haría falta un zoom menor que 13, solo «Tú». Sin repetir en el Redmi. Visto en el Redmi: sale bien desde el principio, sin salto |
| F23 | En pausa sale una consulta suelta sin haber vuelto a la app | Bajar los avisos o cerrar un cuadro ya no cuenta como volver, salvo que falte la red o la ubicación. Causa confirmada en el Redmi el 22-12-2026; falta probar el arreglo |
| F24 | Si la licencia deja de valer con un viaje acordado, la app salta a la pantalla de licencia y se pierden la chapa, el teléfono y «Terminar» | Se sigue en el viaje, y desde la pantalla de licencia se vuelve a él hasta acabarlo o hasta 12 h después de la recogida. Lo nuevo sigue necesitando licencia. «Mis conductores» se ven ahí en solo lectura. Pruebas: `test/licencia_con_viaje_test.dart` y `supabase/tests/15_viaje_sin_licencia.sql`. Sin repetir en el Redmi |
| F25 | «Así te verán los clientes» (alta del conductor) enseña la foto y la chapa: los clientes ven iniciales, y la chapa solo si él la enseña o al elegirle | Usa la misma pieza y las mismas reglas que la ficha. Sin repetir en el Redmi |

## Pendiente de probar en el Redmi

El 22-12-2026 el usuario pidió seguir sin el teléfono y dejar aquí sus pruebas. Mientras tanto se comprueba con pruebas
automáticas, SQL contra Supabase y la app en modo web. Una tarea solo pasa de 🧪 a ✅ después del teléfono.

| Tarea | Qué probar |
|---|---|
| 1.4 | Permiso de ubicación, GPS real, ciudad detectada y corregir el punto |
| 1.6 | El arranque registra el teléfono y el evento `inicio` |
| 2.1–2.3 | La cuenta recibe la prueba de 30 días; P12 al desactivarla y «Volver a comprobar» |
| A1–A6 | Alta con cada transporte, envío al moverse, corte de red y consumo de datos |
| 2.4 | Admin: desactivar y activar una licencia, y verlo en la app |
| B1–B2 | Los pasos de abajo |
| GPS | Que no salga el cuadro de Google; pasos de abajo |
| C5 | Solicitudes en el mapa: tocar una, pasar a otra, ofrecer precio; mapa pequeño en «Tu oferta» |
| C6, 4.2 | Viaje entero con dos teléfonos: «Ya llegué» suena y se ve en el del cliente; terminar y cancelar desde los dos lados; abrir la app de mapas; reabrir la app en modo avión y llamar |
| C7 | «Mi día» tras terminar un viaje, y sin red |
| C8 | Compartir por WhatsApp y por SMS: llega el texto que se enseñó |

**Ronda del 28-12-2026** (Redmi Note 8, app 0.2.0, letra al 140 %): sin cierres ni errores en el registro. Bien: entrar con Google, buscador con
faltas, pedir y cancelar, pasar a conductor y volver, y «Disponible» (cambia en Supabase y se para). Primera posición bajo techo entre 20 y 80 s, con
300 a 500 m de error. Memoria: 204 MB. La 1.5 pasa a ✅. La 1.4 funciona, pero espera a S-F11. De «Ubicación», comprobado el paso 5; el cuadro de Google
no salió, pero con el Wi-Fi encendido. Faltan un segundo teléfono (viaje entero), la calle y la pantalla apagada.

### Ubicación con el Wi-Fi apagado

Con datos móviles, **Wi-Fi apagado** y, en los ajustes de ubicación, «Precisión de la ubicación de Google» y «Búsqueda de
Wi-Fi» desactivadas: así salía el cuadro «Para mejorar la experiencia…».

| # | Pasos | Debe pasar |
|---|---|---|
| 1 | Abrir la app 3 veces, como cliente y como conductor; pedir; «Cambiar ubicación» | El cuadro no sale nunca |
| 2 | Al aire libre | Posición en menos de 20 s, con su precisión |
| 3 | Bajo techo, con una posición de hace menos de 30 min | A los 20 s usa la última conocida |
| 4 | Bajo techo, sin posición reciente (tras reiniciar) | «El GPS no encuentra tu posición…» |
| 5 | Ubicación del teléfono apagada | El aviso de la app «La ubicación del teléfono está apagada» y «Abrir ajustes», como antes |
| 6 | «Disponible», pantalla apagada 15 min; quitar la app de recientes y otros 15 min en la calle | Sigue enviando y el cuadro no sale, tampoco al volver a abrirla |
| 7 | Con «Disponible», apagar la ubicación 6 min y encenderla | Vuelve a enviar sola en unos 5 min |
| 8 | Repetir 2 y 3 con «Precisión de la ubicación» activada | Bajo techo encuentra la posición mejor que en 3 |

### B1 y B2 · Conductor en segundo plano

Mirar `ubicacion_en` del conductor en Supabase, sin anotar coordenadas. El servicio se ve con
`adb shell dumpsys activity services com.josuexpositoacosta.soliciviajemoto`.

| # | Pasos | Debe pasar |
|---|---|---|
| 1 | Activar «Disponible» por primera vez | Explica el aviso, Android pide el permiso y sale la notificación fija |
| 2 | Repetir tras negar las notificaciones (datos de la app borrados) | Se activa igual y sigue enviando |
| 3 | Pantalla apagada 1 h, sin cable y con el teléfono quieto | `ubicacion_en` se mueve cada 10 min, nunca más de 12 |
| 4 | Pantalla apagada y en movimiento | Un envío cada 300 m, como mucho uno por minuto |
| 5 | Quitar la app de recientes; esperar 25 min y abrirla | Sigue enviando; al abrirla aparece al momento, con la sesión iniciada |
| 6 | Modo avión 10 min con la pantalla apagada, y quitarlo | «Sin conexión», sin GPS (`adb shell dumpsys location`); al volver, un solo envío |
| 7 | Datos activados pero sin internet (Wi-Fi sin salida) | «Sin conexión»; reintenta a 1, 2, 5 y 10 min |
| 8 | «Dejar de estar disponible» en la notificación, con red y en modo avión | Se para al momento; sin red, Supabase cambia al volver la conexión |
| 9 | Más de 1 h seguida con la pantalla apagada | La sesión no se cierra (el acceso se renueva cada hora) |
| 10 | Salir de la cuenta, y desactivar la licencia desde Admin | Se quita la notificación |
| 11 | MIUI: batería en «Ahorro», luego «Sin restricciones»; probar con y sin inicio automático, y repetir 3 y 5 | Anotar en cuáles aguanta; si la cierra, P10 lo dice al abrir y lleva a los ajustes |
| 12 | «¿Sigues trabajando?»: con una compilación de prueba que baje `Turno.largo` a 2 min | Suena, «Sigo trabajando» la quita; sin respuesta en 15 min se desactiva |
| 13 | Batería y datos en 1 h con red y 1 h sin ella | Anotar las cifras en 09 |

## Que nada falle (1-1-2027)

Pedido de Josué: buscar todo lo que pueda salir mal en la app, por raro que sea. Lo del pago está en [18](18-pago-directo.md).

**Decidido por Josué (1-1-2027):**

- **Borrar la cuenta:** quién llevó a quién se guarda oculto 90 días (configurable), solo por si pasa algo serio. Hay que decirlo en la privacidad.
- **Teléfono del cliente:** se pide en su primer pedido, sin obligar. Solo lo ve el conductor que elija.
- **Viajes acordados a la vez:** hasta 3 por cliente (configurable), todos a la vista.
- **Denunciar o bloquear a una persona:** por ahora no.

| N.º | Tarea | Prioridad | Depende de | Toca | Estado |
|---|---|---|---|---|---|
| N1 | Base, el viaje: avisar si cancelan con la app cerrada, varios viajes a la vista y con tope, no perder un viaje al cambiar de cuenta, guardar los datos con que se acordó, rastro de 90 días, dirección exacta solo para el elegido y saber si el conductor sigue ahí | P0 | — | migraciones, función de avisos | 🧪 revisada, por aplicar tras L24 |
| N2 | Base, límites: tamaños y topes por cuenta, revisar el contacto de un negocio que cambia, no esconder lo que está en marcha y que una fila rara no pare una tarea de todos | P1 | N1 | migraciones | 🔄 |
| N3 | Viajes: las pantallas de N1, recordar el viaje programado, pedir el teléfono, mensaje claro si la fecha del teléfono está mal, edad y privacidad al entrar | P0 | N1, L12 de 18 | viajes | 🔄 |
| N4 | Hacer la clave de firma definitiva (G8) **antes** de dar la app a la primera persona: después, cambiarla obliga a soltar cada teléfono | P0 | — | firma | ⬜ |

## Hace falta del usuario

| Qué | Para |
|---|---|
| Crear el proyecto de Firebase | 7.1 |
| Guardar la copia de la clave de firma y añadir su SHA-1 en Google Cloud | G8 |
| Precio, tarjeta y WhatsApp: los pone el usuario en Ajustes de la app de control, nunca en el chat ni en el repositorio | P1, P5 |
| Una transferencia real pequeña entre dos personas | V6 |
| Una transferencia real **por código** (por la app ya salió bien, 28-12-2026) y comprobar los códigos en los tres bancos | 8B1, V8B |
| Tarjetas de cobro (y qué teléfono recibe los SMS de cada una) y contactos de ayuda: los pone en control, nunca en el chat ni en el repositorio | 8B12, 8B13 |
| Lista de lo que no se lleva en un domicilio y tope de cobro | 8C1 |
| Registrarse en Apklis (el usuario lo hará después) | Z1 |

## Estado de la PC (21-12-2026)

| Herramienta | Estado |
|---|---|
| Node 22 / npm 10 | ✅ |
| Java 17, Android SDK | ✅ |
| Supabase CLI 2.120 (sesión iniciada) | ✅ proyecto en la nube; Docker no hace falta (y no puede bajar las imágenes de Supabase desde esta red) |
| Flutter 3.47.1 / Dart 3.13.1 (FVM 4.3.1) | ✅ usar `fvm flutter …` en el proyecto |
| Angular / Ionic / Capacitor | por proyecto con `npx` (sin instalar global) |
| Gradle 9.3.1 | ✅ la misma en las dos apps (ya estaba en la PC) |
| Java 21 (Temurin, mise) | ✅ para la app Admin (`mise.toml`); Java 17 del sistema sin tocar |
| Red | IPv6 no funciona y GitHub (185.199.x) falla a ratos: compilar con `JAVA_TOOL_OPTIONS=-Djava.net.preferIPv4Stack=true` |
| RAM | ~2,6 GB libres: builds por la cola `turno-pesado` |
