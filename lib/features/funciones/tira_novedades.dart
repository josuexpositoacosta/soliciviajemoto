import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// Las novedades, encima de la barra inferior del inicio: una tira corta que no tapa el mapa; al tocarla, los textos
/// enteros (tres como mucho). Sin novedades, o con un viaje acordado, no ocupa nada.
class TiraNovedades extends ConsumerWidget {
  const new({super.key});

  static const _aLaVez = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todas = ref.watch(novedadesProvider);
    if (todas.isEmpty || (ref.watch(enViajeProvider) ?? false)) {
      return const SizedBox.shrink();
    }
    final ahora = todas.take(_aLaVez).toList();
    final p = Paleta.de(context);
    return Semantics(
      container: true,
      button: true,
      child: Material(
        color: p.superficieAlta,
        child: InkWell(
          key: const Key('novedades'),
          onTap: () => unawaited(_abrir(context, ref, ahora)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Medidas.altoToque),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Medidas.m,
                vertical: Medidas.s,
              ),
              child: Row(
                children: [
                  Icon(Icons.campaign, size: 20, color: p.primarioTexto),
                  const SizedBox(width: Medidas.s),
                  Expanded(
                    child: Text(
                      ahora.first.texto,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (ahora.length > 1) ...[
                    const SizedBox(width: Medidas.s),
                    Text(
                      '+${ahora.length - 1}',
                      style: TextStyle(
                        fontSize: Letra.pequeno,
                        fontWeight: FontWeight.w700,
                        color: p.tenue,
                      ),
                    ),
                  ],
                  Icon(Icons.chevron_right, color: p.tenue),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _abrir(
    BuildContext context,
    WidgetRef ref,
    List<Novedad> textos,
  ) async {
    final control = ref.read(novedadesProvider.notifier);
    final funciones = ref.read(funcionesProvider);
    // A dónde lleva cada tipo de novedad que tiene pantalla.
    final destinos = [
      if (funciones.niveles && textos.any((n) => n.tipo == 'niveles'))
        (
          'novedades-mi-nivel',
          'Ver mi nivel',
          Icons.workspace_premium,
          Rutas.miNivel,
        ),
      if (funciones.negocios && textos.any((n) => n.tipo == 'negocios'))
        (
          'novedades-mi-negocio',
          'Ver mi negocio',
          Icons.storefront,
          Rutas.miNegocio,
        ),
    ];
    String? ir;
    final leidas = await abrirHoja<bool>(
      context,
      titulo: 'Novedades',
      cuerpo: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Medidas.sm,
        children: [
          for (final n in textos)
            Text(n.texto, style: const TextStyle(fontSize: Letra.cuerpo)),
        ],
      ),
      pie: (context) => [
        for (final (clave, texto, icono, ruta) in destinos) ...[
          Boton(
            key: Key(clave),
            texto: texto,
            icono: icono,
            tipo: TipoBoton.tonal,
            alPulsar: () {
              ir = ruta;
              Navigator.of(context).pop(true);
            },
          ),
          const SizedBox(height: Medidas.s),
        ],
        Boton(
          key: const Key('novedades-entendido'),
          texto: 'Entendido',
          alPulsar: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    // Cerrada de otra forma, siguen ahí.
    if (ir case final ruta? when context.mounted) {
      context.push(ruta).ignore();
    }
    if (leidas ?? false) await control.vistas(textos);
  }
}
