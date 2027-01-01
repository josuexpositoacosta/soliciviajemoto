import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Qué se guarda para abrir la app sin red.
enum ParteCopia {
  perfil,
  vehiculo,
  licencia,

  /// La versión nueva de la app, si la hay.
  version,
  pedido,

  /// El pedido a medio escribir, sin enviar.
  borrador,

  /// «Tu transporte» a medio escribir, sin guardar.
  transporte,
  viajes,
  dia,

  /// Los viajes pasados, sin teléfono ni chapa de nadie.
  archivo,

  /// «Mis conductores», con sus teléfonos: para llamar sin red.
  conductores,

  /// Si el conductor tiene su ficha pública activa y deja que le guarden.
  visibilidad,

  /// Lo que el servidor deja hacer al conductor.
  opciones,

  /// Mis lugares: solo están aquí, el servidor no los tiene.
  lugares,

  /// Lo último de los conductores cerca, con sus fichas.
  cerca,

  /// El punto que confirmó en «Mi ubicación», con su nombre: vale cuando no hay GPS.
  punto,

  /// Dónde estaba la última vez que hubo GPS y cuándo, para abrir ahí el mapa.
  ultimaLectura,

  /// Conductor: el punto que puso él en el mapa y cuándo dijo que sigue ahí, mientras el GPS no lo corrija.
  aMano,

  /// Cuándo cerró el aviso para mejorar la ubicación.
  avisoUbicacion,

  /// La última ciudad que dijo el GPS y dónde: cerca de ahí no se vuelve a mirar.
  ciudadVista,

  /// Cambió de ciudad o de punto sin red: hay que decírselo al servidor.
  ubicacionPorSubir,

  /// La última posición del cliente que se mandó.
  posicion,

  /// Los toques en «Llamar» y «SMS» que aún no se han mandado al servidor.
  contactos,

  /// Con quién fue el último viaje del cliente, por si quiere guardarlo más tarde. Sin su teléfono ni su chapa.
  ultimoViaje,

  /// Lo que guardaba del pago la versión anterior. Ya no se escribe: su dueño lo pasa al diario (`AlmacenPago`).
  pago,

  /// Lo último visto del pago del plan, sin la tarjeta. Por dónde iba está en el diario, que no se borra al salir.
  pagoVisto,

  /// A dónde se paga y cuándo se vio (`TarjetaGuardada`): vale unos días sin internet.
  tarjetaPago,

  /// Con qué banco y de qué forma paga, y por qué paso iba (`EleccionPago`).
  formaPago,

  /// Si falta comprobar el número y hasta cuándo.
  numero,

  /// Las funciones encendidas y sus ajustes, con su versión.
  funciones,

  /// Las novedades sin leer y el id de la última recibida.
  novedades,

  /// Lo que se puede elegir al pedir un domicilio, con su versión.
  listasDomicilio,

  /// Qué pudo pasar y los números de emergencia, con su versión.
  listasAuxilio,

  /// Conductor: la ayuda que pidió o a la que va, y lo que falte por mandar de ella (`AuxilioControl`).
  auxilio,

  /// Lo último visto de «Invitar»: el código propio a mano sin red.
  invitar,

  /// El código de quien me invitó, puesto sin red y aún sin mandar.
  invitarPendiente,

  /// Lo último visto de «Mi nivel».
  nivel,

  /// Conductor: los domicilios que lleva o acaba de entregar, con los toques sin mandar (`EntregasControl`).
  entregas,

  /// Negocios: la última búsqueda, las fichas abiertas, las categorías y lo que falta por mandar.
  negocios,
  negociosFichas,
  negociosListas,
  negociosPorMandar,

  /// «Mi negocio»: lo último visto y lo escrito sin mandar (`MisNegociosControl`).
  misNegocios,
  negociosBorradores,

  /// La foto de cada uno, sin subir (`ColaFotos`).
  negociosFotos,

