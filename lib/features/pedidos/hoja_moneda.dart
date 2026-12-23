import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart' show Hoja;

/// Abre «¿En qué moneda?». Devuelve la elegida; null si se cerró sin elegir.
Future<String?> elegirMoneda(BuildContext context, String moneda) {
  FocusScope.of(context).unfocus();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => HojaMoneda(moneda: moneda),
  );
}

/// «¿En qué moneda?»: las de siempre u otra de tres letras. Devuelve la elegida; cerrarla deja la que había.
class HojaMoneda extends StatefulWidget {
  const new({required this.moneda});

  final String moneda;

  @override
  State<HojaMoneda> createState() => _HojaMonedaState();
}

class _HojaMonedaState extends State<HojaMoneda> {
  static const _monedas = ['CUP', 'USD', 'EUR', 'MLC'];

  late String _moneda = widget.moneda;
  late bool _otra = !_monedas.contains(widget.moneda);
  late final _escrita = TextEditingController(text: _otra ? widget.moneda : '');

  @override
  void dispose() {
    _escrita.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final moneda = _otra ? _escrita.text.trim().toUpperCase() : _moneda;
    final vale = RegExp(r'^[A-Z]{3}$').hasMatch(moneda);
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Hoja(
        separacion: Medidas.sm,
        children: [
          Semantics(
            header: true,
            child: Text(
              '¿En qué moneda?',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Wrap(
            spacing: Medidas.s,
            runSpacing: Medidas.s,
            children: [
              for (final m in _monedas)
                ChipOpcion(
                  key: Key('moneda-$m'),
                  texto: m,
                  seleccionado: !_otra && _moneda == m,
                  alPulsar: () => setState(() {
                    _otra = false;
                    _moneda = m;
                  }),
                ),
              ChipOpcion(
                key: const Key('moneda-otra'),
                texto: 'Otra',
                seleccionado: _otra,
                alPulsar: () => setState(() => _otra = true),
              ),
            ],
          ),
          if (_otra)
            Campo(
              claveCampo: const Key('campo-moneda'),
              etiqueta: 'Moneda (tres letras)',
              controlador: _escrita,
              icono: Icons.payments,
              pista: 'CAD',
              mayusculas: TextCapitalization.characters,
              error: _escrita.text.isNotEmpty && !vale
                  ? 'Son tres letras, por ejemplo CAD.'
                  : null,
              alCambiar: (_) => setState(() {}),
            ),
          Boton(
            key: const Key('moneda-lista'),
            texto: 'Listo',
            icono: Icons.check,
            alPulsar: vale ? () => Navigator.of(context).pop(moneda) : null,
          ),
          SizedBox(height: MediaQuery.paddingOf(context).bottom),
        ],
      ),
    );
  }
}
