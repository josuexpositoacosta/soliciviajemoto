import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/encuadre.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';

/// La recogida: el círculo turquesa de la línea de tiempo.
MarcadorMapa marcadorRecogida(LatLng punto) => MarcadorMapa(
  punto: punto,
  tamano: const Size.square(64),
  hijo: Semantics(
    container: true,
    label: 'Recogida',
    child: const MarcadorYo(),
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

/// El mapa de un viaje o de las solicitudes, para la parte de arriba de `MapaConHoja`. Todo lo que lleva encima va arriba,
/// donde la hoja no lo tapa.
class MapaViaje extends StatefulWidget {
  const new({
    required this.puntos,
    required this.marcadores,
    required this.alVolver,
    super.key,
    this.encuadre,
    this.tocables = false,
    this.estado,
  });

  /// Lo que tiene que verse al abrir, al tocar «Centrar» y cuando cambia [encuadre].
  final List<LatLng> puntos;
  final Object? encuadre;
  final List<MarcadorMapa> marcadores;
  final bool tocables;
  final VoidCallback alVolver;

  /// Lo único que importa, sobre el mapa: cuándo llega.
  final Widget? estado;

  @override
  State<MapaViaje> createState() => _MapaViajeState();
}

class _MapaViajeState extends State<MapaViaje> {
  final _mapa = ControlMapa();

  @override
  void didUpdateWidget(MapaViaje anterior) {
    super.didUpdateWidget(anterior);
    if (widget.encuadre == anterior.encuadre) return;
    // Mover el mapa avisa a otros widgets: no se puede mientras se construyen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _centrar();
    });
  }

  /// La parte del mapa que queda libre entre los botones de arriba y la hoja.
  ({LatLng centro, double zoom}) _vista() {
    final pantalla = MediaQuery.sizeOf(context);
    final hueco = pantalla.width > pantalla.height
        ? Size(pantalla.width * 0.45 - 96, pantalla.height - 160)
        : Size(pantalla.width - 96, pantalla.height * 0.5 - 140);
    return encuadrar(widget.puntos, hueco);
  }

  void _centrar() {
    final v = _vista();
    _mapa.mover(v.centro, zoom: v.zoom);
  }

  @override
  Widget build(BuildContext context) {
    final inicio = _vista();
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // El mapa sigue por debajo de la hoja (sus esquinas redondas dejan verlo).
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          bottom: -Medidas.radioHoja,
          child: MapaCuba(
            centro: inicio.centro,
            zoom: inicio.zoom,
            control: _mapa,
            marcadores: widget.marcadores,
            marcadoresTocables: widget.tocables,
            atribucion: false,
          ),
        ),
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.all(Medidas.m),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                    const Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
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
                if (widget.estado case final estado?) ...[
                  const SizedBox(height: Medidas.s),
                  estado,
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// «Yunior llega en 4 min», en vidrio sobre el mapa. El lector lo dice cuando cambia.
class EstadoSobreMapa extends StatelessWidget {
  const new({required this.texto, required this.icono, super.key});

  final String texto;
  final IconData icono;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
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

/// Lo que falló al llegar, terminar o cancelar.
String falloDeViaje(String mensaje, {required bool dudoso}) =>
    dudoso ? '$mensaje Repetirlo no hace daño.' : mensaje;
