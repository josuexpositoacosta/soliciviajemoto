import 'package:soliciviajemoto/features/rutas/calles.dart';

/// Cómo anda un transporte por cada clase de vía. Es el único sitio con estos números: valores prudentes elegidos a mano,
/// sin medir en la calle. No saben de tráfico, baches ni semáforos.
enum Marcha {
  moto(
    kmh: [75, 60, 45, 40, 32, 22, 12, 15],
    firmeMalo: 0.65,
    segundosPorCruce: 5,
  ),

  /// Motocarro o triciclo eléctrico; también lo que no se conoce.
  triciclo(
    kmh: [35, 35, 35, 32, 28, 20, 10, 12],
    firmeMalo: 0.6,
    segundosPorCruce: 4,
    evita: [3, 1.2, 1, 1, 1, 1, 1, 1],
  ),
  carro(
    kmh: [85, 65, 45, 40, 32, 22, 10, 12],
    firmeMalo: 0.55,
    segundosPorCruce: 6,
  ),

  /// Puede ir por la autopista solo si no hay otra cosa: prohibirla dejaría sitios sin camino.
  bicitaxi(
    kmh: [10, 10, 10, 10, 10, 9, 7, 6],
    firmeMalo: 0.7,
    segundosPorCruce: 3,
    evita: [5, 1.5, 1.2, 1, 1, 1, 1, 1],
  );

  new({
    required this.kmh,
    required this.firmeMalo,
    required this.segundosPorCruce,
    this.evita = const [1, 1, 1, 1, 1, 1, 1, 1],
  });

  /// Por [Via], en su orden.
  final List<double> kmh;

  /// Por cuánto se multiplica la velocidad sin asfalto o con baches.
  final double firmeMalo;

  /// Lo que se pierde en cada esquina.
  final double segundosPorCruce;

  /// Cuántas veces más largo aceptaría un camino para no ir por cada [Via]. No cambia los minutos.
  final List<double> evita;

  double metrosPorSegundo(int via, {required bool malo}) =>
      kmh[via] / 3.6 * (malo ? firmeMalo : 1);
}

/// Cuánto más largo es ir por las calles que en línea recta, en la ciudad.
const callesPorRecta = 1.3;

/// Lo que se va de media en la ciudad, con sus esquinas, en km/h. Para cuando solo se sabe la línea recta: salen de medir
/// el motor (`tool/rutas/medir.dart`), y así los minutos no saltan al llegar la ruta. Si cambia [Marcha], se repite.
const _enCiudad = {
  Marcha.moto: 21,
  Marcha.triciclo: 19,
  Marcha.carro: 19,
  Marcha.bicitaxi: 8,
};

/// Segundos para [metros] en línea recta, cuando no hay ruta o todavía no se ha calculado.
double segundosEnRecta(double metros, Marcha marcha) =>
    metros * callesPorRecta / (_enCiudad[marcha]! / 3.6);
