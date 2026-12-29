import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/features/actualizar/actualizar_control.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';

/// «2,5 MB», «784 KB». Contados como los cuentan Android y las compañías: 1 MB son 1000 KB.
String pesoTexto(int bytes) {
  if (bytes < 1000 * 1000) return '${(bytes / 1000).ceil()} KB';
  final mb = bytes / (1000 * 1000);
  return mb < 10
      ? '${mb.toStringAsFixed(1).replaceAll('.', ',')} MB'
      : '${mb.round()} MB';
}

const _meses = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

/// «10 de enero».
String fechaTexto(DateTime dia) {
  final d = enCuba(dia);
  return '${d.dia} de ${_meses[d.mes - 1]}';
}

/// Título y explicación del aviso.
(String, String) textosAviso(NivelVersion nivel, AvisoVersion aviso) =>
    switch (nivel) {
      NivelVersion.nueva => (
        'Hay una versión nueva',
        'Se baja solo lo que cambió. Antes de empezar te decimos cuánto pesa.',
      ),
      NivelVersion.conPlazo => (
        'Actualiza antes del ${fechaTexto(aviso.plazo!)}',
        'Ese día esta versión deja de servir para empezar viajes. Se baja solo lo que cambió.',
      ),
      NivelVersion.obligatoria => (
        'Hay que actualizar la app',
        'Con esta versión ya no se pueden empezar viajes. Se baja solo lo que cambió y no pierdes nada.',
      ),
    };

String falloTexto(EstadoActualizar e) => switch (e.fallo!) {
  FalloActualizar.viaje => 'Tienes un viaje acordado. Actualiza cuando termine: lo bajado no se pierde.',
  FalloActualizar.viajeSinSaber => 'Todavía no se sabe si tienes un viaje acordado, y actualizar podría cortarlo. Mira que haya conexión e inténtalo otra vez.',
  FalloActualizar.red =>
    'Sin conexión. Lo que ya bajaste está guardado: sigue cuando vuelva.',
  FalloActualizar.enlaces => 'Ahora mismo no se puede bajar. No es tu conexión: inténtalo dentro de un rato.',
  FalloActualizar.parada => 'En pausa. Lo que ya bajaste está guardado.',
  FalloActualizar.sinEspacio =>
    e.falta > 0
        ? 'No cabe. Libera unos ${pesoTexto(e.falta)} y vuelve a intentarlo.'
        : 'No cabe. Libera espacio y vuelve a intentarlo.',
  FalloActualizar.mapaSinEspacio => 'Falta espacio para guardar el mapa, y sin eso se perdería al actualizar. Libera unos 350 MB.',
  FalloActualizar.mapa => 'No se pudo guardar el mapa, y sin eso se perdería al actualizar. Cierra la app, ábrela y vuelve a intentarlo.',
  FalloActualizar.parche => 'La actualización pequeña no sirvió en este teléfono. Queda bajar la app entera, sin el mapa, que ya lo tienes.',
  FalloActualizar.deCero => 'Ahora mismo no se puede seguir donde iba: habría que bajarla otra vez desde el principio. Si prefieres esperar, lo que llevas se guarda.',
  FalloActualizar.android => 'La versión nueva necesita un Android más nuevo que el de este teléfono. No se ha bajado nada.',
  FalloActualizar.vieja => 'Mientras se bajaba salió otra versión más nueva, y esta se borró. Inténtalo otra vez para ver cuánto pesa.',
  FalloActualizar.danada => 'Lo que se bajó no está bien y se borró. No se ha instalado nada. Inténtalo otra vez.',
  FalloActualizar.firma =>
    'Lo que se bajó no es la app original y se borró. No se ha instalado nada.',
  FalloActualizar.permiso => 'Android pide tu permiso para que SoliciViajeMoto pueda instalar su versión nueva. Solo se usa para eso. Actívalo y vuelve aquí.',
  FalloActualizar.instalador =>
    'Android no abrió el instalador. Inténtalo otra vez.',
};
