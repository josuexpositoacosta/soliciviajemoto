import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';
import 'package:soliciviajemoto/features/actualizar/armar.dart';
import 'package:soliciviajemoto/features/actualizar/descarga.dart';
import 'package:soliciviajemoto/features/actualizar/indice.dart';
import 'package:soliciviajemoto/features/actualizar/parche.dart';
import 'package:soliciviajemoto/features/actualizar/telefono_actualizar.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';

enum PasoActualizar {
  /// Preguntando cuánto pesa.
  mirando,

  /// No se pudo saber.
  sinSaber,

  /// Ya se sabe cuánto pesa: falta que la persona lo toque.
  elegir,
  bajando,
  armando,

  /// Comprobada y lista para instalar.
  lista,

  /// Esta versión se actualiza desde Google Play.
  tienda,
}

enum FalloActualizar {
  viaje,
  red,
  enlaces,
  parada,
  sinEspacio,

  /// No cabe la copia del mapa: actualizar ahora lo perdería.
  mapaSinEspacio,
  mapa,

  /// El parche no sirvió: queda bajarla entera.
  parche,
  danada,
  firma,
  permiso,
  instalador,
}

/// Qué se va a bajar.
@immutable
class PlanActualizar {
  const new({
    required this.version,
    required this.apk,
    required this.principal,
    required this.esParche,
    this.conMapa,
  });

  final String version;

  /// Lo que tiene que salir.
  final Huella apk;
  final Bajable principal;

  /// false: la app entera, sin el mapa.
  final bool esParche;

  /// Un añadido pequeño para poder pasar la app con el mapa. Si falla, da igual.
  final Bajable? conMapa;

  int get total => principal.huella.tamano + (conMapa?.huella.tamano ?? 0);
}

@immutable
class EstadoActualizar {
  const new(this.paso, {this.plan, this.hecho = 0, this.fallo, this.falta = 0});

  final PasoActualizar paso;
  final PlanActualizar? plan;

  /// Bytes bajados o, armando, escritos.
  final int hecho;
  final FalloActualizar? fallo;

  /// Con [FalloActualizar.sinEspacio], cuántos bytes hay que liberar.
  final int falta;

  bool get trabajando =>
      paso == PasoActualizar.bajando || paso == PasoActualizar.armando;
}

/// Actualiza la app: mira cuánto pesa, baja el parche, arma la APK, la comprueba y abre el instalador. Cada paso con
/// datos lo toca la persona, y nada con un viaje acordado. La descarga sigue si se sale de la pantalla.
class ActualizarControl extends Notifier<EstadoActualizar> {
  /// Que quede sitio para que Android trabaje.
  static const int margen = 50 * 1024 * 1024;

  /// El parche de esta versión ya falló.
  bool _sinParche = false;
  Completer<void>? _parar;

  TelefonoActualizar get _telefono => ref.read(telefonoActualizarProvider);

  @override
  EstadoActualizar build() => const EstadoActualizar(PasoActualizar.mirando);

  /// Al abrir la pantalla: baja el índice, que es menos de 1 KB por parche.
  Future<void> mirar() async {
    if (state.trabajando) return;
    state = const EstadoActualizar(PasoActualizar.mirando);
    state = await _mirar();
  }

  Future<EstadoActualizar> _mirar() async {
    EstadoActualizar sinSaber(FalloActualizar f) =>
        EstadoActualizar(PasoActualizar.sinSaber, fallo: f);
    try {
      final aviso = ref.read(avisoVersionProvider).value;
      final datos = await _telefono.datos();
      if (aviso == null || datos == null) {
        return sinSaber(FalloActualizar.enlaces);
      }
      if (!datos.propia) return const EstadoActualizar(PasoActualizar.tienda);
      final carpeta = CarpetaActualizar(datos.carpeta);
      final nueva = carpeta.archivo(TelefonoActualizar.apkNueva);
      if (nueva.existsSync()) {
        final version = await _telefono.comprobar();
        if ((compararVersiones(version ?? '', aviso.ultima) ?? -1) >= 0) {
          return const EstadoActualizar(PasoActualizar.lista);
        }
        nueva.deleteSync();
      }
      if (ref.read(enViajeProvider)) return sinSaber(FalloActualizar.viaje);
      final i = await ref
          .read(descargadorProvider)
          .indice(
            aviso.indices,
            // Un enlace que aún tiene la versión de antes no sirve.
            (i) => (compararVersiones(i.version, aviso.ultima) ?? -1) >= 0,
          );
      return _elegir(await _planear(i, datos, carpeta), carpeta);
    } on DescargaFallida catch (e) {
      return sinSaber(
        e.fallo == FalloDescarga.red
            ? FalloActualizar.red
            : FalloActualizar.enlaces,
      );
    } on Exception catch (e) {
      debugPrint('No se pudo mirar la versión nueva: $e');
      return sinSaber(FalloActualizar.enlaces);
    }
  }

