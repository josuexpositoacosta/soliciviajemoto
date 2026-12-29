import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/sitio.dart';
import 'package:soliciviajemoto/features/lugares/texto_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/ubicacion/sitio_sabido.dart';

/// C2 · «¿A dónde vas?»: busca por nombre o por tipo de sitio en el índice del teléfono, sin internet.
class BuscarLugarPantalla extends ConsumerStatefulWidget {
  const new({
    required this.titulo,
    super.key,
    this.cerca,
    this.texto,
    this.sugeridos = const [],
    this.paraViaje = false,
    this.nota,
  });

  final String titulo;

  /// Qué se está eligiendo, debajo del campo.
  final String? nota;

  /// Se busca a dónde ir: salen también Casa, Trabajo, Mis lugares y los últimos destinos.
  final bool paraViaje;

  /// Desde dónde se miden las distancias; lo próximo sale primero. Sin él se ordena por el punto confirmado, la última
  /// lectura o la ciudad del perfil, y no se dicen distancias.
  final LatLng? cerca;

  /// Lo que ya había escrito.
  final String? texto;

  /// Los de «Mis lugares»: al escribir salen delante de los del mapa, si se parecen.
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
    bool paraViaje = false,
    String? nota,
  }) => Navigator.of(context).push<LugarMapa>(
    MaterialPageRoute(
      builder: (_) => BuscarLugarPantalla(
        titulo: titulo,
        cerca: cerca,
        texto: texto,
        sugeridos: sugeridos,
        // Quien pasa los suyos también los quiere.
        paraViaje: paraViaje || sugeridos.isNotEmpty,
        nota: nota,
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

  late List<LugarMapa> _sugeridos = widget.sugeridos;

  /// En «Sitios cerca», y qué tipo se eligió.
  bool _enSitios = false;
  (TipoLugar, String)? _tipo;

  String get _texto => _campo.text.trim();

  /// Lo que se sabe sin [BuscarLugarPantalla.cerca]; null si ni la ciudad.
  late final Future<LatLng?> _aproximado = _leerAproximado();

  /// Los de antes de escribir que son de tu provincia.
  Set<LatLng> _deMiProvincia = const {};

  Future<LatLng?> _leerAproximado() async {
    try {
      final sitio = await ref.read(sitioSabidoProvider.future);
      return sitio.zoom == MapaCuba.zoomCuba ? null : sitio.centro;
    } on Object catch (e) {
      debugPrint('Sin sitio sabido: $e');
      return null;
    }
  }

  Future<void> _mirarProvincias() async {
    if (_sugeridos.isEmpty) return;
    final desde = widget.cerca ?? await _aproximado;
    if (desde == null || !mounted) return;
    final buscador = ref.read(buscadorLugaresProvider);
    final mia = (await buscador.donde(desde))?.provincia;
    if (mia == null) return;
    final mias = <LatLng>{};
    for (final l in _sugeridos) {
      final punto = l.puntoConocido;
      if (punto != null && (await buscador.donde(punto))?.provincia == mia) {
        mias.add(punto);
      }
    }
    if (mounted) setState(() => _deMiProvincia = mias);
  }

  /// Los de tu provincia delante, sin quitar ninguno.
  List<LugarMapa> _primeroLosMios(Iterable<LugarMapa> lugares) => [
    for (final mio in [true, false])
      for (final l in lugares)
        if (_deMiProvincia.contains(l.puntoConocido) == mio) l,
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_mirarProvincias());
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

  void _abrirSitios() {
    FocusScope.of(context).unfocus();
    setState(() => _enSitios = true);
  }

  void _cerrarSitios() {
    _consulta++;
    setState(() {
      _enSitios = false;
      _tipo = null;
      _buscando = false;
      _encontrados = const [];
    });
  }

  void _elegirTipo((TipoLugar, String) tipo) {
    setState(() {
      _tipo = tipo;
      _buscando = true;
      _encontrados = const [];
    });
    unawaited(_buscar());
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
      final buscador = ref.read(buscadorLugaresProvider);
      final desde = widget.cerca ?? await _aproximado;
      if (!mounted || consulta != _consulta) return;
      encontrados = await buscador.buscar(
        _tipo?.$2 ?? _campo.text,
        cerca: desde,
      );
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

  void _elige(LugarMapa lugar) {
    // Un municipio o una provincia no es un destino: el mapa se centra allí para señalar el punto.
    if (lugar.ambito != null) {
      unawaited(_enElMapa(centro: lugar.punto));
    } else {
      Navigator.of(context).pop(lugar);
    }
  }

  /// Con [centro], el mapa se abre allí y lo escrito no es el nombre del punto.
  Future<void> _enElMapa({LatLng? centro}) async {
    FocusScope.of(context).unfocus();
    final elegido = await ElegirPuntoPantalla.abrir(
      context,
      titulo: widget.titulo,
      boton: 'Usar este punto',
      inicial: centro ?? widget.cerca,
    );
    if (elegido == null || !mounted) return;
    final escrito = centro == null ? _texto : '';
    final direccion = elegido.lugar?.direccion;
    _elige(
      escrito.isEmpty
          ? LugarMapa(
              nombre: direccion ?? 'Punto elegido en el mapa',
              punto: elegido.punto,
            )
          // Lo que escribió lo entiende la gente; la dirección lo aclara.
          : LugarMapa(nombre: escrito, punto: elegido.punto, zona: direccion),
    );
  }

  /// «Mis lugares» para elegir uno, o para añadirlos y cambiarlos.
  Future<void> _enMisLugares() async {
    FocusScope.of(context).unfocus();
    final d = await MisLugaresPantalla.elegir(context, cerca: widget.cerca);
    if (!mounted) return;
    if (d != null) return _elige(_deDestino(d));
    // Pudo añadir o cambiar alguno.
    final mios = ref.read(misLugaresProvider).value;
    if (mios != null) setState(() => _sugeridos = mios.sugeridos);
  }

  static LugarMapa _deDestino(DestinoViaje d) => switch (d.punto) {
    final punto? => LugarMapa(nombre: d.texto, punto: punto),
    null => LugarEscrito(d.texto),
  };

  /// Los de «Mis lugares» cuyo nombre o dirección empieza como lo escrito.
  List<LugarMapa> get _mios {
    final busca = comoSuena(_texto).join(' ');
    if (busca.isEmpty) return _sugeridos;
    return [
      for (final l in _sugeridos)
        if (' ${comoSuena('${l.nombre} ${l.zona ?? ''}').join(' ')}'.contains(
          ' $busca',
        ))
          l,
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (_enSitios) return _sitios(context);
    const ayuda = BotonAyuda(guia: guiaBuscarLugar, vidrio: false);
    final cabecera = Cabecera(titulo: widget.titulo, accion: ayuda);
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
        pista: 'Hospital, Trocha…',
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
    final cuerpo = SliverPadding(
      padding: const EdgeInsets.fromLTRB(Medidas.m, 0, Medidas.m, Medidas.m),
      sliver: SliverMainAxisGroup(
        slivers: _texto.isEmpty ? _alAbrir(context) : _resultados(context),
      ),
    );
    // Con la letra muy grande o el teléfono tumbado, el campo fijo no dejaría ver nada: se desplaza todo junto.
    final juntos =
        PantallaConPie.esBaja(context) ||
        MediaQuery.textScalerOf(context).scale(10) > 15;
    Widget lista(List<Widget> slivers) => CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: slivers,
    );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
            child: juntos
                ? lista([
                    SliverToBoxAdapter(child: cabecera),
                    SliverToBoxAdapter(child: campo),
                    cuerpo,
                  ])
                : Column(
                    children: [
                      cabecera,
                      campo,
                      Expanded(child: lista([cuerpo])),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  /// Lo que no crece, en un solo bloque.
  Widget _fijo(List<Widget> hijos) => SliverToBoxAdapter(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: hijos,
    ),
  );

  /// Antes de escribir: un toque para lo de siempre.
  List<Widget> _alAbrir(BuildContext context) {
    // Los guardados llevan su dirección; los últimos destinos, solo el texto.
    final guardados = _sugeridos.where((l) => l.zona != null);
    final recientes = _primeroLosMios(_sugeridos.where((l) => l.zona == null));
    final de = {for (final l in guardados) l.nombre: l};
    final fijos = [ClaseLugar.casa.nombre, ClaseLugar.trabajo.nombre];
    ChipOpcion chip(
      String clave,
      String texto,
      IconData icono,
      VoidCallback ir,
    ) => ChipOpcion(
      key: Key(clave),
      texto: texto,
      icono: icono,
      seleccionado: false,
      alPulsar: ir,
    );
    return [
      _fijo([
        if (widget.nota case final nota?) ...[
          Nota(texto: nota, icono: Icons.inventory_2),
          const SizedBox(height: Medidas.sm),
        ],
        Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.s,
          children: [
            for (final clase in [ClaseLugar.casa, ClaseLugar.trabajo])
              if (de[clase.nombre] case final l?)
                chip('ir-${clase.name}', l.nombre, clase.icono, () => _elige(l)),
            for (final l in _primeroLosMios(
              guardados.where((l) => !fijos.contains(l.nombre)).take(3),
            ))
              chip('ir-${l.nombre}', l.nombre, Icons.bookmark, () => _elige(l)),
            chip(
              'boton-buscar-mapa',
              'En el mapa',
              Icons.map,
              () => _enElMapa(),
            ),
            if (widget.paraViaje)
              chip('mis-lugares', 'Lugares', Icons.bookmarks, _enMisLugares),
            chip(
              'sitios-cerca',
              widget.cerca == null ? 'Tipos de sitio' : 'Sitios cerca',
              Icons.storefront,
              _abrirSitios,
            ),
          ],
        ),
        if (recientes.isNotEmpty) ...[
          const SizedBox(height: Medidas.l),
          const EtiquetaGrupo('Últimos destinos'),
          const SizedBox(height: Medidas.s),
        ],
      ]),
      if (recientes.isNotEmpty)
        _tarjeta(recientes, (l) => _fila(l, icono: Icons.history)),
    ];
  }

  /// «Sitios cerca»: los tipos y, del elegido, los más próximos.
  Widget _sitios(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (salio, _) {
      if (!salio) _cerrarSitios();
    },
    child: PantallaConPie(
      cabecera: Cabecera(
        titulo: widget.cerca == null ? 'Tipos de sitio' : 'Sitios cerca',
        alVolver: _cerrarSitios,
        accion: const BotonAyuda(guia: guiaBuscarLugar, vidrio: false),
      ),
      porPartes: [
        _fijo([
          Wrap(
            spacing: Medidas.s,
            runSpacing: Medidas.s,
            children: [
              for (final (tipo, nombre) in _tipos)
                ChipOpcion(
                  key: Key('tipo-${tipo.name}'),
                  texto: nombre,
                  icono: iconoDeLugar(tipo),
                  seleccionado: _tipo?.$1 == tipo,
                  alPulsar: () => _elegirTipo((tipo, nombre)),
                ),
            ],
          ),
          const SizedBox(height: Medidas.l),
        ]),
        if (_tipo == null)
          _fijo(const [
            Nota(texto: 'Elige qué buscas.', icono: Icons.touch_app),
          ])
        else if (_encontrados.isNotEmpty)
          _tarjeta(_encontrados, _fila)
        else
          _fijo([
            _aviso(
              context,
              _buscando ? 'Buscando…' : 'No encontramos «${_tipo!.$2}»',
            ),
          ]),
      ],
      pie: const [],
    ),
  );

  /// Los resultados, cada grupo en su tarjeta y con su título si hay más de uno.
  List<Widget> _porGrupos(List<LugarMapa> mios) {
    final vecinos = _encontrados.any((l) => l.grupo == GrupoLugar.muyCerca);
    String? titulo(GrupoLugar? g) => switch (g) {
      GrupoLugar.tuMunicipio || GrupoLugar.muyCerca =>
        vecinos ? 'En tu municipio o muy cerca' : 'En tu municipio',
      GrupoLugar.tuProvincia => 'En tu provincia',
      GrupoLugar.resto => 'En el resto de Cuba',
      GrupoLugar.parecidos => 'Otros parecidos',
      null => null,
    };
    final titulos = {for (final l in _encontrados) ?titulo(l.grupo)};
    // Los suyos van en el primer grupo, delante y marcados.
    final grupos = <(String?, List<(LugarMapa, bool)>)>[
      if (mios.isNotEmpty) (null, [for (final l in mios) (l, true)]),
    ];
    for (final l in _encontrados) {
      final suyo = titulos.length > 1 ? titulo(l.grupo) : null;
      if (grupos.isEmpty || grupos.last.$1 != suyo) grupos.add((suyo, []));
      grupos.last.$2.add((l, false));
    }
    return [
      for (final (i, (titulo, filas)) in grupos.indexed) ...[
        _fijo([
          if (i > 0) const SizedBox(height: Medidas.sm),
          if (titulo != null) ...[
            Semantics(header: true, child: EtiquetaGrupo(titulo)),
            const SizedBox(height: Medidas.xs),
          ],
        ]),
        _tarjeta(filas, (f) => _fila(f.$1, mio: f.$2)),
      ],
    ];
  }

  List<Widget> _resultados(BuildContext context) {
    final mios = _mios;
    if (mios.isEmpty && _encontrados.isEmpty) {
      return [
        _fijo(_buscando ? [_aviso(context, 'Buscando…')] : _sinNada(context)),
      ];
    }
    return [
      ..._porGrupos(mios),
      _fijo([
        const SizedBox(height: Medidas.m),
        const EtiquetaGrupo('¿No es ninguno?'),
        EnlaceAccion(
          key: const Key('boton-usar-escrito'),
          texto: 'Usar lo que escribí',
          icono: Icons.edit_note,
          alPulsar: () => _elige(LugarEscrito(_texto)),
        ),
        EnlaceAccion(
          key: const Key('boton-buscar-mapa'),
          texto: 'Buscarlo en el mapa',
          icono: Icons.map,
          alPulsar: () => _enElMapa(),
        ),
      ]),
    ];
  }

  List<Widget> _sinNada(BuildContext context) => [
    _aviso(context, 'No encontramos «$_texto»'),
    const SizedBox(height: Medidas.xs),
    Text(
      'Prueba con menos palabras o una calle cercana.',
      style: TextStyle(fontSize: Letra.cuerpo, color: Paleta.de(context).tenue),
    ),
    const SizedBox(height: Medidas.l),
    Boton(
      key: const Key('boton-usar-escrito'),
      texto: 'Usar lo que escribí',
      icono: Icons.edit_note,
      alPulsar: () => _elige(LugarEscrito(_texto)),
    ),
    const SizedBox(height: Medidas.sm),
    Boton(
      key: const Key('boton-buscar-mapa'),
      texto: 'Buscarlo en el mapa',
      icono: Icons.map,
      tipo: TipoBoton.tonal,
      alPulsar: () => _enElMapa(),
    ),
  ];

  Widget _tarjeta<T>(List<T> filas, Widget Function(T) fila) =>
      ListaPorPartes<T>(
        filas: filas,
        tarjeta: const EdgeInsets.symmetric(horizontal: Medidas.m),
        separador: const Divider(height: 1),
        fila: (context, f, _) => fila(f),
      );

  Widget _aviso(BuildContext context, String texto) => Semantics(
    liveRegion: true,
    child: Text(texto, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _fila(LugarMapa lugar, {bool mio = false, IconData? icono}) {
    final desde = widget.cerca;
    final punto = lugar.puntoConocido;
    return _FilaLugar(
      lugar: lugar,
      mio: mio,
      icono: icono,
      // Con el mismo nombre que otro, dónde está se dice entero.
      repetido: _encontrados.where((l) => l.nombre == lugar.nombre).length > 1,
      metros: desde == null || punto == null
          ? null
          : const Distance().distance(desde, punto),
      alPulsar: () => _elige(lugar),
    );
  }
}

/// Un resultado: qué es, cómo se llama y dónde queda. Toda la fila se toca.
class _FilaLugar extends ConsumerWidget {
  const new({
    required this.lugar,
    required this.mio,
    required this.metros,
    required this.alPulsar,
    this.repetido = false,
    this.icono,
  });

  /// En vez del de su tipo.
  final IconData? icono;
  final LugarMapa lugar;
  final bool mio;
  final bool repetido;
  final double? metros;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final punto = lugar.puntoConocido;
    // Los de «Mis lugares» y los recientes no lo traen: se calcula.
    final donde =
        lugar.donde ??
        (punto == null ? null : ref.watch(sitioDePuntoProvider(punto)).value);
    final m = metros;
    final ambito = lugar.ambito;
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
                  icono:
                      icono ??
                      (ambito == null
                          ? iconoDeLugar(lugar.tipo)
                          : Icons.travel_explore),
                  tono: mio ? Tono.primario : Tono.neutro,
                ),
                const SizedBox(width: Medidas.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        lugar.nombre,
                        style: const TextStyle(
                          fontSize: Letra.cuerpo,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      _Datos(
                        _variantes(donde, m == null ? null : distanciaLugar(m)),
                        entero: repetido || ambito != null,
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: Paleta.de(context).tenue),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// La segunda línea, de la más completa a la más corta: primero sobra la calle, luego el tipo (ya lo dice el icono) y
  /// después el sitio por el final.
  List<String> _variantes(Donde? donde, String? distancia) {
    if (lugar.ambito case final ambito?) {
      final provincia = donde?.provincia;
      return [
        [
          ambito == ClaseAmbito.municipio ? 'Municipio' : 'Provincia',
          ?distancia,
          if (ambito == ClaseAmbito.municipio) ?provincia,
          'no es un destino exacto: señala el punto en el mapa',
        ].join(' · '),
      ];
    }
    final zona = lugar.zona;
    final sitio = [
      // La dirección de uno guardado va delante.
      if (mio && zona != null) zona,
      // Sin saber más del punto, al menos el barrio que traía.
      ...donde?.partes(ya: mio ? zona : null) ?? [if (!mio) ?zona],
    ];
    final calle = donde?.calle;
    final tipo = mio || lugar.tipo == TipoLugar.otro ? null : lugar.tipo.nombre;
    String linea({String? tipo, int partes = 0, String? calle}) => [
      if (mio) 'Mis lugares',
      ?tipo,
      ?distancia,
      if (partes > 0) sitio.take(partes).join(', '),
      if (calle != null) 'por $calle',
    ].join(' · ');
    return [
      linea(tipo: tipo, partes: sitio.length, calle: calle),
      linea(tipo: tipo, partes: sitio.length),
      for (var n = sitio.length; n > 0; n--) linea(partes: n),
      if (sitio.isEmpty) linea(tipo: tipo),
    ];
  }
}

/// Con la letra normal, la primera variante que quepa en una línea; con la grande o si hace falta [entero], la completa en
/// las que ocupe. El lector de pantalla oye siempre la completa.
class _Datos extends StatelessWidget {
  const new(this.variantes, {required this.entero});

  final List<String> variantes;
  final bool entero;

  @override
  Widget build(BuildContext context) {
    final completa = variantes.first;
    if (completa.isEmpty) return const SizedBox.shrink();
    final estilo = DefaultTextStyle.of(context).style.merge(
      TextStyle(fontSize: Letra.pequeno, color: Paleta.de(context).tenue),
    );
    final escala = MediaQuery.textScalerOf(context);
    return Padding(
      padding: const EdgeInsets.only(top: Medidas.xxs),
      child: LayoutBuilder(
        builder: (context, limites) {
          bool cabe(String texto) {
            final pintor = TextPainter(
              text: TextSpan(text: texto, style: estilo),
              textDirection: TextDirection.ltr,
              textScaler: escala,
              maxLines: 1,
            )..layout(maxWidth: limites.maxWidth);
            final cabe = !pintor.didExceedMaxLines;
            pintor.dispose();
            return cabe;
          }

          final texto = entero || escala.scale(10) > 11.5
              ? completa
              : variantes.firstWhere(cabe, orElse: () => variantes.last);
          return Text(texto, style: estilo, semanticsLabel: completa);
        },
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
