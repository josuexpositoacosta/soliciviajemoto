import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/actualizar/armar.dart';
import 'package:soliciviajemoto/features/actualizar/parche.dart';
import 'package:soliciviajemoto/features/actualizar/telefono_actualizar.dart';
import 'package:soliciviajemoto/features/actualizar/textos.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show Nota, TonoNota;

/// Qué se puede pasar desde este teléfono.
@immutable
class AppParaPasar {
  const new({
    required this.instalada,
    this.instaladaConMapa = false,
    this.conMapa,
    this.parche,
    this.mapa,
    this.carpeta,
    this.apk,
  });

  /// Lo que pesa la instalada; null si no se puede pasar (la repartió Google Play).
  final int? instalada;
  final bool instaladaConMapa;

  /// Se puede armar otra con el mapa: cómo será. La firma va en el parche, así que vale en cualquier teléfono.
  final Huella? conMapa;
  final String? parche;
  final String? mapa;
  final String? carpeta;
  final String? apk;
}

final appParaPasarProvider = FutureProvider.autoDispose<AppParaPasar>((
  ref,
) async {
  final datos = await ref.read(telefonoActualizarProvider).datos();
  if (datos == null || !datos.entera) {
    return const AppParaPasar(instalada: null);
  }
  final mapa = await ref.read(archivoMapaProvider).buscar();
  final dentro = mapa != null && mapa.startsWith('asset:');
  if (mapa == null || dentro) {
    return AppParaPasar(instalada: datos.tamano, instaladaConMapa: dentro);
  }
  final version = await ref.read(versionInstaladaProvider.future);
  final parche = CarpetaActualizar(datos.carpeta).conMapa(version);
  final rutaMapa = Uri.parse(mapa).toFilePath();
  Huella? resultado;
  if (parche.existsSync()) {
    final a = parche.openSync();
    try {
      final c = CabeceraParche.leer(a);
      // Solo si es para esta app y este mapa.
      if (c.bases.length == 2 &&
          c.bases[0].tamano == datos.tamano &&
          c.bases[1].tamano == File(rutaMapa).lengthSync()) {
        resultado = c.resultado;
      }
    } on ParcheFallido {
      resultado = null;
    } finally {
      a.closeSync();
    }
  }
  return AppParaPasar(
    instalada: datos.tamano,
    conMapa: resultado,
    parche: parche.path,
    mapa: rutaMapa,
    carpeta: datos.carpeta,
    apk: datos.apk,
  );
}, retry: (_, _) => null);

/// «Pasar la app»: por Bluetooth, WhatsApp, Quick Share o lo que haya. No gasta internet salvo que se elija una app que lo use.
class PasarAppPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  static void abrir(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const PasarAppPantalla()))
      .ignore();

  @override
  ConsumerState<PasarAppPantalla> createState() => _PasarAppPantallaState();
}

class _PasarAppPantallaState extends ConsumerState<PasarAppPantalla> {
  bool _armando = false;
  String? _error;

  Future<void> _pasar(ApkParaPasar cual) async {
    var bien = false;
    try {
      bien = await ref.read(telefonoActualizarProvider).pasar(cual);
    } on Exception {
      bien = false;
    }
    if (mounted) {
      setState(
        () => _error = bien ? null : 'No se pudo abrir el menú de compartir.',
      );
    }
  }

  Future<void> _armarYPasar(AppParaPasar a) async {
    setState(() {
      _armando = true;
      _error = null;
    });
    String? error;
    try {
      final resultado = a.conMapa!;
      final carpeta = CarpetaActualizar(a.carpeta!);
      final hecha = carpeta.archivo(TelefonoActualizar.apkConMapa);
      if (!hecha.existsSync() || hecha.lengthSync() != resultado.tamano) {
        final libre =
            (await ref.read(telefonoActualizarProvider).datos())?.libre ?? 0;
        final falta = resultado.tamano + ArchivoMapa.margen - libre;
        if (falta > 0) {
          error =
              'No cabe. Libera unos ${pesoTexto(falta)} o pásala sin el mapa.';
        } else {
          await ref.read(armarProvider)(
            parche: a.parche!,
            bases: [a.apk!, a.mapa!],
            destino: hecha.path,
            esperado: resultado,
          );
        }
      }
    } on Exception catch (e) {
      debugPrint('No se pudo armar la app con mapa: $e');
      error = 'No se pudo preparar con el mapa. Puedes pasarla sin él.';
    }
    if (!mounted) return;
    setState(() {
      _armando = false;
      _error = error;
    });
    if (error == null) await _pasar(ApkParaPasar.conMapa);
  }

  @override
  Widget build(BuildContext context) {
    final a = ref.watch(appParaPasarProvider).value;
    final peso = a?.instalada;
    final conMapa = a?.conMapa;
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: 'Pasar la app',
        accion: BotonAyuda(guia: guiaPasarApp, vidrio: false),
      ),
      cuerpo: [
        const MensajeCentrado(
          icono: Icons.share,
          tono: Tono.primario,
          titulo: 'Pásala a otro teléfono',
          claveTitulo: Key('titulo-pasar'),
          detalle: 'Por Bluetooth o Quick Share no gasta internet. En el otro teléfono hay que abrir lo recibido y aceptar que se instale.',
        ),
        if (a != null)
          Nota(
            key: const Key('nota-pasar'),
            texto: peso == null
                ? 'Esta copia vino de Google Play y no se puede pasar: que la instale desde allí.'
                : a.instaladaConMapa
                ? 'Va completa, con el mapa de Cuba: ${pesoTexto(peso)}.'
                : conMapa != null
                ? 'Con el mapa de Cuba pesa ${pesoTexto(conMapa.tamano)}. Sin él, ${pesoTexto(peso)}, pero el otro teléfono se queda sin mapa.'
                : 'Va sin el mapa de Cuba: ${pesoTexto(peso)}. El otro teléfono tendrá la lista y las distancias, pero no el mapa.',
            icono: Icons.info,
            tono: TonoNota.aviso,
          ),
        if (_error case final error?) ...[
          const SizedBox(height: Medidas.sm),
          Nota(
            key: const Key('error-pasar'),
            texto: error,
            icono: Icons.error,
            tono: TonoNota.error,
          ),
        ],
      ],
      pie: [
        if (conMapa != null) ...[
          Boton(
            key: const Key('pasar-con-mapa'),
            texto: _armando ? 'Preparando…' : 'Pasarla con el mapa',
            icono: Icons.share,
            cargando: _armando,
            alPulsar: () => _armarYPasar(a!),
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (peso != null)
          Boton(
            key: const Key('pasar-instalada'),
            texto: a!.instaladaConMapa
                ? 'Elegir cómo pasarla'
                : 'Pasarla sin el mapa',
            icono: conMapa == null ? Icons.share : null,
            tipo: conMapa == null ? TipoBoton.primario : TipoBoton.tonal,
            alPulsar: _armando ? null : () => _pasar(ApkParaPasar.instalada),
          ),
      ],
    );
  }
}

/// En el perfil.
class FilaPasarApp extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => FilaAccion(
    key: const Key('boton-pasar-app'),
    icono: Icons.share,
    titulo: 'Pasar la app a otro teléfono',
    detalle: 'Sin gastar internet',
    alPulsar: () => PasarAppPantalla.abrir(context),
  );
}
