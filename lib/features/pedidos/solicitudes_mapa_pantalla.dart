import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Las solicitudes cerca en el mapa: tocar una enseña su tarjeta. Usa la misma lista que el inicio, que se renueva al mismo
/// ritmo, así que abrir el mapa no gasta datos.
class SolicitudesMapaPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<SolicitudesMapaPantalla> createState() =>
      _SolicitudesMapaPantallaState();
}

class _SolicitudesMapaPantallaState
    extends ConsumerState<SolicitudesMapaPantalla> {
  /// La que tocó; hasta entonces, la más próxima.
  String? _elegida;
  bool _aLaVista = true;

  // Se guarda porque al cerrarse la pantalla ya no se puede leer `ref`.
  late final ConductorControl _control;

  @override
  void initState() {
    super.initState();
    _control = ref.read(conductorProvider.notifier);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Con otra pantalla encima no se consulta.
    _aLaVista = TickerMode.valuesOf(context).enabled;
    scheduleMicrotask(() {
      if (!mounted) return;
      _control.mapa(activa: _aLaVista);
      _abrirElegido();
    });
  }

  @override
  void dispose() {
    _control.mapa(activa: false);
    super.dispose();
  }

  /// El cliente le eligió mientras miraba el mapa.
  void _abrirElegido() {
    if (!mounted || !_aLaVista) return;
    final id = _control.tomarElegido();
    if (id != null) context.pushReplacement(Rutas.viajeConductor(id));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(conductorProvider.select((e) => e.viajes), (_, _) {
      _abrirElegido();
    });
    final estado = ref.watch(conductorProvider);
    final yo = ref.watch(
      compartirPosicionProvider.select((e) => e.lectura?.punto),
    );
    final lista = [
      for (final s in estado.solicitudes ?? const <SolicitudCercana>[])
        if (s.recogida != null) s,
    ];
    final tocada = lista.where((s) => s.id == _elegida).firstOrNull;
    final actual = tocada ?? lista.firstOrNull;
    // La que miraba ya no está y se enseña otra.
    final perdida = _elegida != null && tocada == null && actual != null;
    // Sin elegir entre varias se ven todas: que se sepa que hay más que la de la hoja.
    final todas = tocada == null && lista.length > 1;
    // En texto y en orden: el refresco trae otra lista, y el mapa solo se mueve si cambian los sitios.
    final recogidas = [for (final s in lista) '${s.recogida}']..sort();

    // Varias recogidas pueden caer en el mismo punto: van en un solo marcador, que las pasa una a una.
    final sitios = <LatLng, List<SolicitudCercana>>{};
    for (final s in lista) {
      (sitios[s.recogida!] ??= []).add(s);
    }
    return Scaffold(
      body: MapaViaje(
        puntos: todas
            ? [?yo, for (final s in lista) s.recogida!]
            : [?yo, ?actual?.recogida, ?actual?.destinoPunto],
        encuadre: (todas ? recogidas.join() : actual?.id, yo == null),
        estado: lista.length > 1
            ? EstadoSobreMapa(
                texto: '${lista.length} solicitudes',
                icono: Icons.hail,
              )
            : null,
        tocables: true,
        alVolver: () =>
            context.canPop() ? context.pop() : context.go(Rutas.inicio),
        marcadores: [
          if (yo != null)
            MarcadorMapa(
              punto: yo,
              tamano: const Size.square(64),
              // No se toca: que no tape a una recogida.
              hijo: IgnorePointer(
                child: Semantics(
                  container: true,
                  label: 'Tú',
                  child: const MarcadorYo(),
                ),
              ),
            ),
          if (actual?.destinoPunto case final destino? when !todas)
            marcadorDestino(destino),
          for (final MapEntry(key: punto, value: aqui) in sitios.entries)
            if (!aqui.contains(actual)) _marcador(punto, aqui, null),
          // La elegida, la última: queda encima.
          if (actual != null)
            _marcador(actual.recogida!, sitios[actual.recogida!]!, actual),
        ],
        hoja: Hoja(
          recogidos: perdida ? 2 : 1,
          separacion: Medidas.sm,
          children: actual == null
              ? _vacia(estado)
              : [
                  if (perdida)
                    const Nota(
                      key: Key('ya-no-esta'),
                      texto: 'La que mirabas ya no está. Esta es la primera de la lista.',
                      icono: Icons.info,
                    ),
                  _Ficha(solicitud: actual),
                  if (lista.length > 1) _pasar(lista, lista.indexOf(actual)),
                  if (estado.fallo != null) _fallo(estado.fallo!),
                  _Detalle(solicitud: actual),
                ],
        ),
      ),
    );
  }

  Widget _fallo(PedidoFallido fallo) => Nota(
    key: const Key('fallo-solicitudes'),
    texto: fallo.motivo == MotivoFallo.sinRed
        ? 'Sin conexión: puede haber cambiado. Se vuelve a intentar cada minuto.'
        : fallo.mensaje,
    icono: fallo.motivo == MotivoFallo.sinRed ? Icons.cloud_off : Icons.error,
    error: true,
  );

  List<Widget> _vacia(ConductorEstado estado) {
    final disponible = ref.read(perfilProvider).value?.disponible ?? false;
    return [
      if (estado.fallo case final fallo?)
        _fallo(fallo)
      else
        Nota(
          key: const Key('mapa-vacio'),
          texto: !disponible
              ? 'Activa «Disponible» en el inicio para ver las solicitudes.'
              : estado.sinPosicion
              ? 'Buscando tu ubicación para ver las solicitudes de cerca…'
              : estado.solicitudes == null
              ? 'Buscando solicitudes…'
              : 'Ahora no hay solicitudes cerca. Se mira cada minuto mientras tengas esto abierto.',
          icono: Icons.notifications_none,
        ),
    ];
  }

  MarcadorMapa _marcador(
    LatLng punto,
    List<SolicitudCercana> aqui,
    SolicitudCercana? actual,
  ) {
    final s = actual ?? aqui.first;
    return MarcadorMapa(
      punto: punto,
      tamano: const Size.square(56),
      hijo: _Marcador(
        key: Key('punto-${aqui.first.id}'),
        cuantas: aqui.length,
        elegida: actual != null,
        descripcion:
            '${s.paraTi ? 'Te eligió a ti. ' : ''}'
            'Recogida ${distanciaTexto(s.distancia)}'
            '${s.destino == null ? '' : ', a ${s.destino}'}'
            '${aqui.length > 1 ? '. Hay ${aqui.length} solicitudes aquí' : ''}',
        alPulsar: () => setState(
          () => _elegida = actual == null
              ? s.id
              : aqui[(aqui.indexOf(actual) + 1) % aqui.length].id,
        ),
      ),
    );
  }

  /// Pasar de una a otra sin acertar en el mapa: también con lector de pantalla.
  Widget _pasar(List<SolicitudCercana> lista, int i) => Row(
    children: [
      BotonRedondo(
        key: const Key('solicitud-anterior'),
        icono: Icons.chevron_left,
        descripcion: 'Solicitud anterior',
        alPulsar: () =>
            setState(() => _elegida = lista[(i - 1) % lista.length].id),
      ),
      Expanded(
        child: Text(
          '${i + 1} de ${lista.length}',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: Letra.cuerpo,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      BotonRedondo(
        key: const Key('solicitud-siguiente'),
        icono: Icons.chevron_right,
        descripcion: 'Solicitud siguiente',
        alPulsar: () =>
            setState(() => _elegida = lista[(i + 1) % lista.length].id),
      ),
    ],
  );
}

/// Lo imprescindible, que se ve con la hoja recogida: a cuánto está, lo largo que es y ofrecer.
class _Ficha extends ConsumerWidget {
  const new({required this.solicitud});

  final SolicitudCercana solicitud;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final s = solicitud;
    return Column(
      key: Key('ficha-${s.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s.paraTi) ...[
          TeEligio(solicitud: s),
          const SizedBox(height: Medidas.sm),
        ],
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Medidas.s,
          runSpacing: Medidas.xs,
          children: [
            Text(
              distanciaTexto(s.distancia),
              semanticsLabel: 'Recogida ${distanciaTexto(s.distancia)} de ti',
              style: Letra.titular(Letra.subtitulo, color: p.primarioTexto),
            ),
            Etiqueta(
              texto: cuandoTexto(context, s.hora, ref.read(relojProvider)()),
              icono: s.hora == null ? Icons.bolt : Icons.schedule,
              tono: Tono.acento,
            ),
          ],
        ),
        const SizedBox(height: Medidas.s),
        LargoViaje(solicitud: s),
        const SizedBox(height: Medidas.sm),
        Boton(
          key: const Key('ofrecer-en-mapa'),
          texto: textoOfrecer(s),
          alPulsar: () => context.push(Rutas.ofertar(s.id)).ignore(),
        ),
      ],
    );
  }
}

