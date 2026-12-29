import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart' show MarcadorMapa;
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart' show Hoja;
import 'package:soliciviajemoto/features/archivo/apuntar_cobrado.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_conductor.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/entregar_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/entregas.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/mi_dia.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';
import 'package:soliciviajemoto/features/rutas/fila_camino.dart';
import 'package:soliciviajemoto/features/rutas/rutas.dart' show rutasProvider;
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// Un viaje conseguido, para el conductor: ir a la recogida, «Ya llegué» y «Terminar viaje». Una acción principal cada vez.
/// Al inicio del conductor le toca escuchar si el cliente cancela.
///
/// En un domicilio: recogerlo, llevarlo y entregarlo. No se termina: se entrega.
///
/// El camino sale del teléfono y su posición, del GPS mientras mira la pantalla: nada de esto usa la red. Al moverse solo
/// cambian el mapa y la línea de los minutos.
class ViajeConductorPantalla extends ConsumerStatefulWidget {
  const new({required this.solicitudId, super.key});

  final String solicitudId;

  @override
  ConsumerState<ViajeConductorPantalla> createState() =>
      _ViajeConductorPantallaState();
}

enum _Accion { llegar, terminar, cancelar }

class _ViajeConductorPantallaState extends ConsumerState<ViajeConductorPantalla>
    with EnPrimerPlano {
  /// A más de esto de la recogida, «Ya llegué» pregunta antes. Amplio: la última posición puede ser de hace unos minutos.
  static const _lejos = 500;

  static const _cadaPaso = Duration(seconds: 5);
  static const _metrosPaso = 10;

  late final Camino _camino;
  final _tu = ValueNotifier<MarcadorMapa?>(null);

  /// El GPS está encendido y aún no se sabe dónde está.
  final _buscaTu = ValueNotifier<bool>(false);
  bool _escuchando = false;
  LecturaGps? _yo;
  StreamSubscription<LecturaGps>? _pasos;

  /// En qué va. null hasta leerlo del teléfono: el camino espera, que cambia con él.
  TipoTransporte? _tipo;

  _Accion? _haciendo;
  (_Accion, PedidoFallido)? _fallo;

  /// El que acaba de terminar aquí.
  Viaje? _terminado;

  /// Por qué deja el domicilio: para reintentarlo sin volver a preguntar.
  MotivoNoLlevar? _porQueNo;

  /// Ya va hacia el destino y no a la recogida.
  static bool _alDestino(Viaje? v) =>
      (v?.domicilio == null ? v?.llegadaEn : v?.domicilio?.recogidoEn) != null;

  @override
  void initState() {
    super.initState();
    // Aquí y no al usarlo: un domicilio entregado no lo usa, y al cerrar ya no se puede crear.
    _camino = Camino(ref.read(rutasProvider), reloj: ref.read(relojProvider));
    unawaited(_leerTipo());
    ref
      ..listenManual(
        compartirPosicionProvider.select((e) => e.lectura),
        fireImmediately: true,
        (_, lectura) {
          if (lectura != null) _moverme(lectura);
        },
      )
      ..listenManual(
        conductorProvider.select((e) {
          final v = e.viaje(widget.solicitudId);
          return (v?.recogida, v?.destinoPunto, _alDestino(v));
        }),
        (_, _) => _ir(),
      );
  }

  /// De la copia del teléfono: preguntarlo gastaría datos.
  Future<void> _leerTipo() async {
    final usuario = ref.read(usuarioConPerfilProvider);
    final copia = usuario == null
        ? null
        : await ref.read(copiaLocalProvider).leer(usuario, ParteCopia.vehiculo);
    _tipo =
        TipoTransporte.values
            .where((t) => t.name == copia?['tipo'])
            .firstOrNull ??
        TipoTransporte.moto;
    _ir();
  }

  @override
  void alCambiarPlano({required bool visible}) {
    unawaited(_pasos?.cancel());
    // Con el domicilio entregado no hay mapa que mover.
    _escuchando =
        visible &&
        !(ref.read(entregasProvider)[widget.solicitudId]?.cerrado ?? false);
    // No pide permiso: si no lo hay, vale la posición del turno.
    _pasos = !_escuchando
        ? null
        : ref
              .read(gpsProvider)
              .moverse(cada: _cadaPaso, metros: _metrosPaso)
              .listen(
                _moverme,
                onError: (Object _) {
                  _escuchando = false;
                  _ir();
                },
              );
    _ir();
  }

  void _moverme(LecturaGps lectura) {
    _yo = lectura;
    _ir();
  }

  /// Después: avisa a otros widgets, y no se puede mientras se construyen.
  void _ir() => scheduleMicrotask(() {
    if (!mounted) return;
    final yo = _yo;
    if (yo != null && _tu.value?.punto != yo.punto) {
      _tu.value = marcadorTu(yo.punto);
    }
    _buscaTu.value = _escuchando && yo == null;
    final v = ref.read(conductorProvider).viaje(widget.solicitudId);
    final tipo = _tipo;
    if (v == null || tipo == null) return;
    _camino.ir(
      desde: yo?.punto,
      hasta: _alDestino(v) ? v.destinoPunto : v.recogida,
      tipo: tipo,
      precision: yo?.precision ?? 0,
    );
  });

  @override
  void dispose() {
    unawaited(_pasos?.cancel());
    _camino.cerrar();
    _tu.dispose();
    _buscaTu.dispose();
    super.dispose();
  }

  /// Hace [accion] sin dejar que un segundo toque la repita. true si salió.
  Future<bool> _hacer(_Accion accion, Future<void> Function() que) async {
    if (_haciendo != null) return false;
    setState(() {
      _haciendo = accion;
      _fallo = null;
    });
    try {
      await que();
      return true;
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = (accion, e));
      return false;
    } finally {
      if (mounted) setState(() => _haciendo = null);
    }
  }

  /// De su última posición a la recogida; 0 si no se sabe dónde está.
  double _metros(Viaje v) {
    final yo = _yo?.punto;
    return yo == null ? 0 : const Distance()(yo, v.recogida);
  }

  String _lejosTexto(double metros) =>
      distanciaTexto((metros / 100).round() * 100);

  /// Está cerca de la recogida, o dice que sí aunque su posición diga que no.
  Future<bool> _enLaRecogida(Viaje v) async {
    final metros = _metros(v);
    if (metros <= _lejos) return true;
    final dijo = await confirmar(
      context,
      titulo: '¿Ya llegaste?',
      detalle:
          'Según tu última ubicación, estás ${_lejosTexto(metros)} de la recogida. '
          'Al confirmar, avisamos a ${primerNombre(v.nombre)}.',
      si: 'Sí, ya llegué',
      no: 'Todavía no',
      peligro: false,
    );
    return dijo && mounted;
  }

  /// [preguntar] en false: ya dijo que sí y solo se repite.
  Future<void> _llegar(Viaje v, {bool preguntar = true}) async {
    if (preguntar && !await _enLaRecogida(v)) return;
    await _hacer(
      _Accion.llegar,
      () => ref.read(conductorProvider.notifier).llegar(v),
    );
  }

  /// [preguntar] en false: ya dijo que sí y solo se repite.
  Future<void> _cerrar(Viaje v, Cierre como, {bool preguntar = true}) async {
    if (preguntar) {
      final nombre = primerNombre(v.nombre);
      final si = await confirmarCierre(
        context,
        como,
        aviso: como == Cierre.terminar
            ? 'Se guarda como hecho y se avisa a $nombre.'
            : '$nombre te espera: se le avisará para que pida otra vez.',
      );
      if (!si || !mounted) return;
    }
    final control = ref.read(conductorProvider.notifier);
    if (como == Cierre.terminar) {
      await _hacer(_Accion.terminar, () async {
        await control.terminar(v);
        _terminado = v;
      });
    } else {
      final hecho = await _hacer(_Accion.cancelar, () => control.cancelar(v));
      if (hecho && mounted) context.go(Rutas.inicio);
    }
  }

  Future<void> _masOpciones(Viaje v) async {
    final llego = v.llegadaEn != null;
    final destino = v.destinoPunto;
    final que = await masOpciones(
      context,
      viaje: v,
      recogida: v.referencia ?? 'El cliente no dio referencia',
      // Tras «Ya llegué» es el botón principal.
      terminar: llego ? null : 'Si ya está en su destino',
      mapas: [
        if (!llego)
          EnlaceMapas(
            key: const Key('mapas-recogida'),
            texto: 'Abrir en mi app de mapas',
            punto: v.recogida,
            nombre: 'Recogida',
          )
        else if (destino != null)
          EnlaceMapas(
            key: const Key('mapas-destino'),
            texto: 'Abrir en mi app de mapas',
            punto: destino,
            nombre: v.destino ?? 'Destino',
          ),
      ],
    );
    if (que != null && mounted) await _cerrar(v, que);
  }

  /// Pregunta siempre: después nadie puede cancelar. Sin internet se guarda y se manda después: no hay nada que esperar.
  Future<void> _recoger(Viaje v) async {
    final metros = _metros(v);
    final dijo = await confirmar(
      context,
      titulo: '¿Ya tienes el paquete?',
      detalle:
          '${metros > _lejos ? 'Según tu última ubicación, estás ${_lejosTexto(metros)} de la recogida. ' : ''}'
          'Después de confirmar, ni tú ni ${primerNombre(v.nombre)} podrán cancelar el domicilio.',
      si: 'Sí, ya lo tengo',
      no: 'Todavía no',
      peligro: false,
    );
    if (!dijo || !mounted) return;
    await ref.read(entregasProvider.notifier).recogido(v);
  }

  Future<void> _dejar(Viaje v, {bool preguntar = true}) async {
    if (preguntar) {
      _porQueNo = await preguntarPorQueNo(
        context,
        nombre: primerNombre(v.nombre),
      );
    }
    final motivo = _porQueNo;
    if (motivo == null || !mounted) return;
    final hecho = await _hacer(
      _Accion.cancelar,
      () => ref.read(conductorProvider.notifier).cancelar(v, motivo: motivo),
    );
    if (hecho && mounted) context.go(Rutas.inicio);
  }

  void _volver() => Navigator.of(context).canPop()
      ? Navigator.of(context).pop()
      : context.go(Rutas.inicio);

  /// La recogida es a una hora que aún no llega.
  bool _quedaron(Viaje v) =>
      v.llegadaEn == null &&
      v.recogidaEn.isAfter(
        ref.read(relojProvider)().add(const Duration(minutes: 1)),
      );

  String _cuando(Viaje v) {
    final ahora = ref.read(relojProvider)();
    if (v.llegadaEn case final hora?) {
      final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
      return 'Lo sabe desde ${aLasTexto(hora, de24: de24).substring(2)}';
    }
    return _quedaron(v)
        ? 'Recogida: ${cuandoTexto(context, v.recogidaEn, ahora)}'
        : v.llegaMin == null
        ? 'Te espera ahora'
        : 'Dijiste que llegas en ${v.llegaMin} min';
  }

  @override
  Widget build(BuildContext context) {
    final (v, sinRed, noticia) = ref.watch(
      conductorProvider.select(
        (e) => (e.viaje(widget.solicitudId), e.falloViajes, e.noticia),
      ),
    );
    final entrega = ref.watch(
      entregasProvider.select((e) => e[widget.solicitudId]),
    );
    if (_terminado case final hecho?) return _Terminado(hecho);
    if (entrega != null && entrega.cerrado) return DomicilioEntregado(entrega);
    if (v?.domicilio case final d?) {
      return _conDomicilio(v!, d, entrega, sinRed: sinRed);
    }
    if (v != null) return _conViaje(v, sinRed: sinRed);
    return PantallaConPie(
      cabecera: const Cabecera(titulo: 'Tu viaje'),
      cuerpo: [
        // Lo está cerrando él: no es noticia.
        if (_haciendo == null)
          Nota(
            key: const Key('viaje-ya-no'),
            texto: noticia ?? 'Este viaje ya no está en curso.',
            icono: Icons.info,
          ),
      ],
      pie: [
        Boton(
          key: const Key('boton-al-inicio'),
          texto: 'Ver solicitudes',
          alPulsar: () {
            ref.read(conductorProvider.notifier).olvidarNoticia();
            context.go(Rutas.inicio);
          },
        ),
      ],
    );
  }

  Widget _conViaje(Viaje v, {required bool sinRed}) {
    final nombre = primerNombre(v.nombre);
    final telefono = v.telefono;
    final llego = v.llegadaEn != null;
    final destino = v.destinoPunto;
    final pasos = PasosViaje(paso: llego ? 1 : 0);
    final fila = llego && destino == null
        ? null
        : FilaCamino(
            _camino.resumen,
            alLlegar: llego ? 'estás en el destino' : 'estás en la recogida',
            sinCamino: 'Buscando dónde estás…',
          );
    final persona = PersonaViaje(viaje: v, detalle: _cuando(v));
    final acciones = AccionesViaje(
      viaje: v,
      alMas: _haciendo != null ? null : () => _masOpciones(v),
    );
    final principal = llego ? _Accion.terminar : _Accion.llegar;
    final avisos = [
      if (_quedaron(v)) ?notaHoraCuba(ref.read(relojProvider)()),
      if (_haciendo case final accion? when accion != principal)
        CerrandoViaje(
          accion == _Accion.cancelar ? Cierre.cancelar : Cierre.terminar,
        ),
      if (_fallo case (final accion, final fallo)) ...[
        ErrorViaje(
          accion == _Accion.llegar && fallo.dudoso
              ? 'Puede que $nombre aún no lo sepa. Reintenta${telefono == null ? '' : ' o llama'}.'
              : falloTexto(fallo),
        ),
        // Lo que se pidió desde «Más»: el botón principal sigue siendo el suyo.
        if (accion != principal && fallo.dudoso)
          Boton(
            key: const Key('boton-reintentar'),
            texto: accion == _Accion.cancelar
                ? 'Reintentar cancelar'
                : 'Reintentar terminar',
            icono: Icons.refresh,
            tipo: TipoBoton.tonal,
            alPulsar: () => _cerrar(
              v,
              accion == _Accion.cancelar ? Cierre.cancelar : Cierre.terminar,
              preguntar: false,
            ),
          ),
      ] else if (sinRed)
        NotaSinRed(conTelefono: telefono != null),
    ];
    final donde = llego
        ? v.destino ?? 'Pregunta a dónde va'
        : v.referencia ?? 'No dio referencia de la recogida';
    final enHoja = detalleEnHoja(context, donde, Icons.place);
    final boton = _principal(v, principal, nombre);
    final acordar = v.precio != null
        ? null
        : Nota(
            key: const Key('acordar-precio'),
            texto: 'Acuerda el precio con $nombre antes de que suba.',
            icono: Icons.handshake,
            tono: TonoNota.aviso,
          );
    final aLaVista = hojaApretada(context)
        ? [boton, ...avisos, ?enHoja, ?fila, acciones, ?acordar, persona, pasos]
        // Si algo falló, lo que importa es repetirlo o llamar.
        : _fallo != null
        ? [pasos, ...avisos, boton, acciones, ?enHoja, ?fila, persona, ?acordar]
        : [
            pasos,
            ...avisos,
            ?enHoja,
            ?fila,
            persona,
            ?acordar,
            boton,
            acciones,
          ];
    return Scaffold(
      body: MapaViaje(
        puntos: [if (llego && destino != null) destino else v.recogida],
        encuadre: llego,
        movil: _tu,
        buscando: _buscaTu,
        trazo: _camino.trazo,
        alVolver: _volver,
        ayuda: const BotonAyuda(guia: guiaViajeConductor),
        estado: tarjetaViaje(
          context,
          titulo: llego ? 'Lleva a $nombre' : 'Recoge a $nombre',
          detalle: donde,
        ),
        marcadores: [
          if (llego && destino != null)
            marcadorMeta(destino)
          else ...[
            if (destino != null) marcadorDestino(destino),
            marcadorRecogida(v.recogida),
          ],
        ],
        hoja: Hoja(
          separacion: Medidas.sm,
          recogidos: aLaVista.length,
          children: [
            ...aLaVista,
            if (telefono == null)
              const Nota(
                key: Key('sin-telefono'),
                texto: 'El cliente no dejó su teléfono, pero él tiene el tuyo y puede llamarte.',
                icono: Icons.phone_disabled,
              ),
            if (v.nota case final nota?)
              Nota(texto: nota, icono: Icons.sticky_note_2),
            if (!llego)
              Nota(
                key: const Key('te-ve-venir'),
                texto:
                    '$nombre te ve venir en su mapa desde ${Cadencia.margenRecogida.inMinutes} min antes de la '
                    'recogida y hasta que toques «Ya llegué».',
                icono: Icons.visibility,
              ),
            if (telefono != null) TelefonoEscrito(telefono),
          ],
        ),
      ),
    );
  }

  /// Recogerlo y llevarlo: una acción principal cada vez, como en un viaje.
  Widget _conDomicilio(
    Viaje v,
    Domicilio d,
    EntregaLocal? entrega, {
    required bool sinRed,
  }) {
    final manda = primerNombre(v.nombre);
    final lleva = _alDestino(v);
    final destino = v.destinoPunto;
    final telefono = lleva ? d.telefono : v.telefono;
    final aQuien = lleva ? d.aQuien : manda;
    final dejando = _haciendo != null;
    final pasos = PasosViaje(
      paso: lleva ? 1 : 0,
      pasos: const ['Recoger', 'En camino', 'Entrega'],
    );
    final fila = lleva && destino == null
        ? null
        : FilaCamino(
            _camino.resumen,
            alLlegar: lleva ? 'estás en la entrega' : 'estás en la recogida',
            sinCamino: 'Buscando dónde estás…',
          );
    final persona = PersonaViaje(
      viaje: v,
      recibe: lleva ? d.recibe ?? d.aQuien : null,
      detalle: lleva ? 'Recibe el paquete' : 'Lo manda · ${_cuando(v)}',
    );
    final punto = lleva ? destino : v.recogida;
    final acciones = FilaAcciones(
      acciones: [
        if (telefono != null) ...[
          AccionRedonda(
            clave: const Key('boton-llamar'),
            icono: Icons.call,
            texto: 'Llamar',
            descripcion: 'Llamar a $aQuien',
            tono: TonoRedondo.exito,
            alPulsar: () => contactar(
              context,
              ref,
              Medio.llamada,
              telefono,
              origen: null,
            ),
          ),
          if (lleva)
            AccionRedonda(
              clave: const Key('boton-sms'),
              icono: Icons.sms,
              texto: 'SMS',
              descripcion: 'Enviar SMS a $aQuien',
              alPulsar: () => contactar(
                context,
                ref,
                Medio.sms,
                telefono,
                origen: null,
              ),
            ),
        ],
        if (punto != null)
          AccionRedonda(
            clave: const Key('como-llegar'),
            icono: Icons.directions,
            texto: 'Cómo llegar',
            descripcion: 'Cómo llegar, en tu app de mapas',
            alPulsar: () => comoLlegar(
              context,
              ref,
              punto,
              lleva ? v.destino ?? 'Entrega' : 'Recogida',
            ),
          ),
        if (!lleva)
          AccionRedonda(
            clave: const Key('no-lo-llevo'),
            icono: Icons.close,
            texto: 'No lo llevo',
            alPulsar: dejando ? null : () => _dejar(v),
          ),
      ],
    );
    final avisos = [
      if (dejando) const CerrandoViaje(Cierre.cancelar, domicilio: true),
      if (_fallo case (_, final fallo)) ...[
        ErrorViaje(falloTexto(fallo)),
        if (fallo.dudoso && !lleva)
          Boton(
            key: const Key('boton-reintentar'),
            texto: 'Reintentar dejarlo',
            icono: Icons.refresh,
            tipo: TipoBoton.tonal,
            alPulsar: () => _dejar(v, preguntar: false),
          ),
      ] else if (entrega?.rechazo == Rechazo.pronto && !lleva)
        Nota(
          key: const Key('aun-es-pronto'),
          texto:
              'Aún es pronto: la recogida es ${enMedio(cuandoTexto(context, v.recogidaEn, ref.read(relojProvider)()))}. '
              'Toca «Ya tengo el paquete» cuando lo tengas.',
          icono: Icons.schedule,
          tono: TonoNota.error,
        )
      else if (sinRed)
        const Nota(
          key: Key('domicilio-sin-red'),
          texto: 'Sin internet puedes seguir: lo que toques se guarda y se manda solo.',
          icono: Icons.cloud_off,
          tono: TonoNota.aviso,
        ),
      if (entrega != null && !ref.read(entregasProvider.notifier).escrito)
        const NotaSinGuardar(),
    ];
    final donde = lleva
        ? v.destino ?? 'Pregunta la dirección a ${d.aQuien}'
        : v.referencia ?? 'No dio referencia de la recogida';
    final enHoja = detalleEnHoja(context, donde, Icons.place);
    final boton = lleva
        ? Boton(
            key: const Key('boton-entregar'),
            texto: 'Ya llegué: entregar',
            icono: Icons.check_circle,
            alPulsar: () => EntregarPantalla.abrir(context, v),
          )
        : Boton(
            key: const Key('boton-ya-lo-tengo'),
            texto: 'Ya tengo el paquete',
            inicio: const DibujoPropio(IconoPropio.recoger, lado: 22),
            alPulsar: dejando ? null : () => _recoger(v),
          );
    final cuenta = lleva
        ? QueHacerAlEntregar(v, key: const Key('que-cobrar'))
        : Nota(texto: d.resumen, icono: iconoDeClave(d.icono));
    final aLaVista = hojaApretada(context)
        ? [boton, ...avisos, ?enHoja, ?fila, acciones, cuenta, persona, pasos]
        : [
            pasos,
            ...avisos,
            ?enHoja,
            ?fila,
            persona,
            cuenta,
            boton,
            acciones,
          ];
    return Scaffold(
      body: MapaViaje(
        puntos: [punto ?? v.recogida],
        encuadre: lleva,
        movil: _tu,
        buscando: _buscaTu,
        trazo: _camino.trazo,
        alVolver: _volver,
        ayuda: const BotonAyuda(guia: guiaDomicilioConductor),
        estado: tarjetaViaje(
          context,
          titulo: lleva ? 'Llévalo a ${d.aQuien}' : 'Ve a recogerlo',
          detalle: donde,
        ),
        marcadores: [
          if (lleva && destino != null)
            marcadorMeta(destino)
          else ...[
            if (destino != null) marcadorDestino(destino),
            marcadorRecogida(v.recogida, paquete: true),
          ],
        ],
        hoja: Hoja(
          separacion: Medidas.sm,
          recogidos: aLaVista.length,
          children: [
            ...aLaVista,
            if (v.precio == null && !lleva)
              Nota(
                key: const Key('acordar-precio'),
                texto: 'Acuerda el precio del envío con $manda antes de llevártelo.',
                icono: Icons.handshake,
                tono: TonoNota.aviso,
              ),
            if (v.nota case final nota?)
              Nota(texto: nota, icono: Icons.sticky_note_2),
            Nota(
              key: const Key('te-ve-venir'),
              texto: lleva
                  ? '$manda te ve en su mapa hasta que lo entregues.'
                  : '$manda te ve en su mapa desde ${Cadencia.margenRecogida.inMinutes} min antes de la recogida y hasta '
                        'que lo entregues.',
              icono: Icons.visibility,
            ),
            if (v.telefono case final suyo? when lleva)
              EnlaceAccion(
                key: const Key('llamar-manda'),
                texto: 'Llamar a $manda, que lo manda',
                icono: Icons.call,
                alPulsar: () => contactar(
                  context,
                  ref,
                  Medio.llamada,
                  suyo,
                  origen: null,
                ),
              ),
            if (telefono != null) TelefonoEscrito(telefono),
          ],
        ),
      ),
    );
  }

  /// La única acción principal: «Ya llegué» y después «Terminar viaje». Si no se sabe si salió, «Reintentar».
  Widget _principal(Viaje v, _Accion accion, String nombre) {
    final haciendo = _haciendo == accion;
    final repetir = switch (_fallo) {
      (final que, final fallo) => que == accion && fallo.dudoso,
      null => false,
    };
    final (clave, texto, enviando, icono) = accion == _Accion.llegar
        ? (
            'boton-ya-llegue',
            'Ya llegué',
            'Avisando a $nombre…',
            Icons.check_circle,
          )
        : (
            'boton-terminar',
            'Terminar viaje',
            'Terminando el viaje…',
            Icons.check,
          );
    return Boton(
      key: Key(clave),
      texto: haciendo
          ? enviando
          : repetir
          ? 'Reintentar'
          : texto,
      icono: repetir ? Icons.refresh : icono,
      cargando: haciendo,
      alPulsar: _haciendo != null
          ? null
          : accion == _Accion.llegar
          ? () => _llegar(v, preguntar: !repetir)
          : () => _cerrar(v, Cierre.terminar, preguntar: !repetir),
    );
  }
}

