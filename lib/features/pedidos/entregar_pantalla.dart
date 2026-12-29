import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/entregas.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';

/// Con quien recibe delante: cobrarle, pedirle el código y, si es, darle el paquete. Con la cuarta cifra se entrega solo.
/// Al quedar entregado se cierra: debajo ya están las cuentas.
class EntregarPantalla extends ConsumerStatefulWidget {
  const new({required this.viaje, super.key});

  final Viaje viaje;

  static Future<void> abrir(BuildContext context, Viaje viaje) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => EntregarPantalla(viaje: viaje)));

  @override
  ConsumerState<EntregarPantalla> createState() => _EntregarPantallaState();
}

class _EntregarPantallaState extends ConsumerState<EntregarPantalla> {
  static const _cifras = 4;

  String _codigo = '';

  /// El último no era. Se quita al escribir otro.
  bool _mal = false;

  /// Está diciendo por qué no hay código.
  bool _sin = false;
  MotivoSinCodigo? _motivo;
  bool _haciendo = false;
  PedidoFallido? _fallo;

  Viaje get _v => widget.viaje;
  String get _manda => primerNombre(_v.nombre);

  Future<void> _entregar({String? codigo, MotivoSinCodigo? motivo}) async {
    if (_haciendo) return;
    setState(() {
      _haciendo = true;
      _fallo = null;
    });
    try {
      final hecho = await ref
          .read(entregasProvider.notifier)
          .entregar(_v, codigo: codigo, motivo: motivo);
      if (!mounted) return;
      if (hecho) return Navigator.of(context).pop();
      setState(() => _mal = true);
    } on PedidoFallido catch (e) {
      if (!mounted) return;
      // Lo cuenta la pantalla de debajo.
      if (e.campo == 'cancelado') return Navigator.of(context).pop();
      setState(() {
        _fallo = e;
        _sin = false;
        _codigo = '';
      });
    } finally {
      if (mounted) setState(() => _haciendo = false);
    }
  }

  void _teclear(String cifra) {
    if (_haciendo || _codigo.length == _cifras) return;
    setState(() {
      _codigo += cifra;
      _fallo = null;
    });
    if (_codigo.length == _cifras) unawaited(_entregar(codigo: _codigo));
  }

  void _borrar() {
    if (_haciendo || _codigo.isEmpty) return;
    setState(() => _codigo = _codigo.substring(0, _codigo.length - 1));
  }

  void _otraVez() => setState(() {
    _mal = false;
    _codigo = '';
  });

  void _ponerSin() => setState(() {
    _sin = true;
    _fallo = null;
  });

  @override
  Widget build(BuildContext context) {
    final d =
        ref.watch(entregasProvider.select((e) => e[_v.id]?.domicilio)) ??
        _v.domicilio!;
    // Atrás desde los motivos vuelve al código.
    return PopScope(
      canPop: !_sin,
      onPopInvokedWithResult: (salio, _) {
        if (!salio && !_haciendo) setState(() => _sin = false);
      },
      child: _sin
          ? _sinCodigo()
          : d.quedan <= 0
          ? _tres()
          : _mal
          ? _noEra(d)
          : _pedir(d),
    );
  }

  Cabecera _cabecera(String titulo) => Cabecera(
    titulo: titulo,
    accion: const BotonAyuda(guia: guiaEntregar, vidrio: false),
  );

  Widget _titulo(String texto) => Semantics(
    header: true,
    child: Text(texto, style: Theme.of(context).textTheme.titleLarge),
  );

  Widget _pedir(Domicilio d) {
    final cobrar = queCobrar(_v);
    return PantallaConPie(
      cabecera: _cabecera('Entregar a ${d.aQuien}'),
      cuerpo: [
        if (_fallo case final fallo?) ...[
          ErrorViaje(falloTexto(fallo)),
          const SizedBox(height: Medidas.sm),
        ],
        KeyedSubtree(
          key: const Key('entregar-cobro'),
          child: _titulo(
            cobrar == null ? '1. No le cobres nada' : '1. Cóbrale $cobrar',
          ),
        ),
        if (desgloseCobro(_v) case final desglose?) ...[
          const SizedBox(height: Medidas.xs),
          Nota(texto: desglose, icono: Icons.payments),
        ],
        const SizedBox(height: Medidas.m),
        _titulo('2. Pídele el código'),
        const SizedBox(height: Medidas.sm),
        _Casillas(_codigo),
        const SizedBox(height: Medidas.sm),
        if (_haciendo)
          const _Comprobando()
        else
          const Nota(
            texto:
                'Son 4 cifras y se comprueban solas. Si es, dale el paquete. Sin internet se guarda y se comprueba después.',
            icono: Icons.info,
          ),
        if (d.sinCodigo) _enlaceSin(),
      ],
      pie: [_Teclado(alTeclear: _teclear, alBorrar: _borrar)],
    );
  }

