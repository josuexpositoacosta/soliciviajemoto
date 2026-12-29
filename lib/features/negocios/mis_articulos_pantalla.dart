import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/negocios/articulo_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/cola_articulos.dart';
import 'package:soliciviajemoto/features/negocios/mi_negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart' show precioTexto;
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart'
    show nuevoIdProvider;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show letraMuyGrande;
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que se ve de un artículo en la lista: cómo queda y, si hay, lo que tiene sin mandar.
typedef _Fila = ({String id, Map<String, dynamic> vista, Entrada? entrada});

/// «320 CUP la libra», «desde 10 CUP», «A acordar».
String precioDeArticulo(Map<String, dynamic> a) {
  if (a['tipo_precio'] == 'acordar') return 'A acordar';
  final precio = a['precio'];
  if (precio is! int) return 'Sin precio';
  return [
    if (a['tipo_precio'] == 'desde') 'desde',
    '${precioTexto(precio.toDouble())} CUP',
    ?a['unidad'] as String?,
  ].join(' ');
}

/// Sin tildes ni mayúsculas, para buscar en lo guardado.
String _llano(String t) => t
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u');

/// NE6 · «Lo que vendo»: la lista del dueño, por partes. Todo cambio se guarda en el teléfono y sale solo.
class MisArticulosPantalla extends ConsumerStatefulWidget {
  const new({required this.negocio, super.key});

  final String negocio;

  /// Lo que dura el «Deshacer» de quitar.
  static const paraDeshacer = Duration(seconds: 6);

  @override
  ConsumerState<MisArticulosPantalla> createState() =>
      _MisArticulosPantallaState();
}

class _MisArticulosPantallaState extends ConsumerState<MisArticulosPantalla> {
  static const _pausa = Duration(milliseconds: 500);

  late final ColaArticulos _cola = ref.read(porMandarProvider).articulos;
  late final ServidorNegocios _servidor = ref.read(servidorNegociosProvider);
  late final StreamSubscription<Envio> _oir;
  late final StreamSubscription<void> _vuelve;
  Timer? _espera;
  final _buscar = TextEditingController();

  late String _clase = _claseInicial();
  String? _seccion;
  String _texto = '';

  /// null: aún no se saben.
  List<Map<String, dynamic>>? _filas;
  Object? _tras;
  List<String> _secciones = const [];

  /// Lo que se ve es lo guardado, de entonces.
  DateTime? _de;
  Object? _fallo;
  bool _pidiendoMas = false;
  String? _falloMas;

  /// Por qué no salió lo que hay sin mandar, si no fue la red.
  String? _falloEnvio;
  bool _confirmando = false;
  Map<String, Entrada> _pendientes = const {};

  /// Para no hacer caso a la respuesta de una búsqueda que ya no es.
  int _pedido = 0;

  MiNegocio? get _negocio => ref.read(misNegociosProvider).fila(widget.negocio);

  String _claseInicial() {
    final n = _negocio;
    final servicios = n?.servicios ?? 0;
    final productos = (n?.articulos ?? 0) - servicios;
    if (servicios > 0 && productos <= 0) return 'servicio';
    if (productos > 0 && servicios <= 0) return 'producto';
    final primero = ref
        .read(listasNegociosProvider)
        .categoria(n?.crudo['categoria'] as int?)
        ?.serviciosPrimero;
    return primero == true ? 'servicio' : 'producto';
  }

  @override
  void initState() {
    super.initState();
    _oir = _cola.cambios.listen((e) => unawaited(_alCambiar(e)));
    _vuelve = ref
        .read(avisoRedProvider)
        .vuelve
        .listen((_) => unawaited(_volvioLaRed()));
    unawaited(ref.read(listasNegociosProvider.notifier).pedir());
    unawaited(_cargar());
  }

