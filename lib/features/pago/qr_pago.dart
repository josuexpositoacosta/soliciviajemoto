import 'package:flutter/material.dart';
import 'package:qr/qr.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';

/// Lo que lleva el QR: la tarjeta de quien cobra y su móvil a confirmar, sin el importe. null si no hay tarjeta.
///
/// Es el texto de los QR de transferencia de Transfermóvil, según varios programas públicos que los hacen y los leen. ETECSA
/// no lo documenta y falta probarlo con la app: por eso los datos van siempre también escritos.
String? textoQr(DatosCobro cobro) {
  final tarjeta = _cifras(cobro.tarjeta);
  if (tarjeta.isEmpty) return null;
  final telefono = _cifras(cobro.telefono);
  // Con el código del país son 10 cifras, y Transfermóvil usa las 8 de Cuba.
  final movil = telefono.length == 10 && telefono.startsWith('53')
      ? telefono.substring(2)
      : telefono;
  return 'TRANSFERMOVIL_ETECSA,TRANSFERENCIA,$tarjeta,$movil,';
}

String _cifras(String? texto) => texto?.replaceAll(RegExp('[^0-9]'), '') ?? '';

/// Un QR negro sobre blanco, también con el tema oscuro: si no, muchas cámaras no lo leen.
class QrPago extends StatefulWidget {
  const new(this.texto, {super.key});

  final String texto;

  @override
  State<QrPago> createState() => _QrPagoState();
}

class _QrPagoState extends State<QrPago> {
  late QrImage _imagen = _calcular();

  QrImage _calcular() =>
      QrImage(QrCode(payload: QrPayload.fromString(widget.texto)));

  @override
  void didUpdateWidget(QrPago antes) {
    super.didUpdateWidget(antes);
    if (antes.texto != widget.texto) _imagen = _calcular();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'Código QR con la tarjeta donde se paga',
    child: Center(
      child: Container(
        width: 232,
        height: 232,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(Medidas.radioS),
        ),
        child: CustomPaint(painter: PintorQr(_imagen)),
      ),
    ),
  );
}

class PintorQr extends CustomPainter {
  const new(this.imagen);

  final QrImage imagen;

  /// El borde blanco que pide la norma, en cuadros.
  static const borde = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final n = imagen.moduleCount;
    final lado = size.shortestSide / (n + 2 * borde);
    // Sin suavizar: entre cuadros quedarían rayas claras.
    final negro = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var fila = 0; fila < n; fila++) {
      for (var columna = 0; columna < n; columna++) {
        if (!imagen.isDark(fila, columna)) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            (columna + borde) * lado,
            (fila + borde) * lado,
            lado,
            lado,
          ),
          negro,
        );
      }
    }
  }

  @override
  bool shouldRepaint(PintorQr antes) => antes.imagen != imagen;
}
