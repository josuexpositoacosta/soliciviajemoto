import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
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
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion_pantalla.dart';

/// El viaje conseguido, para el conductor: a quién recoge, dónde, y Llamar / SMS si el cliente dio su teléfono.
class ViajeConductorPantalla extends ConsumerStatefulWidget {
  const new({required this.solicitudId, super.key});

  final String solicitudId;

  @override
  ConsumerState<ViajeConductorPantalla> createState() =>
      _ViajeConductorPantallaState();
}

enum _Cierre { terminar, cancelar }

class _ViajeConductorPantallaState
    extends ConsumerState<ViajeConductorPantalla> {
  _Cierre? _cerrando;
  bool _cerrado = false;
  PedidoFallido? _fallo;

  Future<void> _cerrar(Viaje v, _Cierre como) async {
    final terminar = como == _Cierre.terminar;
    final si = await confirmar(
      context,
      titulo: terminar ? '¿Terminó el viaje?' : '¿Cancelar el viaje?',
      detalle: terminar
          ? 'Se guarda como hecho y sale de tus viajes en curso.'
          : 'Avisa antes a ${primerNombre(v.nombre)} si puedes: tendrá que pedir otro.',
      si: terminar ? 'Sí, terminado' : 'Sí, cancelar',
      no: 'Volver',
    );
    if (!si || !mounted || _cerrando != null) return;
    setState(() {
      _cerrando = como;
      _fallo = null;
    });
    final control = ref.read(conductorProvider.notifier);
    try {
      await (terminar ? control.terminar(v) : control.cancelar(v));
      if (!mounted) return;
      _cerrado = true;
      context.go(Rutas.inicio);
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    } finally {
      if (mounted) setState(() => _cerrando = null);
    }
  }

  Future<void> _abrir(Future<bool> Function(String) como, String numero) async {
    if (await como(numero) || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('No se pudo abrir. Marca tú el $numero.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(conductorProvider);
    final v = estado.viaje(widget.solicitudId);
    if (v == null) {
      return PantallaConPie(
        cabecera: const Cabecera(titulo: 'Tu viaje'),
        cuerpo: [
          if (!_cerrado)
            Nota(
              key: const Key('viaje-ya-no'),
              texto: estado.noticia ?? 'Este viaje ya no está en curso.',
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
    final p = Paleta.de(context);
    final telefono = v.telefono;
    final marcador = ref.read(telefonoProvider);
    final ahora = ref.read(relojProvider)();
    final ocupado = _cerrando != null;
    final luego = v.recogidaEn.isAfter(ahora.add(const Duration(minutes: 1)));
    return PantallaConPie(
      cabecera: const Cabecera(titulo: 'Tu viaje'),
      cuerpo: [
        Align(
          alignment: Alignment.centerLeft,
          child: Etiqueta(
            texto: luego
                ? 'Recogida: ${cuandoTexto(context, v.recogidaEn, ahora)}'
                : v.llegaMin == null
                ? 'Te espera ahora'
                : 'Dijiste que llegas en ${v.llegaMin} min',
            icono: Icons.schedule,
          ),
        ),
        const SizedBox(height: Medidas.m),
        Row(
          children: [
            Avatar(iniciales: inicialesDe(v.nombre), grande: true),
            const SizedBox(width: Medidas.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    v.nombre,
                    key: const Key('viaje-nombre'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (telefono != null)
                    SelectableText(
                      telefono,
                      style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Medidas.m),
        Tarjeta(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Ruta(
                recogida: v.referencia ?? 'El cliente no dio referencia',
                destino: v.destino,
              ),
              const SizedBox(height: Medidas.xs),
              EnlaceAccion(
                key: const Key('ver-recogida'),
                texto: 'Ver la recogida en el mapa',
                icono: Icons.map,
                alPulsar: () => Navigator.of(context)
                    .push<void>(
                      MaterialPageRoute(
                        builder: (_) => _MapaRecogida(
                          recogida: v.recogida,
                          destino: v.destinoPunto,
                        ),
                      ),
                    )
                    .ignore(),
              ),
              const SizedBox(height: Medidas.s),
              Text(
                'Precio acordado',
                style: TextStyle(fontSize: Letra.mini, color: p.tenue),
              ),
              const SizedBox(height: Medidas.xxs),
              Text(
                '${precioTexto(v.precio)} ${v.moneda}',
                style: Letra.titular(Letra.titulo, color: p.primarioTexto),
              ),
              if (v.nota case final nota?) ...[
                const SizedBox(height: Medidas.sm),
                Nota(texto: nota, icono: Icons.sticky_note_2),
              ],
            ],
          ),
        ),
        const SizedBox(height: Medidas.m),
        if (_fallo case final fallo?) ...[
          Nota(
            key: const Key('error-viaje'),
            texto: fallo.dudoso
                ? '${fallo.mensaje} Repetirlo no hace daño.'
                : fallo.mensaje,
            icono: Icons.error,
            error: true,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        Boton(
          key: const Key('boton-terminar'),
          texto: 'Terminar viaje',
          tipo: TipoBoton.tonal,
          icono: Icons.check,
          cargando: _cerrando == _Cierre.terminar,
          alPulsar: ocupado ? null : () => _cerrar(v, _Cierre.terminar),
        ),
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('boton-cancelar-viaje'),
          texto: 'Cancelar viaje',
          tipo: TipoBoton.peligro,
          alto: Medidas.altoToque,
          cargando: _cerrando == _Cierre.cancelar,
          alPulsar: ocupado ? null : () => _cerrar(v, _Cierre.cancelar),
        ),
      ],
      pie: [
        if (telefono == null)
          const Nota(
            key: Key('sin-telefono'),
            texto: 'El cliente no dejó su teléfono, pero él tiene el tuyo y puede llamarte.',
            icono: Icons.phone_disabled,
          )
        else ...[
          Boton(
            key: const Key('boton-llamar'),
            texto: 'Llamar',
            icono: Icons.call,
            alPulsar: () => _abrir(marcador.llamar, telefono),
          ),
          const SizedBox(height: Medidas.s),
          Boton(
            key: const Key('boton-sms'),
            texto: 'Enviar SMS',
            tipo: TipoBoton.tonal,
            icono: Icons.sms,
            alPulsar: () => _abrir(marcador.sms, telefono),
          ),
        ],
      ],
    );
  }
}

/// La recogida exacta (y el destino, si se marcó). Solo se abre si se pide: el mapa gasta datos.
class _MapaRecogida extends StatelessWidget {
  const new({required this.recogida, required this.destino});

  final LatLng recogida;
  final LatLng? destino;

  @override
  Widget build(BuildContext context) {
    final destino = this.destino;
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              initialCenter: recogida,
              initialZoom: 16,
              minZoom: 2,
              maxZoom: 19,
              backgroundColor: Paleta.de(context).mapa,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
            ),
            children: [
              const TeselasCarto(),
              MarkerLayer(
                markers: [
                  if (destino != null)
                    Marker(
                      point: destino,
                      width: 40,
                      height: 40,
                      alignment: Alignment.topCenter,
                      child: const Icon(
                        Icons.location_on,
                        size: 40,
                        color: Colores.primarioFuerte,
                      ),
                    ),
                  Marker(
                    point: recogida,
                    width: 64,
                    height: 64,
                    child: const MarcadorYo(),
                  ),
                ],
              ),
            ],
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(Medidas.m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BotonRedondo(
                    icono: Icons.arrow_back,
                    descripcion: 'Volver',
                    tono: TonoRedondo.vidrio,
                    alPulsar: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  const AtribucionMapa(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
