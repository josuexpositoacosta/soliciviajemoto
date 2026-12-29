import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// NE6 · Añadir o cambiar un artículo. Devuelve true si pide quitarlo: eso lo hace la lista, con su «Deshacer».
class ArticuloPantalla extends ConsumerStatefulWidget {
  const new({
    required this.clase,
    required this.alGuardar,
    required this.nuevoId,
    super.key,
    this.articulo,
    this.secciones = const [],
    this.pidePrecio = false,
    this.caben = 100,
  });

  /// El que se cambia, como está ahora. null: uno nuevo.
  final Map<String, dynamic>? articulo;

  /// La pestaña desde la que se añade.
  final String clase;
  final List<String> secciones;
  final bool pidePrecio;

  /// Cuántos nuevos caben todavía.
  final int caben;
  final String Function() nuevoId;

  /// Recibe solo lo que cambia.
  final Future<void> Function(Map<String, dynamic> cambio, {required bool nuevo})
  alGuardar;

  @override
  ConsumerState<ArticuloPantalla> createState() => _ArticuloPantallaState();
}

class _ArticuloPantallaState extends ConsumerState<ArticuloPantalla> {
  static final _vale = RegExp(r'^[1-9]\d{0,6}$');

  late final Map<String, dynamic> _antes = widget.articulo ?? const {};
  late final _nombre = TextEditingController(text: _antes['nombre'] as String?);
  late final _precio = TextEditingController(
    text: _antes['precio']?.toString(),
  );
  late final _seccion = TextEditingController(
    text: _antes['seccion'] as String?,
  );
  late final _detalle = TextEditingController(
    text: _antes['detalle'] as String?,
  );
  late String _clase = widget.articulo == null
      ? widget.clase
      : _antes['clase'] as String? ?? 'producto';
  late String _tipo = _antes['tipo_precio'] as String? ?? 'fijo';
  late String? _unidad = _antes['unidad'] as String?;
  late bool _hay = _antes['hay'] != false;
  late int _caben = widget.caben;
  late final List<String> _secciones = [...widget.secciones];
  bool _intentado = false;
  bool _tocado = false;
  bool _guardando = false;

  /// Cuántos se han guardado sin salir.
  int _guardados = 0;

  bool get _nuevo => widget.articulo == null;
  bool get _servicio => _clase == 'servicio';
  bool get _acordar => _servicio && _tipo == 'acordar';

  @override
  void dispose() {
    _nombre.dispose();
    _precio.dispose();
    _seccion.dispose();
    _detalle.dispose();
    super.dispose();
  }

  static String _limpio(TextEditingController c) =>
      c.text.replaceAll(RegExp(r'\s+'), ' ').trim();

  String get _suPrecio => _precio.text.replaceAll(RegExp(r'\s'), '');

  static String? _largo(TextEditingController c, int max) {
    final n = _limpio(c).runes.length;
    return n > max ? 'Como mucho $max letras: sobran ${n - max}.' : null;
  }

  String? get _malNombre => _limpio(_nombre).runes.length < 2
      ? 'Escribe qué es.'
      : _largo(_nombre, 60);

  String? get _malPrecio {
    if (_acordar) return null;
    if (_suPrecio.isEmpty) {
      return widget.pidePrecio
          ? 'En tu categoría hace falta al menos un precio.'
          : null;
    }
    return _vale.hasMatch(_suPrecio)
        ? null
        : 'Solo el número, en CUP y sin centavos.';
  }

  String? _malSeccion(int caben) {
    final s = _limpio(_seccion).toLowerCase();
    if (s.isNotEmpty &&
        _secciones.length >= caben &&
        !_secciones.any((v) => v.toLowerCase() == s)) {
      return 'Caben $caben secciones: elige una de las que tienes.';
    }
    return _largo(_seccion, 20);
  }

  void _cambiado([String? _]) => setState(() => _tocado = true);

