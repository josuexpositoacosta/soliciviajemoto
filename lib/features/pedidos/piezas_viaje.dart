import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/deslizar.dart';
import 'package:soliciviajemoto/core/mapa/encuadre.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/mapa/trazo.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/letrero_mapa.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/ubicacion/boton_ubicarse.dart'
    show ConAnillo;

/// La recogida: alguien que espera. Con dibujo propio para no confundirla con «Tú».
/// Con [paquete], lo que espera es algo que llevar.
MarcadorMapa marcadorRecogida(LatLng punto, {bool paquete = false}) =>
    MarcadorMapa(
      punto: punto,
      tamano: const Size.square(44),
      hijo: _MarcadorParada(paquete ? null : Icons.hail, 'Recogida'),
    );

/// El destino cuando ya se va hacia él: del mismo tamaño que la recogida, a la que releva.
MarcadorMapa marcadorMeta(LatLng punto) => MarcadorMapa(
  punto: punto,
  tamano: const Size.square(44),
  hijo: const _MarcadorParada(Icons.flag, 'Destino'),
);

/// Quien pidió ayuda, para el que va.
MarcadorMapa marcadorAyuda(LatLng punto, String nombre) => MarcadorMapa(
  punto: punto,
  tamano: const Size.square(44),
  hijo: _MarcadorParada(Icons.sos, nombre),
);

class _MarcadorParada extends StatelessWidget {
  const new(this.icono, this.nombre);

  /// null: el dibujo de «Recoger».
  final IconData? icono;
  final String nombre;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      decoration: BoxDecoration(
        color: p.superficie,
        shape: BoxShape.circle,
        border: Border.all(color: p.acento, width: 3),
        boxShadow: p.sombraElevada,
      ),
      child: icono == null
          ? Semantics(
              label: nombre,
              child: Center(
                child: DibujoPropio(
                  IconoPropio.recoger,
                  lado: 24,
                  color: p.acento,
                ),
              ),
            )
          : Icon(icono, size: 24, color: p.acento, semanticLabel: nombre),
    );
  }
}

/// Dónde está quien mira el mapa; se desliza de un sitio a otro. No se toca: que no tape a otro marcador.
MarcadorMapa marcadorTu(LatLng punto) => MarcadorMapa(
  punto: punto,
  tamano: const Size.square(64),
  hijo: IgnorePointer(
    child: Deslizar(
      punto: punto,
      child: Semantics(container: true, label: 'Tú', child: const MarcadorYo()),
    ),
  ),
);

/// El conductor que viene, con cuándo se supo de él debajo. Se desliza de un sitio a otro. [tenue]: de hace rato.
MarcadorMapa marcadorConductor(
  LatLng punto, {
  required IconData icono,
  required String hace,
  required String descripcion,
  bool tenue = false,
  Key clave = const Key('conductor-viene'),
}) => MarcadorMapa(
  punto: punto,
  // El icono queda en el centro, que es el punto; el letrero, debajo.
  tamano: const Size(96, 40 + 2 * LetreroMapa.alto),
  hijo: IgnorePointer(
    child: Deslizar(
      punto: punto,
      child: Semantics(
        key: clave,
        container: true,
        label: descripcion,
        excludeSemantics: true,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Opacity(
              opacity: tenue ? 0.55 : 1,
              child: MarcadorTransporte(icono: icono),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: LetreroMapa(hace, tenue: tenue),
            ),
          ],
        ),
      ),
    ),
  ),
);

/// El destino: el pin de la línea de tiempo.
MarcadorMapa marcadorDestino(LatLng punto) => MarcadorMapa(
  punto: punto,
  alineacion: Alignment.bottomCenter,
  hijo: const Icon(
    Icons.location_on,
    size: 40,
    color: Colores.primarioFuerte,
    semanticLabel: 'Destino',
  ),
);

