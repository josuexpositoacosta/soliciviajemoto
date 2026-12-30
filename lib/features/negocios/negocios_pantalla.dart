import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/mapa_con_hoja.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/negocios/mi_negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/ubicacion/boton_ubicarse.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/sitio_sabido.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

enum _Vista { lista, mapa }

/// NE1 · Buscar negocios cerca: en lista o en mapa. Lo último buscado se guarda y sin internet se enseña con su hora.
class NegociosPantalla extends ConsumerStatefulWidget {
  const new({super.key, this.categoria});

  /// Se abre buscando solo los de esta clase.
  final int? categoria;

  @override
  ConsumerState<NegociosPantalla> createState() => _NegociosPantallaState();
}

class _NegociosPantallaState extends ConsumerState<NegociosPantalla> {
  /// Se busca al dejar de escribir.
  static const _pausa = Duration(milliseconds: 600);
  static const _lenta = Duration(seconds: 5);
  static const _maximoLetras = 60;

  final _campo = TextEditingController();
  final _claveCampo = GlobalKey();
  final _mapa = ControlMapa();
  Timer? _espera;
  Timer? _reloj;

  /// Sin red, se vuelve a buscar sola cuando vuelva.
  late final EsperaRed _red = EsperaRed(
    vuelve: () => ref.read(avisoRedProvider).vuelve,
    ahora: ref.read(relojProvider),
    intentar: () => unawaited(_buscar()),
  );

  _Vista _vista = _Vista.lista;
  LatLng? _punto;

  /// El nombre del sitio, solo si lo eligió en el mapa.
  String? _sitio;
  bool _sinSitio = false;
  int? _categoria;
  bool _lejos = false;

  /// Número de la última búsqueda: lo que conteste una anterior ya no vale.
  int _consulta = 0;
  List<Negocio>? _filas;
  List<dynamic> _crudas = const [];
  Object? _tras;

  /// Lo que se ve es lo guardado, de entonces.
  DateTime? _de;
  bool _tarda = false;
  bool _pidiendoMas = false;
  String? _falloMas;
  Object? _fallo;
  String? _elegido;
  BusquedaGuardada? _guardada;

  Busqueda? get _busqueda => _punto == null
      ? null
      : (
          punto: _punto!,
          categoria: _categoria,
          texto: _campo.text.trim(),
          lejos: _lejos,
        );

  @override
  void initState() {
    super.initState();
    unawaited(_empezar());
  }

  @override
  void dispose() {
    _espera?.cancel();
    _reloj?.cancel();
    _red.dejar();
    _campo.dispose();
    super.dispose();
  }

  /// Se sigue donde se dejó: lo último buscado, y desde dónde se está ahora.
  Future<void> _empezar() async {
    await null;
    if (!mounted) return;
    unawaited(ref.read(listasNegociosProvider.notifier).pedir());
    final guardada = await ref.read(negociosGuardadosProvider).busqueda();
    if (!mounted) return;
    _guardada = guardada;
    if (widget.categoria case final categoria?) {
      _categoria = categoria;
    } else if (guardada != null) {
      _poner(guardada.busqueda);
    }
    await _ubicar();
  }

  void _poner(Busqueda b) {
    _categoria = b.categoria;
    _lejos = b.lejos;
    _campo.text = b.texto;
  }

  Future<void> _ubicar({bool pedir = false}) async {
    setState(() => _sinSitio = false);
    var punto = ref.read(ultimaLecturaProvider)?.lectura.punto;
    if (punto == null || pedir) {
      try {
        punto =
            (await ref.read(busquedaGpsProvider.notifier).leer(pedir: pedir))
                .punto;
      } on GpsNoDisponible catch (e) {
        if (!mounted) return;
        if (pedir) avisarSinGps(context, ref, e);
        punto =
            (await ref.read(sitioSabidoProvider.future)).confirmado?.punto ??
            _guardada?.busqueda.punto;
      }
    }
    if (!mounted) return;
    if (punto == null) {
      setState(() => _sinSitio = true);
      return;
    }
    _punto = punto;
    _sitio = null;
    await _buscar();
  }