  Widget _enlaceSin() => EnlaceAccion(
    key: const Key('sin-codigo'),
    texto: 'Entregar sin código',
    icono: Icons.key_off,
    alPulsar: _haciendo ? null : _ponerSin,
  );

  Widget _noEra(Domicilio d) => PantallaConPie(
    cabecera: _cabecera('Entregar a ${d.aQuien}'),
    cuerpo: [
      KeyedSubtree(
        key: const Key('codigo-mal'),
        child: Semantics(liveRegion: true, child: _titulo('Ese código no es')),
      ),
      const SizedBox(height: Medidas.sm),
      _Casillas(_codigo, mal: true),
      const SizedBox(height: Medidas.sm),
      Nota(
        key: const Key('quedan-intentos'),
        texto:
            '${d.quedan == 1 ? 'Te queda 1 intento' : 'Te quedan ${d.quedan} intentos'}. Pídeselo otra vez, o llama a '
            '$_manda: es quien mandó el paquete.',
        icono: Icons.info,
        tono: TonoNota.error,
      ),
      if (d.sinCodigo) _enlaceSin(),
    ],
    pie: [
      Boton(
        key: const Key('otro-codigo'),
        texto: 'Escribirlo otra vez',
        icono: Icons.refresh,
        alPulsar: _otraVez,
      ),
      ..._llamar(),
    ],
  );

  Widget _tres() => PantallaConPie(
    cabecera: _cabecera('Entregar a ${_v.domicilio!.aQuien}'),
    cuerpo: [
      if (_fallo case final fallo?) ...[
        ErrorViaje(falloTexto(fallo)),
        const SizedBox(height: Medidas.sm),
      ],
      KeyedSubtree(
        key: const Key('sin-intentos'),
        child: Semantics(
          liveRegion: true,
          child: _titulo('Ya no se puede probar más'),
        ),
      ),
      const SizedBox(height: Medidas.s),
      const Text(
        'Fueron 3 intentos. Puedes entregarlo sin código: nos dices por qué y queda por aclarar.',
        style: TextStyle(fontSize: Letra.cuerpo),
      ),
    ],
    pie: [
      Boton(
        key: const Key('sin-codigo'),
        texto: 'Entregar sin código',
        alPulsar: _ponerSin,
      ),
      ..._llamar(),
    ],
  );

  List<Widget> _llamar() => [
    if (_v.telefono case final telefono?) ...[
      const SizedBox(height: Medidas.s),
      Boton(
        key: const Key('llamar-manda'),
        texto: 'Llamar a $_manda',
        icono: Icons.call,
        tipo: TipoBoton.tonal,
        alPulsar: () => contactar(
          context,
          ref,
          Medio.llamada,
          telefono,
          origen: null,
        ),
      ),
    ],
  ];

  Widget _sinCodigo() => PantallaConPie(
    cabecera: _cabecera('Entregar sin código'),
    cuerpo: [
      _titulo('¿Por qué no hay código?'),
      const SizedBox(height: Medidas.s),
      OpcionMotivo(
        key: const Key('motivo-no-lo-tiene'),
        texto: 'Quien recibe no lo tiene',
        detalle: 'Se lo entregué igual',
        elegido: _motivo == MotivoSinCodigo.noLoTiene,
        alPulsar: () => _elegir(MotivoSinCodigo.noLoTiene),
      ),
      OpcionMotivo(
        key: const Key('motivo-otra-persona'),
        texto: 'Lo recibió otra persona',
        detalle: 'Familia o vecino',
        elegido: _motivo == MotivoSinCodigo.otraPersona,
        alPulsar: () => _elegir(MotivoSinCodigo.otraPersona),
      ),
      OpcionMotivo(
        key: const Key('motivo-no-contesta'),
        texto: 'No contesta quien lo manda',
        detalle: 'No pude pedírselo',
        elegido: _motivo == MotivoSinCodigo.noContesta,
        alPulsar: () => _elegir(MotivoSinCodigo.noContesta),
      ),
      const SizedBox(height: Medidas.sm),
      Nota(
        texto: '$_manda verá el motivo. Queda apuntado con la hora.',
        icono: Icons.info,
      ),
    ],
    pie: [
      Boton(
        key: const Key('confirmar-entrega'),
        texto: _haciendo ? 'Guardando…' : 'Confirmar la entrega',
        icono: Icons.check,
        cargando: _haciendo,
        alPulsar: _motivo == null || _haciendo
            ? null
            : () => _entregar(motivo: _motivo),
      ),
    ],
  );

