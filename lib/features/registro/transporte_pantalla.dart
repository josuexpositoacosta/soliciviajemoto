import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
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

/// P03 · Tu transporte y tu teléfono (solo conductores).
class TransportePantalla extends ConsumerStatefulWidget {
  const new({super.key});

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
      final v = await ref.read(perfilRepositorioProvider).leerVehiculo();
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

  bool get _valido =>
      _tipo != null &&
      Validar.telefono(_telefono.text) == null &&
      Validar.marca(_marca.text, _tipo) == null &&
      Validar.chapa(_chapa.text, _tipo) == null &&
      Validar.plazas(_plazas.text) == null &&
      _errorColor == null &&
      _acepto;

  Future<void> _continuar() async {
    setState(() => _intentado = true);
    // Lo que falta se dice junto a cada campo (y bajo la casilla), sin
    // avisos flotantes que taparían la casilla y el botón del pie.
    final tipo = _tipo;
    if (!_valido || tipo == null) return;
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
      // El router lleva al inicio al quedar el registro completo.
    } on RegistroFallido catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.mensaje)));
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final usuario = ref.watch(usuarioProvider).value;
    final nombre = usuario?.nombre.trim().split(RegExp(r'\s+')).first ?? '';
    final tipo = _tipo;
    // Sin tipo elegido, los campos se presentan como los de un transporte con chapa.
    final conChapa = tipo?.chapaObligatoria ?? true;
    String? error(String? Function(String) regla, TextEditingController c) =>
        _intentado ? regla(c.text) : null;
    final resumen = [
      if (nombre.isNotEmpty) nombre,
      if (tipo != null) tipo.nombre,
      _marca.text.trim(),
      _colorElegido.toLowerCase(),
      _chapa.text.trim().toUpperCase(),
    ].where((t) => t.isNotEmpty).join(' · ');

    return PantallaConPie(
      cabecera: const Cabecera(titulo: 'Paso 2 de 3'),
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
          child: Row(
            children: [
              Avatar(
                iniciales: usuario?.iniciales ?? '?',
                fotoUrl: usuario?.fotoUrl,
              ),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Así te verán los clientes',
                      style: TextStyle(
                        fontSize: Letra.mini,
                        fontWeight: FontWeight.w600,
                        color: p.primarioTexto,
                      ),
                    ),
                    const SizedBox(height: Medidas.xxs),
                    Text(
                      resumen,
                      key: const Key('resumen-transporte'),
                      style: const TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Medidas.m),
        Text(
          'Tipo de transporte',
          style: TextStyle(
            fontSize: Letra.pequeno,
            fontWeight: FontWeight.w600,
            color: p.tenue,
          ),
        ),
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
        if (_intentado && tipo == null) ...[
          const SizedBox(height: Medidas.s),
          Text(
            'Elige tu tipo de transporte.',
            style: TextStyle(fontSize: Letra.mini, color: p.peligro),
          ),
        ],
        const SizedBox(height: Medidas.m),
        Campo(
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
          'Color',
          style: TextStyle(
            fontSize: Letra.pequeno,
            fontWeight: FontWeight.w600,
            color: p.tenue,
          ),
        ),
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
        ] else if (_intentado && _color == null) ...[
          const SizedBox(height: Medidas.s),
          Text(
            'Elige el color.',
            style: TextStyle(fontSize: Letra.mini, color: p.peligro),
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
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('boton-guardar-transporte'),
          texto: 'Continuar',
          icono: Icons.arrow_forward,
          cargando: _guardando,
          alPulsar: _continuar,
        ),
      ],
    );
  }
}