  Future<void> _elegirSitio() async {
    final elegido = await ElegirPuntoPantalla.abrir(
      context,
      titulo: '¿Cerca de dónde?',
      boton: 'Buscar aquí',
      inicial: _punto,
    );
    if (!mounted || elegido == null) return;
    _punto = elegido.punto;
    _sitio = elegido.lugar?.direccion ?? 'el punto que marcaste';
    _sinSitio = false;
    _mapa.mover(elegido.punto);
    await _buscar();
  }

  Future<void> _buscar() async {
    _espera?.cancel();
    final b = _busqueda;
    if (b == null) return;
    final consulta = ++_consulta;
    _reloj?.cancel();
    _reloj = Timer(_lenta, () {
      if (mounted) setState(() => _tarda = true);
    });
    setState(() {
      _tarda = false;
      _fallo = null;
      _falloMas = null;
      _pidiendoMas = false;
      _filas = null;
      _de = null;
    });
    try {
      final r = await ref.read(negociosRepositorioProvider).cerca(b);
      if (!mounted || consulta != _consulta) return;
      _red.dejar();
      setState(() {
        _crudas = r.filas;
        _filas = Negocio.lista(r.filas);
        _tras = r.tras;
      });
      _guardada = (
        busqueda: b,
        filas: r.filas,
        tras: r.tras,
        en: ref.read(relojProvider)(),
      );
      await ref.read(negociosGuardadosProvider).guardarBusqueda(b, r);
    } on Exception catch (e) {
      if (!mounted || consulta != _consulta) return;
      ref.read(funcionesProvider.notifier).siSeApago(e);
      setState(() {
        _fallo = e;
      });
      final g = _guardada;
      if (sinRedPara(e)) {
        _red.falto();
        if (g != null && _mismo(g.busqueda, b)) _verGuardado(g);
      }
    } finally {
      if (consulta == _consulta) _reloj?.cancel();
    }
  }

  /// El sitio no cuenta: sin red vale lo buscado aunque se haya movido.
  static bool _mismo(Busqueda a, Busqueda b) =>
      a.categoria == b.categoria && a.texto == b.texto && a.lejos == b.lejos;

  void _verGuardado(BusquedaGuardada g) {
    _consulta++;
    _reloj?.cancel();
    setState(() {
      _poner(g.busqueda);
      _punto ??= g.busqueda.punto;
      _sinSitio = false;
      _crudas = g.filas;
      _filas = Negocio.lista(g.filas);
      _tras = null;
      _de = g.en;
    });
  }

  Future<void> _pedirMas(Negocio _) async {
    final b = _busqueda;
    final tras = _tras;
    if (b == null || tras == null || _pidiendoMas) return;
    final consulta = _consulta;
    setState(() {
      _pidiendoMas = true;
      _falloMas = null;
    });
    try {
      // El mismo punto en todas las páginas: es el que sigue en `_punto` mientras no se busque otra vez.
      final r = await ref
          .read(negociosRepositorioProvider)
          .cerca(b, tras: tras);
      if (!mounted || consulta != _consulta) return;
      setState(() {
        _pidiendoMas = false;
        _crudas = [..._crudas, ...r.filas];
        _filas = Negocio.lista(_crudas);
        _tras = r.tras;
      });
    } on Exception catch (e) {
      if (!mounted || consulta != _consulta) return;
      ref.read(funcionesProvider.notifier).siSeApago(e);
      setState(() {
        _pidiendoMas = false;
        _falloMas = sinRedPara(e)
            ? 'Sin conexión: no se pudieron traer más.'
            : 'No se pudieron traer más.';
      });
    }
  }

  void _alEscribir([String? _]) {
    _espera?.cancel();
    final texto = _campo.text.trim();
    // Con una letra no se busca.
    if (texto.runes.length == 1) return setState(() {});
    _consulta++;
    setState(() {});
    _espera = Timer(_pausa, _buscar);
  }

  void _elegirCategoria(int? id) {
    _categoria = id;
    unawaited(_buscar());
  }

  void _abrir(Negocio n) {
    FocusScope.of(context).unfocus();
    NegocioPantalla.abrir(context, n, desde: _punto);
  }

