import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/memoria_inicio.dart';

/// «400 m» o «1,2 km». Viene redondeada a 100 m: 0 es «menos de 100 m».
String distanciaTexto(double metros) => metros < 100
    ? 'menos de 100 m'
    : metros < 1000
    ? '${metros.round()} m'
    : '${(metros / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

/// «ahora mismo», «hace 5 min», «hace 3 h», «hace 2 días».
String haceTexto(Duration d) => d.inMinutes < 1
    ? 'ahora mismo'
    : d.inHours < 1
    ? 'hace ${d.inMinutes} min'
    : d.inDays < 1
    ? 'hace ${d.inHours} h'
    : d.inDays == 1
    ? 'hace 1 día'
    : 'hace ${d.inDays} días';

/// Hasta esta edad, el resultado se cuenta en presente (docs/09-ahorro-de-datos.md).
const cercaAhora = Duration(minutes: 12);

/// «visto hace 20 min», si su última posición ya no es reciente. [edad]: cuánto hace que se consultó.
String? vistoTexto(TransporteEnMapa t, Duration edad) {
  final min = t.haceMin + edad.inMinutes;
  return min > cercaAhora.inMinutes ? 'visto hace $min min' : null;
}

/// Título y detalle de quién hay cerca, según lo último visto y si la consulta falló.
(String, String) textosCerca(
  CercaniaVista? vista, {
  required DateTime ahora,
  Fallo? fallo,
}) {
  if (vista == null) {
    return switch (fallo) {
      Fallo.red => (
        'Sin conexión',
        'No podemos ver quién hay cerca. Activa los datos o el Wi-Fi y toca «Actualizar».',
      ),
      Fallo.servidor => (
        'El servidor no responde',
        'No es tu conexión. Toca «Actualizar» dentro de un rato.',
      ),
      null => ('Buscando conductores cerca…', 'Tarda unos segundos.'),
    };
  }
  final edad = ahora.difference(vista.hora);
  final hace = haceTexto(edad);
  final n = vista.transportes.length;
  final cuantos = n == 1 ? '1 conductor libre' : '$n conductores libres';
  if (fallo != null || edad > cercaAhora) {
    final antes = n == 0
        ? 'no había conductores libres cerca.'
        : 'había $cuantos cerca, el más próximo a ${distanciaTexto(vista.transportes.first.distancia)}.';
    return (
      switch (fallo) {
        Fallo.red => 'Sin conexión',
        Fallo.servidor => 'El servidor no responde',
        null => 'Toca «Actualizar»',
      },
      '${edad.inMinutes < 1 ? 'Hace un momento' : hace.replaceFirst('h', 'H')} $antes',
    );
  }
  if (n == 0) {
    return (
      'Ahora no hay conductores libres cerca',
      'Puedes pedir igual. Actualizado $hace.',
    );
  }
  // Los vistos hace poco van delante: el primero solo es antiguo si lo son todos.
  final primero = vista.transportes.first;
  final visto = vistoTexto(primero, edad);
  return (
    '$cuantos cerca',
    'El más próximo a ${distanciaTexto(primero.distancia)}, unos ${primero.minutos} min${visto == null ? '' : ' ($visto)'}. Actualizado $hace.',
  );
}

/// Quién hay cerca en una línea, para ponerla sobre el mapa.
String lineaCerca(
  CercaniaVista? vista, {
  required DateTime ahora,
  Fallo? fallo,
}) {
  final motivo = switch (fallo) {
    Fallo.red => 'Sin conexión',
    Fallo.servidor => 'El servidor no responde',
    null => null,
  };
  if (vista == null) return motivo ?? 'Buscando conductores…';
  final n = vista.transportes.length;
  final cuantos = n == 1 ? '1 conductor' : '$n conductores';
  final edad = ahora.difference(vista.hora);
  if (motivo != null || edad > cercaAhora) {
    return '${motivo == null ? '' : '$motivo · '}$cuantos ${haceTexto(edad)}';
  }
  return n == 0
      ? 'Nadie libre cerca'
      : '$cuantos cerca · ${distanciaTexto(vista.transportes.first.distancia)}';
}

/// Quién hay cerca, en texto, con «Actualizar» y «Ver mapa».
class ResumenCerca extends StatelessWidget {
  const new({
    required this.titulo,
    required this.detalle,
    required this.icono,
    required this.tono,
    required this.cargando,
    required this.mapaAbierto,
    required this.alActualizar,
    required this.alCambiarMapa,
    super.key,
  });

  final String titulo;
  final String detalle;
  final IconData icono;
  final Tono tono;
  final bool cargando;
  final bool mapaAbierto;
  final VoidCallback alActualizar;
  final VoidCallback alCambiarMapa;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Tarjeta(
      borde: p.borde,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconoCirculo(icono: icono, tono: tono),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titulo,
                        key: const Key('titulo-cerca'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: Medidas.xs),
                      Text(
                        detalle,
                        key: const Key('detalle-cerca'),
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          color: p.tenue,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Medidas.sm),
          Wrap(
            spacing: Medidas.s,
            runSpacing: Medidas.s,
            children: [
              ChipOpcion(
                key: const Key('boton-actualizar'),
                texto: cargando ? 'Actualizando…' : 'Actualizar',
                icono: Icons.refresh,
                seleccionado: false,
                alPulsar: cargando ? null : alActualizar,
              ),
              ChipOpcion(
                key: const Key('boton-mapa'),
                texto: mapaAbierto ? 'Ocultar mapa' : 'Ver mapa',
                icono: mapaAbierto ? Icons.close : Icons.map,
                seleccionado: false,
                alPulsar: alCambiarMapa,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
