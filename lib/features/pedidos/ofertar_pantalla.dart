import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/mapa/encuadre.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/memoria_oferta.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart';

const precioMaximo = 10000000.0;

/// El precio escrito («150», «1500,50»), o null si no vale.
double? leerPrecio(String texto) {
  final n = double.tryParse(texto.trim().replaceAll(',', '.'));
  if (n == null) return null;
  final redondo = (n * 100).round() / 100;
  return redondo > 0 && redondo <= precioMaximo ? redondo : null;
}

String _paraCampo(double precio) => precio == precio.roundToDouble()
    ? '${precio.round()}'
    : precio.toStringAsFixed(2).replaceAll('.', ',');

/// Tres precios a un toque alrededor de [base], de un salto redondo (más o menos la quinta parte).
List<double> preciosRapidos(double base) {
  final quinta = base / 5;
  if (quinta < 0.5) return const [];
  final decena = math.pow(10, (math.log(quinta) / math.ln10).floor());
  final salto = [
    for (final n in const [1, 2, 5, 10]) (n * decena).toDouble(),
  ].reduce((a, b) => (a - quinta).abs() <= (b - quinta).abs() ? a : b);
  return [base - salto, base, if (base + salto <= precioMaximo) base + salto];
}

/// P11 · Ofrecer precio, verlo enviado, cambiarlo o retirarlo.
class OfertarPantalla extends ConsumerStatefulWidget {
  const new({required this.solicitudId, super.key});

  final String solicitudId;

  @override
  ConsumerState<OfertarPantalla> createState() => _OfertarPantallaState();
}

class _OfertarPantallaState extends ConsumerState<OfertarPantalla> {
  static const _minutos = [3, 5, 10, 15, 20, 30];

  /// El botón principal del conductor: se toca en marcha y con guantes.
  static const _altoPrincipal = 64.0;

  /// Lo que se vio al entrar: la lista puede refrescarse por detrás.
  late SolicitudCercana? _solicitud = ref
      .read(conductorProvider)
      .solicitud(widget.solicitudId);
  final _precio = TextEditingController();
  String _moneda = 'CUP';
  List<double> _rapidos = const [];
  int? _llega;
  bool _enviando = false;
  bool _retirando = false;

  /// Ya escribió algo: lo recordado de otra vez no lo pisa.
  bool _tocada = false;

  /// Tiene una oferta enviada y quiere otro precio.
  bool _cambiando = false;
  PedidoFallido? _fallo;

  /// Se cerró antes de que llegara su oferta: lo que dijo el servidor.
  String? _cerrada;

  ConductorControl get _control => ref.read(conductorProvider.notifier);

  @override
  void initState() {
    super.initState();
    final s = _solicitud;
    if (s == null) return;
    final pendiente = _control.sinRespuesta(s.id);
    if (pendiente != null) {
      _poner(pendiente.precio, pendiente.moneda);
      _llega = pendiente.llegaMin;
    } else if (s.oferta case final oferta?) {
      _ponerOferta(oferta);
    } else {
      // Unos 20 km/h por ciudad.
      final estimado = (s.distancia / 333).ceil();
      _llega = s.hora != null
          ? null
          : _minutos.firstWhere(
              (m) => m >= estimado,
              orElse: () => _minutos.last,
            );
      unawaited(_recordar());
    }
  }

  Future<void> _recordar() async {
    final m = await ref.read(memoriaOfertaProvider).leer();
    // Lo que ya haya escrito manda.
    if (!mounted || _tocada) return;
    setState(() => _poner(m.precio, m.moneda));
  }

  void _poner(double? precio, String moneda) {
    _precio.text = precio == null ? '' : _paraCampo(precio);
    _moneda = moneda;
    _rapidos = precio == null ? const [] : preciosRapidos(precio);
  }

  void _ponerOferta(MiOferta oferta) {
    _poner(oferta.precio, oferta.moneda);
    _llega = oferta.llegaMin;
  }

  @override
  void dispose() {
    _precio.dispose();
    super.dispose();
  }

  void _escribir(double precio) => setState(() {
    _tocada = true;
    _fallo = null;
    _precio.text = precio == 0 ? '' : _paraCampo(precio);
  });

