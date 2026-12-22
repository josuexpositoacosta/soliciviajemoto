import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

/// «¿A dónde vas?»: parece un campo y al tocarlo se elige el destino.
class BarraBuscar extends StatelessWidget {
  const new({required this.alPulsar, super.key});

  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioControl);
    return Semantics(
      button: true,
      child: Material(
        color: p.superficieAlta,
        shape: RoundedRectangleBorder(
          borderRadius: radio,
          side: BorderSide(color: p.borde),
        ),
        child: InkWell(
          borderRadius: radio,
          onTap: alPulsar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Medidas.altoToque),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Medidas.m,
                vertical: Medidas.s,
              ),
              child: Row(
                children: [
                  Icon(Icons.search, color: p.primarioTexto),
                  const SizedBox(width: Medidas.sm),
                  Expanded(
                    child: Text(
                      '¿A dónde vas?',
                      style: Letra.titular(
                        Letra.subtitulo,
                        color: p.texto,
                        espaciado: 0,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
