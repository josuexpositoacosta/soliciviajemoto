import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';

/// Compara como el servidor: por números («0.10» va después de «0.9») y sin mirar lo que siga a un «-» o un «+». null si
/// alguna no se entiende.
int? compararVersiones(String a, String b) {
  List<int>? numeros(String v) {
    final m = RegExp(r'^v?(\d{1,6}(?:\.\d{1,6}){0,3})(?:[-+].*)?$')
        .firstMatch(v);
    if (m == null) return null;
    final n = m[1]!.split('.').map(int.parse).toList();
    return [...n, for (var i = n.length; i < 4; i++) 0];
  }

  final x = numeros(a);
  final y = numeros(b);
  if (x == null || y == null) return null;
  for (var i = 0; i < 4; i++) {
    if (x[i] != y[i]) return x[i].compareTo(y[i]);
  }
  return 0;
}

enum NivelVersion {
  /// Hay una nueva; se puede seguir con esta.
  nueva,

  /// Hay un día límite.
  conPlazo,

  /// Con esta ya no se empieza nada nuevo.
  obligatoria,
}

/// El objeto `version` de `abrir_app` (docs/15). Solo viene si hay algo más nuevo que lo instalado.
class AvisoVersion {
  const new({
    required this.ultima,
    this.minima,
    this.plazo,
    this.enlaces = const [],
  });

  /// null si no se entiende: sin aviso es mejor que un error al abrir.
  static AvisoVersion? desde(Object? dato) {
    if (dato is! Map<String, dynamic>) return null;
    final ultima = dato['ultima'];
    if (ultima is! String || compararVersiones(ultima, '0') == null) {
      return null;
    }
    final minima = dato['minima'];
    final plazo = dato['plazo'];
    final enlaces = dato['enlaces'];
    return AvisoVersion(
      ultima: ultima,
      minima: minima is String ? minima : null,
      plazo: plazo is String ? DateTime.tryParse(plazo) : null,
      enlaces: [
        if (enlaces is List)
          for (final e in enlaces.take(4))
            if (e is String) ?enlaceSeguro(e),
      ],
    );
  }

  final String ultima;
  final String? minima;
  final DateTime? plazo;
  final List<Uri> enlaces;

  /// Los que llevan a un índice de parches. Los demás son páginas (Apklis): se abren en el navegador.
  Iterable<Uri> get indices => enlaces.where(_esIndice);
  Iterable<Uri> get paginas => enlaces.where((e) => !_esIndice(e));

  static bool _esIndice(Uri e) => e.path.endsWith('.json');

  /// null si con [instalada] no hay nada que decir.
  NivelVersion? nivel(String instalada, DateTime ahora) {
    final obliga = minima;
    if (obliga != null && (compararVersiones(instalada, obliga) ?? 0) < 0) {
      return plazo == null || !ahora.isBefore(plazo!)
          ? NivelVersion.obligatoria
          : NivelVersion.conPlazo;
    }
    return (compararVersiones(instalada, ultima) ?? 0) < 0
        ? NivelVersion.nueva
        : null;
  }

  Map<String, dynamic> aMapa() => {
    'ultima': ultima,
    'minima': minima,
    'plazo': plazo?.toIso8601String(),
    'enlaces': [for (final e in enlaces) '$e'],
  };
}

/// Solo https, con servidor y sin usuario ni contraseña dentro.
Uri? enlaceSeguro(String texto) {
  final u = Uri.tryParse(texto);
  return u != null &&
          u.isScheme('https') &&
          u.host.isNotEmpty &&
          u.userInfo.isEmpty
      ? u
      : null;
}

/// De dónde sale el aviso. `datos` null: hoy no hay nada que decir. Todo null: esta vez no se sabe.
abstract class VersionRepositorio {
  Future<({AvisoVersion? datos})?> leer(String usuario);
}

/// Viene dentro de `abrir_app`: no gasta ninguna consulta.
class VersionDeApertura implements VersionRepositorio {
  const new(this._apertura);

  final Apertura _apertura;

  @override
  Future<({AvisoVersion? datos})?> leer(String usuario) async {
    final parte = await _apertura.tomar(ParteApertura.version, usuario);
    return parte == null ? null : (datos: AvisoVersion.desde(parte.datos));
  }
}

class _SinAvisos implements VersionRepositorio {
  const new();

  @override
  Future<({AvisoVersion? datos})?> leer(String usuario) async => null;
}

final versionRepositorioProvider = Provider<VersionRepositorio>(
  (ref) => const _SinAvisos(),
);

final versionInstaladaProvider = FutureProvider<String>(
  (ref) async => (await PackageInfo.fromPlatform()).version,
  retry: (_, _) => null,
);

