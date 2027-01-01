/// Lo que ven los dos: entrar, el alta, la ubicación, los viajes pasados, sin internet, la cuenta en pausa,
/// actualizar y pasar la app.
library;

import 'package:soliciviajemoto/core/ayuda/guia.dart';

const guiaEntrada = GuiaAyuda(
  id: 'entrada',
  rol: RolGuia.ambos,
  orden: 10,
  pantalla: 'Entrar',
  pasos: [
    PasoAyuda(
      'boton-google',
      'Entra con Google',
      'Toca aquí y elige la cuenta de Google de tu teléfono.',
    ),
    PasoAyuda(
      'sin-contrasenas',
      'Sin contraseñas',
      'No tienes que inventar ni recordar ninguna.',
    ),
    PasoAyuda(
      'ver-privacidad',
      'Privacidad',
      'Qué guardamos y quién lo ve. La app es para mayores de 18 años.',
    ),
  ],
);

const guiaTipo = GuiaAyuda(
  id: 'alta_tipo',
  rol: RolGuia.ambos,
  orden: 20,
  pantalla: 'Cómo vas a usar la app',
  pasos: [
    PasoAyuda(
      'opcion-cliente',
      'Para pedir viajes',
      'Al tocar aquí sigues como cliente.',
    ),
    PasoAyuda(
      'opcion-conductor',
      'Para llevar gente',
      'Al tocar aquí pones los datos de tu transporte y tu teléfono.',
    ),
  ],
);

const guiaUbicacionSinMapa = GuiaAyuda(
  id: 'ubicacion_sin_mapa',
  rol: RolGuia.ambos,
  orden: 30,
  pantalla: 'Dónde estás',
  pasos: [
    PasoAyuda(
      'boton-usar-ubicacion',
      'Con el GPS',
      'Toca aquí y Android te pide permiso para saber dónde estás.',
    ),
    PasoAyuda(
      'boton-escribir-calle',
      'Escribiendo tu calle',
      'Sin GPS, escribe tu ciudad, tu calle o tu barrio.',
    ),
    PasoAyuda(
      'boton-elegir-mapa',
      'En el mapa',
      'O señala tú mismo dónde estás.',
    ),
    PasoAyuda(
      'boton-reintentar-gps',
      'Probar otra vez',
      'Vuelve a buscarte con el GPS.',
    ),
  ],
);

const guiaUbicacion = GuiaAyuda(
  id: 'ubicacion',
  rol: RolGuia.ambos,
  orden: 40,
  pantalla: 'Confirmar dónde estás',
  pasos: [
    PasoAyuda(
      'titulo-lugar',
      'Tu sitio',
      'Si el pin no está donde estás, mueve el mapa.',
    ),
    PasoAyuda(
      'boton-mi-ubicacion',
      'Volver a tu GPS',
      'Pone el pin donde dice el GPS de tu teléfono.',
    ),
    PasoAyuda(
      'boton-confirmar-ubicacion',
      'Confirmar',
      'Guarda este sitio y tu ciudad. Puedes cambiarlos cuando quieras.',
    ),
    PasoAyuda(
      'boton-escribir-calle',
      'Escribir la calle',
      'Búscala por su nombre si no la encuentras en el mapa.',
    ),
  ],
);

const guiaCalle = GuiaAyuda(
  id: 'calle',
  rol: RolGuia.ambos,
  orden: 50,
  pantalla: 'Tu calle o tu barrio',
  pasos: [
    PasoAyuda(
      'campo-calle',
      'Escribe',
      'Busca en el mapa que ya está en tu teléfono: no gasta datos. Toca el resultado que sea.',
    ),
    PasoAyuda(
      'boton-calle-en-mapa',
      'No lo encuentro',
      'Vuelve al mapa para señalarlo tú.',
    ),
  ],
);

const guiaViajePasado = GuiaAyuda(
  id: 'viaje_pasado',
  rol: RolGuia.ambos,
  orden: 400,
  pantalla: 'Un viaje pasado',
  pasos: [
    PasoAyuda(
      'viaje-pasado-trayecto',
      'Ese viaje',
      'De dónde a dónde fue y su precio.',
    ),
    PasoAyuda(
      'apuntar-cobrado',
      'Lo cobrado',
      'Apunta lo que cobraste, hasta 7 días después.',
    ),
    PasoAyuda(
      'boton-llamar',
      'Contactar',
      'Abre tu teléfono para llamar. Debajo puedes mandar un SMS.',
    ),
    PasoAyuda(
      'boton-guardar-conductor',
      'Guardarlo',
      'Queda en «Conductores» para llamarle otro día.',
    ),
    PasoAyuda(
      'viaje-pedir-otra-vez',
      'Repetir',
      'Empieza un pedido nuevo al mismo destino. No se envía hasta que tú lo digas.',
    ),
  ],
);

