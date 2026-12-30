/// Las pantallas del conductor.
library;

import 'package:soliciviajemoto/core/ayuda/guia.dart';

const guiaTransporte = GuiaAyuda(
  id: 'transporte',
  rol: RolGuia.conductor,
  orden: 25,
  pantalla: 'Tu transporte',
  pasos: [
    PasoAyuda(
      'tipo-moto',
      'Qué llevas',
      'Elige tu transporte. Con «Más…» salen otros.',
    ),
    PasoAyuda(
      'campo-telefono',
      'Tu teléfono',
      'Para que tus clientes puedan llamarte.',
    ),
    PasoAyuda(
      'resumen-transporte',
      'Así te ven',
      'Revisa que coincida con tu transporte.',
    ),
    PasoAyuda(
      'casilla-telefono',
      'Tu permiso',
      'Márcala para poder seguir: tus clientes verán tu número.',
    ),
    PasoAyuda(
      'boton-guardar-transporte',
      'Guardar',
      'Si falta algo, te dice qué.',
    ),
  ],
);

const guiaInicioConductor = GuiaAyuda(
  id: 'inicio_conductor',
  rol: RolGuia.conductor,
  orden: 300,
  pantalla: 'Inicio del conductor',
  pasos: [
    PasoAyuda(
      'titulo-disponible',
      'Tu estado',
      'Aquí ves si los clientes te pueden ver.',
    ),
    PasoAyuda(
      'interruptor-disponible',
      'Disponible o no',
      'Toca aquí para empezar o dejar de recibir pedidos.',
    ),
    PasoAyuda(
      'ofrecer-en-mapa',
      'Di tu precio',
      'Si te interesa el viaje, manda tu precio desde aquí.',
    ),
    PasoAyuda('destino-1', 'Mi día', 'Aquí ves tus viajes del día.'),
    PasoAyuda('destino-2', 'Tu perfil', 'Tus datos, tu transporte y tu plan.'),
  ],
);

const guiaSolicitudes = GuiaAyuda(
  id: 'solicitudes_lista',
  recuerda: 'inicio_conductor',
  rol: RolGuia.conductor,
  orden: 310,
  pantalla: 'Solicitudes en lista',
  pasos: [
    PasoAyuda(
      'titulo-disponible',
      'Tu estado',
      'Aquí ves si los clientes te pueden ver.',
    ),
    PasoAyuda(
      'primera-solicitud',
      'Cada solicitud',
      'Distancia, recogida y destino. Su botón sirve para mandar tu precio.',
    ),
    PasoAyuda('ver-mapa', 'El mapa', 'Vuelve a verlas sobre el mapa.'),
    PasoAyuda('destino-1', 'Mi día', 'Aquí ves tus viajes del día.'),
    PasoAyuda('destino-2', 'Tu perfil', 'Tus datos, tu transporte y tu plan.'),
  ],
);

const guiaOfertar = GuiaAyuda(
  id: 'ofertar',
  rol: RolGuia.conductor,
  orden: 320,
  pantalla: 'Tu oferta',
  pasos: [
    PasoAyuda(
      'campo-precio',
      'Tu precio',
      'Escríbelo, o súbelo y bájalo con los botones de los lados.',
    ),
    PasoAyuda(
      'precios-rapidos',
      'Rápido y moneda',
      'Toca un precio ya hecho, o la moneda para cambiarla.',
    ),
    PasoAyuda(
      'a-acordar',
      'A acordar',
      'Si prefieres hablarlo, el cliente verá «Precio a acordar».',
    ),
    PasoAyuda(
      'llego-en',
      'En cuánto llegas',
      'El cliente lo ve junto a tu precio.',
    ),
    PasoAyuda(
      'boton-enviar-oferta',
      'Enviar',
      'El cliente ve tu oferta. Tu teléfono, solo si te elige.',
    ),
  ],
);

const guiaOfertaEnviada = GuiaAyuda(
  id: 'oferta_enviada',
  rol: RolGuia.conductor,
  orden: 330,
  pantalla: 'Oferta enviada',
  pasos: [
    PasoAyuda(
      'oferta-enviada',
      'Ahora espera',
      'Si el cliente te elige, te avisamos en la app.',
    ),
    PasoAyuda(
      'ver-otras-solicitudes',
      'Seguir mirando',
      'Tu oferta sigue puesta.',
    ),
    PasoAyuda(
      'boton-cambiar-oferta',
      'Cambiar',
      'Manda otro precio u otro tiempo.',
    ),
    PasoAyuda(
      'boton-retirar',
      'Retirar',
      'El cliente deja de verla. Antes te lo preguntamos.',
    ),
  ],
);

