import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart' show horaEntera;
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/actividades/actividad.dart';
import 'package:soliciviajemoto/features/actividades/actividad_pantalla.dart';
import 'package:soliciviajemoto/features/actividades/actividades.dart';
import 'package:soliciviajemoto/features/actividades/proponer_pantalla.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart'
    show deCuandoTexto;
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show letraMuyGrande;
import 'package:soliciviajemoto/features/ubicacion/boton_ubicarse.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// AC1 · Dónde hay gente hoy y esta semana. Sin internet, lo último visto con su hora.
class ActividadesPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ActividadesPantalla> createState() =>
      _ActividadesPantallaState();
}

class _ActividadesPantallaState extends ConsumerState<ActividadesPantalla> {
  bool _semana = false;
  bool _ubicando = false;

  @override
  void initState() {
    super.initState();
    scheduleMicrotask(() {
      if (mounted) unawaited(_pedir());
    });
  }

  Future<void> _pedir({LatLng? punto, bool yaMismo = false}) => ref
      .read(actividadesProvider.notifier)
      .abrir(punto: punto ?? ref.read(aquiProvider), yaMismo: yaMismo);

  Future<void> _ubicar() async {
    setState(() => _ubicando = true);
    try {
      final l = await ref.read(busquedaGpsProvider.notifier).leer(pedir: true);
      if (mounted) await _pedir(punto: l.punto, yaMismo: true);
    } on GpsNoDisponible catch (e) {
      if (mounted) avisarSinGps(context, ref, e);
    } finally {
      if (mounted) setState(() => _ubicando = false);
    }
  }

  Future<void> _elegirSitio() async {
    final elegido = await ElegirPuntoPantalla.abrir(
      context,
      titulo: '¿Cerca de dónde?',
      boton: 'Buscar aquí',
    );
    if (mounted && elegido != null) {
      await _pedir(punto: elegido.punto, yaMismo: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = ref.watch(actividadesProvider);
    if (e.leido && !e.encendida) {
      return const PantallaConPie(
        cabecera: _Cabecera(),
        cuerpo: [
          MensajeCentrado(
            key: Key('actividades-apagadas'),
            icono: Icons.event,
            titulo: yaNoEsta,
          ),
        ],
        pie: [],
      );
    }
    final ahora = ref.read(relojProvider)();
    final lista = e.lista;
    // Las que ya acabaron no salen, tampoco sin internet.
    final vivas = [
      for (final a in lista?.filas ?? const <Actividad>[])
        if (!a.pasada(ahora)) a,
    ];
    final filas = _semana
        ? vivas
        : vivas.where((a) => a.esDeHoy(ahora)).toList();
    // Van por hora de inicio: si la última ya es de otro día, las de hoy están todas.
    final ultima = lista?.filas.lastOrNull;
    final hayMas =
        lista?.tras != null &&
        (_semana || (ultima?.esDeHoy(ahora) ?? true));
    final vacio = lista != null && filas.isEmpty && !hayMas;
    return PantallaConPie(
      cabecera: const _Cabecera(),
      enBarra: true,
      porPartes: [
        SliverToBoxAdapter(child: _arriba(e, ahora)),
        if (lista == null)
          SliverToBoxAdapter(child: _sinLista(e))
        else
          _filas(e, filas, ahora, hayMas: hayMas),
        if (lista != null)
          SliverToBoxAdapter(
            child: _abajo(e, ahora, conMapa: vivas.isNotEmpty || e.enMapa),
          ),
      ],
      pie: _pie(e, vacio: vacio),
    );
  }

  Widget _arriba(Actividades e, DateTime ahora) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (e.fallo case final fallo? when e.lista != null) ...[
        Nota(
          key: const Key('actividades-guardadas'),
          texto:
              '${fallo.sinRed ? 'Sin internet.' : fallo.texto} Esta lista es ${_deCuando(e, ahora)}.',
          icono: fallo.sinRed ? Icons.cloud_off : Icons.error,
          tono: TonoNota.aviso,
        ),
        const SizedBox(height: Medidas.sm),
      ],
      Segmentado<bool>(
        key: const Key('hoy-o-semana'),
        valor: _semana,
        opciones: const [
          (valor: false, texto: 'Hoy', icono: Icons.today),
          (valor: true, texto: 'Esta semana', icono: Icons.event),
        ],
        alCambiar: (v) => setState(() => _semana = v),
      ),
      const SizedBox(height: Medidas.m),
    ],
  );

