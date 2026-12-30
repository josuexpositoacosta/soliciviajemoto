import 'dart:async';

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
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/acciones_conductor.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/ultimo_viaje.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';

/// D6 · «Mis conductores», en la pestaña «Conductores» del cliente. La consulta la pide quien abre la pestaña.
class MisConductores extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<MisConductores> createState() => _MisConductoresState();
}

class _MisConductoresState extends ConsumerState<MisConductores> {
  late final _control = ref.read(misConductoresProvider.notifier);
  late final AppLifecycleListener _ciclo;
  bool _visible = false;

  /// Con la pantalla tapada también tiene que enterarse de que un viaje terminó: `ref` se para al taparla.
  late final ProviderSubscription<UltimoViaje?> _memoria;

  @override
  void initState() {
    super.initState();
    _memoria = ProviderScope.containerOf(
      context,
      listen: false,
    ).listen(ultimoViajeProvider, (_, _) {});
    _ciclo = AppLifecycleListener(
      onShow: () {
        _control
          ..mirar(si: _visible)
          ..volver();
      },
      onHide: () {
        _control
          ..mirar(si: false)
          ..esconder();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tapada por otra pestaña (IndexedStack) o por otra pantalla encima.
    _visible = Visibility.of(context) && TickerMode.valuesOf(context).enabled;
    _control.mirar(si: _visible);
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _memoria.close();
    _control.mirar(si: false);
    super.dispose();
  }

  Widget _buscar(String texto, {TipoBoton tipo = TipoBoton.tonal}) => Boton(
    key: const Key('buscar-conductor'),
    texto: texto,
    tipo: tipo,
    icono: Icons.search,
    alPulsar: () => context.push(Rutas.buscarConductor).ignore(),
  );

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(misConductoresProvider);
    final ultimo = ref.watch(ultimoViajeProvider);
    final ahora = ref.read(relojProvider)();
    final lista = estado.lista;
    final fallo = estado.fallo;
    final hora = estado.hora;
    final sinRed = fallo?.motivo == MotivoFallo.sinRed;
    final vacia = lista?.isEmpty ?? false;
    // Detrás de lo que mandó el servidor no queda nada del teléfono.
    final alFinal =
        lista != null && !vacia && estado.frescos.contains(lista.last.id);
    final sugerido =
        ultimo != null &&
            lista != null &&
            !ultimo.caducado(ahora) &&
            // Sin preguntar no se sabe si es él; con el mismo nombre y transporte, se da por guardado.
            !lista.any(
              (c) => c.nombre == ultimo.nombre && c.tipo == ultimo.tipo,
            )
        ? ultimo
        : null;
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
          child: CustomScrollView(
            key: const Key('mis-conductores'),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(Medidas.m),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Semantics(
                                  header: true,
                                  child: Text(
                                    'Mis conductores',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.headlineSmall,
                                  ),
                                ),
                              ),
                              const SizedBox(width: Medidas.s),
                              const BotonAyuda(
                                guia: guiaMisConductores,
                                vidrio: false,
                              ),
                            ],
                          ),
                          const SizedBox(height: Medidas.sm),
                          if (sugerido != null) ...[
                            _Sugerido(
                              key: ValueKey(sugerido.solicitud),
                              viaje: sugerido,
                            ),
                            const SizedBox(height: Medidas.sm),
                          ],
                          if (!vacia) ...[
                            _buscar('Buscar conductor'),
                            const SizedBox(height: Medidas.sm),
                          ],
                          if (fallo != null) ...[
                            Nota(
                              key: const Key('fallo-mis-conductores'),
                              texto: lista == null
                                  ? fallo.mensaje
                                  : lista.isEmpty
                                  ? '${sinRed ? 'Sin conexión' : 'No se pudo consultar'}: puede faltar alguno.'
                                  : sinRed
                                  ? 'Sin conexión: esto es lo guardado en tu teléfono. Llamar y SMS funcionan sin internet.'
                                  : 'No se pudo consultar: esto es lo guardado en tu teléfono. Llamar y SMS funcionan igual.',
                              icono: sinRed ? Icons.cloud_off : Icons.error,
                              tono: TonoNota.aviso,
                            ),
                            const SizedBox(height: Medidas.s),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: ChipOpcion(
                                key: const Key('reintentar-mis-conductores'),
                                texto: 'Reintentar',
                                icono: Icons.refresh,
                                seleccionado: false,
                                alPulsar: ref
                                    .read(misConductoresProvider.notifier)
                                    .actualizar,
                              ),
                            ),
                            const SizedBox(height: Medidas.m),
                          ],
                        ],
                      ),
                    ),
                    ListaPorPartes<ConductorGuardado>(
                      filas: lista,
                      clave: (c) => c.id,
                      separador: const SizedBox(height: Medidas.sm),
                      hayMas: estado.mas && alFinal,
                      pedirMas: (_) => unawaited(_control.verMas()),
                      pidiendoMas: estado.cargandoMas && alFinal,
                      refrescando: estado.cargando,
                      fallo: estado.falloMas?.mensaje,
                      fila: (context, c, i) {
                        if (_visible &&
                            estado.faltanPara(i + ListaPorPartes.cerca)) {
                          // Fuera de la construcción: cambia el estado.
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) unawaited(_control.verMas());
                          });
                        }
                        return switch (estado.quitando[c.id]) {
                          final quitando? => _Quitado(
                            key: Key('quitado-${c.id}'),
                            conductor: c,
                            enviando: quitando == Quitando.enviando,
                          ),
                          null => _Conductor(
                            key: Key('conductor-${c.id}'),
                            conductor: c,
                            disponible: estado.reciente(ahora)
                                ? c.disponible
                                : null,
                            fallo: estado.sinQuitar[c.id],
                            primero: i == 0,
                          ),
                        };
                      },
                      // Solo mientras se pregunta: en la pestaña tapada gastaría batería girando.
                      mientras: estado.cargando
                          ? const Padding(
                              padding: EdgeInsets.all(Medidas.xl),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          : null,
                      vacio: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const MensajeCentrado(
                            icono: Icons.bookmark_add,
                            titulo: 'Aún no tienes ninguno',
                            detalle: 'Al terminar un viaje podrás guardar al conductor. Si enseña su teléfono, le llamas aunque no haya internet.',
                          ),
                          _buscar(
                            'Buscar un conductor',
                            tipo: TipoBoton.primario,
                          ),
                        ],
                      ),
                      fin: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: Medidas.sm),
                          if (lista?.any((c) => c.telefono != null) ??
                              false) ...[
                            const NotaToques(),
                            const SizedBox(height: Medidas.s),
                          ],
                          if (hora != null)
                            Nota(
                              texto:
                                  'Actualizado: ${pasadoTexto(hora, ahora)} a las '
                                  '${horaTexto(hora, de24: MediaQuery.alwaysUse24HourFormatOf(context))}',
                              icono: Icons.schedule,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Los guardados en el teléfono con sus números, para llamarles cuando no se puede hacer nada más: sin consultar, sin pedir
/// viaje y sin quitar a nadie.
class ConductoresSoloVer extends StatelessWidget {
  const new({required this.lista, super.key});

  final List<ConductorGuardado> lista;

  static void abrir(BuildContext context, List<ConductorGuardado> lista) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (context) => CustomScrollView(
          // La hoja mide lo que ocupa: con la altura acotada sigue construyendo solo lo que se ve.
          shrinkWrap: true,
          slivers: [ConductoresSoloVer(lista: lista)],
        ),
      ).ignore();

  /// La hoja entera, como `Hoja`, pero con los guardados por partes.
  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: p.superficie,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Medidas.radioHoja),
        ),
        boxShadow: p.sombraHoja,
      ),
      sliver: SliverPadding(
        padding: const EdgeInsets.fromLTRB(Medidas.m, 0, Medidas.m, Medidas.m),
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Medidas.s),
                    child: Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: p.borde,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            'Mis conductores',
                            key: const Key('solo-guardados'),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                      ),
                      const SizedBox(width: Medidas.s),
                      const BotonAyuda(guia: guiaGuardados, vidrio: false),
                    ],
                  ),
                  const SizedBox(height: Medidas.s),
                  const NotaToques(),
                  const SizedBox(height: Medidas.sm),
                ],
              ),
            ),
            ListaPorPartes<ConductorGuardado>(
              filas: lista,
              clave: (c) => c.id,
              separador: const SizedBox(height: Medidas.sm),
              fila: (context, c, _) => Tarjeta(
                // La del botón «Llamar» es la más alta: que se distinga.
                color: p.fondo,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DatosConductor(
                      nombre: c.nombre,
                      tipo: c.tipo,
                      marca: c.marca,
                      color: c.color,
                    ),
                    const SizedBox(height: Medidas.s),
                    if (c.telefono case final telefono?) ...[
                      TelefonoEscrito(telefono),
                      const SizedBox(height: Medidas.s),
                      Contacto(
                        telefono: telefono,
                        principal: false,
                        origen: Origen.guardado(c.id),
                      ),
                    ] else
                      const _SinTelefono(),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: Medidas.m),
                  Boton(
                    texto: 'Cerrar',
                    tipo: TipoBoton.tonal,
                    alPulsar: () => Navigator.of(context).pop(),
                  ),
                  SizedBox(height: MediaQuery.paddingOf(context).bottom),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SinTelefono extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => const Nota(
    texto: 'Su teléfono ahora no está disponible.',
    icono: Icons.phone_disabled,
  );
}