const guiaSinConexion = GuiaAyuda(
  id: 'sin_conexion',
  rol: RolGuia.ambos,
  orden: 410,
  pantalla: 'No se pudo cargar tu cuenta',
  pasos: [
    PasoAyuda(
      'boton-reintentar',
      'Reintentar',
      'Vuelve a probar ahora. Sin conexión, también se prueba solo al volver internet. Si la fecha del teléfono está mal, arréglala antes.',
    ),
    PasoAyuda(
      'llamar-a-un-conductor',
      'Llamar sin internet',
      'Enseña los conductores que guardaste, con su teléfono.',
    ),
    PasoAyuda(
      'salir-cargando',
      'Salir',
      'Cierra tu cuenta en este teléfono. Antes te lo preguntamos.',
    ),
  ],
);

const guiaPausa = GuiaAyuda(
  id: 'pausa',
  rol: RolGuia.ambos,
  orden: 420,
  pantalla: 'Tu cuenta en pausa',
  pasos: [
    PasoAyuda(
      'titulo-licencia',
      'Qué pasa',
      'Aquí dice por qué no puedes empezar viajes nuevos.',
    ),
    PasoAyuda(
      'pagar-mi-plan',
      'Tu pago',
      'Paga o mira cómo va. También si tu cuenta está en otro teléfono.',
    ),
    PasoAyuda(
      'boton-comprobar-licencia',
      'Volver a comprobar',
      'Pregunta otra vez al servidor. Hace falta internet.',
    ),
    PasoAyuda(
      'ver-mis-conductores',
      'Llamar',
      'Los conductores que guardaste siguen ahí, con su teléfono.',
    ),
    PasoAyuda(
      'salir-pausa',
      'Salir',
      'Cierra tu cuenta en este teléfono, sin borrarla. Antes te lo preguntamos.',
    ),
  ],
);

const guiaActualizar = GuiaAyuda(
  id: 'actualizar',
  rol: RolGuia.ambos,
  orden: 430,
  pantalla: 'Actualizar',
  pasos: [
    PasoAyuda(
      'titulo-actualizar',
      'La versión nueva',
      'Casi siempre bajas solo lo que cambió, y el mapa se conserva.',
    ),
    PasoAyuda(
      'peso-version',
      'Cuánto pesa',
      'Míralo antes de gastar datos: la versión no se baja hasta que tú lo digas.',
    ),
    PasoAyuda(
      'bajar-version',
      'Bajar',
      'Si se corta, no pierdes lo bajado: sigue por donde iba.',
    ),
    PasoAyuda(
      'instalar-version',
      'Instalar',
      'Android te pregunta si quieres actualizar. La primera vez también te pide permiso.',
    ),
  ],
);

const guiaPasarApp = GuiaAyuda(
  id: 'pasar_app',
  rol: RolGuia.ambos,
  orden: 440,
  pantalla: 'Pasar la app',
  pasos: [
    PasoAyuda(
      'titulo-pasar',
      'Sin gastar datos',
      'Por Bluetooth o Quick Share no gastas internet. Con otras apps puede que sí.',
    ),
    PasoAyuda(
      'nota-pasar',
      'Qué vas a pasar',
      'Aquí ves cuánto pesa y si va con el mapa de Cuba.',
    ),
    PasoAyuda(
      'pasar-con-mapa',
      'Con el mapa',
      'El otro teléfono lo recibe completo. Antes se prepara aquí y necesita sitio libre.',
    ),
    PasoAyuda(
      'pasar-instalada',
      'Enviarla',
      'Elige cómo mandarla. En el otro teléfono, abre lo recibido y acepta instalar.',
    ),
  ],
);

const guiaNegocios = GuiaAyuda(
  id: 'negocios',
  orden: 450,
  pantalla: 'Negocios',
  pasos: [
    PasoAyuda(
      'campo-buscar-negocio',
      'Busca',
      'Escribe el nombre de un negocio o lo que necesitas, como «ponche».',
    ),
    PasoAyuda(
      'categorias-negocio',
      'Por clase',
      'Toca una para ver solo esos. Toca «Todos» para quitarla.',
    ),
    PasoAyuda(
      'lista-o-mapa',
      'Lista o mapa',
      'Salen del más cerca al más lejos. En el mapa ves dónde están.',
    ),
  ],
);

const guiaNegocio = GuiaAyuda(
  id: 'negocio',
  orden: 460,
  pantalla: 'La ficha de un negocio',
  pasos: [
    PasoAyuda(
      'llamar-negocio',
      'Llama',
      'Pregunta antes de ir: el horario y los precios pueden haber cambiado.',
    ),
    PasoAyuda(
      'como-llegar-negocio',
      'Cómo llegar',
      'Se abre tu app de mapas con el sitio marcado.',
    ),
    PasoAyuda(
      'denunciar-negocio',
      'Si algo está mal',
      'Dinos qué: lo revisa una persona.',
    ),
  ],
);

