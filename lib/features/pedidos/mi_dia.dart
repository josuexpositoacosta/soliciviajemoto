import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

@immutable
class MiDiaEstado {
  const new({this.ganado, this.hora, this.cargando = false, this.fallo});

  /// Por moneda; null = aún no se sabe.
  final List<Ganado>? ganado;

  /// De cuándo es [ganado].
  final DateTime? hora;
  final bool cargando;
  final PedidoFallido? fallo;

  static DateTime _dia(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  static DateTime _lunes(DateTime d) =>
      _dia(d).subtract(Duration(days: d.weekday - 1));

  /// Lo de ayer no se enseña como si fuera de hoy.
  Periodo? hoy(DateTime ahora) {
    final h = hora;
    if (h == null || _dia(h) != _dia(ahora)) return null;
    return Periodo([for (final g in ganado!) (g.viajesHoy, g.hoy, g.moneda)]);
  }

  Periodo? semana(DateTime ahora) {
    final h = hora;
    if (h == null || _lunes(h) != _lunes(ahora)) return null;
    return Periodo([
      for (final g in ganado!) (g.viajesSemana, g.semana, g.moneda),
    ]);
  }
}

/// Los viajes de hoy o de la semana y lo ganado en cada moneda. Las monedas no se suman entre sí.
class Periodo {
  new(List<(int, double, String)> filas)
    : viajes = filas.fold(0, (n, f) => n + f.$1),
      cantidades = [
        for (final (n, cuanto, moneda) in filas)
          if (n > 0) '${precioTexto(cuanto)} $moneda',
      ];

  final int viajes;
  final List<String> cantidades;
}

/// «Mi día» del conductor. Se consulta al abrir la app y al terminar un viaje, nunca en bucle; mientras, vale la copia del
/// teléfono.
class MiDiaControl extends Notifier<MiDiaEstado> {
  bool _pidiendo = false;
  bool _otraVez = false;

  @override
  MiDiaEstado build() {
    _pidiendo = false;
    _otraVez = false;
    final id = ref.watch(usuarioConPerfilProvider);
    if (id != null) unawaited(_abrir(ref, id));
    return const MiDiaEstado();
  }

  Future<void> _abrir(Ref r, String usuario) async {
    final copia = await r
        .read(copiaLocalProvider)
        .leer(usuario, ParteCopia.dia);
    if (!r.mounted) return;
    if (copia != null && state.ganado == null) {
      try {
        state = MiDiaEstado(
          ganado: [
            for (final f in copia['ganado'] as List)
              Ganado.desde(f as Map<String, dynamic>),
          ],
          hora: DateTime.fromMillisecondsSinceEpoch(copia['hora'] as int),
        );
      } on Object {
        // Guardada por otra versión de la app.
      }
    }
    await actualizar();
  }

  /// La app vuelve a estar delante: solo se pregunta si cambió el día o si la última vez falló.
  void alVolver() {
    if (_pidiendo || (state.hora == null && state.fallo == null)) return;
    final alDia = state.hoy(ref.read(relojProvider)()) != null;
    if (!alDia || state.fallo != null) unawaited(actualizar());
  }