  @override
  void dispose() {
    _espera?.cancel();
    unawaited(_oir.cancel());
    unawaited(_vuelve.cancel());
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _volvioLaRed() async {
    if (_de != null || _fallo != null) return _cargar();
    await _mandar();
  }

  Future<void> _mandar() async {
    try {
      await _cola.enviar(_servidor);
      if (mounted) setState(() => _falloEnvio = null);
    } on Exception catch (e) {
      if (!mounted) return;
      final apagada = ref.read(funcionesProvider.notifier).siSeApago(e);
      setState(
        () => _falloEnvio = apagada ?? (sinRedPara(e) ? null : 'No se pudo mandar.'),
      );
    }
  }

  Future<void> _alCambiar(Envio e) async {
    if (e.negocio != widget.negocio) return;
    final pendientes = await _cola.leer(widget.negocio);
    if (!mounted) return;
    setState(() {
      _pendientes = pendientes;
      _ponerMandados(e.mandados);
    });
    if (e.mandados.isEmpty) return;
    await ref
        .read(misNegociosProvider.notifier)
        .resumenArticulos(widget.negocio, e.resumen);
    if (mounted) await _guardarVista();
  }

  /// Lo que el servidor ya guardó, puesto en lo cargado: así no hay que volver a pedirlo.
  void _ponerMandados(List<Map<String, dynamic>> mandados) {
    final filas = _filas;
    if (filas == null || mandados.isEmpty) return;
    final por = {for (final c in mandados) c['id']: c};
    final habia = {for (final f in filas) f['id']};
    _filas = [
      for (final f in filas)
        if (por[f['id']] case final c?)
          ?(c['borrar'] == true ? null : aplicarCambio(f, c))
        else
          f,
      for (final c in mandados)
        if (c['borrar'] != true && !habia.contains(c['id']) && c['nombre'] != null)
          aplicarCambio(null, c),
    ];
  }

  Future<void> _cargar() async {
    final pedido = ++_pedido;
    await null;
    if (!mounted || !ref.read(funcionesProvider).negocios) return;
    setState(() {
      _filas = null;
      _tras = null;
      _de = null;
      _fallo = null;
      _falloMas = null;
      _pidiendoMas = false;
    });
    final pendientes = await _cola.leer(widget.negocio);
    if (!mounted || pedido != _pedido) return;
    setState(() => _pendientes = pendientes);
    // Primero sale lo que quedó, para que lo que llegue ya lo traiga.
    await _mandar();
    if (!mounted || pedido != _pedido) return;
    try {
      final r = await ref
          .read(negociosRepositorioProvider)
          .articulos(
            widget.negocio,
            clase: _clase,
            seccion: _seccion,
            texto: _texto,
          );
      if (!mounted || pedido != _pedido) return;
      setState(() {
        _filas = _leer(r['filas']);
        _tras = r['tras'];
        if (_seccion == null && _texto.length < 2) {
          _secciones = _textos(r['secciones']);
        }
      });
      await _guardarVista();
    } on Exception catch (e) {
      if (!mounted || pedido != _pedido) return;
      ref.read(funcionesProvider.notifier).siSeApago(e);
      final guardada = sinRedPara(e) ? (await _vistas())[_claveVista] : null;
      if (!mounted || pedido != _pedido) return;
      setState(() {
        _fallo = e;
        _filas = [];
        if (guardada case {'en': final int en, 'filas': final List<dynamic> f}) {
          _filas = _leer(f).where(_cuadra).toList();
          _secciones = _textos(guardada['secciones']);
          _de = DateTime.fromMillisecondsSinceEpoch(en);
        }
      });
    }
  }

  static List<Map<String, dynamic>> _leer(Object? filas) => [
    if (filas is List)
      ...filas.whereType<Map<String, dynamic>>().where((f) => f['id'] is String),
  ];

  static List<String> _textos(Object? f) => [
    if (f is List) ...f.whereType<String>(),
  ];

  String get _claveVista => '${widget.negocio}/$_clase';

  Future<Map<String, dynamic>> _vistas() async {
    final usuario = ref.read(usuarioConPerfilProvider);
    if (usuario == null) return {};
    return await ref
            .read(copiaLocalProvider)
            .leer(usuario, ParteCopia.articulosVistos) ??
        {};
  }

  /// Lo cargado sin filtrar, para verlo sin internet.
  Future<void> _guardarVista() async {
    final filas = _filas;
    final usuario = ref.read(usuarioConPerfilProvider);
    if (usuario == null || filas == null || _seccion != null) return;
    if (_texto.length >= 2 || _fallo != null) return;
    final clave = _claveVista;
    final nueva = {
      'en': ref.read(relojProvider)().millisecondsSinceEpoch,
      'filas': filas.where((f) => _claseDe(f) == _clase).toList(),
      'secciones': _secciones,
    };
    final copia = ref.read(copiaLocalProvider);
    await copia.guardar(usuario, ParteCopia.articulosVistos, {
      ...await _vistas(),
      clave: nueva,
    });
  }

  Future<void> _pedirMas() async {
    final pedido = _pedido;
    setState(() {
      _pidiendoMas = true;
      _falloMas = null;
    });
    try {
      final r = await ref
          .read(negociosRepositorioProvider)
          .articulos(
            widget.negocio,
            clase: _clase,
            seccion: _seccion,
            texto: _texto,
            tras: _tras,
          );
      if (!mounted || pedido != _pedido) return;
      final habia = {for (final f in _filas!) f['id']};
      setState(() {
        _pidiendoMas = false;
        _filas = [
          ..._filas!,
          ..._leer(r['filas']).where((f) => !habia.contains(f['id'])),
        ];
        _tras = r['tras'];
      });
      await _guardarVista();
    } on Exception catch (e) {
      if (!mounted || pedido != _pedido) return;
      setState(() {
        _pidiendoMas = false;
        _falloMas = sinRedPara(e)
            ? 'Sin internet: faltan más por traer.'
            : 'No se pudieron traer los demás.';
      });
    }
  }

  static String _claseDe(Map<String, dynamic> a) =>
      a['clase'] == 'servicio' ? 'servicio' : 'producto';

  bool _cuadra(Map<String, dynamic> a) =>
      _claseDe(a) == _clase &&
      (_seccion == null || a['seccion'] == _seccion) &&
      (_texto.length < 2 ||
          _llano(a['nombre'] as String? ?? '').contains(_llano(_texto)));

  /// Lo rechazado arriba, después lo nuevo sin mandar y después lo del servidor con sus cambios puestos.
  List<_Fila> _lista() {
    final cargadas = _filas ?? const <Map<String, dynamic>>[];
    final ids = {for (final f in cargadas) f['id']};
    Map<String, dynamic> vista(Entrada e) => e['visto'] as Map<String, dynamic>;
    return [
      for (final MapEntry(:key, :value) in _pendientes.entries)
        if (value['motivo'] != null) (id: key, vista: vista(value), entrada: value),
      for (final MapEntry(:key, :value) in _pendientes.entries)
        if (value['motivo'] == null &&
            value['nuevo'] == true &&
            !ids.contains(key) &&
            (value['cambio'] as Map)['borrar'] != true &&
            _cuadra(vista(value)))
          (id: key, vista: vista(value), entrada: value),
      for (final f in cargadas) ?_delServidor(f),
    ];
  }

  _Fila? _delServidor(Map<String, dynamic> f) {
    final e = _pendientes[f['id']];
    final cambio = e?['cambio'] as Map<String, dynamic>?;
    // Lo rechazado ya está arriba y lo que se va a quitar no se enseña.
    if (e?['motivo'] != null || cambio?['borrar'] == true) return null;
    final vista = cambio == null ? f : aplicarCambio(f, cambio);
    return _claseDe(vista) == _clase
        ? (id: f['id'] as String, vista: vista, entrada: e)
        : null;
  }

  /// Cuántos tendrá cuando salga lo pendiente.
  int _cuantos(MiNegocio? n) {
    var total = n?.articulos ?? 0;
    for (final e in _pendientes.values) {
      if (e['motivo'] != null) continue;
      final borrar = (e['cambio'] as Map)['borrar'] == true;
      if (e['nuevo'] == true && !borrar) total++;
      if (e['nuevo'] != true && borrar) total--;
    }
    return total;
  }

  void _buscarEsto(String escrito) {
    _espera?.cancel();
    _espera = Timer(_pausa, () {
      final texto = escrito.trim();
      // Con una letra sola el servidor no busca.
      final busca = texto.runes.length >= 2 ? texto : '';
      if (busca == _texto) return;
      _texto = busca;
      unawaited(_cargar());
    });
  }

  void _cambiarClase(String clase) {
    if (clase == _clase) return;
    _clase = clase;
    _seccion = null;
    _secciones = const [];
    unawaited(_cargar());
  }

  Future<void> _hay(_Fila f, bool hay) async {
    await _cola.apuntar(widget.negocio, {'id': f.id, 'hay': hay}, visto: f.vista);
    await _mandar();
  }

  /// Si su categoría pide precio y este es el único que lo tendría.
  bool _hacePrecio(_Fila? f) {
    final n = _negocio;
    final listas = ref.read(listasNegociosProvider);
    final pide = [
      n?.crudo['categoria'],
      if (n?.crudo['otras'] case final List<dynamic> o) ...o,
    ].any((id) => id is int && (listas.categoria(id)?.pide.contains('precio') ?? false));
    if (!pide) return false;
    final suyo = f?.vista['precio'] != null && f?.entrada?['nuevo'] != true;
    final otros = (n?.precios ?? 0) - (suyo ? 1 : 0);
    return otros <= 0 &&
        !_pendientes.entries.any(
          (e) => e.key != f?.id && (e.value['cambio'] as Map)['precio'] != null,
        );
  }

  void _abrirArticulo([_Fila? f]) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final listas = ref.read(listasNegociosProvider);
    final caben = listas.productos - _cuantos(_negocio);
    final secciones = {
      ..._secciones,
      for (final a in _lista()) ?a.vista['seccion'] as String?,
    }.toList();
    Navigator.of(context)
        .push<bool>(
          MaterialPageRoute(
            builder: (_) => ArticuloPantalla(
              articulo: f?.vista,
              clase: _clase,
              secciones: secciones,
              pidePrecio: _hacePrecio(f),
              caben: caben,
              nuevoId: ref.read(nuevoIdProvider),
              alGuardar: (cambio, {required bool nuevo}) async {
                await _cola.apuntar(
                  widget.negocio,
                  cambio,
                  visto: f?.vista,
                  nuevo: nuevo,
                );
                unawaited(_mandar());
              },
            ),
          ),
        )
        .then((quitar) {
          if (quitar == true && f != null && mounted) unawaited(_quitar(f));
        })
        .ignore();
  }

