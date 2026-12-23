import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/conductores/visibilidad.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// D3 · En el perfil del conductor: su ficha pública y si le pueden guardar. Encender la ficha enseña antes cómo se verá;
/// apagar es siempre un toque.
class VisibilidadConductor extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<VisibilidadConductor> createState() =>
      _VisibilidadConductorState();
}

class _VisibilidadConductorState extends ConsumerState<VisibilidadConductor> {
  /// Por qué no se pudo encender «Que me guarden».
  PedidoFallido? _fallo;

  void _verFicha() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _HojaFicha(),
  ).ignore();

  void _cambiarFicha(bool si) {
    if (si) return _verFicha();
    unawaited(ref.read(visibilidadProvider.notifier).apagar(Permiso.ficha));
  }

  Future<void> _cambiarGuardarme(bool si) async {
    final control = ref.read(visibilidadProvider.notifier);
    setState(() => _fallo = null);
    if (!si) return control.apagar(Permiso.guardarme);
    try {
      await control.encender(Permiso.guardarme);
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(visibilidadProvider);
    final permisos = estado.permisos;
    final fallo = estado.fallo;
    return Column(
      key: const Key('visibilidad'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EtiquetaGrupo('Cómo te encuentran los clientes'),
        const SizedBox(height: Medidas.s),
        if (fallo != null) ...[
          Nota(
            key: const Key('fallo-visibilidad'),
            texto: permisos == null
                ? fallo.mensaje
                : '${fallo.mensaje} Esto es lo último que se sabe.',
            icono: fallo.motivo == MotivoFallo.sinRed
                ? Icons.cloud_off
                : Icons.error,
            error: true,
          ),
          const SizedBox(height: Medidas.s),
        ],
        if (permisos == null)
          if (fallo == null)
            const Nota(
              texto: 'Mirando cómo tienes tu ficha…',
              icono: Icons.hourglass_empty,
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: ChipOpcion(
                key: const Key('reintentar-visibilidad'),
                texto: 'Reintentar',
                icono: Icons.refresh,
                seleccionado: false,
                alPulsar: ref.read(visibilidadProvider.notifier).actualizar,
              ),
            )
        else ...[
          FilaInterruptor(
            key: const Key('interruptor-ficha'),
            titulo: 'Ficha pública',
            detalle: permisos.ficha
                ? 'Encendida: ven tu nombre y tu transporte, y te pueden buscar.'
                : 'Apagada: solo se ve qué transporte llevas y a qué distancia estás.',
            valor: permisos.ficha,
            cambiando: estado.encendiendo == Permiso.ficha,
            alCambiar: _cambiarFicha,
          ),
          if (estado.pendiente(Permiso.ficha))
            const _PorApagar(key: Key('ficha-por-apagar')),
          if (permisos.ficha)
            EnlaceAccion(
              key: const Key('ver-ficha'),
              texto: 'Ver mi ficha',
              icono: Icons.visibility,
              alPulsar: _verFicha,
            )
          else
            const SizedBox(height: Medidas.s),
          FilaInterruptor(
            key: const Key('interruptor-guardarme'),
            titulo: 'Que me guarden mis clientes',
            detalle: permisos.guardarme
                ? 'Quien ya viajó contigo puede guardarte para llamarte otro día. Si lo apagas, sales de todas sus listas.'
                : 'Nadie te tiene guardado. Si lo enciendes, tendrán que guardarte de nuevo.',
            valor: permisos.guardarme,
            cambiando: estado.encendiendo == Permiso.guardarme,
            alCambiar: (si) => unawaited(_cambiarGuardarme(si)),
          ),
          if (estado.pendiente(Permiso.guardarme))
            const _PorApagar(key: Key('guardarme-por-apagar')),
          if (_fallo case final fallo?) ...[
            const SizedBox(height: Medidas.s),
            Nota(
              key: const Key('fallo-guardarme'),
              texto: 'Sigue apagado. ${fallo.mensaje}',
              icono: Icons.error,
              error: true,
            ),
          ],
        ],
      ],
    );
  }
}

