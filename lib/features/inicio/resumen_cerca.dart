import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/inicio/memoria_inicio.dart';

/// «400 m» o «1,2 km».
String distanciaTexto(double metros) => metros < 1000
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

/// Título y detalle de quién hay cerca, según lo último visto y si la consulta falló.
(String, String) textosCerca(
  CercaniaVista? vista, {
  required DateTime ahora,
  required bool sinRed,
}) {
  if (vista == null) {
    return sinRed
        ? (
            'Sin conexión',
            'No podemos ver quién hay cerca. Activa los datos o el Wi-Fi y toca «Actualizar».',
          )
        : ('Buscando motoristas cerca…', 'Tarda unos segundos.');
  }
  final edad = ahora.difference(vista.hora);
  final hace = haceTexto(edad);
  final n = vista.motos.length;
  final cuantos = n == 1 ? '1 motorista libre' : '$n motoristas libres';
  if (sinRed || edad > cercaAhora) {
    final antes = n == 0
        ? 'no había motoristas libres cerca.'
        : 'había $cuantos cerca, el más próximo a ${distanciaTexto(vista.motos.first.distancia)}.';
    return (
      sinRed ? 'Sin conexión' : 'Toca «Actualizar»',
      '${edad.inMinutes < 1 ? 'Hace un momento' : hace.replaceFirst('h', 'H')} $antes',
    );
  }
  if (n == 0) {
    return (
      'Ahora no hay motoristas libres cerca',
      'Puedes pedir igual. Actualizado $hace.',
    );
  }
  final primero = vista.motos.first;
  return (
    '$cuantos cerca',
    'El más próximo a ${distanciaTexto(primero.distancia)}, unos ${primero.minutos} min. Actualizado $hace.',
  );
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
