import 'dart:async';
import 'dart:io' show SocketException;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/app.dart';
import 'package:soliciviajemoto/core/ayuda/memoria_ayuda.dart';
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/mapa/motor_mapa.dart';
import 'package:soliciviajemoto/core/mapa/trazo.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart' as nav;
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/actividades/actividades.dart';
import 'package:soliciviajemoto/features/actividades/avisos.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';
import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_listas.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/inicio/turno.dart';
import 'package:soliciviajemoto/features/invitar/invitar.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/niveles/nivel.dart';
import 'package:soliciviajemoto/features/numero/numero.dart';
import 'package:soliciviajemoto/features/pago/aviso_pasos.dart';
import 'package:soliciviajemoto/features/pago/lector_sms.dart';
import 'package:soliciviajemoto/features/pago/pago_repositorio.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_listas.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/perfil/borrar_cuenta.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/rutas/calles.dart';
import 'package:soliciviajemoto/features/rutas/ruta.dart';
import 'package:soliciviajemoto/features/rutas/rutas.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/uso/mi_uso.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'archivo_falso.dart';
import 'auxilio_falso.dart';
import 'conductores_falso.dart';
import 'pedidos_falso.dart';

/// Sesión falsa: entra y sale sin Google ni red.
class AuthFalso implements AuthRepositorio {
  new({this.fallo, Usuario? conSesion}) : _actual = conSesion;

  /// Si no es null, entrarConGoogle lanza esto.
  final Exception? fallo;
  final _cambios = StreamController<Usuario?>.broadcast();
  Usuario? _actual;
  int entradas = 0;

  static const yunior = Usuario(
    id: 'u1',
    nombre: 'Yunior Pérez',
    email: 'yunior@prueba.test',
  );

  @override
  Usuario? get actual => _actual;

  @override
  Stream<Usuario?> get cambios => _cambios.stream;

  @override
  Future<Usuario> entrarConGoogle() async {
    entradas++;
    if (fallo != null) throw fallo!;
    _actual = yunior;
    _cambios.add(_actual);
    return yunior;
  }

  /// Como Supabase al renovar la sesión: el mismo usuario, en otro objeto.
  void renovar() => _cambios.add(
    Usuario(id: yunior.id, nombre: yunior.nombre, email: yunior.email),
  );

  int cerradosOtros = 0;
  Exception? falloCerrarOtros;

  @override
  Future<void> cerrarEnOtros() async {
    if (falloCerrarOtros case final fallo?) throw fallo;
    cerradosOtros++;
  }

  @override
  Future<void> salir() async {
    _actual = null;
    _cambios.add(null);
  }
}

/// Como si los recorridos de ayuda ya hubieran salido.
class AyudaYaVista extends MemoriaAyuda {
  const new();

  @override
  Future<bool> vista(String guia) async => true;

  @override
  Future<void> marcarVista(String guia) async {}
}

/// El reloj de las pruebas empieza aquí.
final ahoraPrueba = DateTime.utc(2015);

/// Perfil falso en memoria. Por defecto, con el registro ya completo (cliente).
class PerfilFalso implements PerfilRepositorio {
  new({this.registroCompleto = true, this.falloLeer, this.falloGuardar});

  bool registroCompleto;
  Exception? falloLeer;
  RegistroFallido? falloGuardar;
  Rol rol = Rol.cliente;
  String? telefono;
  bool telefonoVisible = false;
  Vehiculo? vehiculo;
  int guardados = 0;
  int lecturas = 0;

  /// Si no es null, guardar el registro espera a que se complete.
  Completer<void>? freno;

  /// Con ciudad, la ubicación ya está confirmada; null = falta el paso 3.
  String? ciudad = 'Santa Clara';
  LatLng? punto;
  bool disponible = false;
  bool aceptaDomicilios = true;
  bool quiereAyudar = false;

  /// Lo que sale al cambiar [aceptaDomicilios], en vez de guardarse.
  Exception? falloDomicilios;
  final posiciones = <LatLng>[];
  bool sinRedPosicion = false;
  bool sinRedDisponible = false;
  int intentosPosicion = 0;

  Perfil _perfil(String id, String nombre) => Perfil(
    id: id,
    nombre: nombre,
    rol: rol,
    telefono: telefono,
    telefonoVisible: telefonoVisible,
    registroCompleto: registroCompleto,
    ciudad: ciudad,
    disponible: disponible,
    aceptaDomicilios: aceptaDomicilios,
    quiereAyudar: quiereAyudar,
  );

  @override
  Future<Perfil> guardarTelefono(String? telefono) async {
    if (falloGuardar != null) throw falloGuardar!;
    this.telefono = telefono;
    return _perfil(AuthFalso.yunior.id, AuthFalso.yunior.nombre);
  }

  @override
  Future<void> aceptarDomicilios({required bool acepta}) async {
    if (falloDomicilios case final fallo?) throw fallo;
    aceptaDomicilios = acepta;
  }

  @override
  Future<Perfil> leer(Usuario usuario) async {
    lecturas++;
    if (falloLeer != null) throw falloLeer!;
    return _perfil(usuario.id, usuario.nombre);
  }

  @override
  Future<Vehiculo?> leerVehiculo() async {
    if (falloLeer != null) throw falloLeer!;
    return vehiculo;
  }

