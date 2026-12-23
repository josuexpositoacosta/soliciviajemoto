import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/lugares/buscar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// Guardar un lugar nuevo o cambiar uno de Mis lugares.
class GuardarLugarPantalla extends ConsumerStatefulWidget {
  const new({super.key, this.antes, this.clase, this.lugar, this.cerca});

  /// El que se cambia; null si es nuevo.
  final LugarGuardado? antes;

  /// Fija si ya se sabe («Añadir casa»); si no, se elige.
  final ClaseLugar? clase;

  /// El punto tocado en el mapa.
  final LugarMapa? lugar;

  /// Dónde está el usuario, para buscar por allí.
  final LatLng? cerca;

  /// true si se guardó.
  static Future<bool> abrir(
    BuildContext context, {
    LugarGuardado? antes,
    ClaseLugar? clase,
    LugarMapa? lugar,
    LatLng? cerca,
  }) async =>
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => GuardarLugarPantalla(
            antes: antes,
            clase: clase,
            lugar: lugar,
            cerca: cerca,
          ),
        ),
      ) ??
      false;

  @override
  ConsumerState<GuardarLugarPantalla> createState() =>
      _GuardarLugarPantallaState();
}

class _GuardarLugarPantallaState extends ConsumerState<GuardarLugarPantalla> {
  static const _maxNombre = 40;
  static const _maxDireccion = 120;

  late ClaseLugar _clase =
      widget.antes?.clase ?? widget.clase ?? ClaseLugar.otro;
  late LugarMapa? _lugar = widget.antes?.lugar ?? widget.lugar;
  late final _nombre = TextEditingController(
    text: _clase == ClaseLugar.otro ? widget.antes?.etiqueta : null,
  );
  late final _direccion = TextEditingController(text: _textoDe(_lugar));
  bool _intentado = false;
  bool _guardando = false;

  static String _textoDe(LugarMapa? l) =>
      l == null || !l.conNombre ? '' : l.completo;

  @override
  void dispose() {
    _nombre.dispose();
    _direccion.dispose();
    super.dispose();
  }

  MisLugares get _mios =>
      ref.read(misLugaresProvider).value ?? const MisLugares();

  String get _etiqueta =>
      _clase == ClaseLugar.otro ? _nombre.text.trim() : _clase.nombre;

  String? get _errorNombre {
    if (_clase != ClaseLugar.otro) return null;
    if (_etiqueta.isEmpty) return 'Ponle un nombre para reconocerlo.';
    if (_etiqueta.runes.length > _maxNombre) {
      return 'Como mucho $_maxNombre letras.';
    }
    final reservado = ClaseLugar.values.any(
      (c) =>
          c != ClaseLugar.otro &&
          c.nombre.toLowerCase() == _etiqueta.toLowerCase(),
    );
    if (reservado) return 'Elige «$_etiqueta» arriba o usa otro nombre.';
    final ya = _mios.llamado(_etiqueta);
    final esElMismo = widget.antes?.seLlama(_etiqueta) ?? false;
    return ya != null && !esElMismo
        ? 'Ya tienes un lugar con ese nombre.'
        : null;
  }

  String? get _errorDireccion =>
      _direccion.text.trim().runes.length > _maxDireccion
      ? 'Como mucho $_maxDireccion letras.'
      : null;

  /// Casa y Trabajo siempre caben: son como mucho dos.
  bool get _lleno =>
      widget.antes == null &&
      _clase == ClaseLugar.otro &&
      _mios.guardados.length >= MisLugares.maxGuardados;

  void _poner(LugarMapa lugar) => setState(() {
    _lugar = lugar;
    _direccion.text = _textoDe(lugar);
  });

  Future<void> _buscar() async {
    FocusScope.of(context).unfocus();
    final elegido = await BuscarLugarPantalla.abrir(
      context,
      titulo: '¿Dónde está?',
      cerca: _lugar?.punto ?? widget.cerca,
    );
    if (elegido == null || !mounted) return;
    if (elegido.puntoConocido != null) return _poner(elegido);
    // Lo escribió a mano: vale como dirección, pero falta saber dónde está.
    setState(() {
      _lugar = null;
      _direccion.text = elegido.nombre;
      _intentado = true;
    });
  }

  Future<void> _marcar() async {
    FocusScope.of(context).unfocus();
    final elegido = await ElegirPuntoPantalla.abrir(
      context,
      titulo: '¿Dónde está?',
      boton: 'Usar este punto',
      inicial: _lugar?.punto ?? widget.cerca,
    );
    if (elegido == null || !mounted) return;
    final lugar = await nombrar(
      ref.read(buscadorLugaresProvider),
      elegido.punto,
      direccion: elegido.lugar?.direccion,
    );
    if (mounted) _poner(lugar);
  }

