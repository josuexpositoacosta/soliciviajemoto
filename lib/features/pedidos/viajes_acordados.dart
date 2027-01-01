import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart' show horaEntera;
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';

/// Aún no toca ver venir al conductor.
bool esParaLuego(Viaje v, DateTime ahora) =>
    v.recogidaEn.difference(ahora) > Cadencia.margenRecogida;

/// Lo que se le dice al cliente antes de terminar o cancelar [v].
String avisoCierreCliente(
  Viaje v,
  Cierre como, {
  required bool llego,
  required DateTime ahora,
}) {
  final nombre = primerNombre(v.nombre);
  if (como == Cierre.terminar) {
    return 'Se guarda como hecho y se avisa a $nombre.';
  }
  final que = llego
      ? '$nombre ya te espera: se le avisará.'
      : esParaLuego(v, ahora)
      ? 'Se avisará a $nombre.'
      : v.domicilio != null
      ? '$nombre ya va a recogerlo: se le avisará.'
      : '$nombre ya va por ti: se le avisará.';
  return '$que Para ${v.domicilio == null ? 'viajar' : 'mandarlo'} tendrás que pedir otra vez.';
}

/// Un viaje ya acordado, o uno que acabó y aún no ha visto cómo: cuándo, con quién, y desde aquí mismo llamar o cancelar.
class TarjetaAcordado extends ConsumerStatefulWidget {
  const new({required this.enCurso, required this.clave, super.key});

  final EnCurso enCurso;
  final Key clave;

  @override
  ConsumerState<TarjetaAcordado> createState() => _TarjetaAcordadoState();
}

class _TarjetaAcordadoState extends ConsumerState<TarjetaAcordado> {
  bool _cancelando = false;

  /// Por qué no se pudo cancelar.
  String? _error;