  Future<void> actualizar() async {
    if (_pidiendo) {
      _otraVez = true;
      return;
    }
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    _pidiendo = true;
    state = MiDiaEstado(ganado: state.ganado, hora: state.hora, cargando: true);
    try {
      do {
        _otraVez = false;
        final ganado = await r.read(pedidosRepositorioProvider).miDia();
        if (!r.mounted) return;
        final hora = r.read(relojProvider)();
        state = MiDiaEstado(ganado: ganado, hora: hora, cargando: _otraVez);
        unawaited(
          r.read(copiaLocalProvider).guardar(usuario, ParteCopia.dia, {
            'hora': hora.millisecondsSinceEpoch,
            'ganado': [for (final g in ganado) g.aMapa()],
          }),
        );
      } while (_otraVez);
    } on PedidoFallido catch (e) {
      if (!r.mounted) return;
      state = MiDiaEstado(ganado: state.ganado, hora: state.hora, fallo: e);
    }
    _pidiendo = false;
  }
}

final miDiaProvider = NotifierProvider<MiDiaControl, MiDiaEstado>(
  MiDiaControl.new,
);

/// En P10: los viajes de hoy y lo ganado, en una fila que abre el detalle.
class TarjetaMiDia extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final estado = ref.watch(miDiaProvider);
    final hoy = estado.hoy(ref.read(relojProvider)());
    final texto = hoy == null
        ? estado.cargando
              ? 'Mirando tus viajes…'
              : 'Sin los datos de hoy todavía'
        : hoy.viajes == 0
        ? 'Hoy aún no has terminado viajes'
        : 'Hoy: ${viajesTexto(hoy.viajes)} · ${hoy.cantidades.join(' + ')}';
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    return Semantics(
      button: true,
      child: Material(
        color: p.superficie,
        borderRadius: radio,
        child: InkWell(
          key: const Key('mi-dia'),
          borderRadius: radio,
          onTap: () => context.push(Rutas.miDia).ignore(),
          child: Padding(
            padding: const EdgeInsets.all(Medidas.m),
            child: Row(
              children: [
                const IconoCirculo(icono: Icons.payments),
                const SizedBox(width: Medidas.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Mi día',
                        style: TextStyle(
                          fontSize: Letra.cuerpo,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: Medidas.xxs),
                      Text(
                        texto,
                        key: const Key('mi-dia-texto'),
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
    );
  }
}

/// El detalle: hoy y esta semana.
class MiDiaPantalla extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estado = ref.watch(miDiaProvider);
    final ahora = ref.read(relojProvider)();
    final hora = estado.hora;
    final fallo = estado.fallo;
    return PantallaConPie(
      cabecera: const Cabecera(titulo: 'Mi día'),
      cuerpo: [
        if (fallo != null) ...[
          Nota(
            key: const Key('fallo-mi-dia'),
            texto: hora == null
                ? fallo.mensaje
                : '${fallo.mensaje} Esto es lo último que se sabe.',
            icono: fallo.motivo == MotivoFallo.sinRed
                ? Icons.cloud_off
                : Icons.error,
            error: true,
          ),
          const SizedBox(height: Medidas.m),
        ],
        _Resumen(
          key: const Key('resumen-hoy'),
          titulo: 'Hoy',
          periodo: estado.hoy(ahora),
          cargando: estado.cargando,
        ),
        const SizedBox(height: Medidas.sm),
        _Resumen(
          key: const Key('resumen-semana'),
          titulo: 'Esta semana',
          periodo: estado.semana(ahora),
          cargando: estado.cargando,
        ),
        const SizedBox(height: Medidas.m),
        const Nota(
          texto: 'Se suman los precios acordados de los viajes terminados. La semana empieza el lunes.',
          icono: Icons.info,
        ),
        if (hora != null) ...[
          const SizedBox(height: Medidas.s),
          Nota(
            texto:
                'Actualizado: ${pasadoTexto(hora, ahora)} a las '
                '${horaTexto(hora, de24: MediaQuery.alwaysUse24HourFormatOf(context))}',
            icono: Icons.schedule,
          ),
        ],
      ],
      pie: [
        Boton(
          key: const Key('actualizar-mi-dia'),
          texto: 'Actualizar',
          tipo: TipoBoton.tonal,
          icono: Icons.refresh,
          cargando: estado.cargando,
          alPulsar: () =>
              unawaited(ref.read(miDiaProvider.notifier).actualizar()),
        ),
      ],
    );
  }
}

class _Resumen extends StatelessWidget {
  const new({
    required this.titulo,
    required this.periodo,
    required this.cargando,
    super.key,
  });

  final String titulo;

  /// null = no se sabe.
  final Periodo? periodo;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final periodo = this.periodo;
    return Tarjeta(
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EtiquetaGrupo(titulo),
            const SizedBox(height: Medidas.xs),
            if (periodo == null)
              Text(
                cargando ? 'Mirando tus viajes…' : 'Sin datos todavía',
                style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
              )
            else ...[
              Text(
                periodo.viajes == 0
                    ? 'Sin viajes terminados'
                    : viajesTexto(periodo.viajes),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              for (final c in periodo.cantidades) ...[
                const SizedBox(height: Medidas.xs),
                Text(
                  c,
                  style: Letra.titular(Letra.titulo, color: p.primarioTexto),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