  @override
  Widget build(BuildContext context) {
    final encendido = ref.watch(funcionesProvider.select((f) => f.negocios));
    final listas = ref.watch(listasNegociosProvider);
    if (!encendido) {
      return const PantallaConPie(
        cabecera: _Cabecera(),
        cuerpo: [
          MensajeCentrado(
            key: Key('negocios-apagado'),
            icono: Icons.storefront,
            titulo: yaNoEsta,
          ),
        ],
        pie: [],
      );
    }
    // Quien ya tiene uno, o lo dejó a medias, lo ve arriba.
    final mio = ref.watch(misNegociosProvider.select((m) => m.hay));
    final borrados = ref.watch(misNegociosProvider.select((m) => m.borrados));
    final filas = _filas?.where((n) => !borrados.contains(n.id)).toList();
    // Con el teclado abierto, casi toda la pantalla es para lo encontrado.
    final escribiendo =
        _campo.text.isNotEmpty && MediaQuery.viewInsetsOf(context).bottom > 0;
    if (_vista == _Vista.mapa && filas != null && filas.isNotEmpty) {
      return _enMapa(listas, filas);
    }
    return PantallaConPie(
      cabecera: const _Cabecera(),
      porPartes: [
        SliverToBoxAdapter(
          child: _arriba(listas, mio: mio, escribiendo: escribiendo),
        ),
        ..._cuerpo(listas, filas),
        if (!mio && (_sinSitio || _fallo != null || filas != null))
          SliverToBoxAdapter(child: _ponerElTuyo(filas)),
      ],
      pie: escribiendo && (filas?.isNotEmpty ?? false)
          ? const []
          : _pie(listas),
    );
  }

  Widget _buscador() => Campo(
    key: _claveCampo,
    claveCampo: const Key('campo-buscar-negocio'),
    etiqueta: 'Negocio o lo que buscas',
    controlador: _campo,
    icono: Icons.search,
    pista: 'Ponche, aceite…',
    accion: TextInputAction.search,
    alEnviar: _buscar,
    alCambiar: _alEscribir,
    error: _campo.text.trim().runes.length > _maximoLetras
        ? 'Como mucho $_maximoLetras letras.'
        : null,
    alFinal: _campo.text.isEmpty
        ? null
        : IconButton(
            key: const Key('borrar-busqueda-negocio'),
            icon: const Icon(Icons.close),
            tooltip: 'Borrar',
            onPressed: () {
              _campo.clear();
              unawaited(_buscar());
            },
          ),
  );

