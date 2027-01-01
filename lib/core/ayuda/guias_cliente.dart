/// Las pantallas del cliente.
library;

import 'package:soliciviajemoto/core/ayuda/guia.dart';

const guiaInicioCliente = GuiaAyuda(
  id: 'inicio_cliente',
  rol: RolGuia.cliente,
  orden: 100,
  pantalla: 'Inicio del cliente',
  pasos: [
    PasoAyuda(
      'boton-pedir',
      '¿A dónde vas?',
      'Di a qué sitio. Los conductores cercanos te mandan su precio y tú eliges.',
    ),
    PasoAyuda(
      'bandeja-0',
      'Los más cercanos',
      'Toca a uno para ver quién es y pedirle a él.',
    ),
    PasoAyuda(
      'ver-lista',
      'Todos',
      'La lista entera, por distancia y por transporte.',
    ),
    PasoAyuda(
      'servicio-domicilio',
      'Mandar algo',
      'Cambia aquí a domicilio para mandar un paquete.',
    ),
    PasoAyuda(
      'destino-1',
      'Tus conductores',
      'Guarda a los de confianza para llamarlos cuando quieras.',
    ),
  ],
);

const guiaInicioConPedido = GuiaAyuda(
  id: 'inicio_con_pedido',
  rol: RolGuia.cliente,
  orden: 105,
  pantalla: 'Inicio con un pedido en curso',
  pasos: [
    PasoAyuda(
      'boton-pedir',
      'Tu pedido',
      'Toca aquí para volver a él y ver sus precios o tu viaje.',
    ),
    PasoAyuda(
      'pedido-en-curso',
      'Tus viajes',
      'Cada viaje acordado tiene su tarjeta. Tócala para verlo. Ahí mismo llamas o cancelas.',
    ),
    PasoAyuda(
      'ver-lista',
      'Quién hay cerca',
      'Aquí ves la lista de conductores libres cerca de ti.',
    ),
  ],
);

const guiaPunto = GuiaAyuda(
  id: 'punto_mapa',
  rol: RolGuia.cliente,
  orden: 110,
  pantalla: 'Un sitio tocado en el mapa',
  pasos: [
    PasoAyuda(
      'ir-aqui',
      'Ir aquí',
      'Empieza un pedido con este sitio como destino. Con un pedido ya abierto, te lleva a él.',
    ),
    PasoAyuda(
      'estoy-aqui',
      'Estoy aquí',
      'Dile a la app que estás en este punto, cuando el GPS no acierta.',
    ),
    PasoAyuda(
      'recogerme-aqui',
      'Recogerme aquí',
      'Empieza un pedido para que te recojan en este punto.',
    ),
    PasoAyuda(
      'guardar-punto',
      'Guardar',
      'Lo pone en «Mis lugares» para no buscarlo otra vez.',
    ),
  ],
);

const guiaCerca = GuiaAyuda(
  id: 'conductores_cerca',
  rol: RolGuia.cliente,
  orden: 120,
  pantalla: 'Conductores cerca',
  pasos: [
    PasoAyuda(
      'titulo-cerca',
      'Los de cerca',
      'Los conductores libres que se ven ahora, del más cercano al más lejano.',
    ),
    PasoAyuda(
      'cerca-0',
      'Toca uno',
      'Verás dónde está en el mapa y cuánto puede tardar.',
    ),
    PasoAyuda(
      'filtro-distancia',
      'Filtrar',
      'Toca hasta qué distancia mirar y qué transporte. Cambia al momento.',
    ),
    PasoAyuda(
      'boton-pedir',
      'Pedir',
      'Empieza tu pedido: lo ven todos los de cerca y te mandan precios.',
    ),
    PasoAyuda('cerrar-lista', 'Volver', 'Cierra la lista y deja el mapa.'),
  ],
);

