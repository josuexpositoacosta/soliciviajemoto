import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/invitar/invitar.dart';
import 'package:soliciviajemoto/features/invitar/invitar_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// «¿Te invitó alguien?». Con un código ya puesto, quién y qué falta. [enAlta]: justo al registrarse, y se puede saltar.
class PonerCodigoPantalla extends ConsumerStatefulWidget {
  const new({super.key, this.enAlta = false});

  final bool enAlta;

  @override
  ConsumerState<PonerCodigoPantalla> createState() => _PonerCodigoState();
}

class _PonerCodigoState extends ConsumerState<PonerCodigoPantalla> {
  final _codigo = TextEditingController();
  final _foco = FocusNode();
  bool _mandando = false;

  /// Lo que dijo el servidor del código escrito; se va al cambiarlo.
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await ref.read(invitarProvider.notifier).leido();
      if (!mounted) return;
      final pendiente = ref.read(invitarProvider).pendiente;
      if (pendiente == null || _codigo.text.isNotEmpty) return;
      setState(() {
        _codigo.text = pendiente.codigo;
        _error = pendiente.error;
      });
    });
  }

  @override
  void dispose() {
    _codigo.dispose();
    _foco.dispose();
    super.dispose();
  }

  Future<void> _usar() async {
    final codigo = _codigo.text.trim();
    if (codigo.isEmpty) {
      setState(() => _error = 'Escribe el código.');
      return;
    }
    setState(() {
      _mandando = true;
      _error = null;
    });
    final error = await ref.read(invitarProvider.notifier).poner(codigo);
    if (!mounted) return;
    setState(() {
      _mandando = false;
      _error = error;
    });
  }

  Future<void> _quitar(Invitacion mia) async {
    final hechos = (mia.viajes ?? 0) - (mia.faltan ?? mia.viajes ?? 0);
    final quien = mia.nombre ?? 'quien te invitó';
    final si = await confirmar(
      context,
      titulo: '¿Quitar este código?',
      detalle:
          '${hechos > 0 ? 'Se pierden los ${viajesTexto(hechos)} que llevas para $quien.' : 'Dejará de contarle a $quien.'} '
          'Si pones otro, empieza de cero, y puede que ya no estés a tiempo de ponerlo.',
      si: 'Quitar el código',
      no: 'Dejarlo',
    );
    if (!si || !mounted) return;
    final avisos = ScaffoldMessenger.of(context);
    final error = await ref.read(invitarProvider.notifier).quitar();
    if (!mounted) return;
    if (error != null) {
      avisos.showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    setState(() {
      _codigo.clear();
      _error = null;
    });
    // Sin nada que enseñar ni poder poner otro, se vuelve.
    if (ref.read(invitarProvider).datos?.ponerHasta == null) {
      await Navigator.of(context).maybePop();
    }
  }

  void _salir() => unawaited(Navigator.of(context).maybePop());

  @override
  Widget build(BuildContext context) {
    final ajustes = ref.watch(funcionesProvider.select((f) => f.referidos));
    final estado = ref.watch(invitarProvider);
    final mia = estado.meInvito;
    final cabecera = Cabecera(
      titulo: mia == null ? '¿Te invitó alguien?' : 'Invitar',
      accion: const BotonAyuda(guia: guiaPonerCodigo, vidrio: false),
    );
    if (ajustes == null && mia == null) {
      return PantallaConPie(
        cabecera: cabecera,
        cuerpo: const [MensajeCentrado(titulo: yaNoEsta, icono: Icons.block)],
        pie: const [],
      );
    }
    if (mia != null) return _puesto(context, cabecera, mia);
    final guardado =
        estado.pendiente != null && estado.pendiente!.error == null;
    return PantallaConPie(
      cabecera: cabecera,
      cuerpo: [
        if (guardado)
          const Nota(
            key: Key('codigo-guardado'),
            texto:
                'Código guardado. No hay internet: se manda solo cuando vuelva.',
            icono: Icons.cloud_off,
            tono: TonoNota.aviso,
          )
        else
          const Text(
            'Escribe su código y le cuenta a quien te invitó.',
            style: TextStyle(fontSize: Letra.cuerpo),
          ),
        const SizedBox(height: Medidas.m),
        Campo(
          key: const Key('campo-codigo'),
          claveCampo: const Key('texto-codigo-invitar'),
          etiqueta: 'Código',
          controlador: _codigo,
          foco: _foco,
          icono: Icons.card_giftcard,
          error: _error,
          mayusculas: TextCapitalization.characters,
          alEnviar: _usar,
          alCambiar: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        if (widget.enAlta && !guardado && (ajustes?.diasCodigo ?? 0) > 0) ...[
          const SizedBox(height: Medidas.sm),
          Nota(
            texto:
                '¿No lo tienes? Puedes ponerlo en los próximos ${ajustes!.diasCodigo} días en Perfil, «Invitar».',
            icono: Icons.schedule,
          ),
        ],
      ],
      pie: [
        if (guardado)
          Boton(
            key: const Key('seguir-sin-esperar'),
            texto: 'Seguir sin esperar',
            icono: Icons.arrow_forward,
            alPulsar: _salir,
          )
        else ...[
          Boton(
            key: const Key('boton-usar-codigo'),
            texto: _error == null ? 'Usar este código' : 'Corregir el código',
            icono: _error == null ? Icons.check : Icons.refresh,
            cargando: _mandando,
            // Con el error a la vista, este botón lleva al campo: lo escrito sigue.
            alPulsar: _error == null ? _usar : _foco.requestFocus,
          ),
          if (widget.enAlta) ...[
            const SizedBox(height: Medidas.sm),
            Boton(
              key: const Key('seguir-sin-codigo'),
              texto: 'Seguir sin código',
              tipo: TipoBoton.tonal,
              alPulsar: _salir,
            ),
          ],
        ],
      ],
    );
  }

  Widget _puesto(BuildContext context, Widget cabecera, Invitacion mia) {
    final ahora = ref.read(relojProvider)();
    final apuntado = mia.estado == 'apuntado';
    Widget cuenta(String etiqueta, String valor) => Padding(
      padding: const EdgeInsets.symmetric(vertical: Medidas.xs),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: Medidas.s,
        children: [
          Text(etiqueta, style: const TextStyle(fontSize: Letra.cuerpo)),
          Text(
            valor,
            style: const TextStyle(
              fontSize: Letra.cuerpo,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
    return PantallaConPie(
      cabecera: cabecera,
      cuerpo: [
        MensajeCentrado(
          titulo: mia.nombre == null
              ? 'Tu código'
              : 'Te invitó ${mia.nombre}',
          claveTitulo: const Key('quien-invito'),
          detalle: estadoMio(mia),
          icono: Icons.check_circle,
          tono: mia.estado == 'no_cuenta' ? Tono.neutro : Tono.exito,
        ),
        if (apuntado)
          Tarjeta(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if ((mia.viajes, mia.faltan) case (final int v, final int f))
                  cuenta('Viajes para que cuente', '${v - f} de $v'),
                if (mia.hasta case final hasta?)
                  cuenta('Hasta el día', fechaLargaTexto(hasta, ahora)),
              ],
            ),
          ),
        const SizedBox(height: Medidas.sm),
        const Nota(
          texto: 'A ti no te cuesta nada. Es para que quien te invitó gane días gratis.',
          icono: Icons.info,
        ),
        if (apuntado)
          EnlaceAccion(
            key: const Key('quitar-codigo'),
            texto: 'Quitar este código',
            icono: Icons.remove_circle,
            alPulsar: () => unawaited(_quitar(mia)),
          ),
      ],
      pie: [
        if (widget.enAlta)
          Boton(
            key: const Key('ver-solicitudes'),
            texto: 'Ver solicitudes',
            alPulsar: _salir,
          ),
      ],
    );
  }
}
