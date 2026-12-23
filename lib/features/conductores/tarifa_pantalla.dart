import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/numeros_ficha.dart';
import 'package:soliciviajemoto/features/conductores/visibilidad.dart';
import 'package:soliciviajemoto/features/conductores/visibilidad_vista.dart';
import 'package:soliciviajemoto/features/pedidos/hoja_moneda.dart';
import 'package:soliciviajemoto/features/pedidos/memoria_oferta.dart';
import 'package:soliciviajemoto/features/pedidos/ofertar_pantalla.dart'
    show leerPrecio;
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// La tarifa orientativa del conductor: importe, moneda y si es por viaje o por km, con lo que verá el cliente.
class TarifaPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  static void abrir(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const TarifaPantalla()))
          .ignore();

  @override
  ConsumerState<TarifaPantalla> createState() => _TarifaPantallaState();
}

class _TarifaPantallaState extends ConsumerState<TarifaPantalla> {
  late final Tarifa? _antes = ref.read(visibilidadProvider).permisos?.tarifa;
  late final _importe = TextEditingController(
    text: switch (_antes?.importe) {
      null => '',
      final n when n == n.roundToDouble() => '${n.round()}',
      final n => n.toStringAsFixed(2).replaceAll('.', ','),
    },
  );
  late String _moneda = _antes?.moneda ?? 'CUP';
  late bool _porKm = _antes?.porKm ?? false;
  bool _tocada = false;

  /// true: se está quitando; false: guardando; null: nada.
  bool? _quitando;
  PedidoFallido? _fallo;

  @override
  void initState() {
    super.initState();
    if (_antes == null) unawaited(_recordar());
  }

  /// La moneda de su última oferta.
  Future<void> _recordar() async {
    final m = await ref.read(memoriaOfertaProvider).leer();
    if (mounted && !_tocada) setState(() => _moneda = m.moneda);
  }

  @override
  void dispose() {
    _importe.dispose();
    super.dispose();
  }

  void _cambio(VoidCallback que) => setState(() {
    _tocada = true;
    _fallo = null;
    que();
  });

  Future<void> _cambiarMoneda() async {
    final moneda = await elegirMoneda(context, _moneda);
    if (moneda == null || !mounted) return;
    _cambio(() => _moneda = moneda);
  }

  Future<void> _guardar(Tarifa? tarifa) async {
    if (_quitando != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _quitando = tarifa == null;
      _fallo = null;
    });
    try {
      await ref.read(visibilidadProvider.notifier).ponerTarifa(tarifa);
      if (mounted) Navigator.of(context).pop();
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    } finally {
      if (mounted) setState(() => _quitando = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final permisos = ref.watch(visibilidadProvider).permisos;
    final importe = leerPrecio(_importe.text);
    final nueva = importe == null
        ? null
        : Tarifa(importe: importe, moneda: _moneda, porKm: _porKm);
    final puesta = permisos?.tarifa;
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: 'Tarifa orientativa',
        accion: BotonAyuda(guia: guiaTarifa, vidrio: false),
      ),
      cuerpo: [
        Text(
          'Una referencia para quien mire tu ficha. El precio de cada viaje lo sigues poniendo en la oferta.',
          style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
        ),
        const SizedBox(height: Medidas.m),
        Campo(
          claveCampo: const Key('campo-tarifa'),
          etiqueta: 'Importe',
          controlador: _importe,
          icono: Icons.payments,
          pista: '250',
          teclado: const TextInputType.numberWithOptions(decimal: true),
          error: _importe.text.isNotEmpty && importe == null
              ? 'Escribe un importe entre 0,01 y 10 000 000.'
              : null,
          alCambiar: (_) => _cambio(() {}),
        ),
        const SizedBox(height: Medidas.s),
        Align(
          alignment: Alignment.centerLeft,
          child: ChipOpcion(
            key: const Key('moneda-tarifa'),
            texto: _moneda,
            descripcion: 'Moneda: $_moneda. Cambiar',
            seleccionado: false,
            alPulsar: _cambiarMoneda,
          ),
        ),
        const SizedBox(height: Medidas.sm),
        Segmentado<bool>(
          key: const Key('forma-tarifa'),
          valor: _porKm,
          opciones: const [
            (valor: false, texto: 'Por viaje', icono: null),
            (valor: true, texto: 'Por km', icono: null),
          ],
          alCambiar: (si) => _cambio(() => _porKm = si),
        ),
        const SizedBox(height: Medidas.m),
        const EtiquetaGrupo('Así la ve el cliente'),
        const SizedBox(height: Medidas.s),
        if (nueva == null)
          Text(
            'Escribe el importe para verla.',
            style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
          )
        else if (!(permisos?.verTarifa ?? true))
          const Nota(
            key: Key('tarifa-oculta'),
            texto: 'La tienes oculta: el cliente no la ve.',
            icono: Icons.visibility_off,
          )
        else
          TarifaVista(nueva),
        if (!(permisos?.ficha ?? false)) ...[
          const SizedBox(height: Medidas.s),
          const Nota(
            key: Key('tarifa-sin-ficha'),
            texto: 'Tu ficha pública está apagada: hasta que la actives no la ve nadie.',
            icono: Icons.info,
          ),
        ],
        const SizedBox(height: Medidas.sm),
        const InterruptorTarifa(),
      ],
      pie: [
        if (_fallo case final fallo?) ...[
          Nota(
            key: const Key('fallo-tarifa'),
            texto: fallo.mensaje,
            icono: fallo.motivo == MotivoFallo.sinRed
                ? Icons.cloud_off
                : Icons.error,
            tono: TonoNota.error,
          ),
          const SizedBox(height: Medidas.s),
        ],
        Boton(
          key: const Key('guardar-tarifa'),
          texto: 'Guardar tarifa',
          icono: Icons.check,
          cargando: _quitando == false,
          alPulsar: nueva == null ? null : () => _guardar(nueva),
        ),
        if (puesta != null) ...[
          const SizedBox(height: Medidas.s),
          Boton(
            key: const Key('quitar-tarifa'),
            texto: 'Quitar tarifa',
            tipo: TipoBoton.tonal,
            alto: Medidas.altoToque,
            cargando: _quitando ?? false,
            alPulsar: () => _guardar(null),
          ),
        ],
      ],
    );
  }
}