const guiaViajeConductor = GuiaAyuda(
  id: 'viaje_conductor',
  rol: RolGuia.conductor,
  orden: 340,
  pantalla: 'Viaje del conductor',
  pasos: [
    PasoAyuda(
      'boton-ya-llegue',
      'Ya llegué',
      'Avisa al cliente. Si parece que estás lejos, antes te pregunta.',
    ),
    PasoAyuda(
      'boton-terminar',
      'Terminar',
      'Guarda el viaje como hecho. Antes te lo preguntamos.',
    ),
    PasoAyuda(
      'acordar-precio',
      'El precio',
      'Sin precio fijado: acuérdenlo antes de subir.',
    ),
    PasoAyuda(
      'boton-llamar',
      'Llamar',
      'Abre tu teléfono con su número. Al lado puedes mandar un SMS.',
    ),
    PasoAyuda(
      'como-llegar',
      'Cómo llegar',
      'Abre tu app de mapas. Puede gastar datos.',
    ),
    PasoAyuda('boton-cancelar-viaje', 'Cancelar', 'Antes te lo preguntamos.'),
    PasoAyuda('mas-opciones', 'Más', 'A dónde va y su nota.'),
  ],
);

const guiaDomicilioConductor = GuiaAyuda(
  id: 'domicilio_conductor',
  rol: RolGuia.conductor,
  orden: 342,
  pantalla: 'Llevar un domicilio',
  pasos: [
    PasoAyuda(
      'boton-ya-lo-tengo',
      'Ya tengo el paquete',
      'Tócalo al recogerlo. Desde ahí nadie lo cancela.',
    ),
    PasoAyuda(
      'no-lo-llevo',
      'No lo llevo',
      'Si no es lo que decía o no puedes. Nos dices por qué.',
    ),
    PasoAyuda(
      'como-llegar',
      'Cómo llegar',
      'Abre tu app de mapas. Puede gastar datos.',
    ),
    PasoAyuda(
      'que-cobrar',
      'Cuánto cobrar',
      'Lo que te da en la mano quien recibe, antes de darle el paquete.',
    ),
    PasoAyuda(
      'boton-entregar',
      'Entregar',
      'Delante de quien recibe: cobras, pides el código y das el paquete.',
    ),
    PasoAyuda(
      'te-ve-venir',
      'Se te ve en el mapa',
      'Quien lo manda te ve hasta que lo entregas. Después, no.',
    ),
  ],
);

const guiaEntregar = GuiaAyuda(
  id: 'entregar',
  rol: RolGuia.conductor,
  orden: 344,
  pantalla: 'Entregar un domicilio',
  pasos: [
    PasoAyuda(
      'entregar-cobro',
      'Primero, cobra',
      'En la mano. La app no cobra nada.',
    ),
    PasoAyuda(
      'teclado-codigo',
      'El código',
      'Lo tiene quien recibe. Con la cuarta cifra se comprueba solo; hay 3 intentos.',
    ),
    PasoAyuda(
      'sin-codigo',
      'Sin código',
      'Entrégalo igual y dinos por qué: quien lo manda lo verá.',
    ),
  ],
);

const guiaDomicilioCuentas = GuiaAyuda(
  id: 'domicilio_cuentas',
  rol: RolGuia.conductor,
  orden: 346,
  pantalla: 'Domicilio entregado',
  pasos: [
    PasoAyuda(
      'cuentas-entrega',
      'Las cuentas',
      'Lo que le llevas a quien lo manda y lo que ganas tú.',
    ),
    PasoAyuda(
      'llegar-a-manda',
      'Llévale el dinero',
      'Abre tu app de mapas hasta donde recogiste el paquete.',
    ),
    PasoAyuda(
      'dinero-dado',
      'Ya se lo diste',
      'Solo lo ves tú, para no olvidarte. Se puede deshacer.',
    ),
  ],
);