  /// Una sola fila que se desliza. «Todos» quita la clase elegida.
  Widget _categorias(ListasNegocios listas) {
    Widget ficha(int? id, String nombre, String? icono) => ChipOpcion(
      key: Key('categoria-${id ?? 'todas'}'),
      texto: nombre,
      icono: _categoria == id
          ? Icons.check
          : id == null
          ? null
          : iconoDeClave(icono),
      seleccionado: _categoria == id,
      alPulsar: () => _elegirCategoria(id),
    );
    return SingleChildScrollView(
      key: const Key('categorias-negocio'),
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: Medidas.s,
        children: [
          ficha(null, 'Todos', null),
          for (final c in listas.categorias) ficha(c.id, c.nombre, c.icono),
        ],
      ),
    );
  }

  Widget _cambiarVista() => Segmentado<_Vista>(
    key: const Key('lista-o-mapa'),
    valor: _vista,
    opciones: const [
      (valor: _Vista.lista, texto: 'Lista', icono: Icons.list),
      (valor: _Vista.mapa, texto: 'Mapa', icono: Icons.map),
    ],
    alCambiar: (v) => setState(() => _vista = v),
  );

  void _miNegocio() {
    FocusScope.of(context).unfocus();
    context.push(Rutas.miNegocio).ignore();
  }

  Widget _ponerElTuyo(List<Negocio>? filas) => Padding(
    padding: const EdgeInsets.only(top: Medidas.s),
    child: EnlaceAccion(
      key: const Key('poner-negocio'),
      texto: filas == null || filas.isNotEmpty
          ? '¿Tienes un negocio? Ponlo aquí'
          : _campo.text.trim().isEmpty
          ? '¿Tienes uno? Ponlo aquí'
          : '¿Lo vendes tú? Ponlo aquí',
      icono: Icons.add_business,
      alPulsar: _miNegocio,
    ),
  );

  Widget _arriba(
    ListasNegocios listas, {
    required bool mio,
    required bool escribiendo,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_de case final de?) ...[
        Nota(
          key: const Key('negocios-guardados'),
          texto:
              'Sin internet. Esto es ${deCuandoTexto(de, ref.read(relojProvider)(), de24: MediaQuery.alwaysUse24HourFormatOf(context))} y puede haber cambiado.',
          icono: Icons.cloud_off,
          tono: TonoNota.aviso,
        ),
        const SizedBox(height: Medidas.sm),
      ],
      _buscador(),
      const SizedBox(height: Medidas.sm),
      if (!escribiendo) ...[
        _categorias(listas),
        const SizedBox(height: Medidas.sm),
        _cambiarVista(),
      ],
      if (_sitio case final sitio? when !escribiendo) ...[
        const SizedBox(height: Medidas.xs),
        EnlaceAccion(
          key: const Key('cambiar-sitio'),
          texto: 'Cerca de $sitio · Cambiar',
          icono: Icons.place,
          alPulsar: _elegirSitio,
        ),
      ],
      if (mio && !escribiendo) ...[
        const SizedBox(height: Medidas.xs),
        EnlaceAccion(
          key: const Key('mi-negocio'),
          texto: 'Mi negocio',
          icono: Icons.storefront,
          alPulsar: _miNegocio,
        ),
      ],
      if (!escribiendo) const SizedBox(height: Medidas.sm),
    ],
  );

  List<Widget> _cuerpo(ListasNegocios listas, List<Negocio>? filas) {
    Widget fijo(Widget hijo) => SliverToBoxAdapter(child: hijo);
    if (_sinSitio) {
      return [
        fijo(
          const MensajeCentrado(
            key: Key('sin-ubicacion'),
            icono: Icons.wrong_location,
            titulo: '¿Cerca de dónde busco?',
            detalle: 'No sabemos dónde estás. Dilo tú o enciende la ubicación.',
          ),
        ),
      ];
    }
    if (filas == null) {
      if (_fallo case final fallo?) {
        final red = sinRedPara(fallo);
        return [
          fijo(
            Column(
              children: [
                MensajeCentrado(
                  key: const Key('fallo-negocios'),
                  icono: red ? Icons.cloud_off : Icons.error,
                  titulo: red ? 'Sin internet' : 'No se pudo buscar',
                  detalle: red
                      ? 'Activa los datos o el Wi-Fi y busca otra vez.'
                      : 'El servidor no responde bien. Inténtalo dentro de un rato.',
                ),
                if (_guardada != null)
                  EnlaceAccion(
                    key: const Key('ver-guardado'),
                    texto: 'Ver lo último buscado',
                    icono: Icons.history,
                    alPulsar: () => _verGuardado(_guardada!),
                  ),
              ],
            ),
          ),
        ];
      }
      return [fijo(_esperando())];
    }
    return [
      ListaPorPartes<Negocio>(
        filas: filas,
        clave: (n) => n.id,
        tarjeta: const EdgeInsets.symmetric(vertical: Medidas.xs),
        separador: Divider(
          height: 1,
          thickness: 1,
          indent: Medidas.m,
          endIndent: Medidas.m,
          color: Paleta.de(context).borde,
        ),
        fila: (_, n, _) => FilaNegocio(
          n,
          key: Key('negocio-${n.id}'),
          desde: _punto,
          icono: listas.categoria(n.categoria)?.icono,
          viejo: _de != null,
          buscado: _campo.text.trim().runes.length >= 2,
          alPulsar: () => _abrir(n),
        ),
        hayMas: _tras != null,
        pedirMas: _pedirMas,
        pidiendoMas: _pidiendoMas,
        fallo: _falloMas,
        vacio: MensajeCentrado(
          key: const Key('sin-negocios'),
          icono: Icons.search_off,
          titulo: _campo.text.trim().isEmpty
              ? 'No hay ninguno a menos de ${_lejos ? listas.kmLejos : listas.km} km'
              : 'Nadie cerca lo tiene apuntado',
          detalle: _campo.text.trim().isEmpty
              ? _lejos
                    ? 'Prueba con otra clase.'
                    : 'Busca más lejos o prueba otra clase.'
              : 'Puede que alguien lo tenga y no lo haya puesto. Prueba con otra palabra.',
        ),
      ),
    ];
  }

  Widget _esperando() => Column(
    key: const Key('buscando-negocios'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        liveRegion: true,
        child: const EtiquetaGrupo('Buscando cerca de ti…'),
      ),
      for (var i = 0; i < 3; i++) ...[
        const SizedBox(height: Medidas.sm),
        const Tarjeta(child: SizedBox(height: Medidas.altoControl)),
      ],
      if (_tarda) ...[
        const SizedBox(height: Medidas.sm),
        const Nota(
          texto: 'La conexión está lenta. Sigue buscando.',
          icono: Icons.sync,
        ),
      ],
    ],
  );

  List<Widget> _pie(ListasNegocios listas) {
    if (_sinSitio) {
      return [
        Boton(
          key: const Key('elegir-en-mapa'),
          texto: 'Elegir en el mapa',
          icono: Icons.map,
          alPulsar: _elegirSitio,
        ),
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('encender-ubicacion'),
          texto: 'Encender la ubicación',
          icono: Icons.my_location,
          tipo: TipoBoton.tonal,
          alPulsar: () => _ubicar(pedir: true),
        ),
      ];
    }
    if (_de != null || _fallo != null && _filas == null) {
      return [
        Boton(
          key: const Key('buscar-otra-vez'),
          texto: 'Buscar otra vez',
          icono: Icons.refresh,
          alPulsar: _buscar,
        ),
      ];
    }
    if (_filas == null) {
      return [
        if (_tarda && _guardada != null)
          Boton(
            key: const Key('ver-guardado'),
            texto: 'Ver lo guardado',
            icono: Icons.history,
            tipo: TipoBoton.tonal,
            alPulsar: () => _verGuardado(_guardada!),
          ),
      ];
    }
    // Más lejos, cuando ya se vio todo lo de cerca.
    return [
      if (!_lejos && _tras == null)
        Boton(
          key: const Key('buscar-mas-lejos'),
          texto: 'Buscar hasta ${listas.kmLejos} km',
          icono: Icons.zoom_out_map,
          tipo: _filas!.isEmpty ? TipoBoton.primario : TipoBoton.tonal,
          alPulsar: () {
            _lejos = true;
            unawaited(_buscar());
          },
        ),
    ];
  }

  /// Los que ya se trajeron: en el mapa no se pide más.
  Widget _enMapa(ListasNegocios listas, List<Negocio> filas) {
    final p = Paleta.de(context);
    final elegido =
        filas.where((n) => n.id == _elegido).firstOrNull ?? filas.first;
    return Scaffold(
      body: MapaConHoja(
        mapa: MapaCuba(
          centro: _punto!,
          control: _mapa,
          atribucion: false,
          marcadoresTocables: true,
          marcadores: [
            MarcadorMapa(
              punto: _punto!,
              tamano: const Size.square(64),
              hijo: const IgnorePointer(child: MarcadorYo()),
            ),
            for (final n in filas)
              MarcadorMapa(
                punto: n.punto,
                tamano: const Size.square(Medidas.altoToque),
                // El aro separa del mapa oscuro a los no elegidos.
                hijo: DecoratedBox(
                  key: Key('aro-${n.id}'),
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: n.id == elegido.id
                        ? null
                        : Border.all(color: p.primarioTexto, width: 2),
                  ),
                  child: BotonRedondo(
                    key: Key('marca-${n.id}'),
                    icono: iconoDeClave(listas.categoria(n.categoria)?.icono),
                    descripcion: n.nombre,
                    tono: n.id == elegido.id
                        ? TonoRedondo.primario
                        : TonoRedondo.tonal,
                    alPulsar: () => setState(() => _elegido = n.id),
                  ),
                ),
              ),
          ],
        ),
        arriba: Padding(
          padding: const EdgeInsets.all(Medidas.m),
          child: Row(
            children: [
              BotonRedondo(
                icono: Icons.arrow_back,
                descripcion: 'Volver',
                tono: TonoRedondo.vidrio,
                alPulsar: () => Navigator.of(context).maybePop(),
              ),
              const Spacer(),
              const BotonAyuda(guia: guiaNegocios),
            ],
          ),
        ),
        abajo: const Padding(
          padding: EdgeInsets.symmetric(horizontal: Medidas.m),
          child: Align(alignment: Alignment.bottomLeft, child: AtribucionOsm()),
        ),
        hoja: Hoja(
          separacion: Medidas.sm,
          recogidos: 2,
          children: [
            Material(
              color: p.superficie,
              child: FilaNegocio(
                elegido,
                desde: _punto,
                icono: listas.categoria(elegido.categoria)?.icono,
                viejo: _de != null,
                buscado: _campo.text.trim().runes.length >= 2,
                alPulsar: () => _abrir(elegido),
              ),
            ),
            Boton(
              key: const Key('ver-el-negocio'),
              texto: 'Ver el negocio',
              icono: Icons.storefront,
              alPulsar: () => _abrir(elegido),
            ),
            _cambiarVista(),
            _categorias(listas),
          ],
        ),
      ),
    );
  }
}