  /// Lo que viaja: en uno nuevo, todo lo puesto; en uno que ya está, solo lo distinto.
  Map<String, dynamic> _cambio() {
    String? texto(TextEditingController c) {
      final t = _limpio(c);
      return t.isEmpty ? null : t;
    }

    final puesto = <String, dynamic>{
      'nombre': _limpio(_nombre),
      'clase': _clase,
      'tipo_precio': _servicio ? _tipo : 'fijo',
      'precio': _acordar ? null : int.tryParse(_suPrecio),
      'unidad': _acordar ? null : _unidad,
      'seccion': texto(_seccion),
      'detalle': texto(_detalle),
      if (!_servicio) 'hay': _hay,
    };
    if (_nuevo) {
      return {
        'id': widget.nuevoId(),
        ...puesto..removeWhere((_, v) => v == null),
      };
    }
    const siFalta = {'clase': 'producto', 'tipo_precio': 'fijo', 'hay': true};
    return {
      'id': _antes['id'],
      for (final MapEntry(:key, :value) in puesto.entries)
        // El precio viejo, aunque no cambie, se manda: así vuelve a verse.
        if (value != (_antes[key] ?? siFalta[key]) ||
            key == 'precio' && value != null && _antes['viejo'] == true)
          // «A acordar» ya borra el precio allí.
          if (!(_acordar && key == 'precio')) key: value,
    };
  }

  Future<void> _guardar({required bool otro}) async {
    final secciones = ref.read(listasNegociosProvider).secciones;
    setState(() => _intentado = true);
    if (_malNombre != null ||
        _malPrecio != null ||
        _malSeccion(secciones) != null ||
        _largo(_detalle, 120) != null ||
        _guardando) {
      return;
    }
    _guardando = true;
    final cambio = _cambio();
    if (cambio.length > 1) await widget.alGuardar(cambio, nuevo: _nuevo);
    if (!mounted) return;
    if (!otro) return Navigator.of(context).pop();
    FocusScope.of(context).unfocus();
    final seccion = _limpio(_seccion);
    setState(() {
      if (seccion.isNotEmpty && !_secciones.contains(seccion)) {
        _secciones.add(seccion);
      }
      _nombre.clear();
      _precio.clear();
      _detalle.clear();
      _hay = true;
      _intentado = _tocado = _guardando = false;
      _caben--;
      _guardados++;
    });
  }

  Future<void> _salir() async {
    final si = await confirmar(
      context,
      titulo: '¿Salir sin guardar?',
      detalle: 'Lo que escribiste se pierde.',
      si: 'Sí, salir',
      no: 'No, seguir',
      icono: Icons.delete,
    );
    if (si && mounted) Navigator.of(context).pop();
  }

