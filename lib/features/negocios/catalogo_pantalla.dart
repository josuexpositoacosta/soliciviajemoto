import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/negocios/catalogo_hojas.dart';
import 'package:soliciviajemoto/features/negocios/lista.dart';
import 'package:soliciviajemoto/features/negocios/lista_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// NE5 · Todo lo que vende un negocio: por clase y sección, con su buscador. Sin internet, lo último visto con su hora.
class CatalogoPantalla extends ConsumerStatefulWidget {
  const new(this.negocio, {super.key});

  /// La ficha: trae cuántos artículos y cuántos servicios tiene.
  final Negocio negocio;

  static void abrir(BuildContext context, Negocio negocio) =>
      Navigator.of(context)
          .push<void>(
            MaterialPageRoute(builder: (_) => CatalogoPantalla(negocio)),
          )
          .ignore();

  @override
  ConsumerState<CatalogoPantalla> createState() => _CatalogoPantallaState();
}

class _CatalogoPantallaState extends ConsumerState<CatalogoPantalla> {
  static const _pausa = Duration(milliseconds: 600);

  final _campo = TextEditingController();
  Timer? _espera;

  /// null: solo tiene de una clase y no se elige.
  String? _clase;
  String? _seccion;
  List<String> _secciones = const [];

  /// Número de la última petición: lo que conteste una anterior ya no vale.
  int _consulta = 0;
  List<Articulo>? _filas;
  List<dynamic> _crudas = const [];
  Object? _tras;
  DateTime? _de;
  bool _pidiendoMas = false;
  String? _falloMas;
  Object? _fallo;

  Negocio get _n => widget.negocio;

  /// Lo guardado sin internet, por negocio y clase.
  String get _claveCopia => '${_n.id}|${_clase ?? ''}';

  bool get _dosClases =>
      _n.cuantosServicios > 0 && _n.cuantosServicios < _n.cuantosArticulos;

  @override
  void initState() {
    super.initState();
    unawaited(_empezar());
  }

  @override
  void dispose() {
    _espera?.cancel();
    _campo.dispose();
    super.dispose();
  }

  Future<void> _empezar() async {
    await null;
    if (!mounted) return;
    await ref.read(listasNegociosProvider.notifier).pedir();
    if (!mounted) return;
    await ref.read(miListaProvider.notifier).cargar();
    if (!mounted) return;
    if (_dosClases) {
      final primero = ref
          .read(listasNegociosProvider)
          .serviciosPrimero
          .contains(_n.categoria);
      _clase = primero ? 'servicio' : 'producto';
    }
    await _buscar();
  }

  Future<void> _buscar() async {
    _espera?.cancel();
    final consulta = ++_consulta;
    final seccion = _seccion;
    final texto = _campo.text.trim();
    final entero = seccion == null && texto.runes.length < 2;
    setState(() {
      _fallo = null;
      _falloMas = null;
      _pidiendoMas = false;
      _filas = null;
      _de = null;
    });
    try {
      final r = await ref
          .read(negociosRepositorioProvider)
          .articulos(_n.id, clase: _clase, seccion: seccion, texto: texto);
      if (!mounted || consulta != _consulta) return;
      final filas = r['filas'] is List ? r['filas'] as List : const <dynamic>[];
      setState(() {
        _tras = r['tras'];
        _ver(filas);
        if (entero) {
          _secciones = [
            if (r['secciones'] case final List<dynamic> s)
              ...s.whereType<String>(),
          ];
        }
      });
      if (entero) await _guardar(filas);
    } on Exception catch (e) {
      if (!mounted || consulta != _consulta) return;
      ref.read(funcionesProvider.notifier).siSeApago(e);
      final g = sinRedPara(e)
          ? await ref
                .read(negociosGuardadosProvider)
                .ficha(_claveCopia, parte: ParteCopia.negociosCatalogo)
          : null;
      if (!mounted || consulta != _consulta) return;
      setState(() {
        _fallo = e;
        if (g?.ficha case {
          'filas': final List<dynamic> filas,
          'secciones': final List<dynamic> secciones,
        }) {
          _de = g!.en;
          _tras = null;
          _secciones = [...secciones.whereType<String>()];
          // Sin red se filtra lo que ya se había cargado.
          _ver([
            for (final f in filas)
              if (Articulo.leer(f) case final a?)
                if (cuadra(a, seccion: seccion, texto: texto)) f,
          ]);
        }
      });
    }
  }