  /// Lo visto de los catálogos, y «Mi lista» de un negocio.
  negociosCatalogo,
  negociosLista,

  /// «Lo que vendo»: los cambios sin mandar (`ColaArticulos`) y lo último visto de la lista.
  articulosPorMandar,
  articulosVistos,

  /// Actividades: lo último visto, y con ello desde dónde y cuándo (`ActividadesControl`).
  actividades,

  /// Los «Avisarme antes» puestos y si se ven en el mapa.
  actividadesAvisos,

  /// Las propuestas a medio escribir y las que falta mandar.
  actividadesPropuestas,

  /// El código de este teléfono que ya tiene el servidor para avisar con la app cerrada (`avisosFirebaseProvider`).
  avisos,
}

/// Cosas que hay que recordar aunque se cierre la app o se salga de la cuenta.
enum Marca {
  /// Dejó de estar disponible sin que el servidor lo sepa todavía.
  apagadoPendiente,

  /// Está disponible ahora mismo: si al abrir la app sigue puesta, el teléfono la cerró.
  turnoAbierto,

  /// Ya se le explicó para qué es la notificación fija.
  notificacionExplicada,

  /// Apagó su ficha pública, o no se sabe si llegó a activarse: hay que decirle al servidor que la apague.
  fichaPorApagar,

  /// Lo mismo con «Que me guarden mis clientes».
  guardarmePorApagar,

  /// Lo mismo con enseñar su teléfono en la ficha.
  telefonoPorOcultar,

  /// Y con enseñar su chapa.
  chapaPorOcultar,

  /// Y con enseñar su tarifa.
  tarifaPorOcultar,

  /// Cliente: dijo «Ahora no» cuando se le pidió el teléfono; no se le insiste.
  telefonoPreguntado,

  /// Lo último que eligió al pedir fue «Domicilio» y no «Viaje».
  pideDomicilio,

  /// Acaba de registrarse como conductor: preguntarle una vez quién le invitó.
  preguntarInvito,

  /// Apagó su insignia de nivel y el servidor aún no lo sabe.
  nivelPorOcultar,

  /// Ya se le explicó para qué hace falta el permiso de notificaciones en «Avisarme antes».
  avisarAntesExplicado,

  /// Dijo «Ya lo activé» con la batería y con el inicio automático (o lo suyo de la marca): el teléfono no deja saberlo.
  bateriaActivada,
  inicioActivado,

  /// «Ahora no» en la tarjeta de seguir con la app cerrada.
  fondoAhoraNo,
}

/// Copia en el teléfono de los datos del usuario con sesión. Nunca guarda tokens ni contraseñas.
/// Cada parte lleva de quién es: la de otra cuenta no se devuelve. Si falla, se sigue como si no hubiera copia.
class CopiaLocal {
  const new();

  /// El GPS corregido a mano (`CorreccionUbicacion`).
  static const claveCorreccion = 'ubicacion_corregida';

  static String _clave(ParteCopia parte) => 'copia.${parte.name}';

