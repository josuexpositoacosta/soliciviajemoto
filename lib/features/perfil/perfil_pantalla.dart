import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/actualizar/aviso_version.dart';
import 'package:soliciviajemoto/features/actualizar/pasar_app.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/confirmar_salir.dart';
import 'package:soliciviajemoto/features/auxilio/ayudar_pantalla.dart';
import 'package:soliciviajemoto/features/conductores/visibilidad_vista.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/invitar/invitar.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/mi_licencia_pantalla.dart';
import 'package:soliciviajemoto/features/niveles/nivel.dart';
import 'package:soliciviajemoto/features/numero/numero.dart';
import 'package:soliciviajemoto/features/numero/numero_avisos.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares_pantalla.dart';
import 'package:soliciviajemoto/features/pago/aviso_pago.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Pestaña «Perfil»: el conductor ve primero qué quiere recibir, invitar y lo que enseña de sí; después, para los dos,
/// sus datos, cambiar de tipo y salir.
class PerfilPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PerfilPantalla> createState() => _PerfilPantallaState();
}

class _PerfilPantallaState extends ConsumerState<PerfilPantalla> {
  bool _cambiando = false;
  String? _error;

  void _aConductor() {
    final enCurso = ref.read(pedidoEnCursoProvider).value;
    final ocupado = enCurso != null && (enCurso.abierta || enCurso.asignada);
    setState(
      () => _error = ocupado
          ? 'Tienes un pedido en curso. Termínalo o cancélalo antes de pasar a conductor.'
          : null,
    );
    if (!ocupado) context.push(Rutas.conductor).ignore();
  }