  void _ver(List<dynamic> crudas) {
    _crudas = crudas;
    final filas = [for (final f in crudas) ?Articulo.leer(f)];
    _filas = filas;
    if (_de == null) ref.read(miListaProvider.notifier).ponerAlDia(_n, filas);
  }

  Future<void> _guardar(List<dynamic> filas) => ref
      .read(negociosGuardadosProvider)
      .guardarFicha(_claveCopia, {
        'filas': filas,
        'secciones': _secciones,
      }, parte: ParteCopia.negociosCatalogo);

  Future<void> _pedirMas(Articulo _) async {
    final tras = _tras;
    if (tras == null || _pidiendoMas) return;
    final consulta = _consulta;
    setState(() {
      _pidiendoMas = true;
      _falloMas = null;
    });
    try {
      final texto = _campo.text.trim();
      final r = await ref
          .read(negociosRepositorioProvider)
          .articulos(
            _n.id,
            clase: _clase,
            seccion: _seccion,
            texto: texto,
            tras: tras,
          );
      if (!mounted || consulta != _consulta) return;
      setState(() {
        _pidiendoMas = false;
        _tras = r['tras'];
        _ver([
          ..._crudas,
          if (r['filas'] case final List<dynamic> f) ...f,
        ]);
      });
      if (_seccion == null && texto.runes.length < 2) await _guardar(_crudas);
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
    setState(() {});
    // Con una letra no se busca.
    if (_campo.text.trim().runes.length == 1) return;
    _consulta++;
    _espera = Timer(_pausa, _buscar);
  }

  /// Con la lista de otro negocio, primero se pregunta.
  Future<void> _poner(Articulo a, int cantidad) async {
    final control = ref.read(miListaProvider.notifier);
    final lista = ref.read(miListaProvider);
    if (lista.negocio case final otro? when otro.id != _n.id) {
      final borrar = await abrirOtraLista(context, lista);
      if (!mounted || borrar == null) return;
      if (!borrar) return MiListaPantalla.abrir(context);
    }
    final tope = ref.read(listasNegociosProvider).listaMax;
    final antes = ref.read(miListaProvider);
    if (!control.poner(_n, a, cantidad, tope: tope)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tu lista admite hasta $tope cosas.')),
      );
    } else if (cantidad == 0) {
      avisarDeshacer(context, control, antes, 'Quitado de tu lista');
    }
  }