  @override
  Future<Perfil> completarRegistro({
    required Rol rol,
    String? telefono,
    bool telefonoVisible = false,
    Vehiculo? vehiculo,
  }) async {
    await freno?.future;
    if (falloGuardar != null) throw falloGuardar!;
    guardados++;
    this.rol = rol;
    // Como el servidor: al pasar a cliente el transporte y el teléfono quedan guardados.
    this.telefono = telefono ?? this.telefono;
    this.telefonoVisible = telefonoVisible;
    this.vehiculo = vehiculo ?? this.vehiculo;
    disponible = false;
    registroCompleto = true;
    return _perfil(AuthFalso.yunior.id, AuthFalso.yunior.nombre);
  }

  @override
  Future<void> actualizarPosicion(LatLng punto) async {
    intentosPosicion++;
    if (sinRedPosicion) throw http.ClientException('sin red');
    posiciones.add(punto);
  }

  /// Los puntos que puso a mano, y por qué el servidor no los quiere.
  final aMano = <LatLng>[];
  RegistroFallido? falloAMano;

  @override
  Future<void> ponerAMano(LatLng punto) async {
    if (sinRedPosicion) throw const RegistroFallido('Sin red', sinRed: true);
    if (falloAMano case final fallo?) throw fallo;
    aMano.add(punto);
  }

  @override
  Future<Perfil> cambiarDisponible({required bool disponible}) async {
    if (sinRedDisponible) throw http.ClientException('sin red');
    // La misma regla que el servidor: sin transporte ni teléfono visible no se puede.
    if (disponible && (vehiculo == null || !telefonoVisible)) {
      throw const RegistroFallido(
        'Para estar disponible hace falta registrar tu transporte',
      );
    }
    this.disponible = disponible;
    return _perfil(AuthFalso.yunior.id, AuthFalso.yunior.nombre);
  }

  @override
  Future<Perfil> guardarUbicacion(LatLng punto, String ciudad) async {
    if (falloGuardar != null) throw falloGuardar!;
    this.punto = punto;
    this.ciudad = ciudad;
    return _perfil(AuthFalso.yunior.id, AuthFalso.yunior.nombre);
  }
}

/// Buscador falso: todo punto está junto a [cerca].
/// Contesta siempre lo mismo. Para probar el buscador en sí, [LugaresFalso].
class LugaresFalsos implements BuscadorLugares {
  LugarMapa? cerca = const LugarMapa(
    nombre: 'Calle Maceo',
    punto: LatLng(22.4, -79.9),
    tipo: TipoLugar.calle,
    zona: 'Centro',
  );

  @override
  Future<List<LugarMapa>> buscar(
    String texto, {
    LatLng? cerca,
    int max = 8,
  }) async => [?this.cerca];

  /// Lo que se sabe de cada punto; lo demás, nada.
  Map<LatLng, Donde> sitios = {};

  @override
  Future<Donde?> donde(LatLng punto) async => sitios[punto];

  @override
  Future<LugarMapa?> masCercano(LatLng punto, {double metros = 150}) async =>
      cerca;
}

/// Transportes falsos cerca del cliente.
class CercaniaFalsa implements Cercania {
  List<TransporteEnMapa> transportes = const [
    TransporteEnMapa(LatLng(22.409, -79.961), 400),
    TransporteEnMapa(
      LatLng(22.403, -79.968),
      900,
      tipo: TipoTransporte.bicitaxi,
      haceMin: 20,
    ),
  ];
  bool sinRed = false;

  /// El servidor contesta con un error.
  bool caido = false;
  int consultas = 0;
  LatLng? ultimoPunto;
  int? ultimoRadio;
  String? ultimaCiudad;

  /// Las fichas activas en el servidor, y las que se han ido pidiendo.
  List<Ficha> activas = const [];
  final fichasPedidas = <List<String>>[];

  @override
  Future<List<Ficha>> fichas(List<String> ids) async {
    fichasPedidas.add(ids);
    if (sinRed) throw http.ClientException('sin red');
    return [
      for (final f in activas)
        if (ids.contains(f.id)) f,
    ];
  }

  @override
  Future<List<TransporteEnMapa>> transportesEnMapa(
    LatLng punto,
    String ciudad, {
    int? radio,
  }) async {
    consultas++;
    ultimoPunto = punto;
    ultimoRadio = radio;
    ultimaCiudad = ciudad;
    if (sinRed) throw http.ClientException('sin red');
    if (caido) throw const PostgrestException(message: 'boom', code: '500');
    return transportes;
  }
}

/// Rutas falsas: por una esquina, sin leer las calles ni abrir otro hilo (con el reloj de las pruebas no contestaría).
class RutasFalsas extends Rutas {
  bool sinCamino = false;

  /// Si no es null, la respuesta espera a que se complete.
  Completer<void>? freno;

  /// De dónde a dónde se ha pedido, en orden.
  final pedidas = <(LatLng, LatLng, TipoTransporte)>[];

