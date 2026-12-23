import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/conductores/numeros_ficha.dart';
import 'package:soliciviajemoto/features/conductores/visibilidad.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart' show Nota;
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Colores rápidos del transporte; «Otro» abre un campo.
const _colores = [
  ('Rojo', Color(0xFFDC2626)),
  ('Negro', Color(0xFF111111)),
  ('Azul', Color(0xFF2563EB)),
  ('Blanco', Color(0xFFF5F5F5)),
  ('Gris', Color(0xFF9CA3AF)),
];
const _otro = 'Otro';

/// Validaciones (las mismas reglas que comprueba el servidor).
abstract final class Validar {
  static final _telefono = RegExp(r'^\+?[0-9 ]{6,20}$');

  static String? telefono(String v) {
    final t = v.trim();
    if (t.isEmpty) return 'Escribe tu teléfono: lo verán tus clientes.';
    if (!_telefono.hasMatch(t)) {
      return 'Solo números, espacios y «+» delante (de 6 a 20).';
    }
    return null;
  }

  static String? marca(String v, [TipoTransporte? tipo]) => v.trim().length < 2
      ? tipo?.chapaObligatoria ?? true
            ? 'Escribe la marca y el modelo.'
            : 'Escribe cómo lo reconocerá el cliente.'
      : v.trim().length > 40
      ? 'Como mucho 40 letras.'
      : null;

  /// Sin tipo elegido se exige; en bicitaxi y otro puede quedar vacía.
  static String? chapa(String v, [TipoTransporte? tipo]) =>
      v.trim().isEmpty && !(tipo?.chapaObligatoria ?? true)
      ? null
      : v.trim().length < 3
      ? 'La chapa tiene al menos 3 caracteres.'
      : v.trim().length > 15
      ? 'Como mucho 15 caracteres.'
      : null;

  static String? color(String v) => v.trim().length < 2
      ? 'Escribe el color.'
      : v.trim().length > 20
      ? 'Como mucho 20 letras.'
      : null;

  static String? plazas(String v) {
    final n = int.tryParse(v.trim());
    return n == null || n < 1 || n > 60
        ? 'Escribe cuántos pasajeros llevas (de 1 a 60).'
        : null;
  }
}

/// P03 · Tu transporte y tu teléfono (solo conductores). También se abre desde el perfil, para pasar a conductor o
/// corregir los datos.
class TransportePantalla extends ConsumerStatefulWidget {
  const new({super.key, this.enAlta = true});

  final bool enAlta;

  @override
  ConsumerState<TransportePantalla> createState() => _TransportePantallaState();
}

class _TransportePantallaState extends ConsumerState<TransportePantalla> {
  final _telefono = TextEditingController();
  final _marca = TextEditingController();
  final _chapa = TextEditingController();
  final _plazas = TextEditingController();
  final _otroColor = TextEditingController();
  TipoTransporte? _tipo;
  String? _color;
  bool _acepto = false;
  bool _intentado = false;
  bool _guardando = false;
  String? _error;

  final GlobalKey<State<StatefulWidget>> _enTipo = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _enTelefono = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _enMarca = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _enChapa = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _enPlazas = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _enColor = GlobalKey();

  @override
  void initState() {
    super.initState();
    unawaited(_rellenar());
  }

  /// Si ya era conductor (corrige sus datos), se rellena con lo guardado.
  Future<void> _rellenar() async {
    final perfil = ref.read(perfilProvider).value;
    if (perfil?.telefono != null) _telefono.text = perfil!.telefono!;
    try {
      final v = await ref.read(perfilProvider.notifier).vehiculo();
      if (v == null || !mounted) return;
      setState(() {
        _tipo = v.tipo;
        _plazas.text = '${v.plazas}';
        _marca.text = v.marca;
        _chapa.text = v.chapa ?? '';
        if (_colores.any((c) => c.$1 == v.color)) {
          _color = v.color;
        } else {
          _color = _otro;
          _otroColor.text = v.color;
        }
        _acepto = perfil?.telefonoVisible ?? false;
      });
    } on Exception {
      // Sin red: el formulario empieza vacío.
    }
  }

  @override
  void dispose() {
    _telefono.dispose();
    _marca.dispose();
    _chapa.dispose();
    _plazas.dispose();
    _otroColor.dispose();
    super.dispose();
  }

  String get _colorElegido =>
      _color == _otro ? _otroColor.text.trim() : _color ?? '';

  String? get _errorColor =>
      _color == null ? 'Elige el color.' : Validar.color(_colorElegido);

  /// Al cambiar de tipo se proponen sus plazas, salvo que el conductor haya escrito las suyas.
  void _elegirTipo(TipoTransporte tipo) => setState(() {
    final escritas = _plazas.text.trim();
    if (escritas.isEmpty || escritas == '${_tipo?.plazas}') {
      _plazas.text = '${tipo.plazas}';
    }
    _tipo = tipo;
  });