/// El mapa de un viaje o de las solicitudes, a pantalla completa con su [hoja]. Encima solo va volver, lo que importa
/// ([estado]), la atribución y centrar.
class MapaViaje extends StatefulWidget {
  const new({
    required this.puntos,
    required this.marcadores,
    required this.hoja,
    super.key,
    this.alVolver,
    this.arriba,
    this.encuadre,
    this.seguir,
    this.tocables = false,
    this.estado,
    this.control,
    this.movil,
    this.buscando,
    this.trazo,
    this.ayuda,
    this.sobreMapa,
    this.arribaALaVista = false,
  });

  /// Como en [MapaConHoja].
  final bool arribaALaVista;

  /// Un botón sobre el mapa, abajo a la izquierda.
  final Widget? sobreMapa;

  /// El «?», arriba a la derecha.
  final Widget? ayuda;

  /// Falta la primera posición de [movil]: lo enseña el botón de centrar.
  final ValueListenable<bool>? buscando;

  /// Quien se mueve a menudo («Tú», yendo a recoger): al cambiar se rehace el mapa, no la pantalla. Se encuadra con
  /// [puntos].
  final ValueListenable<MarcadorMapa?>? movil;

  /// El camino pintado. Se encuadra lo que falta de él.
  final ValueListenable<TrazoMapa?>? trazo;

  /// Lo que tiene que verse al abrir, al tocar «Centrar» y cuando cambia [encuadre].
  final List<LatLng> puntos;
  final Object? encuadre;

  /// Cuando cambia, vuelve a encuadrar [puntos] solo si se salen o quedaron pequeños, y nunca si el usuario movió el mapa
  /// (hasta que toque «Centrar»).
  final Object? seguir;
  final List<MarcadorMapa> marcadores;
  final Hoja hoja;
  final bool tocables;
  final VoidCallback? alVolver;

  /// En vez de volver, [estado] y [ayuda].
  final Widget? arriba;

  /// Lo único que importa, sobre el mapa: cuándo llega.
  final Widget? estado;
  final ControlHoja? control;

  @override
  State<MapaViaje> createState() => _MapaViajeState();
}

class _MapaViajeState extends State<MapaViaje> {
  final _mapa = ControlMapa();

  /// Lo movió el usuario: manda él.
  bool _aMano = false;

  /// Ya se sabía dónde está [MapaViaje.movil]: solo la primera vez se encuadra a la fuerza.
  bool _seSabe = false;

  @override
  void initState() {
    super.initState();
    _seSabe = widget.movil?.value != null;
    widget.movil?.addListener(_alMoverse);
    widget.trazo?.addListener(_alCambiarTrazo);
  }

  @override
  void dispose() {
    widget.movil?.removeListener(_alMoverse);
    widget.trazo?.removeListener(_alCambiarTrazo);
    super.dispose();
  }

  void _alMoverse() {
    final antes = _seSabe;
    _seSabe = widget.movil?.value != null;
    _seguir(obligado: _seSabe && !antes);
  }

  void _alCambiarTrazo() => _seguir(obligado: false);

  @override
  void didUpdateWidget(MapaViaje anterior) {
    super.didUpdateWidget(anterior);
    if (widget.movil != anterior.movil) {
      anterior.movil?.removeListener(_alMoverse);
      widget.movil?.addListener(_alMoverse);
    }
    if (widget.trazo != anterior.trazo) {
      anterior.trazo?.removeListener(_alCambiarTrazo);
      widget.trazo?.addListener(_alCambiarTrazo);
    }
    final obligado = widget.encuadre != anterior.encuadre;
    if (obligado || widget.seguir != anterior.seguir) {
      _seguir(obligado: obligado);
    }
  }

