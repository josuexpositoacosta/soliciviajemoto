import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/memoria_inicio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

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

/// «a unos 300 m»: siempre aproximada, porque la posición del conductor lo es.
String aUnos(double metros) => metros < 100
    ? 'a ${distanciaTexto(metros)}'
    : 'a unos ${distanciaTexto(metros)}';

/// «A 440 m», hasta un punto tocado en el mapa.
String lineaRecta(double metros) => metros < 10
    ? 'A menos de 10 m'
    : metros < 995
    ? 'A ${(metros / 10).round() * 10} m'
    : 'A ${(metros / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

String mayuscula(String t) =>
    t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}';

/// «visto hace 5 min», también si es reciente.
String haceVisto(TransporteEnMapa t, Duration edad) =>
    'visto ${haceTexto(edad + Duration(minutes: t.haceMin))}';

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

/// Tocar a un conductor no es pedírselo solo a él.
class NotaParaTodos extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => const Nota(
    key: Key('para-todos'),
    texto: 'Lo verán todos los conductores cercanos: te mandan su precio y tú eliges.',
    icono: Icons.campaign,
  );
}

/// Quién hay cerca, en texto, con «Actualizar» y el cambio entre mapa y lista.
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
    this.lista,
    this.hayCerca = false,
    this.alActivarGps,
  });

  final String titulo;
  final String detalle;
  final IconData icono;
  final Tono tono;
  final bool cargando;
  final bool mapaAbierto;
  final VoidCallback alActualizar;
  final ValueChanged<bool> alCambiarMapa;

  /// Las filas, si se ve la lista.
  final Widget? lista;

  /// Hay alguien a quien le llegaría el pedido.
  final bool hayCerca;

  /// Abre los ajustes de ubicación, si es lo que falta.
  final VoidCallback? alActivarGps;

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
              if (alActivarGps != null)
                ChipOpcion(
                  key: const Key('activar-gps'),
                  texto: 'Abrir ajustes',
                  icono: Icons.settings,
                  seleccionado: false,
                  alPulsar: alActivarGps,
                ),
            ],
          ),
          const SizedBox(height: Medidas.s),
          Segmentado<bool>(
            key: const Key('mapa-o-lista'),
            valor: mapaAbierto,
            opciones: const [
              (valor: true, texto: 'Mapa', icono: Icons.map),
              (valor: false, texto: 'Lista', icono: Icons.list),
            ],
            alCambiar: alCambiarMapa,
          ),
          if (lista case final lista?) ...[
            const SizedBox(height: Medidas.sm),
            lista,
          ],
          if (hayCerca) ...[
            const SizedBox(height: Medidas.sm),
            const NotaParaTodos(),
          ],
        ],
      ),
    );
  }
}
