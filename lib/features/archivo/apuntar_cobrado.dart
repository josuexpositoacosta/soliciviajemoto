import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/archivo/archivo_viajes.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/hoja_moneda.dart';
import 'package:soliciviajemoto/features/pedidos/memoria_oferta.dart';
import 'package:soliciviajemoto/features/pedidos/ofertar_pantalla.dart'
    show leerPrecio;
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// Conductor, tras un viaje a acordar: lo que cobró, si quiere. Sin esto el viaje cuenta en «Mi día» pero no suma.
class ApuntarCobrado extends ConsumerStatefulWidget {
  const new({required this.solicitudId, super.key});

  final String solicitudId;

  @override
  ConsumerState<ApuntarCobrado> createState() => _ApuntarCobradoState();
}

class _ApuntarCobradoState extends ConsumerState<ApuntarCobrado>
    with AutomaticKeepAliveClientMixin {
  final _importe = TextEditingController();
  String _moneda = 'CUP';
  bool _tocada = false;
  bool _enviando = false;
  String? _apuntado;
  PedidoFallido? _fallo;

  /// Lo escrito no se pierde al desplazar la pantalla.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    unawaited(_recordar());
  }

  /// La moneda de su última oferta con precio.
  Future<void> _recordar() async {
    final m = await ref.read(memoriaOfertaProvider).leer();
    if (mounted && !_tocada) setState(() => _moneda = m.moneda);
  }

  @override
  void dispose() {
    _importe.dispose();
    super.dispose();
  }

  Future<void> _cambiarMoneda() async {
    final moneda = await elegirMoneda(context, _moneda);
    if (moneda == null || !mounted) return;
    setState(() {
      _tocada = true;
      _fallo = null;
      _moneda = moneda;
    });
  }

  Future<void> _guardar(double importe) async {
    if (_enviando) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _fallo = null;
    });
    final moneda = _moneda;
    try {
      await ref
          .read(archivoProvider.notifier)
          .apuntarCobrado(widget.solicitudId, importe, moneda);
      if (mounted) {
        setState(() => _apuntado = '${precioTexto(importe)} $moneda');
      }
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = Paleta.de(context);
    if (_apuntado case final apuntado?) {
      return Semantics(
        liveRegion: true,
        child: Nota(
          key: const Key('cobrado-apuntado'),
          texto: 'Apuntado: $apuntado. Ya suma en «Mi día».',
          icono: Icons.check_circle,
          tono: TonoNota.exito,
        ),
      );
    }
    final importe = leerPrecio(_importe.text);
    return Tarjeta(
      key: const Key('apuntar-cobrado'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text(
              '¿Cuánto cobraste?',
              style: TextStyle(
                fontSize: Letra.grande,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: Medidas.xxs),
          Text(
            'Opcional: solo lo ves tú y suma en «Mi día». Tienes 7 días.',
            style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
          ),
          const SizedBox(height: Medidas.sm),
          Campo(
            claveCampo: const Key('campo-cobrado'),
            etiqueta: 'Lo que cobraste',
            controlador: _importe,
            icono: Icons.payments,
            teclado: const TextInputType.numberWithOptions(decimal: true),
            error: _importe.text.isNotEmpty && importe == null
                ? 'Escribe un importe entre 0,01 y 10 000 000.'
                : null,
            alCambiar: (_) => setState(() {
              _tocada = true;
              _fallo = null;
            }),
          ),
          const SizedBox(height: Medidas.s),
          Align(
            alignment: Alignment.centerLeft,
            child: ChipOpcion(
              key: const Key('moneda-cobrado'),
              texto: _moneda,
              descripcion: 'Moneda: $_moneda. Cambiar',
              seleccionado: false,
              alPulsar: _cambiarMoneda,
            ),
          ),
          if (_fallo case final fallo?) ...[
            const SizedBox(height: Medidas.s),
            Nota(
              key: const Key('fallo-cobrado'),
              texto: fallo.mensaje,
              icono: fallo.motivo == MotivoFallo.sinRed
                  ? Icons.cloud_off
                  : Icons.error,
              tono: TonoNota.error,
            ),
          ],
          const SizedBox(height: Medidas.sm),
          Boton(
            key: const Key('guardar-cobrado'),
            texto: 'Guardar lo cobrado',
            icono: Icons.check,
            tipo: TipoBoton.tonal,
            alto: Medidas.altoToque,
            cargando: _enviando,
            alPulsar: importe == null ? null : () => _guardar(importe),
          ),
        ],
      ),
    );
  }
}
