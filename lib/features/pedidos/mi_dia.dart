import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/archivo/archivo_viajes.dart';
import 'package:soliciviajemoto/features/archivo/lista_viajes.dart';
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

  static DateTime _dia(DateTime d) => enCuba(d).fecha;

  static DateTime _lunes(DateTime d) =>
      _dia(d).subtract(Duration(days: enCuba(d).diaSemana - 1));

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
  new(List<(int, double, String?)> filas)
    : viajes = filas.fold(0, (n, f) => n + f.$1),
      sinImporte = filas.fold(0, (n, f) => f.$3 == null ? n + f.$1 : n),
      cantidades = [
        for (final (n, cuanto, moneda) in filas)
          if (n > 0 && moneda != null) '${precioTexto(cuanto)}\u00A0$moneda',
      ];

  final int viajes;

  /// Los que no tienen importe: a acordar y sin apuntar.
  final int sinImporte;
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

/// Lo ganado hoy y esta semana. Vale de pestaña y de pantalla aparte: solo entonces lleva «Volver».
class MiDiaPantalla extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final estado = ref.watch(miDiaProvider);
    final ahora = ref.read(relojProvider)();
    final hora = estado.hora;
    final fallo = estado.fallo;
    final conDomicilios = ref.watch(
      archivoProvider.select(
        (a) =>
            a.lista?.any((v) => v.soyConductor && v.domicilio != null) ?? false,
      ),
    );
    // Cuándo se supo: lo de hoy, solo la hora.
    final cuando = hora == null
        ? null
        : [
            if (pasadoTexto(hora, ahora) case final dia
                when enCuba(hora).fecha != enCuba(ahora).fecha)
              dia,
            horaTexto(hora, de24: MediaQuery.alwaysUse24HourFormatOf(context)),
          ].join(' ');
    void alActualizar() {
      unawaited(ref.read(miDiaProvider.notifier).actualizar());
      unawaited(ref.read(archivoProvider.notifier).actualizar());
    }

    final actualizar = estado.cargando
        ? const SizedBox.square(
            dimension: Medidas.altoToque,
            child: Padding(
              padding: EdgeInsets.all(Medidas.sm),
              child: CircularProgressIndicator(
                strokeWidth: 3,
                semanticsLabel: 'Actualizando',
              ),
            ),
          )
        : cuando == null
        ? BotonRedondo(
            key: const Key('actualizar-mi-dia'),
            icono: Icons.refresh,
            descripcion: 'Actualizar',
            alPulsar: alActualizar,
          )
        : ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 160),
            child: ChipOpcion(
              key: const Key('actualizar-mi-dia'),
              icono: Icons.refresh,
              texto: cuando,
              descripcion: 'Actualizar. Lo que se ve es de $cuando',
              seleccionado: false,
              margen: Medidas.sm,
              alPulsar: alActualizar,
            ),
          );
    final faltaApuntar = (estado.semana(ahora)?.sinImporte ?? 0) > 0;
    const ayuda = BotonAyuda(guia: guiaMiDia, vidrio: false);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
            child: Column(
              children: [
                if (Navigator.of(context).canPop())
                  Cabecera(
                    titulo: 'Mi día',
                    accion: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        actualizar,
                        const SizedBox(width: Medidas.s),
                        ayuda,
                      ],
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Medidas.m,
                      Medidas.m,
                      Medidas.m,
                      Medidas.s,
                    ),
                    // Con la letra grande los botones bajan.
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: Medidas.s,
                      runSpacing: Medidas.s,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Hoy',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        ),
                        Wrap(
                          spacing: Medidas.s,
                          runSpacing: Medidas.s,
                          children: [actualizar, ayuda],
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          Medidas.m,
                          Medidas.s,
                          Medidas.m,
                          Medidas.m + MediaQuery.paddingOf(context).bottom,
                        ),
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (fallo != null) ...[
                                    Nota(
                                      key: const Key('fallo-mi-dia'),
                                      texto: hora == null
                                          ? fallo.mensaje
                                          : '${fallo.mensaje} Esto es lo último que se sabe.',
                                      icono: fallo.motivo == MotivoFallo.sinRed
                                          ? Icons.cloud_off
                                          : Icons.error,
                                      tono: TonoNota.error,
                                    ),
                                    const SizedBox(height: Medidas.m),
                                  ],
                                  _Hoy(
                                    key: const Key('resumen-hoy'),
                                    periodo: estado.hoy(ahora),
                                    cargando: estado.cargando,
                                  ),
                                  const SizedBox(height: Medidas.m),
                                  _Semana(
                                    key: const Key('resumen-semana'),
                                    periodo: estado.semana(ahora),
                                    cargando: estado.cargando,
                                  ),
                                  const SizedBox(height: Medidas.m),
                                  // A la vista, sin tocar: la lista puede ser larga.
                                  Text(
                                    [
                                      'Es lo acordado o apuntado de los viajes terminados. La semana empieza el lunes.',
                                      if (conDomicilios) 'De un domicilio cuenta solo tu envío, no el dinero que le llevas a quien lo manda.',
                                      if (faltaApuntar) 'Lo cobrado se puede apuntar hasta 7 días.',
                                    ].join(' '),
                                    style: TextStyle(
                                      fontSize: Letra.pequeno,
                                      color: p.tenue,
                                    ),
                                  ),
                                  const SizedBox(height: Medidas.m),
                                ],
                              ),
                            ),
                            const ListaViajes(soloConductor: true),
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
      ),
    );
  }
}

/// Lo de hoy: la cifra en grande. Las monedas no se suman entre sí.
class _Hoy extends StatelessWidget {
  const new({required this.periodo, required this.cargando, super.key});

  /// null = no se sabe.
  final Periodo? periodo;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final periodo = this.periodo;
    if (periodo == null) return _SinDatos(cargando: cargando);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (periodo.cantidades.isNotEmpty)
            Text(
              periodo.cantidades.join(' + '),
              style: Letra.titular(Letra.display, color: p.primarioTexto),
            ),
          Text(
            periodo.viajes == 0
                ? 'Sin viajes terminados'
                : viajesTexto(periodo.viajes),
            style: const TextStyle(
              fontSize: Letra.grande,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (periodo.sinImporte > 0)
            Text(
              periodo.sinImporte == 1
                  ? '1 viaje a precio a acordar: no suma dinero hasta que apuntes lo que cobraste.'
                  : '${periodo.sinImporte} viajes a precio a acordar: no suman dinero hasta que apuntes lo que '
                        'cobraste.',
              style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
            ),
        ],
      ),
    );
  }
}

class _Semana extends StatelessWidget {
  const new({required this.periodo, required this.cargando, super.key});

  final Periodo? periodo;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final periodo = this.periodo;
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.date_range, color: p.tenue),
          const SizedBox(width: Medidas.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Esta semana',
                  style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                ),
                if (periodo == null)
                  _SinDatos(cargando: cargando)
                else ...[
                  if (periodo.cantidades.isNotEmpty)
                    Text(
                      periodo.cantidades.join(' + '),
                      style: const TextStyle(
                        fontSize: Letra.grande,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  Text(
                    periodo.viajes == 0
                        ? 'Sin viajes terminados'
                        : viajesTexto(periodo.viajes),
                    style: const TextStyle(fontSize: Letra.cuerpo),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SinDatos extends StatelessWidget {
  const new({required this.cargando});

  final bool cargando;

  @override
  Widget build(BuildContext context) => Text(
    cargando ? 'Mirando tus viajes…' : 'Sin datos todavía',
    style: TextStyle(fontSize: Letra.cuerpo, color: Paleta.de(context).tenue),
  );
}