  void _sumar(int cuanto) => _escribir(
    ((leerPrecio(_precio.text) ?? 0) + cuanto)
        .clamp(0, precioMaximo)
        .toDouble(),
  );

  Future<void> _elegirMoneda() async {
    FocusScope.of(context).unfocus();
    final moneda = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HojaMoneda(moneda: _moneda),
    );
    if (moneda == null || !mounted) return;
    setState(() {
      _tocada = true;
      _fallo = null;
      _moneda = moneda;
    });
  }

  void _fallar(PedidoFallido e) {
    if (!mounted) return;
    HapticFeedback.lightImpact().ignore();
    setState(() => _fallo = e);
  }

  void _salir() => context.canPop() ? context.pop() : context.go(Rutas.inicio);

  Future<void> _enviar(double precio) async {
    if (_enviando || _retirando) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _fallo = null;
    });
    final memoria = ref.read(memoriaOfertaProvider);
    final moneda = _moneda;
    try {
      await _control.ofertar(
        widget.solicitudId,
        precio: precio,
        moneda: moneda,
        llegaMin: _llega,
      );
      unawaited(memoria.guardar(moneda, precio));
      if (!mounted) return;
      final s = ref.read(conductorProvider).solicitud(widget.solicitudId);
      // Sin la solicitud en la lista no se puede enseñar enviada, y dejar el formulario invitaría a mandar otra.
      if (s?.oferta == null) return _salir();
      setState(() {
        _solicitud = s;
        _cambiando = false;
      });
    } on PedidoFallido catch (e) {
      if (e.motivo == MotivoFallo.noExiste) _cerrada = e.mensaje;
      _fallar(e);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _retirar(MiOferta oferta) async {
    final si = await confirmar(
      context,
      titulo: '¿Retirar tu oferta?',
      detalle: 'El cliente dejará de verla. Puedes ofrecer otra después.',
      si: 'Retirar',
      no: 'Dejarla',
    );
    if (!si || !mounted || _enviando || _retirando) return;
    setState(() {
      _retirando = true;
      _fallo = null;
    });
    try {
      await _control.retirar(widget.solicitudId, oferta.id);
      if (mounted) _salir();
    } on PedidoFallido catch (e) {
      _fallar(e);
    } finally {
      if (mounted) setState(() => _retirando = false);
    }
  }

  /// Le eligieron mientras miraba esto: el inicio se lo dice y lleva al viaje.
  void _siElegido(List<Viaje>? viajes) {
    if (!(viajes?.any((v) => v.id == widget.solicitudId) ?? false)) return;
    if (!mounted || !(ModalRoute.of(context)?.isActive ?? false)) return;
    Navigator.of(context).popUntil((r) => r is! PopupRoute);
    if (context.canPop()) return context.pop();
    _control.tomarElegido();
    context.pushReplacement(Rutas.viajeConductor(widget.solicitudId));
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(conductorProvider.select((e) => e.viajes), (_, viajes) {
        _siElegido(viajes);
      })
      ..listen(
        conductorProvider.select((e) => e.solicitud(widget.solicitudId)),
        (_, s) {
          if (s != null) setState(() => _solicitud = s);
        },
      );
    final s = _solicitud;
    if (s == null || _cerrada != null) return _yaNoEsta();
    final oferta = s.oferta;
    final pendiente = _control.sinRespuesta(s.id) != null;
    if (oferta != null &&
        oferta.estado == EstadoOferta.enviada &&
        !pendiente &&
        !_cambiando) {
      return _enviada(s, oferta);
    }
    // De cambiar el precio se vuelve a la oferta enviada, que sigue como estaba.
    final aLaEnviada = _cambiando && !pendiente && !_enviando;
    return PopScope(
      canPop: !aLaEnviada,
      onPopInvokedWithResult: (salio, _) {
        if (salio || !aLaEnviada || oferta == null) return;
        setState(() {
          _cambiando = false;
          _fallo = null;
          _ponerOferta(oferta);
        });
      },
      child: _formulario(s, oferta, pendiente: pendiente),
    );
  }

  /// La cerraron antes de que ofreciera.
  Widget _yaNoEsta() => PantallaConPie(
    cabecera: const Cabecera(titulo: 'Tu oferta'),
    cuerpo: [
      const SizedBox(height: Medidas.l),
      Vacio(
        key: const Key('oferta-tarde'),
        icono: Icons.block,
        titulo: 'Ya no está disponible',
        texto:
            _cerrada ??
            'El cliente eligió a otro, la canceló o se le pasó el tiempo.',
      ),
    ],
    pie: [_verOtras()],
  );

  Widget _verOtras() => Boton(
    key: const Key('ver-otras-solicitudes'),
    texto: 'Ver otras solicitudes',
    icono: Icons.list,
    alto: _altoPrincipal,
    alPulsar: _salir,
  );

  Widget _enviada(SolicitudCercana s, MiOferta oferta) {
    final p = Paleta.de(context);
    final llega = oferta.llegaMin;
    final cambiar = Boton(
      key: const Key('boton-cambiar-oferta'),
      texto: 'Cambiar',
      tipo: TipoBoton.tonal,
      alto: Medidas.altoToque,
      alPulsar: _retirando
          ? null
          : () => setState(() {
              _cambiando = true;
              _fallo = null;
              _ponerOferta(oferta);
            }),
    );
    final retirar = _botonRetirar(oferta, 'Retirar');
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: 'Tu oferta',
        accion: BotonAyuda(guia: guiaOfertaEnviada, vidrio: false),
      ),
      cuerpo: [
        Semantics(
          liveRegion: true,
          child: const Vacio(
            key: Key('oferta-enviada'),
            icono: Icons.check_circle,
            tono: Tono.exito,
            titulo: 'Oferta enviada',
            texto: 'Si el cliente te elige, sale aquí.',
          ),
        ),
        const SizedBox(height: Medidas.sm),
        Tarjeta(
          color: p.superficieAlta,
          child: MergeSemantics(
            child: Column(
              children: [
                const EtiquetaGrupo('Tu precio'),
                const SizedBox(height: Medidas.xs),
                Text(
                  '${precioTexto(oferta.precio)} ${oferta.moneda}',
                  textAlign: TextAlign.center,
                  style: Letra.titular(Letra.display, color: p.primarioTexto),
                ),
                if (llega != null) ...[
                  const SizedBox(height: Medidas.xs),
                  Text(
                    'Llegas en $llega min',
                    style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: Medidas.sm),
        _Trayecto(solicitud: s),
      ],
      pie: [
        ..._error(),
        _verOtras(),
        const SizedBox(height: Medidas.sm),
        // Con la letra grande no caben uno al lado del otro.
        if (MediaQuery.textScalerOf(context).scale(1) > 1.5) ...[
          cambiar,
          const SizedBox(height: Medidas.s),
          retirar,
        ] else
          Row(
            children: [
              Expanded(child: cambiar),
              const SizedBox(width: Medidas.sm),
              Expanded(child: retirar),
            ],
          ),
      ],
    );
  }

  Widget _botonRetirar(MiOferta oferta, String texto) => Boton(
    key: const Key('boton-retirar'),
    texto: texto,
    tipo: TipoBoton.peligro,
    alto: Medidas.altoToque,
    cargando: _retirando,
    alPulsar: () => _retirar(oferta),
  );

  List<Widget> _error() => [
    if (_fallo case final fallo?) ...[
      Nota(
        key: const Key('error-ofertar'),
        texto: fallo.dudoso
            ? '${fallo.mensaje} Repetirlo no manda dos ofertas.'
            : fallo.mensaje,
        icono: fallo.motivo == MotivoFallo.sinRed
            ? Icons.cloud_off
            : Icons.error,
        tono: TonoNota.error,
      ),
      const SizedBox(height: Medidas.sm),
    ],
  ];

  Widget _formulario(
    SolicitudCercana s,
    MiOferta? oferta, {
    required bool pendiente,
  }) {
    final p = Paleta.de(context);
    final enviada = oferta?.estado == EstadoOferta.enviada;
    final precio = leerPrecio(_precio.text);
    final noVale = _precio.text.isNotEmpty && precio == null;
    final sinCambios =
        enviada &&
        !pendiente &&
        oferta!.precio == precio &&
        oferta.moneda == _moneda &&
        oferta.llegaMin == _llega;
    final teclado = MediaQuery.viewInsetsOf(context).bottom > 0;
    final reintentar = _fallo?.dudoso ?? false;
    final cuanto = precio == null ? '' : '${precioTexto(precio)} $_moneda';
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: 'Tu oferta',
        accion: BotonAyuda(guia: guiaOfertar, vidrio: false),
      ),
      cuerpo: [
        IgnorePointer(
          ignoring: _enviando || _retirando,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (oferta?.estado == EstadoOferta.rechazada) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: EtiquetaOferta(oferta: oferta!),
                ),
                const SizedBox(height: Medidas.s),
              ],
              Tarjeta(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        BotonRedondo(
                          key: const Key('precio-menos'),
                          icono: Icons.remove,
                          descripcion: 'Bajar 10',
                          grande: true,
                          alPulsar: precio == null ? null : () => _sumar(-10),
                        ),
                        const SizedBox(width: Medidas.sm),
                        Expanded(child: _campoPrecio(p)),
                        const SizedBox(width: Medidas.sm),
                        BotonRedondo(
                          key: const Key('precio-mas'),
                          icono: Icons.add,
                          descripcion: 'Subir 10',
                          grande: true,
                          alPulsar: () => _sumar(10),
                        ),
                      ],
                    ),
                    if (noVale || _precio.text.isEmpty)
                      Text(
                        noVale
                            ? 'Escribe un precio entre 0,01 y 10 000 000.'
                            : 'Toca la cifra para escribir tu precio.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          color: noVale ? p.peligro : p.tenue,
                        ),
                      ),
                    const SizedBox(height: Medidas.sm),
                    Wrap(
                      key: const Key('precios-rapidos'),
                      alignment: WrapAlignment.center,
                      spacing: Medidas.s,
                      runSpacing: Medidas.s,
                      children: [
                        for (final (i, r) in _rapidos.indexed)
                          ChipOpcion(
                            key: Key('precio-rapido-$i'),
                            texto: precioTexto(r),
                            descripcion: '${precioTexto(r)} $_moneda',
                            seleccionado: precio == r,
                            alPulsar: () => _escribir(r),
                          ),
                        ChipOpcion(
                          key: const Key('moneda'),
                          texto: _moneda,
                          descripcion: 'Moneda: $_moneda. Cambiar',
                          seleccionado: false,
                          alPulsar: _elegirMoneda,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // Para más tarde ya hay una hora: los minutos no dicen nada.
              if (s.hora == null) ...[
                const SizedBox(height: Medidas.sm),
                const EtiquetaGrupo('Llego en', key: Key('llego-en')),
                const SizedBox(height: Medidas.s),
                Wrap(
                  spacing: Medidas.s,
                  runSpacing: Medidas.s,
                  children: [
                    for (final (i, m) in ({
                      ..._minutos,
                      ?_llega,
                    }.toList()..sort()).indexed)
                      ChipOpcion(
                        key: Key('llego-$m'),
                        texto: i == 0 ? '$m min' : '$m',
                        descripcion: '$m minutos',
                        seleccionado: _llega == m,
                        alPulsar: () => setState(() {
                          _tocada = true;
                          _fallo = null;
                          _llega = m;
                        }),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: Medidas.sm),
              _Trayecto(solicitud: s),
              if (enviada) ...[
                const SizedBox(height: Medidas.l),
                _botonRetirar(oferta!, 'Retirar mi oferta'),
              ],
            ],
          ),
        ),
      ],
      pie: [
        if (!teclado) ..._error(),
        Boton(
          key: const Key('boton-enviar-oferta'),
          texto: precio == null
              ? 'Escribe tu precio'
              : _enviando
              ? 'Enviando $cuanto…'
              : sinCambios
              ? 'Oferta enviada · $cuanto'
              : reintentar
              ? 'Reintentar · $cuanto'
              : enviada
              ? 'Cambiar a $cuanto'
              : 'Enviar oferta · $cuanto',
          icono: reintentar ? Icons.refresh : null,
          alto: _altoPrincipal,
          cargando: _enviando,
          alPulsar: precio == null || sinCambios || _retirando
              ? null
              : () => _enviar(precio),
        ),
        if (!teclado && _fallo == null) ...[
          const SizedBox(height: Medidas.sm),
          const Nota(
            texto: 'Verá tu nombre, tu transporte y el precio. Tu teléfono, solo si te elige.',
            icono: Icons.lock,
          ),
        ],
      ],
    );
  }

  /// La cifra grande se escribe tal cual. Es tan grande que con la letra al 200 % no necesita crecer lo mismo.
  Widget _campoPrecio(Paleta p) {
    final letras = _precio.text.length;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Semantics(
        label: 'Precio en $_moneda',
        child: TextField(
          key: const Key('campo-precio'),
          controller: _precio,
          textAlign: TextAlign.center,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
            LengthLimitingTextInputFormatter(11),
          ],
          onChanged: (_) => setState(() {
            _tocada = true;
            _fallo = null;
          }),
          style: Letra.titular(
            letras <= 3
                ? Letra.precio
                : letras <= 5
                ? 38
                : 24,
            color: p.primarioTexto,
          ),
          decoration: InputDecoration(
            border: InputBorder.none,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: Medidas.xs),
            hintText: '0',
            hintStyle: Letra.titular(Letra.precio, color: p.tenue),
          ),
        ),
      ),
    );
  }
}

