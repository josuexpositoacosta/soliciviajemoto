import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/lugares/buscar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// P06 · Pedir un viaje. Todo en texto; el mapa solo se abre si se pide.
class PedirPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PedirPantalla> createState() => _PedirPantallaState();
}

class _PedirPantallaState extends ConsumerState<PedirPantalla> {
  late final Borrador _b = ref.read(borradorProvider)..empezar();
  late final _destino = TextEditingController(text: _b.destino);
  late final _referencia = TextEditingController(text: _b.referencia);
  late final _nota = TextEditingController(text: _b.nota);
  late bool _verNota = _b.nota.isNotEmpty;

  bool _localizando = false;
  bool _buscandoDireccion = false;
  double? _precision;
  GpsNoDisponible? _errorGps;
  bool _intentado = false;
  bool _enviando = false;
  PedidoFallido? _fallo;

  @override
  void initState() {
    super.initState();
    // Con un envío sin respuesta se conserva el mismo punto: el reintento tiene que ser el mismo pedido.
    if (_b.recogida == null ||
        !(_b.recogidaEnMapa || _b.hayEnvioSinRespuesta)) {
      unawaited(_localizar());
    } else if (_b.ciudad == null && !_b.hayEnvioSinRespuesta) {
      // Tocada en el mapa del inicio: falta saber de qué ciudad es.
      unawaited(_buscarDireccion(_b.recogida!));
    }
  }

  @override
  void dispose() {
    _destino.dispose();
    _referencia.dispose();
    _nota.dispose();
    super.dispose();
  }

  Future<void> _localizar() async {
    setState(() {
      _localizando = true;
      _errorGps = null;
    });
    try {
      final l = await ref.read(gpsProvider).leer();
      if (!mounted) return;
      // El punto que corrigió a mano en Inicio también manda aquí.
      final usuario = ref.read(perfilProvider).value?.id;
      final corregido = usuario == null
          ? null
          : await ref
                .read(correccionProvider.notifier)
                .puntoPara(usuario, l.punto);
      if (!mounted) return;
      final punto = corregido ?? l.punto;
      setState(() {
        _localizando = false;
        _precision = l.precision;
        _ponerRecogida(punto, enMapa: corregido != null);
      });
      unawaited(_buscarDireccion(punto));
    } on GpsNoDisponible catch (e) {
      if (!mounted) return;
      setState(() {
        _localizando = false;
        _errorGps = e;
      });
    }
  }

  void _ponerRecogida(LatLng punto, {required bool enMapa, Lugar? lugar}) {
    _b
      ..recogida = punto
      ..recogidaEnMapa = enMapa
      ..direccion = lugar?.direccion
      ..ciudad = lugar?.ciudad;
  }

  Future<void> _buscarDireccion(LatLng punto) async {
    setState(() => _buscandoDireccion = true);
    Lugar? lugar;
    try {
      lugar = await ref.read(geocodificadorProvider).inverso(punto);
    } on Exception {
      // Sin dirección se pide igual: el punto es el del GPS.
    }
    if (!mounted) return;
    setState(() {
      _buscandoDireccion = false;
      if (lugar != null && _b.recogida == punto) {
        _b
          ..direccion ??= lugar.direccion
          ..ciudad = lugar.ciudad;
      }
    });
  }

  Future<void> _corregirRecogida() async {
    final elegido = await ElegirPuntoPantalla.abrir(
      context,
      titulo: '¿Dónde te recogen?',
      boton: 'Recogerme aquí',
      inicial: _b.recogida,
    );
    if (elegido == null || !mounted) return;
    setState(() {
      _errorGps = null;
      _ponerRecogida(elegido.punto, enMapa: true, lugar: elegido.lugar);
    });
  }

  Future<void> _buscarDestino() async {
    FocusScope.of(context).unfocus();
    final mios = ref.read(misLugaresProvider).value ?? const MisLugares();
    final elegido = await BuscarLugarPantalla.abrir(
      context,
      titulo: '¿A dónde vas?',
      cerca: _b.recogida,
      texto: _destino.text.trim().isEmpty ? null : _destino.text.trim(),
      sugeridos: mios.sugeridos,
    );
    if (elegido == null || !mounted) return;
    final destino = mios.destinoDe(elegido);
    setState(() {
      _b.irA(destino.texto, punto: destino.punto);
      _destino.text = _b.destino;
    });
  }

  void _escribirDestino(String texto) => setState(() {
    _b.destino = texto;
    // Borrarlo entero es ir a otro sitio: el punto del anterior ya no vale.
    if (texto.trim().isEmpty) _b.destinoPunto = null;
  });

