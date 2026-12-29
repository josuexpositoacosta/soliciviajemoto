import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';

/// «Domicilio» y qué se lleva: «Paquete · una caja».
class EtiquetasDomicilio extends StatelessWidget {
  const new(this.domicilio, {super.key});

  final Domicilio domicilio;

  @override
  Widget build(BuildContext context) {
    final d = domicilio;
    final tamano = d.tamano;
    return Wrap(
      key: const Key('etiquetas-domicilio'),
      spacing: Medidas.s,
      runSpacing: Medidas.s,
      children: [
        const Etiqueta(
          texto: 'Domicilio',
          dibujo: DibujoPropio(IconoPropio.recoger),
          tono: Tono.primario,
        ),
        Etiqueta(
          texto: tamano.isEmpty
              ? d.tipo
              : '${d.tipo} · ${tamano[0].toLowerCase()}${tamano.substring(1)}',
          icono: iconoDeClave(d.icono),
          tono: Tono.neutro,
        ),
      ],
    );
  }
}

/// Antes de ofertar: quién le paga el envío, cuánto cobra al entregar y qué hace con ese dinero.
class CuentasDomicilio extends StatelessWidget {
  const new(this.domicilio, {super.key});

  final Domicilio domicilio;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final cobro = domicilio.cobro;
    final cuanto = cobro == null
        ? 'nada'
        : importeTexto(cobro.toDouble(), 'CUP');
    final raya = Divider(height: 1, thickness: 1, color: p.borde);
    return Tarjeta(
      key: const Key('cuentas-domicilio'),
      color: p.superficieAlta,
      relleno: const EdgeInsets.symmetric(
        horizontal: Medidas.m,
        vertical: Medidas.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Cuenta(
            switch (domicilio.paga) {
              PagaEnvio.manda => 'Ganas por llevarlo. Lo paga quien manda',
              PagaEnvio.recibe => 'Ganas por llevarlo. Lo paga quien recibe',
            },
            'tu precio',
          ),
          raya,
          _Cuenta('Le cobras a quien recibe', cuanto),
          if (cobro != null) ...[
            raya,
            _Cuenta('Se los llevas a quien manda', cuanto),
          ],
        ],
      ),
    );
  }
}

class _Cuenta extends StatelessWidget {
  const new(this.que, this.cuanto);

  final String que;
  final String cuanto;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: Medidas.s),
      // Con la letra grande la cifra baja a su renglón.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Medidas.sm,
        children: [
          Text(
            que,
            style: TextStyle(
              fontSize: Letra.pequeno,
              color: Paleta.de(context).tenue,
            ),
          ),
          Text(
            cuanto,
            style: const TextStyle(
              fontSize: Letra.cuerpo,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    ),
  );
}
