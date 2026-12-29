import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que contesta `mi_uso()`: lo que se le cuenta al conductor en su mes. Sin decir quién llamó.
class MiUso {
  const new({
    required this.desde,
    required this.hasta,
    required this.cuenta,
    required this.dias,
    this.minimo,
  });

  factory desde(Map<String, dynamic> f) => MiUso(
    desde: DateTime.parse(f['desde'] as String),
    hasta: DateTime.parse(f['hasta'] as String),
    cuenta: (f['cuenta'] as num).toInt(),
    minimo: (f['minimo'] as num?)?.toInt(),
    dias: [
      for (final d in (f['dias'] as List?) ?? const [])
        (
          dia: diaDeCuba((d as Map)['dia'] as String),
          viajes: (d['viajes'] as num).toInt(),
          llamadas: (d['llamadas'] as num).toInt(),
        ),
    ],
  );

  final DateTime desde;
  final DateTime hasta;
  final int cuenta;

  /// Lo que hay que juntar para que toque pagar; null mientras no se cobra.
  final int? minimo;
  final List<({DateTime dia, int viajes, int llamadas})> dias;
}

/// Solo se pide con «Mi plan» delante.
final miUsoProvider = FutureProvider.autoDispose<MiUso>((ref) {
  ref.watch(usuarioConPerfilProvider);
  return ref.read(licenciaRepositorioProvider).miUso();
}, retry: (_, _) => null);

/// La cuenta del conductor, dentro de «Mi plan».
class MiUsoVista extends ConsumerWidget {
  const new({super.key});

  static String _delDia(int viajes, int llamadas) => [
    if (viajes > 0) viajesTexto(viajes),
    if (llamadas > 0)
      llamadas == 1 ? '1 llamada o SMS' : '$llamadas llamadas o SMS',
  ].join(' y ');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(miUsoProvider);
    final uso = valor.value;
    if (uso == null) {
      return valor.hasError
          ? EnlaceAccion(
              key: const Key('reintentar-mi-uso'),
              texto: 'No se pudo consultar lo que se te cuenta. Reintentar',
              icono: Icons.refresh,
              alPulsar: () => ref.invalidate(miUsoProvider),
            )
          : const Nota(
              texto: 'Mirando lo que se te cuenta…',
              icono: Icons.hourglass_empty,
            );
    }
    final p = Paleta.de(context);
    final ahora = ref.read(relojProvider)();
    final minimo = uso.minimo;
    const cuerpo = TextStyle(fontSize: Letra.cuerpo);
    return Tarjeta(
      key: const Key('mi-uso'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const EtiquetaGrupo('Lo que se te cuenta'),
          const SizedBox(height: Medidas.xs),
          Text(
            minimo == null
                ? 'Llevas ${uso.cuenta}'
                : 'Llevas ${uso.cuenta} de $minimo',
            style: Letra.titular(Letra.titulo, color: p.primarioTexto),
          ),
          Text(
            'Del ${fechaLargaTexto(uso.desde, ahora)} al ${fechaLargaTexto(uso.hasta, ahora)}.'
            '${minimo == null ? '' : ' Si no llegas a $minimo, no pagas: sigues gratis otro mes.'}',
            style: cuerpo,
          ),
          for (final d in uso.dias) ...[
            const SizedBox(height: Medidas.xs),
            Text(
              '${fechaLargaTexto(d.dia, ahora)}: ${_delDia(d.viajes, d.llamadas)}',
              style: const TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: Medidas.sm),
          Text(
            'Cuentan todos los viajes acordados y, de las veces que un mismo cliente toca «Llamar» o «SMS», una cada 30 '
            'días. No se sabe lo que se habla ni si contestas.',
            style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
          ),
        ],
      ),
    );
  }
}
