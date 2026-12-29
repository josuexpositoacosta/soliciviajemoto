import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/pago/pagar_pantalla.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Antes de cualquier «Salir»: al hacerlo se borra lo que solo está en el teléfono (`CopiaLocal.borrar`). Un pago a medias no se
/// borra, pero nadie lo manda hasta que vuelva a entrar: con uno, se le dice y se le deja mandarlo antes.
Future<bool> confirmarSalir(BuildContext context, WidgetRef ref) async {
  if (!ref.read(pagoGuardadoProvider).cargado) {
    await ref.read(pagoGuardadoProvider.notifier).listo;
    if (!context.mounted) return false;
  }
  final guardado = ref.read(pagoGuardadoProvider);
  if (guardado.pendientes.isEmpty) {
    return await confirmar(
      context,
      titulo: '¿Salir de tu cuenta?',
      detalle: ref.read(perfilProvider).value?.rol == Rol.conductor
          ? 'Dejas de recibir solicitudes, y lo que solo está guardado en este teléfono se borra.'
          : 'Tu casa, tu trabajo y tus destinos solo están en este teléfono: al salir se borran y no se recuperan.',
      si: 'Salir',
      no: 'Quedarme',
    );
  }
  final que = await abrirHoja<_Que>(
    context,
    titulo: guardado.pendientes.any((f) => f.sinMandar)
        ? 'Tienes un pago sin mandar'
        : 'Tienes un pago a medias',
    cuerpo: (_, _) => const _SalirConPago(),
    pie: (_) => const [],
  );
  if (que == _Que.terminar && context.mounted) PagarPantalla.abrir(context);
  return que == _Que.salir;
}

enum _Que { salir, quedarse, terminar }

class _SalirConPago extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_SalirConPago> createState() => _SalirConPagoState();
}

class _SalirConPagoState extends ConsumerState<_SalirConPago> {
  bool _mandando = false;
  bool _noSalio = false;

  Future<void> _mandar() async {
    setState(() {
      _mandando = true;
      _noSalio = false;
    });
    await ref.read(pagoGuardadoProvider.notifier).enviarPendientes();
    if (!mounted) return;
    if (ref.read(pagoGuardadoProvider).pendientes.isEmpty) {
      Navigator.of(context).pop(_Que.salir);
      return;
    }
    setState(() {
      _mandando = false;
      _noSalio = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final guardado = ref.watch(pagoGuardadoProvider);
    final pendientes = guardado.pendientes;
    final porMandar = pendientes.any((f) => f.porMandar);
    final sinEscribir = pendientes.any(
      (f) => guardado.sinEscribir.contains(f.id),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          sinEscribir
              ? 'Tu teléfono está lleno y no se pudo guardar. Si sales ahora, se pierde de aquí.'
              : porMandar
              ? 'Si sales, se queda guardado en este teléfono. Se manda cuando vuelvas a entrar con tu cuenta.'
              : 'Si sales, se queda guardado en este teléfono. Lo terminas cuando vuelvas a entrar con tu cuenta.',
          key: const Key('salir-con-pago'),
          style: const TextStyle(fontSize: Letra.cuerpo),
        ),
        const SizedBox(height: Medidas.s),
        Text(
          ref.read(perfilProvider).value?.rol == Rol.conductor
              ? 'Dejas de recibir solicitudes, y lo demás que solo está en este teléfono se borra.'
              : 'Tu casa, tu trabajo y tus destinos solo están en este teléfono: al salir se borran.',
          style: TextStyle(
            fontSize: Letra.cuerpo,
            color: Paleta.de(context).tenue,
          ),
        ),
        const SizedBox(height: Medidas.sm),
        if (_noSalio) ...[
          Semantics(
            liveRegion: true,
            child: const Nota(
              key: Key('salir-no-salio'),
              texto: 'No se pudo mandar. Prueba con internet, o sal y se manda otro día.',
              icono: Icons.cloud_off,
              tono: TonoNota.aviso,
            ),
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (porMandar)
          Boton(
            key: const Key('mandar-y-salir'),
            texto: 'Mandarlo y salir',
            icono: Icons.send,
            cargando: _mandando,
            alPulsar: _mandar,
          )
        else
          Boton(
            key: const Key('terminar-pago'),
            texto: 'Terminar mi pago',
            icono: Icons.payments,
            alPulsar: () => Navigator.of(context).pop(_Que.terminar),
          ),
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('confirmar-no'),
          texto: 'Quedarme',
          tipo: TipoBoton.tonal,
          alPulsar: () => Navigator.of(context).pop(_Que.quedarse),
        ),
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('confirmar-si'),
          texto: 'Salir de todas formas',
          icono: Icons.logout,
          tipo: TipoBoton.peligro,
          alPulsar: () => Navigator.of(context).pop(_Que.salir),
        ),
      ],
    );
  }
}