const guiaPedirAyuda = GuiaAyuda(
  id: 'pedir_ayuda',
  rol: RolGuia.conductor,
  orden: 347,
  pantalla: 'Necesito ayuda',
  pasos: [
    PasoAyuda(
      'hay-heridos',
      '¿Hay heridos?',
      'Llama antes a emergencias. Funciona sin internet.',
    ),
    PasoAyuda(
      'que-paso',
      'Di qué te pasa',
      'Avisamos a los conductores de cerca que quieren ayudar.',
    ),
    PasoAyuda(
      'sitio-ayuda',
      'Tu sitio',
      'Lo pone el GPS. Si está mal, tócalo y señálalo en el mapa.',
    ),
    PasoAyuda(
      'boton-pedir-ayuda',
      'Espera donde estás',
      'Aquí verás si salió y quién viene.',
    ),
  ],
);

const guiaAyudaEnCamino = GuiaAyuda(
  id: 'ayuda_en_camino',
  rol: RolGuia.conductor,
  orden: 348,
  pantalla: 'Ayuda en el camino',
  pasos: [
    PasoAyuda(
      'pasos-ayuda',
      'Por dónde va',
      'Cambia solo cuando alguien viene, llega y termina.',
    ),
    PasoAyuda(
      'llegue-ayuda',
      'Ya llegué',
      'Tócalo al llegar: se lo decimos a quien te espera.',
    ),
    PasoAyuda(
      'terminar-ayuda',
      'Dilo cuando termine',
      'Así el aviso se cierra. Vale con que lo diga uno de los dos.',
    ),
    PasoAyuda(
      'cancelar-ayuda',
      'Si algo cambia',
      'Tócalo si ya no hace falta o no puedes ir: el otro se entera.',
    ),
    PasoAyuda(
      'hay-heridos',
      '¿Hay heridos?',
      'Llama a emergencias. Funciona sin internet.',
    ),
  ],
);

const guiaAyudar = GuiaAyuda(
  id: 'ayudar',
  rol: RolGuia.conductor,
  orden: 349,
  pantalla: 'Alguien necesita ayuda cerca',
  pasos: [
    PasoAyuda(
      'ayudar-que',
      'Qué le pasa y a cuánto está',
      'El sitio es aproximado. El exacto lo verás si dices que vas.',
    ),
    PasoAyuda(
      'voy-a-ayudar',
      'Si puedes ir',
      'Se lo decimos y te ve venir. Si dos lo tocan, va el primero.',
    ),
    PasoAyuda(
      'ahora-no',
      'Si no puedes',
      'No se lo decimos a nadie, y ese aviso no te vuelve a salir.',
    ),
  ],
);

const guiaMiDia = GuiaAyuda(
  id: 'mi_dia',
  rol: RolGuia.conductor,
  orden: 350,
  pantalla: 'Mi día',
  pasos: [
    PasoAyuda(
      'resumen-hoy',
      'Hoy',
      'La suma de los precios acordados o apuntados. Los viajes a acordar cuentan, pero no suman hasta que apuntes lo cobrado.',
    ),
    PasoAyuda('resumen-semana', 'La semana', 'Lo mismo desde el lunes.'),
    PasoAyuda(
      'actualizar-mi-dia',
      'Actualizar',
      'Vuelve a consultar. Hace falta internet.',
    ),
    PasoAyuda(
      'primer-viaje',
      'Tus viajes',
      'Primero los que esperan precio. Toca uno para apuntarlo o ver sus datos.',
    ),
  ],
);