const guiaPonerNegocio = GuiaAyuda(
  id: 'poner-negocio',
  orden: 470,
  pantalla: 'Poner mi negocio',
  pasos: [
    PasoAyuda(
      'nombre-negocio',
      'El nombre',
      'Como lo conoce la gente. Es lo primero que se ve.',
    ),
    PasoAyuda(
      'cuadros-categoria',
      'Qué es',
      'Elige lo principal. Así te encuentra quien busca eso.',
    ),
    PasoAyuda(
      'sitio-negocio',
      'Dónde está',
      'Toca y mueve el mapa hasta la puerta de tu negocio.',
    ),
    PasoAyuda(
      'anadir-articulo',
      'Lo que ofreces',
      'Pon lo que vendes o haces, con el precio de hoy. Nadie paga en la app: te pagan a ti.',
    ),
    PasoAyuda(
      'seguir-negocio',
      'Sigue',
      'Lo que escribes se guarda en este teléfono. Nadie lo ve hasta que lo mandes y lo revise una persona.',
    ),
  ],
);

const guiaMiNegocio = GuiaAyuda(
  id: 'mi-negocio',
  orden: 480,
  pantalla: 'Mi negocio',
  pasos: [
    PasoAyuda(
      'estado-pago',
      'Cómo está',
      'Aquí dice si la gente lo ve, hasta cuándo y si falta algo.',
    ),
    PasoAyuda(
      'cambiar-datos',
      'Cambia tus datos',
      'El teléfono y el horario cambian al momento. El nombre y el sitio los revisamos antes.',
    ),
    PasoAyuda(
      'precios-igual',
      'Mantenlo al día',
      'Si tus precios no han cambiado, dilo con un toque: los viejos dejan de verse.',
    ),
  ],
);

const guiaMisArticulos = GuiaAyuda(
  id: 'lo-que-vendo',
  orden: 484,
  pantalla: 'Lo que vendo',
  pasos: [
    PasoAyuda(
      'buscar-en-lo-mio',
      'Busca en lo tuyo',
      'Toca un artículo para cambiarle el precio. Si se acabó, apaga su interruptor.',
    ),
    PasoAyuda(
      'anadir-a-mi-lista',
      'Añade más',
      'Sin internet también: se guarda en el teléfono y sale solo.',
    ),
  ],
);

const guiaArticulo = GuiaAyuda(
  id: 'articulo-negocio',
  orden: 486,
  pantalla: 'Añadir o cambiar lo que vendes',
  pasos: [
    PasoAyuda('nombre-articulo', 'Qué es', 'Como lo pediría la gente.'),
    PasoAyuda(
      'precio-articulo',
      'A cómo está',
      'En CUP, sin centavos. Se enseña con su fecha.',
    ),
  ],
);

const guiaOferta = GuiaAyuda(
  id: 'oferta-negocio',
  orden: 490,
  pantalla: 'Poner una oferta',
  pasos: [
    PasoAyuda(
      'texto-oferta',
      'Qué ofreces',
      'Di qué es y a cuánto, en una frase.',
    ),
    PasoAyuda(
      'dia-oferta',
      'Hasta qué día',
      'Ese es el último día que se ve. Después se quita sola.',
    ),
  ],
);

const guiaCerrarNegocio = GuiaAyuda(
  id: 'cerrar-negocio',
  orden: 500,
  pantalla: 'Cerrar unos días',
  pasos: [
    PasoAyuda(
      'cuando-abre',
      'Cuándo vuelves',
      'Ese día tu negocio sale otra vez solo. Si no lo sabes, lo abres tú.',
    ),
    PasoAyuda(
      'cerrar-negocio',
      'Cerrar',
      'Dejas de salir en la búsqueda. No se borra nada.',
    ),
  ],
);

const guiaCatalogo = GuiaAyuda(
  id: 'catalogo',
  orden: 510,
  pantalla: 'Lo que vende un negocio',
  pasos: [
    PasoAyuda(
      'buscar-en-catalogo',
      'Busca aquí',
      'Escribe lo que necesitas, como «aceite».',
    ),
    PasoAyuda(
      'ver-mi-lista',
      'Tu lista',
      'Con «+» apuntas varias cosas y preguntas por todas de una vez.',
    ),
  ],
);

const guiaMiLista = GuiaAyuda(
  id: 'mi-lista',
  orden: 520,
  pantalla: 'Mi lista',
  pasos: [
    PasoAyuda(
      'mandar-lista',
      'Mándala',
      'Se abre el mensaje ya escrito y tú lo envías. No es una compra.',
    ),
    PasoAyuda(
      'vaciar-lista',
      'Empezar de nuevo',
      'Borra la lista. Puedes deshacerlo enseguida.',
    ),
  ],
);

const guiaBorrarCuenta = GuiaAyuda(
  id: 'borrar_cuenta',
  rol: RolGuia.ambos,
  orden: 399,
  pantalla: 'Borrar tu cuenta',
  pasos: [
    PasoAyuda(
      'que-se-borra',
      'Qué se borra',
      'Tus datos, de la app y de este teléfono. Es al momento y no se recupera.',
    ),
    PasoAyuda(
      'que-se-queda',
      'Qué se queda',
      'Lo que hace falta para las cuentas, sin nada que diga quién eres.',
    ),
    PasoAyuda(
      'borrar-cuenta',
      'Borrar',
      'Te lo preguntamos otra vez antes de hacerlo.',
    ),
  ],
);
