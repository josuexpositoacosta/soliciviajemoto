import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_listas.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedir_domicilio.dart'
    show cercaDe;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart'
    show FilaAbrir;

const _loQueHay = 'Ponche, gasolina, avería o remolque';

/// Cómo se llama el sitio, según el mapa del teléfono: sin internet.
final sitioAyudaProvider = FutureProvider.autoDispose.family<String?, LatLng>(
  (ref, punto) => cercaDe(ref.watch(buscadorLugaresProvider), punto),
);

/// Los números de emergencia: los bajados o los de fábrica, siempre sin internet. Un toque abre el marcador.
void abrirEmergencias(BuildContext context) => unawaited(
  abrirHoja<void>(
    context,
    titulo: 'Emergencias',
    cuerpo: (context, _) => Consumer(
      builder: (context, ref, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final e in ref.watch(listasAuxilioProvider).emergencias)
            Padding(
              padding: const EdgeInsets.only(bottom: Medidas.sm),
              child: _Emergencia(
                key: Key('emergencia-${e.dato}'),
                nombre: e.nombre,
                numero: e.dato!,
                icono: iconoDeClave(e.icono),
                alPulsar: () => contactar(
                  context,
                  ref,
                  Medio.llamada,
                  e.dato!,
                  origen: null,
                ),
              ),
            ),
          const Nota(
            texto: 'La ayuda entre conductores no sustituye a estos servicios.',
            icono: Icons.info,
          ),
        ],
      ),
    ),
    pie: (context) => [
      Boton(
        key: const Key('cerrar-emergencias'),
        texto: 'Cerrar',
        tipo: TipoBoton.tonal,
        alPulsar: () => Navigator.of(context).pop(),
      ),
    ],
  ),
);

class _Emergencia extends StatelessWidget {
  const new({
    required this.nombre,
    required this.numero,
    required this.icono,
    required this.alPulsar,
    super.key,
  });

