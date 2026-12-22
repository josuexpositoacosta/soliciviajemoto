import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que tarda en caducar una solicitud (lo fija el servidor).
const duracionPedido = Duration(minutes: 30);

/// El pedido abierto o el viaje asignado del cliente.
class EnCurso {
  const new({
    required this.solicitud,
    required this.caduca,
    this.viaje,
    this.conductoresCerca,
  });

  final Solicitud solicitud;

  /// Cuándo caduca SEGÚN EL RELOJ DEL TELÉFONO, que puede ir mal: recién pedido son 30 min desde ahora.
  final DateTime caduca;

  /// Los datos del conductor, si ya se aceptó una oferta y se han pedido.
  final Viaje? viaje;

  /// Solo se sabe al pedir.
  final int? conductoresCerca;

  bool get abierta => solicitud.estado == EstadoSolicitud.abierta;

  bool get asignada => solicitud.estado == EstadoSolicitud.asignada;

  EnCurso con({Solicitud? solicitud, Viaje? viaje}) => EnCurso(
    solicitud: solicitud ?? this.solicitud,
    caduca: caduca,
    viaje: viaje ?? this.viaje,
    conductoresCerca: conductoresCerca,
  );
}

/// Una consulta al abrir la app; después lo mantienen al día las pantallas de pedir, ofertas y viaje.
class PedidoEnCursoControl extends AsyncNotifier<EnCurso?> {
  bool _cambiado = false;
  bool _porAbrir = false;

  @override
  Future<EnCurso?> build() async {
    _cambiado = false;
    _porAbrir = false;
    final id = ref.watch(usuarioConPerfilProvider);
    final cliente = ref.watch(
      perfilProvider.select((p) => p.value?.rol == Rol.cliente),
    );
    if (id == null || !cliente) return null;
    final s = await ref.read(pedidosRepositorioProvider).solicitudEnCurso();
    // Si mientras tanto se pidió un viaje, manda lo nuevo.
    if (_cambiado) return state.value;
    if (s == null) return null;
    _porAbrir = s.estado == EstadoSolicitud.abierta;
    return EnCurso(solicitud: s, caduca: s.caducaEn);
  }

  /// true una sola vez, si al abrir la app había un pedido abierto: hay que volver a sus ofertas.
  bool tomarPorAbrir() {
    final abrir = _porAbrir;
    _porAbrir = false;
    return abrir;
  }

  void poner(EnCurso? nuevo) {
    _cambiado = true;
    _porAbrir = false;
    state = AsyncData(nuevo);
  }

  /// Vuelve a leer la solicitud (y el viaje, si ya tiene conductor). Lanza [PedidoFallido].
  Future<EnCurso?> recomprobar() async {
    final actual = state.value;
    if (actual == null) return null;
    final repo = ref.read(pedidosRepositorioProvider);
    final s = await repo.solicitud(actual.solicitud.id);
    var nuevo = s == null ? null : actual.con(solicitud: s);
    if (nuevo != null && nuevo.asignada && nuevo.viaje == null) {
      final viajes = await repo.viajesActuales();
      final suyo = viajes.where((v) => v.id == s!.id).firstOrNull;
      nuevo = nuevo.con(viaje: suyo);
    }
    // Pudo cancelarse o pedirse otro mientras se consultaba.
    if (!ref.mounted || state.value?.solicitud.id != actual.solicitud.id) {
      return null;
    }
    poner(nuevo);
    return nuevo;
  }
}

final pedidoEnCursoProvider =
    AsyncNotifierProvider<PedidoEnCursoControl, EnCurso?>(
      PedidoEnCursoControl.new,
      // Sin reintentos solos: se vuelve a mirar al volver a la app.
      retry: (_, _) => null,
    );

/// «Pedir»: a las ofertas si ya hay un pedido abierto; si no, al formulario.
void abrirPedido(BuildContext context, WidgetRef ref) {
  final abierto = ref.read(pedidoEnCursoProvider).value?.abierta ?? false;
  context.push(abierto ? Rutas.ofertas : Rutas.pedir).ignore();
}

/// En el inicio del cliente: vuelve a las ofertas al reabrir la app con un pedido abierto, y deja una tarjeta para
/// entrar en el pedido o en el viaje. Sin nada en curso no ocupa sitio.
class AvisoPedidoEnCurso extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AvisoPedidoEnCurso> createState() => _AvisoPedidoEnCursoState();
}

class _AvisoPedidoEnCursoState extends ConsumerState<AvisoPedidoEnCurso> {
  late final AppLifecycleListener _ciclo;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(
      onResume: () {
        // Al abrir no había red: se mira ahora.
        if (ref.read(pedidoEnCursoProvider).hasError) {
          ref.invalidate(pedidoEnCursoProvider);
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _volver());
  }

  @override
  void dispose() {
    _ciclo.dispose();
    super.dispose();
  }

  void _volver() {
    if (!mounted || ref.read(pedidoEnCursoProvider).value == null) return;
    // Solo si el inicio está a la vista: no se interrumpe a quien ya está en otra pantalla.
    final aLaVista = ModalRoute.of(context)?.isCurrent ?? true;
    final abrir = ref.read(pedidoEnCursoProvider.notifier).tomarPorAbrir();
    if (abrir && aLaVista) context.push(Rutas.ofertas).ignore();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      pedidoEnCursoProvider,
      (_, _) => WidgetsBinding.instance.addPostFrameCallback((_) => _volver()),
    );
    final enCurso = ref.watch(pedidoEnCursoProvider).value;
    if (enCurso == null || !(enCurso.abierta || enCurso.asignada)) {
      return const SizedBox.shrink();
    }
    final p = Paleta.de(context);
    final caducado =
        enCurso.abierta && !enCurso.caduca.isAfter(ref.read(relojProvider)());
    final (icono, titulo, detalle) = enCurso.asignada
        ? (Icons.handshake, 'Tienes un viaje acordado', 'Ver el conductor')
        : caducado
        ? (Icons.timer_off, 'Tu pedido caducó', 'Volver a pedir')
        : (Icons.sell, 'Tienes un pedido abierto', 'Ver las ofertas');
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    return Padding(
      padding: const EdgeInsets.only(top: Medidas.s),
      child: Semantics(
        button: true,
        child: Material(
          color: p.primarioSuave,
          borderRadius: radio,
          child: InkWell(
            key: const Key('pedido-en-curso'),
            borderRadius: radio,
            onTap: () => context
                .push(enCurso.asignada ? Rutas.viaje : Rutas.ofertas)
                .ignore(),
            child: Padding(
              padding: const EdgeInsets.all(Medidas.m),
              child: Row(
                children: [
                  IconoCirculo(icono: icono),
                  const SizedBox(width: Medidas.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titulo,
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
                  Icon(Icons.chevron_right, color: p.tenue),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