/// Lo demás de la solicitud, al subir la hoja.
class _Detalle extends StatelessWidget {
  const new({required this.solicitud});

  final SolicitudCercana solicitud;

  @override
  Widget build(BuildContext context) {
    final s = solicitud;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s.oferta case final o?) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: EtiquetaOferta(oferta: o),
          ),
          const SizedBox(height: Medidas.sm),
        ],
        Ruta(
          recogidaEtiqueta: 'Recogida aproximada',
          recogida: s.referencia ?? 'El cliente no dio referencia',
          destino: s.destino,
        ),
        if (s.nota case final nota?) ...[
          const SizedBox(height: Medidas.sm),
          Nota(texto: nota, icono: Icons.sticky_note_2),
        ],
        const SizedBox(height: Medidas.sm),
        const Nota(
          texto: 'Las distancias son en línea recta. El punto exacto lo verás si te eligen.',
          icono: Icons.info,
        ),
      ],
    );
  }
}

class _Marcador extends StatelessWidget {
  const new({
    required this.cuantas,
    required this.elegida,
    required this.descripcion,
    required this.alPulsar,
    super.key,
  });

  final int cuantas;
  final bool elegida;
  final String descripcion;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final frente = elegida ? Colores.sobrePrimario : p.primarioTexto;
    // La elegida también crece: no se distingue solo por el color.
    final lado = elegida ? 52.0 : 40.0;
    return Semantics(
      container: true,
      button: true,
      selected: elegida,
      label: descripcion,
      excludeSemantics: true,
      onTap: alPulsar,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: alPulsar,
        child: Center(
          child: Container(
            width: lado,
            height: lado,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: elegida ? Colores.primario : p.superficie,
              shape: BoxShape.circle,
              border: Border.all(
                color: elegida ? Colores.blanco : p.primarioTexto,
                width: 3,
              ),
              boxShadow: p.sombraElevada,
            ),
            child: cuantas > 1
                ? Text(
                    '$cuantas',
                    textScaler: TextScaler.noScaling,
                    style: Letra.titular(
                      Letra.grande,
                      color: frente,
                      espaciado: 0,
                    ),
                  )
                : Icon(Icons.hail, size: 22, color: frente),
          ),
        ),
      ),
    );
  }
}