  static String _nombreUnidad(String u) {
    final corto = u.replaceFirst(RegExp('^(la|el) '), '');
    return '${corto[0].toUpperCase()}${corto.substring(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final listas = ref.watch(listasNegociosProvider);
    final oculto = _antes['oculto'] as String?;
    final unidades = {
      ..._servicio ? listas.unidadesServicio : listas.unidades,
      ?_unidad,
    };
    const hueco = SizedBox(height: Medidas.m);
    const chico = SizedBox(height: Medidas.s);
    final lleno = _nuevo && _caben <= 0;
    return PopScope(
      canPop: !_tocado,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) unawaited(_salir());
      },
      child: PantallaConPie(
        cabecera: Cabecera(
          titulo: !_nuevo
              ? 'Cambiar'
              : _servicio
              ? 'Añadir un servicio'
              : 'Añadir un producto',
          accion: const BotonAyuda(guia: guiaArticulo, vidrio: false),
        ),
        enBarra: true,
        cuerpo: [
          if (oculto != null) ...[
            Nota(
              key: const Key('articulo-oculto'),
              texto:
                  'La gente no lo ve: $oculto. Corrígelo aquí. Volver a enseñarlo lo decidimos nosotros. Lo demás que vendes se sigue viendo.',
              icono: Icons.visibility_off,
              tono: TonoNota.error,
            ),
            hueco,
          ],
          if (_guardados > 0) ...[
            Nota(
              key: const Key('guardados'),
              texto: _guardados == 1
                  ? 'Guardado. Pon el siguiente.'
                  : 'Guardados $_guardados. Pon el siguiente.',
              icono: Icons.check_circle,
              tono: TonoNota.exito,
            ),
            hueco,
          ],
          if (lleno)
            const Nota(
              key: Key('no-caben'),
              texto: 'Ya no caben más. Quita uno para añadir otro.',
              icono: Icons.info,
              tono: TonoNota.aviso,
            ),
          if (_nuevo) ...[
            Segmentado<String>(
              key: const Key('clase-articulo'),
              valor: _clase,
              opciones: const [
                (valor: 'producto', texto: 'Producto', icono: null),
                (valor: 'servicio', texto: 'Servicio', icono: null),
              ],
              alCambiar: (v) => setState(() {
                _clase = v;
                _unidad = null;
                _tipo = 'fijo';
              }),
            ),
            hueco,
          ],
          Campo(
            claveCampo: const Key('nombre-articulo'),
            etiqueta: 'Nombre',
            controlador: _nombre,
            pista: _servicio ? 'Coger un ponche' : 'Aceite de girasol',
            mayusculas: TextCapitalization.sentences,
            accion: TextInputAction.next,
            error: _intentado ? _malNombre : null,
            alCambiar: _cambiado,
          ),
          hueco,
          if (_servicio) ...[
            Segmentado<String>(
              key: const Key('tipo-precio'),
              valor: _tipo,
              opciones: const [
                (valor: 'fijo', texto: 'Fijo', icono: null),
                (valor: 'desde', texto: 'Desde', icono: null),
                (valor: 'acordar', texto: 'A acordar', icono: null),
              ],
              alCambiar: (v) {
                _tipo = v;
                _cambiado();
              },
            ),
            hueco,
          ],
          if (!_acordar) ...[
            Campo(
              claveCampo: const Key('precio-articulo'),
              etiqueta: _tipo == 'desde' ? 'Desde, en CUP' : 'Precio en CUP',
              controlador: _precio,
              teclado: TextInputType.number,
              error: _intentado ? _malPrecio : null,
              alCambiar: _cambiado,
            ),
            hueco,
            Text(
              _servicio ? 'Se cobra por' : 'Se vende por',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            chico,
            Wrap(
              spacing: Medidas.s,
              runSpacing: Medidas.s,
              children: [
                for (final u in unidades)
                  ChipOpcion(
                    key: Key('unidad-$u'),
                    texto: _nombreUnidad(u),
                    seleccionado: u == _unidad,
                    alPulsar: () {
                      _unidad = u == _unidad ? null : u;
                      _cambiado();
                    },
                  ),
              ],
            ),
            hueco,
          ],
          Campo(
            claveCampo: const Key('seccion-articulo'),
            etiqueta: 'Sección (opcional)',
            controlador: _seccion,
            pista: 'Bebidas, Aseo…',
            mayusculas: TextCapitalization.sentences,
            error: _intentado ? _malSeccion(listas.secciones) : null,
            alCambiar: _cambiado,
          ),
          if (_secciones.isNotEmpty) ...[
            chico,
            Wrap(
              spacing: Medidas.s,
              runSpacing: Medidas.s,
              children: [
                for (final s in _secciones)
                  ChipOpcion(
                    key: Key('poner-seccion-$s'),
                    texto: s,
                    seleccionado: s == _limpio(_seccion),
                    alPulsar: () {
                      _seccion.text = s;
                      _cambiado();
                    },
                  ),
              ],
            ),
          ],
          hueco,
          Campo(
            claveCampo: const Key('detalle-articulo'),
            etiqueta: 'Detalle (opcional)',
            controlador: _detalle,
            mayusculas: TextCapitalization.sentences,
            lineas: 3,
            error: _intentado ? _largo(_detalle, 120) : null,
            alCambiar: _cambiado,
          ),
          if (!_servicio) ...[
            hueco,
            FilaInterruptor(
              key: const Key('hay-ahora'),
              titulo: 'Hay ahora',
              detalle: _hay ? 'Apágalo si se acabó' : 'La gente ve «Agotado»',
              valor: _hay,
              alCambiar: (v) {
                _hay = v;
                _cambiado();
              },
            ),
          ],
          // Lo oculto no se puede quitar.
          if (!_nuevo && oculto == null) ...[
            chico,
            EnlaceAccion(
              key: const Key('quitar-de-mi-lista'),
              texto: 'Quitar de lo que vendo',
              icono: Icons.delete,
              peligro: true,
              alPulsar: () => Navigator.of(context).pop(true),
            ),
          ],
        ],
        pie: [
          if (_nuevo) ...[
            Boton(
              key: const Key('guardar-y-otro'),
              texto: 'Guardar y añadir otro',
              icono: Icons.add,
              alPulsar: _caben > 1 ? () => _guardar(otro: true) : null,
            ),
            chico,
          ],
          Boton(
            key: const Key('guardar-articulo'),
            texto: _nuevo ? 'Guardar y terminar' : 'Guardar el cambio',
            icono: Icons.check,
            tipo: _nuevo ? TipoBoton.tonal : TipoBoton.primario,
            alPulsar: lleno ? null : () => _guardar(otro: false),
          ),
        ],
      ),
    );
  }
}