/// El conductor del último viaje, por si no se guardó al terminarlo.
class _Sugerido extends ConsumerStatefulWidget {
  const new({required this.viaje, super.key});

  final UltimoViaje viaje;

  @override
  ConsumerState<_Sugerido> createState() => _SugeridoState();
}

class _SugeridoState extends ConsumerState<_Sugerido> {
  bool _guardando = false;
  PedidoFallido? _fallo;

  Future<void> _guardar() async {
    final control = ref.read(misConductoresProvider.notifier);
    setState(() {
      _guardando = true;
      _fallo = null;
    });
    try {
      // Al quedar guardado esta tarjeta desaparece.
      await control.guardar(widget.viaje.solicitud, null);
      unawaited(control.actualizar());
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.viaje;
    final cuando = pasadoTexto(v.cuando, ref.read(relojProvider)());
    final fallo = _fallo;
    return Tarjeta(
      key: const Key('sugerido'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Avatar(iniciales: inicialesDe(v.nombre)),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.nombre,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      'Tu último viaje, ${cuando.toLowerCase()}',
                      style: TextStyle(
                        fontSize: Letra.pequeno,
                        color: Paleta.de(context).tenue,
                      ),
                    ),
                  ],
                ),
              ),
              BotonRedondo(
                key: const Key('no-guardar'),
                icono: Icons.close,
                descripcion: 'No guardar a ${primerNombre(v.nombre)}',
                alPulsar: () =>
                    ref.read(ultimoViajeProvider.notifier).olvidar(v.solicitud),
              ),
            ],
          ),
          if (fallo != null) ...[
            const SizedBox(height: Medidas.s),
            Nota(
              key: const Key('fallo-guardar-sugerido'),
              texto: fallo.mensaje,
              icono: Icons.error,
              tono: TonoNota.error,
            ),
          ],
          // Prefiere que no le guarden, borró su cuenta…: insistir no sirve.
          if (!(fallo?.cambioDeEstado ?? false)) ...[
            const SizedBox(height: Medidas.sm),
            Boton(
              key: const Key('guardar-sugerido'),
              texto: fallo == null ? 'Guardar conductor' : 'Reintentar',
              icono: fallo == null ? Icons.bookmark_add : Icons.refresh,
              alto: Medidas.altoToque,
              cargando: _guardando,
              alPulsar: _guardar,
            ),
          ],
        ],
      ),
    );
  }
}

