import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Abre el marcador o los mensajes del teléfono con un número. No necesita internet. false si no se pudo.
abstract class Telefono {
  Future<bool> llamar(String numero);

  Future<bool> sms(String numero);
}

class TelefonoDelSistema implements Telefono {
  const new();

  static Future<bool> _abrir(String esquema, String numero) async {
    try {
      return await launchUrl(uriTelefono(esquema, numero));
    } on Exception {
      return false;
    }
  }

  @override
  Future<bool> llamar(String numero) => _abrir('tel', numero);

  @override
  Future<bool> sms(String numero) => _abrir('sms', numero);
}

/// `tel:+5351234567`: solo cifras y el «+» de delante.
Uri uriTelefono(String esquema, String numero) =>
    Uri(scheme: esquema, path: numero.replaceAll(RegExp('[^0-9+]'), ''));

final telefonoProvider = Provider<Telefono>(
  (ref) => const TelefonoDelSistema(),
);
