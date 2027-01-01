import 'dart:async';

import 'package:flutter/services.dart';
import 'package:soliciviajemoto/features/pago/aviso_pasos.dart';

/// Un fallo aquí deja la app como si no hubiera aviso; nunca la rompe.
Future<T?> _llamar<T>(
  MethodChannel canal,
  String metodo, [
  Object? datos,
]) async {
  try {
    return await canal.invokeMethod<T>(metodo, datos);
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

/// `AvisoPasos.kt`.
class AvisoDePasosAndroid implements AvisoDePasos {
  new() {
    _canal.setMethodCallHandler((llamada) async {
      if (llamada.method != 'toque') return;
      final toque = llamada.arguments as String?;
      // Sin nombre, es el del botón que abrió la app: lo guarda Android hasta que alguien lo escuche.
      if (toque == null) return await _pendiente();
      _toques.add(toque);
    });
  }

  static const _canal = MethodChannel('soliciviajemoto/pasos');
  late final _toques = StreamController<String>.broadcast(
    onListen: () => unawaited(_pendiente()),
  );

  Future<void> _pendiente() async {
    if (!_toques.hasListener) return;
    final toque = await _llamar<String>(_canal, 'pendiente');
    if (toque != null) _toques.add(toque);
  }

  /// Los pasos pasan a Android, que sigue con ellos aunque cierre la app. Sin esto los botones del aviso abren la app. Si nadie lo toca en
  /// [dura], se quita solo.
  @override
  Future<void> cargar(
    List<PasoDelAviso> pasos, {
    Duration dura = const Duration(hours: 2),
  }) => _llamar<bool>(_canal, 'cargar', {
    'pasos': [
      for (final p in pasos)
        {
          'titulo': p.titulo,
          'detalle': p.detalle,
          'copiar': p.copiar,
          'valor': p.valor?.replaceAll(' ', ''),
          'tituloSinCopiar': p.tituloSinCopiar,
          'detalleSinCopiar': p.detalleSinCopiar,
        },
    ],
    'dura': dura.inMilliseconds,
  });

  @override
  Future<int?> pasoActual() => _llamar<int>(_canal, 'pasoActual');

  /// Marcado como dato sensible.
  @override
  Future<bool> copiar(String valor) async =>
      await _llamar<bool>(_canal, 'copiar', valor.replaceAll(' ', '')) ?? false;

  /// Con los pasos cargados, los textos son los de [cargar].
  @override
  Future<bool> mostrar({
    required int paso,
    required int total,
    required String titulo,
    String? detalle,
    String? copiar,
    required bool ultimo,
  }) async =>
      await _llamar<bool>(_canal, 'mostrar', {
        'paso': paso,
        'total': total,
        'titulo': titulo,
        'detalle': detalle,
        'copiar': copiar,
        'ultimo': ultimo,
      }) ??
      false;

  @override
  Future<void> quitar() => _llamar<bool>(_canal, 'quitar');

  @override
  Stream<String> get toques => _toques.stream;
}

/// `CanalSalir.kt`. El código va fijo en Android: de aquí no sale ninguno.
class SalirDelBancoAndroid implements SalirDelBanco {
  static const _canal = MethodChannel('soliciviajemoto/salir');
  Future<String>? _enMarcha;

  /// Dos a la vez son la misma: no se marca dos veces.
  @override
  Future<String> salir({required Future<bool> Function() explicar}) =>
      _enMarcha ??= _salir(explicar).whenComplete(() => _enMarcha = null);

  Future<String> _salir(Future<bool> Function() explicar) async {
    final estado = await _llamar<String>(_canal, 'estado');
    if (estado == 'preguntar') {
      final quiere = await explicar();
      if (await _llamar<bool>(_canal, 'permiso', quiere) != true) {
        return SalirDelBanco.sinPermiso;
      }
    } else if (estado != 'listo') {
      return estado ?? SalirDelBanco.noSePudo;
    }
    return await _llamar<String>(_canal, 'salir') ?? SalirDelBanco.noSePudo;
  }
}
