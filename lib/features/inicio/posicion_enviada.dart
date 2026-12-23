import 'package:latlong2/latlong.dart';

/// La última posición del cliente que tiene el servidor. Al abrir la app solo se manda otra si aporta algo: cada envío
/// gasta unos 3 KB, y al pedir un viaje va siempre la de ese momento.
class PosicionEnviada {
  const new(this.punto, this.hora);

  factory desde(Map<String, dynamic> f) => PosicionEnviada(
    LatLng((f['lat'] as num).toDouble(), (f['lon'] as num).toDouble()),
    DateTime.fromMillisecondsSinceEpoch(f['hora'] as int),
  );

  static const metros = 300;
  static const vale = Duration(hours: 24);

  final LatLng punto;
  final DateTime hora;

  Map<String, dynamic> aMapa() => {
    'lat': punto.latitude,
    'lon': punto.longitude,
    'hora': hora.millisecondsSinceEpoch,
  };

  /// Se alejó, o hace un día que no se manda.
  bool tocaOtra(LatLng ahora, DateTime reloj) =>
      reloj.difference(hora).abs() >= vale ||
      const Distance()(punto, ahora) >= metros;
}