  @override
  Future<Ruta> calcular(
    LatLng desde,
    LatLng hasta,
    TipoTransporte transporte,
  ) async {
    pedidas.add((desde, hasta, transporte));
    await freno?.future;
    if (sinCamino) {
      return Ruta.recta(
        desde.latitude,
        desde.longitude,
        hasta.latitude,
        hasta.longitude,
        transporte.marcha,
      );
    }
    final linea = [desde, LatLng(hasta.latitude, desde.longitude), hasta];
    int u(double grados) => (grados / Calles.unidad).round();
    final metros = [0.0];
    for (var i = 1; i < linea.length; i++) {
      final (a, b) = (linea[i - 1], linea[i]);
      metros.add(
        metros.last +
            Calles.metros(
              u(a.latitude),
              u(a.longitude),
              u(b.latitude),
              u(b.longitude),
            ),
      );
    }
    return Ruta(
      puntos: Float64List.fromList([
        for (final p in linea) ...[p.latitude, p.longitude],
      ]),
      metrosHasta: Float64List.fromList(metros),
      // A 18 km/h: 5 metros por segundo.
      segundosHasta: Float64List.fromList([for (final m in metros) m / 5]),
      hayCamino: true,
    );
  }
}

/// La red vuelve cuando la prueba lo dice.
class AvisoRedFalso implements AvisoRed {
  final _avisos = StreamController<void>.broadcast();

  bool get escuchando => _avisos.hasListener;

  void avisar() => _avisos.add(null);

  @override
  Stream<void> get vuelve => _avisos.stream;
}

/// Uso falso: cuenta los arranques registrados.
class UsoFalso implements Uso {
  int inicios = 0;
  bool sinRed = false;

  /// El servidor no lo quiso.
  PostgrestException? negado;

  /// Lo que hace el servidor al registrar (p. ej. dar la prueba o atar la licencia).
  void Function()? alRegistrar;

  @override
  Future<void> registrarInicio() async {
    inicios++;
    if (sinRed) throw Exception('sin red');
    if (negado case final e?) throw e;
    alRegistrar?.call();
  }
}

/// Licencia falsa: por defecto, prueba activa con 23 días.
class LicenciaFalsa implements LicenciaRepositorio {
  new([
    this.licencia = const Licencia(
      estado: EstadoLicencia.activa,
      tipo: TipoLicencia.prueba,
      dias: 23,
    ),
  ]);

  Licencia? licencia;
  bool sinRed = false;
  int consultas = 0;

  /// Si no es null, la respuesta no llega hasta completarlo.
  Completer<void>? colgada;

  @override
  Future<Licencia?> verificar() async {
    consultas++;
    await colgada?.future;
    if (sinRed) throw Exception('sin red');
    return licencia;
  }

  MiUso uso = MiUso(
    desde: DateTime(2026, 12),
    hasta: DateTime(2026, 12, 31),
    cuenta: 0,
    dias: const [],
  );
  int consultasUso = 0;

  @override
  Future<MiUso> miUso() async {
    consultasUso++;
    if (sinRed) throw Exception('sin red');
    return uso;
  }
}

/// Lo que contesta PostgREST si ninguna función tiene esos datos.
const noConoceElId = PostgrestException(
  message: 'Could not find the function in the schema cache',
  code: 'PGRST202',
);

/// `mi_pago` y `avisar_pago` falsos, con datos claramente inventados.
class PagoFalso implements PagoRepositorio {
  Map<String, dynamic> datos = {
    'debe': true,
    'vence': '2027-07-02T16:00:00+00:00',
    'para': '2027-07-07T16:00:00+00:00',
    'plan': {'nombre': 'Normal', 'importe': 500, 'moneda': 'CUP', 'dias': 30},
    'whatsapp': '5350000001',
    'cobro': {
      'tarjeta': '0000111122223333',
      'titular': 'Titular Inventado',
      'telefono': '50000000',
    },
  };
  Map<String, dynamic> respuesta = {'estado': 'en_revision'};
  bool sinRed = false;

  /// Con qué se pidió cada vez.
  final pedidos = <bool>[];
  final versiones = <String?>[];
  final avisados = <String?>[];

  /// El servidor de 8B2, que entiende el id de cada pago. Por defecto, el de hoy.
  bool conId = false;

  /// Los datos de cada `avisar_pago` con id.
  final conIds = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>> miPago({
    required bool adelantado,
    String? id,
    String? pasos,
  }) async {
    if (id != null && !conId && !sinRed) throw noConoceElId;
    pedidos.add(adelantado);
    versiones.add(pasos);
    if (sinRed) throw const SocketException('sin red');
    return datos;
  }

  @override
  Future<Map<String, dynamic>> avisarConId(Map<String, dynamic> datos) async {
    if (sinRed) throw const SocketException('sin red');
    if (!conId) throw noConoceElId;
    conIds.add(datos);
    return respuesta;
  }

  @override
  Future<Map<String, dynamic>> avisarPago(String? numero) async {
    if (sinRed) throw const SocketException('sin red');
    avisados.add(numero);
    return respuesta;
  }

  /// Lo que contesta `mis_avisos_pago` según desde dónde se pide. Vacío: el servidor de antes, que no la tiene.
  final paginas = <int?, Map<String, dynamic>>{};

  /// Desde dónde se ha pedido cada vez.
  final desdes = <int?>[];

  @override
  Future<Map<String, dynamic>> misAvisos({int? desde}) async {
    if (sinRed) throw const SocketException('sin red');
    desdes.add(desde);
    return paginas[desde] ?? (throw noConoceElId);
  }
}

/// Comprobar el número. Por defecto, apagado: `abrir_app` no trae nada.
class NumeroFalso implements NumeroRepositorio {
  new([this.apertura]);

  /// El `numero` de `abrir_app`.
  Map<String, dynamic>? apertura;
  Map<String, dynamic> estado = {'estado': 'sin_comprobar'};

