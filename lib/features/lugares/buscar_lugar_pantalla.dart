import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/texto_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// C2 · «¿A dónde vas?»: busca por nombre o por tipo de sitio en el índice del teléfono, sin internet.
class BuscarLugarPantalla extends ConsumerStatefulWidget {
  const new({
    required this.titulo,
    super.key,
    this.cerca,
    this.texto,
    this.sugeridos = const [],
  });

  final String titulo;

  /// Desde dónde se miden las distancias; lo próximo sale primero.
  final LatLng? cerca;

  /// Lo que ya había escrito.
  final String? texto;

  /// Los de «Mis lugares»: se ven al abrir y, al escribir, delante de los del mapa si se parecen.
  final List<LugarMapa> sugeridos;

  /// Devuelve el lugar elegido, o null si se vuelve atrás.
  ///
  /// Con «Usar lo que escribí» es un [LugarEscrito], **sin punto**: hay que leer [LugarMapa.puntoConocido], que en ese
  /// caso es null, y no [LugarMapa.punto].
  static Future<LugarMapa?> abrir(
    BuildContext context, {
    required String titulo,
    LatLng? cerca,
    String? texto,
    List<LugarMapa> sugeridos = const [],
  }) => Navigator.of(context).push<LugarMapa>(
    MaterialPageRoute(
      builder: (_) => BuscarLugarPantalla(
        titulo: titulo,
        cerca: cerca,
        texto: texto,
        sugeridos: sugeridos,
      ),
    ),
  );

  @override
  ConsumerState<BuscarLugarPantalla> createState() =>
      _BuscarLugarPantallaState();
}

class _BuscarLugarPantallaState extends ConsumerState<BuscarLugarPantalla> {
  /// Lo que se espera a que se deje de escribir.
  static const _pausa = Duration(milliseconds: 150);

  /// Accesos: lo que dice el botón y lo que se busca.
  static const _tipos = [
    (TipoLugar.hospital, 'Hospital'),
    (TipoLugar.policlinico, 'Policlínico'),
    (TipoLugar.farmacia, 'Farmacia'),
    (TipoLugar.parada, 'Parada'),
    (TipoLugar.gasolinera, 'Gasolinera'),
    (TipoLugar.tienda, 'Tienda'),
    (TipoLugar.comida, 'Comida'),
    (TipoLugar.escuela, 'Escuela'),
    (TipoLugar.hotel, 'Hotel'),
    (TipoLugar.parque, 'Parque'),
    (TipoLugar.iglesia, 'Iglesia'),
  ];

  late final _campo = TextEditingController(text: widget.texto);
  final _claveCampo = GlobalKey();
  Timer? _espera;

  /// Número de la última búsqueda: las respuestas de las anteriores ya no valen.
  int _consulta = 0;
  bool _buscando = false;
  List<LugarMapa> _encontrados = const [];

  String get _texto => _campo.text.trim();

  @override
  void initState() {
    super.initState();
    if (_texto.isEmpty) {
      // El índice tarda un momento en cargarse: que empiece ya.
      unawaited(ref.read(buscadorLugaresProvider).buscar(''));
    } else {
      _buscando = true;
      unawaited(_buscar());
    }
  }

  @override
  void dispose() {
    _espera?.cancel();
    _campo.dispose();
    super.dispose();
  }

  void _alEscribir([String? _]) {
    _espera?.cancel();
    _consulta++;
    setState(() {
      _buscando = _texto.isNotEmpty;
      if (_texto.isEmpty) _encontrados = const [];
    });
    if (_buscando) _espera = Timer(_pausa, () => unawaited(_buscar()));
  }

  Future<void> _buscar() async {
    final consulta = ++_consulta;
    var encontrados = const <LugarMapa>[];
    try {
      encontrados = await ref
          .read(buscadorLugaresProvider)
          .buscar(_campo.text, cerca: widget.cerca);
    } on Exception catch (e) {
      debugPrint('No se pudo buscar: $e');
    }
    if (!mounted || consulta != _consulta) return;
    setState(() {
      _encontrados = encontrados;
      _buscando = false;
    });
  }

  void _escribe(String texto) {
    _campo.value = TextEditingValue(
      text: texto,
      selection: TextSelection.collapsed(offset: texto.length),
    );
    _alEscribir();
  }

  void _elige(LugarMapa lugar) => Navigator.of(context).pop(lugar);