  Future<PlanActualizar> _planear(
    Indice i,
    DatosInstalada datos,
    CarpetaActualizar carpeta,
  ) async {
    // El resumen de la instalada tarda (con mapa son 183 MB): solo si hay algún parche para una de ese tamaño.
    final posibles = [
      if (!_sinParche)
        for (final p in i.parches)
          if (p.base.tamano == datos.tamano) p,
    ];
    ParcheDesde? parche;
    if (posibles.isNotEmpty) {
      final resumen = await _telefono.resumen();
      parche = posibles.where((p) => p.base.sha256 == resumen).firstOrNull;
    }
    final conMapa =
        !carpeta.conMapa(i.version).existsSync() &&
        await ref.read(archivoMapaProvider).buscar() != null;
    return PlanActualizar(
      version: i.version,
      apk: i.apk,
      principal: parche?.archivo ?? i.completa,
      esParche: parche != null,
      conMapa: conMapa ? i.conMapa : null,
    );
  }

  static File _archivoDe(CarpetaActualizar c, PlanActualizar p) =>
      c.archivo('${p.esParche ? 'parche' : 'completa'}-${p.version}.svmp');

  static int _bajado(CarpetaActualizar c, PlanActualizar p) {
    final entero = _archivoDe(c, p);
    if (entero.existsSync()) return entero.lengthSync();
    final parcial = File('${entero.path}.bajando');
    return parcial.existsSync() ? parcial.lengthSync() : 0;
  }

  EstadoActualizar _elegir(
    PlanActualizar plan,
    CarpetaActualizar carpeta, [
    FalloActualizar? fallo,
  ]) => EstadoActualizar(
    PasoActualizar.elegir,
    plan: plan,
    hecho: _bajado(carpeta, plan),
    fallo: fallo,
  );

  /// La persona ya vio cuánto pesa y lo tocó.
  Future<void> bajar() async {
    final plan = state.plan;
    if (plan == null || state.paso != PasoActualizar.elegir) return;
    if (ref.read(enViajeProvider)) return _fallar(FalloActualizar.viaje);
    state = EstadoActualizar(
      PasoActualizar.bajando,
      plan: plan,
      hecho: state.hecho,
    );
    final parar = _parar = Completer();
    var porViaje = false;
    // Con la caja y no con `ref`: si se sale de la pantalla nadie mira este control, y sus avisos se quedarían en pausa.
    final viaje = ref.container.listen(enViajeProvider, (_, hay) {
      if (!hay || parar.isCompleted) return;
      porViaje = true;
      parar.complete();
    });
    try {
      state = await _bajar(plan, parar.future);
    } on DescargaFallida catch (e) {
      final datos = await _telefono.datos();
      state = _elegir(
        plan,
        CarpetaActualizar(datos!.carpeta),
        switch (e.fallo) {
          FalloDescarga.red => FalloActualizar.red,
          FalloDescarga.enlaces => FalloActualizar.enlaces,
          FalloDescarga.sinEspacio => FalloActualizar.sinEspacio,
          FalloDescarga.parada =>
            porViaje ? FalloActualizar.viaje : FalloActualizar.parada,
        },
      );
    } on Exception catch (e) {
      debugPrint('No se pudo preparar la versión nueva: $e');
      _fallar(FalloActualizar.danada);
    } finally {
      viaje.close();
      _parar = null;
    }
  }

  Future<EstadoActualizar> _bajar(
    PlanActualizar plan,
    Future<void> parar,
  ) async {
    // La nueva viene sin mapa: antes tiene que estar a salvo el que lleva dentro la instalada.
    switch (await ref.read(archivoMapaProvider).guardar()) {
      case ResultadoCopia.yaEstaba ||
          ResultadoCopia.copiado ||
          ResultadoCopia.sinMapa:
        break;
      case ResultadoCopia.sinEspacio:
        return _con(plan, FalloActualizar.mapaSinEspacio);
      case ResultadoCopia.fallida:
        return _con(plan, FalloActualizar.mapa);
    }
    final datos = (await _telefono.datos())!;
    final carpeta = CarpetaActualizar(datos.carpeta);
    // La APK armada y la que Android copia al instalar.
    final hace =
        plan.total - _bajado(carpeta, plan) + plan.apk.tamano * 2 + margen;
    if (datos.libre < hace) {
      return _con(plan, FalloActualizar.sinEspacio, hace - datos.libre);
    }

    final descargador = ref.read(descargadorProvider);
    final indices = ref.read(avisoVersionProvider).value?.indices ?? const [];
    final archivo = _archivoDe(carpeta, plan);
    await descargador.archivo(
      indices: indices,
      que: plan.principal,
      destino: archivo,
      parar: parar,
      avance: (n) => _avanzar(PasoActualizar.bajando, plan, n, plan.total),
    );
    if (plan.conMapa case final extra?) {
      try {
        await descargador.archivo(
          indices: indices,
          que: extra,
          destino: carpeta.conMapa(plan.version),
          parar: parar,
        );
      } on DescargaFallida {
        // Solo sirve para pasar la app con el mapa.
      }
    }

    state = EstadoActualizar(PasoActualizar.armando, plan: plan);
    try {
      await ref.read(armarProvider)(
        parche: archivo.path,
        bases: [if (plan.esParche) datos.apk],
        destino: carpeta.archivo(TelefonoActualizar.apkNueva).path,
        esperado: plan.apk,
        avance: (n) =>
            _avanzar(PasoActualizar.armando, plan, n, plan.apk.tamano),
      );
    } on ParcheFallido catch (e) {
      debugPrint('$e');
      if (e.fallo == FalloParche.sinEspacio) {
        return _con(plan, FalloActualizar.sinEspacio, plan.apk.tamano);
      }
      carpeta.limpiar();
      if (!plan.esParche) return _con(plan, FalloActualizar.danada);
      _sinParche = true;
      // Lo que pesa la entera hay que volver a decirlo antes de bajarla.
      final otra = await _mirar();
      return otra.paso == PasoActualizar.elegir
          ? _elegir(otra.plan!, carpeta, FalloActualizar.parche)
          : otra;
    }
    archivo.deleteSync();
    if (await _telefono.comprobar() == null) {
      carpeta.limpiar();
      return const EstadoActualizar(
        PasoActualizar.sinSaber,
        fallo: FalloActualizar.firma,
      );
    }
    return const EstadoActualizar(PasoActualizar.lista);
  }

