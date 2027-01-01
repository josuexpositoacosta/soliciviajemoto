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
  pantalla: 'Solicitudes',
  pasos: [
    PasoAyuda(
      'titulo-disponible',
      'Tu estado',
      'Aquí ves si los clientes te pueden ver.',
    ),
    PasoAyuda(
      'interruptor-disponible',
      'Disponible o no',
      'Toca aquí para empezar o dejar de recibir pedidos. Si el GPS no llega, di dónde estás en el mapa.',
    ),
    PasoAyuda(
      'ofrecer-en-mapa',
      'Dar precio',
      'Si te interesa, toca aquí. Si no, pasa a la siguiente.',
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
      'primera-solicitud',
      'Cada solicitud',
      'A cuánto está y por qué zona va. Tócala para verla y dar precio. El sitio exacto lo ves si te eligen.',
    ),
    PasoAyuda('ver-mapa', 'El mapa', 'Vuelve a verlas de una en una.'),
    PasoAyuda('destino-1', 'Mi día', 'Aquí ves tus viajes del día.'),
    PasoAyuda('destino-2', 'Tu perfil', 'Tus datos, tu transporte y tu plan.'),
  ],
);

const guiaOfertar = GuiaAyuda(
  id: 'ofertar',
  rol: RolGuia.conductor,
  orden: 320,
  pantalla: 'Dar precio',
  pasos: [
    PasoAyuda(
      'campo-precio',
      'Tu precio',
      'Escríbelo, o súbelo y bájalo con los botones de los lados.',
    ),
    PasoAyuda(
      'precios-rapidos',
      'Precios rápidos',
      'Toca un precio ya hecho. La moneda también se cambia tocándola.',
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
      'El cliente ve tu precio, tu nombre y tu transporte.',
    ),
  ],
);

