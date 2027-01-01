import 'dart:async';

import 'package:flutter/services.dart';
import 'package:soliciviajemoto/features/pago/aviso_pasos.dart';

/// Un paso del aviso. [PasoDelAviso.dato] para los que se pegan.
class PasoDelAviso {
  const new(this.titulo, [this.detalle])
    : copiar = null,
      valor = null,
      tituloSinCopiar = null,
      detalleSinCopiar = null;

  const new _(
    this.titulo,
    this.detalle, {
    required this.copiar,
    required this.valor,
    required this.tituloSinCopiar,
    required this.detalleSinCopiar,
  });

  /// [campo]: `tarjeta`, `monto` o `movil`. [marcar]: la casilla que hay que marcar en ese paso. Lleva los dos textos: Android solo enseña
  /// «ya va copiado» si lo comprobó.
  factory dato(String campo, String valor, {String? marcar}) {
    final (el, nombre, o) = switch (campo) {
      'tarjeta' => ('la', 'tarjeta', 'a'),
      'movil' => ('el', 'móvil', 'o'),
      _ => ('el', campo, 'o'),
    };
    final cifras = valor.replaceAll(' ', '');
    final casilla = marcar == null ? '' : '. Marca «$marcar»';
    final pista = campo == 'tarjeta' && cifras.length > 4
        ? 'Termina en ${cifras.substring(cifras.length - 4)}'
        : valor;
    return PasoDelAviso._(
      'Pega $el $nombre',
      'Ya va copiad$o. $pista$casilla',
      copiar: nombre,
      valor: cifras,
      tituloSinCopiar: 'Escribe $el $nombre: $valor',
      detalleSinCopiar: 'O toca aquí para copiarl$o en la app$casilla',
    );
  }

  final String titulo;
  final String? detalle;
  final String? copiar;
  final String? valor;
  final String? tituloSinCopiar;
  final String? detalleSinCopiar;

  Map<String, String?> get _datos => {
    'titulo': titulo,
    'detalle': detalle,
    'copiar': copiar,
    'valor': valor,
    'tituloSinCopiar': tituloSinCopiar,
    'detalleSinCopiar': detalleSinCopiar,
  };
}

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

/// `AvisoPasos.kt`. Antes de salir a Transfermóvil: [cargar], [copiar] la tarjeta y [mostrar] el paso 1. Al volver, [pasoActual]: manda
/// sobre lo que recuerde la pantalla, que con la app cerrada no oye los toques.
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
  Future<void> cargar(
    List<PasoDelAviso> pasos, {
    Duration dura = const Duration(hours: 2),
  }) => _llamar<bool>(_canal, 'cargar', {
    'pasos': [for (final p in pasos) p._datos],
    'dura': dura.inMilliseconds,
  });

  /// Desde 1. null si no hay ningún pago a medias en el aviso.
  Future<int?> pasoActual() => _llamar<int>(_canal, 'pasoActual');

  /// Al portapapeles, marcado como dato sensible. true solo si se comprobó que está: no decir «copiado» sin esto.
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
  new({required this.explicar});

  /// Para qué se pide el permiso de llamar, justo antes de la pregunta de Android. true si quiere seguir. Sale una sola vez: si dice que no,
  /// no se vuelve a preguntar.
  final Future<bool> Function() explicar;

  static const _canal = MethodChannel('soliciviajemoto/salir');
  Future<String>? _enMarcha;

  /// Dos a la vez son la misma: no se marca dos veces.
  @override
  Future<String> salir() =>
      _enMarcha ??= _salir().whenComplete(() => _enMarcha = null);

  Future<String> _salir() async {
    final estado = await _llamar<String>(_canal, 'estado');
    if (estado == 'preguntar') {
      final quiere = await explicar();
      if (await _llamar<bool>(_canal, 'permiso', quiere) != true) {
        return 'sin_permiso';
      }
    } else if (estado != 'listo') {
      return estado ?? 'no_se_pudo';
    }
    return await _llamar<String>(_canal, 'salir') ?? 'no_se_pudo';
  }
}