const guiaPerfilConductor = GuiaAyuda(
  id: 'perfil_conductor',
  rol: RolGuia.conductor,
  orden: 360,
  pantalla: 'Perfil del conductor',
  pasos: [
    PasoAyuda(
      'boton-mi-licencia',
      'Mi plan',
      'Si es gratis, si toca pagar o si está en pausa.',
    ),
    PasoAyuda(
      'boton-datos-conductor',
      'Tu transporte',
      'Cambia tus datos y tu teléfono.',
    ),
    PasoAyuda(
      'interruptor-domicilios',
      'Domicilios',
      'Encendido, te salen con las solicitudes. Apagado, solo ves viajes.',
    ),
    PasoAyuda(
      'interruptor-ayudar',
      'Avisos de ayuda',
      'Te avisamos si un conductor cercano necesita ayuda y estás disponible.',
    ),
    PasoAyuda(
      'interruptor-ficha',
      'Mi ficha',
      'Encendida, los clientes te encuentran y ven tu nombre y tu transporte. Al encenderla, primero ves cómo quedará.',
    ),
    PasoAyuda(
      'interruptor-guardarme',
      'Que me guarden',
      'Clientes de otros viajes te ven en su lista. Si lo apagas, sales de ella.',
    ),
    PasoAyuda(
      'interruptor-chapa',
      'Mi chapa',
      'Encendido, se ve en tu ficha y te buscan por ella.',
    ),
    PasoAyuda(
      'interruptor-telefono',
      'Mi teléfono',
      'Encendido, cualquier cliente lo ve en tu ficha y te busca por él. Apagado, solo quien te elige.',
    ),
    PasoAyuda(
      'interruptor-tarifa',
      'Enseñar tarifa',
      'Encendido, se ve en tu ficha.',
    ),
    PasoAyuda(
      'poner-tarifa',
      'Mi tarifa',
      'Una referencia en tu ficha; no obliga.',
    ),
    PasoAyuda(
      'boton-cambiar-tipo',
      'Volver a cliente',
      'Dejas de recibir solicitudes. Antes te lo preguntamos.',
    ),
    PasoAyuda(
      'boton-salir',
      'Salir',
      'Sales de tu cuenta en este teléfono y dejas de recibir solicitudes. Antes te lo preguntamos.',
    ),
  ],
);

const guiaFicha = GuiaAyuda(
  id: 'ficha_publica',
  rol: RolGuia.conductor,
  orden: 370,
  pantalla: 'Tu ficha pública',
  pasos: [
    PasoAyuda(
      'previa-ficha',
      'Así te ven',
      'Lo que sale cuando un cliente te encuentra. Solo te encuentran por lo que se ve aquí.',
    ),
    PasoAyuda(
      'interruptor-previa-telefono',
      'Tu teléfono',
      'Decide si cualquiera puede verlo. Apagado, solo quien te elige.',
    ),
    PasoAyuda(
      'interruptor-previa-tarifa',
      'Tu tarifa',
      'Decide si se ve tu tarifa.',
    ),
    PasoAyuda(
      'activar-ficha',
      'Activar',
      'Desde ese momento te pueden encontrar. Se apaga cuando quieras en tu perfil.',
    ),
    PasoAyuda('cerrar-ficha', 'Salir de aquí', 'Cierra sin cambiar nada más.'),
  ],
);

const guiaTarifa = GuiaAyuda(
  id: 'tarifa',
  rol: RolGuia.conductor,
  orden: 375,
  pantalla: 'Tarifa orientativa',
  pasos: [
    PasoAyuda(
      'campo-tarifa',
      'El importe',
      'Lo que sueles cobrar. Debajo eliges la moneda.',
    ),
    PasoAyuda(
      'forma-tarifa',
      'Por viaje o por km',
      'Di a qué corresponde ese importe.',
    ),
    PasoAyuda(
      'interruptor-pantalla-tarifa',
      'Quién la ve',
      'Decide si se ve tu tarifa. Con la ficha apagada no la ve nadie.',
    ),
    PasoAyuda(
      'guardar-tarifa',
      'Guardar',
      'Es una referencia en tu ficha; no obliga.',
    ),
  ],
);

const guiaPlan = GuiaAyuda(
  id: 'mi_plan',
  rol: RolGuia.conductor,
  orden: 380,
  pantalla: 'Mi plan',
  pasos: [
    PasoAyuda(
      'titulo-plan',
      'Cómo vas',
      'Si hoy es gratis o hasta cuándo tienes para pagar.',
    ),
    PasoAyuda(
      'mi-uso',
      'Lo que se cuenta',
      'Tus viajes y los clientes que tocan «Llamar» o «SMS».',
    ),
    PasoAyuda(
      'boton-comprobar-licencia',
      'Volver a comprobar',
      'Pregunta otra vez al servidor. Hace falta internet.',
    ),
  ],
);

const guiaPagar = GuiaAyuda(
  id: 'pagar_plan',
  rol: RolGuia.conductor,
  orden: 382,
  pantalla: 'Tu pago: prepara',
  pasos: [
    PasoAyuda(
      'resumen-pago',
      'Cuánto y cuándo',
      'Lo que cuesta tu plan y hasta cuándo tienes para pagarlo.',
    ),
    PasoAyuda(
      'pasos-pago',
      'Qué va a pasar',
      'Pagas en Transfermóvil, vuelves aquí y nos dices. Si se apaga el teléfono, sigues donde ibas.',
    ),
    PasoAyuda(
      'otras-formas',
      'De otra forma',
      'Llamando a un código, sin internet, o desde otro teléfono con un QR.',
    ),
    PasoAyuda(
      'ya-esta-pagado',
      'Si ya pagaste',
      'Toca aquí tú, o si pagó otra persona por ti. No pagues dos veces.',
    ),
    PasoAyuda(
      'empezar-a-pagar',
      'Empezar',
      'Te lleva a los datos para copiar. Aquí nunca te pedimos el PIN.',
    ),
  ],
);

