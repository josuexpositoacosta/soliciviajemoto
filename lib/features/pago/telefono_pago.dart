import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  Future<bool> whatsapp(String numero, String texto);

  /// Los avisos pendientes pasan a ser estos; vacío, ninguno. No pide permiso de notificaciones: sin él no salen.
  Future<void> recordar(List<Recordatorio> avisos);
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

  @override
  Future<bool> whatsapp(String numero, String texto) async {
    final cifras = numero.replaceAll(RegExp('[^0-9]'), '');
    try {
      return await launchUrl(
        Uri.parse(
          'whatsapp://send?phone=$cifras&text=${Uri.encodeComponent(texto)}',
        ),
        mode: LaunchMode.externalApplication,
      );
    } on Exception {
      return false;
    }
  }

  @override
  Future<void> recordar(List<Recordatorio> avisos) async {
    await _si('recordar', [
      for (final a in avisos)
        {
          'ms': a.cuando.millisecondsSinceEpoch,
          'titulo': a.titulo,
          'texto': a.texto,
        },
    ]);
  }
}

final telefonoPagoProvider = Provider<TelefonoPago>(
  (ref) => const TelefonoPagoAndroid(),
);