  Future<Map<String, dynamic>?> leer(String usuario, ParteCopia parte) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final texto = prefs.getString(_clave(parte));
      if (texto == null) return null;
      final copia = jsonDecode(texto) as Map<String, dynamic>;
      if (copia['usuario'] != usuario) return null;
      return copia['datos'] as Map<String, dynamic>;
    } on Object {
      return null;
    }
  }

  /// false si no se pudo escribir: Android dice que no, por ejemplo con la memoria llena.
  Future<bool> guardar(
    String usuario,
    ParteCopia parte,
    Map<String, dynamic> datos,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString(
        _clave(parte),
        jsonEncode({'usuario': usuario, 'datos': datos}),
      );
    } on Exception {
      // Solo se pierde la copia.
      return false;
    }
  }

  /// Una parte que ya no vale.
  Future<void> quitar(ParteCopia parte) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_clave(parte));
    } on Exception {
      // Se corrige con la próxima respuesta del servidor.
    }
  }

  /// Guardadas por versiones anteriores sin decir de quién eran: ya no las lee nadie.
  static const _viejas = ['inicio_cercania'];

  Future<void> borrarViejas() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final clave in _viejas) {
        if (prefs.containsKey(clave)) await prefs.remove(clave);
      }
    } on Exception {
      // Se intenta la próxima vez.
    }
  }

  /// Lo que guardó del pago la versión anterior, si está.
  static const clavePagoViejo = 'copia.pago';

  /// Un pago empezado que su dueño aún no ha pasado al diario. Si no se entiende, cuenta como tal.
  static bool _pagoSinPasar(Object? texto) {
    if (texto == null) return false;
    try {
      final copia = jsonDecode(texto as String) as Map<String, dynamic>;
      final datos = copia['datos'] as Map<String, dynamic>;
      return datos['pagando'] != null ||
          datos['revision'] != null ||
          (datos['numero'] ?? '') != '';
    } on Object {
      return true;
    }
  }

  /// Hay algo que el servidor aún no sabe: entregas, el cierre de una ayuda o una denuncia.
  static bool _conToques(SharedPreferences prefs, ParteCopia parte) {
    try {
      final copia =
          jsonDecode(prefs.getString(_clave(parte))!) as Map<String, dynamic>;
      final datos = copia['datos'] as Map<String, dynamic>;
      return parte == ParteCopia.negociosPorMandar
          ? (datos['denuncias'] as List).isNotEmpty
          : datos['pendiente'] == true;
    } on Object {
      return false;
    }
  }

  /// Al salir de la cuenta, también si se cerró desde otro teléfono. El diario del pago, las entregas, el cierre de una ayuda y
  /// las denuncias sin mandar se quedan, a nombre de su cuenta.
  Future<void> borrar() async {
    await borrarViejas();
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final parte in ParteCopia.values) {
        if (parte == ParteCopia.pago &&
            _pagoSinPasar(prefs.get(clavePagoViejo))) {
          continue;
        }
        // shortcut: una copia por teléfono; si dos conductores lo comparten y los dos dejan toques sin mandar, una clave por cuenta.
        if (const {
              ParteCopia.entregas,
              ParteCopia.auxilio,
              ParteCopia.negociosPorMandar,
            }.contains(parte) &&
            _conToques(prefs, parte)) {
          continue;
        }
        await prefs.remove(_clave(parte));
      }
      await prefs.remove(claveCorreccion);
    } on Exception {
      // La copia lleva su usuario: otra cuenta no la verá.
    }
  }

  /// Al borrar la cuenta: también lo que [borrar] deja a su nombre. false: quedó algo.
  Future<bool> borrarCuenta(String usuario) async {
    await borrar();
    try {
      final prefs = await SharedPreferences.getInstance();
      final suya = '{"usuario":${jsonEncode(usuario)},';
      var todo = true;
      for (final clave in {...prefs.getKeys()}) {
        final valor = prefs.get(clave);
        if (valor is String && (valor == usuario || valor.startsWith(suya))) {
          todo = await prefs.remove(clave) && todo;
        }
      }
      return todo;
    } on Exception {
      return false;
    }
  }

  static String _claveMarca(Marca marca) => 'marca.${marca.name}';

  Future<bool> marcado(String usuario, Marca marca) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_claveMarca(marca)) == usuario;
    } on Object {
      return false;
    }
  }

  Future<void> marcar(
    String usuario,
    Marca marca, {
    required bool puesta,
  }) async {
    if (!puesta) return await desmarcar(marca);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_claveMarca(marca), usuario);
    } on Exception {
      // Solo se pierde el recordatorio.
    }
  }

  Future<void> desmarcar(Marca marca) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_claveMarca(marca));
    } on Exception {
      // Solo queda un recordatorio de más.
    }
  }
}

final copiaLocalProvider = Provider<CopiaLocal>((ref) => const CopiaLocal());