const guiaPagarSinRed = GuiaAyuda(
  id: 'pagar_sin_red',
  rol: RolGuia.conductor,
  orden: 383,
  pantalla: 'Tu pago: sin internet',
  pasos: [
    PasoAyuda(
      'tarjeta-vista',
      'La tarjeta puede ser vieja',
      'Es la última que viste con internet. La guardamos 7 días; después hay que conectarse.',
    ),
    PasoAyuda(
      'tarjeta-guardada',
      'Cuánto y a quién',
      'Lo que cuesta tu plan y a nombre de quién va la tarjeta.',
    ),
    PasoAyuda(
      'pagar-por-codigo',
      'Pagar por código',
      'Llamas a un código y pagas sin gastar datos. Solo hace falta cobertura.',
    ),
    PasoAyuda(
      'ver-tarjeta-hoy',
      'La tarjeta de hoy',
      'Si te conectas un momento, tócalo antes de pagar: así sabes que no cambió.',
    ),
    PasoAyuda(
      'ya-esta-pagado',
      'Si ya pagaste',
      'Toca aquí tú, o si pagó otra persona por ti. No pagues dos veces.',
    ),
  ],
);

const guiaRellenar = GuiaAyuda(
  id: 'pago_rellenar',
  rol: RolGuia.conductor,
  orden: 384,
  pantalla: 'Tu pago: rellena',
  pasos: [
    PasoAyuda(
      'asi-se-rellena',
      'Así se rellena',
      'Los mismos nombres y el mismo orden que en Transfermóvil. Copia uno, pégalo allí y vuelve por el siguiente.',
    ),
    PasoAyuda(
      'casilla-movil',
      'Las dos casillas',
      'Márcalas allí. Con la primera sabemos que eres tú; con la segunda nadie ve tu saldo.',
    ),
    PasoAyuda(
      'otro-banco',
      'Otro banco',
      'Si te viene mejor, hay otra tarjeta donde pagar.',
    ),
    PasoAyuda(
      'abrir-transfermovil',
      'Transfermóvil',
      'La abrimos y tú pagas allí. Nosotros no hacemos la transferencia.',
    ),
    PasoAyuda(
      'ya-termine',
      'Al terminar',
      'Tócalo cuando acabes. Te preguntamos si llegaste a pagar.',
    ),
  ],
);

const guiaOtroTelefono = GuiaAyuda(
  id: 'pago_otro_telefono',
  rol: RolGuia.conductor,
  orden: 385,
  pantalla: 'Tu pago: desde otro teléfono',
  pasos: [
    PasoAyuda(
      'qr-pago',
      'El QR',
      'Lleva la tarjeta donde se paga y el móvil a confirmar. Nada tuyo, ni el importe.',
    ),
    PasoAyuda(
      'pasos-otro',
      'Qué hace el otro',
      'Escanea, escribe el monto y paga. El SMS le llega a su teléfono: pídeselo.',
    ),
    PasoAyuda(
      'datos-a-mano',
      'Si no lee el QR',
      'Que ponga estos datos a mano en Transfermóvil. Es lo mismo.',
    ),
    PasoAyuda(
      'ya-esta-pagado',
      'Cuando haya pagado',
      'Tócalo y pon el número de su SMS. Si no lo tienes, avísanos igual.',
    ),
  ],
);

const guiaCodigo = GuiaAyuda(
  id: 'pago_codigo',
  rol: RolGuia.conductor,
  orden: 386,
  pantalla: 'Tu pago: por código',
  pasos: [
    PasoAyuda(
      'elegir-banco',
      'Tu banco',
      'El de tu tarjeta, de donde sale el dinero. El código cambia según el banco.',
    ),
    PasoAyuda(
      'copiar-codigo',
      'Lo que te va a pedir',
      'La tarjeta, el monto y el móvil a confirmar. Cópialos o apúntalos.',
    ),
    PasoAyuda(
      'pasos-codigo',
      'En orden',
      'Primero entras, después transfieres y al final sales.',
    ),
    PasoAyuda(
      'marcar',
      'Marcar',
      'Ponemos el código en el teléfono y tú tocas llamar. No gasta datos.',
    ),
  ],
);

