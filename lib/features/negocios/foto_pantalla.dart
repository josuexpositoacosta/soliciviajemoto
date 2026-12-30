import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// La foto de un negocio. Se baja al abrirla, nunca antes.
class FotoPantalla extends ConsumerStatefulWidget {
  const new({
    required this.nombre,
    required this.negocio,
    this.foto,
    this.bytes,
    super.key,
  }) : assert(foto != null || bytes != null);

  final String nombre;
  final String negocio;

  /// Cuál es en el servidor.
  final String? foto;

  /// La que todavía está solo en este teléfono.
  final Uint8List? bytes;

  static void abrir(
    BuildContext context, {
    required String nombre,
    required String negocio,
    String? foto,
    Uint8List? bytes,
  }) => Navigator.of(context)
      .push<void>(
        MaterialPageRoute(
          builder: (_) => FotoPantalla(
            nombre: nombre,
            negocio: negocio,
            foto: foto,
            bytes: bytes,
          ),
        ),
      )
      .ignore();

  @override
  ConsumerState<FotoPantalla> createState() => _FotoPantallaState();
}

class _FotoPantallaState extends ConsumerState<FotoPantalla> {
  late Uint8List? _bytes = widget.bytes;
  String? _fallo;
  bool _yaNoEsta = false;

  @override
  void initState() {
    super.initState();
    if (_bytes == null) unawaited(_traer());
  }

  Future<void> _traer() async {
    await null;
    if (!mounted) return;
    setState(() => _fallo = null);
    Uint8List? bytes;
    String? fallo;
    try {
      bytes = await ref
          .read(negociosRepositorioProvider)
          .foto(widget.negocio, widget.foto!);
    } on Exception catch (e) {
      if (!mounted) return;
      _yaNoEsta = e is PostgrestException && e.code == 'PT404';
      fallo =
          ref.read(funcionesProvider.notifier).siSeApago(e) ??
          (_yaNoEsta
              ? 'Esta foto ya no está.'
              : sinRedPara(e)
              ? 'Sin internet no se puede traer la foto.'
              : 'No se pudo traer la foto.');
    }
    if (!mounted) return;
    setState(() {
      _bytes = bytes;
      _fallo = fallo;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return PantallaConPie(
      cabecera: Cabecera(titulo: widget.nombre),
      cuerpo: [
        if (bytes != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
            child: Image.memory(
              bytes,
              key: const Key('foto-del-negocio'),
              width: double.infinity,
              fit: BoxFit.contain,
              semanticLabel: 'Foto de ${widget.nombre}',
              errorBuilder: (_, _, _) => const MensajeCentrado(
                icono: Icons.broken_image,
                titulo: 'Esta foto no se puede ver.',
              ),
            ),
          )
        else if (_fallo case final fallo?)
          MensajeCentrado(
            key: const Key('fallo-foto'),
            icono: Icons.image_not_supported,
            titulo: fallo,
          )
        else
          const Padding(
            padding: EdgeInsets.all(Medidas.xl),
            child: Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Trayendo la foto',
              ),
            ),
          ),
      ],
      pie: [
        if (_fallo != null && !_yaNoEsta)
          Boton(
            key: const Key('reintentar-foto'),
            texto: 'Reintentar',
            icono: Icons.refresh,
            alPulsar: _traer,
          ),
      ],
    );
  }
}

enum OpcionFoto { ver, otra, quitar }

/// Qué hacer con la que ya está puesta; null si la cierra. [quitar], cómo se dice según lo que quede.
Future<OpcionFoto?> elegirOpcionFoto(
  BuildContext context, {
  required String quitar,
  String? detalleQuitar,
}) => showModalBottomSheet<OpcionFoto>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) {
    Widget fila(
      OpcionFoto que,
      IconData icono,
      String titulo, {
      String? detalle,
      Tono tono = Tono.neutro,
    }) => FilaAccion(
      key: Key('foto-${que.name}'),
      icono: icono,
      tono: tono,
      titulo: titulo,
      detalle: detalle,
      suelta: true,
      flecha: false,
      alPulsar: () => Navigator.of(context).pop(que),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Medidas.m, 0, Medidas.m, Medidas.m),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'La foto de tu negocio',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: Medidas.s),
          fila(OpcionFoto.ver, Icons.visibility, 'Ver la foto'),
          fila(OpcionFoto.otra, Icons.add_a_photo, 'Elegir otra'),
          fila(
            OpcionFoto.quitar,
            Icons.delete,
            quitar,
            detalle: detalleQuitar,
          ),
        ],
      ),
    );
  },
);
