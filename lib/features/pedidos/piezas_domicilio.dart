import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// «Domicilio» y qué se lleva: «Paquete · una caja».
class EtiquetasDomicilio extends StatelessWidget {
  const new(this.domicilio, {super.key, this.conCobro = true});

  final Domicilio domicilio;

  /// Cuánto hay que cobrar al entregar, a la vista sin subir la hoja.
  final bool conCobro;

  @override
  Widget build(BuildContext context) {
    final d = domicilio;
    final envio = d.paga == PagaEnvio.recibe;
    final cobrar = switch (d.cobro) {
      final cobro? =>
        'Cobras ${importeTexto(cobro.toDouble(), 'CUP')}${envio ? ' + tu envío' : ''}',
      null => envio ? 'Cobras tu envío' : null,
    };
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
        if (conCobro && cobrar != null)
          Etiqueta(
            key: const Key('etiqueta-cobro'),
            texto: cobrar,
            icono: Icons.payments,
            tono: Tono.acento,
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
          Cuenta(
            switch (domicilio.paga) {
              PagaEnvio.manda => 'Ganas por llevarlo. Lo paga quien manda',
              PagaEnvio.recibe => 'Ganas por llevarlo. Lo paga quien recibe',
            },
            'tu precio',
          ),
          raya,
          Cuenta('Le cobras a quien recibe', cuanto),
          if (cobro != null) ...[
            raya,
            Cuenta('Se los llevas a quien manda', cuanto),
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
            final cobro? => Cuenta(
              'Le cobra a $nombre',
              importeTexto(cobro.toDouble(), 'CUP'),
              grande: true,
            ),
            null => Cuenta('Le cobra a $nombre', 'nada'),
          },
          raya,
          switch (domicilio.paga) {
            PagaEnvio.manda => const Cuenta('El envío lo pagas', 'tú'),
            PagaEnvio.recibe => Cuenta('El envío lo paga', nombre),
          },
          if (precio case final precio?) ...[
            raya,
            Cuenta('Precio del envío', precio),
          ],
        ],
      ),
    );
  }
}

/// Una línea de las cuentas: qué y cuánto.
class Cuenta extends StatelessWidget {
  const new(this.que, this.cuanto, {super.key, this.grande = false});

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

/// Las cuentas de después de entregar, separadas por rayas.
class TablaCuentas extends StatelessWidget {
  const new(this.cuentas, {super.key});

  final List<Cuenta> cuentas;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Tarjeta(
      color: p.superficieAlta,
      relleno: const EdgeInsets.symmetric(
        horizontal: Medidas.m,
        vertical: Medidas.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, c) in cuentas.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: p.borde),
            c,
          ],
        ],
      ),
    );
  }
}

/// Lo que el conductor le pide a quien recibe: el cobro y, si lo paga él, el envío. null: nada.
String? queCobrar(Viaje v) =>
    queCobrarDe(v.domicilio!, v.precio, v.moneda);

String? queCobrarDe(Domicilio d, double? precio, String? moneda) {
  final cobro = d.cobro?.toDouble();
  final paquete = cobro == null ? null : importeTexto(cobro, 'CUP');
  if (d.paga == PagaEnvio.manda) return paquete;
  if (precio == null) {
    return paquete == null ? 'el envío' : '$paquete y el envío';
  }
  if (cobro != null && moneda == 'CUP') {
    return importeTexto(cobro + precio, 'CUP');
  }
  final envio = importeTexto(precio, moneda);
  return paquete == null ? envio : '$paquete y $envio';
}

/// De qué es lo que se cobra, si hay más de una cosa o es solo el envío.
String? desgloseCobro(Viaje v) {
  final d = v.domicilio!;
  if (d.paga == PagaEnvio.manda) return null;
  final cobro = d.cobro;
  if (cobro == null) return 'Es lo que cuesta tu envío.';
  final paquete = importeTexto(cobro.toDouble(), 'CUP');
  return v.precio == null
      ? '$paquete son para quien lo manda. Acuerden tu envío.'
      : '$paquete son para quien lo manda y ${importeTexto(v.precio, v.moneda)} son tu envío.';
}

/// «Hoy, 4:12 p. m.».
String horaDelDia(BuildContext context, DateTime hora, DateTime ahora) {
  final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
  return '${pasadoTexto(hora, ahora)}, ${horaTexto(hora, de24: de24)}';
}

/// Para seguir una frase: «hoy, 4:12 p. m.».
String enMedio(String texto) =>
    '${texto.substring(0, 1).toLowerCase()}${texto.substring(1)}';

String capital(String texto) =>
    '${texto.substring(0, 1).toUpperCase()}${texto.substring(1)}';

/// El teléfono no dejó escribir lo último.
class NotaSinGuardar extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => const Nota(
    key: Key('sin-guardar'),
    texto: 'Tu teléfono no pudo guardarlo. No cierres la app hasta que haya internet.',
    icono: Icons.error,
    tono: TonoNota.error,
  );
}