  /// El primer campo con un error, de arriba abajo; null si están todos bien.
  GlobalKey? get _primerError => _tipo == null
      ? _enTipo
      : Validar.telefono(_telefono.text) != null
      ? _enTelefono
      : Validar.marca(_marca.text, _tipo) != null
      ? _enMarca
      : Validar.chapa(_chapa.text, _tipo) != null
      ? _enChapa
      : Validar.plazas(_plazas.text) != null
      ? _enPlazas
      : _errorColor != null
      ? _enColor
      : null;

  /// Lleva la pantalla hasta [campo], con su mensaje ya pintado.
  void _ensenar(GlobalKey campo) {
    FocusScope.of(context).unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final donde = campo.currentContext;
      if (donde == null || !donde.mounted) return;
      Scrollable.ensureVisible(
        donde,
        alignment: 0.05,
        duration: const Duration(milliseconds: 250),
      ).ignore();
    });
  }

  Future<void> _continuar() async {
    setState(() {
      _intentado = true;
      _error = null;
    });
    // Lo que falta se dice junto a cada campo (y bajo la casilla), sin
    // avisos flotantes que taparían la casilla y el botón del pie.
    final tipo = _tipo;
    final malo = _primerError;
    if (malo != null) _ensenar(malo);
    if (malo != null || tipo == null || !_acepto) return;
    final chapa = _chapa.text.trim().toUpperCase();
    setState(() => _guardando = true);
    try {
      await ref
          .read(perfilProvider.notifier)
          .completar(
            rol: Rol.conductor,
            telefono: _telefono.text.trim(),
            telefonoVisible: _acepto,
            vehiculo: Vehiculo(
              tipo: tipo,
              marca: _marca.text.trim(),
              chapa: chapa.isEmpty ? null : chapa,
              color: _colorElegido,
              plazas: int.parse(_plazas.text.trim()),
            ),
          );
      // En el alta el router sigue solo al quedar el registro completo.
      if (!widget.enAlta && mounted) context.pop();
    } on RegistroFallido catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final usuario = ref.watch(usuarioProvider).value;
    final perfil = ref.watch(perfilProvider).value;
    final tipo = _tipo;
    // Sin tipo elegido, los campos se presentan como los de un transporte con chapa.
    final conChapa = tipo?.chapaObligatoria ?? true;
    String? error(String? Function(String) regla, TextEditingController c) =>
        _intentado ? regla(c.text) : null;
    final marca = _marca.text.trim();
    // Las reglas de su ficha: sin ella, o si no los enseña, sus números solo los ve quien viaja con él.
    final permisos = perfil?.rol == Rol.conductor
        ? ref.watch(visibilidadProvider.select((v) => v.permisos))
        : null;
    final conFicha = permisos?.ficha ?? false;
    String? ensenado(TextEditingController c, {required bool si}) {
      final texto = c.text.trim();
      return conFicha && si && texto.isNotEmpty ? texto : null;
    }

    final chapa = ensenado(_chapa, si: permisos?.chapa ?? false)?.toUpperCase();
    final telefono = ensenado(
      _telefono,
      si: _acepto && (permisos?.telefono ?? false),
    );
    final faltaChapa =
        chapa == null && (conChapa || _chapa.text.trim().isNotEmpty);
    final alElegirle = switch ((faltaChapa, telefono == null)) {
      (true, true) => 'Tu chapa y tu teléfono los',
      (true, false) => 'Tu chapa la',
      (false, true) => 'Tu teléfono lo',
      (false, false) => null,
    };

    return PantallaConPie(
      cabecera: Cabecera(
        titulo: widget.enAlta ? 'Paso 2 de 3' : 'Datos de conductor',
      ),
      cuerpo: [
        Semantics(
          header: true,
          child: Text(
            'Tu transporte y tu teléfono',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: Medidas.m),
        Tarjeta(
          color: p.primarioSuave,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Así te verán los clientes',
                style: TextStyle(
                  fontSize: Letra.mini,
                  fontWeight: FontWeight.w600,
                  color: p.primarioTexto,
                ),
              ),
              const SizedBox(height: Medidas.s),
              DatosConductor(
                key: const Key('resumen-transporte'),
                nombre: perfil?.nombre ?? usuario?.nombre ?? '',
                tipo: tipo,
                marca: marca.isEmpty ? null : marca,
                color: _colorElegido.isEmpty ? null : _colorElegido,
              ),
              if (chapa != null || telefono != null) ...[
                const SizedBox(height: Medidas.sm),
                NumerosVista(telefono: telefono, chapa: chapa, soloVer: true),
              ],
              if (alElegirle != null) ...[
                const SizedBox(height: Medidas.s),
                Text(
                  '$alElegirle ve quien viaja contigo.',
                  key: const Key('numeros-al-elegirte'),
                  style: TextStyle(fontSize: Letra.mini, color: p.tenue),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: Medidas.m),
        Text(
          key: _enTipo,
          'Tipo de transporte',
          style: TextStyle(
            fontSize: Letra.pequeno,
            fontWeight: FontWeight.w600,
            color: p.tenue,
          ),
        ),
        // El aviso va antes de las opciones: debajo de tantas podría quedar tapado por el pie.
        if (_intentado && tipo == null) ...[
          const SizedBox(height: Medidas.xs),
          Text(
            'Elige tu tipo de transporte.',
            style: TextStyle(fontSize: Letra.mini, color: p.peligro),
          ),
        ],
        const SizedBox(height: Medidas.s),
        Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.s,
          children: [
            for (final t in TipoTransporte.values)
              ChipOpcion(
                key: Key('tipo-${t.name}'),
                texto: t.nombre,
                icono: t.icono,
                seleccionado: tipo == t,
                alPulsar: () => _elegirTipo(t),
              ),
          ],
        ),
        const SizedBox(height: Medidas.m),
        Campo(
          key: _enTelefono,
          claveCampo: const Key('campo-telefono'),
          etiqueta: 'Teléfono',
          controlador: _telefono,
          icono: Icons.call,
          pista: '+53 5 123 4567',
          teclado: TextInputType.phone,
          error: error(Validar.telefono, _telefono),
          alCambiar: (_) => setState(() {}),
        ),
        const SizedBox(height: Medidas.m),
        Campo(
          key: _enMarca,
          claveCampo: const Key('campo-marca'),
          etiqueta: conChapa ? 'Marca y modelo' : 'Cómo reconocerlo',
          controlador: _marca,
          icono: tipo?.icono ?? Icons.commute,
          pista: conChapa ? 'Suzuki GN 125' : 'Techo azul de rayas',
          mayusculas: TextCapitalization.words,
          error: error((v) => Validar.marca(v, tipo), _marca),
          alCambiar: (_) => setState(() {}),
        ),
        const SizedBox(height: Medidas.m),
        Campo(
          key: _enChapa,
          claveCampo: const Key('campo-chapa'),
          etiqueta: conChapa ? 'Chapa' : 'Chapa (opcional)',
          controlador: _chapa,
          icono: Icons.badge,
          pista: 'P123456',
          mayusculas: TextCapitalization.characters,
          error: error((v) => Validar.chapa(v, tipo), _chapa),
          alCambiar: (_) => setState(() {}),
        ),
        const SizedBox(height: Medidas.m),
        Campo(
          key: _enPlazas,
          claveCampo: const Key('campo-plazas'),
          etiqueta: 'Pasajeros que puedes llevar',
          controlador: _plazas,
          icono: Icons.group,
          pista: '1',
          teclado: TextInputType.number,
          error: error(Validar.plazas, _plazas),
          alCambiar: (_) => setState(() {}),
        ),
        const SizedBox(height: Medidas.m),
        Text(
          key: _enColor,
          'Color',
          style: TextStyle(
            fontSize: Letra.pequeno,
            fontWeight: FontWeight.w600,
            color: p.tenue,
          ),
        ),
        if (_intentado && _color == null) ...[
          const SizedBox(height: Medidas.xs),
          Text(
            'Elige el color.',
            style: TextStyle(fontSize: Letra.mini, color: p.peligro),
          ),
        ],
        const SizedBox(height: Medidas.s),
        Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.s,
          children: [
            for (final (texto, muestra) in _colores)
              ChipOpcion(
                key: Key('color-$texto'),
                texto: texto,
                muestra: muestra,
                seleccionado: _color == texto,
                alPulsar: () => setState(() => _color = texto),
              ),
            ChipOpcion(
              key: const Key('color-Otro'),
              texto: _otro,
              seleccionado: _color == _otro,
              alPulsar: () => setState(() => _color = _otro),
            ),
          ],
        ),
        if (_color == _otro) ...[
          const SizedBox(height: Medidas.m),
          Campo(
            claveCampo: const Key('campo-color'),
            etiqueta: '¿De qué color es?',
            controlador: _otroColor,
            icono: Icons.palette,
            pista: 'Verde',
            mayusculas: TextCapitalization.sentences,
            error: _intentado ? Validar.color(_otroColor.text) : null,
            alCambiar: (_) => setState(() {}),
          ),
        ],
      ],
      pie: [
        Casilla(
          key: const Key('casilla-telefono'),
          texto: 'Mostrar mi teléfono a mis clientes',
          valor: _acepto,
          alCambiar: (v) => setState(() => _acepto = v),
        ),
        if (_intentado && !_acepto)
          Semantics(
            liveRegion: true,
            child: Text(
              'Para recibir viajes tus clientes tienen que poder llamarte: '
              'marca la casilla.',
              key: const Key('error-casilla'),
              style: TextStyle(fontSize: Letra.mini, color: p.peligro),
            ),
          ),
        if (_error case final error?)
          Nota(
            key: const Key('error-registro'),
            texto: error,
            icono: Icons.error,
            error: true,
          ),
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('boton-guardar-transporte'),
          texto: widget.enAlta ? 'Continuar' : 'Guardar',
          icono: widget.enAlta ? Icons.arrow_forward : Icons.check,
          cargando: _guardando,
          alPulsar: _continuar,
        ),
      ],
    );
  }
}