const guiaAvisar = GuiaAyuda(
  id: 'pago_avisar',
  rol: RolGuia.conductor,
  orden: 388,
  pantalla: 'Tu pago: avisa',
  pasos: [
    PasoAyuda(
      'si-pague',
      'Sí, pagué',
      'Nos avisas y buscamos tu pago, aunque todavía no te llegue el SMS.',
    ),
    PasoAyuda('no-pague', 'No', 'Vuelves a los datos para pagar.'),
    PasoAyuda(
      'no-se',
      'No sé',
      'Si se cortó o dio error, no pagues otra vez: te ayudamos a buscarlo.',
    ),
  ],
);

const guiaNoSe = GuiaAyuda(
  id: 'pago_no_se',
  rol: RolGuia.conductor,
  orden: 389,
  pantalla: 'Tu pago: no sé si pagué',
  pasos: [
    PasoAyuda(
      'buscar-pago',
      'Buscar mi pago',
      'Pides un SMS con tus 10 últimas operaciones: ahí sale si se pagó. No gasta datos.',
    ),
    PasoAyuda(
      'ahora-no',
      'No puedo ahora',
      'Lo dejas para luego. Nosotros también lo buscamos y te lo recordamos una vez.',
    ),
    PasoAyuda(
      'pasos-luego',
      'Cuándo buscarlo',
      'Cuándo te avisa el teléfono y qué hacer entonces. No pagues otra vez hasta saberlo.',
    ),
    PasoAyuda(
      'pegar-sms',
      'Si te llegó un SMS',
      'Cópialo de tus mensajes y pégalo: así lo encontramos antes.',
    ),
    PasoAyuda(
      'pedir-ayuda',
      'Si no te sale',
      'Habla con una persona. El mensaje ya va escrito y tú lo envías.',
    ),
  ],
);

const guiaConfirmar = GuiaAyuda(
  id: 'pago_confirmar',
  rol: RolGuia.conductor,
  orden: 390,
  pantalla: 'Tu pago: confirma',
  pasos: [
    PasoAyuda(
      'estado-pago',
      'Cómo va',
      'En qué está tu pago y si tienes que hacer algo.',
    ),
    PasoAyuda(
      'pegar-sms',
      'Si te llegó el SMS',
      'Cópialo de tus mensajes y pégalo. Así lo encontramos antes.',
    ),
    PasoAyuda(
      'buscar-pago',
      'Si no te llegó',
      'Pide un SMS con tus 10 últimas operaciones: ahí sale tu pago.',
    ),
    PasoAyuda(
      'corregir-numero',
      'Corregir el número',
      'Si lo escribiste mal, cámbialo. No empieza otro pago.',
    ),
    PasoAyuda(
      'pedir-ayuda',
      'Hablar con una persona',
      'Con el mensaje ya escrito: tú lo envías. No mandes nunca tu PIN ni tu tarjeta.',
    ),
  ],
);

const guiaNumeroPago = GuiaAyuda(
  id: 'pago_numero',
  rol: RolGuia.conductor,
  orden: 391,
  pantalla: 'Tu pago: tu SMS o tu número',
  pasos: [
    PasoAyuda(
      'pasos-pegar',
      'Cómo se copia',
      'En tus mensajes, deja el dedo sobre el de PAGOxMOVIL y toca «Copiar».',
    ),
    PasoAyuda(
      'numero-transaccion',
      'El número',
      'También puedes escribirlo. Está al final del SMS, junto a «Nro. Transaccion».',
    ),
    PasoAyuda(
      'no-lo-tengo',
      'Si no lo tienes',
      'No pasa nada: hay otra forma de encontrarlo.',
    ),
    PasoAyuda(
      'pedir-ayuda',
      'Si no te sale',
      'Habla con una persona. El mensaje ya va escrito y tú lo envías.',
    ),
  ],
);

