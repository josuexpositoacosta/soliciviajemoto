import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';

/// «¿A dónde vas?», flotando sobre el mapa: parece un campo y al tocarlo se elige el destino. Dentro, a la derecha, el
/// avatar lleva al perfil.
class BarraBuscar extends StatelessWidget {
  const new({
    required this.alPulsar,
    required this.iniciales,
    required this.alAbrirPerfil,
    super.key,
  });

  final VoidCallback alPulsar;
  final String iniciales;
  final VoidCallback alAbrirPerfil;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioPildora);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radio,
        boxShadow: p.sombraElevada,
      ),
      child: Material(
        color: p.superficie,
        shape: RoundedRectangleBorder(
          borderRadius: radio,
          side: BorderSide(color: p.borde),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                child: InkWell(
                  key: const Key('buscar-inicio'),
                  onTap: alPulsar,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: Medidas.altoControl,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: Medidas.m),
                      child: Row(
                        children: [
                          Icon(Icons.search, color: p.tenue),
                          const SizedBox(width: Medidas.sm),
                          Expanded(
                            // Una sola línea: con la letra muy grande se ajusta en vez de tapar el mapa.
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '¿A dónde vas?',
                                style: Letra.titular(
                                  Letra.grande,
                                  color: p.texto,
                                  espaciado: 0,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Semantics(
              button: true,
              label: 'Tu perfil',
              child: InkWell(
                key: const Key('tu-perfil'),
                customBorder: const CircleBorder(),
                onTap: alAbrirPerfil,
                child: Padding(
                  padding: const EdgeInsets.all(Medidas.xs),
                  child: Avatar(iniciales: iniciales),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