/// «¿En qué moneda?»: las de siempre u otra de tres letras. Devuelve la elegida; cerrarla deja la que había.
class _HojaMoneda extends StatefulWidget {
  const new({required this.moneda});

  final String moneda;

  @override
  State<_HojaMoneda> createState() => _HojaMonedaState();
}

class _HojaMonedaState extends State<_HojaMoneda> {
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

/// De dónde a dónde, cuándo y lo que dijo el cliente, con el mapa pequeño al final.
class _Trayecto extends ConsumerWidget {
  const new({required this.solicitud});

  final SolicitudCercana solicitud;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = solicitud;
    return Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.paraTi) ...[
            TeEligio(solicitud: s),
            const SizedBox(height: Medidas.sm),
          ],
          Ruta(
            recogidaEtiqueta:
                '${s.hora == null ? 'Recogida ahora' : 'Recogida'} · '
                '${distanciaTexto(s.distancia)}',
            recogida: s.referencia ?? 'El cliente no dio referencia',
            destino: s.destino,
          ),
          if (s.hora != null) ...[
            const SizedBox(height: Medidas.sm),
            Nota(
              texto: cuandoTexto(context, s.hora, ref.read(relojProvider)()),
              icono: Icons.schedule,
            ),
          ],
          if (s.recogida != null) ...[
            const SizedBox(height: Medidas.s),
            LargoViaje(solicitud: s, porCalles: true),
          ],
          if (s.nota case final nota?) ...[
            const SizedBox(height: Medidas.s),
            Nota(texto: nota, icono: Icons.sticky_note_2),
          ],
          if (s.recogida case final recogida?) ...[
            const SizedBox(height: Medidas.sm),
            _MapaPequeno(recogida: recogida, destino: s.destinoPunto),
          ],
        ],
      ),
    );
  }
}

/// La recogida aproximada y el destino. Quieto: dentro de una pantalla que se desplaza, moverlo estorbaría.
class _MapaPequeno extends StatelessWidget {
  const new({required this.recogida, required this.destino});

  final LatLng recogida;
  final LatLng? destino;

  static const _alto = 140.0;

  @override
  Widget build(BuildContext context) {
    final destino = this.destino;
    return Semantics(
      image: true,
      label: destino == null
          ? 'Mapa con la recogida aproximada'
          : 'Mapa con la recogida aproximada y el destino',
      excludeSemantics: true,
      child: IgnorePointer(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Medidas.radioControl),
          child: SizedBox(
            height: _alto,
            child: LayoutBuilder(
              builder: (context, caja) {
                // El margen deja sitio a los marcadores.
                final v = encuadrar(
                  [recogida, ?destino],
                  Size(caja.maxWidth - 64, _alto - 80),
                  maximo: 15,
                );
                return MapaCuba(
                  // Con otros puntos, otro mapa: el de antes no se mueve solo.
                  key: ValueKey((recogida, destino)),
                  centro: v.centro,
                  zoom: v.zoom,
                  marcadores: [
                    marcadorRecogida(recogida),
                    if (destino != null) marcadorDestino(destino),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