  Future<void> _marcarDestino() async {
    FocusScope.of(context).unfocus();
    final elegido = await ElegirPuntoPantalla.abrir(
      context,
      titulo: '¿A dónde vas?',
      boton: 'Ir a este punto',
      inicial: _b.destinoPunto ?? _b.recogida,
    );
    if (elegido == null || !mounted) return;
    setState(() {
      _b.destinoPunto = elegido.punto;
      if (_destino.text.trim().isEmpty) {
        _b.destino = _destino.text =
            elegido.lugar?.direccion ?? 'Punto marcado en el mapa';
      }
    });
  }

  /// La próxima hora en punto o cuarto que deje al menos 30 min.
  DateTime _horaPropuesta() {
    final t = ref.read(relojProvider)().add(const Duration(minutes: 30));
    return DateTime(
      t.year,
      t.month,
      t.day,
      t.hour,
      (t.minute / 15).ceil() * 15,
    );
  }

  Future<void> _elegirHora() async {
    final actual = _b.hora!;
    final elegida = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(actual),
      helpText: 'Hora de recogida',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
      hourLabelText: 'Hora',
      minuteLabelText: 'Minutos',
      errorInvalidText: 'Escribe una hora correcta',
    );
    if (elegida == null || !mounted) return;
    setState(
      () => _b.hora = DateTime(
        actual.year,
        actual.month,
        actual.day,
        elegida.hour,
        elegida.minute,
      ),
    );
  }

  Future<void> _enviar() async {
    if (_enviando) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _intentado = true;
      _fallo = null;
    });
    if (_b.falta != null) return;
    setState(() => _enviando = true);
    var pedido = false;
    try {
      final ciudad = ref.read(perfilProvider).value?.ciudad ?? '';
      final enCurso = ref.read(pedidoEnCursoProvider.notifier);
      final lugares = ref.read(misLugaresProvider.notifier);
      final destino = DestinoViaje(
        texto: _b.destino.trim(),
        punto: _b.destinoPunto,
        tipo: _b.tipo,
      );
      final r = await _b.enviar(ciudad);
      // Aunque se haya salido de la pantalla, el pedido existe.
      pedido = true;
      enCurso.poner(r.enCurso);
      if (!r.yaHabia) unawaited(lugares.usado(destino));
      if (!mounted) return;
      if (r.yaHabia) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Ya tenías este pedido abierto. Cancélalo si quieres pedir otro.',
            ),
          ),
        );
      }
      context.pushReplacement(Rutas.ofertas);
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    } finally {
      // Ya pedido, el botón sigue bloqueado hasta cambiar de pantalla: otro toque haría otro pedido.
      if (mounted && !pedido) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const hueco = SizedBox(height: Medidas.l);
    final teclado = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: 'Pedir viaje',
        icono: Icons.close,
        descripcion: 'Cerrar',
      ),
      cuerpo: [
        // Mientras se envía no se cambia lo que se está enviando.
        IgnorePointer(
          ignoring: _enviando,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_b.preferido case final f?) ...[_preferido(f), hueco],
              _recogida(),
              hueco,
              Campo(
                claveCampo: const Key('campo-destino'),
                etiqueta: '¿A dónde vas?',
                controlador: _destino,
                icono: Icons.location_on,
                pista: 'Hospital Arnaldo Milián',
                mayusculas: TextCapitalization.sentences,
                error: _intentado ? _b.errorDestino : null,
                alCambiar: _escribirDestino,
              ),
              const SizedBox(height: Medidas.s),
              EnlaceAccion(
                key: const Key('buscar-destino'),
                texto: 'Buscar un lugar por su nombre',
                icono: Icons.search,
                alPulsar: _buscarDestino,
              ),
              _destinoEnMapa(),
              hueco,
              Campo(
                claveCampo: const Key('campo-referencia'),
                etiqueta: '¿Cómo te encuentra?',
                controlador: _referencia,
                icono: Icons.place,
                pista: 'Frente a la farmacia, portal verde',
                mayusculas: TextCapitalization.sentences,
                error: _intentado ? _b.errorReferencia : null,
                alCambiar: (t) => setState(() => _b.referencia = t),
              ),
              hueco,
              _cuando(),
              hueco,
              _transporte(),
              const SizedBox(height: Medidas.m),
              if (_verNota)
                Campo(
                  claveCampo: const Key('campo-nota'),
                  etiqueta: 'Nota para el conductor (opcional)',
                  controlador: _nota,
                  icono: Icons.sticky_note_2,
                  pista: 'Llevo una maleta',
                  mayusculas: TextCapitalization.sentences,
                  error: _intentado ? _b.errorNota : null,
                  alCambiar: (t) => setState(() => _b.nota = t),
                )
              else
                EnlaceAccion(
                  key: const Key('anadir-nota'),
                  texto: 'Añadir nota para el conductor',
                  icono: Icons.add,
                  alPulsar: () => setState(() => _verNota = true),
                ),
            ],
          ),
        ),
      ],
      pie: [
        // Con el teclado abierto manda el campo: el aviso vuelve al cerrarlo.
        if (!teclado) ...[_avisoPie(), const SizedBox(height: Medidas.sm)],
        Boton(
          key: const Key('boton-pedir-ofertas'),
          texto: _fallo?.dudoso ?? false ? 'Reintentar' : 'Pedir ofertas',
          icono: _fallo?.dudoso ?? false ? Icons.refresh : Icons.arrow_forward,
          cargando: _enviando,
          alPulsar: _enviar,
        ),
      ],
    );
  }

  Widget _avisoPie() {
    final fallo = _fallo;
    if (fallo != null) {
      return Nota(
        key: const Key('error-pedir'),
        texto: fallo.dudoso
            ? '${fallo.mensaje} Lo que escribiste sigue aquí y no se pedirá dos veces.'
            : fallo.mensaje,
        icono: fallo.motivo == MotivoFallo.sinRed
            ? Icons.cloud_off
            : Icons.error,
        error: true,
      );
    }
    final falta = _intentado ? _b.falta : null;
    if (falta != null) {
      return Nota(
        key: const Key('falta-pedir'),
        texto: falta,
        icono: Icons.error,
        error: true,
      );
    }
    if (_b.preferido case final f?) {
      final tipo = _b.tipo;
      return tipo != null && tipo != f.tipo
          ? Nota(
              key: const Key('otro-transporte'),
              texto:
                  '${primerNombre(f.nombre)} no lleva ${tipo.nombre.toLowerCase()}: así tu pedido sale para todos a la vez.',
              icono: Icons.info,
            )
          : NotaPrimero(nombre: f.nombre);
    }
    return const Nota(
      texto: 'Los conductores cercanos te mandan su precio. Si no eliges a nadie en 30 min, caduca.',
      icono: Icons.timer,
    );
  }

  /// A quién se le pide primero, y cómo dejar de hacerlo.
  Widget _preferido(Ficha f) => Tarjeta(
    key: const Key('pides-a'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EtiquetaGrupo('Le pides primero a'),
        const SizedBox(height: Medidas.s),
        DatosConductor(
          nombre: f.nombre,
          tipo: f.tipo,
          marca: f.marca,
          color: f.color,
        ),
        const SizedBox(height: Medidas.xs),
        EnlaceAccion(
          key: const Key('pedir-a-todos'),
          texto: 'Mejor a todos a la vez',
          icono: Icons.campaign,
          alPulsar: () => setState(() => _b.preferido = null),
        ),
      ],
    ),
  );

  Widget _recogida() {
    final error = _errorGps;
    final punto = _b.recogida;
    final valor = _localizando
        ? 'Buscando tu posición…'
        : punto == null
        ? 'Sin ubicación'
        : _b.direccion ??
              (_buscandoDireccion
                  ? 'Buscando la dirección…'
                  : _b.recogidaEnMapa
                  ? 'Punto elegido en el mapa'
                  : 'Tu posición por GPS');
    final precision = _precision;
    return Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Ruta(recogida: valor),
          if (error != null) ...[
            const SizedBox(height: Medidas.sm),
            Nota(texto: error.mensaje, icono: Icons.gps_off, error: true),
            const SizedBox(height: Medidas.s),
            Wrap(
              spacing: Medidas.s,
              runSpacing: Medidas.s,
              children: [
                if (error.ajustes != AjustesGps.ninguno)
                  ChipOpcion(
                    texto: error.ajustes == AjustesGps.ubicacion
                        ? 'Activar ubicación'
                        : 'Abrir ajustes',
                    icono: Icons.settings,
                    seleccionado: false,
                    alPulsar: () =>
                        ref.read(gpsProvider).abrirAjustes(error.ajustes),
                  ),
                ChipOpcion(
                  key: const Key('reintentar-gps'),
                  texto: 'Reintentar',
                  icono: Icons.refresh,
                  seleccionado: false,
                  alPulsar: _localizar,
                ),
              ],
            ),
          ] else if (punto != null &&
              !_b.recogidaEnMapa &&
              precision != null &&
              precision > 50) ...[
            const SizedBox(height: Medidas.s),
            Nota(
              texto:
                  'El GPS puede fallar unos ${precision.round()} m: explica bien cómo te encuentra.',
              icono: Icons.gps_not_fixed,
            ),
          ],
          const SizedBox(height: Medidas.xs),
          EnlaceAccion(
            key: const Key('corregir-recogida'),
            texto: punto == null ? 'Elegir en el mapa' : 'Corregir en el mapa',
            icono: Icons.map,
            alPulsar: _localizando ? null : _corregirRecogida,
          ),
          if (_b.recogidaEnMapa && !_localizando)
            EnlaceAccion(
              key: const Key('recogida-gps'),
              texto: 'Recogerme donde estoy',
              icono: Icons.my_location,
              alPulsar: _localizar,
            ),
        ],
      ),
    );
  }

  Widget _destinoEnMapa() => _b.destinoPunto == null
      ? EnlaceAccion(
          key: const Key('destino-en-mapa'),
          texto: 'Marcarlo en el mapa (opcional)',
          icono: Icons.map,
          alPulsar: _marcarDestino,
        )
      : Row(
          children: [
            Expanded(
              child: EnlaceAccion(
                key: const Key('destino-en-mapa'),
                texto: 'Marcado en el mapa · cambiar',
                icono: Icons.check_circle,
                alPulsar: _marcarDestino,
              ),
            ),
            BotonRedondo(
              icono: Icons.close,
              descripcion: 'Quitar el punto del mapa',
              alPulsar: () => setState(() => _b.destinoPunto = null),
            ),
          ],
        );

  Widget _cuando() {
    final hora = _b.hora;
    final ahora = ref.read(relojProvider)();
    final dias = [
      for (var i = 0; i < 7; i++)
        DateTime(ahora.year, ahora.month, ahora.day + i),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EtiquetaGrupo('¿Cuándo?'),
        const SizedBox(height: Medidas.s),
        Segmentado<bool>(
          valor: hora != null,
          opciones: const [
            (valor: false, texto: 'Ahora', icono: Icons.bolt),
            (valor: true, texto: 'Más tarde', icono: Icons.schedule),
          ],
          alCambiar: (luego) => setState(
            () => _b.hora = luego ? _b.hora ?? _horaPropuesta() : null,
          ),
        ),
        if (hora != null) ...[
          const SizedBox(height: Medidas.sm),
          Wrap(
            spacing: Medidas.s,
            runSpacing: Medidas.s,
            children: [
              for (final (i, dia) in dias.indexed)
                ChipOpcion(
                  key: Key('dia-$i'),
                  texto: diaTexto(dia, ahora),
                  seleccionado: DateUtils.isSameDay(dia, hora),
                  alPulsar: () => setState(
                    () => _b.hora = DateTime(
                      dia.year,
                      dia.month,
                      dia.day,
                      hora.hour,
                      hora.minute,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Medidas.sm),
          Boton(
            key: const Key('boton-hora'),
            texto:
                'A las ${horaTexto(hora, de24: MediaQuery.alwaysUse24HourFormatOf(context))} · cambiar',
            tipo: TipoBoton.tonal,
            icono: Icons.schedule,
            alto: Medidas.altoToque,
            alPulsar: _elegirHora,
          ),
          if (_b.errorHora case final error?) ...[
            const SizedBox(height: Medidas.s),
            Nota(texto: error, icono: Icons.error, error: true),
          ],
        ],
      ],
    );
  }

  Widget _transporte() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const EtiquetaGrupo('¿En qué?'),
      const SizedBox(height: Medidas.s),
      Wrap(
        spacing: Medidas.s,
        runSpacing: Medidas.s,
        children: [
          ChipOpcion(
            key: const Key('tipo-cualquiera'),
            texto: 'Cualquiera',
            icono: Icons.commute,
            seleccionado: _b.tipo == null,
            alPulsar: () => setState(() => _b.tipo = null),
          ),
          for (final t in TipoTransporte.values)
            // «Otro» no dice nada a quien pide: entra en «Cualquiera».
            if (t != TipoTransporte.otro)
              ChipOpcion(
                key: Key('tipo-${t.name}'),
                texto: t.nombre,
                icono: t.icono,
                seleccionado: _b.tipo == t,
                alPulsar: () => setState(() => _b.tipo = t),
              ),
        ],
      ),
    ],
  );
}