  /// Teléfono y código inventados.
  Map<String, dynamic> codigo = {
    'estado': 'esperando',
    'texto': 'SVM 00000000',
    'enviar_a': '50000000',
  };
  bool sinRed = false;
  int consultas = 0;
  int codigos = 0;

  @override
  Future<({Object? datos})?> alAbrir(String usuario) async => (datos: apertura);

  @override
  Future<Map<String, dynamic>> miNumero() async {
    consultas++;
    if (sinRed) throw const SocketException('sin red');
    return estado;
  }

  @override
  Future<Map<String, dynamic>> pedirCodigo() async {
    codigos++;
    if (sinRed) throw const SocketException('sin red');
    return estado = codigo;
  }
}

class TelefonoPagoFalso implements TelefonoPago {
  bool transfermovil = true;
  bool hayWhatsapp = true;
  int aperturas = 0;
  final mensajes = <String>[];
  List<Recordatorio>? recordados;

  @override
  Future<bool> hayTransfermovil() async => transfermovil;

  @override
  Future<bool> abrirTransfermovil() async {
    if (transfermovil) aperturas++;
    return transfermovil;
  }

  /// Los códigos puestos en el marcador, en orden.
  final marcados = <String>[];
  bool marcador = true;

  @override
  Future<bool> marcar(String codigo) async {
    if (marcador) marcados.add(codigo);
    return marcador;
  }

  @override
  Future<bool> whatsapp(String numero, String texto) async {
    mensajes.add('$numero $texto');
    return hayWhatsapp;
  }

  bool internet = true;

  @override
  Future<bool> telegram(String quien, String texto) async {
    mensajes.add('telegram $quien $texto');
    return true;
  }

  @override
  Future<bool> hayInternet() async => internet;

  @override
  Future<void> recordar(List<Recordatorio> avisos) async => recordados = avisos;

  /// El del pago a medias. null: ninguno.
  Recordatorio? recordado;

  @override
  Future<void> recordarPago(Recordatorio? aviso) async => recordado = aviso;
}

/// La espera del SMS sin Android. Lo guardado sigue ahí aunque se abra la app de cero.
class LectorSmsFalso implements LectorSms {
  /// Tiene servicios de Google.
  bool puede = true;
  String? clave;
  bool llego = false;

  /// Con la respuesta se para hasta que se vuelva a esperar; lo que llegue entre medias se guarda.
  bool viva = false;

  /// Las veces que empezaron los 5 minutos de nuevo.
  int renovadas = 0;

  /// Lo que contesta la persona a cada pregunta. Vacío: la pregunta se queda abierta en [abierta].
  final respuestas = <PreguntaSms>[];
  Completer<PreguntaSms>? abierta;

  /// Cada cosa que se le pide, en orden.
  final pedido = <String>[];
  VoidCallback? _avisar;

  /// Antes de contestar a [esperar].
  Future<void> Function()? alEsperar;

  @override
  set alLlegar(VoidCallback? avisar) => _avisar = avisar;

  /// Llega un SMS. Si nadie espera, no pasa nada.
  void llega([PreguntaSms? respuesta]) {
    if (clave == null) return;
    if (respuesta != null) respuestas.add(respuesta);
    llego = true;
    _avisar?.call();
  }

  void llegaTexto(String texto) =>
      llega((como: RespuestaSms.permitido, texto: texto));

  @override
  Future<InicioEspera> esperar(String clave, {bool deNuevo = false}) async {
    pedido.add('esperar $clave');
    if (deNuevo) renovadas++;
    await alEsperar?.call();
    if (!puede) return InicioEspera.noPuede;
    viva = true;
    if (this.clave == clave && llego) return InicioEspera.llego;
    this.clave = clave;
    llego = false;
    return InicioEspera.esperando;
  }

  @override
  Future<EstadoEspera> estado() async =>
      (clave: clave, llego: llego, viva: viva);

  @override
  Future<PreguntaSms> preguntar() async {
    pedido.add('preguntar');
    llego = false;
    final r = respuestas.isEmpty
        ? await (abierta = Completer<PreguntaSms>()).future
        : respuestas.removeAt(0);
    if (r.como != RespuestaSms.tarde) viva = false;
    return r;
  }

  @override
  Future<void> dejar() async {
    pedido.add('dejar');
    clave = null;
    llego = viva = false;
  }
}

/// Lo que trae `abrir_app` sobre versiones. [aviso] null: nada que decir; [seSabe] false: esta vez no se pudo preguntar.
class VersionFalsa implements VersionRepositorio {
  new([this.aviso, this.seSabe = true]);

  AvisoVersion? aviso;
  bool seSabe;

  @override
  Future<({AvisoVersion? datos})?> leer(String usuario) async =>
      seSabe ? (datos: aviso) : null;
}

/// GPS falso: da [lectura] o lanza [fallo].
class GpsFalso implements Gps {
  new({this.fallo});

  GpsNoDisponible? fallo;
  LecturaGps lectura = const LecturaGps(LatLng(22.4067, -79.9647), 12);

  /// Si no es null, las lecturas de [seguir] salen de aquí.
  StreamController<LecturaGps>? flujo;

  /// El último intervalo pedido y cuántas veces se ha encendido.
  Duration? cada;
  int aperturas = 0;
  final ajustesAbiertos = <AjustesGps>[];

  /// Si ya se dio el permiso; [leer] es quien lo pide, y solo si se le dice.
  bool permiso = true;