  void _seguir({required bool obligado}) {
    // Mover el mapa avisa a otros widgets: no se puede mientras se construyen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || (!obligado && (_aMano || _cabe()))) return;
      _centrar();
    });
  }

  /// Lo que queda libre entre los botones y la hoja recogida, que tapa como mucho media pantalla.
  Size _hueco() {
    final pantalla = MediaQuery.sizeOf(context);
    return pantalla.width > pantalla.height
        ? Size(pantalla.width * 0.45 - 96, pantalla.height - 160)
        : Size(
            pantalla.width - 96,
            // Medio marcador por lado, los controles de abajo y la tarjeta de arriba, que crece con la letra.
            math.max(
              64,
              pantalla.height * 0.5 -
                  160 -
                  MediaQuery.textScalerOf(context).scale(40),
            ),
          );
  }

  List<LatLng> get _puntos => [
    ...widget.puntos,
    ?widget.movil?.value?.punto,
    ...?widget.trazo?.value?.falta,
  ];

  ({LatLng centro, double zoom}) _vista() => encuadrar(_puntos, _hueco());

  /// Los [MapaViaje.puntos] se ven, y no tan juntos que convenga acercarse.
  bool _cabe() {
    final centro = _mapa.centro;
    final zoom = _mapa.zoom;
    if (centro == null || zoom == null || _vista().zoom > zoom + 1) {
      return false;
    }
    final escala = 256 * math.pow(2, zoom).toDouble();
    // Un poco más que al encuadrar: que no se mueva por unos píxeles.
    final hueco = _hueco() + const Offset(48, 48);
    return _puntos.every((p) {
      final d = (enMundo(p) - enMundo(centro)) * escala;
      return d.dx.abs() <= hueco.width / 2 && d.dy.abs() <= hueco.height / 2;
    });
  }

  void _centrar() {
    _aMano = false;
    final v = _vista();
    _mapa.mover(v.centro, zoom: v.zoom);
  }

  @override
  Widget build(BuildContext context) {
    final inicio = _vista();
    Widget mapa(MarcadorMapa? movil) => MapaCuba(
      centro: inicio.centro,
      zoom: inicio.zoom,
      control: _mapa,
      marcadores: [...widget.marcadores, ?movil],
      marcadoresTocables: widget.tocables,
      alMover: (_, {required conGesto}) {
        if (conGesto) _aMano = true;
      },
      atribucion: false,
      trazo: widget.trazo,
    );
    return MapaConHoja(
      arribaALaVista: widget.arribaALaVista,
      control: widget.control,
      mapa: switch (widget.movil) {
        final movil? => ValueListenableBuilder(
          valueListenable: movil,
          builder: (_, marcador, _) => mapa(marcador),
        ),
        null => mapa(null),
      },
      arriba: Padding(
        padding: const EdgeInsets.all(Medidas.m),
        child:
            widget.arriba ??
            Row(
              children: [
                BotonRedondo(
                  key: const Key('boton-volver'),
                  icono: Icons.arrow_back,
                  descripcion: 'Volver',
                  tono: TonoRedondo.vidrio,
                  alPulsar: widget.alVolver,
                ),
                const SizedBox(width: Medidas.s),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: widget.estado,
                  ),
                ),
                if (widget.ayuda case final ayuda?) ...[
                  const SizedBox(width: Medidas.s),
                  ayuda,
                ],
              ],
            ),
      ),
      abajo: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Medidas.m),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.sobreMapa case final boton?) ...[
                    boton,
                    const SizedBox(height: Medidas.s),
                  ],
                  const AtribucionOsm(),
                ],
              ),
            ),
            const SizedBox(width: Medidas.s),
            ValueListenableBuilder(
              valueListenable:
                  widget.buscando ?? const AlwaysStoppedAnimation(false),
              builder: (_, buscando, _) => ConAnillo(
                girando: buscando,
                child: BotonRedondo(
                  key: const Key('boton-centrar'),
                  icono: buscando
                      ? Icons.location_searching
                      : Icons.center_focus_strong,
                  descripcion: buscando
                      ? 'Buscando tu ubicación. Centrar el mapa'
                      : 'Centrar el mapa',
                  tono: TonoRedondo.vidrio,
                  alPulsar: _centrar,
                ),
              ),
            ),
          ],
        ),
      ),
      hoja: widget.hoja,
    );
  }
}

