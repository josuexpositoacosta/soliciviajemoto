import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';

/// Lo que le llega a quien recibe. Con tildes caben 70 letras en un SMS: más se paga doble.
String textoCodigo(String codigo) =>
    'Te llevan un domicilio. Código $codigo: dilo solo al recibirlo.';

/// WhatsApp quiere el número con el país; los de Cuba se escriben sin él.
String numeroConPais(String telefono) {
  final cifras = telefono.replaceAll(RegExp('[^0-9]'), '');
  return cifras.length == 8 ? '53$cifras' : cifras;
}

/// «Código para Marta», con «Mandar el código». La app no manda nada: abre los mensajes o WhatsApp con el texto escrito.
class CodigoDomicilio extends ConsumerWidget {
  const new({required this.domicilio, required this.codigo, super.key});

  final Domicilio domicilio;
  final String codigo;

  Future<void> _mandar(BuildContext context, WidgetRef ref) async {
    final texto = textoCodigo(codigo);
    final telefono = domicilio.telefono;
    if (telefono == null) {
      await abrirFuera(
        context,
        ref.read(telefonoProvider).compartir(texto),
        siNo: 'No se pudo abrir el menú de compartir.',
      );
      return;
    }
    final porSms = await abrirHoja<bool>(
      context,
      titulo: 'Mandar el código',
      cuerpo: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Tarjeta(
            color: Paleta.de(context).superficieAlta,
            child: Text(
              texto,
              key: const Key('texto-codigo'),
              style: const TextStyle(fontSize: Letra.cuerpo),
            ),
          ),
          const SizedBox(height: Medidas.sm),
          const Nota(
            texto: 'Se abre ya escrito. Lo mandas tú.',
            icono: Icons.touch_app,
          ),
        ],
      ),
      pie: (context) => [
        Boton(
          key: const Key('codigo-sms'),
          texto: 'Por SMS',
          icono: Icons.sms,
          alPulsar: () => Navigator.of(context).pop(true),
        ),
        Boton(
          key: const Key('codigo-whatsapp'),
          texto: 'Por WhatsApp',
          icono: Icons.chat,
          tipo: TipoBoton.tonal,
          alPulsar: () => Navigator.of(context).pop(false),
        ),
      ],
    );
    if (porSms == null || !context.mounted) return;
    await abrirFuera(
      context,
      porSms
          ? ref.read(telefonoProvider).sms(telefono, texto)
          : ref
                .read(telefonoPagoProvider)
                .whatsapp(numeroConPais(telefono), texto),
      siNo: porSms
          ? 'No se pudieron abrir los mensajes.'
          : 'No encontramos WhatsApp en este teléfono. Prueba por SMS.',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final cifras = codigo.split('').join(' ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tarjeta(
          color: p.superficieAlta,
          child: Column(
            children: [
              Text(
                'Código para ${primerNombre(domicilio.recibe ?? 'quien recibe')}',
                style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
              ),
              Text(
                cifras,
                key: const Key('codigo-domicilio'),
                style: Letra.titular(Letra.display, color: p.primarioTexto),
              ),
              const Text(
                'Que lo diga solo al recibir el paquete.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: Letra.pequeno),
              ),
            ],
          ),
        ),
        const SizedBox(height: Medidas.sm),
        Boton(
          key: const Key('mandar-codigo'),
          texto: 'Mandar el código',
          inicio: const DibujoPropio(IconoPropio.codigo, lado: 22),
          alPulsar: () => _mandar(context, ref),
        ),
      ],
    );
  }
}
