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

const _malaFecha = 'Mira la fecha y la hora';

/// Título y detalle de quién hay cerca, según lo último visto y si la consulta falló. [sinConexion]: «Sin conexión desde…».
/// Si no se enseña a nadie, [ocultos] es a cuántos quitan los filtros, y [viejos], que los que había ya no valen.
/// [desdePunto]: se cuenta desde el punto que confirmó.
(String, String) textosCerca(
  CercaniaVista? vista, {
  required DateTime ahora,
  Fallo? fallo,
  String sinConexion = 'Sin conexión',
  FiltroCerca filtro = const FiltroCerca(),
  int ocultos = 0,
  bool viejos = false,
  bool desdePunto = false,
}) {
  if (vista == null) {
    return switch (fallo) {
      Fallo.red => (
        sinConexion,
        'No podemos ver quién hay cerca. Activa los datos o el Wi-Fi y vuelve a probar.',
      ),
      Fallo.fecha => (_malaFecha, Fallo.fecha.mensaje),
      Fallo.servidor || Fallo.espera => (
        'El servidor no responde',
        'No es tu conexión. Vuelve a probar dentro de un rato.',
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
    Fallo.fecha => _malaFecha,
    Fallo.servidor || Fallo.espera => 'El servidor no responde',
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
    return ('Nadie cerca ahora', 'Puedes pedir igual. Actualizado $hace.');
  }
  // Los vistos hace poco van delante: el primero solo es antiguo si lo son todos.
  final primero = vista.transportes.first;
  final visto = vistoTexto(primero, edad);
  return (
    '$n cerca de ${desdePunto ? 'ahí' : 'ti'}',
    'El más próximo a ${distanciaTexto(primero.distancia)}, ${unosMin(primero.minutos)}${visto == null ? '' : ' ($visto)'}. Actualizado $hace.',
  );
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
    required this.detalle,
    super.key,
    this.aviso,
    this.arreglarGps,
    this.cambiarPunto,
    this.conPunto = false,
  });

  /// null si ya va encima.
  final String? detalle;

  /// Lo que hay que saber antes de fiarse de las distancias.
  final String? aviso;

  /// Encender la ubicación o dar el permiso, si es lo que falta.
  final ({String texto, VoidCallback alPulsar})? arreglarGps;

  /// Decir a mano dónde está. [conPunto]: ya lo dijo y se cuenta desde ahí.
  final VoidCallback? cambiarPunto;
  final bool conPunto;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (detalle case final detalle?) DetalleCerca(detalle),
      if (aviso case final aviso?) ...[
        const SizedBox(height: Medidas.sm),
        Nota(
          key: const Key('aviso-gps'),
          texto: aviso,
          icono: Icons.gps_not_fixed,
          tono: TonoNota.aviso,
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
          texto: conPunto ? 'Cambiar tu punto' : 'Decir dónde estoy',
          icono: Icons.edit_location_alt,
          alPulsar: cambiar,
        ),
    ],
  );
}

/// El punto que confirmó es de hace horas: antes de contar con él se le pregunta, una vez. Va sobre el mapa:
/// la hoja sigue igual.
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
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    final pregunta = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '¿Sigues en ${punto.ciudad ?? 'el mismo sitio'}?',
          style: TextStyle(
            fontSize: Letra.cuerpo,
            fontWeight: FontWeight.w700,
            color: p.texto,
          ),
        ),
        Text(
          puntoHace(punto.en, ahora),
          style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
        ),
      ],
    );
    final si = ChipOpcion(
      key: const Key('si-sigo'),
      texto: 'Sí',
      icono: Icons.check,
      seleccionado: false,
      margen: Medidas.sm,
      alPulsar: alSeguir,
    );
    final cambiar = ChipOpcion(
      key: const Key('no-sigo'),
      texto: 'Cambiar',
      seleccionado: false,
      margen: Medidas.sm,
      alPulsar: alCambiar,
    );
    return DecoratedBox(
      key: const Key('sigues-aqui'),
      decoration: BoxDecoration(
        color: p.superficie,
        borderRadius: radio,
        border: Border.all(color: p.acento, width: 2),
        boxShadow: p.sombraElevada,
      ),
      child: Padding(
        padding: const EdgeInsets.all(Medidas.sm),
        // Con la letra grande la pregunta quedaría en una columna estrecha.
        child: MediaQuery.textScalerOf(context).scale(10) > 12
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  pregunta,
                  const SizedBox(height: Medidas.s),
                  Wrap(
                    spacing: Medidas.s,
                    runSpacing: Medidas.xs,
                    children: [si, cambiar],
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: pregunta),
                  const SizedBox(width: Medidas.s),
                  si,
                  const SizedBox(width: Medidas.s),
                  cambiar,
                ],
              ),
      ),
    );
  }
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
