import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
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
import 'package:soliciviajemoto/features/actividades/actividades.dart'
    show aquiProvider;
import 'package:soliciviajemoto/features/conductores/opciones.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/hoja_moneda.dart';
import 'package:soliciviajemoto/features/pedidos/memoria_oferta.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_domicilio.dart';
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

/// Dos precios a un toque, uno por debajo de [base] y otro por encima, a un salto redondo (más o menos la quinta parte).
List<double> preciosRapidos(double base) {
  final quinta = base / 5;
  if (quinta < 0.5) return const [];
  final decena = math.pow(10, (math.log(quinta) / math.ln10).floor());
  final salto = [
    for (final n in const [1, 2, 5, 10]) (n * decena).toDouble(),
  ].reduce((a, b) => (a - quinta).abs() <= (b - quinta).abs() ? a : b);
  return [base - salto, if (base + salto <= precioMaximo) base + salto];
}

/// P11 · Dar precio, verlo enviado, cambiarlo o retirarlo.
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

  /// Desde este alto de pantalla el mapa va delante del precio.
  static const _altoConMapa = 700.0;

  /// Lo que se vio al entrar: la lista puede refrescarse por detrás.
  late SolicitudCercana? _solicitud = ref
      .read(conductorProvider)
      .solicitud(widget.solicitudId);
  final _precio = TextEditingController();
  String _moneda = 'CUP';

  /// Eligió «Precio a acordar» en vez de poner uno.
  bool _aAcordar = false;

  /// El servidor dijo que este cliente necesita un precio.
  bool _sinAcordar = false;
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

  /// Hasta cuándo pueden hablar el precio.
  String get _antes => _solicitud?.domicilio == null
      ? 'antes de que suba'
      : 'antes de recogerlo';

  @override
  void initState() {
    super.initState();
    final s = _solicitud;
    if (s == null) return;
    final pendiente = _control.sinRespuesta(s.id);
    if (pendiente != null) {
      _cargar(pendiente.precio, pendiente.moneda);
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

  /// Lo de una oferta ya hecha. Sin precio, el campo se queda con el de la última vez, por si ahora quiere ponerlo.
  void _cargar(double? precio, String? moneda) {
    _aAcordar = precio == null;
    if (precio == null) {
      unawaited(_recordar());
    } else {
      _poner(precio, moneda ?? _moneda);
    }
  }

  void _poner(double? precio, String moneda) {
    _precio.text = precio == null ? '' : _paraCampo(precio);
    _moneda = moneda;
    _rapidos = precio == null ? const [] : preciosRapidos(precio);
  }

  void _ponerOferta(MiOferta oferta) {
    _cargar(oferta.precio, oferta.moneda);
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
    final moneda = await elegirMoneda(context, _moneda);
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

  void _acordar({required bool si}) {
    FocusScope.of(context).unfocus();
    setState(() {
      _tocada = true;
      _fallo = null;
      _aAcordar = si;
    });
  }

  /// [precio] null: a acordar.
  Future<void> _enviar(double? precio) async {
    if (_enviando || _retirando) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _fallo = null;
    });
    final memoria = ref.read(memoriaOfertaProvider);
    final moneda = precio == null ? null : _moneda;
    try {
      await _control.ofertar(
        widget.solicitudId,
        precio: precio,
        moneda: moneda,
        llegaMin: _llega,
      );
      if (precio != null && moneda != null) {
        unawaited(memoria.guardar(moneda, precio));
      }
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
      // Lo escrito se queda: solo falta el precio.
      if (e.faltaPrecio) {
        _aAcordar = false;
        _sinAcordar = true;
      }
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
                  importeTexto(oferta.precio, oferta.moneda),
                  textAlign: TextAlign.center,
                  style: Letra.titular(
                    oferta.precio == null ? Letra.titulo : Letra.display,
                    color: p.primarioTexto,
                  ),
                ),
                if (oferta.precio == null)
                  Text(
                    'Acuérdalo con el cliente $_antes.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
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
        texto: fallo.faltaPrecio
            ? 'Este cliente necesita que le pongas un precio. No se envió nada: escríbelo y envía.'
                  '${_solicitud?.oferta?.estado == EstadoOferta.enviada ? ' Tu oferta anterior sigue.' : ''}'
            : fallo.dudoso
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
    final puedeAcordar =
        ref.watch(opcionesProvider.select((o) => o.aAcordar)) && !_sinAcordar;
    final acordar = _aAcordar && puedeAcordar;
    final precio = acordar ? null : leerPrecio(_precio.text);
    final noVale = !acordar && _precio.text.isNotEmpty && precio == null;
    final listo = acordar || precio != null;
    final sinCambios =
        enviada &&
        !pendiente &&
        oferta!.precio == precio &&
        oferta.moneda == (acordar ? null : _moneda) &&
        oferta.llegaMin == _llega;
    final muyGrande = letraMuyGrande(context);
    // Al lado de la cifra, solo si a la cifra le queda sitio.
    final cabeMoneda = MediaQuery.textScalerOf(context).scale(10) <= 11;
    final moneda = ChipOpcion(
      key: const Key('moneda'),
      texto: _moneda,
      descripcion: 'Moneda: $_moneda. Cambiar',
      seleccionado: false,
      margen: Medidas.sm,
      alPulsar: _elegirMoneda,
    );
    final minutos = [
      for (final m in {..._minutos, ?_llega}.toList()..sort())
        ChipOpcion(
          key: Key('llego-$m'),
          texto: '$m',
          descripcion: '$m minutos',
          seleccionado: _llega == m,
          margen: muyGrande ? Medidas.m : 0,
          alPulsar: () => setState(() {
            _tocada = true;
            _fallo = null;
            _llega = m;
          }),
        ),
    ];
    // Arriba si queda sitio para lo que se toca; si no, al final.
    final mapaArriba =
        !muyGrande && MediaQuery.sizeOf(context).height >= _altoConMapa;
    final teclado = MediaQuery.viewInsetsOf(context).bottom > 0;
    final reintentar = _fallo?.dudoso ?? false;
    final cuanto = acordar
        ? '«A acordar»'
        : precio == null
        ? ''
        : '${precioTexto(precio)} $_moneda';
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: '¿Cuánto cobras?',
        accion: BotonAyuda(guia: guiaOfertar, vidrio: false),
      ),
      cuerpo: [
        IgnorePointer(
          ignoring: _enviando || _retirando,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (mapaArriba && s.recogida != null) ...[
                _MapaPequeno(solicitud: s),
                const SizedBox(height: Medidas.sm),
              ],
              LargoViaje(
                solicitud: s,
                porCalles: true,
                como: (largo) =>
                    'Recoges ${distanciaTexto(s.distancia)} · '
                    '${largo[0].toLowerCase()}${largo.substring(1)}',
              ),
              const SizedBox(height: Medidas.s),
              if (oferta?.estado == EstadoOferta.rechazada) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: EtiquetaOferta(oferta: oferta!),
                ),
                const SizedBox(height: Medidas.s),
              ],
              if (acordar)
                _tarjetaAcordar(p)
              else ...[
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
                    if (cabeMoneda) ...[
                      moneda,
                      const SizedBox(width: Medidas.sm),
                    ],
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
                const SizedBox(height: Medidas.s),
                Wrap(
                  key: const Key('precios-rapidos'),
                  alignment: WrapAlignment.center,
                  spacing: Medidas.s,
                  runSpacing: Medidas.s,
                  children: [
                    if (!cabeMoneda) moneda,
                    for (final (i, r) in _rapidos.indexed)
                      ChipOpcion(
                        key: Key('precio-rapido-$i'),
                        texto: precioTexto(r),
                        descripcion: '${precioTexto(r)} $_moneda',
                        seleccionado: precio == r,
                        alPulsar: () => _escribir(r),
                      ),
                    if (puedeAcordar)
                      ChipOpcion(
                        key: const Key('a-acordar'),
                        texto: 'A acordar',
                        descripcion: 'Dejar el precio a acordar',
                        seleccionado: false,
                        alPulsar: () => _acordar(si: true),
                      ),
                  ],
                ),
                if (_sinAcordar) ...[
                  const SizedBox(height: Medidas.s),
                  Text(
                    'Este cliente necesita un precio.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                  ),
                ],
              ],
              // Para más tarde ya hay una hora: los minutos no dicen nada.
              if (s.hora == null) ...[
                const SizedBox(height: Medidas.sm),
                const EtiquetaGrupo('Llegas en, minutos', key: Key('llego-en')),
                const SizedBox(height: Medidas.s),
                // Uno raro de una oferta de antes, o la letra muy grande, no caben en una fila.
                if (muyGrande || minutos.length > _minutos.length)
                  Wrap(
                    spacing: Medidas.s,
                    runSpacing: Medidas.s,
                    children: minutos,
                  )
                else
                  Row(
                    spacing: Medidas.xs,
                    children: [for (final m in minutos) Expanded(child: m)],
                  ),
              ],
              const SizedBox(height: Medidas.sm),
              _Trayecto(solicitud: s, conMapa: !mapaArriba),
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
          texto: !listo
              ? 'Escribe tu precio'
              : _enviando
              ? 'Enviando $cuanto…'
              : sinCambios
              ? 'Oferta enviada · $cuanto'
              : reintentar
              ? 'Reintentar · $cuanto'
              : enviada
              ? acordar
                    ? 'Cambiar a precio a acordar'
                    : 'Cambiar a $cuanto'
              : 'Enviar $cuanto',
          icono: reintentar ? Icons.refresh : null,
          alto: _altoPrincipal,
          cargando: _enviando,
          alPulsar: !listo || sinCambios || _retirando
              ? null
              : () => _enviar(precio),
        ),
        if (!teclado && _fallo == null) ...[
          const SizedBox(height: Medidas.sm),
          Nota(
            texto:
                'Verá tu nombre, tu transporte y ${acordar ? '«Precio a acordar»' : 'el precio'}.',
            icono: Icons.lock,
          ),
        ],
      ],
    );
  }

  /// En vez de la cifra, cuando deja el precio para hablarlo.
  Widget _tarjetaAcordar(Paleta p) => Tarjeta(
    key: const Key('tarjeta-a-acordar'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            precioAAcordar,
            textAlign: TextAlign.center,
            style: Letra.titular(Letra.titulo, color: p.primarioTexto),
          ),
        ),
        const SizedBox(height: Medidas.xs),
        Text(
          'El cliente verá esas palabras. Lo hablan $_antes.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
        ),
        const SizedBox(height: Medidas.sm),
        Boton(
          key: const Key('poner-precio'),
          texto: 'Poner un precio',
          icono: Icons.edit,
          tipo: TipoBoton.tonal,
          alto: Medidas.altoToque,
          alPulsar: () => _acordar(si: false),
        ),
      ],
    ),
  );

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
                : letras <= 4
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