class _Cabecera extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => const Cabecera(
    titulo: 'Negocios',
    accion: BotonAyuda(guia: guiaNegocios, vidrio: false),
  );
}

/// Un negocio en la lista o en el mapa: si está abierto, a cuánto y lo que vende o su horario.
class FilaNegocio extends ConsumerWidget {
  const new(
    this.negocio, {
    required this.alPulsar,
    super.key,
    this.desde,
    this.icono,
    this.viejo = false,
    this.buscado = false,
  });

  final Negocio negocio;
  final LatLng? desde;
  final String? icono;

  /// Se buscó algo escrito: su artículo va aparte, con «Hay» y el precio a un lado.
  final bool buscado;

  /// De lo guardado: no se puede asegurar que siga abierto.
  final bool viejo;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final ahora = ref.read(relojProvider)();
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final n = negocio;
    final dias = ref.watch(listasNegociosProvider.select((l) => l.diasPrecio));
    final producto = buscado ? n.articulo : null;
    final detalle = switch (n.articulo) {
      _ when producto != null => null,
      final a? when a.precioAl(ahora, dias) != null =>
        '${a.nombre} ${a.precioDicho(ahora, dias)}${a.de == null ? '' : ' · ${edadDePrecio(a.de!, ahora)}'}',
      final a? => a.nombre,
      null when n.horario.vacio => null,
      null when viejo || n.horario.abierto(ahora) => n.horario.resumen(
        de24: de24,
      ),
      null => n.horario.proximaApertura(ahora, de24: de24),
    };
    return Semantics(
      button: true,
      child: InkWell(
        onTap: alPulsar,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Medidas.m,
            vertical: Medidas.s,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconoCirculo(icono: iconoDeClave(icono)),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n.nombre,
                      style: const TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: Medidas.xs),
                    EstadoNegocio(n, desde: desde, viejo: viejo),
                    if (producto != null) ...[
                      const SizedBox(height: Medidas.xs),
                      Divider(height: 1, color: p.borde),
                      const SizedBox(height: Medidas.xs),
                      // El precio baja de renglón si no cabe al lado.
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: Medidas.s,
                        children: [
                          Text(
                            producto.nombre,
                            style: const TextStyle(
                              fontSize: Letra.pequeno,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            producto.precioDicho(ahora, dias),
                            style: TextStyle(
                              fontSize: Letra.pequeno,
                              fontWeight: FontWeight.w700,
                              color: p.primarioTexto,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        producto.resumen(ahora, dias),
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          color: p.tenue,
                        ),
                      ),
                    ],
                    if (detalle != null) ...[
                      const SizedBox(height: Medidas.xs),
                      Text(
                        detalle,
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          color: p.tenue,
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
    );
  }
}

/// «Abierto», «Cerrado» o «¿Abierto?», y la distancia.
class EstadoNegocio extends ConsumerWidget {
  const new(this.negocio, {super.key, this.desde, this.viejo = false});

  final Negocio negocio;
  final LatLng? desde;
  final bool viejo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final abierto = negocio.horario.abierto(ref.read(relojProvider)());
    return Wrap(
      spacing: Medidas.s,
      runSpacing: Medidas.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!negocio.horario.vacio)
          Etiqueta(
            texto: viejo
                ? '¿Abierto?'
                : abierto
                ? 'Abierto'
                : 'Cerrado',
            icono: Icons.schedule,
            tono: !viejo && abierto ? Tono.exito : Tono.neutro,
          ),
        if (desde case final desde?)
          Text(
            distanciaTexto(const Distance()(desde, negocio.punto)),
            style: const TextStyle(
              fontSize: Letra.pequeno,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );
  }
}
