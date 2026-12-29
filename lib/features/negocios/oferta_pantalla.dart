import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/negocios/mi_negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart'
    show fechaLargaTexto;
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart'
    show nuevoIdProvider;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// La oferta como la ve la gente: en la ficha y al escribirla.
class NotaOferta extends ConsumerWidget {
  const new({required this.texto, required this.hasta, super.key});

  final String texto;
  final DateTime hasta;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Nota(
    texto:
        'Oferta hasta el ${fechaLargaTexto(hasta, ref.read(relojProvider)())}: $texto',
    icono: Icons.local_offer,
    tono: TonoNota.aviso,
  );
}

/// NE4 · «Poner una oferta», cambiarla o quitarla. No pasa por revisión.
class OfertaPantalla extends ConsumerStatefulWidget {
  const new({required this.negocio, super.key, this.oferta});

  final String negocio;

  /// La que se cambia. null: una nueva.
  final Oferta? oferta;

  @override
  ConsumerState<OfertaPantalla> createState() => _OfertaPantallaState();
}

class _OfertaPantallaState extends ConsumerState<OfertaPantalla> {
  static const _minimo = 3;
  static const _maximo = 100;

  late final _texto = TextEditingController(text: widget.oferta?.texto);

  /// El mismo en cada intento: repetirlo no pone dos.
  late final String _id = widget.oferta?.id ?? ref.read(nuevoIdProvider)();
  late DateTime _hasta;
  bool _intentado = false;
  bool _publicando = false;
  bool _quitando = false;
  String? _error;

  DateTime get _hoy {
    final a = ref.read(relojProvider)();
    return DateTime(a.year, a.month, a.day);
  }

  DateTime get _ultimo {
    final hoy = _hoy;
    return DateTime(
      hoy.year,
      hoy.month,
      hoy.day + ref.read(listasNegociosProvider).diasOferta,
    );
  }

  @override
  void initState() {
    super.initState();
    final hoy = _hoy;
    final semana = DateTime(hoy.year, hoy.month, hoy.day + 7);
    final propuesta = widget.oferta?.hasta ?? semana;
    _hasta = propuesta.isAfter(_ultimo) ? _ultimo : propuesta;
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  String get _escrito => _texto.text.replaceAll(RegExp(r'\s+'), ' ').trim();

  String? get _malTexto {
    final letras = _escrito.runes.length;
    return letras < _minimo
        ? 'Escribe qué ofreces.'
        : letras > _maximo
        ? 'Como mucho $_maximo letras: sobran ${letras - _maximo}.'
        : null;
  }

  Future<void> _elegirDia() async {
    FocusScope.of(context).unfocus();
    final dia = await showDatePicker(
      context: context,
      initialDate: _hasta.isBefore(_hoy) ? _hoy : _hasta,
      firstDate: _hoy,
      lastDate: _ultimo,
      helpText: 'El último día de la oferta',
    );
    if (dia != null && mounted) setState(() => _hasta = dia);
  }

  Future<void> _publicar() async {
    setState(() {
      _intentado = true;
      _error = null;
    });
    if (_malTexto != null) return;
    setState(() => _publicando = true);
    await _acabar(
      ref.read(misNegociosProvider.notifier).ponerOferta(
        widget.negocio,
        oferta: _id,
        texto: _escrito,
        hasta: _hasta,
      ),
      'No se publicó.',
    );
  }

  Future<void> _quitar() async {
    final si = await confirmar(
      context,
      titulo: '¿Quitar la oferta?',
      detalle: 'La gente deja de verla ahora mismo.',
      si: 'Sí, quitarla',
      no: 'No, dejarla',
      icono: Icons.delete,
    );
    if (!si || !mounted) return;
    setState(() {
      _quitando = true;
      _error = null;
    });
    await _acabar(
      ref.read(misNegociosProvider.notifier).quitarOferta(widget.negocio, _id),
      'No se quitó.',
    );
  }

  Future<void> _acabar(Future<void> accion, String siNo) async {
    try {
      await accion;
      if (mounted) Navigator.of(context).pop();
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _publicando = _quitando = false;
        _error =
            '$siNo ${falloNegocio(ref.read(funcionesProvider.notifier), e)}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final caben = ref.watch(listasNegociosProvider.select((l) => l.ofertas));
    final ocupado = _publicando || _quitando;
    final nueva = widget.oferta == null;
    return PantallaConPie(
      cabecera: Cabecera(
        titulo: nueva ? 'Poner una oferta' : 'Cambiar la oferta',
        accion: const BotonAyuda(guia: guiaOferta, vidrio: false),
      ),
      enBarra: true,
      cuerpo: [
        Campo(
          claveCampo: const Key('texto-oferta'),
          etiqueta: '¿Qué ofreces?',
          controlador: _texto,
          icono: Icons.local_offer,
          pista: 'Cambio de aceite a 1 200 CUP',
          mayusculas: TextCapitalization.sentences,
          lineas: 3,
          error: _intentado ? _malTexto : null,
          alCambiar: (_) => setState(() {}),
        ),
        const SizedBox(height: Medidas.sm),
        ListaFilas(
          filas: [
            FilaAccion(
              key: const Key('dia-oferta'),
              icono: Icons.event,
              titulo: '¿Hasta qué día?',
              detalle: fechaLargaTexto(_hasta, _hoy),
              alPulsar: _elegirDia,
            ),
          ],
        ),
        if (_escrito.isNotEmpty) ...[
          const SizedBox(height: Medidas.sm),
          const EtiquetaGrupo('Así se verá'),
          const SizedBox(height: Medidas.s),
          NotaOferta(
            key: const Key('asi-se-vera'),
            texto: _escrito,
            hasta: _hasta,
          ),
        ],
        const SizedBox(height: Medidas.sm),
        Nota(
          texto:
              '${caben == 1 ? 'Solo una a la vez. ' : ''}Se quita sola al acabar ese día.',
          icono: Icons.info,
        ),
        if (_error case final error?) ...[
          const SizedBox(height: Medidas.sm),
          Nota(
            key: const Key('error-oferta'),
            texto: error,
            icono: Icons.error,
            tono: TonoNota.error,
          ),
        ],
        if (!nueva) ...[
          const SizedBox(height: Medidas.sm),
          EnlaceAccion(
            key: const Key('quitar-oferta'),
            texto: _quitando ? 'Quitando…' : 'Quitar la oferta',
            icono: Icons.delete,
            peligro: true,
            alPulsar: ocupado ? null : _quitar,
          ),
        ],
      ],
      pie: [
        Boton(
          key: const Key('publicar-oferta'),
          texto: nueva ? 'Publicar la oferta' : 'Guardar la oferta',
          icono: Icons.local_offer,
          cargando: _publicando,
          alPulsar: _quitando ? null : _publicar,
        ),
      ],
    );
  }
}