  /// Las veces que se ha pedido el permiso, lo que contesta el usuario y si Android ya lo da por negado para siempre.
  int peticiones = 0;
  bool loDa = true;
  bool fijado = false;

  /// Lo que pasa mientras la ventana de Android está delante.
  Future<void> Function()? conVentana;

  static const sinPermiso = GpsNoDisponible(
    'Falta el permiso de ubicación.',
    ajustes: AjustesGps.ninguno,
    sinPermiso: true,
  );
  static const negado = GpsNoDisponible(
    'Diste «No permitir» a la ubicación. Actívala en los ajustes de la app.',
    ajustes: AjustesGps.app,
  );
  int lecturas = 0;

  /// Si no es null, [leer] espera a que se complete, como bajo techo.
  Completer<void>? espera;

  @override
  Future<bool> conPermiso() async => permiso;

  bool prendida = true;

  @override
  Future<bool> estaEncendida() async => prendida;

  @override
  Future<LecturaGps> leer({bool pedir = false}) async {
    lecturas++;
    await espera?.future;
    if (fallo != null) throw fallo!;
    if (!permiso) {
      if (!pedir) throw sinPermiso;
      peticiones++;
      await conVentana?.call();
      permiso = loDa && !fijado;
      if (!permiso) throw fijado ? negado : sinPermiso;
    }
    return lectura;
  }

  @override
  Stream<LecturaGps> seguir({required Duration cada}) {
    this.cada = cada;
    aperturas++;
    if (!permiso) return Stream.error(sinPermiso);
    return flujo?.stream ?? Stream.value(lectura);
  }

  /// La primera posición, cuando [leer] no la dio: las que se ponen aquí.
  final satelites = StreamController<LecturaGps>.broadcast();
  int busquedas = 0;

  @override
  Stream<LecturaGps> buscar() {
    busquedas++;
    return satelites.stream;
  }

  final senales = StreamController<SenalGps>.broadcast();

  @override
  Stream<SenalGps> senal() => senales.stream;

  /// Lo que se mueve quien mira el mapa, y cuántas veces se ha encendido.
  final pasos = StreamController<LecturaGps>.broadcast();
  int seguimientos = 0;

  @override
  Stream<LecturaGps> moverse({required Duration cada, required int metros}) {
    seguimientos++;
    return pasos.stream;
  }

  /// Encienden la ubicación del teléfono sin salir de la app.
  final encendidos = StreamController<void>.broadcast();

  @override
  Stream<void> encendida() => encendidos.stream;

  /// La apagan sin salir de la app.
  final apagados = StreamController<void>.broadcast();

  @override
  Stream<void> apagada() => apagados.stream;

  @override
  Future<void> abrirAjustes(AjustesGps cuales) async =>
      ajustesAbiertos.add(cuales);

  /// Si hay Google e internet y la «Precisión de ubicación» está apagada, lo que contesta en el cuadro y cuántas veces salió.
  bool precisionApagada = false;
  bool aceptaPrecision = true;
  int cuadros = 0;

  @override
  Future<bool> puedeAfinar() async => precisionApagada;

  @override
  Future<bool?> afinar() async {
    cuadros++;
    if (aceptaPrecision) precisionApagada = false;
    return aceptaPrecision;
  }
}

/// Servicio de Android falso: apunta lo que se le pide y cuenta lo que se quiera con [suceder].
class ServicioTurnoFalso implements ServicioTurno {
  final _sucesos = StreamController<SucesoTurno>.broadcast(sync: true);
  bool puedeEmpezar = true;
  bool conNotificaciones = true;

  /// Lo que contesta el usuario a Android.
  bool aceptaNotificaciones = false;

  bool enMarcha = false;
  int empezados = 0;
  int permisosPedidos = 0;
  AvisoTurno? aviso;
  Duration? alarma;

  void suceder(SucesoTurno suceso) => _sucesos.add(suceso);

  @override
  Stream<SucesoTurno> get sucesos => _sucesos.stream;

  @override
  Future<bool> empezar(AvisoTurno aviso) async {
    this.aviso = aviso;
    empezados++;
    return enMarcha = puedeEmpezar;
  }

  @override
  Future<void> avisar(AvisoTurno aviso) async => this.aviso = aviso;

  /// La notificación de la ayuda que se ve ahora, y las que sonaron.
  AvisoAyuda? avisoAyuda;
  final sonaron = <String>[];

  @override
  Future<void> ayuda(AvisoAyuda? aviso, {bool suena = true}) async {
    avisoAyuda = aviso;
    if (aviso != null && suena) sonaron.add(aviso.titulo);
  }

  @override
  Future<void> despertarEn(Duration espera) async => alarma = espera;

  @override
  Future<void> despierto({required bool si}) async {}

  /// Las veces que avisó de que un viaje ya no sigue.
  int viajesCerrados = 0;

  @override
  Future<void> viajeCerrado() async => viajesCerrados++;

  /// Las veces que dijo que ya no está disponible.
  int despedidas = 0;

  @override
  Future<void> despedir() async => despedidas++;

  @override
  Future<void> parar() async => enMarcha = false;

  @override
  Future<bool> notificaciones() async => conNotificaciones;

  @override
  Future<bool> pedirNotificaciones() async {
    permisosPedidos++;
    return conNotificaciones = aceptaNotificaciones;
  }
}

