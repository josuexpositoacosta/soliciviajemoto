import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/actualizar/aviso_version.dart';
import 'package:soliciviajemoto/features/actualizar/pasar_app.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/confirmar_salir.dart';
import 'package:soliciviajemoto/features/auth/privacidad_pantalla.dart';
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
import 'package:soliciviajemoto/features/perfil/telefono_cliente.dart';

/// Pestaña «Perfil»: el conductor ve primero su plan, sus cuadros, qué recibe y qué ven de él; después, para los dos,
/// sus datos, cambiar de tipo, salir y borrar la cuenta.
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

  Future<void> _cerrarEnOtros() async {
    final auth = ref.read(authRepositorioProvider);
    final si = await confirmar(
      context,
      titulo: '¿Cerrar en los demás teléfonos?',
      detalle: 'En este sigues dentro. En los otros se borran los lugares guardados; un pago sin mandar, no. Si te robaron uno, cambia también la contraseña de tu Google.',
      si: 'Cerrar en los demás',
      no: 'Dejarlo',
    );
    if (!si || !mounted) return;
    final avisos = ScaffoldMessenger.of(context);
    var texto =
        'Hecho. En los otros se cierra solo cuando tengan internet: puede tardar hasta una hora.';
    try {
      await auth.cerrarEnOtros();
    } on Object catch (e) {
      texto = 'No se pudo cerrar. ${Fallo.de(e).mensaje}';
    }
    avisos.showSnackBar(SnackBar(content: Text(texto)));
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
    final cambiarTipo = FilaAccion(
      key: const Key('boton-cambiar-tipo'),
      icono: conductor ? Icons.hail : Icons.two_wheeler,
      titulo: conductor ? 'Volver a cliente' : 'Ganar como conductor',
      cargando: _cambiando,
      alPulsar: conductor ? _aCliente : _aConductor,
    );
    final salir = FilaAccion(
      key: const Key('boton-salir'),
      icono: Icons.logout,
      tono: Tono.peligro,
      titulo: 'Salir',
      alPulsar: _salir,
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
                        que: conductor ? 'Conductor' : 'Cliente',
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
                // Actualizar no puede quedar abajo del todo.
                if (actualizar) ...[
                  const ListaFilas(filas: [FilaActualizar()]),
                  const SizedBox(height: Medidas.sm),
                ],
                if (conductor) ...[
                  const _Plan(),
                  const SizedBox(height: Medidas.sm),
                  _Cuadros(niveles: niveles, referidos: referidos),
                  const SizedBox(height: Medidas.sm),
                  if (domicilios || auxilio) ...[
                    ListaFilas(
                      key: const Key('que-recibes'),
                      titulo: 'Qué acepto',
                      filas: [
                        if (domicilios) const _FilaDomicilios(),
                        if (auxilio) const FilaQuieroAyudar(),
                      ],
                    ),
                    const SizedBox(height: Medidas.sm),
                  ],
                  const VisibilidadConductor(),
                  const SizedBox(height: Medidas.sm),
                ],
                ListaFilas(
                  filas: [
                    if (!conductor) const _FilaLugares(),
                    FilaAccion(
                      key: const Key('boton-cambiar-ubicacion'),
                      icono: Icons.location_on,
                      titulo: switch (perfil?.ciudad) {
                        final ciudad? => 'Estoy en $ciudad',
                        null => 'Mi ubicación',
                      },
                      detalle: perfil?.ciudad == null ? 'Sin elegir' : null,
                      alPulsar: () => context.push(Rutas.ubicacion).ignore(),
                    ),
                    // Nunca durante un viaje.
                    if (conductor &&
                        ref.watch(numeroProvider).value != null &&
                        ref.watch(enViajeProvider) != true)
                      const FilaNumero(),
                    if (!conductor)
                      FilaAccion(
                        key: const Key('boton-telefono'),
                        icono: Icons.call,
                        titulo: 'Mi teléfono',
                        detalle: perfil?.telefono ?? 'Sin poner',
                        alPulsar: () => abrirHojaTelefono(context).ignore(),
                      ),
                    const FilaPasarApp(),
                    if (conductor) cambiarTipo,
                    if (conductor) salir,
                  ],
                ),
                if (!conductor) ...[
                  const SizedBox(height: Medidas.sm),
                  ListaFilas(filas: [cambiarTipo]),
                ],
                if (_error case final error?) ...[
                  const SizedBox(height: Medidas.s),
                  Nota(
                    key: const Key('error-cambiar-tipo'),
                    texto: error,
                    icono: Icons.error,
                    tono: TonoNota.error,
                  ),
                ],
                if (!conductor) ...[
                  const SizedBox(height: Medidas.sm),
                  ListaFilas(filas: [salir]),
                ],
                const SizedBox(height: Medidas.sm),
                ListaFilas(
                  filas: [
                    FilaAccion(
                      key: const Key('boton-privacidad'),
                      icono: Icons.privacy_tip,
                      titulo: 'Privacidad',
                      alPulsar: () => PrivacidadPantalla.abrir(context),
                    ),
                    FilaAccion(
                      key: const Key('boton-cerrar-otros'),
                      icono: Icons.phonelink_erase,
                      titulo: 'Cerrar en los demás teléfonos',
                      alPulsar: _cerrarEnOtros,
                    ),
                  ],
                ),
                // Aparte y lo último: que no se toque queriendo salir.
                const SizedBox(height: Medidas.l),
                ListaFilas(
                  filas: [
                    FilaAccion(
                      key: const Key('boton-borrar-cuenta'),
                      icono: Icons.delete_forever,
                      titulo: 'Borrar mi cuenta',
                      alPulsar: () => context.push(Rutas.borrarCuenta).ignore(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Su plan, arriba: cómo está de verdad y, si debe algo, qué.
class _Plan extends ConsumerWidget {
  const new();

  static (String, Tono) _estado(Licencia? l, DateTime ahora) {
    if (l == null) return ('Plan sin comprobar', Tono.neutro);
    if (!l.valida) {
      return switch (l.enPausaPor) {
        'bloqueado' => ('Bloqueado', Tono.peligro),
        'sin_pagar' => ('En pausa: falta pagar', Tono.peligro),
        _ => ('En pausa', Tono.peligro),
      };
    }
    if (l.esperando) return ('Pago en revisión', Tono.acento);
    final cobro = l.cobroDesde;
    if (cobro != null && ahora.isBefore(cobro)) return ('Prueba', Tono.acento);
    if (l.pagarAntes != null) return ('Por pagar', Tono.primario);
    return l.tipo == TipoLicencia.suscripcion
        ? ('Al día', Tono.exito)
        : ('Prueba', Tono.acento);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final l = ref.watch(licenciaProvider).value;
    final ahora = ref.read(relojProvider)();
    final franja = ref.watch(
      pagoGuardadoProvider.select((g) => FranjaPago.de(g, ahora)),
    );
    final (titulo, delEstado) = _estado(l, ahora);
    // Con un pago a medias no se enseña en verde.
    final tono = franja != null && delEstado != Tono.peligro
        ? Tono.primario
        : delEstado;
    final detalle = franja?.corto ?? MiLicenciaPantalla.enUnaLinea(l, ahora);
    final (fondo, frente, icono) = switch (tono) {
      Tono.exito => (p.exitoSuave, p.exito, Icons.check_circle),
      Tono.peligro => (p.peligroSuave, p.peligro, Icons.error),
      Tono.primario => (p.primarioSuave, p.primarioTexto, Icons.payments),
      _ => (p.superficie, p.tenue, Icons.schedule),
    };
    final textos = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titulo, style: Theme.of(context).textTheme.titleLarge),
        if (detalle != titulo)
          Text(
            detalle,
            style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
          ),
      ],
    );
    final ir = Text(
      '${MiLicenciaPantalla.titulo} ›',
      style: TextStyle(
        fontSize: Letra.cuerpo,
        fontWeight: FontWeight.w700,
        color: p.primarioTexto,
      ),
    );
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          color: fondo,
          borderRadius: radio,
          child: InkWell(
            key: const Key('boton-mi-licencia'),
            borderRadius: radio,
            onTap: () => MiLicenciaPantalla.abrir(context),
            child: Padding(
              padding: const EdgeInsets.all(Medidas.m),
              child: Row(
                children: [
                  Icon(icono, size: 32, color: frente),
                  const SizedBox(width: Medidas.sm),
                  // Con la letra muy grande «Mi plan» baja.
                  if (MediaQuery.textScalerOf(context).scale(10) > 13)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [textos, ir],
                      ),
                    )
                  else ...[
                    Expanded(child: textos),
                    const SizedBox(width: Medidas.s),
                    ir,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mi nivel, mi transporte e invitar. Lo que dicen sale de lo guardado; solo el nivel, si es viejo, se vuelve a pedir.
class _Cuadros extends ConsumerWidget {
  const new({required this.niveles, required this.referidos});

  final bool niveles;
  final bool referidos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(vehiculoGuardadoProvider).value;
    final cuadros = [
      if (niveles) const _CuadroNivel(),
      _Cuadro(
        key: const Key('boton-datos-conductor'),
        icono: v?.tipo.icono ?? Icons.commute,
        titulo: v?.tipo.mio ?? 'Mi transporte',
        alPulsar: () => context.push(Rutas.conductor).ignore(),
      ),
      if (referidos) const _CuadroInvitar(),
    ];
    // Con la letra muy grande no caben en fila.
    if (MediaQuery.textScalerOf(context).scale(10) > 15) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, c) in cuadros.indexed) ...[
            if (i > 0) const SizedBox(height: Medidas.s),
            c,
          ],
        ],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, c) in cuadros.indexed) ...[
            if (i > 0) const SizedBox(width: Medidas.s),
            Expanded(child: c),
          ],
        ],
      ),
    );
  }
}

