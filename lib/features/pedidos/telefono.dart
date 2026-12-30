import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/pago/ayuda_pago.dart';
import 'package:url_launcher/url_launcher.dart';

/// Abre otras apps del teléfono: el marcador, los mensajes, la de mapas o el menú de compartir. Esta app no gasta internet
/// en ninguna. false si no se pudo.
abstract class Telefono {
  Future<bool> llamar(String numero);

  /// Los mensajes con [numero] y [texto] ya escrito. No manda nada: lo toca la persona.
  Future<bool> sms(String numero, String texto);

  /// El chat de WhatsApp con [numero], con su 53, y [texto] ya escrito.
  Future<bool> whatsapp(String numero, String texto);

  /// La app de mapas que elija el usuario, con [punto] marcado como [nombre].
  Future<bool> mapa(LatLng punto, String nombre);

  /// Manda [texto] por la app que elija el usuario.
  Future<bool> compartir(String texto);
}

class TelefonoDelSistema implements Telefono {
  const new();

  static const _canal = MethodChannel('soliciviajemoto/compartir');

  static Future<bool> _abrir(Uri uri) async {
    try {
      return await launchUrl(uri);
    } on Exception {
      return false;
    }
  }

  @override
  Future<bool> llamar(String numero) => _abrir(uriTelefono('tel', numero));

  @override
  Future<bool> sms(String numero, String texto) =>
      _abrir(uriSms(numero, texto));

  @override
  Future<bool> whatsapp(String numero, String texto) async {
    try {
      // Sin esto, el enlace se abriría dentro de la app.
      return await launchUrl(
        uriWhatsapp(numero, texto),
        mode: LaunchMode.externalApplication,
      );
    } on Exception {
      return false;
    }
  }

  @override
  Future<bool> mapa(LatLng punto, String nombre) =>
      _abrir(uriMapa(punto, nombre));

  @override
  Future<bool> compartir(String texto) async {
    try {
      if (await _canal.invokeMethod<bool>('texto', texto) ?? false) return true;
    } on Exception {
      // Sin menú de compartir quedan los mensajes.
    }
    return await _abrir(Uri.parse('sms:?body=${Uri.encodeComponent(texto)}'));
  }
}

/// `tel:+5351234567`: solo cifras y el «+» de delante.
Uri uriTelefono(String esquema, String numero) =>
    Uri(scheme: esquema, path: numero.replaceAll(RegExp('[^0-9+]'), ''));

/// `https://wa.me/5351234567?text=Hola`: solo cifras; a las 8 de Cuba se les pone el 53.
Uri uriWhatsapp(String numero, String texto) {
  final cifras = numero.replaceAll(RegExp('[^0-9]'), '');
  return Uri.parse(
    'https://wa.me/${cifras.length == 8 ? '53' : ''}$cifras?text=${Uri.encodeComponent(texto)}',
  );
}

/// `sms:+5351234567?body=Hola`. El texto va sin tildes: con ellas el SMS cuesta el doble.
Uri uriSms(String numero, [String? texto]) {
  final uri = uriTelefono('sms', numero);
  return texto == null
      ? uri
      : Uri.parse('$uri?body=${Uri.encodeComponent(textoParaSms(texto))}');
}

/// `geo:22.4,-79.9?q=22.4,-79.9(Recogida)`: la entienden todas las apps de mapas de Android.
Uri uriMapa(LatLng punto, String nombre) {
  final sitio = '${punto.latitude},${punto.longitude}';
  // Los paréntesis cierran el nombre: dentro no pueden ir.
  final limpio = nombre.replaceAll(RegExp('[()]'), ' ').trim();
  return Uri.parse('geo:$sitio?q=$sitio(${Uri.encodeComponent(limpio)})');
}

final telefonoProvider = Provider<Telefono>(
  (ref) => const TelefonoDelSistema(),
);
