import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/conductores/numeros_ficha.dart';
import 'package:soliciviajemoto/features/conductores/visibilidad.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show EtiquetaGrupo, Nota, TonoNota;
import 'package:soliciviajemoto/features/invitar/invitar.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/registro/paso.dart';

/// Colores rápidos del transporte; «Otro» abre un campo.
const _colores = [
  ('Rojo', Color(0xFFDC2626)),
  ('Negro', Color(0xFF111111)),
  ('Azul', Color(0xFF2563EB)),
  ('Blanco', Color(0xFFF5F5F5)),
  ('Gris', Color(0xFF9CA3AF)),
];
const _otro = 'Otro';

/// Los que se ven sin tocar «Más…».
const _comunes = [
  TipoTransporte.moto,
  TipoTransporte.motocarro,
  TipoTransporte.auto,
];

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

  /// Al abrir se ven los tres más comunes; el resto, con «Más…».
  bool _todosLosTipos = false;
  bool _intentado = false;
  bool _guardando = false;
  String? _error;

  /// Lo escrito y sin guardar se conserva al salir. Se toman al abrir: al cerrar ya no se puede preguntar.
  late final CopiaLocal _copia = ref.read(copiaLocalProvider);
  late final String? _usuario = ref.read(perfilProvider).value?.id;

  /// Lo que había al abrir. null mientras se lee, y al guardar: no hay nada que conservar.
  String? _alAbrir;
  bool _recuperado = false;
  late final AppLifecycleListener _ciclo;

  final GlobalKey<State<StatefulWidget>> _enTipo = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _enTelefono = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _enMarca = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _enChapa = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _enPlazas = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _enColor = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _enCasilla = GlobalKey();

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(onHide: _conservar);
    unawaited(_rellenar());
  }

  /// Si ya era conductor (corrige sus datos), se rellena con lo guardado.
  Future<void> _rellenar() async {
    final perfil = ref.read(perfilProvider).value;
    if (perfil?.telefono != null) _telefono.text = perfil!.telefono!;
    try {
      final v = await ref.read(perfilProvider.notifier).vehiculo();
      if (!mounted) return;
      if (v != null) {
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
      }
    } on Exception {
      // Sin red: el formulario empieza vacío.
    }
    final usuario = _usuario;
    if (usuario == null) return;
    final escrito = await _copia.leer(usuario, ParteCopia.transporte);
    if (!mounted) return;
    _alAbrir = jsonEncode(_escrito());
    if (escrito == null) return;
    try {
      setState(() => _recuperar(escrito));
    } on Object {
      // De otra versión.
    }
  }

  Map<String, dynamic> _escrito() => {
    'telefono': _telefono.text,
    'marca': _marca.text,
    'chapa': _chapa.text,
    'plazas': _plazas.text,
    'color': _color,
    'otro_color': _otroColor.text,
    'tipo': _tipo?.name,
    'acepto': _acepto,
  };

  void _recuperar(Map<String, dynamic> e) {
    _telefono.text = e['telefono'] as String;
    _marca.text = e['marca'] as String;
    _chapa.text = e['chapa'] as String;
    _plazas.text = e['plazas'] as String;
    _otroColor.text = e['otro_color'] as String;
    _color = e['color'] as String?;
    _tipo = TipoTransporte.values.where((t) => t.name == e['tipo']).firstOrNull;
    _acepto = e['acepto'] as bool;
    _recuperado = true;
  }

  /// Al salir con «atrás» o si la app se esconde (el teléfono puede cerrarla).
  void _conservar() {
    final (usuario, alAbrir) = (_usuario, _alAbrir);
    if (usuario == null || alAbrir == null) return;
    final escrito = _escrito();
    unawaited(
      jsonEncode(escrito) == alAbrir
          ? _copia.quitar(ParteCopia.transporte)
          : _copia.guardar(usuario, ParteCopia.transporte, escrito),
    );
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _conservar();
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

  /// Los campos con un error, de arriba abajo, y cómo se llaman.
  List<(GlobalKey, String)> get _malos => [
    if (_tipo == null) (_enTipo, 'el tipo'),
    if (Validar.marca(_marca.text, _tipo) != null)
      (_enMarca, _tipo?.chapaObligatoria ?? true ? 'la marca' : 'cómo es'),
    if (Validar.chapa(_chapa.text, _tipo) != null) (_enChapa, 'la chapa'),
    if (Validar.telefono(_telefono.text) != null) (_enTelefono, 'el teléfono'),
    if (Validar.plazas(_plazas.text) != null) (_enPlazas, 'los pasajeros'),
    if (_errorColor != null) (_enColor, 'el color'),
  ];

  static bool _letraGrande(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) > 15;

  /// «Revisa la chapa y el teléfono.»
  static String _revisa(List<(GlobalKey, String)> malos) {
    if (malos.length > 3) {
      return 'Revisa ${malos.length} datos: cada uno dice qué le falta.';
    }
    final nombres = [for (final (_, n) in malos) n];
    final ultimo = nombres.removeLast();
    return 'Revisa ${nombres.isEmpty ? '' : '${nombres.join(', ')} y '}$ultimo.';
  }

  void _sumarPlazas(int cuantas) {
    final n = (int.tryParse(_plazas.text.trim()) ?? 0) + cuantas;
    setState(() => _plazas.text = '${n.clamp(1, 60)}');
  }

  /// Lleva la pantalla hasta [campo], con su mensaje ya pintado.
  void _ensenar(GlobalKey campo) {
    FocusScope.of(context).unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final donde = campo.currentContext;
      if (donde == null || !donde.mounted) return;
      Scrollable.ensureVisible(
        donde,
        alignment: 0.05,
        duration: MediaQuery.disableAnimationsOf(donde)
            ? Duration.zero
            : const Duration(milliseconds: 250),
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
    final malos = _malos;
    if (malos.isNotEmpty) {
      _ensenar(malos.first.$1);
    } else if (!_acepto && _letraGrande(context)) {
      _ensenar(_enCasilla);
    }
    if (malos.isNotEmpty || tipo == null || !_acepto) return;
    final chapa = _chapa.text.trim().toUpperCase();
    setState(() => _guardando = true);
    try {
      // Antes de guardar: al quedar completo, el router se lleva esta pantalla.
      if (widget.enAlta) {
        await ref.read(invitarProvider.notifier).preguntarDespues();
      }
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
      _alAbrir = null;
      await _copia.quitar(ParteCopia.transporte);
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
    // Con letra muy grande, un pie con todo esto taparía los campos: la casilla va al final de la lista.
    final letraGrande = _letraGrande(context);
    final casilla = [
      SizedBox(key: _enCasilla),
      Casilla(
        key: const Key('casilla-telefono'),
        texto: 'Mostrar mi teléfono a mis clientes',
        valor: _acepto,
        alCambiar: (v) => setState(() => _acepto = v),
      ),
      // Se dice antes de tocar el botón; marcarla es cosa del conductor.
      if (!_acepto)
        Semantics(
          liveRegion: _intentado,
          child: Text(
            _intentado
                ? 'Para recibir viajes tus clientes tienen que poder llamarte: '
                      'marca la casilla.'
                : 'Hace falta: tus clientes tienen que poder llamarte.',
            key: Key(_intentado ? 'error-casilla' : 'porque-casilla'),
            style: TextStyle(
              fontSize: Letra.pequeno,
              color: _intentado ? p.peligro : p.tenue,
            ),
          ),
        ),
    ];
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

    final malos = _intentado ? _malos : const <(GlobalKey, String)>[];
    final todos = _todosLosTipos || (tipo != null && !_comunes.contains(tipo));

    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: 'Tu transporte',
        accion: BotonAyuda(guia: guiaTransporte, vidrio: false),
      ),
      cuerpo: [
        if (widget.enAlta) ...[
          const PasoRegistro(paso: 2, total: 3),
          const SizedBox(height: Medidas.sm),
        ],
        if (_recuperado && !widget.enAlta) ...[
          const Nota(
            key: Key('transporte-sin-guardar'),
            texto: 'Esto lo dejaste sin guardar.',
            icono: Icons.edit_note,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        EtiquetaGrupo('¿Qué llevas?', key: _enTipo),
        // El aviso va antes de las opciones: debajo de tantas podría quedar tapado por el pie.
        if (_intentado && tipo == null) ...[
          const SizedBox(height: Medidas.xs),
          _Falta('Elige tu tipo de transporte.', p),
        ],
        const SizedBox(height: Medidas.s),
        Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.s,
          children: [
            for (final t in todos ? TipoTransporte.values : _comunes)
              ChipOpcion(
                key: Key('tipo-${t.name}'),
                texto: t.nombre,
                icono: t.icono,
                seleccionado: tipo == t,
                alPulsar: () => _elegirTipo(t),
              ),
            if (!todos)
              ChipOpcion(
                key: const Key('mas-tipos'),
                texto: 'Más…',
                descripcion: 'Más tipos de transporte',
                seleccionado: false,
                alPulsar: () => setState(() => _todosLosTipos = true),
              ),
          ],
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
          accion: TextInputAction.next,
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
          accion: TextInputAction.next,
          error: error((v) => Validar.chapa(v, tipo), _chapa),
          alCambiar: (_) => setState(() {}),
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
          accion: TextInputAction.done,
          autorrelleno: const [AutofillHints.telephoneNumber],
          error: error(Validar.telefono, _telefono),
          alCambiar: (_) => setState(() {}),
        ),
        const SizedBox(height: Medidas.m),
        _Pasajeros(
          key: _enPlazas,
          controlador: _plazas,
          error: error(Validar.plazas, _plazas),
          alCambiar: () => setState(() {}),
          alSumar: _sumarPlazas,
        ),
        const SizedBox(height: Medidas.m),
        EtiquetaGrupo('¿De qué color es?', key: _enColor),
        if (_intentado && _color == null) ...[
          const SizedBox(height: Medidas.xs),
          _Falta('Elige el color.', p),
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
            etiqueta: 'Escribe el color',
            controlador: _otroColor,
            icono: Icons.palette,
            pista: 'Verde',
            mayusculas: TextCapitalization.sentences,
            error: _intentado ? Validar.color(_otroColor.text) : null,
            alCambiar: (_) => setState(() {}),
          ),
        ],
        const SizedBox(height: Medidas.m),
        const EtiquetaGrupo('Así te verán los clientes'),
        const SizedBox(height: Medidas.s),
        Tarjeta(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DatosConductor(
                key: const Key('resumen-transporte'),
                nombre: perfil?.nombre ?? usuario?.nombre ?? '',
                tipo: tipo,
                marca: marca.isEmpty ? null : marca,
                color: _colorElegido.isEmpty ? null : _colorElegido,
              ),
              if (chapa != null || telefono != null) ...[
                const SizedBox(height: Medidas.sm),
                NumerosVista(
                  telefono: telefono,
                  chapa: chapa,
                  soloVer: true,
                  origen: null,
                ),
              ],
              if (alElegirle != null) ...[
                const SizedBox(height: Medidas.s),
                Text(
                  '$alElegirle ve quien viaja contigo.',
                  key: const Key('numeros-al-elegirte'),
                  style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                ),
              ],
            ],
          ),
        ),
        if (letraGrande) ...[const SizedBox(height: Medidas.m), ...casilla],
      ],
      pie: [
        if (!letraGrande) ...casilla,
        if (malos.isNotEmpty || _error != null) ...[
          const SizedBox(height: Medidas.xs),
          Nota(
            key: Key(malos.isEmpty ? 'error-registro' : 'revisa-campos'),
            texto: malos.isEmpty ? _error! : _revisa(malos),
            icono: Icons.error,
            tono: TonoNota.error,
          ),
        ],
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('boton-guardar-transporte'),
          texto: _error != null
              ? 'Reintentar'
              : widget.enAlta
              ? 'Continuar'
              : 'Guardar',
          icono: _error != null
              ? Icons.refresh
              : widget.enAlta
              ? Icons.arrow_forward
              : Icons.check,
          cargando: _guardando,
          alPulsar: _continuar,
        ),
      ],
    );
  }
}

