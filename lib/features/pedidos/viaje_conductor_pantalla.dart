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
import 'package:soliciviajemoto/core/ui/estado_viaje.dart' show PasosViaje;
import 'package:soliciviajemoto/core/ui/viaje.dart' show Hoja;
import 'package:soliciviajemoto/features/archivo/apuntar_cobrado.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/mi_dia.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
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

  late final _camino = Camino(
    ref.read(rutasProvider),
    reloj: ref.read(relojProvider),
  );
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

  @override
  void initState() {
    super.initState();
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
          return (v?.recogida, v?.destinoPunto, v?.llegadaEn != null);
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
    _escuchando = visible;
    // No pide permiso: si no lo hay, vale la posición del turno.
    _pasos = !visible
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
      hasta: v.llegadaEn == null ? v.recogida : v.destinoPunto,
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

  /// [preguntar] en false: ya dijo que sí y solo se repite.
  Future<void> _llegar(Viaje v, {bool preguntar = true}) async {
    final yo = _yo?.punto;
    final metros = yo == null ? 0 : const Distance()(yo, v.recogida);
    if (preguntar && metros > _lejos) {
      final si = await confirmar(
        context,
        titulo: '¿Ya llegaste?',
        detalle:
            'Según tu última ubicación, estás ${distanciaTexto((metros / 100).round() * 100)} de la recogida. '
            'Al confirmar, avisamos a ${primerNombre(v.nombre)}.',
        si: 'Sí, ya llegué',
        no: 'Todavía no',
        peligro: false,
      );
      if (!si || !mounted) return;
    }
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

  void _volver() => Navigator.of(context).canPop()
      ? Navigator.of(context).pop()
      : context.go(Rutas.inicio);

  String _cuando(Viaje v) {
    final ahora = ref.read(relojProvider)();
    if (v.llegadaEn case final hora?) {
      final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
      return 'Lo sabe desde ${aLasTexto(hora, de24: de24).substring(2)}';
    }
    return v.recogidaEn.isAfter(ahora.add(const Duration(minutes: 1)))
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
    if (_terminado case final hecho?) return _Terminado(hecho);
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
