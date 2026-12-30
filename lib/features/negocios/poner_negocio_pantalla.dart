import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/negocios/foto_negocio.dart';
import 'package:soliciviajemoto/features/negocios/foto_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/mi_negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio_hojas.dart';
import 'package:soliciviajemoto/features/negocios/negocios_pantalla.dart'
    show FilaNegocio;
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart' show precioTexto;
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart'
    show nuevoIdProvider;
import 'package:soliciviajemoto/features/pedidos/piezas_domicilio.dart'
    show Cuenta;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show letraMuyGrande;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// NE3 · Poner un negocio en 4 pasos o, si ya se mandó, cambiar sus datos en una sola página. Lo escrito se guarda solo en
/// el teléfono; al servidor va cuando la persona lo manda.
class PonerNegocioPantalla extends ConsumerStatefulWidget {
  const new({required this.borrador, required this.alAcabar, super.key});

  final BorradorNegocio borrador;

  /// Ya está en el servidor, o quiere ver el que ya tenía.
  final VoidCallback alAcabar;

  @override
  ConsumerState<PonerNegocioPantalla> createState() =>
      _PonerNegocioPantallaState();
}

class _PonerNegocioPantallaState extends ConsumerState<PonerNegocioPantalla> {
  static const _pasos = ['qué es', 'dónde está', 'qué ofreces', 'revisar'];
  static const _pausa = Duration(milliseconds: 500);

  /// Los que se ponen al darse de alta; los demás, en su lista.
  static const _maximoArticulos = 12;

  /// Se toma al abrir: al cerrar ya no se puede preguntar.
  late final MisNegociosControl _control;
  late final AppLifecycleListener _ciclo;
  Timer? _espera;

  final _nombre = TextEditingController();
  final _direccion = TextEditingController();
  final _telefono = TextEditingController();
  final _whatsapp = TextEditingController();
  final _descripcion = TextEditingController();

  /// Lo que no se escribe con el teclado.
  late final Map<String, dynamic> _datos = {...widget.borrador.datos};
  late List<Map<String, dynamic>> _articulos = widget.borrador.articulos;
  late int _paso = widget.borrador.paso;
  late bool _conWhatsapp;
  late bool _otroWhatsapp;

  /// Falta guardar lo último escrito.
  bool _sucio = false;
  bool _todas = false;

  /// El sitio lo puso el GPS, no la persona.
  bool _aqui = false;
  bool _buscandoSitio = false;

  /// La dirección la puso la app: al cambiar de sitio se cambia con él.
  String? _direccionPuesta;
  bool _intentado = false;
  bool _mandando = false;
  String? _error;

  /// Ya tiene los que caben.
  bool _yaTiene = false;

  bool _eligiendoFoto = false;
  String? _falloFoto;

  final Map<String, GlobalKey> _sitios = {};

  @override
  void initState() {
    super.initState();
    _control = ref.read(misNegociosProvider.notifier);
    _ciclo = AppLifecycleListener(onHide: _guardar);
    final d = widget.borrador.datos;
    _nombre.text = d['nombre'] as String? ?? '';
    _direccion.text = d['direccion'] as String? ?? '';
    _descripcion.text = d['descripcion'] as String? ?? '';
    final telefono = d['telefono'] as String?;
    final whatsapp = d['whatsapp'] as String?;
    if (telefono != null) {
      _telefono.text = telefono;
    } else if (widget.borrador.nuevo) {
      final suyo = BorradorNegocio.cifrasTelefono(
        ref.read(perfilProvider).value?.telefono ?? '',
      );
      if (suyo?.length == 8) _telefono.text = suyo!;
    }
    _conWhatsapp =
        whatsapp != null || widget.borrador.nuevo && telefono == null;
    _otroWhatsapp = whatsapp != null && whatsapp != '53$telefono';
    if (_otroWhatsapp) _whatsapp.text = whatsapp!;
    unawaited(_empezar());
  }

  Future<void> _empezar() async {
    await null;
    if (!mounted) return;
    unawaited(ref.read(listasNegociosProvider.notifier).pedir());
    if (_paso == 2) await _ponerSitio();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _ciclo.dispose();
    _guardar();
    for (final c in [_nombre, _direccion, _telefono, _whatsapp, _descripcion]) {
      c.dispose();
    }
    super.dispose();
  }

  BorradorNegocio _escrito() {
    String? texto(TextEditingController c) {
      final t = c.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      return t.isEmpty ? null : t;
    }

    final telefono = BorradorNegocio.cifrasTelefono(_telefono.text);
    return widget.borrador.con(
      datos: {
        ..._datos,
        'nombre': texto(_nombre),
        'direccion': texto(_direccion),
        'telefono': telefono,
        'whatsapp': !_conWhatsapp
            ? null
            : _otroWhatsapp
            ? BorradorNegocio.cifrasWhatsapp(_whatsapp.text)
            : telefono == null
            ? null
            : '53$telefono',
        'descripcion': texto(_descripcion),
      }..removeWhere((_, v) => v == null),
      articulos: _articulos,
      paso: _paso,
    );
  }