  EstadoActualizar _con(
    PlanActualizar plan,
    FalloActualizar fallo, [
    int falta = 0,
  ]) => EstadoActualizar(
    PasoActualizar.elegir,
    plan: plan,
    hecho: state.paso == PasoActualizar.bajando ? state.hecho : 0,
    fallo: fallo,
    falta: falta,
  );

  void _fallar(FalloActualizar fallo) => state = EstadoActualizar(
    state.paso == PasoActualizar.lista ? state.paso : PasoActualizar.elegir,
    plan: state.plan,
    hecho: state.hecho,
    fallo: fallo,
  );

  /// Como mucho 100 cambios de pantalla por descarga.
  void _avanzar(PasoActualizar paso, PlanActualizar plan, int n, int total) {
    if (state.paso == paso && n * 100 ~/ total == state.hecho * 100 ~/ total) {
      return;
    }
    state = EstadoActualizar(paso, plan: plan, hecho: n);
  }

  void parar() {
    final p = _parar;
    if (p != null && !p.isCompleted) p.complete();
  }

  /// Android vuelve a preguntar: aquí solo se abre.
  Future<void> instalar() async {
    if (state.paso != PasoActualizar.lista) return;
    if (ref.read(enViajeProvider)) return _fallar(FalloActualizar.viaje);
    Instalacion r;
    try {
      r = await _telefono.instalar();
    } on Exception catch (e) {
      debugPrint('No se pudo abrir el instalador: $e');
      r = Instalacion.fallo;
    }
    state = switch (r) {
      Instalacion.abierto => const EstadoActualizar(PasoActualizar.lista),
      Instalacion.permiso => const EstadoActualizar(
        PasoActualizar.lista,
        fallo: FalloActualizar.permiso,
      ),
      Instalacion.rechazada => const EstadoActualizar(
        PasoActualizar.sinSaber,
        fallo: FalloActualizar.firma,
      ),
      Instalacion.fallo => const EstadoActualizar(
        PasoActualizar.lista,
        fallo: FalloActualizar.instalador,
      ),
    };
  }

  Future<void> darPermiso() async {
    if (!await _telefono.abrirPermiso()) _fallar(FalloActualizar.instalador);
  }

  /// Al volver de los ajustes, si dio el permiso, se sigue sin otro toque.
  Future<void> alVolver() async {
    if (state.fallo == FalloActualizar.permiso &&
        await _telefono.tienePermiso()) {
      await instalar();
    }
  }
}

final actualizarProvider =
    NotifierProvider<ActualizarControl, EstadoActualizar>(
      ActualizarControl.new,
    );

/// Una vez por arranque: borra lo que quedó de actualizaciones ya hechas. Se guarda lo de la que falte por instalar y lo
/// que sirve para pasar esta versión con el mapa.
final limpiarActualizarProvider = FutureProvider<void>((ref) async {
  try {
    final aviso = await ref.read(avisoVersionProvider.future);
    final instalada = await ref.read(versionInstaladaProvider.future);
    final datos = await ref.read(telefonoActualizarProvider).datos();
    if (datos == null) return;
    final falta =
        aviso != null && (compararVersiones(instalada, aviso.ultima) ?? 0) < 0;
    final carpeta = CarpetaActualizar(datos.carpeta);
    final pasada = carpeta.archivo(TelefonoActualizar.apkConMapa);
    carpeta.limpiar(
      salvo: {
        'con-mapa-$instalada.svmp',
        if (falta) ...{
          TelefonoActualizar.apkNueva,
          for (final que in ['parche', 'completa', 'con-mapa'])
            '$que-${aviso.ultima}.svmp',
        },
        // Otra app puede estar todavía leyéndola.
        if (pasada.existsSync() &&
            DateTime.now().difference(pasada.lastModifiedSync()).inHours < 1)
          TelefonoActualizar.apkConMapa,
      },
    );
  } on Exception catch (e) {
    debugPrint('Sin limpiar la actualización: $e');
  }
}, retry: (_, _) => null);
