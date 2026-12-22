import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// PROVISIONAL (C4): lo mínimo para enganchar el buscador. Al unir gana la pantalla de C2, con esta misma firma.
class BuscarLugarPantalla extends ConsumerStatefulWidget {
  const new({
    required this.titulo,
    super.key,
    this.cerca,
    this.texto,
    this.sugeridos = const [],
  });

  final String titulo;
  final LatLng? cerca;
  final String? texto;
  final List<LugarMapa> sugeridos;

  /// Devuelve el lugar elegido, o null si se vuelve atrás.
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
  late final _texto = TextEditingController(text: widget.texto);
  List<LugarMapa> _hallados = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_buscar(_texto.text));
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _buscar(String texto) async {
    if (texto.trim().isEmpty) return setState(() => _hallados = const []);
    final hallados = await ref
        .read(buscadorLugaresProvider)
        .buscar(texto, cerca: widget.cerca);
    if (mounted && _texto.text == texto) setState(() => _hallados = hallados);
  }

  @override
  Widget build(BuildContext context) {
    final vacio = _texto.text.trim().isEmpty;
    return PantallaConPie(
      cabecera: Cabecera(titulo: widget.titulo),
      cuerpo: [
        Campo(
          etiqueta: 'Calle o lugar',
          controlador: _texto,
          icono: Icons.search,
          alCambiar: _buscar,
        ),
        const SizedBox(height: Medidas.m),
        for (final l in vacio ? widget.sugeridos : _hallados)
          EnlaceAccion(
            texto: l.zona == null ? l.nombre : '${l.nombre} · ${l.zona}',
            icono: Icons.place,
            alPulsar: () => Navigator.of(context).pop(l),
          ),
        if (!vacio && _hallados.isEmpty)
          const Nota(
            texto: 'No lo encontramos. Vuelve atrás y escríbelo a mano o márcalo en el mapa.',
            icono: Icons.search_off,
          ),
      ],
      pie: const [],
    );
  }
}