  /// Se guarda al dejar de escribir, no con cada letra.
  void _anotar([String? _]) {
    _sucio = true;
    _espera?.cancel();
    _espera = Timer(_pausa, _guardar);
    setState(() => _error = null);
  }

  void _poner(String clave, Object? valor) {
    _datos[clave] = valor;
    _anotar();
  }

  void _guardar() {
    _espera?.cancel();
    if (!_sucio) return;
    _sucio = false;
    unawaited(_control.escribir(_escrito()));
  }

  GlobalKey _sitio(String clave) => _sitios.putIfAbsent(clave, GlobalKey.new);

  /// Lo que falta en este paso o, si se mira todo junto, en todos.
  Map<String, String> _errores(MiNegocio? fila) {
    final b = _escrito();
    final todos = b.errores(
      ref.read(listasNegociosProvider),
      precios: fila?.precios ?? 0,
    );
    final cambiando = fila != null && fila.fase != FaseNegocio.borrador;
    if (!cambiando) {
      return {
        for (final MapEntry(:key, :value) in todos.entries)
          if (_paso == 4 || BorradorNegocio.pasos[key] == _paso) key: value,
      };
    }
    // Lo que su categoría empezó a pedir después no impide cambiar el teléfono.
    final manda = _vaARevision(fila, b);
    return {
      for (final MapEntry(:key, :value) in todos.entries)
        if (manda || !fila.falta.contains(key)) key: value,
    };
  }

  bool _vaARevision(MiNegocio fila, BorradorNegocio b) =>
      MisNegociosControl.porMandar(fila) ||
      fila.aprobado && (b.hayQueRevisar || _fotoNueva);

  FotoSinSubir? get _foto =>
      ref.read(fotoSinSubirProvider(widget.borrador.id)).value;

  /// Eligió una y todavía no la ha mandado, o no la quisieron.
  bool get _fotoNueva => switch (_foto) {
    final f? => !f.lista || f.motivo != null,
    null => false,
  };

