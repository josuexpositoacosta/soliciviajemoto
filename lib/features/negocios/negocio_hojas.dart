/// Las hojas de «Poner mi negocio»: el horario y algo que vende o hace.
library;

import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

Future<T?> _hoja<T>(BuildContext context, Widget hoja) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => hoja,
    );

/// El calendario, con los días de Cuba.
Future<DateTime?> elegirDia(
  BuildContext context, {
  required String titulo,
  required DateTime hoy,
  required DateTime desde,
  required DateTime hasta,
  required DateTime puesto,
}) async {
  final dia = await showDatePicker(
    context: context,
    currentDate: enCuba(hoy).fecha,
    initialDate: enCuba(puesto).fecha,
    firstDate: enCuba(desde).fecha,
    lastDate: enCuba(hasta).fecha,
    helpText: titulo,
  );
  // Contesta un día en la zona del teléfono: solo valen el año, el mes y el día.
  return dia == null ? null : diaDeCuba('$dia');
}

/// El cuerpo de las dos: se desplaza entero y deja sitio al teclado.
class _Cuerpo extends StatelessWidget {
  const new({required this.titulo, required this.hijos});

  final String titulo;
  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      Medidas.m,
      0,
      Medidas.m,
      Medidas.m + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Medidas.sm,
      children: [
        Semantics(
          header: true,
          child: Text(titulo, style: Theme.of(context).textTheme.titleLarge),
        ),
        ...hijos,
      ],
    ),
  );
}

/// Qué días y a qué horas abre. Con horas distintas según el día, se añade otro tramo.
class HorarioHoja extends StatefulWidget {
  const new(this.horario, {super.key});

  final Horario horario;

  /// Vacío si dice que no tiene; null si la cierra sin guardar.
  static Future<Horario?> abrir(BuildContext context, Horario horario) =>
      _hoja(context, HorarioHoja(horario));

  @override
  State<HorarioHoja> createState() => _HorarioHojaState();
}

class _HorarioHojaState extends State<HorarioHoja> {
  static const _todoElDia = 24 * 60;

  /// Los que admite el servidor.
  static const _maximo = 14;
  static const _dias = [
    ('L', 'Lunes'),
    ('M', 'Martes'),
    ('X', 'Miércoles'),
    ('J', 'Jueves'),
    ('V', 'Viernes'),
    ('S', 'Sábado'),
    ('D', 'Domingo'),
  ];

  late final List<Tramo> _tramos = widget.horario.vacio
      ? [
          (dias: [1, 2, 3, 4, 5, 6], de: 8 * 60, a: 18 * 60),
        ]
      : [...widget.horario.tramos];
  String? _error;

  void _poner(int i, Tramo t) => setState(() {
    _tramos[i] = t;
    _error = null;
  });

