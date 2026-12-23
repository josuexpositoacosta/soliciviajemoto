import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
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

/// P11 · Ofrecer precio, cambiarlo o retirar la oferta.
class OfertarPantalla extends ConsumerStatefulWidget {
  const new({required this.solicitudId, super.key});

  final String solicitudId;

  @override
  ConsumerState<OfertarPantalla> createState() => _OfertarPantallaState();
}

class _OfertarPantallaState extends ConsumerState<OfertarPantalla> {
  static const _monedas = ['CUP', 'USD', 'EUR', 'MLC'];
  static const _minutos = [3, 5, 10, 15, 20, 30];

  /// Lo que se vio al entrar: la lista puede refrescarse por detrás.
  late SolicitudCercana? _solicitud = ref
      .read(conductorProvider)
      .solicitud(widget.solicitudId);
  final _precio = TextEditingController();
  final _otraMoneda = TextEditingController();
  String _moneda = 'CUP';
  bool _otra = false;
  int? _llega;
  bool _enviando = false;
  bool _retirando = false;
  bool _cambiada = false;
  PedidoFallido? _fallo;

  ConductorControl get _control => ref.read(conductorProvider.notifier);

  @override
  void initState() {
    super.initState();
    final s = _solicitud;
    if (s == null) return;
    final pendiente = _control.sinRespuesta(s.id);
    final oferta = s.oferta;
    if (pendiente != null) {
      _poner(pendiente.precio, pendiente.moneda);
      _llega = pendiente.llegaMin;
    } else if (oferta != null) {
      _poner(oferta.precio, oferta.moneda);
      _llega = oferta.llegaMin;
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
    if (!mounted || _cambiada) return;
    setState(() => _poner(m.precio, m.moneda));
  }

  void _poner(double? precio, String moneda) {
    _precio.text = precio == null ? '' : _paraCampo(precio);
    _otra = !_monedas.contains(moneda);
    _moneda = moneda;
    if (_otra) _otraMoneda.text = moneda;
  }

  @override
  void dispose() {
    _precio.dispose();
    _otraMoneda.dispose();
    super.dispose();
  }

  String get _monedaElegida =>
      _otra ? _otraMoneda.text.trim().toUpperCase() : _moneda;

  void _sumar(int cuanto) {
    final ahora = leerPrecio(_precio.text) ?? 0;
    final nuevo = (ahora + cuanto).clamp(0, precioMaximo).toDouble();
    setState(() {
      _cambiada = true;
      _fallo = null;
      _precio.text = nuevo == 0 ? '' : _paraCampo(nuevo);
    });
  }

  Future<void> _enviar(double precio, String moneda) async {
    if (_enviando || _retirando) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _fallo = null;
    });
    final memoria = ref.read(memoriaOfertaProvider);
    try {
      await _control.ofertar(
        widget.solicitudId,
        precio: precio,
        moneda: moneda,
        llegaMin: _llega,
      );
      unawaited(memoria.guardar(moneda, precio));
      if (mounted) context.pop();
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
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
      if (mounted) context.pop();
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    } finally {
      if (mounted) setState(() => _retirando = false);
    }
  }

  /// Le eligieron mientras miraba esto: directo al viaje.
  void _siElegido(List<Viaje>? viajes) {
    if (!(viajes?.any((v) => v.id == widget.solicitudId) ?? false)) return;
    if (!mounted || !(ModalRoute.of(context)?.isActive ?? false)) return;
    _control.tomarElegido();
    Navigator.of(context).popUntil((r) => r is! PopupRoute);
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
    if (s == null) {
      return PantallaConPie(
        cabecera: const Cabecera(titulo: 'Tu oferta'),
        cuerpo: const [
          Nota(
            texto: 'Esta solicitud ya no está disponible.',
            icono: Icons.info,
          ),
        ],
        pie: [
          Boton(
            texto: 'Ver otras solicitudes',
            alPulsar: () => context.go(Rutas.inicio),
          ),
        ],
      );
    }
    final p = Paleta.de(context);
    final oferta = s.oferta;
    final enviada = oferta?.estado == EstadoOferta.enviada;
    final precio = leerPrecio(_precio.text);
    final moneda = _monedaElegida;
    final monedaVale = RegExp(r'^[A-Z]{3}$').hasMatch(moneda);
    final pendiente = _control.sinRespuesta(s.id) != null;
    final sinCambios =
        enviada &&
        !pendiente &&
        oferta!.precio == precio &&
        oferta.moneda == moneda &&
        oferta.llegaMin == _llega;
    final ocupado = _enviando || _retirando;
    final teclado = MediaQuery.viewInsetsOf(context).bottom > 0;
    final reintentar = _fallo?.dudoso ?? false;
    return PantallaConPie(
      cabecera: const Cabecera(titulo: 'Tu oferta'),
      cuerpo: [
        IgnorePointer(
          ignoring: ocupado,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Tarjeta(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (s.paraTi) ...[
                      TeEligio(solicitud: s),
                      const SizedBox(height: Medidas.sm),
                    ],
                    Ruta(
                      recogidaEtiqueta:
                          'Recogida · ${distanciaTexto(s.distancia)} de ti',
                      recogida: s.referencia ?? 'El cliente no dio referencia',
                      destino: s.destino,
                    ),
                    if (s.recogida case final recogida?) ...[
                      const SizedBox(height: Medidas.sm),
                      _MapaPequeno(recogida: recogida, destino: s.destinoPunto),
                      const SizedBox(height: Medidas.s),
                      LargoViaje(solicitud: s),
                    ],
                    const SizedBox(height: Medidas.sm),
                    Nota(
                      texto: cuandoTexto(
                        context,
                        s.hora,
                        ref.read(relojProvider)(),
                      ),
                      icono: s.hora == null ? Icons.bolt : Icons.schedule,
                    ),
                    if (s.nota case final nota?) ...[
                      const SizedBox(height: Medidas.s),
                      Nota(texto: nota, icono: Icons.sticky_note_2),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: Medidas.m),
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
                    const SizedBox(height: Medidas.s),
                    Text(
                      _precio.text.isNotEmpty && precio == null
                          ? 'Escribe un precio entre 0,01 y 10 000 000.'
                          : 'Toca la cifra para escribir otro precio.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: Letra.pequeno,
                        color: _precio.text.isNotEmpty && precio == null
                            ? p.peligro
                            : p.tenue,
                      ),
                    ),
                    const SizedBox(height: Medidas.sm),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: Medidas.s,
                      runSpacing: Medidas.s,
                      children: [
                        for (final m in _monedas)
                          ChipOpcion(
                            key: Key('moneda-$m'),
                            texto: m,
                            seleccionado: !_otra && _moneda == m,
                            alPulsar: () => setState(() {
                              _cambiada = true;
                              _otra = false;
                              _moneda = m;
                            }),
                          ),
                        ChipOpcion(
                          key: const Key('moneda-otra'),
                          texto: 'Otra',
                          seleccionado: _otra,
                          alPulsar: () => setState(() {
                            _cambiada = true;
                            _otra = true;
                          }),
                        ),
                      ],
                    ),
                    if (_otra) ...[
                      const SizedBox(height: Medidas.sm),
                      Campo(
                        claveCampo: const Key('campo-moneda'),
                        etiqueta: 'Moneda (tres letras)',
                        controlador: _otraMoneda,
                        icono: Icons.payments,
                        pista: 'CAD',
                        mayusculas: TextCapitalization.characters,
                        error: _otraMoneda.text.isNotEmpty && !monedaVale
                            ? 'Son tres letras, por ejemplo CAD.'
                            : null,
                        alCambiar: (_) => setState(() => _cambiada = true),
                      ),
                    ],
                  ],
                ),
              ),
              // Para más tarde ya hay una hora: los minutos no dicen nada.
              if (s.hora == null) ...[
                const SizedBox(height: Medidas.m),
                const EtiquetaGrupo('Llego en'),
                const SizedBox(height: Medidas.s),
                Wrap(
                  spacing: Medidas.s,
                  runSpacing: Medidas.s,
                  children: [
                    for (final m in {..._minutos, ?_llega}.toList()..sort())
                      ChipOpcion(
                        key: Key('llego-$m'),
                        texto: '$m min',
                        seleccionado: _llega == m,
                        alPulsar: () => setState(() {
                          _cambiada = true;
                          _llega = m;
                        }),
                      ),
                  ],
                ),
              ],
              if (enviada) ...[
                const SizedBox(height: Medidas.l),
                Boton(
                  key: const Key('boton-retirar'),
                  texto: 'Retirar mi oferta',
                  tipo: TipoBoton.peligro,
                  alto: Medidas.altoToque,
                  cargando: _retirando,
                  alPulsar: () => _retirar(oferta!),
                ),
              ],
            ],
          ),
        ),
      ],
      pie: [
        if (_fallo case final fallo? when !teclado) ...[
          Nota(
            key: const Key('error-ofertar'),
            texto: reintentar
                ? '${fallo.mensaje} Repetirlo no manda dos ofertas.'
                : fallo.mensaje,
            icono: fallo.motivo == MotivoFallo.sinRed
                ? Icons.cloud_off
                : Icons.error,
            error: true,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        Boton(
          key: const Key('boton-enviar-oferta'),
          texto: precio == null || !monedaVale
              ? 'Escribe tu precio'
              : sinCambios
              ? 'Oferta enviada · ${precioTexto(precio)} $moneda'
              : '${enviada ? 'Cambiar a' : 'Enviar oferta ·'} ${precioTexto(precio)} $moneda',
          cargando: _enviando,
          alPulsar: precio == null || !monedaVale || sinCambios || _retirando
              ? null
              : () => _enviar(precio, moneda),
        ),
        if (!teclado && _fallo == null) ...[
          const SizedBox(height: Medidas.sm),
          Text(
            'El cliente verá tu nombre, tu transporte y el precio. Tu teléfono, solo si te elige.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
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
        label: 'Precio en $_monedaElegida',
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
            _cambiada = true;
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
            contentPadding: const EdgeInsets.symmetric(vertical: Medidas.s),
            hintText: '0',
            hintStyle: Letra.titular(Letra.precio, color: p.tenue),
          ),
        ),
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
