import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/volver_a_comprobar.dart';
import 'package:soliciviajemoto/features/pago/boton_pagar.dart';
import 'package:soliciviajemoto/features/pago/mis_pagos_pantalla.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show EnlaceAccion;
import 'package:soliciviajemoto/features/uso/mi_uso.dart';

/// «Mi plan» del conductor, desde el perfil: si es gratis o hasta cuándo hay para pagar, y lo que se le cuenta. Cuando
/// queda en pausa, el router abre `LicenciaPantalla`.
class MiLicenciaPantalla extends ConsumerWidget {
  const new({super.key});

  static void abrir(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const MiLicenciaPantalla()))
      .ignore();

  static const titulo = 'Mi plan';

  /// Lo de la fila del perfil.
  static String enUnaLinea(Licencia? l, DateTime ahora) {
    if (l == null) return 'Sin comprobar todavía';
    if (l.porAclarar) return 'Hay que aclarar tu pago';
    if (l.esperando) return 'Estamos revisando tu pago';
    final cobro = l.cobroDesde;
    final antes = l.pagarAntes;
    if (antes != null) {
      final fecha = fechaLargaTexto(antes, ahora);
      return cobro != null && ahora.isBefore(cobro)
          ? 'Gratis hasta el $fecha'
          : 'Paga antes del $fecha';
    }
    return l.tipo == TipoLicencia.suscripcion ? 'Al día' : 'Gratis por ahora';
  }

  /// Título y explicación.
  static (String, String) textos(Licencia? l, DateTime ahora) {
    if (l == null) {
      return (
        'Aún no pudimos comprobar tu plan',
        'Activa los datos o el Wi-Fi y toca «Volver a comprobar».',
      );
    }
    if (l.porAclarar) {
      return (
        'Hay que aclarar tu pago',
        'Tienes los días que te quedan. Míralo antes de que se acaben, para no quedar en pausa.',
      );
    }
    if (l.esperando) {
      return (
        'Estamos revisando tu pago',
        'Sigue trabajando mientras tanto. No pagues otra vez.',
      );
    }
    final cobro = l.cobroDesde;
    final antes = l.pagarAntes;
    if (cobro != null && ahora.isBefore(cobro)) {
      final empieza = 'El ${fechaLargaTexto(cobro, ahora)} se empieza a pagar.';
      return (
        'Es gratis por ahora',
        antes == null
            ? empieza
            : '$empieza Sigues gratis hasta el ${fechaLargaTexto(antes, ahora)}.',
      );
    }
    if (antes != null) {
      return (
        switch (l.dias) {
          <= 0 => 'Toca pagar tu plan',
          1 => 'Te queda 1 día',
          final n => 'Te quedan $n días',
        },
        'Paga antes del ${fechaLargaTexto(antes, ahora)} para no quedar en pausa. Tus datos siguen ahí.',
      );
    }
    return l.tipo == TipoLicencia.suscripcion
        ? (
            'Tu plan está al día',
            'Cuando toque renovarlo te avisaremos aquí con tiempo.',
          )
        : (
            'Es gratis por ahora',
            'No tienes que pagar nada. Cuando toque, te avisaremos aquí con tiempo.',
          );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(licenciaProvider).value;
    final hayPagos = ref.watch(
      pagoGuardadoProvider.select((g) => g.hayPagos),
    );
    final (grande, detalle) = textos(l, ref.read(relojProvider)());
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: titulo,
        accion: BotonAyuda(guia: guiaPlan, vidrio: false),
      ),
      cuerpo: [
        MensajeCentrado(
          icono: Icons.schedule,
          tono: Tono.primario,
          titulo: grande,
          claveTitulo: const Key('titulo-plan'),
          detalle: detalle,
        ),
        // Mientras es gratis no hay nada que pagar.
        if (l != null &&
            (l.esperando ||
                l.pagarAntes != null ||
                l.cobroDesde != null ||
                l.tipo == TipoLicencia.suscripcion)) ...[
          const BotonPagar(),
          const SizedBox(height: 16),
        ],
        // Solo a quien ya pagó o avisó alguna vez.
        if ((l?.esperando ?? false) ||
            l?.tipo == TipoLicencia.suscripcion ||
            hayPagos) ...[
          EnlaceAccion(
            key: const Key('mis-pagos'),
            texto: MisPagosPantalla.titulo,
            icono: Icons.receipt_long,
            alPulsar: () => MisPagosPantalla.abrir(context),
          ),
          const SizedBox(height: 8),
        ],
        const MiUsoVista(),
      ],
      pie: const [
        VolverAComprobar(
          tipo: TipoBoton.tonal,
          siBien: 'Comprobado ahora mismo.',
        ),
      ],
    );
  }
}