  Future<void> _aCliente() async {
    final si = await confirmar(
      context,
      titulo: '¿Pasar a cliente?',
      detalle: 'Dejas de recibir solicitudes. Tu transporte queda guardado por si vuelves.',
      si: 'Pasar a cliente',
      no: 'Seguir de conductor',
      peligro: false,
    );
    if (!si || !mounted) return;
    setState(() {
      _cambiando = true;
      _error = null;
    });
    try {
      await ref.read(perfilProvider.notifier).completar(rol: Rol.cliente);
    } on RegistroFallido catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _cambiando = false);
    }
  }

  Future<void> _salir() async {
    final auth = ref.read(authRepositorioProvider);
    if (!await confirmarSalir(context, ref) || !mounted) return;
    // Al salir deja de estar disponible: nadie debe encontrar a quien no tiene la app abierta.
    // Sin red, el servidor se entera la próxima vez que entre; mientras, su posición se queda vieja (docs/09).
    if (ref.read(perfilProvider).value?.disponible ?? false) {
      await ref.read(compartirPosicionProvider.notifier).dejar();
    }
    await auth.salir();
  }

  @override
  Widget build(BuildContext context) {
    final usuario = ref.watch(usuarioProvider).value;
    final perfil = ref.watch(perfilProvider).value;
    if (usuario == null) return const SizedBox.shrink();
    final conductor = perfil?.rol == Rol.conductor;
    final actualizar = ref.watch(nivelVersionProvider) != null;
    final (domicilios, auxilio, referidos, niveles) = ref.watch(
      funcionesProvider.select(
        (f) => (
          conductor && f.domicilio != null,
          conductor && f.auxilio != null,
          conductor && f.referidos != null,
          conductor && f.niveles,
        ),
      ),
    );
    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
          child: SingleChildScrollView(
            key: const Key('perfil'),
            padding: const EdgeInsets.all(Medidas.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _Quien(
                        usuario: usuario,
                        que: [
                          conductor ? 'Conductor' : 'Cliente',
                          ?perfil?.ciudad,
                        ].join(' · '),
                      ),
                    ),
                    const SizedBox(width: Medidas.s),
                    BotonAyuda(
                      key: ValueKey(conductor),
                      guia: conductor ? guiaPerfilConductor : guiaPerfilCliente,
                      vidrio: false,
                    ),
                  ],
                ),
                const SizedBox(height: Medidas.m),
                if (conductor) ...[
                  // Actualizar no puede quedar abajo del todo.
                  if (actualizar) ...[
                    const ListaFilas(filas: [FilaActualizar()]),
                    const SizedBox(height: Medidas.sm),
                  ],
                  if (domicilios || auxilio) ...[
                    ListaFilas(
                      key: const Key('que-recibes'),
                      titulo: 'Qué quieres recibir',
                      filas: [
                        if (domicilios) const _FilaDomicilios(),
                        if (auxilio) const FilaQuieroAyudar(),
                      ],
                    ),
                    const SizedBox(height: Medidas.sm),
                  ],
                  if (niveles || referidos) ...[
                    ListaFilas(
                      filas: [
                        if (niveles) const _FilaNivel(),
                        if (referidos) const _FilaInvitar(),
                      ],
                    ),
                    const SizedBox(height: Medidas.sm),
                  ],
                  const VisibilidadConductor(),
                  const SizedBox(height: Medidas.sm),
                ],
                ListaFilas(
                  filas: [
                    if (!conductor && actualizar) const FilaActualizar(),
                    if (conductor)
                      const _FilaTransporte()
                    else
                      const _FilaLugares(),
                    FilaAccion(
                      key: const Key('boton-cambiar-ubicacion'),
                      icono: Icons.location_on,
                      titulo: 'Mi ubicación',
                      detalle: perfil?.ciudad ?? 'Sin elegir',
                      alPulsar: () => context.push(Rutas.ubicacion).ignore(),
                    ),
                    // Al cliente no se le habla de planes.
                    if (conductor) const _FilaLicencia(),
                    // Nunca durante un viaje.
                    if (conductor &&
                        ref.watch(numeroProvider).value != null &&
                        ref.watch(enViajeProvider) != true)
                      const FilaNumero(),
                    FilaAccion(
                      key: const Key('boton-cambiar-tipo'),
                      icono: conductor ? Icons.hail : Icons.commute,
                      titulo: conductor
                          ? 'Pasar a cliente'
                          : 'Pasar a conductor',
                      detalle: conductor
                          ? 'Tu transporte queda guardado'
                          : 'Ofrece tus viajes',
                      cargando: _cambiando,
                      alPulsar: conductor ? _aCliente : _aConductor,
                    ),
                    const FilaPasarApp(),
                  ],
                ),
                if (_error case final error?) ...[
                  const SizedBox(height: Medidas.s),
                  Nota(
                    key: const Key('error-cambiar-tipo'),
                    texto: error,
                    icono: Icons.error,
                    tono: TonoNota.error,
                  ),
                ],
                const SizedBox(height: Medidas.m),
                Boton(
                  key: const Key('boton-salir'),
                  texto: 'Salir de mi cuenta',
                  tipo: TipoBoton.peligro,
                  icono: Icons.logout,
                  alto: Medidas.altoToque,
                  alPulsar: _salir,
                ),
                const SizedBox(height: Medidas.sm),
                Nota(
                  texto: conductor
                      ? 'Al salir dejas de recibir solicitudes. Te lo preguntamos antes.'
                      : 'Al salir se borran tus lugares de este teléfono. Te lo preguntamos antes.',
                  icono: Icons.info,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Quien extends StatelessWidget {
  const new({required this.usuario, required this.que});

  final Usuario usuario;
  final String que;

  @override
  Widget build(BuildContext context) {
    final tenue = Paleta.de(context).tenue;
    return Row(
      children: [
        Avatar(iniciales: usuario.iniciales),
        const SizedBox(width: Medidas.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  usuario.nombre,
                  style: const TextStyle(
                    fontSize: Letra.grande,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                que,
                style: TextStyle(fontSize: Letra.pequeno, color: tenue),
              ),
              // El correo no tiene espacios donde partirse: se encoge si no cabe.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  usuario.email,
                  style: TextStyle(fontSize: Letra.mini, color: tenue),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FilaTransporte extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Lo que ya está en el teléfono: abrir el perfil no pide nada más.
    final v = ref.watch(vehiculoGuardadoProvider).value;
    return FilaAccion(
      key: const Key('boton-datos-conductor'),
      icono: v?.tipo.icono ?? Icons.commute,
      titulo: 'Mi transporte y mi teléfono',
      detalle: v == null
          ? 'Ver o cambiar'
          : [
              v.tipo.nombre,
              v.marca,
              v.color.toLowerCase(),
              ?v.chapa,
            ].join(' · '),
      alPulsar: () => context.push(Rutas.conductor).ignore(),
    );
  }
}

/// Lo que dice sale de lo guardado.
class _FilaNivel extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(nivelProvider.select((n) => n.datos));
    return FilaAccion(
      key: const Key('boton-mi-nivel'),
      icono: Icons.workspace_premium,
      titulo: 'Mi nivel',
      detalle: d == null
          ? 'Tu nivel y lo que viene'
          : '${d.nombre} · ${viajesTexto(d.viajes)}',
      alPulsar: () => context.push(Rutas.miNivel).ignore(),
    );
  }
}

/// El avance sale de lo guardado: abrir el perfil no pide nada.
class _FilaInvitar extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(funcionesProvider.select((f) => f.referidos))!;
    final datos = ref.watch(invitarProvider.select((i) => i.datos));
    // Con «gana», manda lo que diga; sin ello, los ajustes y cuántos cuentan.
    final gana = datos?.gana;
    final meta = gana?.meta ?? a.meta;
    final dias = gana?.dias ?? a.premioDias;
    final van = gana == null
        ? datos?.cuentan
        : gana.faltan == null
        ? null
        : meta - gana.faltan!;
    return FilaAccion(
      key: const Key('boton-invitar'),
      icono: Icons.group_add,
      titulo: 'Invitar',
      detalle: gana != null && gana.faltan == null
          ? 'Tu código y tus invitados'
          : van != null && van < meta
          ? '$van de $meta para $dias días gratis'
          : 'Gana $dias días gratis',
      alPulsar: () => context.push(Rutas.invitar).ignore(),
    );
  }
}