  Future<void> _quitar(_Fila f) async {
    final mensajes = ScaffoldMessenger.of(context);
    final cola = _cola;
    final servidor = _servidor;
    final antes = f.entrada;
    final negocio = widget.negocio;
    await cola.apuntar(
      negocio,
      {'id': f.id, 'borrar': true},
      visto: f.vista,
      tras: ref.read(relojProvider)().add(MisArticulosPantalla.paraDeshacer),
    );
    final aviso = mensajes.showSnackBar(
      SnackBar(
        duration: MisArticulosPantalla.paraDeshacer,
        persist: false,
        content: Text('Quitaste «${f.vista['nombre']}».'),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () =>
              unawaited(cola.reponer(negocio, f.id, antes)),
        ),
      ),
    );
    final como = await aviso.closed;
    if (como == SnackBarClosedReason.action) return;
    // El aviso puede quitarse antes de tiempo (al abrir otro): ya no hay que esperar.
    await cola.soltar(negocio, f.id);
    if (mounted) return _mandar();
    try {
      await cola.enviar(servidor);
    } on Exception {
      // Sigue guardado.
    }
  }

  Future<void> _preciosIgual() async {
    setState(() => _confirmando = true);
    String? fallo;
    try {
      await _cola.enviar(_servidor);
      await ref
          .read(misNegociosProvider.notifier)
          .confirmarPrecios(widget.negocio);
    } on Exception catch (e) {
      if (!mounted) return;
      fallo = falloNegocio(ref.read(funcionesProvider.notifier), e);
    }
    if (!mounted) return;
    setState(() => _confirmando = false);
    if (fallo == null) return _cargar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(fallo)));
  }

  @override
  Widget build(BuildContext context) {
    final n = ref.watch(misNegociosProvider.select((m) => m.fila(widget.negocio)));
    final encendido = ref.watch(funcionesProvider.select((f) => f.negocios));
    final listas = ref.watch(listasNegociosProvider);
    const cabecera = Cabecera(
      titulo: 'Lo que vendo',
      accion: BotonAyuda(guia: guiaMisArticulos, vidrio: false),
    );
    if (!encendido) {
      return const PantallaConPie(
        cabecera: cabecera,
        cuerpo: [MensajeCentrado(icono: Icons.storefront, titulo: yaNoEsta)],
        pie: [],
      );
    }
    final filas = _filas == null ? null : _lista();
    final total = _cuantos(n);
    final lleno = total >= listas.productos;
    final vacio =
        total <= 0 && _fallo == null && filas != null && filas.isEmpty;
    final sinMandar = _pendientes.values.where((e) => e['motivo'] == null).length;
    final rechazados = _pendientes.length - sinMandar;
    final viejos = n?.preciosViejos ?? 0;
    final p = Paleta.de(context);
    const hueco = SizedBox(height: Medidas.sm);
    return PantallaConPie(
      cabecera: cabecera,
      enBarra: true,
      porPartes: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_de case final de?) ...[
                Nota(
                  key: const Key('lista-guardada'),
                  texto:
                      'Sin internet. Esto es ${deCuandoTexto(de, ref.read(relojProvider)(), de24: MediaQuery.alwaysUse24HourFormatOf(context))}. Puedes cambiar lo que quieras.',
                  icono: Icons.cloud_off,
                  tono: TonoNota.aviso,
                ),
                hueco,
              ] else if (_fallo case final fallo?) ...[
                Nota(
                  key: const Key('fallo-lista'),
                  texto: sinRedPara(fallo)
                      ? 'Sin internet: no tenemos tu lista guardada. Puedes añadir y saldrá después.'
                      : falloNegocio(ref.read(funcionesProvider.notifier), fallo),
                  icono: sinRedPara(fallo) ? Icons.cloud_off : Icons.error,
                  tono: TonoNota.aviso,
                ),
                EnlaceAccion(
                  key: const Key('reintentar-lista'),
                  texto: 'Reintentar',
                  icono: Icons.refresh,
                  alPulsar: _cargar,
                ),
                hueco,
              ],
              if (rechazados > 0) ...[
                Nota(
                  key: const Key('rechazados'),
                  texto: rechazados == 1
                      ? 'Un cambio no se guardó. Está el primero, con el porqué.'
                      : '$rechazados cambios no se guardaron. Están los primeros, con el porqué.',
                  icono: Icons.error,
                  tono: TonoNota.error,
                ),
                hueco,
              ],
              if (sinMandar > 0) ...[
                Nota(
                  key: const Key('sin-mandar'),
                  texto:
                      '${_falloEnvio ?? ''} ${sinMandar == 1 ? 'Un cambio sin mandar. Sale solo' : '$sinMandar cambios sin mandar. Salen solos'} cuando haya internet.'
                          .trim(),
                  icono: Icons.cloud_upload,
                  tono: TonoNota.aviso,
                ),
                EnlaceAccion(
                  key: const Key('mandar-ahora'),
                  texto: 'Mandar ahora',
                  icono: Icons.send,
                  alPulsar: _mandar,
                ),
                hueco,
              ],
              if (viejos > 0) ...[
                Nota(
                  key: const Key('precios-viejos'),
                  texto: viejos == 1
                      ? 'Un precio ya no se ve por viejo.'
                      : '$viejos precios ya no se ven por viejos.',
                  icono: Icons.event_busy,
                  tono: TonoNota.aviso,
                ),
                EnlaceAccion(
                  key: const Key('precios-siguen-igual'),
                  texto: _confirmando
                      ? 'Guardando…'
                      : 'Mis precios siguen igual',
                  icono: Icons.check,
                  alPulsar: _confirmando ? null : _preciosIgual,
                ),
                hueco,
              ],
              if (!vacio) ...[
                Campo(
                  key: const Key('buscar-en-lo-mio'),
                  claveCampo: const Key('buscar-mio'),
                  etiqueta: 'Buscar en lo mío',
                  controlador: _buscar,
                  icono: Icons.search,
                  alCambiar: _buscarEsto,
                ),
                hueco,
                Segmentado<String>(
                  key: const Key('clase-lista'),
                  valor: _clase,
                  opciones: const [
                    (valor: 'producto', texto: 'Productos', icono: null),
                    (valor: 'servicio', texto: 'Servicios', icono: null),
                  ],
                  alCambiar: _cambiarClase,
                ),
                if (_secciones.isNotEmpty) ...[
                  hueco,
                  SingleChildScrollView(
                    key: const Key('secciones'),
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: Medidas.s,
                      children: [
                        for (final s in _secciones)
                          ChipOpcion(
                            key: Key('seccion-$s'),
                            texto: s,
                            seleccionado: s == _seccion,
                            alPulsar: () {
                              _seccion = s == _seccion ? null : s;
                              unawaited(_cargar());
                            },
                          ),
                      ],
                    ),
                  ),
                ],
                hueco,
                Text(
                  lleno
                      ? 'Ya tienes $total de ${listas.productos}, entre productos y servicios. Quita uno para añadir otro.'
                      : 'Llevas $total de ${listas.productos} que caben, entre productos y servicios.',
                  key: const Key('tope'),
                  style: TextStyle(
                    fontSize: Letra.pequeno,
                    fontWeight: listas.productos - total <= 10
                        ? FontWeight.w700
                        : null,
                    color: listas.productos - total <= 10 ? p.texto : p.tenue,
                  ),
                ),
                hueco,
              ],
            ],
          ),
        ),
        ListaPorPartes<_Fila>(
          filas: filas,
          clave: (f) => f.id,
          tarjeta: const EdgeInsets.symmetric(horizontal: Medidas.sm),
          separador: Divider(height: 1, thickness: 1, color: p.borde),
          hayMas: _tras != null,
          pedirMas: (_) => unawaited(_pedirMas()),
          pidiendoMas: _pidiendoMas,
          fallo: _falloMas,
          mientras: const Padding(
            padding: EdgeInsets.all(Medidas.xl),
            child: Center(
              child: CircularProgressIndicator(semanticsLabel: 'Trayendo tu lista'),
            ),
          ),
          vacio: _fallo != null
              ? null
              : vacio
              ? const MensajeCentrado(
                  key: Key('nada-puesto'),
                  icono: Icons.shopping_bag,
                  titulo: 'Todavía no hay nada',
                  detalle:
                      'Lo que pongas aquí sale cuando la gente lo busca. Empieza por lo que más te piden, di a cómo está y '
                      'apaga lo que se acabe.',
                )
              : MensajeCentrado(
                  key: const Key('nada-aqui'),
                  icono: Icons.search_off,
                  titulo: _texto.isNotEmpty || _seccion != null
                      ? 'No tienes nada así'
                      : _clase == 'servicio'
                      ? 'No has puesto servicios'
                      : 'No has puesto productos',
                ),
          fila: (context, f, _) => _Articulo(
            f,
            alTocar: () => _abrirArticulo(f),
            alCambiarHay: (v) => unawaited(_hay(f, v)),
            alDescartar: () =>
                unawaited(_cola.reponer(widget.negocio, f.id, null)),
          ),
        ),
      ],
      pie: [
        Boton(
          key: const Key('anadir-a-mi-lista'),
          texto: vacio
              ? 'Añadir lo primero'
              : _clase == 'servicio'
              ? 'Añadir un servicio'
              : 'Añadir un producto',
          icono: Icons.add,
          alPulsar: lleno ? null : _abrirArticulo,
        ),
      ],
    );
  }
}

