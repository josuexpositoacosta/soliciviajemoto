import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart';

/// Un viaje conseguido, para el conductor: ir a la recogida, «Ya llegué» y «Terminar viaje». Una acción principal cada vez.
/// Al inicio del conductor le toca escuchar si el cliente cancela.
class ViajeConductorPantalla extends ConsumerStatefulWidget {
  const new({required this.solicitudId, super.key});

  final String solicitudId;

  @override
  ConsumerState<ViajeConductorPantalla> createState() =>
      _ViajeConductorPantallaState();
}

enum _Accion { llegar, terminar, cancelar }

class _ViajeConductorPantallaState
    extends ConsumerState<ViajeConductorPantalla> {
  _Accion? _haciendo;
  bool _cerrado = false;
  PedidoFallido? _fallo;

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
      if (mounted) setState(() => _fallo = e);
      return false;
    } finally {
      if (mounted) setState(() => _haciendo = null);
    }
  }

  Future<void> _llegar(Viaje v) => _hacer(
    _Accion.llegar,
    () => ref.read(conductorProvider.notifier).llegar(v),
  );

  Future<void> _cerrar(Viaje v, {required bool terminar}) async {
    final si = await confirmar(
      context,
      titulo: terminar ? '¿Terminó el viaje?' : '¿Cancelar el viaje?',
      detalle: terminar
          ? 'Se guarda como hecho, cuenta en «Mi día» y sale de tus viajes en curso.'
          : 'Avisa antes a ${primerNombre(v.nombre)} si puedes: tendrá que pedir otro.',
      si: terminar ? 'Sí, terminado' : 'Sí, cancelar',
      no: 'Volver',
      peligro: !terminar,
    );
    if (!si || !mounted) return;
    final control = ref.read(conductorProvider.notifier);
    final hecho = await _hacer(
      terminar ? _Accion.terminar : _Accion.cancelar,
      () async {
        await (terminar ? control.terminar(v) : control.cancelar(v));
        _cerrado = true;
      },
    );
    if (hecho && mounted) context.go(Rutas.inicio);
  }

  void _volver() => Navigator.of(context).canPop()
      ? Navigator.of(context).pop()
      : context.go(Rutas.inicio);

  String _cuando(Viaje v) {
    final ahora = ref.read(relojProvider)();
    if (v.llegadaEn case final hora?) {
      final desde = horaTexto(
        hora,
        de24: MediaQuery.alwaysUse24HourFormatOf(context),
      );
      return 'Llegaste a las $desde. ${primerNombre(v.nombre)} ya lo sabe';
    }
    return v.recogidaEn.isAfter(ahora.add(const Duration(minutes: 1)))
        ? 'Recogida: ${cuandoTexto(context, v.recogidaEn, ahora)}'
        : v.llegaMin == null
        ? 'Te espera ahora'
        : 'Dijiste que llegas en ${v.llegaMin} min';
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
    final telefono = v.telefono;
    final ocupado = _haciendo != null;
    final llego = v.llegadaEn != null;
    final destino = v.destinoPunto;
    return Scaffold(
      body: MapaConHoja(
        mapa: MapaViaje(
          puntos: [v.recogida, ?destino],
          alVolver: _volver,
          estado: EstadoSobreMapa(
            texto: _cuando(v),
            icono: llego ? Icons.where_to_vote : Icons.schedule,
          ),
          marcadores: [
            if (destino != null) marcadorDestino(destino),
            marcadorRecogida(v.recogida),
          ],
        ),
        hoja: Hoja(
          children: [
            PersonaViaje(viaje: v),
            if (llego)
              _terminar(v, principal: true, ocupado: ocupado)
            else
              Boton(
                key: const Key('boton-ya-llegue'),
                texto: 'Ya llegué',
                icono: Icons.where_to_vote,
                alto: 64,
                cargando: _haciendo == _Accion.llegar,
                alPulsar: ocupado ? null : () => _llegar(v),
              ),
            if (_fallo case final fallo?)
              Nota(
                key: const Key('error-viaje'),
                texto: falloDeViaje(fallo.mensaje, dudoso: fallo.dudoso),
                icono: Icons.error,
                error: true,
              )
            else if (estado.falloViajes)
              const Nota(
                key: Key('viaje-sin-comprobar'),
                texto: 'Sin conexión: puede haber cambiado. Llamar y SMS funcionan sin internet.',
                icono: Icons.cloud_off,
                error: true,
              ),
            if (telefono == null)
              const Nota(
                key: Key('sin-telefono'),
                texto: 'El cliente no dejó su teléfono, pero él tiene el tuyo y puede llamarte.',
                icono: Icons.phone_disabled,
              )
            else
              Contacto(telefono: telefono, principal: false),
            Ruta(
              recogida: v.referencia ?? 'El cliente no dio referencia',
              destino: v.destino,
            ),
            if (v.nota case final nota?)
              Nota(texto: nota, icono: Icons.sticky_note_2),
            if (!llego)
              EnlaceMapas(
                key: const Key('mapas-recogida'),
                texto: 'Cómo llegar a la recogida',
                punto: v.recogida,
                nombre: 'Recogida',
              )
            else if (destino != null)
              EnlaceMapas(
                key: const Key('mapas-destino'),
                texto: 'Cómo llegar al destino',
                punto: destino,
                nombre: v.destino ?? 'Destino',
              ),
            if (!llego || destino != null)
              const Nota(
                texto: 'Abre la app de mapas de tu teléfono, que puede gastar datos.',
                icono: Icons.info,
              ),
            if (telefono != null) TelefonoEscrito(telefono),
            if (!llego) _terminar(v, principal: false, ocupado: ocupado),
            Boton(
              key: const Key('boton-cancelar-viaje'),
              texto: 'Cancelar viaje',
              tipo: TipoBoton.peligro,
              alto: Medidas.altoToque,
              cargando: _haciendo == _Accion.cancelar,
              alPulsar: ocupado ? null : () => _cerrar(v, terminar: false),
            ),
          ],
        ),
      ),
    );
  }

  /// La principal tras «Ya llegué»; antes, abajo, por si se le olvidó decirlo.
  Widget _terminar(Viaje v, {required bool principal, required bool ocupado}) =>
      Boton(
        key: const Key('boton-terminar'),
        texto: 'Terminar viaje',
        tipo: principal ? TipoBoton.primario : TipoBoton.tonal,
        icono: Icons.check,
        alto: principal ? 64 : Medidas.altoControl,
        cargando: _haciendo == _Accion.terminar,
        alPulsar: ocupado ? null : () => _cerrar(v, terminar: true),
      );
}