  void _elegir(MotivoSinCodigo motivo) {
    if (!_haciendo) setState(() => _motivo = motivo);
  }
}

/// Una razón, de las que se elige una.
class OpcionMotivo extends StatelessWidget {
  const new({
    required this.texto,
    required this.detalle,
    required this.elegido,
    required this.alPulsar,
    super.key,
  });

  final String texto;
  final String detalle;
  final bool elegido;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: elegido,
        child: InkWell(
          borderRadius: BorderRadius.circular(Medidas.radioS),
          onTap: alPulsar,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Medidas.s),
            child: Row(
              children: [
                Icon(
                  elegido
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: elegido ? p.primarioTexto : p.tenue,
                ),
                const SizedBox(width: Medidas.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        texto,
                        style: const TextStyle(
                          fontSize: Letra.cuerpo,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: Medidas.xxs),
                      Text(
                        detalle,
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          color: p.tenue,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Comprobando extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Semantics(
    key: const Key('comprobando'),
    container: true,
    liveRegion: true,
    child: const Row(
      children: [
        SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
        SizedBox(width: Medidas.sm),
        Expanded(
          child: Text(
            'Comprobando el código…',
            style: TextStyle(
              fontSize: Letra.cuerpo,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Las 4 cifras, cada una en su casilla.
class _Casillas extends StatelessWidget {
  const new(this.codigo, {this.mal = false});

  final String codigo;
  final bool mal;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      key: const Key('casillas-codigo'),
      container: true,
      label: codigo.isEmpty
          ? 'Código, sin escribir'
          : 'Código: ${codigo.split('').join(' ')}',
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < _EntregarPantallaState._cifras; i++)
            Container(
              width: 56,
              height: 60,
              margin: const EdgeInsets.symmetric(horizontal: Medidas.xs),
              padding: const EdgeInsets.all(Medidas.xs),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: mal ? p.peligroSuave : p.superficieAlta,
                borderRadius: BorderRadius.circular(Medidas.radioControl),
                border: Border.all(
                  color: mal
                      ? p.peligro
                      : i == codigo.length
                      ? p.primarioTexto
                      : p.borde,
                  width: 2,
                ),
              ),
              child: i < codigo.length
                  ? FittedBox(
                      child: Text(
                        codigo[i],
                        style: Letra.titular(
                          Letra.titulo,
                          color: mal ? p.peligro : p.texto,
                        ),
                      ),
                    )
                  : null,
            ),
        ],
      ),
    );
  }
}

/// Las cifras, siempre a la vista: el teclado del teléfono taparía lo que hay que cobrar.
class _Teclado extends StatelessWidget {
  const new({required this.alTeclear, required this.alBorrar});

  final ValueChanged<String> alTeclear;
  final VoidCallback alBorrar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    Widget tecla(String c) => switch (c) {
      ' ' => const SizedBox.shrink(),
      _ => Semantics(
        button: true,
        label: c == '<' ? 'Borrar' : c,
        excludeSemantics: true,
        child: Material(
          color: c == '<' ? Colors.transparent : p.superficieAlta,
          borderRadius: BorderRadius.circular(Medidas.radioControl),
          child: InkWell(
            key: Key(c == '<' ? 'tecla-borrar' : 'tecla-$c'),
            borderRadius: BorderRadius.circular(Medidas.radioControl),
            onTap: c == '<' ? alBorrar : () => alTeclear(c),
            child: Center(
              child: c == '<'
                  ? Icon(Icons.backspace, color: p.texto)
                  : FittedBox(
                      child: Text(
                        c,
                        style: Letra.titular(Letra.titulo, color: p.texto),
                      ),
                    ),
            ),
          ),
        ),
      ),
    };
    return Column(
      key: const Key('teclado-codigo'),
      children: [
        for (final fila in const ['123', '456', '789', ' 0<'])
          Padding(
            padding: const EdgeInsets.only(top: Medidas.s),
            child: Row(
              children: [
                for (final c in fila.split(''))
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Medidas.xs,
                      ),
                      child: SizedBox(height: Medidas.altoToque, child: tecla(c)),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