/// «Quitaste a Marcos · Deshacer», en el sitio de su tarjeta.
class _Quitado extends ConsumerWidget {
  const new({required this.conductor, required this.enviando, super.key});

  final ConductorGuardado conductor;
  final bool enviando;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final quien = primerNombre(conductor.nombre);
    return Tarjeta(
      borde: p.borde,
      relleno: const EdgeInsets.fromLTRB(
        Medidas.m,
        Medidas.s,
        Medidas.s,
        Medidas.s,
      ),
      // Con letra grande el botón baja debajo del texto en vez de partirse.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Medidas.s,
        runSpacing: Medidas.s,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Medidas.s),
            child: Semantics(
              liveRegion: true,
              child: Text(
                enviando ? 'Quitando a $quien…' : 'Quitaste a $quien',
                style: const TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (enviando)
            const Padding(
              padding: EdgeInsets.all(Medidas.sm),
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
            )
          else
            IntrinsicWidth(
              child: Boton(
                key: const Key('deshacer'),
                texto: 'Deshacer',
                tipo: TipoBoton.tonal,
                alto: Medidas.altoToque,
                alPulsar: () => ref
                    .read(misConductoresProvider.notifier)
                    .deshacer(conductor.id),
              ),
            ),
        ],
      ),
    );
  }
}

class _Conductor extends ConsumerWidget {
  const new({
    required this.conductor,
    required this.disponible,
    required this.fallo,
    required this.primero,
    super.key,
  });

