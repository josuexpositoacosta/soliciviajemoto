import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';

/// Lo que falta: «4 min · 900 m · 7:25». Sin camino, «900 m · en línea recta», sin minutos ni hora. Al avanzar solo se
/// repinta ella.
class FilaCamino extends ConsumerWidget {
  const new(
    this.resumen, {
    super.key,
    this.alLlegar = 'estás en la recogida',
    this.sinCamino,
  });

  final ValueListenable<ResumenCamino?> resumen;

  /// Lo que sigue a «Aquí».
  final String alLlegar;

  /// Lo que se dice si no se sabe dónde está. Sin ello, no ocupa sitio.
  final String? sinCamino;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    return ValueListenableBuilder(
      valueListenable: resumen,
      builder: (context, r, _) {
        final (grande, detalle, lector) = _textos(
          r,
          (hora) => horaTexto(
            hora,
            de24: MediaQuery.alwaysUse24HourFormatOf(context),
          ),
          ref.read(relojProvider)(),
        );
        if (grande == null && detalle == null) return const SizedBox.shrink();
        return Semantics(
          key: const Key('fila-camino'),
          container: true,
          label: lector,
          excludeSemantics: true,
          child: Wrap(
            spacing: Medidas.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (grande != null)
                Text(
                  grande,
                  key: const Key('camino-grande'),
                  style: Letra.titular(Letra.titulo, color: p.primarioTexto),
                ),
              if (detalle != null)
                Text(
                  detalle,
                  key: const Key('camino-detalle'),
                  style: TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w600,
                    color: p.tenue,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  (String?, String?, String?) _textos(
    ResumenCamino? r,
    String Function(DateTime) hora,
    DateTime ahora,
  ) {
    if (r == null) return (null, sinCamino, sinCamino);
    final metros = metrosTexto(r.metros);
    if (r.llegado) return ('Aquí', alLlegar, 'Aquí: $alLlegar');
    if (r.porCalles) {
      final llega = hora(ahora.add(Duration(minutes: r.minutos)));
      return (
        '${r.minutos} min',
        '$metros · ${horaEntera(llega)}',
        '${unosMinutos(r.minutos)}, $metros. Llegada sobre las $llega',
      );
    }
    final como = r.gpsMalo
        ? 'en línea recta · ubicación imprecisa'
        : r.base == BaseCamino.buscando
        ? 'buscando el camino…'
        : 'en línea recta';
    return (metros, como, '$metros, $como');
  }
}