class _Cuadro extends StatelessWidget {
  const new({
    required this.icono,
    required this.titulo,
    required this.alPulsar,
    super.key,
    this.detalle,
  });

  final IconData icono;
  final String titulo;
  final String? detalle;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioControl);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          color: p.superficie,
          borderRadius: radio,
          child: InkWell(
            borderRadius: radio,
            onTap: alPulsar,
            child: Padding(
              padding: const EdgeInsets.all(Medidas.s),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icono, color: p.primarioTexto),
                  const SizedBox(height: Medidas.xs),
                  Text(
                    titulo,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: Letra.pequeno,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (detalle case final detalle?)
                    Text(
                      detalle,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: Letra.mini, color: p.tenue),
                    ),
                ],
              ),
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

/// Lo que dice sale de lo guardado; al verse el perfil se pone al día si es viejo.
class _CuadroNivel extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_CuadroNivel> createState() => _CuadroNivelState();
}

class _CuadroNivelState extends ConsumerState<_CuadroNivel> {
  bool _visible = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tapada por otra pestaña (IndexedStack) o por otra pantalla encima.
    final visible =
        Visibility.of(context) && TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) {
      // Fuera de la construcción: cambia el estado.
      unawaited(
        Future(() async {
          if (mounted) await ref.read(nivelProvider.notifier).alEntrar();
        }),
      );
    }
    _visible = visible;
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(nivelProvider.select((n) => n.datos));
    return _Cuadro(
      key: const Key('boton-mi-nivel'),
      icono: Icons.workspace_premium,
      titulo: 'Mi nivel',
      detalle: d == null ? null : '${d.nombre} · ${viajesTexto(d.viajes)}',
      alPulsar: () => context.push(Rutas.miNivel).ignore(),
    );
  }
}

/// El avance sale de lo guardado: abrir el perfil no pide nada.
class _CuadroInvitar extends ConsumerWidget {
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
    return _Cuadro(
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
      await ref.read(perfilProvider.notifier).aceptarDomicilios(acepta: acepta);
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
          titulo: 'Domicilios',
          icono: Icons.inventory_2,
          detalle: acepta ? null : 'No te salen: solo ves viajes',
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