/// Un artículo del dueño: se toca para cambiarlo; el interruptor dice si hay.
class _Articulo extends StatelessWidget {
  const new(
    this.fila, {
    required this.alTocar,
    required this.alCambiarHay,
    required this.alDescartar,
  });

  final _Fila fila;
  final VoidCallback alTocar;
  final ValueChanged<bool> alCambiarHay;
  final VoidCallback alDescartar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final a = fila.vista;
    final rechazo = fila.entrada?['motivo'] as String?;
    final oculto = a['oculto'] as String?;
    final hay = a['hay'] != false;
    final conInterruptor =
        a['clase'] != 'servicio' && oculto == null && rechazo == null;
    Text linea(String texto, Color color, [FontWeight? peso]) => Text(
      texto,
      style: TextStyle(fontSize: Letra.pequeno, color: color, fontWeight: peso),
    );
    final datos = InkWell(
      key: Key('cambiar-${fila.id}'),
      onTap: alTocar,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Medidas.altoToque),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Medidas.s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                a['nombre'] as String? ?? '',
                style: const TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                ),
              ),
              linea(precioDeArticulo(a), p.tenue),
              if (a['viejo'] == true)
                linea('Precio viejo: la gente no lo ve', p.peligro),
              if (oculto != null)
                linea('Oculto: $oculto. Toca para arreglarlo', p.peligro),
              if (rechazo != null)
                linea('No se guardó: $rechazo', p.peligro, FontWeight.w700)
              else if (fila.entrada != null)
                linea('Sin mandar', p.primarioTexto, FontWeight.w700),
            ],
          ),
        ),
      ),
    );
    if (rechazo != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          datos,
          EnlaceAccion(
            key: Key('descartar-${fila.id}'),
            texto: 'Descartar este cambio',
            icono: Icons.undo,
            alPulsar: alDescartar,
          ),
        ],
      );
    }
    if (!conInterruptor) {
      return Row(
        children: [
          Expanded(child: datos),
          Icon(Icons.chevron_right, color: p.tenue),
        ],
      );
    }
    final interruptor = MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            hay ? 'Hay' : 'No hay',
            style: const TextStyle(
              fontSize: Letra.pequeno,
              fontWeight: FontWeight.w700,
            ),
          ),
          Switch(
            key: Key('hay-${fila.id}'),
            value: hay,
            onChanged: alCambiarHay,
            activeThumbColor: Colores.blanco,
            activeTrackColor: p.exito,
          ),
        ],
      ),
    );
    // Con la letra muy grande, el interruptor baja para no estrechar el nombre.
    if (letraMuyGrande(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          datos,
          Align(alignment: Alignment.centerRight, child: interruptor),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: datos),
        const SizedBox(width: Medidas.s),
        interruptor,
      ],
    );
  }
}
