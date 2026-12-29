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
import 'package:soliciviajemoto/features/negocios/mi_negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio_hojas.dart'
    show elegirDia;
import 'package:soliciviajemoto/features/pedidos/formato.dart'
    show fechaLargaTexto;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

enum _Vuelve { manana, otroDia, noSabe }

/// NE4 · «Cerrar unos días»: cuándo vuelve a abrir. Ese día sale solo.
class CerrarNegocioPantalla extends ConsumerStatefulWidget {
  const new(this.negocio, {super.key});

  final String negocio;

  @override
  ConsumerState<CerrarNegocioPantalla> createState() =>
      _CerrarNegocioPantallaState();
}

class _CerrarNegocioPantallaState extends ConsumerState<CerrarNegocioPantalla> {
  _Vuelve _vuelve = _Vuelve.manana;
  DateTime? _dia;
  bool _cerrando = false;
  String? _error;

  DateTime get _ahora => ref.read(relojProvider)();

  DateTime get _manana => diaEnCuba(_ahora, 1);

  Future<void> _elegirDia() async {
    final desde = diaEnCuba(_ahora, 2);
    final dia = await elegirDia(
      context,
      titulo: '¿Qué día vuelves a abrir?',
      hoy: _ahora,
      desde: desde,
      hasta: diaEnCuba(_ahora, 365),
      puesto: _dia ?? desde,
    );
    if (dia == null || !mounted) return;
    setState(() {
      _dia = dia;
      _vuelve = _Vuelve.otroDia;
    });
  }

  Future<void> _cerrar() async {
    setState(() {
      _cerrando = true;
      _error = null;
    });
    try {
      await ref.read(misNegociosProvider.notifier).cerrar(
        widget.negocio,
        switch (_vuelve) {
          _Vuelve.manana => _manana,
          _Vuelve.otroDia => _dia,
          _Vuelve.noSabe => null,
        },
      );
      if (mounted) Navigator.of(context).pop();
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _cerrando = false;
        _error = falloNegocio(ref.read(funcionesProvider.notifier), e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dia = _dia;
    Widget opcion(
      _Vuelve cual,
      IconData icono,
      String titulo,
      String detalle,
      VoidCallback alPulsar,
    ) => Semantics(
      selected: _vuelve == cual,
      child: FilaAccion(
        key: Key('vuelve-${cual.name}'),
        icono: _vuelve == cual ? Icons.check : icono,
        tono: _vuelve == cual ? Tono.primario : Tono.neutro,
        titulo: titulo,
        detalle: detalle,
        flecha: false,
        alPulsar: alPulsar,
      ),
    );
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: 'Cerrar unos días',
        accion: BotonAyuda(guia: guiaCerrarNegocio, vidrio: false),
      ),
      enBarra: true,
      cuerpo: [
        Text(
          '¿Cuándo vuelves a abrir?',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: Medidas.sm),
        ListaFilas(
          key: const Key('cuando-abre'),
          filas: [
            opcion(
              _Vuelve.manana,
              Icons.today,
              'Mañana',
              fechaLargaTexto(_manana, _ahora),
              () => setState(() => _vuelve = _Vuelve.manana),
            ),
            opcion(
              _Vuelve.otroDia,
              Icons.event,
              'Otro día',
              dia == null
                  ? 'Toca para elegirlo'
                  : 'Elegido: ${fechaLargaTexto(dia, _ahora)}. Toca para cambiarlo',
              _elegirDia,
            ),
            opcion(
              _Vuelve.noSabe,
              Icons.help,
              'No lo sé todavía',
              'Lo abres tú cuando quieras',
              () => setState(() => _vuelve = _Vuelve.noSabe),
            ),
          ],
        ),
        const SizedBox(height: Medidas.sm),
        Nota(
          texto:
              '${_vuelve == _Vuelve.noSabe ? 'Mientras' : 'Hasta ese día'} no sales en la búsqueda. No se borra nada.',
          icono: Icons.info,
        ),
        if (_error case final error?) ...[
          const SizedBox(height: Medidas.sm),
          Nota(
            key: const Key('error-cerrar'),
            texto: 'No se cerró. $error',
            icono: Icons.error,
            tono: TonoNota.error,
          ),
        ],
      ],
      pie: [
        Boton(
          key: const Key('cerrar-negocio'),
          texto: switch (_vuelve) {
            _Vuelve.manana => 'Cerrar hasta mañana',
            _Vuelve.otroDia => 'Cerrar hasta el ${fechaLargaTexto(dia!, _ahora)}',
            _Vuelve.noSabe => 'Cerrar por ahora',
          },
          icono: Icons.pause_circle,
          cargando: _cerrando,
          alPulsar: _cerrar,
        ),
      ],
    );
  }
}