/// Apagado en el teléfono, sin confirmar por el servidor.
class _PorApagar extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(top: Medidas.s),
    child: Nota(
      texto: 'Falta que llegue al servidor: hasta entonces los clientes pueden seguir viéndolo. Se enviará solo al volver la conexión.',
      icono: Icons.cloud_off,
      error: true,
    ),
  );
}

/// La ficha tal como la verán, qué significa activarla y el botón de hacerlo.
class _HojaFicha extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_HojaFicha> createState() => _HojaFichaState();
}

class _HojaFichaState extends ConsumerState<_HojaFicha> {
  late Future<Vehiculo?> _vehiculo = _leer();
  PedidoFallido? _fallo;

  Future<Vehiculo?> _leer() => ref.read(perfilProvider.notifier).vehiculo();

  Future<void> _activar() async {
    setState(() => _fallo = null);
    try {
      await ref.read(visibilidadProvider.notifier).encender(Permiso.ficha);
      if (mounted) Navigator.of(context).pop();
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    }
  }

  List<Widget> _previa(Vehiculo v, Perfil perfil) {
    final (loVen, siLoSaben) = v.chapa == null
        ? (
            'Tu teléfono lo ve',
            'por tu teléfono, si ya lo saben y lo escriben entero',
          )
        : (
            'Tu teléfono y tu chapa los ve',
            'por tu teléfono o tu chapa, si ya los saben y los escriben enteros',
          );
    return [
      Tarjeta(
        key: const Key('previa-ficha'),
        color: Paleta.de(context).superficieAlta,
        child: DatosConductor(
          nombre: perfil.nombre,
          tipo: v.tipo,
          marca: v.marca,
          color: v.color,
          disponible: perfil.disponible,
        ),
      ),
      Nota(
        texto:
            'Qué ven: solo lo de arriba. $loVen únicamente el cliente que acepta tu oferta.',
        icono: Icons.visibility,
      ),
      Nota(
        texto:
            'Cómo te encuentran: por tu nombre, o $siLoSaben. Les sale esta misma ficha, sin el número.',
        icono: Icons.search,
      ),
      const Nota(
        texto: 'En el mapa solo sales cuando estás disponible, y con una posición aproximada.',
        icono: Icons.location_on,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(visibilidadProvider);
    final perfil = ref.watch(perfilProvider).value;
    final activa = estado.permisos?.ficha ?? false;
    return SingleChildScrollView(
      child: FutureBuilder<Vehiculo?>(
        future: _vehiculo,
        builder: (context, respuesta) {
          final listo = respuesta.connectionState == ConnectionState.done;
          final v = respuesta.data;
          final previa = listo && v != null && perfil != null;
          return Hoja(
            children: [
              Semantics(
                header: true,
                child: Text(
                  activa ? 'Así ven tu ficha' : 'Así se verá tu ficha',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (previa)
                ..._previa(v, perfil)
              else if (!listo)
                const Center(child: CircularProgressIndicator())
              else ...[
                const Nota(
                  key: Key('previa-sin-datos'),
                  texto: 'No pudimos traer los datos de tu transporte para enseñarte la ficha.',
                  icono: Icons.cloud_off,
                  error: true,
                ),
                Boton(
                  key: const Key('reintentar-previa'),
                  texto: 'Reintentar',
                  icono: Icons.refresh,
                  tipo: TipoBoton.tonal,
                  alPulsar: () => setState(() => _vehiculo = _leer()),
                ),
              ],
              if (_fallo case final fallo?)
                Nota(
                  key: const Key('fallo-activar-ficha'),
                  texto: 'Tu ficha sigue apagada. ${fallo.mensaje}',
                  icono: Icons.error,
                  error: true,
                ),
              if (previa && !activa)
                Boton(
                  key: const Key('activar-ficha'),
                  texto: 'Activar mi ficha',
                  cargando: estado.encendiendo != null,
                  alPulsar: _activar,
                ),
              Boton(
                key: const Key('cerrar-ficha'),
                texto: activa ? 'Cerrar' : 'Ahora no',
                tipo: TipoBoton.tonal,
                alPulsar: estado.encendiendo != null
                    ? null
                    : () => Navigator.of(context).pop(),
              ),
              SizedBox(height: MediaQuery.paddingOf(context).bottom),
            ],
          );
        },
      ),
    );
  }
}