/// Geocodificador falso: siempre el mismo lugar (o ninguno, o sin red).
class GeoFalso implements Geocodificador {
  Lugar? lugar = const Lugar(
    ciudad: 'Santa Clara',
    direccion: 'Calle Independencia 52',
  );
  bool sinRed = false;
  bool caido = false;

  /// Si no es null, la respuesta espera a que se complete.
  Completer<void>? freno;
  int consultas = 0;

  @override
  Future<Lugar?> inverso(LatLng punto) async {
    consultas++;
    await freno?.future;
    if (sinRed) throw http.ClientException('sin red');
    if (caido) throw const ServicioNoResponde('503');
    return lugar;
  }

  @override
  Future<String?> ciudadSinRed(LatLng punto) async => lugar?.ciudad;
}

/// Contraste WCAG entre dos colores opacos.
double contraste(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// Mapa falso: apunta cuántas veces se busca y no lee ni copia nada. Sin [url], el APK no trae mapa.
class ArchivoMapaFalso extends ArchivoMapa {
  new({this.url = 'asset://mapa/cuba.pmtiles'});
  final String? url;
  int busquedas = 0;
  int guardados = 0;

  @override
  Future<String?> buscar() async {
    busquedas++;
    return url;
  }

  @override
  Future<ResultadoCopia> guardar() async {
    guardados++;
    return ResultadoCopia.yaEstaba;
  }
}

/// MapLibre es código nativo y no corre en las pruebas: aquí mueve el mapa `flutter_map`, sin dibujar calles.
class MotorFalso extends StatefulWidget {
  const new(this.d, {super.key});
  final DatosMotor d;

  @override
  State<MotorFalso> createState() => _MotorFalsoState();
}

class _MotorFalsoState extends State<MotorFalso> {
  final _mapa = MapController();

  @override
  void dispose() {
    _mapa.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FlutterMap(
    mapController: _mapa,
    options: MapOptions(
      initialCenter: widget.d.centro,
      initialZoom: widget.d.zoom,
      minZoom: MapaCuba.zoomMinimo,
      maxZoom: MapaCuba.zoomMaximo,
      backgroundColor: widget.d.fondo,
      interactionOptions: const InteractionOptions(
        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
      ),
      onMapReady: () => widget.d.alCrear(_mapa.move),
      onTap: (_, punto) => widget.d.alTocar(punto),
      onPositionChanged: (camara, conGesto) =>
          widget.d.alMover(camara.center, camara.zoom, conGesto: conGesto),
    ),
    children: [
      if (widget.d.trazo case final trazo?)
        ValueListenableBuilder(
          valueListenable: trazo,
          builder: (_, t, _) => PolylineLayer(
            key: const Key('trazo'),
            polylines: [
              if (t != null) ...[
                if (t.todo.length > 1)
                  Polyline(
                    points: t.todo,
                    color: Paleta.de(context).tenue.withValues(alpha: 0.6),
                    strokeWidth: TrazoMapa.ancho,
                  ),
                Polyline(
                  points: t.falta,
                  color: Paleta.de(context).acento,
                  strokeWidth: TrazoMapa.ancho,
                  borderColor: Colores.blanco,
                  borderStrokeWidth: t.recta ? 0 : 2,
                  pattern: t.recta
                      ? StrokePattern.dashed(segments: const [12, 9])
                      : const StrokePattern.solid(),
                ),
              ],
            ],
          ),
        ),
      MarkerLayer(
        markers: [
          for (final m in widget.d.marcadores)
            Marker(
              point: m.punto,
              width: m.tamano.width,
              height: m.tamano.height,
              // En flutter_map la alineación dice hacia dónde sale el marcador, no qué lado toca el punto.
              alignment: -m.alineacion,
              child: m.hijo,
            ),
        ],
      ),
    ],
  );
}

/// Buscador falso: da los lugares cuyo nombre contiene lo escrito, sin mirar mayúsculas.
class LugaresFalso implements BuscadorLugares {
  new([this.lugares = const []]);

  List<LugarMapa> lugares;
  LugarMapa? aqui;

  /// Si no es null, la respuesta espera a que se complete.
  Completer<void>? freno;
  final List<String> busquedas = [];

  @override
  Future<List<LugarMapa>> buscar(
    String texto, {
    LatLng? cerca,
    int max = 8,
  }) async {
    if (texto.trim().isEmpty) return const [];
    busquedas.add(texto);
    await freno?.future;
    final t = texto.trim().toLowerCase();
    return [
      for (final l in lugares)
        if (l.nombre.toLowerCase().contains(t)) l,
    ].take(max).toList();
  }

  /// Lo que se sabe de cada punto; lo demás, nada.
  Map<LatLng, Donde> sitios = {};

  @override
  Future<Donde?> donde(LatLng punto) async => sitios[punto];

  @override
  Future<LugarMapa?> masCercano(LatLng punto, {double metros = 150}) async =>
      aqui;
}

Future<void> arrancar(
  WidgetTester tester,
  AuthFalso auth, {
  PerfilFalso? perfil,
  GpsFalso? gps,
  GeoFalso? geo,
  CercaniaFalsa? cercania,
  BuscadorLugares? lugares,
  UsoFalso? uso,
  LicenciaFalsa? licencia,
  ArchivoMapaFalso? mapa,
  PedidosFalso? pedidos,
  AvisosFalsos? avisos,
  TelefonoFalso? telefono,
  ServicioTurnoFalso? servicio,
  ConductoresFalso? conductores,
  ArchivoFalso? archivo,
  AvisoRedFalso? red,
  RutasFalsas? rutas,
  PagoFalso? pago,
  TelefonoPagoFalso? telefonoPago,

  /// Lo que acompaña fuera de la app. Sin ellos, como en un teléfono que no puede.
  AvisoDePasos? avisoPasos,
  SalirDelBanco? salirBanco,
  LectorSmsFalso? lectorSms,
  NumeroFalso? numero,

  /// Lo que contesta `domicilio_listas`.
  PedirListas? listas,

  /// La ayuda entre conductores, y lo que contesta `auxilio_listas`.
  AuxilioFalso? auxilio,
  PedirListas? listasAuxilio,

  /// Lo que contestan las funciones de «Invitar».
  ServidorInvitar? invitar,

  /// Lo que hace el servidor al borrar la cuenta.
  Future<void> Function()? borrarCuenta,

  /// Lo que contestan las funciones de «Mi nivel».
  ServidorNivel? nivel,

  /// Lo que contestan las funciones de los negocios.
  ServidorNegocios? negocios,

  /// Lo que contestan las funciones de las actividades, y los avisos que se le dan al teléfono.
  ServidorActividades? actividades,
  AvisarActividades? avisarActividades,
  AvisarActividades? avisarViajes,

  /// Lo que dice el servidor de la versión nueva. La instalada es la 0.1.0.
  VersionFalsa? version,

  /// El contador del teléfono. null: no lo da.
  Future<Arranque?> Function()? arranque,
  Map<String, Object> memoria = const {},

  /// Cómo se dejó el inicio del cliente: true, el mapa; false, la lista; null, nunca se tocó.
  bool? mapaInicio = true,
  double escalaTexto = 1,

  /// Lo que ocupa el teclado, para abrirlo y cerrarlo a mitad de la prueba.
  ValueListenable<double>? teclado,

  /// null: los recorridos de ayuda ya se vieron, para que no salgan solos encima de lo que se prueba.
  MemoriaAyuda? ayuda,
}) async {
  SharedPreferences.setMockInitialValues({
    'inicio_mapa_abierto': ?mapaInicio,
    // Como si ya se le hubiera pedido el teléfono en un pedido anterior.
    'marca.telefonoPreguntado': AuthFalso.yunior.id,
    ...memoria,
  });
  // Flutter guarda los estilos leídos atados al reloj falso de la prueba que los pidió: en la siguiente, que ya tiene
  // otro reloj, no llegarían nunca y el mapa se quedaría cargando.
  for (final tema in ['claro', 'oscuro']) {
    rootBundle.evict('assets/mapa/$tema.json');
  }
  // El anillo de «ubicarse» no para mientras no hay posición.
  if (gps?.espera != null ||
      gps?.flujo != null ||
      (gps?.fallo?.sinLectura ?? false)) {
    sinAnimaciones(tester);
  }
  var ids = 0;
  final suPerfil = perfil ?? PerfilFalso();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositorioProvider.overrideWithValue(auth),
        perfilRepositorioProvider.overrideWithValue(suPerfil),
        gpsProvider.overrideWithValue(gps ?? GpsFalso()),
        geocodificadorProvider.overrideWithValue(geo ?? GeoFalso()),
        archivoMapaProvider.overrideWithValue(mapa ?? ArchivoMapaFalso()),
        motorMapaProvider.overrideWithValue(MotorFalso.new),
        relojProvider.overrideWithValue(tester.binding.clock.now),
        arranqueProvider.overrideWithValue(arranque ?? () async => null),
        cercaniaProvider.overrideWithValue(cercania ?? CercaniaFalsa()),
        buscadorLugaresProvider.overrideWithValue(lugares ?? LugaresFalsos()),
        rutasProvider.overrideWithValue(rutas ?? RutasFalsas()),
        versionRepositorioProvider.overrideWithValue(version ?? VersionFalsa()),
        versionInstaladaProvider.overrideWith((ref) => '0.1.0'),
        if (red != null) avisoRedProvider.overrideWithValue(red),
        if (servicio != null) servicioTurnoProvider.overrideWithValue(servicio),
        usoProvider.overrideWithValue(uso ?? UsoFalso()),
        pagoRepositorioProvider.overrideWithValue(pago ?? PagoFalso()),
        telefonoPagoProvider.overrideWithValue(
          telefonoPago ?? TelefonoPagoFalso(),
        ),
        avisoDePasosProvider.overrideWithValue(
          avisoPasos ?? const SinAvisoDePasos(),
        ),
        salirDelBancoProvider.overrideWithValue(
          salirBanco ?? const SinSalirDelBanco(),
        ),
        lectorSmsProvider.overrideWithValue(lectorSms ?? LectorSmsFalso()),
        numeroRepositorioProvider.overrideWithValue(numero ?? NumeroFalso()),
        licenciaRepositorioProvider.overrideWithValue(
          licencia ?? LicenciaFalsa(),
        ),
        pedidosRepositorioProvider.overrideWithValue(
          (pedidos ?? PedidosFalso())..reloj = tester.binding.clock.now,
        ),
        conductoresRepositorioProvider.overrideWithValue(
          conductores ?? ConductoresFalso(),
        ),
        archivoRepositorioProvider.overrideWithValue(archivo ?? ArchivoFalso()),
        avisosPedidosProvider.overrideWithValue(avisos ?? AvisosFalsos()),
        telefonoProvider.overrideWithValue(telefono ?? TelefonoFalso()),
        if (listas != null) pedirListasProvider.overrideWithValue(listas),
        auxilioRepositorioProvider.overrideWithValue(
          (auxilio ?? AuxilioFalso())
            ..reloj = tester.binding.clock.now
            ..alPosicion = suPerfil.actualizarPosicion,
        ),
        if (listasAuxilio != null)
          pedirListasAuxilioProvider.overrideWithValue(listasAuxilio),
        if (invitar != null) servidorInvitarProvider.overrideWithValue(invitar),
        if (borrarCuenta != null)
          servidorBorrarCuentaProvider.overrideWithValue(borrarCuenta),
        if (nivel != null) servidorNivelProvider.overrideWithValue(nivel),
        if (negocios != null)
          servidorNegociosProvider.overrideWithValue(negocios),
        if (actividades != null)
          servidorActividadesProvider.overrideWithValue(actividades),
        avisarActividadesProvider.overrideWithValue(
          avisarActividades ?? (_) async {},
        ),
        avisarViajesProvider.overrideWithValue(avisarViajes ?? (_) async {}),
        nuevoIdProvider.overrideWithValue(() => 'p${++ids}'),
        memoriaAyudaProvider.overrideWithValue(ayuda ?? const AyudaYaVista()),
      ],
      child: ValueListenableBuilder<double>(
        valueListenable: teclado ?? const AlwaysStoppedAnimation(0),
        builder: (_, tapa, app) {
          final datos = MediaQueryData.fromView(tester.view)
              .copyWith(textScaler: TextScaler.linear(escalaTexto));
          return MediaQuery(
            data: tapa == 0
                ? datos
                : datos.copyWith(
                    padding: datos.padding.copyWith(bottom: 0),
                    viewInsets: EdgeInsets.only(bottom: tapa),
                  ),
            child: app!,
          );
        },
        child: const SoliciViajeMotoApp(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// La app se va a segundo plano y vuelve.
void salirYVolver(WidgetTester tester) {
  [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);
}

/// Lo que lleva a «Mapa» o a «Lista» en el inicio del cliente.
Finder opcionInicio(String texto) =>
    find.byKey(Key(texto == 'Mapa' ? 'cerrar-lista' : 'ver-lista'));

Future<void> cambiarInicio(WidgetTester tester, String texto) async {
  await tester.ensureVisible(opcionInicio(texto));
  await tester.pumpAndSettle();
  await tester.tap(opcionInicio(texto));
  await tester.pumpAndSettle();
}

/// Abre Pedir en blanco, sin pasar por el buscador.
/// El sistema quita las animaciones: sin esto, un anillo que gira no deja acabar a `pumpAndSettle`.
void sinAnimaciones(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

Future<void> irAPedir(WidgetTester tester) async {
  GoRouter.of(tester.element(find.byType(InicioPantalla)))
      .push(nav.Rutas.pedir)
      .ignore();
  await tester.pumpAndSettle();
}

/// El mismo móvil tumbado.
void horizontal(WidgetTester tester, {double ancho = 640}) {
  tester.view
    ..physicalSize = Size(ancho, 360)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// La letra de verdad, para medir lo que se ve: la de las pruebas es el doble de ancha. Va en `setUpAll`.
Future<void> letraReal() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final (familia, archivos) in [
    (
      'Inter',
      ['Inter-Regular', 'Inter-Medium', 'Inter-SemiBold', 'Inter-Bold'],
    ),
    ('SpaceGrotesk', ['SpaceGrotesk-Variable']),
  ]) {
    final letra = FontLoader(familia);
    for (final a in archivos) {
      letra.addFont(rootBundle.load('assets/fonts/$a.ttf'));
    }
    await letra.load();
  }
}

/// Móvil de 360 dp de ancho (el más estrecho que se soporta).
void movil(WidgetTester tester, {double alto = 780, double ancho = 360}) {
  tester.view
    ..physicalSize = Size(ancho, alto)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Lo que hay guardado en el teléfono, para volver a arrancar con ello.
/// Se sale de la app sin cerrarla. Hay que [volver]: el estado pasa a la prueba siguiente.
void esconder(WidgetTester tester) => [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
].forEach(tester.binding.handleAppLifecycleStateChanged);

void volver(WidgetTester tester) => [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
].forEach(tester.binding.handleAppLifecycleStateChanged);

Future<Map<String, Object>> guardado() async {
  final prefs = await SharedPreferences.getInstance();
  return {for (final k in prefs.getKeys()) k: prefs.get(k)!};
}

/// Lleva a la vista lo de `Key(clave)`, como lo haría el usuario. En una lista por partes, lo que queda fuera o está
/// construido pero no «en escena», o aún no está construido.
Future<void> traer(WidgetTester tester, String clave) async {
  final f = find.byKey(Key(clave));
  if (f.evaluate().isEmpty) {
    final construido = find.byKey(Key(clave), skipOffstage: false);
    if (construido.evaluate().isNotEmpty) {
      await tester.ensureVisible(construido);
      await tester.pumpAndSettle();
      return;
    }
    final listas = find.byType(CustomScrollView);
    if (listas.evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        f,
        80,
        scrollable: find
            .descendant(of: listas, matching: find.byType(Scrollable))
            .first,
      );
    }
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
}