/// Recién terminado: lo que le pagan y lo que lleva hoy.
class _Terminado extends ConsumerWidget {
  const new(this.viaje);

  final Viaje viaje;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dia = ref.watch(miDiaProvider);
    // Hasta que se renueve no cuenta este viaje.
    final hoy = dia.cargando || dia.fallo != null
        ? null
        : dia.hoy(ref.read(relojProvider)());
    final conLicencia = ref.watch(licenciaProvider).vale;
    return PantallaConPie(
      cuerpo: [
        ViajeTerminado(
          viaje: viaje,
          detalle: 'Con ${viaje.nombre}',
          etiquetaPrecio: 'Te paga',
          sinPrecio: ApuntarCobrado(solicitudId: viaje.id),
        ),
        if (hoy != null && hoy.viajes > 0) ...[
          const SizedBox(height: Medidas.sm),
          Nota(
            key: const Key('hoy-llevas'),
            texto: hoy.cantidades.isEmpty
                ? 'Hoy llevas ${viajesTexto(hoy.viajes)}.'
                : 'Hoy llevas ${viajesTexto(hoy.viajes)} y ${hoy.cantidades.join(' + ')}.',
            icono: Icons.account_balance_wallet,
          ),
        ],
      ],
      pie: [
        Boton(
          key: const Key('boton-al-inicio'),
          texto: conLicencia ? 'Ver solicitudes' : 'Listo',
          icono: conLicencia ? Icons.notifications : Icons.check,
          alPulsar: () => context.go(Rutas.inicio),
        ),
        if (conLicencia) ...[
          const SizedBox(height: Medidas.s),
          Boton(
            key: const Key('ver-mi-dia'),
            texto: 'Ver mi día',
            icono: Icons.today,
            tipo: TipoBoton.tonal,
            alPulsar: () {
              final router = GoRouter.of(context)..go(Rutas.inicio);
              unawaited(router.push(Rutas.miDia));
            },
          ),
        ],
      ],
    );
  }
}
