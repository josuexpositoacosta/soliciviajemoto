/// El teléfono de un cliente. Solo lo lee el conductor que elija (`datos_de_viaje`); el de un conductor va en «Tu transporte».
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que se guarda de lo que escribió, o null si no es un teléfono. De Cuba, 8 cifras con el 53 o sin él: un fijo sin el
/// código de su provincia no se puede llamar desde un móvil. De fuera, con su «+».
String? telefonoEscrito(String escrito) {
  var t = escrito.replaceAll(RegExp(r'[\s\-().]'), '');
  if (t.startsWith('00')) t = '+${t.substring(2)}';
  if (t.length == 10 && t.startsWith('53')) t = '+$t';
  final sirve = t.startsWith('+53')
      ? RegExp(r'^\+53\d{8}$')
      : t.startsWith('+')
      ? RegExp(r'^\+\d{8,15}$')
      : RegExp(r'^\d{8}$');
  return sirve.hasMatch(t) ? t : null;
}

/// Cliente sin teléfono al que aún no se le ha oído «Ahora no».
final _sinTelefonoProvider = FutureProvider.autoDispose<bool>((ref) async {
  final id = ref.watch(
    perfilProvider.select(
      (p) => switch (p.value) {
        Perfil(:final id, rol: Rol.cliente, telefono: null) => id,
        _ => null,
      },
    ),
  );
  return id != null &&
      !await ref.read(copiaLocalProvider).marcado(id, Marca.telefonoPreguntado);
});

/// Con el pedido ya mandado, debajo de lo que se espera: no tapa nada. Sigue ahí hasta que lo ponga o diga que no; después
/// solo está en Perfil.
class PideTelefono extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(_sinTelefonoProvider).value != true) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: Medidas.m),
      child: Tarjeta(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Medidas.s,
          children: [
            const Text(_paraQue, style: TextStyle(fontSize: Letra.cuerpo)),
            Boton(
              key: const Key('poner-telefono'),
              texto: 'Poner mi teléfono',
              icono: Icons.call,
              tipo: TipoBoton.tonal,
              alto: Medidas.altoToque,
              alPulsar: () => abrirHojaTelefono(context).ignore(),
            ),
            Boton(
              key: const Key('telefono-ahora-no'),
              texto: 'Ahora no',
              tipo: TipoBoton.tonal,
              alto: Medidas.altoToque,
              alPulsar: () async {
                final id = ref.read(perfilProvider).value?.id;
                if (id == null) return;
                await ref
                    .read(copiaLocalProvider)
                    .marcar(id, Marca.telefonoPreguntado, puesta: true);
                if (context.mounted) ref.invalidate(_sinTelefonoProvider);
              },
            ),
          ],
        ),
      ),
    );
  }
}

const _paraQue = 'Para que tu conductor te llame si no te encuentra';

Future<void> abrirHojaTelefono(BuildContext context) => abrirHoja<void>(
  context,
  titulo: 'Tu teléfono',
  cuerpo: (_, _) => const _Telefono(),
  pie: (_) => const [],
);

class _Telefono extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_Telefono> createState() => _TelefonoState();
}

class _TelefonoState extends ConsumerState<_Telefono> {
  late final String? _antes = ref.read(perfilProvider).value?.telefono;
  late final _campo = TextEditingController(text: _antes);
  bool _guardando = false;
  String? _error;

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  Future<void> _guardar(String? telefono) async {
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await ref.read(perfilProvider.notifier).guardarTelefono(telefono);
      if (mounted) Navigator.of(context).pop();
    } on RegistroFallido catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = e.mensaje;
      });
    }
  }

  void _comprobar() {
    if (_guardando) return;
    final telefono = telefonoEscrito(_campo.text);
    if (telefono == null) {
      setState(
        () => _error = 'Son 8 cifras. Si es fijo, con el código de la provincia.',
      );
      return;
    }
    unawaited(_guardar(telefono));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(_paraQue, style: TextStyle(fontSize: Letra.cuerpo)),
      const SizedBox(height: Medidas.sm),
      Campo(
        claveCampo: const Key('campo-telefono-cliente'),
        etiqueta: 'Teléfono',
        controlador: _campo,
        icono: Icons.call,
        pista: '5 123 4567',
        teclado: TextInputType.phone,
        accion: TextInputAction.done,
        autorrelleno: const [AutofillHints.telephoneNumber],
        error: _error,
        alEnviar: _comprobar,
      ),
      const SizedBox(height: Medidas.sm),
      Boton(
        key: const Key('guardar-telefono'),
        texto: 'Guardar',
        cargando: _guardando,
        alPulsar: _comprobar,
      ),
      const SizedBox(height: Medidas.s),
      if (_antes == null)
        Boton(
          key: const Key('cerrar-telefono'),
          texto: 'Ahora no',
          tipo: TipoBoton.tonal,
          alPulsar: () => Navigator.of(context).pop(),
        )
      else
        Boton(
          key: const Key('quitar-telefono'),
          texto: 'Quitar mi teléfono',
          tipo: TipoBoton.tonal,
          alPulsar: _guardando ? null : () => _guardar(null),
        ),
    ],
  );
}
