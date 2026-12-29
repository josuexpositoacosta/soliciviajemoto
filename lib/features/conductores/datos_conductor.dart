import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/niveles/insignia.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// Un conductor como lo ven los clientes: nombre, transporte, marca, color y si está disponible. Su teléfono y su chapa, si
/// los enseña, van aparte y solo al abrir su ficha (`NumerosVista`). La vista previa usa las mismas dos piezas.
class DatosConductor extends StatelessWidget {
  const new({
    required this.nombre,
    super.key,
    this.tipo,
    this.marca,
    this.color,
    this.disponible,
    this.alFinal,
    this.nivel,
  });

  final String nombre;
  final TipoTransporte? tipo;
  final String? marca;
  final String? color;

  /// null = no se sabe, y no se dice nada.
  final bool? disponible;

  /// Botón a la derecha del nombre («Más opciones»).
  final Widget? alFinal;

  /// Su insignia, si la enseña.
  final String? nivel;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final transporte = [?tipo?.nombre, ?marca, ?color?.toLowerCase()];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Avatar(iniciales: inicialesDe(nombre)),
        const SizedBox(width: Medidas.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(nombre, style: Theme.of(context).textTheme.titleMedium),
              if (nivel case final nivel?) InsigniaNivel(nivel),
              if (transporte.isNotEmpty) ...[
                const SizedBox(height: Medidas.xxs),
                Text.rich(
                  TextSpan(
                    children: [
                      if (tipo case final tipo?)
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(
                            padding: const EdgeInsets.only(right: Medidas.xs),
                            child: ExcludeSemantics(
                              child: Icon(tipo.icono, size: 18, color: p.tenue),
                            ),
                          ),
                        ),
                      TextSpan(text: transporte.join(' · ')),
                    ],
                  ),
                  style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
                ),
              ],
              if (disponible case final disponible?) ...[
                const SizedBox(height: Medidas.s),
                if (disponible)
                  const Etiqueta(
                    texto: 'Disponible ahora',
                    icono: Icons.check_circle,
                  )
                else
                  const Etiqueta(
                    texto: 'No disponible ahora',
                    icono: Icons.do_not_disturb_on,
                    tono: Tono.neutro,
                  ),
              ],
            ],
          ),
        ),
        if (alFinal case final alFinal?) ...[
          const SizedBox(width: Medidas.s),
          alFinal,
        ],
      ],
    );
  }
}
