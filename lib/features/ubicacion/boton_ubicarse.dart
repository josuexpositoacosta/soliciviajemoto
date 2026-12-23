import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// Volver a «Tú», sobre cualquier mapa. Mientras el GPS busca lleva un anillo girando, haya red o no; con la posición, el
/// icono es otro.
class BotonUbicarse extends ConsumerWidget {
  const new({
    required this.alPulsar,
    required this.ubicado,
    super.key,
    this.buscando,
    this.sinGps = false,
    this.descripcion = 'Centrar en mi ubicación',
  });

  final VoidCallback alPulsar;

  /// Se sabe dónde está por el GPS.
  final bool ubicado;

  /// null = lo que diga [busquedaGpsProvider].
  final bool? buscando;

  /// El GPS no va y nadie lo está buscando.
  final bool sinGps;
  final String descripcion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ocupada = ref.watch(busquedaGpsProvider.select((b) => b.ocupada));
    final buscando = this.buscando ?? ocupada;
    return ConAnillo(
      girando: buscando,
      child: BotonRedondo(
        icono: buscando
            ? Icons.location_searching
            : ubicado
            ? Icons.my_location
            : sinGps
            ? Icons.location_disabled
            : Icons.location_searching,
        descripcion: buscando
            ? 'Buscando tu ubicación'
            : ubicado
            ? descripcion
            : 'Buscar mi ubicación',
        tono: TonoRedondo.vidrio,
        alPulsar: alPulsar,
      ),
    );
  }
}

/// Un botón redondo con el anillo de carga por el borde. Va en su propia capa: al girar no se repinta el mapa de debajo.
class ConAnillo extends StatelessWidget {
  const new({required this.girando, required this.child, super.key});

  final bool girando;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      if (girando)
        const Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(child: _Anillo(key: Key('anillo-buscando'))),
          ),
        ),
    ],
  );
}

class _Anillo extends StatefulWidget {
  const new({super.key});

  @override
  State<_Anillo> createState() => _AnilloState();
}

class _AnilloState extends State<_Anillo> with SingleTickerProviderStateMixin {
  late final _vuelta = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _vuelta.stop();
    } else if (!_vuelta.isAnimating) {
      unawaited(_vuelta.repeat());
    }
  }

  @override
  void dispose() {
    _vuelta.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _Arco(_vuelta, Paleta.de(context).primarioTexto));
}

class _Arco extends CustomPainter {
  new(this.vuelta, this.color) : super(repaint: vuelta);

  final Animation<double> vuelta;
  final Color color;

  static const _grueso = 3.5;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawArc(
    (Offset.zero & size).deflate(_grueso / 2),
    2 * math.pi * vuelta.value - math.pi / 2,
    1.5 * math.pi,
    false,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _grueso
      ..strokeCap = StrokeCap.round,
  );

  @override
  bool shouldRepaint(_Arco anterior) => color != anterior.color;
}

/// Lo que dice el botón al tocarlo mientras busca: una línea y, si la hay, otra salida.
void explicarBusqueda(
  BuildContext context,
  EstadoBusqueda busqueda, {
  ({String texto, VoidCallback alPulsar})? accion,
}) => avisarGps(context, textoBusqueda(busqueda), accion: accion);

String textoBusqueda(EstadoBusqueda busqueda) => busqueda.conSatelites == false
    ? 'Aquí no llega señal de satélites: sal al aire libre.'
    : 'Buscando tu ubicación. Al aire libre llega antes.';

///
/// [hoja]: lo que ocupa abajo la del mapa.
void avisarGps(
  BuildContext context,
  String texto, {
  ({String texto, VoidCallback alPulsar})? accion,
  ({String texto, VoidCallback alPulsar})? otra,
  Duration dura = const Duration(seconds: 4),
  double? hoja,
}) {
  final avisos = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  avisos.showSnackBar(
    SnackBar(
      duration: dura,
      // Por encima de la hoja, sin tapar el botón de ubicarse; o del botón principal: quien acaba de decir dónde está quiere
      // pedir ya.
      margin: MediaQuery.sizeOf(context).height < 500
          ? const EdgeInsets.all(Medidas.s)
          : hoja == null
          ? const EdgeInsets.fromLTRB(
              Medidas.m,
              0,
              Medidas.m,
              Medidas.altoControl + Medidas.l,
            )
          : EdgeInsets.fromLTRB(
              Medidas.m,
              0,
              Medidas.m + Medidas.altoToque + Medidas.s,
              hoja + Medidas.s,
            ),
      // Con la letra grande, la acción de Flutter se sale por el lado: aquí parte en dos renglones.
      content: accion == null
          ? Text(texto)
          : Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Medidas.m,
              children: [
                Text(texto),
                for (final (clave, a) in [
                  ('accion-aviso', accion),
                  if (otra != null) ('otra-accion-aviso', otra),
                ])
                  TextButton(
                    key: Key(clave),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, Medidas.altoToque),
                    ),
                    onPressed: () {
                      avisos.hideCurrentSnackBar();
                      a.alPulsar();
                    },
                    child: Text(a.texto),
                  ),
              ],
            ),
    ),
  );
}

/// Al abrir una pantalla con su botón más arriba: el aviso de la de antes lo taparía.
void quitarAvisoAnterior(BuildContext context) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (context.mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
  });
}

/// Por qué no hay GPS, con el botón que lleva a arreglarlo si se arregla fuera de la app.
void avisarSinGps(BuildContext context, WidgetRef ref, GpsNoDisponible error) {
  final gps = ref.read(gpsProvider);
  avisarGps(
    context,
    error.mensaje,
    accion: error.ajustes == AjustesGps.ninguno
        ? null
        : (
            texto: error.textoArreglo,
            alPulsar: () => unawaited(gps.abrirAjustes(error.ajustes)),
          ),
  );
}