const guiaOfertaEnviada = GuiaAyuda(
  id: 'oferta_enviada',
  rol: RolGuia.conductor,
  orden: 330,
  pantalla: 'Precio enviado',
  pasos: [
    PasoAyuda(
      'oferta-enviada',
      'Ahora espera',
      'Si el cliente te elige, te avisamos en la app.',
    ),
    PasoAyuda(
      'ver-otras-solicitudes',
      'Seguir mirando',
      'Tu precio sigue puesto.',
    ),
    PasoAyuda(
      'boton-cambiar-oferta',
      'Cambiar',
      'Manda otro precio u otro tiempo.',
    ),
    PasoAyuda(
      'boton-retirar',
      'Retirar',
      'El cliente deja de verlo. Antes te lo preguntamos.',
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
      'Avisa al cliente. Después el mismo botón termina el viaje.',
    ),
    PasoAyuda(
      'acordar-precio',
      'El precio',
      'Sin precio fijado: acuérdenlo antes de subir.',
    ),
    PasoAyuda(
      'como-llegar',
      'Cómo llegar',
      'Abre tu app de mapas. Puede gastar datos.',
    ),
    PasoAyuda(
      'boton-llamar',
      'Llamar',
      'Abre tu teléfono con su número. Al lado puedes mandar un SMS.',
    ),
    PasoAyuda(
      'boton-cancelar-viaje',
      'Cancelar',
      'Antes te lo preguntamos. En «Más», a dónde va y su nota.',
    ),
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
      'que-recibes',
      'Qué acepto',
      'Domicilios: te salen con las solicitudes. Avisos de ayuda: te avisamos si un conductor cercano la necesita.',
    ),
    PasoAyuda(
      'visibilidad',
      'Mi ficha',
      'Que me encuentren: ven tu nombre y transporte, y tu chapa y tu teléfono si los enciendes. Que me guarden: quien viajó contigo te tiene en su lista.',
    ),
    PasoAyuda(
      'boton-datos-conductor',
      'Tu transporte',
      'Cambia tus datos y tu teléfono.',
    ),
    PasoAyuda(
      'boton-salir',
      'Cliente, salir o borrar',
      'Con «Volver a cliente» o «Salir» dejas de recibir solicitudes. «Borrar mi cuenta», al final, es para irte del todo.',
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
  orden: 381,
  pantalla: 'Tu pago: tu banco',
  pasos: [
    PasoAyuda(
      'resumen-pago',
      'Cuánto y cuándo',
      'Lo que cuesta tu plan y hasta cuándo tienes para pagarlo.',
    ),
    PasoAyuda(
      'elegir-banco',
      'Tu banco',
      'El de tu tarjeta, de donde sale el dinero. Los pasos cambian según el banco. Si no lo sabes, toca «Otro».',
    ),
    PasoAyuda(
      'otras-formas',
      'De otra forma',
      'Copiar los datos, pagar desde otro teléfono o decir que ya está pagado.',
    ),
  ],
);

const guiaFormas = GuiaAyuda(
  id: 'pago_formas',
  rol: RolGuia.conductor,
  orden: 382,
  pantalla: 'Tu pago: cómo pagar',
  pasos: [
    PasoAyuda(
      'cambiar-pago',
      'Cambiar',
      'Si te equivocaste de banco, tócalo.',
    ),
    PasoAyuda(
      'pagar-con-app',
      'Con Transfermóvil',
      'Te decimos cada paso mientras pagas allí.',
    ),
    PasoAyuda(
      'pagar-por-codigo',
      'Por código',
      'Llamas a un código y contestas. Sin internet: solo hace falta cobertura.',
    ),
    PasoAyuda(
      'formas-de-pagar',
      'Otras formas',
      'Copiar los datos, un QR para otro teléfono u otra tarjeta nuestra.',
    ),
    PasoAyuda(
      'ya-esta-pagado',
      'Si ya pagaste',
      'Toca aquí tú, o si pagó otra persona por ti. No pagues dos veces.',
    ),
  ],
);

const guiaResumen = GuiaAyuda(
  id: 'pago_resumen',
  rol: RolGuia.conductor,
  orden: 383,
  pantalla: 'Tu pago: esto vas a hacer',
  pasos: [
    PasoAyuda(
      'cambiar-pago',
      'Con qué pagas',
      'Recordamos tu banco y la forma. Si quieres otra, toca «Cambiar».',
    ),
    PasoAyuda(
      'pasos-pago',
      'Lo que vas a hacer',
      'Todos los pasos, en orden. Si se apaga el teléfono, sigues por donde ibas.',
    ),
    PasoAyuda(
      'abrir-transfermovil',
      'Abrir Transfermóvil',
      'Copiamos la tarjeta y la abrimos. Tú pagas allí: nosotros no hacemos la transferencia.',
    ),
    PasoAyuda(
      'empezar-a-pagar',
      'Empezar',
      'Te ponemos cada código y tú tocas llamar.',
    ),
  ],
);

const guiaRellenar = GuiaAyuda(
  id: 'pago_rellenar',
  rol: RolGuia.conductor,
  orden: 384,
  pantalla: 'Tu pago: paso a paso',
  pasos: [
    PasoAyuda(
      'paso-y-flechas',
      'Por dónde vas',
      'Con las flechas cambias de paso si aquí vas por otro.',
    ),
    PasoAyuda(
      'asi-se-rellena',
      'Lo que se rellena',
      'Los mismos nombres y el mismo orden que en tu banco. En amarillo, lo que toca.',
    ),
    PasoAyuda(
      'datos-para-copiar',
      'Los datos',
      'Toca uno para copiarlo y pégalo en Transfermóvil.',
    ),
    PasoAyuda(
      'abrir-transfermovil',
      'Copiar y volver',
      'Copia el dato de este paso y te lleva otra vez a Transfermóvil.',
    ),
    PasoAyuda(
      'ya-termine',
      'Ya pagué',
      'Tócalo cuando hayas terminado allí. Antes de avisarnos te preguntamos.',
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
      'datos-a-mano',
      'Si no lee el QR',
      'Que ponga estos datos a mano en Transfermóvil. El monto hay que escribirlo siempre.',
    ),
    PasoAyuda(
      'ya-esta-pagado',
      'Cuando haya pagado',
      'Tócalo y pega su SMS. Si no lo tienes, avísanos igual.',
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
      'tramos-codigo',
      'En orden',
      'Primero entras en tu banco, después transfieres y al final sales.',
    ),
    PasoAyuda(
      'lo-que-vera',
      'Lo que vas a ver',
      'El teléfono con el código puesto: toca llamar. Después contestas en la ventana que sale.',
    ),
    PasoAyuda(
      'copiar-codigo',
      'Lo que te va a pedir',
      'Toca un dato para copiarlo. La tarjeta ya va copiada al marcar.',
    ),
    PasoAyuda(
      'marcar',
      'Marcar',
      'Ponemos el código en el teléfono y tú tocas llamar. No gasta datos.',
    ),
    PasoAyuda(
      'no-entro',
      'Si se cerró',
      'La ventana se cierra sola si tardas, y el banco te saca solo al rato. Entra otra vez: eso no es haber pagado.',
    ),
  ],
);

const guiaPagarSinRed = GuiaAyuda(
  id: 'pagar_sin_red',
  rol: RolGuia.conductor,
  orden: 387,
  pantalla: 'Tu pago: sin internet',
  pasos: [
    PasoAyuda(
      'tarjeta-vista',
      'La tarjeta puede ser vieja',
      'Es la última que viste con internet. La guardamos 7 días; después hay que conectarse.',
    ),
    PasoAyuda(
      'ver-tarjeta-hoy',
      'La tarjeta de hoy',
      'Si te conectas un momento, tócalo antes de pagar: así sabes que no cambió.',
    ),
    PasoAyuda(
      'pagar-por-codigo',
      'Pagar por código',
      'Llamas a un código y pagas sin gastar datos. Solo hace falta cobertura.',
    ),
    PasoAyuda(
      'otras-formas',
      'De otra forma',
      'También para decir que ya está pagado. No pagues dos veces.',
    ),
  ],
);

const guiaAvisar = GuiaAyuda(
  id: 'pago_avisar',
  rol: RolGuia.conductor,
  orden: 388,
  pantalla: 'Tu pago: ¿ya pagaste?',
  pasos: [
    PasoAyuda(
      'si-pague',
      'Sí, ya pagué',
      'Queda registrado y buscamos tu pago, aunque todavía no te llegue el SMS.',
    ),
    PasoAyuda(
      'no-se',
      'No sé',
      'Si se cortó o dio error, no pagues otra vez: te ayudamos a buscarlo.',
    ),
    PasoAyuda(
      'todavia-no',
      'Todavía no',
      'Vuelves a tu paso, con todo como estaba.',
    ),
    PasoAyuda(
      'no-pague',
      'No pagué',
      'Si al final no pagas, cierra este pago y no te lo recordamos más. Si pagaste, no lo cierres.',
    ),
  ],
);

const guiaNoSe = GuiaAyuda(
  id: 'pago_no_se',
  rol: RolGuia.conductor,
  orden: 389,
  pantalla: 'Tu pago: búscalo luego',
  pasos: [
    PasoAyuda(
      'pasos-luego',
      'Cuándo buscarlo',
      'Cuándo te avisa el teléfono y qué hacer entonces. No pagues otra vez hasta saberlo.',
    ),
    PasoAyuda(
      'buscar-pago',
      'Buscar mi pago',
      'Pides un SMS con tus 10 últimas operaciones: ahí sale si se pagó.',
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
  pantalla: 'Tu pago: ya está pagado',
  pasos: [
    PasoAyuda(
      'pasos-pegar',
      'Cómo se copia',
      'En tus mensajes, deja el dedo sobre el de PAGOxMOVIL y toca «Copiar».',
    ),
    PasoAyuda(
      'escribir-numero',
      'Escribir el número',
      'Está al final del SMS, junto a «Nro. Transaccion».',
    ),
    PasoAyuda(
      'no-lo-tengo',
      'Si no lo tienes',
      'Avísanos igual: también lo buscamos nosotros.',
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
      'Te llega un SMS con las 10 últimas y buscamos la tuya. Mirar no mueve dinero.',
    ),
    PasoAyuda(
      'buscar-otra-forma',
      'De otra forma',
      'Cambia entre Transfermóvil y los códigos, que no gastan datos.',
    ),
    PasoAyuda(
      'pegar-sms',
      'Si ya te llegó',
      'Pega el mensaje aquí y lo miramos igual.',
    ),
    PasoAyuda(
      'ahora-no',
      'No puedo ahora',
      'Lo dejas para luego: el teléfono te lo recuerda una vez y nosotros también lo buscamos.',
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
