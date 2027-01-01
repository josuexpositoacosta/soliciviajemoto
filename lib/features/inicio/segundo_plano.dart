import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que puede hacer falta para seguir trabajando con la app cerrada.
enum AjusteFondo { bateria, inicio }

const _canal = MethodChannel('soliciviajemoto/telefono');

/// Marcas que cierran apps por su cuenta, además de la batería de Android.
const _conInicio = {
  'xiaomi',
  'samsung',
  'huawei',
  'honor',
  'oppo',
  'realme',
  'vivo',
  'infinix',
  'tecno',
};

class Fondo {
  const new({
    required this.marca,
    required this.abribles,
    required this.faltan,
    required this.ahoraNo,
  });

  final String marca;

  /// Los que tiene sentido abrir en este teléfono.
  final List<AjusteFondo> abribles;

  /// Los que no se sabe que estén puestos.
  final List<AjusteFondo> faltan;
  final bool ahoraNo;

  bool get avisar => !ahoraNo && faltan.isNotEmpty;

  /// La batería solo se puede comprobar fuera de Xiaomi; el resto, nunca.
  bool preguntaSiActivo(AjusteFondo a) =>
      a == AjusteFondo.inicio || marca == 'xiaomi';

  String frase(AjusteFondo a) => switch ((a, marca)) {
    (AjusteFondo.bateria, 'xiaomi') =>
      'En «Ahorro de batería», elige «Sin restricciones».',
    (AjusteFondo.bateria, _) =>
      'En batería, toca «Permitir» o elige «Sin restricciones».',
    (_, 'xiaomi') => 'Activa «Inicio automático» para esta app.',
    (_, 'samsung') => 'Añade esta app a «Nunca suspender».',
    _ => 'En los ajustes de la app, busca «Inicio automático» o «Batería» y permítelo.',
  };

  String boton(AjusteFondo a) => switch ((a, marca)) {
    (AjusteFondo.bateria, _) => 'Batería sin restricciones',
    (_, 'xiaomi') => 'Inicio automático',
    (_, 'samsung') => 'Nunca suspender',
    _ => 'Ajustes de la app',
  };
}

CopiaLocal _copia(Ref ref) => ref.read(copiaLocalProvider);

Marca _activado(AjusteFondo a) => switch (a) {
  AjusteFondo.bateria => Marca.bateriaActivada,
  AjusteFondo.inicio => Marca.inicioActivado,
};

/// null: no se sabe (sin sesión o el teléfono no contesta) y no se enseña nada.
final fondoProvider = FutureProvider<Fondo?>((ref) async {
  final id = ref.watch(perfilProvider.select((p) => p.value?.id));
  if (id == null) return null;
  final Map<String, dynamic>? estado;
  try {
    estado = await _canal.invokeMapMethod<String, dynamic>('fondo');
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
  final marca = estado?['marca'];
  if (marca is! String) return null;
  final abribles = [
    if (estado!['sinLimite'] != true) AjusteFondo.bateria,
    if (_conInicio.contains(marca)) AjusteFondo.inicio,
  ];
  final copia = _copia(ref);
  return Fondo(
    marca: marca,
    abribles: abribles,
    faltan: [
      for (final a in abribles)
        if (!await copia.marcado(id, _activado(a))) a,
    ],
    ahoraNo: await copia.marcado(id, Marca.fondoAhoraNo),
  );
});

/// Abre la pantalla del ajuste o, si el teléfono no la tiene, los detalles de la app.
Future<void> abrirAjusteFondo(AjusteFondo a) async {
  try {
    await _canal.invokeMethod<bool>(
      a == AjusteFondo.bateria ? 'abrirBateria' : 'abrirInicio',
    );
  } on PlatformException {
    // Se queda la frase que dice qué buscar.
  }
}

/// En el panel, sin frenar nada: lo que falta, con un botón para cada ajuste.
class TarjetaFondo extends ConsumerWidget {
  const new(this.fondo, {super.key});

  final Fondo fondo;

  Future<void> _marcar(WidgetRef ref, Marca marca) async {
    final id = ref.read(perfilProvider).value?.id;
    if (id == null) return;
    await ref.read(copiaLocalProvider).marcar(id, marca, puesta: true);
    if (ref.context.mounted) ref.invalidate(fondoProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    return Tarjeta(
      key: const Key('tarjeta-fondo'),
      borde: p.borde,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Medidas.s,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Para seguir con la app cerrada',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          // De uno en uno: al resolver este sale el siguiente.
          for (final a in fondo.faltan.take(1)) ...[
            Text(fondo.frase(a), style: TextStyle(color: p.tenue)),
            Boton(
              key: Key('fondo-${a.name}'),
              texto: fondo.boton(a),
              icono: Icons.settings,
              tipo: TipoBoton.tonal,
              alto: Medidas.altoToque,
              alPulsar: () => abrirAjusteFondo(a).ignore(),
            ),
            if (fondo.preguntaSiActivo(a))
              Boton(
                key: Key('fondo-${a.name}-activado'),
                texto: 'Ya lo activé',
                icono: Icons.check,
                tipo: TipoBoton.tonal,
                alto: Medidas.altoToque,
                alPulsar: () => _marcar(ref, _activado(a)),
              ),
          ],
          Boton(
            key: const Key('fondo-ahora-no'),
            texto: 'Ahora no',
            tipo: TipoBoton.tonal,
            alto: Medidas.altoToque,
            alPulsar: () => _marcar(ref, Marca.fondoAhoraNo),
          ),
        ],
      ),
    );
  }
}