/// Lo último que dijo el servidor sobre versiones, también sin red; null si no hay nada que avisar.
class AvisoVersionControl extends AsyncNotifier<AvisoVersion?> {
  @override
  Future<AvisoVersion?> build() async {
    final id = ref.watch(usuarioConPerfilProvider);
    final registrado = ref.watch(inicioRegistradoProvider.future);
    if (id == null) return null;
    final guardado = await ref
        .read(copiaLocalProvider)
        .leer(id, ParteCopia.version);
    if (ref.mounted) {
      // Primero se contesta con lo guardado: con mala red, el servidor puede tardar.
      unawaited(_preguntar(id, registrado));
    }
    return AvisoVersion.desde(guardado);
  }

  Future<void> _preguntar(String id, Future<void> registrado) async {
    final ({AvisoVersion? datos})? r;
    try {
      // Que lo guardado no pise lo que se sepa aquí.
      await future;
      await registrado;
      if (!ref.mounted) return;
      r = await ref.read(versionRepositorioProvider).leer(id);
    } on Exception {
      return;
    }
    if (r == null || !ref.mounted) return;
    final copia = ref.read(copiaLocalProvider);
    final datos = r.datos;
    if (datos == null) {
      if (state.value != null) unawaited(copia.quitar(ParteCopia.version));
    } else {
      unawaited(copia.guardar(id, ParteCopia.version, datos.aMapa()));
    }
    state = AsyncData(datos);
  }
}

final avisoVersionProvider =
    AsyncNotifierProvider<AvisoVersionControl, AvisoVersion?>(
      AvisoVersionControl.new,
      retry: (_, _) => null,
    );

/// Lo que hay que enseñar ahora mismo, o null.
final nivelVersionProvider = Provider<NivelVersion?>((ref) {
  final aviso = ref.watch(avisoVersionProvider).value;
  if (aviso == null) return null;
  final instalada = ref.watch(versionInstaladaProvider).value;
  if (instalada == null) return null;
  final ahora = ref.watch(relojProvider)();
  final nivel = aviso.nivel(instalada, ahora);
  if (nivel == NivelVersion.conPlazo) {
    // Con la app abierta días, el plazo puede cumplirse delante.
    final falta = aviso.plazo!.difference(ahora);
    final reloj = Timer(
      falta < const Duration(hours: 12) ? falta : const Duration(hours: 12),
      ref.invalidateSelf,
    );
    ref.onDispose(reloj.cancel);
  }
  return nivel;
});

/// Hay un viaje acordado sin acabar: no se avisa ni se actualiza (docs/15, regla 1). Lee lo que ya tiene en marcha el
/// inicio, que siempre está debajo: no pide nada nuevo. null: todavía no se sabe, y entonces ni se baja ni se instala.
final enViajeProvider = Provider.autoDispose<bool?>((ref) {
  final ahora = ref.watch(relojProvider)();
  final (rol, sabido) = ref.watch(
    perfilProvider.select((p) => (p.value?.rol, _contesto(p))),
  );
  switch (rol) {
    case Rol.conductor:
      return ref
          .watch(conductorProvider.select((c) => c.viajes))
          ?.any((v) => !v.olvidado(ahora));
    case Rol.cliente:
      final pedido = ref.watch(pedidoEnCursoProvider);
      final e = pedido.value;
      if (e == null) return _contesto(pedido) ? false : null;
      if (ref.watch(todoEnCursoProvider).any((e) => e.viajeEnMarcha(ahora))) {
        return true;
      }
      // Un pedido abierto guardado en el teléfono: mientras tanto pudo aceptarlo alguien.
      return e.abierta && e.pendiente ? null : false;
    case null:
      return sabido ? false : null;
  }
});

/// Ya se sabe, aunque sea que no hay nada.
bool _contesto(AsyncValue<Object?> v) =>
    v.value != null || v.hasValue && !v.isLoading && !v.hasError;

/// Vuelve a preguntar lo que le falte a [enViajeProvider]. No lanza: si no se pudo, sigue sin saberse.
final mirarViajeProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    try {
      await _mirarViaje(ref).timeout(const Duration(seconds: 20));
    } on Exception catch (e) {
      debugPrint('No se pudo saber si hay un viaje: $e');
    }
  },
);

Future<void> _mirarViaje(Ref ref) async {
  switch ((await ref.read(perfilProvider.future))?.rol) {
    case Rol.conductor:
      await ref.read(conductorProvider.notifier).consultarViajes();
    case Rol.cliente:
      if (ref.read(pedidoEnCursoProvider).hasError) {
        ref.invalidate(pedidoEnCursoProvider);
      }
      final e = await ref.read(pedidoEnCursoProvider.future);
      if (e != null && e.pendiente && e.abierta) {
        await ref.read(pedidoEnCursoProvider.notifier).recomprobar();
      }
    case null:
      break;
  }
}

/// «Ahora no»: hasta que se vuelva a abrir la app.
class AvisoCallado extends Notifier<bool> {
  @override
  bool build() => false;

  void callar() => state = true;
}

final avisoCalladoProvider = NotifierProvider<AvisoCallado, bool>(
  AvisoCallado.new,
);