  final ConductorGuardado conductor;

  /// El que señala la ayuda.
  final bool primero;

  /// null = no se sabe, o se supo hace rato.
  final bool? disponible;

  /// Por qué no se pudo quitar.
  final PedidoFallido? fallo;

  /// Para pedirle hace falta su ficha: es lo que dice al servidor quién es.
  Ficha? get _ficha => switch ((conductor.ficha, conductor.tipo)) {
    (final id?, final tipo?) when disponible ?? false => Ficha(
      id: id,
      nombre: conductor.nombre,
      tipo: tipo,
      marca: conductor.marca,
      color: conductor.color,
      disponible: true,
    ),
    _ => null,
  };

  void _quitar(BuildContext context, WidgetRef ref) => ref
      .read(misConductoresProvider.notifier)
      .quitar(
        conductor,
        plazo: MediaQuery.accessibleNavigationOf(context)
            ? MisConductoresControl.paraDeshacerLector
            : MisConductoresControl.paraDeshacer,
      );

  Future<void> _menu(BuildContext context, WidgetRef ref) async {
    final quitar = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SingleChildScrollView(child: _Menu(conductor: conductor)),
    );
    if ((quitar ?? false) && context.mounted) _quitar(context, ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = conductor;
    final ficha = _ficha;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Tarjeta(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DatosConductor(
              key: primero ? const Key('primer-guardado') : null,
              nombre: c.nombre,
              tipo: c.tipo,
              marca: c.marca,
              color: c.color,
              disponible: disponible,
              alFinal: BotonRedondo(
                key: const Key('menu-conductor'),
                icono: Icons.more_vert,
                descripcion: 'Más opciones de ${primerNombre(c.nombre)}',
                alPulsar: () => unawaited(_menu(context, ref)),
              ),
            ),
            const SizedBox(height: Medidas.sm),
            if (ficha != null)
              PedirleYMas(
                nombre: c.nombre,
                telefono: c.telefono,
                origen: Origen.guardado(c.id),
                alPedir: () => pedirAConductor(context, ref, ficha),
              )
            else if (c.telefono case final telefono?)
              Contacto(
                telefono: telefono,
                principal: false,
                origen: Origen.guardado(c.id),
              ),
            if (c.telefono == null) ...[
              if (ficha != null) const SizedBox(height: Medidas.s),
              const _SinTelefono(),
            ],
            if (fallo case final fallo?) ...[
              const SizedBox(height: Medidas.s),
              Nota(
                key: const Key('fallo-quitar'),
                texto: 'No se pudo quitar. ${fallo.mensaje}',
                icono: Icons.error,
                tono: TonoNota.error,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Lo que se puede hacer con uno. Devuelve true si se toca «Quitar».
class _Menu extends ConsumerWidget {
  const new({required this.conductor});

  final ConductorGuardado conductor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = conductor;
    return Hoja(
      separacion: Medidas.s,
      children: [
        DatosConductor(
          nombre: c.nombre,
          tipo: c.tipo,
          marca: c.marca,
          color: c.color,
        ),
        if (c.telefono case final telefono?) ...[
          TelefonoEscrito(telefono),
          FilaAccion(
            key: const Key('menu-llamar'),
            suelta: true,
            icono: Icons.call,
            tono: Tono.exito,
            titulo: 'Llamar',
            detalle: 'Funciona sin internet',
            alPulsar: () => contactar(
              context,
              ref,
              Medio.llamada,
              telefono,
              origen: Origen.guardado(c.id),
            ),
          ),
          FilaAccion(
            key: const Key('menu-sms'),
            suelta: true,
            icono: Icons.sms,
            titulo: 'Enviar SMS',
            detalle: 'Desde tu teléfono',
            alPulsar: () => contactar(
              context,
              ref,
              Medio.sms,
              telefono,
              origen: Origen.guardado(c.id),
            ),
          ),
        ] else
          const _SinTelefono(),
        Boton(
          key: const Key('quitar-conductor'),
          texto: 'Quitar de mis conductores',
          tipo: TipoBoton.peligro,
          icono: Icons.person_remove,
          alto: Medidas.altoToque,
          alPulsar: () => Navigator.of(context).pop(true),
        ),
        Boton(
          texto: 'Cerrar',
          tipo: TipoBoton.tonal,
          alto: Medidas.altoToque,
          alPulsar: () => Navigator.of(context).pop(false),
        ),
        SizedBox(height: MediaQuery.paddingOf(context).bottom),
      ],
    );
  }
}