  Future<void> _enElMapa() async {
    FocusScope.of(context).unfocus();
    final elegido = await ElegirPuntoPantalla.abrir(
      context,
      titulo: widget.titulo,
      boton: 'Usar este punto',
      inicial: widget.cerca,
    );
    if (elegido == null || !mounted) return;
    final direccion = elegido.lugar?.direccion;
    _elige(
      _texto.isEmpty
          ? LugarMapa(
              nombre: direccion ?? 'Punto elegido en el mapa',
              punto: elegido.punto,
            )
          // Lo que escribió lo entiende la gente; la dirección lo aclara.
          : LugarMapa(nombre: _texto, punto: elegido.punto, zona: direccion),
    );
  }

  /// Los de «Mis lugares» cuyo nombre o dirección empieza como lo escrito.
  List<LugarMapa> get _mios {
    final busca = comoSuena(_texto).join(' ');
    if (busca.isEmpty) return widget.sugeridos;
    return [
      for (final l in widget.sugeridos)
        if (' ${comoSuena('${l.nombre} ${l.zona ?? ''}').join(' ')}'.contains(
          ' $busca',
        ))
          l,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final cabecera = Cabecera(titulo: widget.titulo);
    final campo = Padding(
      padding: const EdgeInsets.fromLTRB(
        Medidas.m,
        Medidas.xs,
        Medidas.m,
        Medidas.sm,
      ),
      child: Campo(
        key: _claveCampo,
        claveCampo: const Key('campo-buscar-lugar'),
        etiqueta: 'Nombre, calle o tipo de sitio',
        controlador: _campo,
        icono: Icons.search,
        pista: 'Hospital, Trocha, farmacia…',
        mayusculas: TextCapitalization.sentences,
        conFoco: true,
        accion: TextInputAction.search,
        alCambiar: _alEscribir,
        alFinal: _campo.text.isEmpty
            ? null
            : IconButton(
                key: const Key('boton-borrar-busqueda'),
                icon: const Icon(Icons.close),
                color: Paleta.de(context).tenue,
                tooltip: 'Borrar',
                onPressed: () => _escribe(''),
              ),
      ),
    );
    final cuerpo = _texto.isEmpty ? _alAbrir() : _resultados(context);
    // Con la letra muy grande o el teléfono tumbado, el campo fijo no dejaría ver nada: se desplaza todo junto.
    final juntos =
        PantallaConPie.esBaja(context) ||
        MediaQuery.textScalerOf(context).scale(10) > 15;
    Widget lista(List<Widget> hijos) => ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: hijos,
    );
    final relleno = Padding(
      padding: const EdgeInsets.fromLTRB(Medidas.m, 0, Medidas.m, Medidas.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: cuerpo,
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
            child: juntos
                ? lista([cabecera, campo, relleno])
                : Column(
                    children: [
                      cabecera,
                      campo,
                      Expanded(child: lista([relleno])),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  List<Widget> _alAbrir() => [
    if (widget.sugeridos.isNotEmpty) ...[
      const EtiquetaGrupo('Mis lugares'),
      const SizedBox(height: Medidas.xs),
      for (final l in widget.sugeridos) _fila(l, mio: true),
      const SizedBox(height: Medidas.m),
    ],
    EtiquetaGrupo(widget.cerca == null ? 'Tipos de sitio' : 'Sitios cerca'),
    const SizedBox(height: Medidas.s),
    Wrap(
      spacing: Medidas.s,
      runSpacing: Medidas.s,
      children: [
        for (final (tipo, nombre) in _tipos)
          ChipOpcion(
            key: Key('tipo-${tipo.name}'),
            texto: nombre,
            icono: iconoDeLugar(tipo),
            seleccionado: false,
            alPulsar: () {
              FocusScope.of(context).unfocus();
              _escribe(nombre);
            },
          ),
      ],
    ),
    const SizedBox(height: Medidas.sm),
    _enlaceMapa(),
  ];

  List<Widget> _resultados(BuildContext context) {
    final mios = _mios;
    if (mios.isEmpty && _encontrados.isEmpty) {
      return _buscando ? [_aviso(context, 'Buscando…')] : _sinNada(context);
    }
    return [
      for (final l in mios) _fila(l, mio: true),
      for (final l in _encontrados) _fila(l),
      const SizedBox(height: Medidas.sm),
      const EtiquetaGrupo('¿No es ninguno?'),
      _enlaceMapa(),
      EnlaceAccion(
        key: const Key('boton-usar-escrito'),
        texto: 'Usar lo que escribí',
        icono: Icons.edit_note,
        alPulsar: () => _elige(LugarEscrito(_texto)),
      ),
    ];
  }

  List<Widget> _sinNada(BuildContext context) => [
    _aviso(context, 'No encontramos «$_texto»'),
    const SizedBox(height: Medidas.xs),
    Text(
      'Prueba con menos palabras o con una calle cercana. También puedes señalarlo tú.',
      style: TextStyle(fontSize: Letra.cuerpo, color: Paleta.de(context).tenue),
    ),
    const SizedBox(height: Medidas.l),
    Boton(
      key: const Key('boton-buscar-mapa'),
      texto: 'Buscarlo en el mapa',
      icono: Icons.map,
      alPulsar: _enElMapa,
    ),
    const SizedBox(height: Medidas.sm),
    Boton(
      key: const Key('boton-usar-escrito'),
      texto: 'Usar lo que escribí',
      icono: Icons.edit_note,
      tipo: TipoBoton.tonal,
      alPulsar: () => _elige(LugarEscrito(_texto)),
    ),
  ];

  Widget _aviso(BuildContext context, String texto) => Semantics(
    liveRegion: true,
    child: Text(texto, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _enlaceMapa() => EnlaceAccion(
    key: const Key('boton-buscar-mapa'),
    texto: 'Buscarlo en el mapa',
    icono: Icons.map,
    alPulsar: _enElMapa,
  );

  Widget _fila(LugarMapa lugar, {bool mio = false}) {
    final desde = widget.cerca;
    final punto = lugar.puntoConocido;
    return _FilaLugar(
      lugar: lugar,
      mio: mio,
      metros: desde == null || punto == null
          ? null
          : const Distance().distance(desde, punto),
      alPulsar: () => _elige(lugar),
    );
  }
}

/// Un resultado: qué es, cómo se llama y dónde queda. Toda la fila se toca.
class _FilaLugar extends StatelessWidget {
  const new({
    required this.lugar,
    required this.mio,
    required this.metros,
    required this.alPulsar,
  });

  final LugarMapa lugar;
  final bool mio;
  final double? metros;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final m = metros;
    final donde = [
      if (mio) 'Mis lugares',
      ?lugar.zona,
      if (m != null) distanciaLugar(m),
    ].join(' · ');
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Medidas.radioS),
        onTap: alPulsar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Medidas.altoControl),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Medidas.s),
            child: Row(
              children: [
                IconoCirculo(
                  icono: iconoDeLugar(lugar.tipo),
                  tono: mio ? Tono.primario : Tono.neutro,
                ),
                const SizedBox(width: Medidas.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        lugar.nombre,
                        // El icono no se lee: se dice qué es.
                        semanticsLabel: mio || lugar.tipo == TipoLugar.otro
                            ? null
                            : '${lugar.nombre}, ${lugar.tipo.nombre}',
                        style: const TextStyle(
                          fontSize: Letra.cuerpo,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (donde.isNotEmpty) ...[
                        const SizedBox(height: Medidas.xxs),
                        Text(
                          donde,
                          style: TextStyle(
                            fontSize: Letra.pequeno,
                            color: Paleta.de(context).tenue,
                          ),
                        ),
                      ],
                    ],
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

/// «a 350 m», «a 1,2 km», «a 507 km»: en línea recta.
String distanciaLugar(double metros) {
  final decenas = (metros / 10).round() * 10;
  if (decenas < 10) return 'aquí mismo';
  if (decenas < 1000) return 'a $decenas m';
  final km = metros / 1000;
  return km < 10
      ? 'a ${km.toStringAsFixed(1).replaceAll('.', ',')} km'
      : 'a ${km.round()} km';
}

/// El icono de cada tipo de sitio.
IconData iconoDeLugar(TipoLugar tipo) => switch (tipo) {
  TipoLugar.calle => Icons.signpost,
  TipoLugar.barrio => Icons.holiday_village,
  TipoLugar.localidad => Icons.location_city,
  TipoLugar.hospital => Icons.local_hospital,
  TipoLugar.policlinico => Icons.medical_services,
  TipoLugar.farmacia => Icons.local_pharmacy,
  TipoLugar.escuela => Icons.school,
  TipoLugar.parada => Icons.directions_bus,
  TipoLugar.gasolinera => Icons.local_gas_station,
  TipoLugar.hotel => Icons.hotel,
  TipoLugar.comida => Icons.restaurant,
  TipoLugar.tienda => Icons.storefront,
  TipoLugar.parque => Icons.park,
  TipoLugar.iglesia => Icons.church,
  TipoLugar.otro => Icons.place,
};