/// Lo que falta elegir, en rojo.
class _Falta extends StatelessWidget {
  const new(this.texto, this.p);

  final String texto;
  final Paleta p;

  @override
  Widget build(BuildContext context) => Text(
    texto,
    style: TextStyle(fontSize: Letra.pequeno, color: p.peligro),
  );
}

/// Cuántos lleva: con − y +, o escribiéndolo (en una guagua caben muchos para ir de uno en uno).
class _Pasajeros extends StatelessWidget {
  const new({
    required this.controlador,
    required this.error,
    required this.alCambiar,
    required this.alSumar,
    super.key,
  });

  final TextEditingController controlador;
  final String? error;
  final VoidCallback alCambiar;
  final ValueChanged<int> alSumar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final n = int.tryParse(controlador.text.trim());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: ExcludeSemantics(
                child: Text(
                  'Pasajeros que llevas',
                  style: TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            BotonRedondo(
              key: const Key('menos-plazas'),
              icono: Icons.remove,
              descripcion: 'Un pasajero menos',
              alPulsar: n != null && n <= 1 ? null : () => alSumar(-1),
            ),
            SizedBox(
              width: 32 + MediaQuery.textScalerOf(context).scale(24),
              child: Semantics(
                label: 'Pasajeros que llevas',
                child: TextField(
                  key: const Key('campo-plazas'),
                  controller: controlador,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  onChanged: (_) => alCambiar(),
                  style: Letra.titular(Letra.subtitulo, color: p.texto),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: '1',
                    hintStyle: TextStyle(color: p.tenue),
                  ),
                ),
              ),
            ),
            BotonRedondo(
              key: const Key('mas-plazas'),
              icono: Icons.add,
              descripcion: 'Un pasajero más',
              alPulsar: n != null && n >= 60 ? null : () => alSumar(1),
            ),
          ],
        ),
        if (error case final error?) _Falta(error, p),
      ],
    );
  }
}