  String _deCuando(Actividades e, DateTime ahora) => switch (e.visto) {
    final visto? => deCuandoTexto(
      visto,
      ahora,
      de24: MediaQuery.alwaysUse24HourFormatOf(context),
    ),
    null => 'de antes',
  };

  Widget _sinLista(Actividades e) {
    final fallo = e.fallo;
    if (fallo == null) {
      return Column(
        key: const Key('buscando-actividades'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: const EtiquetaGrupo('Buscando actividades cerca…'),
          ),
          const SizedBox(height: Medidas.sm),
          const Tarjeta(child: SizedBox(height: Medidas.altoControl)),
        ],
      );
    }
    if (fallo.sinSitio) {
      return const MensajeCentrado(
        key: Key('actividades-sin-sitio'),
        icono: Icons.wrong_location,
        titulo: '¿Cerca de dónde busco?',
        detalle: 'No sabemos dónde estás. Dilo tú o enciende la ubicación.',
      );
    }
    return MensajeCentrado(
      key: const Key('actividades-fallo'),
      icono: fallo.sinRed ? Icons.cloud_off : Icons.error,
      titulo: fallo.sinRed ? 'Sin internet' : 'No se pudo buscar',
      detalle: fallo.sinRed
          ? 'Activa los datos o el Wi-Fi y prueba otra vez.'
          : fallo.texto,
    );
  }

  Widget _filas(
    Actividades e,
    List<Actividad> filas,
    DateTime ahora, {
    required bool hayMas,
  }) {
    final control = ref.read(actividadesProvider.notifier);
    final desde = ref.watch(aquiProvider) ?? e.desde;
    return ListaPorPartes<Actividad>(
      filas: filas,
      clave: (a) => a.clave,
      tarjeta: const EdgeInsets.symmetric(vertical: Medidas.xs),
      separador: Divider(
        height: 1,
        thickness: 1,
        indent: Medidas.m,
        endIndent: Medidas.m,
        color: Paleta.de(context).borde,
      ),
      fila: (_, a, i) {
        final dia = diaTexto(a.empieza, ahora);
        return FilaActividad(
          a,
          key: Key('actividad-${a.clave}'),
          desde: desde,
          avisa: e.aviso(a) != null,
          // El día, solo en la primera de cada uno.
          dia: !_semana || (i > 0 && diaTexto(filas[i - 1].empieza, ahora) == dia)
              ? null
              : a.esDeHoy(ahora)
              ? 'Hoy'
              : dia,
          alPulsar: () => ActividadPantalla.abrir(context, a),
        );
      },
      hayMas: hayMas,
      pedirMas: (_) => control.mas(),
      pidiendoMas: e.pidiendoMas,
      refrescando: e.cargando,
      fallo: e.falloMas,
      vacio: hayMas
          // Lo traído ya pasó, pero quedan otras.
          ? Center(
              child: ChipOpcion(
                key: const Key('traer-mas'),
                texto: e.falloMas ?? 'Traer las siguientes',
                icono: Icons.refresh,
                seleccionado: false,
                alPulsar: control.mas,
              ),
            )
          : MensajeCentrado(
              key: const Key('sin-actividades'),
              icono: Icons.event_busy,
              titulo: _semana
                  ? 'Esta semana no hay nada apuntado'
                  : 'Hoy no hay nada apuntado',
              detalle: _semana
                  ? 'Si sabes de algo, propónlo.'
                  : 'Mira esta semana, o propón algo que sepas.',
            ),
    );
  }

  Widget _abajo(Actividades e, DateTime ahora, {required bool conMapa}) {
    final control = ref.read(actividadesProvider.notifier);
    final propuestas = e.propuestas;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (conMapa) ...[
          const SizedBox(height: Medidas.sm),
          FilaInterruptor(
            key: const Key('actividades-en-mapa'),
            titulo: 'Ver en el mapa',
            detalle: 'Las de hoy salen como puntos en tu mapa',
            valor: e.enMapa,
            alCambiar: (si) => unawaited(control.verEnMapa(si: si)),
          ),
        ],
        if (propuestas.isNotEmpty) ...[
          const SizedBox(height: Medidas.sm),
          ListaFilas(
            key: const Key('mis-propuestas'),
            titulo: 'Tus propuestas',
            filas: [
              for (final p in propuestas)
                FilaAccion(
                  key: Key('propuesta-${p.id}'),
                  icono: iconoPropuesta(p),
                  titulo: p.nombre.trim().isEmpty ? 'Sin nombre' : p.nombre,
                  detalle: estadoPropuesta(p),
                  tono: p.estado == EstadoPropuesta.rechazada
                      ? Tono.peligro
                      : Tono.neutro,
                  alPulsar: () => abrirPropuesta(context, p),
                ),
            ],
          ),
        ],
        if (e.fallo == null && e.visto != null) ...[
          const SizedBox(height: Medidas.xs),
          EnlaceAccion(
            key: const Key('refrescar-actividades'),
            texto: e.cargando
                ? 'Actualizando…'
                : 'Lista ${_deCuando(e, ahora)} · Actualizar',
            icono: Icons.refresh,
            alPulsar: e.cargando ? null : () => _pedir(yaMismo: true),
          ),
        ],
      ],
    );
  }

  List<Widget> _pie(Actividades e, {required bool vacio}) {
    final fallo = e.fallo;
    if (fallo != null && fallo.sinSitio && e.lista == null) {
      return [
        Boton(
          key: const Key('elegir-en-mapa'),
          texto: 'Elegir en el mapa',
          icono: Icons.map,
          alPulsar: _elegirSitio,
        ),
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('encender-ubicacion'),
          texto: 'Encender la ubicación',
          icono: Icons.my_location,
          tipo: TipoBoton.tonal,
          cargando: _ubicando,
          alPulsar: _ubicar,
        ),
      ];
    }
    return [
      if (fallo != null)
        Boton(
          key: const Key('actualizar-actividades'),
          texto: 'Actualizar la lista',
          icono: Icons.refresh,
          cargando: e.cargando,
          alPulsar: () => _pedir(yaMismo: true),
        )
      else if (vacio && !_semana)
        Boton(
          key: const Key('ver-semana'),
          texto: 'Ver esta semana',
          icono: Icons.event,
          alPulsar: () => setState(() => _semana = true),
        ),
      // Sin saber los tipos no se puede proponer; con el cupo del servidor a cero, tampoco.
      if (e.lista?.quedan != null) ...[
        if (fallo != null || vacio && !_semana)
          const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('proponer-actividad'),
          texto: 'Proponer una actividad',
          icono: Icons.add,
          tipo: TipoBoton.tonal,
          alPulsar: () => ProponerPantalla.abrir(
            context,
            ref.read(actividadesProvider.notifier).porEscribir(),
          ),
        ),
      ],
    ];
  }
}

