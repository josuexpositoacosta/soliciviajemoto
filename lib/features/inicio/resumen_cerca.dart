import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/cerca/filtros_cerca.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart' show unosMin;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/bajo_techo.dart';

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

/// Lo mismo cuando la última consulta falló: «ahora mismo» diría que se sabe cómo está ahora.
String haceSinSaber(Duration d) =>
    d.inMinutes < 1 ? 'hace un momento' : haceTexto(d);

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

/// «visto hace 5 min»; pasada media hora, «visto hace rato (45 min)».
String haceVisto(ConductorCerca c) => c.estado == EdadPosicion.reciente
    ? 'visto ${haceTexto(c.edad)}'
    : 'visto hace rato (${haceTexto(c.edad).replaceFirst('hace ', '')})';

/// «Nadie a menos de 500 m», con los filtros puestos.
String nadieTexto(FiltroCerca filtro) {
  final que = switch (filtro.tipos.length) {
    0 => 'Nadie',
    1 => 'Nadie de ese tipo',
    _ => 'Nadie de esos tipos',
  };
  return '$que a menos de ${distanciaCorta(filtro.metros)}';
}

/// Título y detalle de quién hay cerca, según lo último visto y si la consulta falló. [sinConexion]: «Sin conexión desde…».
/// Si no se enseña a nadie, [ocultos] es a cuántos quitan los filtros, y [viejos], que los que había ya no valen.
(String, String) textosCerca(
  CercaniaVista? vista, {
  required DateTime ahora,
  Fallo? fallo,
  String sinConexion = 'Sin conexión',
  FiltroCerca filtro = const FiltroCerca(),
  int ocultos = 0,
  bool viejos = false,
}) {
  if (vista == null) {
    return switch (fallo) {
      Fallo.red => (
        sinConexion,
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
  final hace = fallo == null ? haceTexto(edad) : haceSinSaber(edad);
  final n = vista.transportes.length;
  final cuantos = n == 1 ? '1 conductor libre' : '$n conductores libres';
  final motivo = switch (fallo) {
    Fallo.red => sinConexion,
    Fallo.servidor => 'El servidor no responde',
    null => null,
  };
  if (n == 0 && ocultos > 0) {
    final nadie = nadieTexto(filtro);
    final hay = edad > cercaAhora || fallo != null ? 'Había' : 'Hay';
    final otros =
        '$hay $ocultos ${filtro.tipos.isEmpty ? 'más lejos' : 'más lejos o de otro tipo'}. Visto $hace.';
    return motivo == null ? (nadie, otros) : (motivo, '$nadie. $otros');
  }
  if (n == 0 && viejos) {
    return (
      motivo ?? 'Toca «Actualizar»',
      'Lo último que vimos es de $hace: ya no sirve para saber quién hay cerca.',
    );
  }
  if (fallo != null || edad > cercaAhora) {
    final antes = n == 0
        ? 'no había conductores libres cerca.'
        : 'había $cuantos cerca, el más próximo a ${distanciaTexto(vista.transportes.first.distancia)}.';
    return (
      motivo ?? 'Toca «Actualizar»',
      '${hace.replaceFirst('h', 'H')} $antes',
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
    'El más próximo a ${distanciaTexto(primero.distancia)}, ${unosMin(primero.minutos)}${visto == null ? '' : ' ($visto)'}. Actualizado $hace.',
  );
}

/// Quién hay cerca en una línea, para ponerla sobre el mapa.
String lineaCerca(
  CercaniaVista? vista, {
  required DateTime ahora,
  Fallo? fallo,
  String sinConexion = 'Sin conexión',
  FiltroCerca filtro = const FiltroCerca(),
  int ocultos = 0,
  bool desdePunto = false,
}) {
  // Desde cuándo no la hay importa más que cuántos había: eso está en los detalles.
  if (fallo == Fallo.red) return sinConexion;
  final motivo = fallo == null ? null : 'El servidor no responde';
  if (vista == null) return motivo ?? 'Buscando conductores…';
  final n = vista.transportes.length;
  if (n == 0 && ocultos > 0) return nadieTexto(filtro);
  final cuantos = n == 1 ? '1 conductor' : '$n conductores';
  final edad = ahora.difference(vista.hora);
  if (motivo != null || edad > cercaAhora) {
    return '${motivo == null ? '' : '$motivo · '}$cuantos ${haceSinSaber(edad)}';
  }
  return n == 0
      ? 'Nadie libre cerca'
      : '$n cerca${desdePunto ? ' de tu punto' : ''} · ${distanciaTexto(vista.transportes.first.distancia)}';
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

/// Quién hay cerca, en texto, y lo que hace falta para verlo.
class ResumenCerca extends StatelessWidget {
  const new({
    required this.titulo,
    required this.detalle,
    super.key,
    this.aviso,
    this.ampliar,
    this.arreglarGps,
    this.cambiarPunto,
  });

  /// null si el título y el detalle ya van encima.
  final String? titulo;
  final String detalle;

  /// Lo que hay que saber antes de fiarse de las distancias.
  final String? aviso;

  /// Cuando los filtros no dejan a nadie: qué se puede abrir, y abrirlo.
  final ({String texto, VoidCallback alPulsar})? ampliar;

  /// Encender la ubicación o dar el permiso, si es lo que falta.
  final ({String texto, VoidCallback alPulsar})? arreglarGps;

  /// Se cuenta desde el punto que confirmó: decir otro.
  final VoidCallback? cambiarPunto;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (titulo case final titulo?) ...[
        TituloCerca(titulo: titulo),
        const SizedBox(height: Medidas.xxs),
        DetalleCerca(detalle),
      ],
      if (aviso case final aviso?) ...[
        const SizedBox(height: Medidas.sm),
        Nota(
          key: const Key('aviso-gps'),
          texto: aviso,
          icono: Icons.gps_not_fixed,
          tono: TonoNota.aviso,
        ),
      ],
      if (ampliar case final ampliar?) ...[
        const SizedBox(height: Medidas.sm),
        Boton(
          key: const Key('ampliar-filtro'),
          texto: ampliar.texto,
          icono: Icons.zoom_out_map,
          tipo: TipoBoton.tonal,
          alPulsar: ampliar.alPulsar,
        ),
      ],
      if (arreglarGps case final arreglar?) ...[
        const SizedBox(height: Medidas.sm),
        Boton(
          key: const Key('activar-gps'),
          texto: arreglar.texto,
          icono: Icons.my_location,
          tipo: TipoBoton.tonal,
          alPulsar: arreglar.alPulsar,
        ),
      ],
      const BotonBajoTecho(),
      if (cambiarPunto case final cambiar?)
        EnlaceAccion(
          key: const Key('cambiar-punto'),
          texto: 'Cambiar tu punto',
          icono: Icons.edit_location_alt,
          alPulsar: cambiar,
        ),
    ],
  );
}

/// El punto que confirmó es de hace horas: antes de contar con él se le pregunta, una vez. Va en la hoja, sin tapar el mapa.
class PreguntaPunto extends StatelessWidget {
  const new({
    required this.punto,
    required this.ahora,
    required this.alSeguir,
    required this.alCambiar,
    super.key,
  });

  final PuntoConfirmado punto;
  final DateTime ahora;
  final VoidCallback alSeguir;
  final VoidCallback alCambiar;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('sigues-aqui'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        header: true,
        child: Text(
          '¿Sigues en ${punto.ciudad ?? 'el mismo sitio'}?',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      const SizedBox(height: Medidas.xxs),
      Text(
        'Aún no sabemos dónde estás. ${puntoHace(punto.en, ahora)}',
        style: TextStyle(
          fontSize: Letra.pequeno,
          color: Paleta.de(context).tenue,
        ),
      ),
      const SizedBox(height: Medidas.s),
      Wrap(
        spacing: Medidas.s,
        runSpacing: Medidas.s,
        children: [
          ChipOpcion(
            key: const Key('si-sigo'),
            texto: 'Sí',
            descripcion: 'Sí, sigo en ${punto.ciudad ?? 'el mismo sitio'}',
            icono: Icons.check,
            seleccionado: false,
            alPulsar: alSeguir,
          ),
          ChipOpcion(
            key: const Key('no-sigo'),
            texto: 'No, elegir dónde estoy',
            icono: Icons.edit_location_alt,
            seleccionado: false,
            alPulsar: alCambiar,
          ),
        ],
      ),
    ],
  );
}

/// «Tu punto es de hace 5 h.»
String puntoHace(DateTime en, DateTime ahora) =>
    // Las versiones anteriores no guardaban cuándo.
    en.millisecondsSinceEpoch == 0
    ? 'Tu punto es de hace tiempo.'
    : 'Tu punto es de ${haceTexto(ahora.difference(en))}.';

/// «3 conductores libres cerca» y a cuánto está el más próximo.
class TituloCerca extends StatelessWidget {
  const new({required this.titulo, super.key});

  final String titulo;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      titulo,
      key: const Key('titulo-cerca'),
      style: Letra.titular(
        Letra.grande,
        color: Paleta.de(context).texto,
        espaciado: 0,
      ),
    ),
  );
}

/// «1 min», «100 m», «1,2 km», «3 h».
final _cifraUnidad = RegExp(r'(\d) (min|km|m|h)(?![a-záéíóúñ])');

/// El más próximo y cuándo se miró.
class DetalleCerca extends StatelessWidget {
  const new(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      // El número no se queda en una línea y su unidad en la siguiente.
      texto.replaceAllMapped(_cifraUnidad, (m) => '${m[1]}\u00A0${m[2]}'),
      key: const Key('detalle-cerca'),
      style: TextStyle(
        fontSize: Letra.pequeno,
        color: Paleta.de(context).tenue,
      ),
    ),
  );
}