  Future<void> _abrirUno(Articulo a) async {
    FocusScope.of(context).unfocus();
    final listas = ref.read(listasNegociosProvider);
    final enLista =
        ref.read(miListaProvider).negocio?.id == _n.id &&
        ref.read(miListaProvider.notifier).cantidadDe(a) > 0;
    final accion = await abrirArticulo(
      context,
      ref,
      _n,
      a,
      dias: listas.diasPrecio,
      enLista: enLista,
      domicilio: sePideDomicilio(ref.read, _n),
      denunciable: a.id != null && listas.denuncias.isNotEmpty,
    );
    if (!mounted || accion == null) return;
    final uno = [(articulo: a, cantidad: 1)];
    switch (accion) {
      case AccionArticulo.poner:
        await _poner(a, 1);
      case AccionArticulo.whatsapp || AccionArticulo.sms:
        await preguntar(
          context,
          ref,
          _n,
          mensajeLista(uno),
          sms: accion == AccionArticulo.sms,
        );
      case AccionArticulo.domicilio:
        pedirDomicilioDe(context, ref, _n, uno);
      case AccionArticulo.denunciar:
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => DenunciaHoja(
            negocio: _n.id,
            articulo: a.id,
            motivos: listas.denuncias,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final encendido = ref.watch(funcionesProvider.select((f) => f.negocios));
    // Se mira aquí para que ya se sepa al tocar un artículo.
    sePideDomicilio(ref.watch, _n);
    final cabecera = Cabecera(
      titulo: _n.nombre,
      accion: const BotonAyuda(guia: guiaCatalogo, vidrio: false),
    );
    if (!encendido) {
      return PantallaConPie(
        cabecera: cabecera,
        cuerpo: const [
          MensajeCentrado(icono: Icons.storefront, titulo: yaNoEsta),
        ],
        pie: const [],
      );
    }
    final lista = ref.watch(miListaProvider);
    final mia = lista.negocio?.id == _n.id ? lista.lineas : const <Linea>[];
    final listas = ref.watch(listasNegociosProvider);
    final ahora = ref.read(relojProvider)();
    return PantallaConPie(
      cabecera: cabecera,
      enBarra: mia.isNotEmpty,
      porPartes: [
        SliverToBoxAdapter(child: _arriba(listas)),
        _cuerpo(listas, ahora, mia),
      ],
      pie: [
        if (mia.isNotEmpty)
          Boton(
            key: const Key('ver-mi-lista'),
            texto: 'Ver mi lista (${mia.length})',
            icono: Icons.list_alt,
            alPulsar: () => MiListaPantalla.abrir(context),
          ),
      ],
    );
  }

  Widget _arriba(ListasNegocios listas) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_de case final de?) ...[
        Nota(
          key: const Key('catalogo-guardado'),
          texto:
              'Sin internet. Esto es ${deCuandoTexto(de, ref.read(relojProvider)(), de24: MediaQuery.alwaysUse24HourFormatOf(context))} y puede haber cambiado.',
          icono: Icons.cloud_off,
          tono: TonoNota.aviso,
        ),
        const SizedBox(height: Medidas.sm),
      ],
      Campo(
        claveCampo: const Key('buscar-en-catalogo'),
        etiqueta: 'Buscar en este negocio',
        controlador: _campo,
        icono: Icons.search,
        accion: TextInputAction.search,
        alEnviar: _buscar,
        alCambiar: _alEscribir,
        alFinal: _campo.text.isEmpty
            ? null
            : IconButton(
                key: const Key('borrar-busqueda-catalogo'),
                icon: const Icon(Icons.close),
                tooltip: 'Borrar',
                onPressed: () {
                  _campo.clear();
                  unawaited(_buscar());
                },
              ),
      ),
      if (_clase case final clase?) ...[
        const SizedBox(height: Medidas.sm),
        Segmentado<String>(
          key: const Key('clase-de-articulo'),
          valor: clase,
          opciones: const [
            (valor: 'producto', texto: 'Productos', icono: null),
            (valor: 'servicio', texto: 'Servicios', icono: null),
          ],
          alCambiar: (c) {
            _clase = c;
            _seccion = null;
            _secciones = const [];
            unawaited(_buscar());
          },
        ),
      ],
      if (_secciones.isNotEmpty) ...[
        const SizedBox(height: Medidas.sm),
        SingleChildScrollView(
          key: const Key('secciones'),
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: Medidas.s,
            children: [
              _ficha(null, 'Todo'),
              for (final s in _secciones) _ficha(s, s),
            ],
          ),
        ),
      ],
      const SizedBox(height: Medidas.sm),
    ],
  );

  Widget _ficha(String? seccion, String texto) => ChipOpcion(
    key: Key('seccion-${seccion ?? 'todo'}'),
    texto: texto,
    icono: _seccion == seccion ? Icons.check : null,
    seleccionado: _seccion == seccion,
    alPulsar: () {
      _seccion = seccion;
      unawaited(_buscar());
    },
  );

  Widget _cuerpo(ListasNegocios listas, DateTime ahora, List<Linea> mia) {
    final filas = _filas;
    if (filas == null) {
      final fallo = _fallo;
      return SliverToBoxAdapter(
        child: fallo == null
            ? const Padding(
                padding: EdgeInsets.all(Medidas.l),
                child: Center(
                  child: CircularProgressIndicator(
                    semanticsLabel: 'Trayendo lo que vende',
                  ),
                ),
              )
            : _Fallo(fallo, alReintentar: _buscar),
      );
    }
    // «Pregunta»: se explica una vez, arriba.
    final caducados = filas.any(
      (a) => !a.acordar && a.de != null && a.precioAl(ahora, listas.diasPrecio) == null,
    );
    return SliverMainAxisGroup(
      slivers: [
        if (caducados)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: Medidas.sm),
              child: Nota(
                key: const Key('precios-caducados'),
                texto:
                    '«Pregunta»: ese precio tiene más de ${listas.diasPrecio} días y ya no se enseña.',
                icono: Icons.history,
              ),
            ),
          ),
        ListaPorPartes<Articulo>(
          filas: filas,
          clave: claveArticulo,
          tarjeta: const EdgeInsets.symmetric(vertical: Medidas.xs),
          separador: Divider(
            height: 1,
            thickness: 1,
            indent: Medidas.m,
            endIndent: Medidas.m,
            color: Paleta.de(context).borde,
          ),
          fila: (_, a, _) => FilaArticulo(
            a,
            key: Key('articulo-${claveArticulo(a)}'),
            dias: listas.diasPrecio,
            cantidad:
                mia
                    .where((l) => claveArticulo(l.articulo) == claveArticulo(a))
                    .firstOrNull
                    ?.cantidad ??
                0,
            alPulsar: () => _abrirUno(a),
            alCantidad: (c) => _poner(a, c),
          ),
          hayMas: _tras != null,
          pedirMas: _pedirMas,
          pidiendoMas: _pidiendoMas,
          fallo: _falloMas,
          vacio: MensajeCentrado(
            key: const Key('sin-resultados-catalogo'),
            icono: Icons.search_off,
            titulo: _campo.text.trim().isEmpty
                ? 'No hay nada aquí'
                : 'No lo tiene apuntado',
            detalle: _de != null
                ? 'Sin internet solo se busca en lo que ya habías visto.'
                : 'Pregúntale: puede que lo tenga y no lo haya puesto.',
          ),
        ),
      ],
    );
  }
}