const guiaBuscarPago = GuiaAyuda(
  id: 'pago_buscar',
  rol: RolGuia.conductor,
  orden: 392,
  pantalla: 'Tu pago: buscarlo',
  pasos: [
    PasoAyuda(
      'pasos-buscar',
      'Tus últimas operaciones',
      'Llamas a un código y te llega un SMS con las 10 últimas. Buscamos la tuya.',
    ),
    PasoAyuda(
      'marcar',
      'Marcar',
      'Ponemos el código y tú tocas llamar. No gasta datos.',
    ),
    PasoAyuda(
      'buscar-luego',
      'Si no contesta',
      'Prueba más tarde: el teléfono te lo recuerda una vez.',
    ),
    PasoAyuda(
      'pegar-sms',
      'Si ya te llegó',
      'Pega el mensaje aquí y lo miramos igual.',
    ),
    PasoAyuda(
      'pedir-ayuda',
      'Si no te sale',
      'Habla con una persona. El mensaje ya va escrito y tú lo envías.',
    ),
  ],
);

const guiaSms = GuiaAyuda(
  id: 'sms_pago',
  rol: RolGuia.conductor,
  orden: 393,
  pantalla: 'Tu pago',
  pasos: [
    PasoAyuda(
      'sms-mensaje',
      'Tu SMS',
      'Qué pasó con el mensaje de tu pago. Android te pregunta y tú decides si lo leemos.',
    ),
    PasoAyuda(
      'sms-datos',
      'Lo que leímos',
      'Compara el importe y la fecha con lo que pagaste. Tu saldo no lo guardamos.',
    ),
    PasoAyuda(
      'sms-es-mio',
      'Es el mío',
      'Mandamos tu número de transacción para encontrar tu pago.',
    ),
    PasoAyuda(
      'sms-pegar',
      'Pegar mi SMS',
      'Copia el mensaje de PAGOxMOVIL y pégalo tú. Sirve igual.',
    ),
    PasoAyuda(
      'sms-buscar',
      'Buscar tu pago',
      'Pide un SMS con tus 10 últimas operaciones: ahí sale.',
    ),
  ],
);

const guiaMisPagos = GuiaAyuda(
  id: 'mis_pagos',
  rol: RolGuia.conductor,
  orden: 394,
  pantalla: 'Mis pagos',
  pasos: [
    PasoAyuda(
      'grupo-sin-mandar',
      'Sin mandar',
      'Lo que solo está en tu teléfono. Tócalo para terminarlo. No pagues otra vez.',
    ),
    PasoAyuda(
      'mandar-ahora',
      'Mandar ahora',
      'Sale solo al volver internet. Con esto pruebas ya.',
    ),
    PasoAyuda(
      'pagos-de-antes',
      'Los de antes',
      'Todos tus pagos, con cómo va cada uno y su número de aviso.',
    ),
  ],
);

const guiaAyudaPago = GuiaAyuda(
  id: 'ayuda_pago',
  rol: RolGuia.conductor,
  orden: 395,
  pantalla: 'Ayuda con mi pago',
  pasos: [
    PasoAyuda(
      'canales-ayuda',
      'Con quién hablar',
      'Toca uno y se abre su app o el teléfono. Mira el horario antes.',
    ),
    PasoAyuda(
      'canales-luego',
      'Lo que pide internet',
      'WhatsApp y Telegram se podrán tocar cuando te conectes.',
    ),
    PasoAyuda(
      'texto-ayuda',
      'El mensaje',
      'Ya va escrito para encontrar tu pago. Tú lo envías. No añadas nunca tu PIN ni tu tarjeta.',
    ),
  ],
);

const guiaNumero = GuiaAyuda(
  id: 'comprobar_numero',
  rol: RolGuia.conductor,
  orden: 396,
  pantalla: 'Comprueba tu número',
  pasos: [
    PasoAyuda(
      'titulo-numero',
      'Cómo va',
      'Si falta tu SMS, si se está revisando o si ya está comprobado.',
    ),
    PasoAyuda(
      'abrir-mensajes',
      'El SMS',
      'Se abren tus mensajes con todo escrito: solo toca «Enviar». Cuesta un SMS normal.',
    ),
    PasoAyuda(
      'ya-lo-mande',
      'Ya lo mandé',
      'Te dice qué pasa después. No hace falta mandarlo dos veces.',
    ),
    PasoAyuda(
      'comprobar-otra-vez',
      'Comprobar otra vez',
      'Pregunta otra vez al servidor. Hace falta internet.',
    ),
  ],
);