/// «Yunior llega en 4 min», en vidrio sobre el mapa. El lector lo dice cuando cambia.
class EstadoSobreMapa extends StatelessWidget {
  const new({
    required this.texto,
    required this.icono,
    super.key,
    this.detalle,
  });

  final String texto;
  final IconData icono;

  /// Debajo y más pequeño. Cambia a menudo: el lector no lo repite solo.
  final String? detalle;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Medidas.m,
        vertical: Medidas.sm,
      ),
      decoration: BoxDecoration(
        color: p.vidrio,
        borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
        border: Border.all(color: p.borde),
        boxShadow: p.sombraElevada,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            container: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icono, size: 20, color: p.exito),
                const SizedBox(width: Medidas.s),
                Flexible(
                  child: Text(
                    texto,
                    key: const Key('estado-viaje'),
                    style: Letra.titular(
                      Letra.grande,
                      color: p.texto,
                      espaciado: 0,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (detalle case final detalle?) ...[
            const SizedBox(height: Medidas.xxs),
            Text(
              detalle,
              key: const Key('estado-detalle'),
              style: TextStyle(fontSize: Letra.pequeno, color: p.texto),
            ),
          ],
        ],
      ),
    );
  }
}

/// Quién es la otra parte, [detalle] y el precio acordado.
class PersonaViaje extends StatelessWidget {
  const new({
    required this.viaje,
    required this.detalle,
    super.key,
    this.recibe,
    this.conPrecio = true,
  });

  final Viaje viaje;
  final String detalle;

  /// false si el precio ya está a la vista en otro sitio.
  final bool conPrecio;

  /// Quien recibe el domicilio, en vez de la otra parte del viaje: sin precio, que no es con él.
  final String? recibe;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final importe = importeTexto(viaje.precio, viaje.moneda);
    final precio = Text(
      importe,
      semanticsLabel: viaje.precio == null
          ? importe
          : 'Precio acordado: $importe',
      textAlign: TextAlign.end,
      style: Letra.titular(Letra.grande, color: p.primarioTexto, espaciado: 0),
    );
    // Con la letra muy grande el precio no cabe al lado del nombre.
    final debajo = letraMuyGrande(context);
    final nombre = recibe ?? viaje.nombre;
    return Row(
      children: [
        Avatar(iniciales: inicialesDe(nombre)),
        const SizedBox(width: Medidas.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                nombre,
                key: const Key('viaje-nombre'),
                style: const TextStyle(
                  fontSize: Letra.grande,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: Medidas.xxs),
              Text(
                horaEntera(detalle),
                key: const Key('viaje-detalle'),
                style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
              ),
              if (debajo && conPrecio && recibe == null) precio,
            ],
          ),
        ),
        if (!debajo && conPrecio && recibe == null) ...[
          const SizedBox(width: Medidas.s),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 130),
            child: precio,
          ),
        ],
      ],
    );
  }
}