/// Que no se llevó nada: sin internet y sin nada guardado, o el negocio ya no está.
class _Fallo extends StatelessWidget {
  const new(this.fallo, {required this.alReintentar});

  final Object fallo;
  final VoidCallback alReintentar;

  @override
  Widget build(BuildContext context) {
    final red = sinRedPara(fallo);
    final noEsta =
        fallo is PostgrestException &&
        (fallo as PostgrestException).code == 'PT404';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MensajeCentrado(
          key: const Key('fallo-catalogo'),
          icono: red ? Icons.cloud_off : Icons.error,
          titulo: noEsta
              ? 'Este negocio ya no está'
              : red
              ? 'Sin internet'
              : 'No se pudo traer',
          detalle: red ? 'Esto no lo habías visto en los últimos días.' : null,
        ),
        if (!noEsta)
          Boton(
            key: const Key('reintentar-catalogo'),
            texto: 'Reintentar',
            icono: Icons.refresh,
            alPulsar: alReintentar,
          ),
      ],
    );
  }
}

/// ¿Pasa este artículo lo que se busca en lo guardado? Sin tildes ni mayúsculas.
bool cuadra(Articulo a, {String? seccion, String texto = ''}) {
  String llano(String t) => t
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll(RegExp('[úü]'), 'u');
  return (seccion == null || a.seccion == seccion) &&
      (texto.runes.length < 2 || llano(a.nombre).contains(llano(texto)));
}

/// Un artículo con su precio, de cuándo es, si hay y cuántos se han puesto en la lista.
class FilaArticulo extends ConsumerWidget {
  const new(
    this.articulo, {
    required this.dias,
    required this.cantidad,
    required this.alPulsar,
    required this.alCantidad,
    super.key,
  });

  final Articulo articulo;
  final int dias;

  /// En «Mi lista»; 0, no está.
  final int cantidad;
  final VoidCallback alPulsar;
  final ValueChanged<int> alCantidad;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final ahora = ref.read(relojProvider)();
    final a = articulo;
    final fecha = a.fechaDicha(ahora, dias);
    return InkWell(
      onTap: alPulsar,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Medidas.m,
          vertical: Medidas.s,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // El precio baja de renglón si no cabe al lado.
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: Medidas.s,
                        children: [
                          Text(
                            a.nombre,
                            style: const TextStyle(
                              fontSize: Letra.cuerpo,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            a.precioDicho(ahora, dias),
                            style: TextStyle(
                              fontSize: Letra.cuerpo,
                              fontWeight: FontWeight.w700,
                              color: a.hay ? p.primarioTexto : p.tenue,
                            ),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: Medidas.s,
                        runSpacing: Medidas.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (!a.servicio)
                            Etiqueta(
                              texto: a.hay ? 'Hay' : 'Agotado',
                              icono: a.hay ? Icons.check : Icons.block,
                              tono: a.hay ? Tono.exito : Tono.neutro,
                            ),
                          Text(
                            [?fecha, ?a.unidad].join(' · '),
                            style: TextStyle(
                              fontSize: Letra.pequeno,
                              color: p.tenue,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (cantidad == 0 && a.hay) ...[
                  const SizedBox(width: Medidas.s),
                  BotonRedondo(
                    key: Key('poner-${claveArticulo(a)}'),
                    icono: Icons.add,
                    descripcion: 'Poner ${a.nombre} en mi lista',
                    alPulsar: () => alCantidad(1),
                  ),
                ],
              ],
            ),
            if (cantidad > 0)
              CuantosVan(
                articulo: a,
                cantidad: cantidad,
                etiqueta: 'En tu lista',
                alCantidad: alCantidad,
              ),
          ],
        ),
      ),
    );
  }
}