/// De dónde a dónde, cuándo y lo que dijo el cliente, con el mapa pequeño al final si no está ya arriba.
class _Trayecto extends ConsumerWidget {
  const new({required this.solicitud, this.conMapa = true});

  final SolicitudCercana solicitud;
  final bool conMapa;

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
          if (s.domicilio case final d?) ...[
            EtiquetasDomicilio(d),
            const SizedBox(height: Medidas.sm),
          ],
          RutaSolicitud(s),
          if (s.domicilio case final d?) ...[
            const SizedBox(height: Medidas.sm),
            CuentasDomicilio(d),
          ],
          if (s.hora != null) ...[
            const SizedBox(height: Medidas.sm),
            Nota(
              texto: cuandoTexto(context, s.hora, ref.read(relojProvider)()),
              icono: Icons.schedule,
            ),
            if (notaHoraCuba(ref.read(relojProvider)()) case final nota?) ...[
              const SizedBox(height: Medidas.s),
              nota,
            ],
          ],
          if (s.nota case final nota?) ...[
            const SizedBox(height: Medidas.s),
            Nota(texto: nota, icono: Icons.sticky_note_2),
          ],
          if (conMapa && s.recogida != null) ...[
            const SizedBox(height: Medidas.sm),
            _MapaPequeno(solicitud: s),
          ],
        ],
      ),
    );
  }
}

/// Dónde está él, la recogida aproximada y el destino. Quieto: dentro de una pantalla que se desplaza, moverlo estorbaría.
class _MapaPequeno extends ConsumerWidget {
  const new({required this.solicitud});

  /// Con recogida.
  final SolicitudCercana solicitud;

  static const _alto = 140.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recogida = solicitud.recogida!;
    final destino = solicitud.destinoPunto;
    // Donde estaba al entrar: quieto, no le sigue.
    final yo = ref.read(aquiProvider);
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
                  [?yo, recogida, ?destino],
                  Size(caja.maxWidth - 64, _alto - 80),
                  maximo: 15,
                );
                return MapaCuba(
                  // Con otros puntos, otro mapa: el de antes no se mueve solo.
                  key: ValueKey((recogida, destino)),
                  centro: v.centro,
                  zoom: v.zoom,
                  marcadores: [
                    if (yo != null) marcadorTu(yo),
                    marcadorRecogida(
                      recogida,
                      paquete: solicitud.domicilio != null,
                    ),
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