  Future<void> _cancelar(Viaje v) async {
    final e = widget.enCurso;
    final si = await confirmarCierre(
      context,
      Cierre.cancelar,
      aviso: avisoCierreCliente(
        v,
        Cierre.cancelar,
        llego: e.llegadaEn != null,
        ahora: ref.read(relojProvider)(),
      ),
      recogida: v.recogidaEn,
      ahora: ref.read(relojProvider)(),
      domicilio: v.domicilio != null,
    );
    if (!si || !mounted || _cancelando) return;
    setState(() {
      _cancelando = true;
      _error = null;
    });
    final control = ref.read(pedidoEnCursoProvider.notifier);
    try {
      await control.cancelar(v.id);
      control.quitar(v.id);
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _error = falloTexto(e));
    } finally {
      if (mounted) setState(() => _cancelando = false);
    }
  }

  (IconData, String, String) _textos(EnCurso e) {
    final v = e.viaje;
    final quien = v == null ? 'Tu conductor' : primerNombre(v.nombre);
    final d = e.solicitud.domicilio;
    final ahora = ref.read(relojProvider)();
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final hora = e.solicitud.hora;
    final cuando = hora == null
        ? null
        : '${diaTexto(hora, ahora)} ${aLasTexto(hora, de24: de24)}';
    final destino = e.solicitud.destino;
    return switch (e.solicitud.estado) {
      EstadoSolicitud.completada => (
        Icons.check_circle,
        'Tu domicilio se entregó',
        'Ver las cuentas',
      ),
      EstadoSolicitud.cancelada =>
        d == null
            ? (
                Icons.cancel,
                '$quien canceló el viaje',
                cuando == null
                    ? 'Pedir otra vez'
                    : 'Era ${cuando.toLowerCase()}',
              )
            : (Icons.cancel, '$quien no puede llevarlo', 'Ver por qué'),
      _ when d != null => (
        Icons.local_shipping,
        d.recogidoEn == null
            ? '$quien va a recogerlo'
            : '$quien lleva tu paquete',
        'Ver por dónde va',
      ),
      _ when e.llegadaEn != null => (
        Icons.where_to_vote,
        'Tu conductor ya llegó',
        v == null ? 'Ver el conductor' : '$quien te espera',
      ),
      _ when cuando != null => (
        Icons.schedule,
        cuando,
        [
          if (v != null) 'Con $quien',
          if (destino != null) 'a $destino',
        ].join(' '),
      ),
      _ => (
        Icons.handshake,
        v == null ? 'Tienes un viaje acordado' : '$quien va por ti',
        v == null || destino == null ? 'Ver el conductor' : 'A $destino',
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final e = widget.enCurso;
    final v = e.asignada ? e.viaje : null;
    final fallo = e.fallo;
    final (icono, titulo, detalle) = _textos(e);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    final nombre = v == null ? '' : primerNombre(v.nombre);
    final botones = [
      if (v?.telefono case final telefono?)
        BotonRedondo(
          key: Key('llamar-${v!.id}'),
          icono: Icons.call,
          descripcion: 'Llamar a $nombre',
          tono: TonoRedondo.exito,
          alPulsar: () => contactar(
            context,
            ref,
            Medio.llamada,
            telefono,
            origen: Origen.viaje(v.id),
          ),
        ),
      // Recogido ya no se cancela.
      if (v != null && e.solicitud.domicilio?.recogidoEn == null)
        BotonRedondo(
          key: Key('cancelar-${v.id}'),
          icono: Icons.close,
          descripcion: v.domicilio == null
              ? 'Cancelar el viaje con $nombre'
              : 'Cancelar el domicilio con $nombre',
          tono: TonoRedondo.peligro,
          alPulsar: _cancelando ? null : () => _cancelar(v),
        ),
    ];
    final debajo = letraMuyGrande(context);
    final datos = Semantics(
      button: true,
      child: InkWell(
        key: widget.clave,
        borderRadius: radio,
        onTap: () => context.push(Rutas.miViaje(e.solicitud.id)).ignore(),
        child: Padding(
          padding: const EdgeInsets.all(Medidas.sm),
          child: Row(
            children: [
              Icon(
                fallo == null ? icono : Icons.cloud_off,
                color: p.primarioTexto,
              ),
              const SizedBox(width: Medidas.s),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      horaEntera(titulo),
                      style: const TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (detalle.isNotEmpty) ...[
                      const SizedBox(height: Medidas.xxs),
                      Text(
                        detalle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          color: p.tenue,
                        ),
                      ),
                    ],
                    if (fallo != null) ...[
                      const SizedBox(height: Medidas.xxs),
                      SinComprobar(fallo),
                    ],
                    if (_error case final error?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: TextStyle(
                            fontSize: Letra.pequeno,
                            fontWeight: FontWeight.w600,
                            color: p.peligro,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (botones.isEmpty) Icon(Icons.chevron_right, color: p.tenue),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: Medidas.s),
      child: Material(
        color: p.primarioSuave,
        borderRadius: radio,
        child: debajo
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  datos,
                  if (botones.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Medidas.sm,
                        0,
                        Medidas.sm,
                        Medidas.sm,
                      ),
                      child: Row(
                        spacing: Medidas.m,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: botones,
                      ),
                    ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: datos),
                  for (final b in botones) ...[
                    b,
                    const SizedBox(width: Medidas.s),
                  ],
                ],
              ),
      ),
    );
  }
}

/// Lo que se ve salió de la copia del teléfono.
class SinComprobar extends StatelessWidget {
  const new(this.fallo, {super.key});

  final MotivoFallo fallo;

  @override
  Widget build(BuildContext context) => Text(
    fallo == MotivoFallo.sinRed
        ? 'Sin conexión: puede haber cambiado.'
        : 'No se pudo comprobar: puede haber cambiado.',
    key: const Key('pedido-sin-comprobar'),
    style: const TextStyle(
      fontSize: Letra.pequeno,
      fontWeight: FontWeight.w600,
    ),
  );
}

/// El servidor no deja acordar otro: se enseñan los que tiene, para terminar o cancelar uno sin salir de donde está.
/// [mensaje], el suyo: «Ya tienes 3 viajes acordados sin terminar: …».
Future<void> ensenarAcordados(
  BuildContext context,
  WidgetRef ref,
  String mensaje,
) {
  // Puede haber alguno que aquí aún no se sepa.
  ref.read(pedidoEnCursoProvider.notifier).comprobarAhora();
  List<EnCurso> los(WidgetRef ref) => [
    for (final e in ref.watch(todoEnCursoProvider))
      if (e.asignada) e,
  ];
  return abrirHoja<void>(
    context,
    titulo: mensaje.split(' sin terminar').first,
    cuerpo: (context, _) => Consumer(
      builder: (context, ref, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Termina o cancela uno para pedir otro.'),
          for (final e in los(ref))
            TarjetaAcordado(
              key: ValueKey(e.solicitud.id),
              enCurso: e,
              clave: Key('acordado-${e.solicitud.id}'),
            ),
        ],
      ),
    ),
    pie: (context) => [
      Boton(
        key: const Key('cerrar-acordados'),
        texto: 'Cerrar',
        tipo: TipoBoton.tonal,
        alPulsar: () => Navigator.of(context).pop(),
      ),
    ],
  );
}
