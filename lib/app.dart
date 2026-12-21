import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/router/router.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

/// Raíz de la app: tema (oscuro o claro según el teléfono) y navegación.
class SoliciViajeMotoApp extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'SoliciViajeMoto',
      debugShowCheckedModeBanner: false,
      theme: Tema.claro,
      darkTheme: Tema.oscuro,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
