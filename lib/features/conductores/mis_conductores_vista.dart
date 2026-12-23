import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';

/// D6 · «Mis conductores», en la pestaña «Mis viajes» del cliente. La consulta la pide quien abre la pestaña.
class MisConductores extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<MisConductores> createState() => _MisConductoresState();
}

class _MisConductoresState extends ConsumerState<MisConductores> {
  late final _control = ref.read(misConductoresProvider.notifier);
  late final AppLifecycleListener _ciclo;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(
      onShow: () => _control.mirar(si: _visible),
      onHide: () => _control.mirar(si: false),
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
    _control.mirar(si: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(misConductoresProvider);
    final ahora = ref.read(relojProvider)();
    final lista = estado.lista;
    final fallo = estado.fallo;
    final hora = estado.hora;
    final sinRed = fallo?.motivo == MotivoFallo.sinRed;
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
          child: ListView(
            key: const Key('mis-conductores'),
            padding: const EdgeInsets.all(Medidas.m),
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Mis conductores',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: Medidas.sm),
              Boton(
                key: const Key('buscar-conductor'),
                texto: 'Buscar conductor',
                tipo: TipoBoton.tonal,
                icono: Icons.search,
                alto: Medidas.altoToque,
                alPulsar: () => context.push(Rutas.buscarConductor).ignore(),
              ),
              const SizedBox(height: Medidas.m),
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
                  error: true,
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
              if (lista == null) ...[
                // Solo mientras se pregunta: en la pestaña tapada gastaría batería girando.
                if (estado.cargando)
                  const Padding(
                    padding: EdgeInsets.all(Medidas.xl),
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ] else if (lista.isEmpty)
                const _Vacio()
              else ...[
                for (final c in lista) ...[
                  _Conductor(
                    key: Key('conductor-${c.id}'),
                    conductor: c,
                    reciente: estado.reciente(ahora),
                  ),
                  const SizedBox(height: Medidas.sm),
                ],
                if (hora != null)
                  Nota(
                    texto:
                        'Actualizado: ${pasadoTexto(hora, ahora)} a las '
                        '${horaTexto(hora, de24: MediaQuery.alwaysUse24HourFormatOf(context))}',
                    icono: Icons.schedule,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Los guardados en el teléfono, sin consultar ni cambiar nada: para la pantalla de licencia.
class ConductoresSoloVer extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(misConductoresProvider.select((e) => e.lista));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Mis conductores',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        for (final c in lista ?? const <ConductorGuardado>[]) ...[
          const SizedBox(height: Medidas.sm),
          Tarjeta(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DatosConductor(
                  nombre: c.nombre,
                  tipo: c.tipo,
                  marca: c.marca,
                  color: c.color,
                ),
                if (c.telefono case final telefono?) ...[
                  const SizedBox(height: Medidas.s),
                  TelefonoEscrito(telefono),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Cómo se llena la lista.
class _Vacio extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Medidas.l),
    child: Column(
      children: [
        const IconoCirculo(
          icono: Icons.bookmark_add,
          tono: Tono.neutro,
          grande: true,
        ),
        const SizedBox(height: Medidas.m),
        Text(
          'Aún no has guardado conductores',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: Medidas.s),
        Text(
          'Cuando termine un viaje, toca «Guardar en Mis conductores». Aquí tendrás su transporte y, si lo permite, su '
          'teléfono para llamarle aunque no tengas internet.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: Letra.cuerpo,
            color: Paleta.de(context).tenue,
          ),
        ),
      ],
    ),
  );
}

class _Conductor extends ConsumerStatefulWidget {
  const new({required this.conductor, required this.reciente, super.key});

  final ConductorGuardado conductor;

  /// Recién consultado: si está disponible todavía vale.
  final bool reciente;

  @override
  ConsumerState<_Conductor> createState() => _ConductorState();
}

class _ConductorState extends ConsumerState<_Conductor> {
  bool _quitando = false;
  PedidoFallido? _fallo;

  Future<void> _quitar() async {
    final c = widget.conductor;
    final si = await confirmar(
      context,
      titulo: '¿Quitar a ${primerNombre(c.nombre)}?',
      detalle: 'Sale de tu lista y su teléfono se borra de este móvil. Para guardarlo otra vez tendrás que volver a viajar juntos.',
      si: 'Quitar',
      no: 'Dejarlo',
    );
    if (!si || !mounted || _quitando) return;
    setState(() {
      _quitando = true;
      _fallo = null;
    });
    try {
      await ref.read(misConductoresProvider.notifier).quitar(c);
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    } finally {
      if (mounted) setState(() => _quitando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // El servidor ha contestado después: ya hay red y se puede volver a probar.
    ref.listen(misConductoresProvider.select((e) => e.hora), (_, _) {
      if (_fallo?.motivo == MotivoFallo.sinRed) setState(() => _fallo = null);
    });
    final c = widget.conductor;
    final quitar = _quitando
        ? const SizedBox(
            width: 56,
            height: 56,
            child: Padding(
              padding: EdgeInsets.all(Medidas.m),
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
          )
        : BotonRedondo(
            key: const Key('quitar-conductor'),
            icono: Icons.delete,
            descripcion: 'Quitar a ${primerNombre(c.nombre)}',
            grande: true,
            alPulsar: _quitar,
          );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Tarjeta(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DatosConductor(
              nombre: c.nombre,
              tipo: c.tipo,
              marca: c.marca,
              color: c.color,
              disponible: widget.reciente ? c.disponible : null,
            ),
            const SizedBox(height: Medidas.sm),
            if (c.telefono case final telefono?)
              Contacto(telefono: telefono, principal: false, otro: quitar)
            else
              Row(
                children: [
                  const Expanded(
                    child: Nota(
                      texto: 'No tiene el teléfono visible.',
                      icono: Icons.phone_disabled,
                    ),
                  ),
                  const SizedBox(width: Medidas.sm),
                  quitar,
                ],
              ),
            if (_fallo case final fallo?) ...[
              const SizedBox(height: Medidas.s),
              Nota(
                key: const Key('fallo-quitar'),
                texto: 'No se pudo quitar. ${fallo.mensaje}',
                icono: Icons.error,
                error: true,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