/// Con esta letra (más del 150 %) lo que iba al lado pasa debajo.
bool letraMuyGrande(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 15;

/// La tarjeta sobre el mapa. Con la letra muy grande lleva solo [titulo]: si ocupa demasiado se escondería, y «Volver» con
/// ella. El [detalle] va entonces en la hoja (`detalleEnHoja`).
Widget tarjetaViaje(
  BuildContext context, {
  required String titulo,
  required String? detalle,
  IconData icono = Icons.route,
}) => TarjetaSiguiente(
  key: const Key('estado-viaje'),
  titulo: titulo,
  detalle: letraMuyGrande(context) ? null : detalle,
  icono: icono,
);

Widget? detalleEnHoja(BuildContext context, String? detalle, IconData icono) =>
    detalle == null || !letraMuyGrande(context)
    ? null
    : Nota(
        key: const Key('estado-detalle'),
        texto: horaEntera(detalle),
        icono: icono,
      );

/// Si lo de la hoja recogida, que tapa media pantalla como mucho, no cabe entero: entonces va delante lo que se toca.
bool hojaApretada(BuildContext context) {
  final alto = MediaQuery.sizeOf(context).height;
  return alto < 340 + 29 * MediaQuery.textScalerOf(context).scale(10);
}

/// La chapa dibujada como una de verdad: es lo que se busca en la calle.
class Chapa extends StatelessWidget {
  const new(this.texto, {super.key, this.pequena = false});

  final String texto;
  final bool pequena;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: pequena ? Medidas.s : Medidas.sm,
      vertical: pequena ? Medidas.xxs : Medidas.xs,
    ),
    decoration: BoxDecoration(
      color: Colores.blanco,
      borderRadius: BorderRadius.circular(Medidas.s),
      border: Border.all(color: Colores.sobrePrimario, width: 2),
    ),
    child: Text(
      texto,
      semanticsLabel: 'Chapa $texto',
      style: Letra.titular(
        pequena ? Letra.grande : Letra.titulo,
        color: Colores.sobrePrimario,
        espaciado: 1,
      ),
    ),
  );
}

/// «Moto Suzuki roja».
String transporteTexto(Viaje v) => [
  if (v.tipo case final tipo? when tipo != TipoTransporte.otro) tipo.nombre,
  ?v.marca,
  ?v.color?.toLowerCase(),
].join(' ');

/// Qué hay que buscar en la calle: la chapa y el transporte.
class QueBuscar extends StatelessWidget {
  const new({required this.viaje, super.key});

  final Viaje viaje;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final chapa = switch (viaje.chapa) {
      final c? => Chapa(c, pequena: true),
      null => null,
    };
    final que = Text(
      transporteTexto(viaje),
      style: TextStyle(
        fontSize: Letra.cuerpo,
        fontWeight: FontWeight.w700,
        color: p.texto,
      ),
    );
    return Container(
      key: const Key('que-buscar'),
      padding: const EdgeInsets.all(Medidas.sm),
      decoration: BoxDecoration(
        color: p.superficieAlta,
        borderRadius: BorderRadius.circular(Medidas.radioControl),
      ),
      child: letraMuyGrande(context)
          ? Wrap(
              spacing: Medidas.sm,
              runSpacing: Medidas.xs,
              children: [?chapa, que],
            )
          : Row(
              children: [
                if (chapa != null) ...[
                  chapa,
                  const SizedBox(width: Medidas.sm),
                ],
                Expanded(child: que),
              ],
            ),
    );
  }
}

/// Las acciones del viaje. Llamar y SMS no necesitan internet; sin teléfono no salen.
class AccionesViaje extends ConsumerWidget {
  const new({required this.viaje, required this.alMas, super.key});

  final Viaje viaje;

  /// null mientras se termina o se cancela.
  final VoidCallback? alMas;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final telefono = viaje.telefono;
    final nombre = primerNombre(viaje.nombre);
    // Solo cuenta lo del cliente a su conductor.
    final origen = viaje.soyConductor ? null : Origen.viaje(viaje.id);
    return FilaAcciones(
      acciones: [
        if (telefono != null) ...[
          AccionRedonda(
            clave: const Key('boton-llamar'),
            icono: Icons.call,
            texto: 'Llamar',
            descripcion: 'Llamar a $nombre',
            tono: TonoRedondo.exito,
            alPulsar: () => contactar(
              context,
              ref,
              Medio.llamada,
              telefono,
              origen: origen,
            ),
          ),
          AccionRedonda(
            clave: const Key('boton-sms'),
            icono: Icons.sms,
            texto: 'SMS',
            descripcion: 'Enviar SMS a $nombre',
            alPulsar: () => contactar(
              context,
              ref,
              Medio.sms,
              telefono,
              origen: origen,
              asunto: asuntoViaje(viaje),
            ),
          ),
        ],
        AccionRedonda(
          clave: const Key('mas-opciones'),
          icono: Icons.more_horiz,
          texto: 'Más',
          descripcion: 'Más opciones',
          alPulsar: alMas,
        ),
      ],
    );
  }
}