  Future<void> _guardar() async {
    if (_guardando) return;
    FocusScope.of(context).unfocus();
    setState(() => _intentado = true);
    final lugar = _lugar;
    if (lugar == null ||
        _errorNombre != null ||
        _errorDireccion != null ||
        _lleno) {
      return;
    }
    setState(() => _guardando = true);
    final direccion = _direccion.text.trim();
    await ref
        .read(misLugaresProvider.notifier)
        .guardar(
          LugarGuardado(
            clase: _clase,
            etiqueta: _etiqueta,
            lugar: LugarMapa(
              nombre: direccion.isEmpty ? sinNombre : direccion,
              punto: lugar.punto,
              tipo: lugar.tipo,
            ),
          ),
          antes: widget.antes,
        );
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    const hueco = SizedBox(height: Medidas.l);
    final fija = widget.antes != null || widget.clase != null;
    final titulo = widget.antes != null
        ? 'Cambiar ${widget.antes!.etiqueta}'
        : switch (widget.clase) {
            ClaseLugar.casa => 'Añadir casa',
            ClaseLugar.trabajo => 'Añadir trabajo',
            _ => 'Guardar lugar',
          };
    final mios = ref.watch(misLugaresProvider).value ?? const MisLugares();
    final sustituye = widget.antes == null && _clase != ClaseLugar.otro
        ? mios.de(_clase)
        : null;
    return PantallaConPie(
      cabecera: Cabecera(
        titulo: titulo,
        icono: Icons.close,
        descripcion: 'Cerrar',
        accion: const BotonAyuda(guia: guiaGuardarLugar, vidrio: false),
      ),
      cuerpo: [
        if (!fija) ...[
          const EtiquetaGrupo('¿Qué es?'),
          const SizedBox(height: Medidas.s),
          Wrap(
            spacing: Medidas.s,
            runSpacing: Medidas.s,
            children: [
              for (final c in ClaseLugar.values)
                ChipOpcion(
                  key: Key('clase-${c.name}'),
                  texto: c.nombre,
                  icono: c.icono,
                  seleccionado: _clase == c,
                  alPulsar: () => setState(() => _clase = c),
                ),
            ],
          ),
          if (sustituye != null) ...[
            const SizedBox(height: Medidas.s),
            Nota(
              key: const Key('sustituye'),
              texto:
                  'Ya tienes ${sustituye.etiqueta} en ${sustituye.lugar.completo}. Al guardar, se cambia por este.',
              icono: Icons.info,
            ),
          ],
          hueco,
        ],
        if (_clase == ClaseLugar.otro) ...[
          Campo(
            claveCampo: const Key('campo-nombre-lugar'),
            etiqueta: '¿Cómo lo llamas?',
            controlador: _nombre,
            icono: Icons.bookmark,
            pista: 'Casa de mamá',
            mayusculas: TextCapitalization.sentences,
            error: _intentado ? _errorNombre : null,
            alCambiar: (_) => setState(() {}),
          ),
          hueco,
        ],
        const EtiquetaGrupo('¿Dónde está?'),
        const SizedBox(height: Medidas.s),
        EnlaceAccion(
          key: const Key('buscar-lugar'),
          texto: 'Buscarlo por su nombre',
          icono: Icons.search,
          alPulsar: _buscar,
        ),
        EnlaceAccion(
          key: const Key('marcar-lugar'),
          texto: 'Marcarlo en el mapa',
          icono: Icons.map,
          alPulsar: _marcar,
        ),
        if (_lugar case final lugar?) ...[
          const SizedBox(height: Medidas.s),
          Nota(
            texto: lugar.conNombre
                ? 'Punto elegido: ${lugar.completo}.'
                : 'Punto elegido en el mapa.',
            icono: Icons.check_circle,
            tono: TonoNota.exito,
          ),
        ],
        if (_lugar != null) ...[
          hueco,
          Campo(
            claveCampo: const Key('campo-direccion-lugar'),
            etiqueta: 'Dirección que verá el conductor',
            controlador: _direccion,
            icono: Icons.location_on,
            pista: 'Calle Maceo 9, entre A y B',
            mayusculas: TextCapitalization.sentences,
            error: _errorDireccion,
            alCambiar: (_) => setState(() {}),
          ),
        ],
      ],
      pie: [
        if (_intentado && (_lugar == null || _lleno)) ...[
          Nota(
            key: const Key('falta-lugar'),
            texto: _lugar == null
                ? 'Falta elegir dónde está.'
                : 'No caben más lugares: borra alguno para guardar otro.',
            icono: Icons.error,
            error: true,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        const Nota(texto: 'Solo en este teléfono.', icono: Icons.lock),
        const SizedBox(height: Medidas.sm),
        Boton(
          key: const Key('boton-guardar-lugar'),
          texto: _clase == ClaseLugar.otro
              ? 'Guardar'
              : 'Guardar ${_clase.nombre.toLowerCase()}',
          icono: Icons.check,
          cargando: _guardando,
          alPulsar: _guardar,
        ),
      ],
    );
  }
}