class _Cabecera extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => const Cabecera(
    titulo: 'Actividades',
    accion: BotonAyuda(guia: guiaActividades, vidrio: false),
  );
}

/// Una actividad en la lista o en la hoja del mapa: la hora grande, qué es, dónde y a cuánto.
class FilaActividad extends StatelessWidget {
  const new(
    this.actividad, {
    required this.alPulsar,
    super.key,
    this.desde,
    this.dia,
    this.avisa = false,
  });

  final Actividad actividad;
  final LatLng? desde;

  /// Encima, si es la primera de su día.
  final String? dia;

  /// Tiene puesto «Avisarme antes».
  final bool avisa;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final a = actividad;
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final horas = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          horaEntera(horaTexto(a.empieza, de24: de24)),
          style: Letra.titular(
            Letra.grande,
            color: p.primarioTexto,
            espaciado: 0,
          ),
        ),
        Text(
          horaEntera('a ${horaTexto(a.acaba, de24: de24)}'),
          style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
        ),
      ],
    );
    final que = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          a.nombre,
          style: const TextStyle(
            fontSize: Letra.cuerpo,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: Medidas.xxs),
        Text(
          a.lugar(desde),
          style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
        ),
      ],
    );
    // Con la letra muy grande, la hora va encima y no al lado.
    final apilada = letraMuyGrande(context);
    return Semantics(
      container: true,
      button: true,
      child: InkWell(
        onTap: alPulsar,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Medidas.m,
            vertical: Medidas.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (dia case final dia?) ...[
                EtiquetaGrupo(dia),
                const SizedBox(height: Medidas.xs),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!apilada) ...[
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: MediaQuery.textScalerOf(context).scale(84),
                      ),
                      child: horas,
                    ),
                    const SizedBox(width: Medidas.sm),
                  ],
                  Expanded(
                    child: apilada
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              horas,
                              const SizedBox(height: Medidas.xs),
                              que,
                            ],
                          )
                        : que,
                  ),
                  const SizedBox(width: Medidas.s),
                  if (avisa) ...[
                    Icon(
                      Icons.notifications_active,
                      size: 20,
                      color: p.primarioTexto,
                      semanticLabel: 'Te avisamos antes',
                    ),
                    const SizedBox(width: Medidas.xs),
                  ],
                  Icon(iconoDeClave(a.icono), color: p.tenue),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
