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
          texto: d.resumen,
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

/// Lo mismo para quien lo manda: cuánto se le cobra a quien recibe y quién paga el envío.
class CuentasDeQuienManda extends StatelessWidget {
  const new(this.domicilio, {super.key, this.precio});

  final Domicilio domicilio;

  /// Lo que se dice del precio del envío, si aún no hay ofertas.
  final String? precio;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final nombre = domicilio.aQuien;
    final raya = Divider(height: 1, thickness: 1, color: p.borde);
    return Tarjeta(
      relleno: const EdgeInsets.symmetric(
        horizontal: Medidas.m,
        vertical: Medidas.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          switch (domicilio.cobro) {
            final cobro? => _Cuenta(
              'Le cobra a $nombre',
              importeTexto(cobro.toDouble(), 'CUP'),
              grande: true,
            ),
            null => _Cuenta('Le cobra a $nombre', 'nada'),
          },
          raya,
          switch (domicilio.paga) {
            PagaEnvio.manda => const _Cuenta('El envío lo pagas', 'tú'),
            PagaEnvio.recibe => _Cuenta('El envío lo paga', nombre),
          },
          if (precio case final precio?) ...[
            raya,
            _Cuenta('Precio del envío', precio),
          ],
        ],
      ),
    );
  }
}

class _Cuenta extends StatelessWidget {
  const new(this.que, this.cuanto, {this.grande = false});

  final String que;
  final String cuanto;
  final bool grande;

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
            style: grande
                ? Letra.titular(
                    Letra.titulo,
                    color: Paleta.de(context).primarioTexto,
                  )
                : const TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w700,
                  ),
          ),
        ],
      ),
    ),
  );
}