/// Lo que se hace desde «Más» y cierra el viaje.
enum Cierre { terminar, cancelar }

/// «Más»: a dónde va, la app de mapas del teléfono, terminar y cancelar. Terminar y cancelar van aquí para no tocarlos sin
/// querer, y después se pregunta.
Future<Cierre?> masOpciones(
  BuildContext context, {
  required Viaje viaje,
  required String recogida,
  required List<EnlaceMapas> mapas,

  /// Bajo «Terminar viaje»; null si ya es el botón principal.
  String? terminar,

  /// false si «Cancelar» ya está a la vista en la pantalla.
  bool conCancelar = true,
}) => showModalBottomSheet<Cierre>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (context) {
    final p = Paleta.de(context);
    return SingleChildScrollView(
      child: Hoja(
        separacion: Medidas.sm,
        children: [
          Text(
            viaje.domicilio == null
                ? 'Tu viaje con ${primerNombre(viaje.nombre)}'
                : 'El domicilio de ${primerNombre(viaje.nombre)}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Ruta(recogida: recogida, destino: viaje.destino),
          if (viaje.nota case final nota?)
            Nota(texto: nota, icono: Icons.sticky_note_2),
          if (terminar != null)
            FilaOpcion(
              key: const Key('boton-terminar'),
              icono: Icons.check,
              texto: 'Terminar viaje',
              detalle: terminar,
              alPulsar: () => Navigator.of(context).pop(Cierre.terminar),
            ),
          ...mapas,
          if (conCancelar) ...[
            Divider(height: 1, color: p.borde),
            Semantics(
              button: true,
              child: InkWell(
                key: const Key('boton-cancelar-viaje'),
                borderRadius: BorderRadius.circular(Medidas.radioS),
                onTap: () => Navigator.of(context).pop(Cierre.cancelar),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: Medidas.altoToque,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.cancel, size: 22, color: p.peligro),
                      const SizedBox(width: Medidas.s),
                      Expanded(
                        child: Text(
                          'Cancelar el viaje',
                          style: TextStyle(
                            fontSize: Letra.cuerpo,
                            fontWeight: FontWeight.w700,
                            color: p.peligro,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          Boton(
            key: const Key('cerrar-mas'),
            texto: 'Cerrar',
            tipo: TipoBoton.tonal,
            alPulsar: () => Navigator.of(context).pop(),
          ),
          SizedBox(height: MediaQuery.paddingOf(context).bottom),
        ],
      ),
    );
  },
);

/// Lo que el reloj del teléfono puede ir atrasado sin que una recogida de ahora parezca de más tarde.
const _bailaReloj = Duration(minutes: 2);

/// Pregunta antes de terminar o cancelar. [aviso]: qué pasa al hacerlo. Con un viaje cuya hora ([recogida]) aún no llegó,
/// terminarlo se pregunta de otra forma: suele ser un toque equivocado, y lo que quería era cancelarlo.
Future<bool> confirmarCierre(
  BuildContext context,
  Cierre cierre, {
  required String aviso,
  required DateTime recogida,
  required DateTime ahora,
  bool domicilio = false,
}) {
  final terminar = cierre == Cierre.terminar;
  if (terminar && recogida.difference(ahora) > _bailaReloj) {
    final hora = aLasTexto(
      recogida,
      de24: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return confirmar(
      context,
      titulo: 'Este viaje aún no empieza',
      detalle:
          'Es ${diaTexto(recogida, ahora).toLowerCase()} $hora. Si ya no va a hacerse, cancélalo.',
      si: 'Ya lo hicimos',
      no: 'Volver',
      noPrimero: true,
    );
  }
  return confirmar(
    context,
    titulo: terminar
        ? '¿Terminó el viaje?'
        : domicilio
        ? '¿Cancelar el domicilio?'
        : '¿Cancelar el viaje?',
    detalle: aviso,
    si: terminar ? 'Sí, terminado' : 'Sí, cancelar',
    no: terminar
        ? 'Todavía no'
        : domicilio
        ? 'Seguir con él'
        : 'Seguir con el viaje',
    peligro: !terminar,
  );
}

/// Una opción de «Más»: icono, qué hace y [detalle].
class FilaOpcion extends StatelessWidget {
  const new({
    required this.icono,
    required this.texto,
    required this.detalle,
    required this.alPulsar,
    super.key,
  });

  final IconData icono;
  final String texto;
  final String detalle;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Medidas.radioS),
        onTap: alPulsar,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Medidas.xs),
          child: Row(
            children: [
              IconoCirculo(icono: icono, tono: Tono.neutro),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      texto,
                      style: const TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: Medidas.xxs),
                    Text(
                      detalle,
                      style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: p.tenue),
            ],
          ),
        ),
      ),
    );
  }
}