const guiaConductor = GuiaAyuda(
  id: 'conductor_elegido',
  rol: RolGuia.cliente,
  orden: 140,
  pantalla: 'Un conductor del mapa',
  pasos: [
    PasoAyuda(
      'tarjeta-transporte',
      'Quién es',
      'Su transporte y lo que puede tardar. El nombre solo sale si lo enseña.',
    ),
    PasoAyuda(
      'pedir-a',
      '¿A dónde te lleva?',
      'Di el sitio. Tu pedido le llega primero. 1 minuto después lo ven los demás.',
    ),
    PasoAyuda(
      'boton-pedir',
      'Pedir',
      'Lo ven todos los conductores de cerca. Con un pedido abierto, te lleva a él.',
    ),
    PasoAyuda(
      'numeros-ficha',
      'Contactar',
      'Si enseña su teléfono, puedes llamarle o mandarle un SMS.',
    ),
    PasoAyuda(
      'ver-en-lista',
      'La lista',
      'Lo enseña entre los demás de cerca.',
    ),
  ],
);

const guiaBuscarLugar = GuiaAyuda(
  id: 'buscar_lugar',
  rol: RolGuia.cliente,
  orden: 150,
  pantalla: 'Buscar un sitio',
  pasos: [
    PasoAyuda(
      'campo-buscar-lugar',
      'Escribe',
      'Nombre, calle o tipo de sitio. Busca en tu teléfono: no gasta datos.',
    ),
    PasoAyuda(
      'boton-buscar-mapa',
      'En el mapa',
      'Señala tú el sitio moviendo el mapa.',
    ),
    PasoAyuda(
      'mis-lugares',
      'Tus lugares',
      'Casa, trabajo y los que guardaste.',
    ),
    PasoAyuda('sitios-cerca', 'Por tipo', 'Hospital, farmacia, parada y más.'),
    PasoAyuda(
      'tipo-hospital',
      'Elige el tipo',
      'Toca uno y salen los sitios de esa clase. Toca el que quieras.',
    ),
  ],
);

const guiaBuscarYPedir = GuiaAyuda(
  id: 'buscar_y_pedir',
  rol: RolGuia.cliente,
  orden: 155,
  pantalla: 'Buscar a dónde vas',
  pasos: [
    PasoAyuda(
      'campo-buscar-lugar',
      'Escribe',
      'Nombre, calle o tipo de sitio. Busca en tu teléfono: no gasta datos.',
    ),
    PasoAyuda(
      'lugar-marcado',
      'El marcado',
      'Es a donde vas. Si no es ese, toca otro.',
    ),
    PasoAyuda(
      'recogida-al-buscar',
      'Dónde te recogen',
      'Tócalo si no estás ahí.',
    ),
    PasoAyuda(
      'pedir-ya',
      'Pedir precios',
      'Los conductores ven tu pedido y te mandan su precio.',
    ),
    PasoAyuda(
      'mas-del-pedido',
      'Hora, transporte o nota',
      'Para cambiarlos antes de pedir.',
    ),
  ],
);

const guiaElegirPunto = GuiaAyuda(
  id: 'elegir_punto',
  orden: 160,
  pantalla: 'Elegir un punto en el mapa',
  pasos: [
    PasoAyuda(
      'sitio-punto',
      'Mueve el mapa',
      'El pin se queda quieto en el centro: pon debajo el sitio que quieres.',
    ),
    PasoAyuda('centrar-punto', 'Tu GPS', 'Lleva el mapa a donde estás.'),
    PasoAyuda(
      'boton-usar-punto',
      'Confirmar',
      'Se queda con el punto que marca el pin. Si no deja, arriba dice por qué.',
    ),
  ],
);

