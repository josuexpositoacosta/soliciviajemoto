import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart'
    show haceTexto, mayuscula;
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';
import 'package:soliciviajemoto/features/pedidos/compartir_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_cerrado.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// P08 · El viaje acordado, para el cliente: quién viene, cuándo llega, llamarlo, compartirlo, terminarlo y cancelarlo.
///
/// Con la pantalla delante escucha por dónde viene el conductor y si llega, termina o cancela; sin avisos en vivo lo mira
/// cada minuto. Sin red se ve lo último que se supo, y Llamar y SMS funcionan igual.
class ViajePantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ViajePantalla> createState() => _ViajePantallaState();
}

enum _Cierre { terminar, cancelar }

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
  _Cierre? _cerrando;
  PedidoFallido? _fallo;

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

  Future<void> _cerrar(Viaje v, _Cierre como) async {
    if (_cerrando != null) return;
    final terminar = como == _Cierre.terminar;
    final si = await confirmar(
      context,
      titulo: terminar ? '¿Terminó el viaje?' : '¿Cancelar el viaje?',
      detalle: terminar
          ? 'Se guarda como hecho y se avisa a ${primerNombre(v.nombre)}.'
          : '${primerNombre(v.nombre)} ya va a por ti: se le avisará. Para viajar tendrás que pedir otra vez.',
      si: terminar ? 'Sí, terminado' : 'Sí, cancelar',
      no: 'Volver',
      peligro: !terminar,
    );
    if (!si || !mounted || _cerrando != null) return;
    setState(() {
      _cerrando = como;
      _fallo = null;
    });
    final control = ref.read(pedidoEnCursoProvider.notifier);
    try {
      await (terminar ? control.terminar() : control.cancelar());
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    } finally {
      if (mounted) setState(() => _cerrando = null);
    }
  }

  /// Cancelar va aquí para no tocarlo sin querer.
  Future<void> _masOpciones(Viaje v) async {
    final cancelar = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => SingleChildScrollView(
        child: Hoja(
          children: [
            Text('Más opciones', style: Theme.of(context).textTheme.titleLarge),
            EnlaceMapas(
              key: const Key('mapas-recogida'),
              texto: 'Abrir la recogida en tu app de mapas',
              punto: v.recogida,
              nombre: 'Recogida',
            ),
            Boton(
              key: const Key('boton-cancelar-viaje'),
              texto: 'Cancelar viaje',
              tipo: TipoBoton.peligro,
              alPulsar: () => Navigator.of(context).pop(true),
            ),
            Boton(
              texto: 'Volver',
              tipo: TipoBoton.tonal,
              alPulsar: () => Navigator.of(context).pop(false),
            ),
            SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    );
    if ((cancelar ?? false) && mounted) await _cerrar(v, _Cierre.cancelar);
  }

  String _cuandoLlega(EnCurso enCurso, Viaje v) {
    final ahora = ref.read(relojProvider)();
    final nombre = primerNombre(v.nombre);
    String hora(DateTime h) =>
        horaTexto(h, de24: MediaQuery.alwaysUse24HourFormatOf(context));
    if (enCurso.solicitud.hora != null) {
      return 'Te recoge ${diaTexto(v.recogidaEn, ahora).toLowerCase()} a las ${hora(v.recogidaEn)}';
    }
    final min = v.llegaMin;
    if (min == null) return '$nombre va a por ti';
    final llega = v.recogidaEn.add(Duration(minutes: min));
    final falta = (llega.difference(ahora).inSeconds / 60).ceil();
    return falta > 0
        // Con el reloj del teléfono atrasado saldría más de lo que él dijo.
        ? '$nombre llega en ${falta > min ? min : falta} min'
        : '$nombre dijo que llegaba a las ${hora(llega)}';
  }

  /// «A 1,2 km de la recogida · hace 1 min». Sin red, la hora: no se sabe cuándo habrá otra.
  String _porDondeViene(
    ConductorVisto c,
    Viaje v,
    DateTime ahora, {
    required bool sinRed,
  }) {
    final metros = const Distance()(c.punto, v.recogida);
    final donde =
        '${distanciaTexto((metros / 100).round() * 100)} de la recogida';
    return sinRed
        ? 'Visto ${aLasTexto(c.hora, de24: MediaQuery.alwaysUse24HourFormatOf(context))}, $donde'
        : '${mayuscula(donde)} · ${haceTexto(c.edad(ahora))}';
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
    void alInicio() => context.go(Rutas.inicio);
    final viaje = enCurso?.viaje;
    if (enCurso == null || viaje == null) {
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
              error: true,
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
    final telefono = viaje.telefono;
    final llegada = enCurso.llegadaEn;
    final destino = viaje.destinoPunto;
    final ahora = ref.read(relojProvider)();
    final sinRed = _sinDatos || enCurso.fallo != null;
    // Al llegar ya está con él.
    final visto = llegada == null ? enCurso.conductor : null;
    final edad = visto == null
        ? EdadPosicion.caducada
        : EdadPosicion.de(visto.edad(ahora));
    final viene = edad == EdadPosicion.caducada ? null : visto;
    final porDonde = viene == null
        ? null
        : _porDondeViene(viene, viaje, ahora, sinRed: sinRed);
    // Con la letra muy grande no cabe sobre el mapa, y se llevaría también cuándo llega: va en la hoja.
    final letraGrande = MediaQuery.textScalerOf(context).scale(10) > 15;
    final mas = BotonRedondo(
      key: const Key('mas-opciones'),
      icono: Icons.more_horiz,
      descripcion: 'Más opciones',
      grande: true,
      alPulsar: _cerrando != null ? null : () => _masOpciones(viaje),
    );
    return Scaffold(
      body: MapaViaje(
        // Mientras viene, lo que importa es él y la recogida.
        puntos: viene == null
            ? [viaje.recogida, ?destino]
            : [viene.punto, viaje.recogida],
        seguir: viene?.punto,
        control: _hoja,
        alVolver: alInicio,
        estado: llegada != null
            ? null
            : EstadoSobreMapa(
                texto: _cuandoLlega(enCurso, viaje),
                icono: Icons.schedule,
                detalle: letraGrande ? null : porDonde,
              ),
        marcadores: [
          if (destino != null) marcadorDestino(destino),
          marcadorRecogida(viaje.recogida),
          if (viene != null)
            marcadorConductor(
              viene.punto,
              icono: (viaje.tipo ?? TipoTransporte.moto).icono,
              hace: haceTexto(viene.edad(ahora)),
              tenue: edad == EdadPosicion.haceRato,
              descripcion: '${primerNombre(viaje.nombre)}. $porDonde',
            ),
        ],
        hoja: Hoja(
          recogidos: llegada != null ? 3 : 2,
          children: [
            if (llegada != null) _Llego(viaje: viaje, hora: llegada),
            PersonaViaje(viaje: viaje),
            if (telefono != null)
              Contacto(telefono: telefono, principal: true, otro: mas)
            else ...[
              Row(
                children: [
                  const Expanded(
                    child: Nota(
                      texto: 'El conductor no tiene un teléfono visible.',
                      icono: Icons.phone_disabled,
                    ),
                  ),
                  mas,
                ],
              ),
            ],
            if (porDonde != null && letraGrande)
              Nota(
                key: const Key('estado-detalle'),
                texto: porDonde,
                icono: Icons.near_me,
              ),
            if (_fallo case final fallo?)
              ErrorViaje(fallo)
            else if (sinRed)
              const Nota(
                key: Key('viaje-sin-comprobar'),
                texto: 'Sin conexión: puede haber cambiado. Llamar y SMS funcionan sin internet.',
                icono: Icons.cloud_off,
                error: true,
              ),
            if (viene == null &&
                llegada == null &&
                viaje.recogidaEn.difference(ahora) > Cadencia.margenRecogida)
              Nota(
                key: const Key('lo-veras-venir'),
                texto:
                    'Lo verás venir en el mapa desde ${Cadencia.margenRecogida.inMinutes} min antes de la recogida.',
                icono: Icons.map,
              ),
            _Transporte(viaje: viaje),
            Boton(
              key: const Key('boton-compartir'),
              texto: 'Compartir mi viaje',
              tipo: TipoBoton.tonal,
              icono: Icons.share,
              alPulsar: () => compartirViaje(context, ref, viaje),
            ),
            Boton(
              key: const Key('boton-terminar'),
              texto: 'Terminar viaje',
              tipo: TipoBoton.tonal,
              icono: Icons.check,
              cargando: _cerrando != null,
              alPulsar: _cerrando != null
                  ? null
                  : () => _cerrar(viaje, _Cierre.terminar),
            ),
            Ruta(
              recogida: viaje.referencia ?? 'Donde confirmaste al pedir',
              destino: viaje.destino,
            ),
            if (viaje.nota case final nota?)
              Nota(texto: nota, icono: Icons.sticky_note_2),
            if (telefono != null) TelefonoEscrito(telefono),
          ],
        ),
      ),
    );
  }
}

/// «Tu conductor ya llegó»: lo primero de la hoja, para que se vea a cualquier altura.
class _Llego extends StatelessWidget {
  const new({required this.viaje, required this.hora});

  final Viaje viaje;
  final DateTime hora;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final desde = horaTexto(
      hora,
      de24: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return Semantics(
      liveRegion: true,
      container: true,
      child: Tarjeta(
        key: const Key('ya-llego'),
        color: p.exitoSuave,
        borde: p.exito,
        child: Row(
          children: [
            Icon(Icons.where_to_vote, size: 32, color: p.exito),
            const SizedBox(width: Medidas.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tu conductor ya llegó',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: Medidas.xxs),
                  Text(
                    [
                      'Te espera desde las $desde',
                      if (viaje.chapa case final chapa?)
                        'Busca la chapa $chapa.',
                    ].join(' '),
                    style: const TextStyle(fontSize: Letra.cuerpo),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Transporte extends StatelessWidget {
  const new({required this.viaje});

  final Viaje viaje;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Tarjeta(
      color: p.superficieAlta,
      child: Wrap(
        spacing: Medidas.m,
        runSpacing: Medidas.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (viaje.chapa case final chapa?) Chapa(chapa),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Busca este transporte',
                style: TextStyle(
                  fontSize: Letra.mini,
                  fontWeight: FontWeight.w600,
                  color: p.tenue,
                ),
              ),
              const SizedBox(height: Medidas.xxs),
              Text(
                [
                  ?viaje.tipo?.nombre,
                  ?viaje.marca,
                  ?viaje.color?.toLowerCase(),
                ].join(' · '),
                style: const TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