/// «Viaje terminado», igual para los dos: los tres pasos hechos, [detalle] y el precio, si se sabe.
class ViajeTerminado extends StatelessWidget {
  const new({
    required this.etiquetaPrecio,
    super.key,
    this.detalle,
    this.viaje,
    this.sinPrecio,
  });

  /// En un viaje a acordar, en vez del precio.
  final Widget? sinPrecio;
  final String etiquetaPrecio;
  final String? detalle;
  final Viaje? viaje;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PasosViaje(paso: 3),
        const SizedBox(height: Medidas.sm),
        const Center(
          child: IconoCirculo(
            icono: Icons.check_circle,
            tono: Tono.exito,
            grande: true,
          ),
        ),
        const SizedBox(height: Medidas.sm),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            'Viaje terminado',
            key: const Key('viaje-terminado'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        if (detalle case final detalle?) ...[
          const SizedBox(height: Medidas.s),
          Text(
            detalle,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
          ),
        ],
        if (viaje case final v? when v.precio == null) ...[
          const SizedBox(height: Medidas.sm),
          sinPrecio ??
              const Nota(
                key: Key('precio-terminado'),
                texto: 'Fue a precio a acordar entre ustedes.',
                icono: Icons.handshake,
              ),
        ] else if (viaje case final v?) ...[
          const SizedBox(height: Medidas.sm),
          Tarjeta(
            color: p.superficieAlta,
            child: MergeSemantics(
              child: Column(
                children: [
                  Text(
                    etiquetaPrecio,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                  ),
                  Text(
                    importeTexto(v.precio, v.moneda),
                    key: const Key('precio-terminado'),
                    textAlign: TextAlign.center,
                    style: Letra.titular(Letra.display, color: p.primarioTexto),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Llamar y SMS, que no necesitan internet, y [otro] botón al final si lo hay.
class Contacto extends ConsumerWidget {
  const new({
    required this.telefono,
    required this.principal,
    required this.origen,
    super.key,
    this.otro,
  });

  final String telefono;

  /// Si «Llamar» es la acción principal de la pantalla.
  final bool principal;

  /// De dónde salió el teléfono del conductor; null si quien llama no es su cliente.
  final Origen? origen;
  final Widget? otro;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final llamar = Boton(
      key: const Key('boton-llamar'),
      texto: 'Llamar',
      icono: Icons.call,
      tipo: principal ? TipoBoton.primario : TipoBoton.tonal,
      alPulsar: () =>
          contactar(context, ref, Medio.llamada, telefono, origen: origen),
    );
    final redondos = [
      BotonRedondo(
        key: const Key('boton-sms'),
        icono: Icons.sms,
        descripcion: 'Enviar SMS',
        grande: true,
        alPulsar: () =>
            contactar(context, ref, Medio.sms, telefono, origen: origen),
      ),
      ?otro,
    ];
    // Con la letra grande «Llamar» no cabe al lado de los demás.
    if (MediaQuery.textScalerOf(context).scale(1) > 1.5) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          llamar,
          const SizedBox(height: Medidas.sm),
          Wrap(spacing: Medidas.sm, children: redondos),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: llamar),
        for (final b in redondos) ...[const SizedBox(width: Medidas.sm), b],
      ],
    );
  }
}

/// Abre [punto] en la app de mapas del teléfono, que da las indicaciones giro a giro.
class EnlaceMapas extends ConsumerWidget {
  const new({
    required this.texto,
    required this.punto,
    required this.nombre,
    super.key,
  });

  final String texto;
  final LatLng punto;

  /// Cómo se llama el sitio en la otra app.
  final String nombre;

  @override
  Widget build(BuildContext context, WidgetRef ref) => FilaOpcion(
    texto: texto,
    detalle: 'Puede gastar datos',
    icono: Icons.map,
    alPulsar: () => abrirFuera(
      context,
      ref.read(telefonoProvider).mapa(punto, nombre),
      siNo: 'No encontramos una app de mapas en este teléfono.',
    ),
  );
}

/// El teléfono escrito, por si hay que marcarlo desde otro aparato.
class TelefonoEscrito extends StatelessWidget {
  const new(this.telefono, {super.key});

  final String telefono;

  @override
  Widget build(BuildContext context) => SelectableText(
    'Teléfono: $telefono',
    style: TextStyle(fontSize: Letra.cuerpo, color: Paleta.de(context).tenue),
  );
}

/// Espera a que se abra otra app y, si no se pudo, lo dice.
Future<void> abrirFuera(
  BuildContext context,
  Future<bool> abriendo, {
  required String siNo,
}) async {
  if (await abriendo || !context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(siNo)));
}

/// Lo que falló al llegar, terminar o cancelar. Al salir se desplaza hasta verse: la hoja pudo estar más abajo.
class ErrorViaje extends StatefulWidget {
  const new(this.texto, {super.key});

  final String texto;

  @override
  State<ErrorViaje> createState() => _ErrorViajeState();
}

class _ErrorViajeState extends State<ErrorViaje> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context, alignment: 0.5).ignore();
    });
  }

  @override
  Widget build(BuildContext context) => Nota(
    key: const Key('error-viaje'),
    texto: widget.texto,
    icono: Icons.error,
    tono: TonoNota.error,
  );
}

