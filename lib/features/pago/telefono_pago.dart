import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:url_launcher/url_launcher.dart';

/// Un aviso del teléfono antes de vencer.
typedef Recordatorio = ({DateTime cuando, String titulo, String texto});

/// Lo que el pago le pide al teléfono. Nada de esto gasta internet de la app.
abstract class TelefonoPago {
  Future<bool> hayTransfermovil();

  /// false si no se pudo abrir.
  Future<bool> abrirTransfermovil();

  /// El marcador con [codigo] ya puesto. Llamar lo toca la persona. false si no se pudo abrir.
  Future<bool> marcar(String codigo);

  /// El chat de [numero] con [texto] ya escrito, solo en la app de WhatsApp: sin ella, false (no se abre ninguna web).
  /// Con [numero] vacío, la persona elige a quién.
  Future<bool> whatsapp(String numero, String texto);

  /// Lo mismo en Telegram. [quien]: su usuario, o su número con «+».
  Future<bool> telegram(String quien, String texto);

  /// El teléfono está conectado a alguna red. No comprueba que llegue a ninguna parte ni gasta datos; si no se sabe, true.
  Future<bool> hayInternet();

  /// Los avisos pendientes pasan a ser estos; vacío, ninguno. No pide permiso de notificaciones: sin él no salen.
  Future<void> recordar(List<Recordatorio> avisos);

  /// El de un pago a medias, aparte de los de antes de vencer. Si su hora ya pasó no se repite; null lo quita, también si está a
  /// la vista.
  Future<void> recordarPago(Recordatorio? aviso);
}

/// `CanalPago.kt`.
class TelefonoPagoAndroid implements TelefonoPago {
  const new();

  static const _canal = MethodChannel('soliciviajemoto/pago');

  static Future<bool> _si(String metodo, [Object? datos]) async {
    try {
      return await _canal.invokeMethod<bool>(metodo, datos) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> hayTransfermovil() => _si('hayTransfermovil');

  @override
  Future<bool> abrirTransfermovil() => _si('abrirTransfermovil');

  @override
  Future<bool> marcar(String codigo) => _si('marcar', codigo);

  static Future<bool> _abrir(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Exception {
      return false;
    }
  }

  @override
  Future<bool> whatsapp(String numero, String texto) {
    final cifras = numero.replaceAll(RegExp('[^0-9]'), '');
    return _abrir(
      Uri.parse(
        'whatsapp://send?${cifras.isEmpty ? '' : 'phone=$cifras&'}text=${Uri.encodeComponent(texto)}',
      ),
    );
  }

  @override
  Future<bool> telegram(String quien, String texto) =>
      _abrir(uriTelegram(quien, texto));

  @override
  Future<bool> hayInternet() async {
    try {
      return await _canal.invokeMethod<bool>('hayInternet') ?? true;
    } on PlatformException {
      return true;
    } on MissingPluginException {
      return true;
    }
  }

  @override
  Future<void> recordar(List<Recordatorio> avisos) async {
    await _si('recordar', [
      for (final a in avisos)
        {
          ..._datos(a),
          // «Queda 1 día» solo es verdad ese día: de las 10 de la mañana a las 9 de la noche.
          'hasta': delTelefono(a.cuando.add(const Duration(hours: 11))).millisecondsSinceEpoch,
        },
    ]);
  }

  static Map<String, Object> _datos(Recordatorio a) => {
    // La alarma salta cuando lo marca el reloj del teléfono, aunque vaya mal.
    'ms': delTelefono(a.cuando).millisecondsSinceEpoch,
    'titulo': a.titulo,
    'texto': a.texto,
    // Del reloj del teléfono a la hora de Cuba: Android no avisa de noche.
    'cuba':
        minutosDeCuba(a.cuando) +
        a.cuando.difference(delTelefono(a.cuando)).inMinutes,
  };

  @override
  Future<void> recordarPago(Recordatorio? aviso) async {
    await _si('recordarPago', aviso == null ? null : _datos(aviso));
  }
}

/// El enlace oficial que abre la app y no una web (core.telegram.org/api/links).
Uri uriTelegram(String quien, String texto) {
  final a = quien.startsWith('+')
      ? 'phone=${quien.substring(1)}'
      : 'domain=$quien';
  return Uri.parse('tg://resolve?$a&text=${Uri.encodeComponent(texto)}');
}

final telefonoPagoProvider = Provider<TelefonoPago>(
  (ref) => const TelefonoPagoAndroid(),
);
