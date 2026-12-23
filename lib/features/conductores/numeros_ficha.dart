import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Los números de una ficha, por su identificador. Se piden al abrirla y solo están en memoria, un rato: nunca se guardan en
/// el teléfono, porque su conductor puede ocultarlos cuando quiera.
final numerosFichaProvider = FutureProvider.autoDispose
    .family<NumerosFicha, String>((ref, ficha) async {
      // Al salir de la cuenta se olvidan.
      ref.watch(usuarioConPerfilProvider);
      final numeros = await ref
          .read(conductoresRepositorioProvider)
          .numeros(ficha);
      if (ref.mounted) {
        final sigue = ref.keepAlive();
        final olvidar = Timer(const Duration(minutes: 10), sigue.close);
        ref.onDispose(olvidar.cancel);
      }
      return numeros;
    }, retry: (_, _) => null);

/// La tarifa tal como la lee el cliente.
class TarifaVista extends StatelessWidget {
  const new(this.tarifa, {super.key});

  final Tarifa tarifa;

  @override
  Widget build(BuildContext context) => Nota(
    key: const Key('tarifa-ficha'),
    texto:
        'Tarifa orientativa: ${tarifa.texto}. El precio final lo acuerdan ustedes.',
    icono: Icons.sell,
  );
}

/// Chapa y teléfono, con Llamar y SMS. La vista previa del conductor usa esta misma pieza, sin poder tocarla ([soloVer]).
class NumerosVista extends StatelessWidget {
  const new({
    required this.origen,
    super.key,
    this.telefono,
    this.chapa,
    this.tarifa,
    this.soloVer = false,
  });

  final String? telefono;
  final String? chapa;
  final Tarifa? tarifa;
  final Origen? origen;
  final bool soloVer;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (tarifa case final tarifa?) ...[
        TarifaVista(tarifa),
        if (chapa != null || telefono != null)
          const SizedBox(height: Medidas.sm),
      ],
      if (chapa case final chapa?)
        Align(alignment: Alignment.centerLeft, child: Chapa(chapa)),
      if (chapa != null && telefono != null) const SizedBox(height: Medidas.sm),
      if (telefono case final telefono?) ...[
        TelefonoEscrito(telefono),
        const SizedBox(height: Medidas.s),
        if (soloVer)
          ExcludeSemantics(
            child: IgnorePointer(
              child: Contacto(
                telefono: telefono,
                principal: false,
                origen: null,
              ),
            ),
          )
        else ...[
          Contacto(telefono: telefono, principal: false, origen: origen),
          const SizedBox(height: Medidas.s),
          const NotaToques(),
        ],
      ],
    ],
  );
}

/// Los números de la [ficha] que se acaba de abrir. No ocupa sitio si no enseña ninguno o aún no han llegado, salvo que se
/// pidieran con un toque ([pedidos]): entonces lo dice.
class NumerosDeFicha extends ConsumerWidget {
  const new({
    required this.ficha,
    super.key,
    this.conTelefono = true,
    this.pedidos = false,
    this.margen = EdgeInsets.zero,
  });

  final String ficha;

  /// false si su teléfono ya se enseña al lado, por estar en «Mis conductores».
  final bool conTelefono;
  final bool pedidos;

  /// Solo si hay algo que enseñar.
  final EdgeInsets margen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hijo = _contenido(ref);
    return hijo == null
        ? const SizedBox.shrink()
        : Padding(padding: margen, child: hijo);
  }

  Widget? _contenido(WidgetRef ref) {
    final valor = ref.watch(numerosFichaProvider(ficha));
    if (valor.isLoading) {
      return pedidos
          ? const Nota(texto: 'Un momento…', icono: Icons.hourglass_empty)
          : null;
    }
    if (valor.error case final error?) {
      final fallo = error is PedidoFallido ? error : null;
      return switch (fallo?.motivo) {
        MotivoFallo.yaNoSePuede => const Nota(
          key: Key('numeros-tope'),
          texto: 'Has abierto muchas fichas en una hora. Espera un rato para ver más teléfonos y chapas.',
          icono: Icons.hourglass_top,
        ),
        MotivoFallo.noValido => Nota(
          texto: fallo!.mensaje,
          icono: Icons.error,
          error: true,
        ),
        _ => EnlaceAccion(
          key: const Key('reintentar-numeros'),
          texto: fallo?.motivo == MotivoFallo.sinRed
              ? 'Sin conexión: volver a buscar su teléfono y su chapa'
              : 'Volver a buscar su teléfono y su chapa',
          icono: Icons.refresh,
          alPulsar: () => ref.invalidate(numerosFichaProvider(ficha)),
        ),
      };
    }
    final numeros = valor.value;
    final telefono = conTelefono ? numeros?.telefono : null;
    final chapa = numeros?.chapa;
    final tarifa = numeros?.tarifa;
    if (telefono == null && chapa == null && tarifa == null) {
      return pedidos
          ? Nota(
              key: const Key('sin-numeros'),
              texto: conTelefono
                  ? 'No enseña su teléfono ni su chapa.'
                  : 'No enseña su chapa.',
              icono: Icons.visibility_off,
            )
          : null;
    }
    return NumerosVista(
      key: const Key('numeros-ficha'),
      telefono: telefono,
      chapa: chapa,
      tarifa: tarifa,
      origen: Origen.ficha(ficha),
    );
  }
}