/// El fallo al terminar o cancelar, en una frase. Si no se sabe si llegó, repetirlo no hace daño.
String falloTexto(PedidoFallido fallo) =>
    fallo.dudoso ? '${fallo.mensaje} Repetirlo no hace daño.' : fallo.mensaje;

/// Sin internet. Lo de llamar solo se dice si se puede.
class NotaSinRed extends StatelessWidget {
  const new({required this.conTelefono, super.key});

  final bool conTelefono;

  @override
  Widget build(BuildContext context) => Nota(
    key: const Key('viaje-sin-comprobar'),
    texto: conTelefono
        ? 'Sin internet. Llamar y SMS funcionan.'
        : 'Sin internet: esto puede haber cambiado.',
    icono: Icons.cloud_off,
    tono: TonoNota.error,
  );
}

/// Mientras se termina o se cancela desde «Más»: lo que se tocó ya no está a la vista.
class CerrandoViaje extends StatelessWidget {
  const new(this.cierre, {super.key, this.domicilio = false});

  final Cierre cierre;
  final bool domicilio;

  @override
  Widget build(BuildContext context) => Semantics(
    key: const Key('cerrando-viaje'),
    container: true,
    liveRegion: true,
    child: Row(
      children: [
        const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
        const SizedBox(width: Medidas.sm),
        Expanded(
          child: Text(
            cierre == Cierre.terminar
                ? 'Terminando el viaje…'
                : domicilio
                ? 'Cancelando el domicilio…'
                : 'Cancelando el viaje…',
            style: const TextStyle(
              fontSize: Letra.cuerpo,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}