const guiaPedido = GuiaAyuda(
  id: 'pedido',
  rol: RolGuia.cliente,
  orden: 170,
  pantalla: 'Tu pedido',
  pasos: [
    PasoAyuda(
      'corregir-recogida',
      'Dónde te recogen',
      'Abre el mapa para mover el punto de recogida.',
    ),
    PasoAyuda('buscar-destino', 'A dónde vas', 'Busca el destino o cámbialo.'),
    PasoAyuda(
      'opcion-cuando',
      'Cuándo y en qué',
      'Estos cuadros cambian la hora, el transporte y la nota.',
    ),
    PasoAyuda(
      'opcion-referencia',
      'Referencia',
      'Cómo te encuentra: un portal, un comercio, un color. Solo lo ve el conductor que elijas.',
    ),
    PasoAyuda(
      'boton-pedir-ofertas',
      'Pedir precios',
      'Los conductores ven tu pedido y te mandan su precio.',
    ),
  ],
);

const guiaDomicilio = GuiaAyuda(
  id: 'domicilio',
  rol: RolGuia.cliente,
  orden: 175,
  pantalla: 'Mandar un domicilio',
  pasos: [
    PasoAyuda(
      'fichas-tipo',
      'Di qué y a dónde',
      'Los conductores lo ven y te ponen precio. Si es «Otro», te pregunta qué es.',
    ),
    PasoAyuda(
      'seguir-domicilio',
      'Lo que falta',
      'Este botón te lo pregunta de uno en uno. El nombre y el teléfono de quien recibe solo los ve el conductor que elijas.',
    ),
    PasoAyuda(
      'opcion-paga',
      'El envío se paga en la mano',
      'La app no cobra nada.',
    ),
    PasoAyuda(
      'lo-que-ven',
      'Lo que se ve antes',
      'Esto es lo que saben los conductores antes de que elijas a uno.',
    ),
    PasoAyuda('lo-que-no', 'Lo que no se lleva', 'Míralo antes de mandarlo.'),
  ],
);

const guiaEspera = GuiaAyuda(
  id: 'espera',
  rol: RolGuia.cliente,
  orden: 180,
  pantalla: 'Esperando precios',
  pasos: [
    PasoAyuda(
      'cuenta-atras',
      'El tiempo',
      'Lo que le queda abierto a tu pedido. Puedes salir y volver.',
    ),
    PasoAyuda(
      'primer-precio',
      'Los precios',
      'Aquí sale el primero que te manden.',
    ),
    PasoAyuda(
      'llamar-guardado',
      'Los tuyos',
      'Llama a uno de tus guardados sin esperar precios.',
    ),
    PasoAyuda(
      'cambiar-pedido',
      'Cambiar',
      'Corrige tu pedido. El de antes sigue hasta que envíes el nuevo.',
    ),
    PasoAyuda(
      'boton-cancelar-pedido',
      'Cancelar',
      'Los conductores dejan de verlo. Antes te lo preguntamos.',
    ),
  ],
);

const guiaOfertas = GuiaAyuda(
  id: 'ofertas',
  rol: RolGuia.cliente,
  orden: 190,
  pantalla: 'Los precios',
  pasos: [
    PasoAyuda(
      'precio-primera-oferta',
      'Precio y tiempo',
      'Lo que pide cada uno, o «Precio a acordar» si lo hablan antes de subir; debajo, lo que tarda. «Ubicación puesta por el conductor»: el GPS aún no la confirma.',
    ),
    PasoAyuda(
      'elegir-primera',
      'Elegir',
      'Con un toque te quedas con ese conductor y se le avisa. Verás sus datos. Si no hay precio, antes te lo recordamos.',
    ),
    PasoAyuda(
      'mas-opciones',
      'Más opciones',
      'Cambiar el pedido o rechazar los precios.',
    ),
    PasoAyuda('cuenta-atras', 'El tiempo', 'Elige antes de que se acabe.'),
    PasoAyuda(
      'boton-cancelar-pedido',
      'Cancelar',
      'Los conductores dejan de verlo. Antes te lo preguntamos.',
    ),
  ],
);

