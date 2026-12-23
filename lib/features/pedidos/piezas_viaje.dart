import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/deslizar.dart';
import 'package:soliciviajemoto/core/mapa/encuadre.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/letrero_mapa.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';

/// La recogida: alguien que espera. Con dibujo propio para no confundirla con «Tú».
MarcadorMapa marcadorRecogida(LatLng punto) => MarcadorMapa(
  punto: punto,
  tamano: const Size.square(44),
  hijo: const _MarcadorRecogida(),
);

class _MarcadorRecogida extends StatelessWidget {
  const new();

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
      child: Icon(
        Icons.hail,
        size: 24,
        color: p.acento,
        semanticLabel: 'Recogida',
      ),
    );
  }
}

/// Dónde está quien mira el mapa. No se toca: que no tape a otro marcador.
MarcadorMapa marcadorTu(LatLng punto) => MarcadorMapa(
  punto: punto,
  tamano: const Size.square(64),
  hijo: IgnorePointer(
    child: Semantics(container: true, label: 'Tú', child: const MarcadorYo()),
  ),
);

/// El conductor que viene, con cuándo se supo de él debajo. Se desliza de un sitio a otro. [tenue]: de hace rato.
MarcadorMapa marcadorConductor(
  LatLng punto, {
  required IconData icono,
  required String hace,
  required String descripcion,
  bool tenue = false,
}) => MarcadorMapa(
  punto: punto,
  // El icono queda en el centro, que es el punto; el letrero, debajo.
  tamano: const Size(96, 40 + 2 * LetreroMapa.alto),
  hijo: IgnorePointer(
    child: Deslizar(
      punto: punto,
      child: Semantics(
        key: const Key('conductor-viene'),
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
    required this.alVolver,
    super.key,
    this.encuadre,
    this.seguir,
    this.tocables = false,
    this.estado,
    this.control,
  });

  /// Lo que tiene que verse al abrir, al tocar «Centrar» y cuando cambia [encuadre].
  final List<LatLng> puntos;
  final Object? encuadre;

  /// Cuando cambia, vuelve a encuadrar [puntos] solo si se salen o quedaron pequeños, y nunca si el usuario movió el mapa
  /// (hasta que toque «Centrar»).
  final Object? seguir;
  final List<MarcadorMapa> marcadores;
  final Hoja hoja;
  final bool tocables;
  final VoidCallback alVolver;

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

  @override
  void didUpdateWidget(MapaViaje anterior) {
    super.didUpdateWidget(anterior);
    final obligado = widget.encuadre != anterior.encuadre;
    if (!obligado && widget.seguir == anterior.seguir) return;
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
        : Size(pantalla.width - 96, pantalla.height * 0.5 - 140);
  }

  ({LatLng centro, double zoom}) _vista() => encuadrar(widget.puntos, _hueco());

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
    return widget.puntos.every((p) {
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
    return MapaConHoja(
      control: widget.control,
      mapa: MapaCuba(
        centro: inicio.centro,
        zoom: inicio.zoom,
        control: _mapa,
        marcadores: widget.marcadores,
        marcadoresTocables: widget.tocables,
        alMover: (_, {required conGesto}) {
          if (conGesto) _aMano = true;
        },
        atribucion: false,
      ),
      arriba: Padding(
        padding: const EdgeInsets.all(Medidas.m),
        child: Row(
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
          ],
        ),
      ),
      abajo: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Medidas.m),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Expanded(
              child: Align(
                alignment: Alignment.bottomLeft,
                child: AtribucionOsm(),
              ),
            ),
            const SizedBox(width: Medidas.s),
            BotonRedondo(
              key: const Key('boton-centrar'),
              icono: Icons.center_focus_strong,
              descripcion: 'Centrar el mapa',
              tono: TonoRedondo.vidrio,
              alPulsar: _centrar,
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

/// Quién es la otra parte y el precio acordado.
class PersonaViaje extends StatelessWidget {
  const new({required this.viaje, super.key});

  final Viaje viaje;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Row(
      children: [
        Avatar(iniciales: inicialesDe(viaje.nombre), grande: true),
        const SizedBox(width: Medidas.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                viaje.nombre,
                key: const Key('viaje-nombre'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: Medidas.xxs),
              Text(
                '${precioTexto(viaje.precio)} ${viaje.moneda}',
                semanticsLabel:
                    'Precio acordado: ${precioTexto(viaje.precio)} ${viaje.moneda}',
                style: Letra.titular(Letra.titulo, color: p.primarioTexto),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// La chapa dibujada como una de verdad: es lo que se busca en la calle.
class Chapa extends StatelessWidget {
  const new(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: Medidas.sm,
      vertical: Medidas.xs,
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
        Letra.titulo,
        color: Colores.sobrePrimario,
        espaciado: 1,
      ),
    ),
  );
}

/// Llamar y SMS, que no necesitan internet, y [otro] botón al final si lo hay.
class Contacto extends ConsumerWidget {
  const new({
    required this.telefono,
    required this.principal,
    super.key,
    this.otro,
  });

  final String telefono;

  /// Si «Llamar» es la acción principal de la pantalla.
  final bool principal;
  final Widget? otro;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final marcador = ref.read(telefonoProvider);
    final llamar = Boton(
      key: const Key('boton-llamar'),
      texto: 'Llamar',
      icono: Icons.call,
      tipo: principal ? TipoBoton.primario : TipoBoton.tonal,
      alPulsar: () => abrirFuera(
        context,
        marcador.llamar(telefono),
        siNo: 'No se pudo abrir. Marca tú el $telefono.',
      ),
    );
    final redondos = [
      BotonRedondo(
        key: const Key('boton-sms'),
        icono: Icons.sms,
        descripcion: 'Enviar SMS',
        grande: true,
        alPulsar: () => abrirFuera(
          context,
          marcador.sms(telefono),
          siNo: 'No se pudo abrir. Escribe tú al $telefono.',
        ),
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

/// Abre [punto] en la app de mapas del teléfono, que sí sabe ir por las calles.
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
  Widget build(BuildContext context, WidgetRef ref) => EnlaceAccion(
    texto: texto,
    icono: Icons.directions,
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

/// Lo que falló al llegar, terminar o cancelar. Al salir se desplaza hasta verse: el botón pudo estar más abajo.
class ErrorViaje extends StatefulWidget {
  const new(this.fallo, {super.key});

  final PedidoFallido fallo;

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
    texto: widget.fallo.dudoso
        ? '${widget.fallo.mensaje} Repetirlo no hace daño.'
        : widget.fallo.mensaje,
    icono: Icons.error,
    error: true,
  );
}
