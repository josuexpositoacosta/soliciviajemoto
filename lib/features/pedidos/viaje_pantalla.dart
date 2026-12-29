import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart' show PasosViaje;
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart'
    show haceTexto;
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';
import 'package:soliciviajemoto/features/pedidos/compartir_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_codigo.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_cerrado.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';
import 'package:soliciviajemoto/features/rutas/fila_camino.dart';

/// P08 · El viaje acordado, para el cliente: quién viene, cuándo llega, llamarlo, compartirlo, terminarlo y cancelarlo.
///
/// Con la pantalla delante escucha por dónde viene el conductor y si llega, termina o cancela; sin avisos en vivo lo mira
/// cada minuto. Sin red se ve lo último que se supo, y Llamar y SMS funcionan igual.
class ViajePantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ViajePantalla> createState() => _ViajePantallaState();
}

class _ViajePantallaState extends ConsumerState<ViajePantalla>
    with EnPrimerPlano {
  /// Para que «llega en 4 min» y «hace 1 min» no se queden quietos. No usa la red.
  static const _tic = Duration(seconds: 30);

  final _hoja = ControlHoja();
  StreamSubscription<Aviso>? _canal;
  Timer? _reloj;
  bool _enVivo = false;
  bool _consultando = false;

  /// La última consulta falló: lo que se ve puede haber cambiado.
  bool _sinDatos = false;
  Cierre? _cerrando;

  /// Lo que no salió, para repetirlo de un toque.
  (Cierre, PedidoFallido)? _fallo;

  @override
  void alCambiarPlano({required bool visible}) {
    _parar();
    if (!visible) return;
    if (ref.read(pedidoEnCursoProvider).value?.viaje == null) {
      unawaited(_consultar());
    }
    _canal = ref.read(avisosPedidosProvider).deCliente().listen(_alAvisar);
    var tics = 0;
    _reloj = Timer.periodic(_tic, (_) {
      setState(() {});
      if (!_enVivo && (++tics).isEven) unawaited(_consultar());
    });
  }

  void _parar() {
    _canal?.cancel().ignore();
    _canal = null;
    _reloj?.cancel();
    _enVivo = false;
  }

  void _alAvisar(Aviso a) {
    switch (a.tipo) {
      case TipoAviso.conectado:
        _enVivo = true;
        unawaited(_consultar());
      case TipoAviso.viaje:
        unawaited(_consultar());
      case TipoAviso.caido:
        _enVivo = false;
      case TipoAviso.sinRed:
        _enVivo = false;
        if (!_sinDatos) setState(() => _sinDatos = true);
      case TipoAviso.posicion:
        if ((a.solicitudId, a.punto) case (final id?, final punto?)) {
          ref.read(pedidoEnCursoProvider.notifier).moverConductor(id, punto);
        }
      case TipoAviso.ofertas || TipoAviso.pedido:
        break;
    }
  }

  @override
  void dispose() {
    _parar();
    super.dispose();
  }

  Future<void> _consultar() async {
    if (_consultando || !mounted) return;
    if (!(ref.read(pedidoEnCursoProvider).value?.asignada ?? false)) return;
    _consultando = true;
    var fallo = false;
    try {
      await ref.read(pedidoEnCursoProvider.notifier).recomprobar();
    } on PedidoFallido {
      fallo = true;
    } finally {
      _consultando = false;
      if (mounted) setState(() => _sinDatos = fallo);
    }
  }

  /// [preguntar] en false: ya dijo que sí y solo se repite.
  Future<void> _cerrar(Viaje v, Cierre como, {bool preguntar = true}) async {
    if (_cerrando != null) return;
    if (preguntar) {
      final si = await confirmarCierre(context, como, aviso: _aviso(v, como));
      if (!si || !mounted || _cerrando != null) return;
    }
    setState(() {
      _cerrando = como;
      _fallo = null;
    });
    final control = ref.read(pedidoEnCursoProvider.notifier);
    try {
      await (como == Cierre.terminar ? control.terminar() : control.cancelar());
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = (como, e));
    } finally {
      if (mounted) setState(() => _cerrando = null);
    }
  }

  String _aviso(Viaje v, Cierre como) {
    final nombre = primerNombre(v.nombre);
    if (como == Cierre.terminar) {
      return 'Se guarda como hecho y se avisa a $nombre.';
    }
    final llego = ref.read(pedidoEnCursoProvider).value?.llegadaEn != null;
    final que = llego
        ? '$nombre ya te espera: se le avisará.'
        : _paraLuego(v)
        ? 'Se avisará a $nombre.'
        : '$nombre ya va por ti: se le avisará.';
    return '$que Para viajar tendrás que pedir otra vez.';
  }

  Future<void> _masOpciones(Viaje v) async {
    final que = await masOpciones(
      context,
      viaje: v,
      recogida: v.referencia ?? 'Donde confirmaste al pedir',
      terminar: 'Si ya llegaste a tu destino',
      mapas: [
        EnlaceMapas(
          key: const Key('mapas-recogida'),
          texto: 'Abrir en mi app de mapas',
          punto: v.recogida,
          nombre: 'Recogida',
        ),
      ],
    );
    if (que != null && mounted) await _cerrar(v, que);
  }

  /// Aún no toca verlo venir.
  bool _paraLuego(Viaje v) =>
      v.recogidaEn.difference(ref.read(relojProvider)()) >
      Cadencia.margenRecogida;

  bool get _de24 => MediaQuery.alwaysUse24HourFormatOf(context);

  /// Cuándo llega, si aún no se sabe por dónde viene.
  String _cuandoLlega(Viaje v, DateTime ahora) {
    final nombre = primerNombre(v.nombre);
    final min = v.llegaMin;
    if (min == null) return '$nombre va por ti';
    final llega = v.recogidaEn.add(Duration(minutes: min));
    final falta = (llega.difference(ahora).inSeconds / 60).ceil();
    return falta > 0
        // Con el reloj del teléfono atrasado saldría más de lo que él dijo.
        ? '$nombre llega en ${falta > min ? min : falta} min'
        : '$nombre dijo que llegaba ${aLasTexto(llega, de24: _de24)}';
  }

  /// Lo que prometió, para compararlo con lo que dice el camino.
  String _loQueDijo(EnCurso enCurso, Viaje v) {
    if (enCurso.solicitud.hora != null) {
      return 'Quedó ${aLasTexto(v.recogidaEn, de24: _de24)}';
    }
    final min = v.llegaMin;
    if (min == null) return 'Conductor';
    final llega = v.recogidaEn.add(Duration(minutes: min));
    return 'Quedó ${aLasTexto(llega, de24: _de24)}';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(pedidoEnCursoProvider.select((p) => p.value?.llegadaEn), (
      antes,
      ahora,
    ) {
      if (antes != null || ahora == null) return;
      // Que lo note aunque no esté mirando, y que lo vea aunque tuviera la hoja más abajo.
      HapticFeedback.vibrate().ignore();
      _hoja.ir(AlturaHoja.recogida);
    });
    final enCurso = ref.watch(pedidoEnCursoProvider).value;
    if (enCurso != null && !enCurso.asignada) {
      return PedidoCerrado(solicitud: enCurso.solicitud);
    }
    final viaje = enCurso?.viaje;
    if (enCurso == null || viaje == null) return _sinViaje(enCurso);

    final ahora = ref.read(relojProvider)();
    final sinRed = _sinDatos || enCurso.fallo != null;
    // Al llegar ya está con él.
    final visto = enCurso.llegadaEn == null ? enCurso.conductor : null;
    final edad = visto == null
        ? EdadPosicion.caducada
        : EdadPosicion.de(visto.edad(ahora));
    final viene = edad == EdadPosicion.caducada ? null : visto;
    // Con una posición vieja, un camino y una hora serían inventados.
    final alDia = viene != null && !sinRed && viene.edad(ahora) <= cercaAhora;
    return ConCamino(
      desde: alDia ? viene.punto : null,
      hasta: viaje.recogida,
      tipo: viaje.tipo ?? TipoTransporte.moto,
      builder: (context, camino) => _conViaje(
        enCurso,
        viaje,
        viene: viene,
        tenue: sinRed || edad == EdadPosicion.haceRato,
        camino: camino,
        sinRed: sinRed,
        ahora: ahora,
      ),
    );
  }

  Widget _sinViaje(EnCurso? enCurso) {
    void alInicio() => context.go(Rutas.inicio);
    return PantallaConPie(
      cabecera: Cabecera(titulo: 'Tu viaje', alVolver: alInicio),
      cuerpo: [
        const SizedBox(height: Medidas.xxl),
        if (enCurso == null)
          const Nota(
            texto: 'No tienes ningún viaje en curso.',
            icono: Icons.info,
          )
        else if (_sinDatos)
          const Nota(
            texto: 'Sin conexión: tu viaje sigue en pie, pero no podemos traer los datos del conductor.',
            icono: Icons.cloud_off,
            tono: TonoNota.error,
          )
        else
          const Center(child: CircularProgressIndicator()),
      ],
      pie: [
        if (enCurso == null)
          Boton(texto: 'Ir al inicio', alPulsar: alInicio)
        else if (_sinDatos)
          Boton(
            key: const Key('reintentar-viaje'),
            texto: 'Reintentar',
            icono: Icons.refresh,
            alPulsar: _consultar,
          ),
      ],
    );
  }

  Widget _conViaje(
    EnCurso enCurso,
    Viaje viaje, {
    required ConductorVisto? viene,
    required bool tenue,
    required Camino camino,
    required bool sinRed,
    required DateTime ahora,
  }) {
    final nombre = primerNombre(viaje.nombre);
    final telefono = viaje.telefono;
    final llegada = enCurso.llegadaEn;
    final destino = viaje.destinoPunto;
    final luego = llegada == null && viene == null && _paraLuego(viaje);
    final icono = (viaje.tipo ?? TipoTransporte.moto).icono;
    final metros = viene == null
        ? 0
        : (const Distance()(viene.punto, viaje.recogida) / 100).round() * 100;
    // Sin red, la hora: no se sabe cuándo habrá otra.
    final cuandoVisto = viene == null
        ? null
        : sinRed
        ? 'Visto ${aLasTexto(viene.hora, de24: _de24)}'
        : 'Visto ${haceTexto(viene.edad(ahora))}';
    final (titulo, detalle) = viene != null
        ? ('$nombre va por ti', cuandoVisto)
        : enCurso.solicitud.hora != null
        ? (
            '${diaTexto(viaje.recogidaEn, ahora)} ${aLasTexto(viaje.recogidaEn, de24: _de24)}',
            'Te recoge $nombre',
          )
        : (_cuandoLlega(viaje, ahora), null);

    final pasos = PasosViaje(paso: llegada == null ? 0 : 1);
    final persona = PersonaViaje(
      viaje: viaje,
      detalle: llegada != null
          ? 'Desde ${aLasTexto(llegada, de24: _de24).substring(2)}'
          : viene != null
          ? _loQueDijo(enCurso, viaje)
          : 'Conductor',
    );
    final chapa = llegada != null
        ? _Llego(viaje: viaje)
        : QueBuscar(viaje: viaje);
    final acciones = AccionesViaje(
      viaje: viaje,
      alCompartir: () => compartirViaje(context, ref, viaje),
      alMas: _cerrando != null ? null : () => _masOpciones(viaje),
    );
    final fila = viene == null
        ? null
        : FilaCamino(
            camino.resumen,
            alLlegar: 'muy cerca de la recogida',
            sinCamino: metros < 100
                ? 'Estaba muy cerca de la recogida'
                : 'Estaba ${distanciaTexto(metros)} de la recogida',
          );
    final apretada = hojaApretada(context);
    // Sin precio fijado: se habla antes de subir, con «Llamar» al lado.
    final acordar = viaje.precio != null
        ? null
        : Nota(
            key: const Key('acordar-precio'),
            texto: enCurso.solicitud.domicilio == null
                ? 'Acuerda el precio con el conductor antes de subir.'
                : 'Acuerda el precio del envío antes de dárselo.',
            icono: Icons.handshake,
            tono: TonoNota.aviso,
          );
    // La solicitud va delante: es la que se vuelve a leer.
    final conCodigo = [
      enCurso.solicitud.domicilio,
      viaje.domicilio,
    ].nonNulls.where((d) => d.codigo != null).firstOrNull;
    final aLaVista = [
      if (conCodigo != null)
        CodigoDomicilio(domicilio: conCodigo, codigo: conCodigo.codigo!),
      if (!apretada) pasos,
      if (_cerrando case final cierre?) CerrandoViaje(cierre),
      if (_fallo case (final cierre, final fallo)) ...[
        ErrorViaje(falloTexto(fallo)),
        Boton(
          key: const Key('boton-reintentar'),
          texto: 'Reintentar',
          icono: Icons.refresh,
          alPulsar: () => _cerrar(viaje, cierre, preguntar: false),
        ),
      ] else if (sinRed)
        NotaSinRed(conTelefono: telefono != null),
      if (llegada == null) ?detalleEnHoja(context, detalle, Icons.schedule),
      // Sin red ya no dice cuándo llega: antes van Llamar y SMS.
      if (!sinRed) ?fila,
      if (apretada) ...[
        chapa,
        acciones,
        ?acordar,
        persona,
      ] else if (llegada != null) ...[
        chapa,
        persona,
        ?acordar,
      ] else ...[
        persona,
        ?acordar,
        chapa,
      ],
      if (luego)
        Nota(
          key: const Key('lo-veras-venir'),
          texto:
              'Lo verás venir desde ${Cadencia.margenRecogida.inMinutes} min antes.',
          icono: Icons.visibility,
        ),
      if (!apretada) acciones,
    ];
    return Scaffold(
      body: MapaViaje(
        // Mientras viene, lo que importa es él y la recogida.
        puntos: viene == null
            ? [viaje.recogida, ?destino]
            : [viene.punto, viaje.recogida],
        seguir: viene?.punto,
        trazo: camino.trazo,
        control: _hoja,
        alVolver: () => context.go(Rutas.inicio),
        ayuda: const BotonAyuda(guia: guiaViajeCliente),
        estado: llegada != null
            ? null
            : tarjetaViaje(
                context,
                titulo: titulo,
                detalle: detalle,
                icono: viene == null ? Icons.schedule : Icons.route,
              ),
        marcadores: [
          if (destino != null) marcadorDestino(destino),
          if (llegada != null)
            marcadorConductor(
              viaje.recogida,
              clave: const Key('conductor-llego'),
              icono: icono,
              hace: 'ya llegó',
              descripcion: '$nombre ya llegó a la recogida',
            )
          else
            marcadorRecogida(viaje.recogida),
          if (viene != null)
            marcadorConductor(
              viene.punto,
              icono: icono,
              hace: sinRed
                  ? horaTexto(viene.hora, de24: _de24)
                  : haceTexto(viene.edad(ahora)),
              tenue: tenue,
              descripcion:
                  '$nombre. $cuandoVisto, ${distanciaTexto(metros)} de la recogida',
            ),
        ],
        hoja: Hoja(
          separacion: Medidas.sm,
          recogidos: aLaVista.length,
          children: [
            ...aLaVista,
            if (sinRed) ?fila,
            if (telefono == null)
              const Nota(
                key: Key('sin-telefono'),
                texto: 'El conductor no tiene un teléfono visible.',
                icono: Icons.phone_disabled,
              )
            else
              TelefonoEscrito(telefono),
            if (apretada) pasos,
          ],
        ),
      ),
    );
  }
}

/// «Yunior ya llegó», con la chapa que hay que buscar.
class _Llego extends StatelessWidget {
  const new({required this.viaje});

  final Viaje viaje;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const Key('ya-llego'),
        padding: const EdgeInsets.all(Medidas.sm),
        decoration: BoxDecoration(
          color: p.exitoSuave,
          borderRadius: BorderRadius.circular(Medidas.radioControl),
          border: Border.all(color: p.exito),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.where_to_vote, size: 24, color: p.exito),
                const SizedBox(width: Medidas.s),
                Expanded(
                  child: Text(
                    '${primerNombre(viaje.nombre)} ya llegó',
                    style: TextStyle(
                      fontSize: Letra.grande,
                      fontWeight: FontWeight.w700,
                      color: p.texto,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Medidas.s),
            Wrap(
              spacing: Medidas.sm,
              runSpacing: Medidas.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (viaje.chapa case final chapa?) Chapa(chapa, pequena: true),
                Text(
                  transporteTexto(viaje),
                  style: TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w700,
                    color: p.texto,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