const guiaViajeCliente = GuiaAyuda(
  id: 'viaje_cliente',
  rol: RolGuia.cliente,
  orden: 200,
  pantalla: 'Tu viaje',
  pasos: [
    PasoAyuda(
      'que-buscar',
      'A quién esperar',
      'Mira la chapa y el transporte antes de subir.',
    ),
    PasoAyuda(
      'acordar-precio',
      'El precio',
      'Sin precio fijado: acuérdenlo antes de subir.',
    ),
    PasoAyuda(
      'boton-llamar',
      'Llamar',
      'Abre tu teléfono con su número. Al lado puedes mandar un SMS. No hace falta internet.',
    ),
    PasoAyuda(
      'boton-compartir',
      'Compartir',
      'Manda a quien tú elijas los datos del viaje. No verá dónde estás.',
    ),
    PasoAyuda(
      'mas-opciones',
      'Más',
      'Terminar el viaje o verlo en tu app de mapas.',
    ),
  ],
);

const guiaDomicilioEnMarcha = GuiaAyuda(
  id: 'domicilio_en_marcha',
  rol: RolGuia.cliente,
  orden: 203,
  pantalla: 'Tu domicilio en camino',
  pasos: [
    PasoAyuda(
      'dale-el-paquete',
      'Dale el paquete',
      'Que toque «Ya tengo el paquete» delante de ti. Desde ahí no se cancela.',
    ),
    PasoAyuda(
      'mandar-codigo',
      'Mándale el código',
      'A quien recibe, no al conductor. Lo dice solo al recibir el paquete.',
    ),
    PasoAyuda(
      'boton-llamar',
      'Llamar',
      'Abre tu teléfono con el número del conductor. No hace falta internet.',
    ),
    PasoAyuda(
      'boton-compartir',
      'Compartir',
      'Manda a quien tú elijas quién lo lleva.',
    ),
    PasoAyuda(
      'boton-cancelar-viaje',
      'Cancelar',
      'Solo antes de que lo recoja. Antes te lo preguntamos.',
    ),
  ],
);

const guiaDomicilioRecibido = GuiaAyuda(
  id: 'domicilio_recibido',
  rol: RolGuia.cliente,
  orden: 206,
  pantalla: 'Tu domicilio entregado',
  pasos: [
    PasoAyuda(
      'cuentas-recibido',
      'Las cuentas',
      'Lo que te trae y lo que le pagas. Se lo dan en la mano.',
    ),
    PasoAyuda(
      'problema-dinero',
      'Si algo no cuadra',
      'Te ayuda a llamarlo o escribirle. La app no guarda ni reclama dinero.',
    ),
    PasoAyuda(
      'boton-guardar-conductor',
      'Guardarlo',
      'Queda en «Conductores» para llamarle otro día.',
    ),
  ],
);

const guiaMisConductores = GuiaAyuda(
  id: 'mis_conductores',
  rol: RolGuia.cliente,
  orden: 210,
  pantalla: 'Mis conductores',
  pasos: [
    PasoAyuda(
      'conductores-o-viajes',
      'Dos listas',
      'Cambia entre tus conductores y tus viajes pasados.',
    ),
    PasoAyuda(
      'buscar-conductor',
      'Buscar uno',
      'Por nombre, teléfono o chapa.',
    ),
    PasoAyuda(
      'primer-guardado',
      'Tus guardados',
      'Desde aquí les llamas. Toca su nombre para ver su ficha, mandarle un SMS o quitarlo.',
    ),
    PasoAyuda(
      'sugerido',
      'El último',
      'Guarda al conductor de tu último viaje con un toque.',
    ),
  ],
);

const guiaMisViajes = GuiaAyuda(
  id: 'mis_viajes',
  rol: RolGuia.cliente,
  orden: 220,
  pantalla: 'Mis viajes',
  pasos: [
    PasoAyuda(
      'conductores-o-viajes',
      'Dos listas',
      'Cambia entre tus conductores y tus viajes pasados.',
    ),
    PasoAyuda(
      'actualizar-viajes',
      'Actualizar',
      'Vuelve a consultar. Hace falta internet.',
    ),
    PasoAyuda(
      'primer-viaje',
      'Un viaje',
      'Tócalo para ver sus datos o pedirlo otra vez.',
    ),
  ],
);