const guiaInvitar = GuiaAyuda(
  id: 'invitar',
  rol: RolGuia.conductor,
  orden: 397,
  pantalla: 'Invitar',
  pasos: [
    PasoAyuda(
      'tu-codigo',
      'Tu código',
      'Quien se registre y lo ponga cuenta para ti cuando haga sus viajes.',
    ),
    PasoAyuda(
      'mandar-whatsapp',
      'Mandarlo',
      'Se abre ya escrito y tú eliges a quién. La app no manda nada sola.',
    ),
  ],
);

const guiaNivel = GuiaAyuda(
  id: 'mi_nivel',
  rol: RolGuia.conductor,
  orden: 376,
  pantalla: 'Mi nivel',
  pasos: [
    PasoAyuda(
      'nivel-camino',
      'Haz viajes',
      'Con tus viajes, o invitando a otros, subes de nivel.',
    ),
    PasoAyuda(
      'nivel-falta',
      'Subes de nivel',
      'Aquí ves cuánto te falta para el siguiente.',
    ),
    PasoAyuda(
      'nivel-tienes',
      'Lo que te da',
      'Subir añade ventajas. Nadie empieza con menos para trabajar.',
    ),
  ],
);

const guiaPonerCodigo = GuiaAyuda(
  id: 'poner_codigo',
  rol: RolGuia.conductor,
  orden: 398,
  pantalla: '¿Te invitó alguien?',
  pasos: [
    PasoAyuda(
      'campo-codigo',
      'Su código',
      'El que te dio quien te invitó. A ti no te cuesta nada.',
    ),
    PasoAyuda(
      'boton-usar-codigo',
      'Usarlo',
      'Si no está bien, te lo dice y lo corriges. Sin código, sigue sin él.',
    ),
  ],
);

const guiaActividades = GuiaAyuda(
  id: 'actividades',
  rol: RolGuia.conductor,
  orden: 530,
  pantalla: 'Actividades',
  pasos: [
    PasoAyuda(
      'hoy-o-semana',
      'Dónde va a haber gente',
      'Fiestas, juegos y ferias cerca de ti. No te prometen clientes: tú decides si te conviene ir.',
    ),
    PasoAyuda(
      'actividades-en-mapa',
      'En tu mapa',
      'Las de hoy salen como puntos. No gasta datos: usa la lista guardada.',
    ),
    PasoAyuda(
      'proponer-actividad',
      'Propón una',
      'Si sabes de algo, dilo. La miramos antes de ponerla.',
    ),
  ],
);

const guiaActividad = GuiaAyuda(
  id: 'actividad',
  rol: RolGuia.conductor,
  orden: 540,
  pantalla: 'Una actividad',
  pasos: [
    PasoAyuda(
      'avisarme-antes',
      'Avisarme antes',
      'El teléfono te avisa aunque no tengas internet. Puede tardar unos minutos.',
    ),
    PasoAyuda(
      'como-llegar',
      'Cómo llegar',
      'Pinta el camino y te sigue. Funciona sin internet.',
    ),
  ],
);

const guiaProponer = GuiaAyuda(
  id: 'proponer_actividad',
  rol: RolGuia.conductor,
  orden: 550,
  pantalla: 'Proponer una actividad',
  pasos: [
    PasoAyuda(
      'campo-que-es',
      'Qué es',
      'Un nombre corto. Lo que escribes se guarda solo, aunque salgas.',
    ),
    PasoAyuda(
      'punto-propuesta',
      'Dónde es',
      'Mueve el mapa hasta el sitio. Es el punto al que irán los demás.',
    ),
    PasoAyuda(
      'mandar-propuesta',
      'Mandarla',
      'La revisa una persona. Sin internet se queda guardada y sale sola después.',
    ),
  ],
);

const guiaPropuesta = GuiaAyuda(
  id: 'mi_propuesta',
  rol: RolGuia.conductor,
  orden: 560,
  pantalla: 'Tu propuesta',
  pasos: [
    PasoAyuda(
      'estado-propuesta',
      'Cómo va',
      'Si falta mandarla, si la estamos revisando o por qué no se publicó.',
    ),
    PasoAyuda(
      'corregir-propuesta',
      'Corregirla',
      'Cambias lo que haga falta sin escribirla otra vez.',
    ),
    PasoAyuda('dejar-propuesta', 'Dejarla', 'Se quita y nadie la ve.'),
  ],
);
