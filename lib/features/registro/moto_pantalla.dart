import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Colores rápidos de la moto; «Otro» abre un campo.
const _colores = [
  ('Roja', Color(0xFFDC2626)),
  ('Negra', Color(0xFF111111)),
  ('Azul', Color(0xFF2563EB)),
  ('Blanca', Color(0xFFF5F5F5)),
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

  static String? marca(String v) => v.trim().length < 2
      ? 'Escribe la marca y el modelo (p. ej. Suzuki GN 125).'
      : v.trim().length > 40
      ? 'Como mucho 40 letras.'
      : null;

  static String? chapa(String v) => v.trim().length < 3
      ? 'La chapa tiene al menos 3 caracteres.'
      : v.trim().length > 15
      ? 'Como mucho 15 caracteres.'
      : null;

  static String? color(String v) => v.trim().length < 2
      ? 'Escribe el color de la moto.'
      : v.trim().length > 20
      ? 'Como mucho 20 letras.'
      : null;
}

/// P03 · Tu moto y tu teléfono (solo motoristas).
class MotoPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<MotoPantalla> createState() => _MotoPantallaState();
}

class _MotoPantallaState extends ConsumerState<MotoPantalla> {
  final _telefono = TextEditingController();
  final _marca = TextEditingController();
  final _chapa = TextEditingController();
  final _otroColor = TextEditingController();
  String? _color;
  bool _acepto = false;
  bool _intentado = false;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    unawaited(_rellenar());
  }

  /// Si ya era motorista (corrige sus datos), se rellena con lo guardado.
  Future<void> _rellenar() async {
    final perfil = ref.read(perfilProvider).value;
    if (perfil?.telefono != null) _telefono.text = perfil!.telefono!;
    try {
      final moto = await ref.read(perfilRepositorioProvider).leerMoto();
      if (moto == null || !mounted) return;
      setState(() {
        _marca.text = moto.marca;
        _chapa.text = moto.chapa;
        if (_colores.any((c) => c.$1 == moto.color)) {
          _color = moto.color;
        } else {
          _color = _otro;
          _otroColor.text = moto.color;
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
    _otroColor.dispose();
    super.dispose();
  }

  String get _colorElegido =>
      _color == _otro ? _otroColor.text.trim() : _color ?? '';

  String? get _errorColor => _color == null
      ? 'Elige el color de la moto.'
      : Validar.color(_colorElegido);

  bool get _valido =>
      Validar.telefono(_telefono.text) == null &&
      Validar.marca(_marca.text) == null &&
      Validar.chapa(_chapa.text) == null &&
      _errorColor == null &&
      _acepto;

  Future<void> _continuar() async {
    setState(() => _intentado = true);
    // Lo que falta se dice junto a cada campo (y bajo la casilla), sin
    // avisos flotantes que taparían la casilla y el botón del pie.
    if (!_valido) return;
    setState(() => _guardando = true);
    try {
      await ref
          .read(perfilProvider.notifier)
          .completar(
            rol: Rol.motorista,
            telefono: _telefono.text.trim(),
            telefonoVisible: _acepto,
            moto: Moto(
              marca: _marca.text.trim(),
              chapa: _chapa.text.trim().toUpperCase(),
              color: _colorElegido,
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
    String? error(String? Function(String) regla, TextEditingController c) =>
        _intentado ? regla(c.text) : null;
    final resumen = [
      if (nombre.isNotEmpty) nombre,
      [
        _marca.text.trim(),
        _colorElegido.toLowerCase(),
      ].where((t) => t.isNotEmpty).join(' '),
      _chapa.text.trim().toUpperCase(),
    ].where((t) => t.isNotEmpty).join(' · ');

    return PantallaConPie(
      cabecera: const Cabecera(titulo: 'Paso 2 de 3'),
      cuerpo: [
        Semantics(
          header: true,
          child: Text(
            'Tu moto y tu teléfono',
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
                      key: const Key('resumen-moto'),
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
          etiqueta: 'Marca y modelo',
          controlador: _marca,
          icono: Icons.two_wheeler,
          pista: 'Suzuki GN 125',
          mayusculas: TextCapitalization.words,
          error: error(Validar.marca, _marca),
          alCambiar: (_) => setState(() {}),
        ),
        const SizedBox(height: Medidas.m),
        Campo(
          claveCampo: const Key('campo-chapa'),
          etiqueta: 'Chapa',
          controlador: _chapa,
          icono: Icons.badge,
          pista: 'P123456',
          mayusculas: TextCapitalization.characters,
          error: error(Validar.chapa, _chapa),
          alCambiar: (_) => setState(() {}),
        ),
        const SizedBox(height: Medidas.m),
        Text(
          'Color de la moto',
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
            'Elige el color de la moto.',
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
          key: const Key('boton-guardar-moto'),
          texto: 'Continuar',
          icono: Icons.arrow_forward,
          cargando: _guardando,
          alPulsar: _continuar,
        ),
      ],
    );
  }
}
