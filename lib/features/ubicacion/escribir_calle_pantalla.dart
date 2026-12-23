import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/lugares/buscar_lugar_pantalla.dart'
    show distanciaLugar, iconoDeLugar;
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show EnlaceAccion;

/// Lo que se decidió en «Tu calle o tu barrio». Sin [lugar]: prefiere buscarlo en el mapa.
class CalleElegida {
  const new(this.lugar);

  final LugarMapa? lugar;
}

/// «Escribir mi calle»: dónde está el usuario sin usar el GPS. Busca en el mapa del teléfono, sin internet.
class EscribirCallePantalla extends ConsumerStatefulWidget {
  const new({super.key, this.cerca});

  /// Lo próximo sale primero, si se sabe por dónde anda.
  final LatLng? cerca;

  /// null si se vuelve atrás.
  static Future<CalleElegida?> abrir(BuildContext context, {LatLng? cerca}) =>
      Navigator.of(context).push<CalleElegida>(
        MaterialPageRoute(builder: (_) => EscribirCallePantalla(cerca: cerca)),
      );

  @override
  ConsumerState<EscribirCallePantalla> createState() =>
      _EscribirCallePantallaState();
}

class _EscribirCallePantallaState extends ConsumerState<EscribirCallePantalla> {
  static const _pausa = Duration(milliseconds: 150);

  final _campo = TextEditingController();
  Timer? _espera;

  /// Las respuestas de búsquedas anteriores ya no valen.
  int _consulta = 0;
  bool _buscando = false;
  List<LugarMapa> _encontrados = const [];

  String get _texto => _campo.text.trim();

  @override
  void initState() {
    super.initState();
    // El índice tarda un momento en cargarse: que empiece ya.
    unawaited(ref.read(buscadorLugaresProvider).buscar(''));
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
      final todos = await ref
          .read(buscadorLugaresProvider)
          .buscar(_campo.text, cerca: widget.cerca);
      // Aquí se pide una calle o un sitio, no un municipio entero.
      encontrados = [
        for (final l in todos)
          if (l.ambito == null) l,
      ];
    } on Exception catch (e) {
      debugPrint('No se pudo buscar: $e');
    }
    if (!mounted || consulta != _consulta) return;
    setState(() {
      _encontrados = encontrados;
      _buscando = false;
    });
  }

  String? _detalle(LugarMapa l) {
    final desde = widget.cerca;
    final partes = [
      ?l.zona,
      if (desde != null)
        distanciaLugar(const Distance().distance(desde, l.punto)),
    ];
    return partes.isEmpty ? null : partes.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: 'Tu calle o tu barrio',
        accion: BotonAyuda(guia: guiaCalle, vidrio: false),
      ),
      cuerpo: [
        Campo(
          claveCampo: const Key('campo-calle'),
          etiqueta: 'Calle, barrio o sitio conocido',
          controlador: _campo,
          icono: Icons.search,
          pista: 'Independencia, El Condado…',
          mayusculas: TextCapitalization.sentences,
          conFoco: true,
          accion: TextInputAction.search,
          alCambiar: _alEscribir,
          alFinal: _campo.text.isEmpty
              ? null
              : IconButton(
                  key: const Key('boton-borrar-calle'),
                  icon: const Icon(Icons.close),
                  color: p.tenue,
                  tooltip: 'Borrar',
                  onPressed: () {
                    _campo.clear();
                    _alEscribir();
                  },
                ),
        ),
        const SizedBox(height: Medidas.sm),
        if (_encontrados.isNotEmpty)
          ListaFilas(
            filas: [
              for (final l in _encontrados)
                FilaAccion(
                  icono: iconoDeLugar(l.tipo),
                  titulo: l.nombre,
                  detalle: _detalle(l),
                  alPulsar: () => Navigator.of(context).pop(CalleElegida(l)),
                ),
            ],
          )
        else if (_texto.isNotEmpty)
          Semantics(
            liveRegion: true,
            child: Text(
              _buscando
                  ? 'Buscando…'
                  : 'No encontramos «$_texto». Prueba con menos palabras o con una calle cercana.',
              key: const Key('sin-calle'),
              style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
            ),
          ),
        const SizedBox(height: Medidas.sm),
        EnlaceAccion(
          key: const Key('boton-calle-en-mapa'),
          texto: 'Buscarlo en el mapa',
          icono: Icons.map,
          alPulsar: () => Navigator.of(context).pop(const CalleElegida(null)),
        ),
      ],
      pie: const [],
    );
  }
}