const guiaBuscarConductor = GuiaAyuda(
  id: 'buscar_conductor',
  rol: RolGuia.cliente,
  orden: 230,
  pantalla: 'Buscar conductor',
  pasos: [
    PasoAyuda(
      'campo-buscar-conductor',
      'Escribe',
      'Mientras escribes se mira solo lo que hay en tu teléfono.',
    ),
    PasoAyuda(
      'que-sale',
      'Quién sale',
      'Solo los que enseñan su ficha, y los que ya guardaste.',
    ),
    PasoAyuda(
      'boton-buscar',
      'Buscar',
      'Consulta por internet: por nombre en tu ciudad; por teléfono o chapa, en todas.',
    ),
    PasoAyuda(
      'primer-hallado',
      'El resultado',
      'Desde su tarjeta puedes llamarle o pedirle, según lo que enseñe.',
    ),
  ],
);

const guiaGuardados = GuiaAyuda(
  id: 'guardados_sin_red',
  rol: RolGuia.cliente,
  orden: 240,
  pantalla: 'Llamar a un guardado',
  pasos: [
    PasoAyuda(
      'solo-guardados',
      'En tu teléfono',
      'Son los que guardaste. Se ven sin internet.',
    ),
    PasoAyuda('boton-llamar', 'Llamar', 'Abre tu teléfono con su número.'),
    PasoAyuda('boton-sms', 'SMS', 'Si no contesta, mándale un mensaje.'),
  ],
);

const guiaMisLugares = GuiaAyuda(
  id: 'mis_lugares',
  rol: RolGuia.cliente,
  orden: 250,
  pantalla: 'Mis lugares',
  pasos: [
    PasoAyuda(
      'lugares-guardados',
      'Toca uno',
      'Lo usas como destino. Los tres puntos sirven para cambiarlo o borrarlo.',
    ),
    PasoAyuda(
      'boton-anadir-lugar',
      'Añadir',
      'Guarda otro sitio al que vas a menudo.',
    ),
    PasoAyuda(
      'olvidar-recientes',
      'Borrar recientes',
      'Quita los últimos destinos. Antes te lo preguntamos.',
    ),
  ],
);

const guiaGuardarLugar = GuiaAyuda(
  id: 'guardar_lugar',
  rol: RolGuia.cliente,
  orden: 260,
  pantalla: 'Guardar un lugar',
  pasos: [
    PasoAyuda(
      'clase-casa',
      'Qué es',
      'Casa, trabajo u otro con el nombre que tú pongas.',
    ),
    PasoAyuda('buscar-lugar', 'Por su nombre', 'Búscalo escribiendo.'),
    PasoAyuda('marcar-lugar', 'En el mapa', 'O señálalo tú.'),
    PasoAyuda('boton-guardar-lugar', 'Guardar', 'Queda solo en este teléfono.'),
  ],
);

const guiaPerfilCliente = GuiaAyuda(
  id: 'perfil_cliente',
  rol: RolGuia.cliente,
  orden: 270,
  pantalla: 'Perfil del cliente',
  pasos: [
    PasoAyuda(
      'boton-mis-lugares',
      'Mis lugares',
      'Tu casa, tu trabajo y otros, para pedir más rápido.',
    ),
    PasoAyuda(
      'boton-telefono',
      'Mi teléfono',
      'Lo ve el conductor que elijas, hasta que acabe el viaje.',
    ),
    PasoAyuda(
      'boton-cambiar-tipo',
      'Ganar como conductor',
      'Pon los datos de tu transporte y recibe pedidos.',
    ),
    PasoAyuda(
      'boton-salir',
      'Salir',
      'Se borran tus lugares de este teléfono. Antes te lo preguntamos.',
    ),
    PasoAyuda(
      'boton-borrar-cuenta',
      'Borrar mi cuenta',
      'Para irte del todo. Antes te decimos qué se pierde.',
    ),
  ],
);