  /// Lleva la pantalla hasta lo primero que falta.
  void _ensenar(String clave) {
    FocusScope.of(context).unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final donde = _sitios[clave]?.currentContext;
      if (donde == null || !donde.mounted) return;
      Scrollable.ensureVisible(
        donde,
        alignment: 0.05,
        duration: MediaQuery.disableAnimationsOf(donde)
            ? Duration.zero
            : const Duration(milliseconds: 250),
      ).ignore();
    });
  }

  void _ir(int paso) {
    FocusScope.of(context).unfocus();
    _paso = paso;
    _intentado = false;
    _anotar();
    _guardar();
    if (paso == 2) unawaited(_ponerSitio());
  }

  void _seguir(MiNegocio? fila) {
    final faltan = _errores(fila);
    if (faltan.isEmpty) return _ir(_paso + 1);
    setState(() => _intentado = true);
    _ensenar(faltan.keys.first);
  }

  /// El sitio viene puesto con donde está parado, si ya se sabe o se puede saber sin pedir permiso.
  Future<void> _ponerSitio() async {
    if (_datos['lat'] != null || _buscandoSitio) return;
    setState(() => _buscandoSitio = true);
    var punto = ref.read(ultimaLecturaProvider)?.lectura.punto;
    if (punto == null) {
      try {
        punto = (await ref.read(busquedaGpsProvider.notifier).leer()).punto;
      } on GpsNoDisponible {
        // Lo marca en el mapa.
      }
    }
    Lugar? lugar;
    if (punto != null && mounted) {
      try {
        lugar = await ref.read(geocodificadorProvider).inverso(punto);
      } on Exception {
        // La dirección la escribe.
      }
    }
    if (!mounted) return;
    _buscandoSitio = false;
    // Lo marcó mientras se buscaba.
    if (punto == null || _datos['lat'] != null) return setState(() {});
    _aqui = true;
    _marcar(punto, lugar);
  }

  void _marcar(LatLng punto, Lugar? lugar) {
    double corto(double v) => double.parse(v.toStringAsFixed(5));
    _datos['lat'] = corto(punto.latitude);
    _datos['lon'] = corto(punto.longitude);
    // Sin saberla, mejor ninguna que la del sitio de antes.
    _datos['ciudad'] = lugar?.ciudad;
    final escrita = _direccion.text.trim();
    if (escrita.isEmpty || escrita == _direccionPuesta) {
      _direccion.text = _direccionPuesta = lugar?.direccion ?? '';
    }
    _anotar();
  }

  LatLng? get _punto => switch ((_datos['lat'], _datos['lon'])) {
    (final num lat, final num lon) => LatLng(lat.toDouble(), lon.toDouble()),
    _ => null,
  };

  Future<void> _elegirSitio() async {
    FocusScope.of(context).unfocus();
    final elegido = await ElegirPuntoPantalla.abrir(
      context,
      titulo: '¿Dónde está tu negocio?',
      boton: 'Está aquí',
      inicial: _punto,
    );
    if (elegido == null || !mounted) return;
    _aqui = false;
    _marcar(elegido.punto, elegido.lugar);
  }

  Future<void> _elegirHorario() async {
    FocusScope.of(context).unfocus();
    final h = await HorarioHoja.abrir(context, Horario.leer(_datos['horario']));
    if (h == null || !mounted) return;
    _poner('horario', h.vacio ? null : h.crudo);
  }

  Future<void> _articulo([Map<String, dynamic>? cual]) async {
    FocusScope.of(context).unfocus();
    final listas = ref.read(listasNegociosProvider);
    final id = cual?['id'] as String? ?? ref.read(nuevoIdProvider)();
    final r = await ArticuloHoja.abrir(
      context,
      cual ??
          {
            'id': id,
            'clase':
                listas.categoria(_datos['categoria'] as int?)?.serviciosPrimero ??
                    false
                ? 'servicio'
                : 'producto',
          },
      nuevo: cual == null,
    );
    if (r == null || !mounted) return;
    final puesto = r.articulo;
    _articulos = cual == null
        ? [..._articulos, ?puesto]
        : [
            for (final a in _articulos)
              if (a['id'] != id) a else ?puesto,
          ];
    _anotar();
  }

  Future<void> _tocarFoto() async {
    FocusScope.of(context).unfocus();
    final id = widget.borrador.id;
    final fotos = ref.read(porMandarProvider).fotos;
    final nueva = _foto;
    final puesta = _datos['foto'] as String?;
    if (nueva != null || puesta != null) {
      final vuelve = nueva != null && puesta != null;
      final que = await elegirOpcionFoto(
        context,
        quitar: vuelve ? 'Dejar la de antes' : 'Quitar la foto',
        detalleQuitar: nueva == null
            ? 'Deja de verse en cuanto guardes'
            : null,
      );
      if (!mounted || que == null) return;
      switch (que) {
        case OpcionFoto.ver:
          return FotoPantalla.abrir(
            context,
            nombre: _escrito().datos['nombre'] as String? ?? 'Mi negocio',
            negocio: id,
            foto: puesta,
            bytes: nueva == null ? null : base64Decode(nueva.jpg),
          );
        case OpcionFoto.quitar:
          if (nueva != null) {
            await fotos.quitar(id);
            if (mounted) _anotar();
          } else {
            _poner('foto', null);
          }
          return;
        case OpcionFoto.otra:
          break;
      }
    }
    if (_eligiendoFoto) return;
    setState(() {
      _eligiendoFoto = true;
      _falloFoto = null;
    });
    String? fallo;
    try {
      final jpg = await elegirFoto();
      if (!mounted) return;
      if (jpg != null) {
        if (await fotos.poner(id, ref.read(nuevoIdProvider)(), jpg)) {
          // La quitó y luego eligió otra: la de antes se ve hasta que se apruebe esta.
          _datos['foto'] = widget.borrador.base['foto'];
          _sucio = true;
        } else {
          fallo = 'No se pudo guardar la foto. Mira si el teléfono tiene sitio.';
        }
      }
    } on PlatformException catch (e) {
      fallo = e.code == 'sin_selector'
          ? 'Este teléfono no tiene con qué elegir fotos.'
          : 'Esa foto no se puede usar. Prueba con otra.';
    } on MissingPluginException {
      fallo = 'Aquí no se pueden elegir fotos.';
    }
    if (!mounted) return;
    setState(() {
      _eligiendoFoto = false;
      _falloFoto = fallo;
    });
    _guardar();
  }

  Future<void> _mandar(MiNegocio? fila) async {
    final faltan = _errores(fila);
    if (faltan.isNotEmpty) {
      final clave = faltan.keys.first;
      final paso = BorradorNegocio.pasos[clave];
      // En el último paso no están los campos: se vuelve a donde se arregla.
      if (_paso == 4 && paso != null) _ir(paso);
      setState(() => _intentado = true);
      return _ensenar(clave);
    }
    final cambiando = fila != null && fila.fase != FaseNegocio.borrador;
    final b = _escrito();
    final aRevision =
        cambiando && fila.aprobado && _vaARevision(fila, b);
    _espera?.cancel();
    setState(() {
      _mandando = true;
      _error = null;
      _yaTiene = false;
    });
    try {
      await _control.mandar(b);
      _sucio = false;
      if (!mounted) return;
      if (cambiando) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              aRevision
                  ? 'Mandado. Lo revisamos antes de enseñarlo.'
                  : 'Guardado.',
            ),
          ),
        );
      }
      widget.alAcabar();
    } on Exception catch (e) {
      if (!mounted) return;
      final texto = falloNegocio(ref.read(funcionesProvider.notifier), e);
      setState(() {
        _mandando = false;
        _error = 'No se mandó. $texto Lo que escribiste está guardado en este teléfono.';
        if (e is! PostgrestException) return;
        _yaTiene = e.code == 'PT409' && e.details == 'tope' && fila == null;
        final paso = BorradorNegocio.pasos[e.details];
        if (_paso == 4 && e.code == '23514' && paso != null) _paso = paso;
      });
    }
  }

  /// Ya tenía uno, puesto quizá desde otro teléfono.
  Future<void> _verElMio() async {
    setState(() => _mandando = true);
    try {
      await _control.pedir();
      if (mounted) widget.alAcabar();
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _mandando = false;
        _error = falloNegocio(ref.read(funcionesProvider.notifier), e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final fila = ref.watch(
      misNegociosProvider.select((m) => m.fila(widget.borrador.id)),
    );
    final encendido = ref.watch(funcionesProvider.select((f) => f.negocios));
    final listas = ref.watch(listasNegociosProvider);
    ref.watch(fotoSinSubirProvider(widget.borrador.id));
    if (!encendido) {
      return const PantallaConPie(
        cabecera: Cabecera(titulo: 'Mi negocio'),
        cuerpo: [MensajeCentrado(icono: Icons.storefront, titulo: yaNoEsta)],
        pie: [],
      );
    }
    final cambiando = fila != null && fila.fase != FaseNegocio.borrador;
    final errores = _intentado ? _errores(fila) : const <String, String>{};
    const hueco = SizedBox(height: Medidas.m);
    final fallo = [
      if (_error case final error?) ...[
        Nota(
          key: const Key('error-negocio'),
          texto: error,
          icono: Icons.error,
          tono: TonoNota.error,
        ),
        if (_yaTiene)
          EnlaceAccion(
            key: const Key('ver-el-mio'),
            texto: 'Ver mi negocio',
            icono: Icons.storefront,
            alPulsar: _mandando ? null : _verElMio,
          ),
        hueco,
      ],
    ];
    if (cambiando) {
      final manda = _vaARevision(fila, _escrito());
      return PantallaConPie(
        cabecera: const Cabecera(
          titulo: 'Cambiar datos',
          accion: BotonAyuda(guia: guiaPonerNegocio, vidrio: false),
        ),
        enBarra: true,
        cuerpo: [...fallo, ..._todoJunto(listas, fila, errores)],
        pie: [
          Boton(
            key: const Key('seguir-negocio'),
            texto: !manda
                ? 'Guardar'
                : fila.aprobado
                ? 'Guardar y mandar a revisar'
                : 'Mandar a revisar',
            icono: manda ? Icons.send : Icons.check,
            cargando: _mandando,
            alPulsar: () => _mandar(fila),
          ),
        ],
      );
    }
    return PopScope(
      canPop: _paso == 1,
      onPopInvokedWithResult: (salio, _) {
        if (!salio && !_mandando) _ir(_paso - 1);
      },
      child: PantallaConPie(
        // Cada paso empieza arriba.
        key: ValueKey(_paso),
        cabecera: Cabecera(
          titulo: _paso == 4 ? 'Revisa: así te verán' : 'Poner mi negocio',
          accion: const BotonAyuda(guia: guiaPonerNegocio, vidrio: false),
        ),
        enBarra: true,
        cuerpo: [
          Text(
            'Paso $_paso de 4: ${_pasos[_paso - 1]}',
            key: const Key('paso-negocio'),
            style: const TextStyle(
              fontSize: Letra.pequeno,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: Medidas.s),
          ExcludeSemantics(
            child: ProgresoPasos(paso: _paso, total: 4, hechosEnVerde: true),
          ),
          hueco,
          ...fallo,
          ...switch (_paso) {
            1 => [..._comoSeLlama(errores), hueco, ..._queEs(listas, errores)],
            2 => [
              ..._dondeEsta(errores),
              hueco,
              ..._comoLlamar(errores),
              hueco,
              ..._cuando(errores),
            ],
            3 => [
              ..._queOfrece(fila, errores),
              hueco,
              ..._enUnaFrase(errores),
              hueco,
              _haceDomicilios(),
              hueco,
              ..._laFoto(listas),
              Nota(
                texto:
                    '${_escrito().pide(listas).contains('precio') ? '' : 'Puedes seguir sin poner nada y añadirlo otro día. '}'
                    'Lo que escribes se guarda solo.',
                icono: Icons.update,
              ),
            ],
            _ => _revisar(listas, fila),
          },
        ],
        pie: [
          Boton(
            key: const Key('seguir-negocio'),
            texto: _paso == 4
                ? 'Mandar a revisar'
                : 'Seguir: ${_pasos[_paso]}',
            icono: _paso == 4
                ? Icons.send
                : _paso == 3
                ? Icons.visibility
                : Icons.arrow_forward,
            cargando: _mandando,
            alPulsar: () => _paso == 4 ? _mandar(fila) : _seguir(fila),
          ),
        ],
      ),
    );
  }

  /// Los datos de uno que ya se mandó. En uno aprobado se dice qué cambia al momento y qué espera.
  List<Widget> _todoJunto(
    ListasNegocios listas,
    MiNegocio fila,
    Map<String, String> errores,
  ) {
    const hueco = SizedBox(height: Medidas.m);
    final alMomento = [
      ..._comoLlamar(errores),
      hueco,
      ..._cuando(errores),
      hueco,
      ..._enUnaFrase(errores),
      hueco,
      _haceDomicilios(),
      // Solo si hace falta para poder mandarlo: lo demás va en su lista (8F11).
      if (_articulos.isNotEmpty ||
          fila.precios == 0 &&
              _escrito().pide(listas).contains('precio')) ...[
        hueco,
        ..._queOfrece(fila, errores),
      ],
    ];
    final conRevision = [
      ..._comoSeLlama(errores),
      hueco,
      ..._queEs(listas, errores),
      hueco,
      ..._dondeEsta(errores),
      if (listas.foto) ...[hueco, ..._laFoto(listas)],
    ];
    if (!fila.aprobado) {
      return [
        if (fila.motivo case final motivo?) ...[
          Nota(
            key: const Key('motivo-negocio'),
            texto: motivo,
            icono: Icons.error,
            tono: TonoNota.error,
          ),
          hueco,
        ],
        ...conRevision,
        hueco,
        ...alMomento,
      ];
    }
    Widget titulo(String texto) => Semantics(
      header: true,
      child: Text(texto, style: Theme.of(context).textTheme.titleLarge),
    );
    return [
      titulo('Cambia al momento'),
      const SizedBox(height: Medidas.xs),
      const Nota(
        key: Key('cambia-al-momento'),
        texto: 'La gente lo ve en cuanto guardas.',
        icono: Icons.bolt,
      ),
      hueco,
      ...alMomento,
      const SizedBox(height: Medidas.l),
      titulo('Lo revisamos antes'),
      const SizedBox(height: Medidas.xs),
      Nota(
        key: const Key('se-revisa-antes'),
        texto: fila.cambios == CambiosNegocio.rechazados
            ? 'No aprobamos lo último: ${fila.motivo ?? 'revisa los datos.'} Corrígelo y mándalo otra vez.'
            : 'Mientras, la gente sigue viendo lo de ahora.',
        icono: Icons.hourglass_top,
        tono: fila.cambios == CambiosNegocio.rechazados
            ? TonoNota.error
            : null,
      ),
      hueco,
      ...conRevision,
    ];
  }

  /// Lo que está mal de algo que no es un campo de texto.
  List<Widget> _mal(String? error) => [
    if (error != null) ...[
      const SizedBox(height: Medidas.s),
      Nota(texto: error, icono: Icons.error, error: true),
    ],
  ];

  List<Widget> _comoSeLlama(Map<String, String> errores) => [
    Campo(
      key: _sitio('nombre'),
      claveCampo: const Key('nombre-negocio'),
      etiqueta: 'Nombre',
      controlador: _nombre,
      icono: Icons.storefront,
      pista: 'Taller Los Pinos',
      mayusculas: TextCapitalization.sentences,
      error: errores['nombre'],
      alCambiar: _anotar,
    ),
  ];

  List<Widget> _queEs(ListasNegocios listas, Map<String, String> errores) {
    final elegida = _datos['categoria'] as int?;
    final otras = [
      if (_datos['otras'] case final List<dynamic> o) ...o.whereType<int>(),
    ];
    final todas = listas.categorias;
    if (todas.isEmpty) {
      return [
        const Nota(
          key: Key('sin-categorias'),
          texto: 'Sin internet no podemos enseñarte las categorías. Sigue con lo demás y elígela cuando vuelva.',
          icono: Icons.cloud_off,
          tono: TonoNota.aviso,
        ),
        EnlaceAccion(
          key: const Key('traer-categorias'),
          texto: 'Probar otra vez',
          icono: Icons.refresh,
          alPulsar: () =>
              ref.read(listasNegociosProvider.notifier).pedir().ignore(),
        ),
      ];
    }
    // Plegadas: las dos primeras o la elegida y la primera.
    final cortas = todas.take(2).toList();
    final suya = listas.categoria(elegida);
    if (suya != null && !cortas.contains(suya)) {
      cortas
        ..removeLast()
        ..insert(0, suya);
    }
    final visibles = _todas ? todas : cortas;
    final columnas = letraMuyGrande(context) ? 1 : 2;
    final papeles = _escrito().pide(listas).contains('papeles');
    return [
      Text(
        '¿Qué es, sobre todo?',
        key: _sitio('categoria'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: Medidas.s),
      Column(
        key: const Key('cuadros-categoria'),
        children: [
          for (var i = 0; i < visibles.length; i += columnas) ...[
            if (i > 0) const SizedBox(height: Medidas.s),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < i + columnas; j++) ...[
                    if (j > i) const SizedBox(width: Medidas.s),
                    Expanded(
                      child: j < visibles.length
                          ? _Cuadro(
                              categoria: visibles[j],
                              elegida: visibles[j].id == elegida,
                              alPulsar: () {
                                final id = visibles[j].id;
                                _datos['otras'] = _oNada(
                                  otras.where((o) => o != id),
                                );
                                _poner('categoria', id);
                              },
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
      ..._mal(errores['categoria']),
      if (!_todas && todas.length > cortas.length)
        EnlaceAccion(
          key: const Key('ver-categorias'),
          texto: todas.length - cortas.length == 1
              ? 'Ver la otra categoría'
              : 'Ver las otras ${todas.length - cortas.length} categorías',
          icono: Icons.expand_more,
          alPulsar: () => setState(() => _todas = true),
        ),
      if (elegida != null && listas.otras > 0 && todas.length > 1) ...[
        const SizedBox(height: Medidas.sm),
        Text(
          '¿Hace algo más? Hasta ${listas.otras}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: Medidas.s),
        SingleChildScrollView(
          key: const Key('otras-categorias'),
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: Medidas.s,
            children: [
              for (final c in todas)
                if (c.id != elegida)
                  ChipOpcion(
                    key: Key('otra-${c.id}'),
                    texto: c.nombre,
                    icono: otras.contains(c.id)
                        ? Icons.check
                        : iconoDeClave(c.icono),
                    seleccionado: otras.contains(c.id),
                    alPulsar: otras.contains(c.id)
                        ? () => _poner(
                            'otras',
                            _oNada(otras.where((o) => o != c.id)),
                          )
                        : otras.length < listas.otras
                        ? () => _poner('otras', _oNada([...otras, c.id]))
                        : null,
                  ),
            ],
          ),
        ),
      ],
      if (papeles) ...[
        const SizedBox(height: Medidas.sm),
        const Nota(
          key: Key('pide-papeles'),
          texto: 'Para esto tendrás que enseñar tus papeles antes de publicarlo. No guardamos copia.',
          icono: Icons.description,
          tono: TonoNota.aviso,
        ),
      ],
    ];
  }

  /// En el orden en que las devuelve el servidor.
  static List<int>? _oNada(Iterable<int> ids) =>
      ids.isEmpty ? null : (ids.toList()..sort());

  List<Widget> _dondeEsta(Map<String, String> errores) {
    final puesto = _punto != null;
    final direccion = _direccion.text.trim();
    return [
      ListaFilas(
        key: _sitio('sitio'),
        filas: [
          FilaAccion(
            key: const Key('sitio-negocio'),
            icono: Icons.place,
            tono: Tono.acento,
            titulo: !puesto
                ? 'Marcar el sitio en el mapa'
                : direccion.isEmpty
                ? 'Sitio marcado en el mapa'
                : direccion,
            detalle: _buscandoSitio && !puesto
                ? 'Buscando dónde estás. También puedes tocar aquí'
                : !puesto
                ? 'Toca y mueve el mapa hasta la puerta'
                : _aqui
                ? 'Donde estás ahora. Toca para corregirlo'
                : 'Toca para cambiarlo en el mapa',
            alPulsar: _elegirSitio,
          ),
        ],
      ),
      ..._mal(errores['sitio']),
      const SizedBox(height: Medidas.m),
      Campo(
        key: _sitio('direccion'),
        claveCampo: const Key('direccion-escrita'),
        etiqueta: 'Dirección, como se la dirías a alguien',
        controlador: _direccion,
        icono: Icons.signpost,
        pista: 'Calle, número y entre qué calles',
        mayusculas: TextCapitalization.sentences,
        lineas: 3,
        error: errores['direccion'],
        alCambiar: _anotar,
      ),
    ];
  }

  List<Widget> _comoLlamar(Map<String, String> errores) => [
    Campo(
      key: _sitio('telefono'),
      claveCampo: const Key('telefono-negocio'),
      etiqueta: 'Teléfono',
      controlador: _telefono,
      icono: Icons.call,
      teclado: TextInputType.phone,
      autorrelleno: const [AutofillHints.telephoneNumber],
      error: errores['telefono'],
      alCambiar: _anotar,
    ),
    const SizedBox(height: Medidas.sm),
    FilaInterruptor(
      key: const Key('con-whatsapp'),
      titulo: 'También por WhatsApp',
      detalle: !_conWhatsapp
          ? 'No sale el botón de WhatsApp'
          : _otroWhatsapp
          ? 'Con otro número'
          : 'Con ese mismo número',
      valor: _conWhatsapp,
      alCambiar: (v) {
        _conWhatsapp = v;
        if (!v) _otroWhatsapp = false;
        _anotar();
      },
    ),
    if (_conWhatsapp && !_otroWhatsapp)
      EnlaceAccion(
        key: const Key('otro-whatsapp'),
        texto: 'Mi WhatsApp es otro número',
        icono: Icons.chat,
        alPulsar: () {
          _otroWhatsapp = true;
          _anotar();
        },
      ),
    if (_conWhatsapp && _otroWhatsapp) ...[
      const SizedBox(height: Medidas.sm),
      Campo(
        key: _sitio('whatsapp'),
        claveCampo: const Key('whatsapp-escrito'),
        etiqueta: 'WhatsApp',
        controlador: _whatsapp,
        icono: Icons.chat,
        teclado: TextInputType.phone,
        error: errores['whatsapp'],
        alCambiar: _anotar,
      ),
    ],
  ];

  List<Widget> _cuando(Map<String, String> errores) {
    final h = Horario.leer(_datos['horario']);
    return [
      ListaFilas(
        key: _sitio('horario'),
        filas: [
          FilaAccion(
            key: const Key('horario-negocio'),
            icono: Icons.schedule,
            tono: Tono.neutro,
            titulo: 'Horario',
            detalle: h.vacio
                ? 'Toca para poner cuándo abres'
                : h.resumen(de24: MediaQuery.alwaysUse24HourFormatOf(context)),
            alPulsar: _elegirHorario,
          ),
        ],
      ),
      ..._mal(errores['horario']),
    ];
  }

  List<Widget> _queOfrece(MiNegocio? fila, Map<String, String> errores) => [
    Text(
      '¿Qué ofreces?',
      key: _sitio('precio'),
      style: Theme.of(context).textTheme.titleMedium,
    ),
    const SizedBox(height: Medidas.s),
    if (fila != null && fila.articulos > 0) ...[
      Nota(
        texto: 'Ya tienes puesto: ${fila.loQueOfrece}. Aquí puedes añadir más.',
        icono: Icons.list_alt,
      ),
      const SizedBox(height: Medidas.s),
    ],
    if (_articulos.isNotEmpty)
      ListaFilas(
        filas: [
          for (final a in _articulos)
            FilaAccion(
              key: Key('articulo-${a['id']}'),
              icono: a['clase'] == 'servicio' ? Icons.build : Icons.sell,
              titulo: a['nombre'] as String,
              detalle: switch (a['precio']) {
                final int precio => '${precioTexto(precio.toDouble())} CUP',
                _ => 'Sin precio: te lo preguntarán',
              },
              alPulsar: () => _articulo(a),
            ),
        ],
      ),
    ..._mal(errores['precio']),
    if (_articulos.length < _maximoArticulos)
      EnlaceAccion(
        key: const Key('anadir-articulo'),
        texto: _articulos.isEmpty ? 'Añadir lo que ofreces' : 'Añadir otro',
        icono: Icons.add,
        alPulsar: _articulo,
      ),
  ];

  List<Widget> _enUnaFrase(Map<String, String> errores) => [
    Campo(
      key: _sitio('descripcion'),
      claveCampo: const Key('descripcion-negocio'),
      etiqueta: 'Cuéntalo en una frase (opcional)',
      controlador: _descripcion,
      icono: Icons.notes,
      pista: 'Arreglamos motos en el día',
      mayusculas: TextCapitalization.sentences,
      lineas: 4,
      error: errores['descripcion'],
      alCambiar: _anotar,
    ),
  ];

  Widget _haceDomicilios() {
    final si = _datos['domicilios'] == true;
    return FilaInterruptor(
      key: const Key('hace-domicilios'),
      titulo: 'Hago domicilios',
      detalle: si ? 'Los lleva un conductor' : 'La gente viene a buscarlo',
      valor: si,
      alCambiar: (v) => _poner('domicilios', v),
    );
  }

  List<Widget> _laFoto(ListasNegocios listas) {
    if (!listas.foto) return const [];
    final hay = _foto != null || _datos['foto'] != null;
    return [
      ListaFilas(
        filas: [
          FilaAccion(
            key: const Key('foto-negocio'),
            icono: hay ? Icons.image : Icons.add_a_photo,
            tono: hay ? Tono.acento : Tono.neutro,
            titulo: hay ? 'Tu foto está puesta' : 'Poner una foto',
            detalle: hay
                ? 'Toca para verla, cambiarla o quitarla'
                : 'Opcional. Una sola, ligera',
            cargando: _eligiendoFoto,
            alPulsar: _tocarFoto,
          ),
        ],
      ),
      ..._mal(
        _falloFoto ??
            switch (_foto?.motivo) {
              final motivo? => 'No se puso: $motivo.',
              null => null,
            },
      ),
      const SizedBox(height: Medidas.m),
    ];
  }

  List<Widget> _revisar(ListasNegocios listas, MiNegocio? fila) {
    final d = _escrito().datos;
    final conPrecio =
        _articulos.where((a) => a['precio'] != null).firstOrNull ??
        _articulos.firstOrNull;
    final negocio = Negocio.leer({
      ...d,
      'id': widget.borrador.id,
      if (conPrecio != null) 'articulo': conPrecio,
    });
    final horario = Horario.leer(d['horario']);
    final p = Paleta.de(context);
    final raya = Divider(height: 1, thickness: 1, color: p.borde);
    final whatsapp = d['whatsapp'] as String?;
    return [
      if (negocio != null) ...[
        // Es una muestra: no se abre.
        IgnorePointer(
          child: Material(
            color: p.superficie,
            borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
            child: FilaNegocio(
              negocio,
              key: const Key('asi-te-veran'),
              icono: listas.categoria(negocio.categoria)?.icono,
              alPulsar: () {},
            ),
          ),
        ),
        const SizedBox(height: Medidas.sm),
      ],
      Tarjeta(
        relleno: const EdgeInsets.symmetric(
          horizontal: Medidas.m,
          vertical: Medidas.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Cuenta(
              'Qué es',
              [
                for (final id in [?negocio?.categoria, ...?negocio?.otras])
                  ?listas.categoria(id)?.nombre,
              ].join(', '),
            ),
            raya,
            Cuenta('Sitio', d['direccion'] as String? ?? ''),
            raya,
            Cuenta('Teléfono', d['telefono'] as String? ?? ''),
            if (whatsapp != null) ...[raya, Cuenta('WhatsApp', whatsapp)],
            if (!horario.vacio) ...[
              raya,
              Cuenta(
                'Horario',
                horario.resumen(
                  de24: MediaQuery.alwaysUse24HourFormatOf(context),
                ),
              ),
            ],
            if (_articulos.isNotEmpty) ...[
              raya,
              Cuenta(
                'Lo que ofreces',
                _articulos.map((a) => a['nombre']).join(', '),
              ),
            ],
            if (d['descripcion'] case final String texto) ...[
              raya,
              Cuenta('En una frase', texto),
            ],
            raya,
            Cuenta('Domicilios', d['domicilios'] == true ? 'Sí' : 'No'),
            if (listas.foto) ...[
              raya,
              Cuenta(
                'Foto',
                _foto != null || d['foto'] != null ? 'Sí' : 'No',
              ),
            ],
          ],
        ),
      ),
      EnlaceAccion(
        key: const Key('cambiar-algo'),
        texto: 'Cambiar algo',
        icono: Icons.edit,
        alPulsar: _mandando ? null : () => _ir(1),
      ),
      const Nota(
        key: Key('es-publico'),
        texto: 'Todos verán estos datos. Antes de publicarlo lo revisa una persona.',
        icono: Icons.info,
      ),
    ];
  }
}

/// Una categoría, con su icono en grande.
class _Cuadro extends StatelessWidget {
  const new({
    required this.categoria,
    required this.elegida,
    required this.alPulsar,
  });

  final CategoriaNegocio categoria;
  final bool elegida;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      button: true,
      selected: elegida,
      child: Material(
        key: Key('cuadro-${categoria.id}'),
        color: elegida ? p.primarioSuave : p.superficieAlta,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
          side: BorderSide(
            color: elegida ? p.primarioTexto : p.borde,
            width: elegida ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: alPulsar,
          child: Padding(
            padding: const EdgeInsets.all(Medidas.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Icon(
                      iconoDeClave(categoria.icono),
                      size: 32,
                      color: p.primarioTexto,
                    ),
                    if (elegida)
                      Icon(Icons.check_circle, color: p.primarioTexto),
                  ],
                ),
                const SizedBox(height: Medidas.s),
                Text(
                  categoria.nombre,
                  style: const TextStyle(
                    fontSize: Letra.grande,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
