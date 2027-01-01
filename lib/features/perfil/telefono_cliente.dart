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

/// Lo que se guarda de lo que escribió, o null si no es un teléfono. De Cuba, móvil o fijo, de 6 a 8 cifras con el 53
/// o sin él; de fuera, con su «+».
String? telefonoEscrito(String escrito) {
  var t = escrito.replaceAll(RegExp(r'[\s\-().]'), '');
  if (t.startsWith('00')) t = '+${t.substring(2)}';
  if (t.length == 10 && t.startsWith('53')) t = '+$t';
  final sirve = t.startsWith('+53')
      ? RegExp(r'^\+53\d{6,8}$')
      : t.startsWith('+')
      ? RegExp(r'^\+\d{8,15}$')
      : RegExp(r'^\d{6,8}$');
  return sirve.hasMatch(t) ? t : null;
}

/// Con su primer pedido, una sola vez: la salte o no, después solo está en Perfil.
Future<void> pedirTelefonoUnaVez(BuildContext context, WidgetRef ref) async {
  final perfil = ref.read(perfilProvider).value;
  if (perfil == null || perfil.rol != Rol.cliente || perfil.telefono != null) {
    return;
  }
  final copia = ref.read(copiaLocalProvider);
  if (await copia.marcado(perfil.id, Marca.telefonoPreguntado)) return;
  await copia.marcar(perfil.id, Marca.telefonoPreguntado, puesta: true);
  if (context.mounted) await abrirHojaTelefono(context);
}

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
        () => _error = 'Revisa el número: un móvil de Cuba tiene 8 cifras.',
      );
      return;
    }
    unawaited(_guardar(telefono));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Para que tu conductor te llame si no te encuentra',
        style: TextStyle(fontSize: Letra.cuerpo),
      ),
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
          key: const Key('telefono-ahora-no'),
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