  final String nombre;
  final String numero;
  final IconData icono;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      button: true,
      child: Material(
        color: p.superficie,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
          side: BorderSide(color: p.peligro),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: alPulsar,
          child: Padding(
            padding: const EdgeInsets.all(Medidas.sm),
            child: Row(
              children: [
                IconoCirculo(icono: icono, tono: Tono.peligro),
                const SizedBox(width: Medidas.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$numero · $nombre',
                        style: Letra.titular(
                          Letra.subtitulo,
                          color: p.texto,
                          espaciado: 0,
                        ),
                      ),
                      Text(
                        'Toca para llamar',
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          color: p.tenue,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.call, color: p.peligro),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Antes que nada, también sin internet.
class BotonHeridos extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Boton(
    key: const Key('hay-heridos'),
    texto: 'Hay heridos: llamar',
    icono: Icons.emergency,
    tipo: TipoBoton.peligro,
    alPulsar: () => abrirEmergencias(context),
  );
}

/// Vuelve a dibujar cada medio minuto lo que lleva una cuenta («quedan 52 min»). No pregunta nada.
class CadaRato extends ConsumerStatefulWidget {
  const new({required this.builder, super.key});

  final Widget Function(BuildContext context, DateTime ahora) builder;

  @override
  ConsumerState<CadaRato> createState() => _CadaRatoState();
}

class _CadaRatoState extends ConsumerState<CadaRato> {
  late final Timer _tic;

  @override
  void initState() {
    super.initState();
    _tic = Timer.periodic(
      const Duration(seconds: 30),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _tic.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, ref.read(relojProvider)());
}

/// El nombre de pila de la otra persona.
String otroTexto(Auxilio f) => switch (f.con?.nombre) {
  final nombre? => primerNombre(nombre),
  null => 'otro conductor',
};

/// Lo que dice la franja del inicio.
(String, String) textosFranja(AuxilioEstado e, DateTime ahora) {
  final f = e.actual;
  if (f == null) {
    return e.noSalio
        ? ('Tu aviso no salió', 'Toca para mandarlo otra vez')
        : ('Mandando tu aviso…', 'Aún no ha salido');
  }
  final otro = otroTexto(f);
  final pide = f.soy == SoyAuxilio.pide;
  return switch (f.estado) {
    EstadoAuxilio.buscando => (
      'Tu aviso sigue abierto',
      e.sinRed
          ? 'Sin internet: no sabemos si alguien va'
          : 'Buscando · ${quedaTexto(f.caducaEn?.difference(ahora) ?? Duration.zero).toLowerCase()}',
    ),
    EstadoAuxilio.enCamino when pide && f.con == null => (
      'Nadie va ya a ayudarte',
      'Toca para pedir otra vez',
    ),
    EstadoAuxilio.enCamino => (
      pide ? '$otro va a ayudarte' : 'Vas a ayudar a $otro',
      f.llegadaEn != null
          ? 'Toca cuando terminen'
          : pide
          ? 'Toca para ver por dónde viene'
          : 'Toca para ver el camino',
    ),
    EstadoAuxilio.terminado => pide
        ? ('Tu aviso se cerró', 'Toca para dar las gracias')
        : f.gracias == null
        ? ('Ya ayudaste a $otro', 'Su aviso se cerró')
        : ('$otro te da las gracias', '«${f.gracias}»'),
    EstadoAuxilio.cancelado => pide
        ? ('Tu aviso se cerró', 'Toca para ver qué pasó')
        : ('$otro ya no necesita ayuda', 'Canceló su aviso'),
    EstadoAuxilio.caducado => pide
        ? ('Nadie pudo ir todavía', 'Toca para pedir otra vez')
        : ('La ayuda se cerró sola', 'Toca para ver qué pasó'),
  };
}

/// En el inicio, la ayuda que hay abierta o cómo acabó.
class FranjaAyuda extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final estado = ref.watch(auxilioProvider);
    return CadaRato(
      builder: (context, ahora) {
        final (titulo, detalle) = textosFranja(estado, ahora);
        return Semantics(
          container: true,
          button: true,
          child: Material(
            key: const Key('franja-ayuda'),
            color: p.superficie,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
              side: BorderSide(color: p.primarioTexto, width: 2),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.push(Rutas.ayuda).ignore(),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Medidas.sm,
                  vertical: Medidas.s,
                ),
                child: Row(
                  children: [
                    DibujoPropio(
                      IconoPropio.sigueAbierto,
                      lado: 24,
                      color: p.primarioTexto,
                    ),
                    const SizedBox(width: Medidas.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            titulo,
                            style: const TextStyle(
                              fontSize: Letra.cuerpo,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            detalle,
                            style: TextStyle(
                              fontSize: Letra.pequeno,
                              color: p.tenue,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: p.primarioTexto),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// «Necesito ayuda» sobre el mapa del inicio.
class PildoraAyuda extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      button: true,
      child: Material(
        key: const Key('necesito-ayuda'),
        color: p.superficie,
        elevation: 3,
        shape: StadiumBorder(side: BorderSide(color: p.peligro)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(Rutas.ayuda).ignore(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Medidas.altoToque),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Medidas.sm),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.sos, color: p.peligro),
                  const SizedBox(width: Medidas.s),
                  Flexible(
                    child: Text(
                      'Necesito ayuda',
                      style: TextStyle(
                        fontSize: Letra.pequeno,
                        fontWeight: FontWeight.w700,
                        color: p.texto,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// En la lista del inicio y con la cuenta en pausa: la que haya abierta o, si no, «Necesito ayuda».
class AccesoAyuda extends ConsumerWidget {
  const new({super.key});

  /// Si hay algo que enseñar.
  static bool hay(WidgetRef ref) =>
      ref.watch(auxilioProvider.select((e) => e.hay)) ||
      ref.watch(funcionesProvider.select((f) => f.auxilio != null));

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(auxilioProvider.select((e) => e.hay))
      ? const FranjaAyuda()
      : FilaAbrir(
          key: const Key('necesito-ayuda'),
          icono: Icons.sos,
          tono: Tono.peligro,
          titulo: 'Necesito ayuda',
          detalle: _loQueHay,
          alPulsar: () => context.push(Rutas.ayuda).ignore(),
        );
}