  Future<void> _elegirHora(int i, {required bool abre}) async {
    final t = _tramos[i];
    final min = abre ? t.de : t.a;
    final elegida = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: min ~/ 60 % 24, minute: min % 60),
      helpText: abre ? '¿A qué hora abres?' : '¿A qué hora cierras?',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
      hourLabelText: 'Hora',
      minuteLabelText: 'Minutos',
      errorInvalidText: 'Escribe una hora correcta',
    );
    if (elegida == null || !mounted) return;
    final m = elegida.hour * 60 + elegida.minute;
    _poner(i, (dias: t.dias, de: abre ? m : t.de, a: abre ? t.a : m));
  }

  void _listo() {
    if (_tramos.any((t) => t.dias.isEmpty)) {
      return setState(() => _error = 'Marca al menos un día en cada horario.');
    }
    if (_tramos.any((t) => t.de == t.a)) {
      return setState(
        () => _error = 'La hora de abrir y la de cerrar no pueden ser la misma.',
      );
    }
    Navigator.of(context).pop(Horario(_tramos));
  }

  Widget _tramo(int i, Tramo t) {
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final siempre = t.de == 0 && t.a == _todoElDia;
    String hora(int min) => Horario.hora(min, de24: de24);
    return Tarjeta(
      key: Key('tramo-$i'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Medidas.sm,
        children: [
          Wrap(
            spacing: Medidas.s,
            runSpacing: Medidas.s,
            children: [
              for (final (d, (letra, nombre)) in _dias.indexed)
                ChipOpcion(
                  key: Key('dia-$i-${d + 1}'),
                  texto: letra,
                  descripcion: nombre,
                  seleccionado: t.dias.contains(d + 1),
                  alPulsar: () => _poner(i, (
                    dias: t.dias.contains(d + 1)
                        ? [...t.dias.where((v) => v != d + 1)]
                        : ([...t.dias, d + 1]..sort()),
                    de: t.de,
                    a: t.a,
                  )),
                ),
            ],
          ),
          FilaInterruptor(
            key: Key('todo-el-dia-$i'),
            titulo: 'Todo el día',
            detalle: siempre ? 'Las 24 horas' : 'Con hora de abrir y cerrar',
            valor: siempre,
            relleno: EdgeInsets.zero,
            alCambiar: (v) => _poner(i, (
              dias: t.dias,
              de: v ? 0 : 8 * 60,
              a: v ? _todoElDia : 18 * 60,
            )),
          ),
          if (!siempre) ...[
            Boton(
              key: Key('abre-$i'),
              texto: 'Abre: ${hora(t.de)}',
              icono: Icons.schedule,
              tipo: TipoBoton.tonal,
              alto: Medidas.altoToque,
              alPulsar: () => _elegirHora(i, abre: true),
            ),
            Boton(
              key: Key('cierra-$i'),
              texto:
                  'Cierra: ${hora(t.a)}${t.a < t.de ? ' del otro día' : ''}',
              icono: Icons.schedule,
              tipo: TipoBoton.tonal,
              alto: Medidas.altoToque,
              alPulsar: () => _elegirHora(i, abre: false),
            ),
          ],
          if (_tramos.length > 1)
            EnlaceAccion(
              key: Key('quitar-tramo-$i'),
              texto: 'Quitar este horario',
              icono: Icons.delete,
              peligro: true,
              alPulsar: () => setState(() {
                _tramos.removeAt(i);
                _error = null;
              }),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _Cuerpo(
    titulo: '¿Cuándo abres?',
    hijos: [
      for (final (i, t) in _tramos.indexed) _tramo(i, t),
      if (_tramos.length < _maximo)
        EnlaceAccion(
          key: const Key('otro-tramo'),
          texto: 'Otros días u otras horas',
          icono: Icons.add,
          alPulsar: () => setState(
            () => _tramos.add((
              dias: [
                for (var d = 1; d <= 7; d++)
                  if (!_tramos.any((t) => t.dias.contains(d))) d,
              ],
              de: 8 * 60,
              a: 12 * 60,
            )),
          ),
        ),
      if (_error case final error?)
        Nota(
          key: const Key('error-horario'),
          texto: error,
          icono: Icons.error,
          tono: TonoNota.error,
        ),
      Boton(
        key: const Key('listo-horario'),
        texto: 'Listo',
        icono: Icons.check,
        alPulsar: _listo,
      ),
      EnlaceAccion(
        key: const Key('sin-horario'),
        texto: 'No tengo horario fijo',
        icono: Icons.event_busy,
        alPulsar: () => Navigator.of(context).pop(const Horario([])),
      ),
    ],
  );
}

/// Algo que vende o hace, con su precio. La unidad, la sección y «Hay» van en su lista (8F11).
class ArticuloHoja extends StatefulWidget {
  const new(this.articulo, {required this.nuevo, super.key});

  final Map<String, dynamic> articulo;
  final bool nuevo;

  /// null si la cierra sin guardar; con `articulo` null, lo quita.
  static Future<({Map<String, dynamic>? articulo})?> abrir(
    BuildContext context,
    Map<String, dynamic> articulo, {
    required bool nuevo,
  }) => _hoja(context, ArticuloHoja(articulo, nuevo: nuevo));

  @override
  State<ArticuloHoja> createState() => _ArticuloHojaState();
}

class _ArticuloHojaState extends State<ArticuloHoja> {
  late final _nombre = TextEditingController(
    text: widget.articulo['nombre'] as String?,
  );
  late final _precio = TextEditingController(
    text: widget.articulo['precio']?.toString(),
  );
  late String _clase = widget.articulo['clase'] as String;
  bool _intentado = false;

  static final _vale = RegExp(r'^[1-9]\d{0,6}$');

  @override
  void dispose() {
    _nombre.dispose();
    _precio.dispose();
    super.dispose();
  }

  String get _suNombre => _nombre.text.replaceAll(RegExp(r'\s+'), ' ').trim();
  String get _suPrecio => _precio.text.replaceAll(RegExp(r'\s'), '');

  String? get _malNombre {
    final letras = _suNombre.runes.length;
    return letras < 2
        ? 'Escribe qué es.'
        : letras > 60
        ? 'Como mucho 60 letras: sobran ${letras - 60}.'
        : null;
  }

  String? get _malPrecio => _suPrecio.isEmpty || _vale.hasMatch(_suPrecio)
      ? null
      : 'Solo el número, sin puntos ni centavos.';

  void _listo() {
    setState(() => _intentado = true);
    if (_malNombre != null || _malPrecio != null) return;
    Navigator.of(context).pop((
      articulo: <String, dynamic>{
        'id': widget.articulo['id'],
        'nombre': _suNombre,
        'precio': int.tryParse(_suPrecio),
        'clase': _clase,
      },
    ));
  }

  @override
  Widget build(BuildContext context) => _Cuerpo(
    titulo: widget.nuevo ? 'Añadir algo' : 'Cambiar',
    hijos: [
      Segmentado<String>(
        key: const Key('clase-articulo'),
        valor: _clase,
        opciones: const [
          (valor: 'producto', texto: 'Se vende', icono: Icons.sell),
          (valor: 'servicio', texto: 'Se hace', icono: Icons.build),
        ],
        alCambiar: (v) => setState(() => _clase = v),
      ),
      Campo(
        claveCampo: const Key('nombre-articulo'),
        etiqueta: 'Qué es',
        controlador: _nombre,
        pista: _clase == 'servicio' ? 'Coger un ponche' : 'Aceite de girasol',
        mayusculas: TextCapitalization.sentences,
        accion: TextInputAction.next,
        error: _intentado ? _malNombre : null,
        alCambiar: (_) => setState(() {}),
      ),
      Campo(
        claveCampo: const Key('precio-articulo'),
        etiqueta: 'Precio en CUP (opcional)',
        controlador: _precio,
        teclado: TextInputType.number,
        error: _intentado ? _malPrecio : null,
        alCambiar: (_) => setState(() {}),
      ),
      const Nota(
        texto: 'Se dirá de qué día es el precio. Nadie paga en la app: te pagan a ti.',
        icono: Icons.info,
      ),
      Boton(
        key: const Key('guardar-articulo'),
        texto: widget.nuevo ? 'Añadir' : 'Guardar',
        icono: Icons.check,
        alPulsar: _listo,
      ),
      if (!widget.nuevo)
        EnlaceAccion(
          key: const Key('quitar-articulo'),
          texto: 'Quitar',
          icono: Icons.delete,
          peligro: true,
          alPulsar: () => Navigator.of(context).pop((articulo: null)),
        ),
    ],
  );
}