/// «Acepto domicilios»: cambia cuando el servidor lo guarda. Si no se pudo, sigue como estaba y lo dice debajo.
class _FilaDomicilios extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_FilaDomicilios> createState() => _FilaDomiciliosState();
}

class _FilaDomiciliosState extends ConsumerState<_FilaDomicilios> {
  bool _cambiando = false;
  String? _fallo;

  Future<void> _cambiar(bool acepta) async {
    final funciones = ref.read(funcionesProvider.notifier);
    final avisos = ScaffoldMessenger.of(context);
    setState(() {
      _cambiando = true;
      _fallo = null;
    });
    try {
      await ref
          .read(perfilProvider.notifier)
          .aceptarDomicilios(acepta: acepta);
    } on Exception catch (e) {
      // Si se apagó, esta fila se va: lo dice un aviso que se queda.
      if (funciones.siSeApago(e) case final texto?) {
        avisos.showSnackBar(SnackBar(content: Text(texto)));
      } else if (mounted) {
        setState(() => _fallo = registroFallido(e).mensaje);
      }
    } finally {
      if (mounted) setState(() => _cambiando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final acepta = ref.watch(
      perfilProvider.select((p) => p.value?.aceptaDomicilios ?? true),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilaInterruptor(
          key: const Key('interruptor-domicilios'),
          titulo: 'Acepto domicilios',
          detalle: acepta
              ? 'Te salen con las solicitudes'
              : 'No te salen: solo ves viajes',
          valor: acepta,
          cambiando: _cambiando,
          alCambiar: _cambiar,
        ),
        if (_fallo case final fallo?)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Medidas.m,
              0,
              Medidas.m,
              Medidas.sm,
            ),
            child: Nota(
              key: const Key('fallo-domicilios'),
              texto: 'Sigue ${acepta ? 'encendido' : 'apagado'}. $fallo',
              icono: Icons.error,
              tono: TonoNota.error,
            ),
          ),
      ],
    );
  }
}

class _FilaLugares extends ConsumerWidget {
  const new();

  static String _detalle(MisLugares mios) {
    final nombres = [for (final g in mios.guardados) g.etiqueta];
    if (nombres.isEmpty) return 'Guarda tu casa y tu trabajo';
    final resto = nombres.length - 2;
    return resto <= 0
        ? nombres.join(' y ')
        : '${nombres.take(2).join(', ')} y $resto más';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => FilaAccion(
    key: const Key('boton-mis-lugares'),
    icono: Icons.bookmark,
    titulo: 'Mis lugares',
    detalle: _detalle(
      ref.watch(misLugaresProvider).value ?? const MisLugares(),
    ),
    alPulsar: () => MisLugaresPantalla.abrir(context, ref),
  );
}

class _FilaLicencia extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(licenciaProvider).value;
    final ahora = ref.read(relojProvider)();
    final franja = ref.watch(
      pagoGuardadoProvider.select((g) => FranjaPago.de(g, ahora)),
    );
    return FilaAccion(
      key: const Key('boton-mi-licencia'),
      icono: Icons.schedule,
      titulo: MiLicenciaPantalla.titulo,
      detalle: franja?.corto ?? MiLicenciaPantalla.enUnaLinea(l, ahora),
      alPulsar: () => MiLicenciaPantalla.abrir(context),
    );
  }
}
