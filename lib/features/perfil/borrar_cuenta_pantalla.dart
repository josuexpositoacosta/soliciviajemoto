import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/borrar_cuenta.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// «Borrar mi cuenta»: qué se pierde, qué se queda y una segunda pregunta. Abajo está quedarse; borrar va dentro, al final.
class BorrarCuentaPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<BorrarCuentaPantalla> createState() => _BorrarCuentaState();
}

class _BorrarCuentaState extends ConsumerState<BorrarCuentaPantalla> {
  bool _borrando = false;

  /// Lo que dijo el servidor que hay que terminar antes, y si no fue eso, por qué no se pudo.
  Impide? _impide;
  String? _fallo;

  /// Tiene un pago sin mandar o sin confirmar: si borra, esos días no se le pueden dar.
  bool get _pagoSinConfirmar {
    final guardado = ref.watch(pagoGuardadoProvider);
    return guardado.pendientes.isNotEmpty ||
        guardado.enRevision ||
        (ref.watch(licenciaProvider).value?.esperando ?? false);
  }

  Future<void> _borrar({required bool conPago}) async {
    final si = await confirmar(
      context,
      titulo: conPago ? 'Tienes un pago sin confirmar' : '¿Borrar tu cuenta?',
      detalle: conPago
          ? 'Si borras la cuenta ahora, no podremos darte los días de ese pago.'
          : 'Se borra ahora mismo y no se puede recuperar.',
      si: conPago ? 'Borrar de todas formas' : 'Sí, borrar mi cuenta',
      no: conPago ? 'Esperar a confirmarlo' : 'No, quedarme',
      icono: Icons.delete_forever,
      noPrimero: true,
    );
    final usuario = ref.read(perfilProvider).value?.id;
    if (!si || !mounted || usuario == null) return;
    setState(() {
      _borrando = true;
      _impide = null;
      _fallo = null;
    });
    final avisos = ScaffoldMessenger.of(context);
    final pago = ref.read(pagoGuardadoProvider.notifier);
    final perfil = ref.read(perfilProvider.notifier);
    try {
      await ref.read(servidorBorrarCuentaProvider)();
    } on Object catch (e) {
      // Del teléfono no se quita nada hasta que el servidor diga que sí.
      if (!mounted) return;
      setState(() {
        _borrando = false;
        _impide = impideDe(e);
        _fallo = switch (Fallo.de(e)) {
          _ when _impide != null => null,
          Fallo.red => 'Sin conexión: no sabemos si se borró. En este teléfono sigue todo. Prueba otra vez con internet.',
          final otro => 'Tu cuenta no se borró. ${otro.mensaje}',
        };
      });
      return;
    }
    final delPago = await pago.borrarCuenta();
    final todo = await perfil.olvidarCuenta(usuario) && delPago;
    avisos.showSnackBar(
      SnackBar(
        content: Text(
          todo ? 'Tu cuenta está borrada.' : 'Tu cuenta está borrada. En este teléfono quedó algo: borra los datos de la app en los ajustes de Android.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final conductor = ref.watch(
      perfilProvider.select((p) => p.value?.rol == Rol.conductor),
    );
    final impide = _impide ?? ref.watch(enMarchaProvider);
    final abierto = ref.watch(
      pedidoEnCursoProvider.select((p) => p.value?.abierta ?? false),
    );
    final conPago = _pagoSinConfirmar;
    final titulos = Theme.of(context).textTheme.titleMedium;
    return PopScope(
      canPop: !_borrando,
      child: PantallaConPie(
        cabecera: const Cabecera(
          titulo: 'Borrar mi cuenta',
          accion: BotonAyuda(guia: guiaBorrarCuenta, vidrio: false),
        ),
        cuerpo: [
          const Text(
            'Se borra al momento y no se puede recuperar.',
            style: TextStyle(fontSize: Letra.cuerpo),
          ),
          const SizedBox(height: Medidas.m),
          Column(
            key: const Key('que-se-borra'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(header: true, child: Text('Se borra', style: titulos)),
              for (final (icono, texto) in [
                (Icons.person, 'Tu nombre, tu correo, tu teléfono y tu foto'),
                if (conductor) ...const [
                  (Icons.two_wheeler, 'Tu ficha, tu transporte y tu nivel'),
                  (Icons.event_busy, 'Los días que te queden de tu plan'),
                ] else
                  (Icons.bookmark, 'Tus lugares y tus conductores guardados'),
                (Icons.route, 'Tus pedidos y tus viajes'),
                (Icons.storefront, 'Tu negocio y lo que vendes, si tienes'),
                (Icons.smartphone, 'Todo lo guardado en este teléfono'),
                if (abierto)
                  (Icons.cancel, 'El pedido que tienes abierto: se cancela'),
              ]) ...[
                const SizedBox(height: Medidas.s),
                Nota(texto: texto, icono: icono),
              ],
            ],
          ),
          const SizedBox(height: Medidas.m),
          Column(
            key: const Key('que-se-queda'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text('Se queda, sin tu nombre', style: titulos),
              ),
              for (final (icono, texto) in [
                if (conductor) ...const [
                  (
                    Icons.payments,
                    'Los pagos que hiciste: importe, fecha y número de la transferencia',
                  ),
                  (Icons.hail, 'Los viajes que hicieron contigo tus clientes'),
                  (
                    Icons.lock,
                    'Una marca cifrada de que ya tuviste tus días gratis: si vuelves, no empiezan otra vez',
                  ),
                ] else
                  (
                    Icons.payments,
                    'Si fuiste conductor: lo que pagaste y una marca cifrada de que ya tuviste tus días gratis',
                  ),
              ]) ...[
                const SizedBox(height: Medidas.s),
                Nota(texto: texto, icono: icono),
              ],
            ],
          ),
          const SizedBox(height: Medidas.l),
          if (impide != null) ...[
            Semantics(
              liveRegion: true,
              child: Nota(
                key: const Key('borrar-en-marcha'),
                texto: impide.que.texto,
                icono: Icons.info,
                tono: TonoNota.aviso,
              ),
            ),
            if (impide.que.boton case final boton?) ...[
              const SizedBox(height: Medidas.sm),
              Boton(
                key: const Key('ir-a-lo-que-hay'),
                texto: boton,
                tipo: TipoBoton.tonal,
                alPulsar: () => context.push(impide.ruta).ignore(),
              ),
            ],
          ] else if (conPago)
            const Nota(
              key: Key('borrar-con-pago'),
              texto: 'Tienes un pago sin confirmar. Si borras la cuenta antes, no podremos darte esos días.',
              icono: Icons.payments,
              tono: TonoNota.aviso,
            ),
          if (_fallo case final fallo?) ...[
            const SizedBox(height: Medidas.sm),
            Semantics(
              liveRegion: true,
              child: Nota(
                key: const Key('borrar-fallo'),
                texto: fallo,
                icono: Icons.error,
                tono: TonoNota.error,
              ),
            ),
          ],
          // Con algo en marcha que vio el teléfono no se ofrece; si lo dijo el servidor, se puede volver a probar.
          if (impide == null || _impide != null) ...[
            const SizedBox(height: Medidas.sm),
            Boton(
              key: const Key('borrar-cuenta'),
              texto: 'Borrar mi cuenta',
              icono: Icons.delete_forever,
              tipo: TipoBoton.peligro,
              cargando: _borrando,
              alPulsar: () => _borrar(conPago: conPago),
            ),
          ],
        ],
        pie: [
          Boton(
            key: const Key('quedarme'),
            texto: 'Quedarme',
            alPulsar: _borrando ? null : () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}
