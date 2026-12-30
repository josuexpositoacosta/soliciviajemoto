import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/actividades/actividad.dart';
import 'package:soliciviajemoto/features/actividades/actividades.dart';
import 'package:soliciviajemoto/features/negocios/negocio_hojas.dart'
    show elegirDia;
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

IconData iconoPropuesta(Propuesta p) => switch (p.estado) {
  EstadoPropuesta.borrador => p.fallo == null ? Icons.edit : Icons.error,
  EstadoPropuesta.porMandar => Icons.cloud_off,
  EstadoPropuesta.porRevisar => Icons.schedule_send,
  EstadoPropuesta.rechazada => Icons.error,
  EstadoPropuesta.pasada || EstadoPropuesta.quitada => Icons.event_busy,
  EstadoPropuesta.publicada => Icons.check_circle,
};

String estadoPropuesta(Propuesta p) => switch (p.estado) {
  EstadoPropuesta.borrador => p.fallo == null ? 'Sin terminar' : 'No salió: ${p.fallo}',
  EstadoPropuesta.porMandar => 'Sale sola al volver internet',
  EstadoPropuesta.porRevisar => 'La estamos revisando',
  EstadoPropuesta.rechazada => 'No se publicó. Mira por qué',
  EstadoPropuesta.pasada => 'Se pasó la hora',
  EstadoPropuesta.publicada => 'Ya está publicada',
  EstadoPropuesta.quitada => 'Ya no está',
};

/// La que está a medio escribir se sigue escribiendo; de las demás se ve cómo van.
void abrirPropuesta(BuildContext context, Propuesta p) =>
    p.estado == EstadoPropuesta.borrador
    ? ProponerPantalla.abrir(context, p)
    : unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => PropuestaPantalla(p)),
        ),
      );

/// Proponer una actividad o corregir la que no se publicó. Lo escrito se guarda solo.
class ProponerPantalla extends ConsumerStatefulWidget {
  const new(this.propuesta, {super.key});

  final Propuesta propuesta;

  static void abrir(BuildContext context, Propuesta p) => unawaited(
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ProponerPantalla(p)),
    ),
  );

  @override
  ConsumerState<ProponerPantalla> createState() => _ProponerPantallaState();
}

class _ProponerPantallaState extends ConsumerState<ProponerPantalla> {
  late Propuesta _p = widget.propuesta;
  late final _nombre = TextEditingController(text: _p.nombre);
  late final _sitio = TextEditingController(text: _p.sitio);
  late final _detalle = TextEditingController(text: _p.detalle);
  late String? _error = _p.fallo;
  bool _mandando = false;

  @override
  void dispose() {
    _nombre.dispose();
    _sitio.dispose();
    _detalle.dispose();
    super.dispose();
  }

  /// Del campo y no de la pantalla: si no, al volver del mapa o del calendario el teclado sale otra vez.
  void _soltarTeclado() => FocusManager.instance.primaryFocus?.unfocus();

  void _poner(Propuesta p) {
    setState(() {
      _p = p.con(fallo: () => null);
      _error = null;
    });
    unawaited(ref.read(actividadesProvider.notifier).guardarBorrador(_p));
  }

  Future<void> _elegirPunto() async {
    _soltarTeclado();
    final elegido = await ElegirPuntoPantalla.abrir(
      context,
      titulo: '¿Dónde es?',
      boton: 'Es aquí',
      inicial: _p.punto ?? ref.read(aquiProvider),
    );
    if (!mounted || elegido == null) return;
    if (_sitio.text.trim().isEmpty) {
      _sitio.text = elegido.lugar?.direccion ?? '';
    }
    _poner(_p.con(punto: elegido.punto, sitio: _sitio.text));
  }

  Future<void> _elegirDia() async {
    _soltarTeclado();
    final hoy = ref.read(relojProvider)();
    final puesto = _p.dia == null ? hoy : diaDeCuba(_p.dia!);
    final dia = await elegirDia(
      context,
      titulo: '¿Qué día es?',
      hoy: hoy,
      desde: hoy,
      hasta: hoy.add(const Duration(days: 365)),
      puesto: puesto.isBefore(hoy) ? hoy : puesto,
    );
    if (!mounted || dia == null) return;
    final d = enCuba(dia);
    String dos(int n) => '$n'.padLeft(2, '0');
    _poner(_p.con(dia: '${d.ano}-${dos(d.mes)}-${dos(d.dia)}'));
  }

  Future<void> _elegirHora({required bool empieza}) async {
    _soltarTeclado();
    final [h, m] = ((empieza ? _p.de : _p.a) ?? _p.de ?? '20:00').split(':');
    final elegida = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.parse(h), minute: int.parse(m)),
      helpText: empieza ? '¿A qué hora empieza?' : '¿A qué hora acaba?',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
      hourLabelText: 'Hora',
      minuteLabelText: 'Minutos',
      errorInvalidText: 'Escribe una hora correcta',
    );
    if (!mounted || elegida == null) return;
    final hora =
        '${'${elegida.hour}'.padLeft(2, '0')}:${'${elegida.minute}'.padLeft(2, '0')}';
    _poner(empieza ? _p.con(de: hora) : _p.con(a: hora));
  }

  /// Lo que falta, sin gastar datos en preguntarlo.
  String? get _falta {
    final falta = _p.falta;
    if (falta != null) return falta;
    if (_p.pasada(ref.read(relojProvider)())) return 'Esa hora ya pasó.';
    final antes = ref
        .read(actividadesProvider)
        .lista
        ?.mias
        .where((m) => m.id == _p.id)
        .firstOrNull;
    return antes != null &&
            antes.estado == EstadoPropuesta.rechazada &&
            antes.igualQue(_p)
        ? 'Cambia algo antes: con lo mismo no se publica.'
        : null;
  }

  Future<void> _mandar() async {
    _soltarTeclado();
    if (_falta case final falta?) return setState(() => _error = falta);
    setState(() {
      _mandando = true;
      _error = null;
    });
    final queda = await ref.read(actividadesProvider.notifier).mandar(_p);
    if (!mounted) return;
    if (queda.estado == EstadoPropuesta.borrador) {
      return setState(() {
        _mandando = false;
        _p = queda;
        _error = queda.fallo;
      });
    }
    await Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute(builder: (_) => PropuestaPantalla(queda)),
    );
  }

  Future<void> _borrar() async {
    final si = await confirmar(
      context,
      titulo: '¿Borrar lo escrito?',
      detalle: _p.corrige
          ? 'Se pierden los cambios. La que mandaste sigue como estaba.'
          : 'No se ha mandado a nadie.',
      si: 'Borrar',
      no: 'Seguir escribiendo',
      icono: Icons.delete,
    );
    if (!si || !mounted) return;
    await ref.read(actividadesProvider.notifier).olvidar(_p.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final e = ref.watch(actividadesProvider);
    final ahora = ref.read(relojProvider)();
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final gastadas =
        !_p.corrige &&
        e.lista?.quedan == 0 &&
        e.visto != null &&
        enCuba(e.visto!).fecha == enCuba(ahora).fecha;
    return PantallaConPie(
      cabecera: Cabecera(
        titulo: _p.corrige ? 'Corregir la actividad' : 'Proponer actividad',
        accion: const BotonAyuda(guia: guiaProponer, vidrio: false),
      ),
      cuerpo: [
        Campo(
          claveCampo: const Key('campo-que-es'),
          etiqueta: '¿Qué es?',
          controlador: _nombre,
          pista: 'Fiesta de la cuadra',
          mayusculas: TextCapitalization.sentences,
          alCambiar: (t) => _poner(_p.con(nombre: t)),
        ),
        const SizedBox(height: Medidas.m),
        const EtiquetaGrupo('Tipo'),
        const SizedBox(height: Medidas.s),
        Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.s,
          children: [
            for (final t in e.lista?.tipos ?? const <TipoActividad>[])
              ChipOpcion(
                key: Key('tipo-${t.nombre}'),
                texto: t.nombre,
                icono: _p.tipo == t.nombre
                    ? Icons.check
                    : iconoDeClave(t.icono),
                seleccionado: _p.tipo == t.nombre,
                alPulsar: () => _poner(_p.con(tipo: t)),
              ),
          ],
        ),
        const SizedBox(height: Medidas.m),
        ListaFilas(
          filas: [
            FilaAccion(
              key: const Key('punto-propuesta'),
              icono: Icons.place,
              titulo: 'Dónde es',
              detalle: _p.punto == null
                  ? 'Toca para poner el punto en el mapa'
                  : 'El punto ya está puesto. Toca para cambiarlo',
              tono: _p.punto == null ? Tono.neutro : Tono.exito,
              alPulsar: _elegirPunto,
            ),
            FilaAccion(
              key: const Key('dia-propuesta'),
              icono: Icons.event,
              titulo: 'Qué día',
              detalle: _p.dia == null
                  ? 'Toca para elegirlo'
                  : diaTexto(diaDeCuba(_p.dia!), ahora),
              alPulsar: _elegirDia,
            ),
            FilaAccion(
              key: const Key('empieza-propuesta'),
              icono: Icons.schedule,
              titulo: 'A qué hora empieza',
              detalle: _p.de == null
                  ? 'Toca para elegirla'
                  : horaDicha(_p.de!, de24: de24),
              alPulsar: () => _elegirHora(empieza: true),
            ),
            FilaAccion(
              key: const Key('acaba-propuesta'),
              icono: Icons.schedule,
              titulo: 'A qué hora acaba',
              detalle: _p.a == null
                  ? 'Toca para elegirla'
                  : '${horaDicha(_p.a!, de24: de24)}${_p.de != null && _p.a!.compareTo(_p.de!) < 0 ? ' del día siguiente' : ''}',
              alPulsar: () => _elegirHora(empieza: false),
            ),
          ],
        ),
        const SizedBox(height: Medidas.m),
        Campo(
          claveCampo: const Key('campo-sitio'),
          etiqueta: 'Cómo se llama el sitio',
          controlador: _sitio,
          pista: 'Parque Vidal',
          mayusculas: TextCapitalization.sentences,
          alCambiar: (t) => _poner(_p.con(sitio: t)),
        ),
        const SizedBox(height: Medidas.m),
        Campo(
          claveCampo: const Key('campo-detalle'),
          etiqueta: 'Algo más (si quieres)',
          controlador: _detalle,
          pista: 'Con música en vivo',
          mayusculas: TextCapitalization.sentences,
          lineas: 3,
          alCambiar: (t) => _poner(_p.con(detalle: t)),
        ),
        if (notaHoraCuba(ahora) case final nota?) ...[
          const SizedBox(height: Medidas.m),
          nota,
        ],
        const SizedBox(height: Medidas.m),
        const Nota(
          texto: 'La revisa una persona antes de publicarla.',
          icono: Icons.verified_user,
        ),
        if (!_p.vacia && !_mandando) ...[
          const SizedBox(height: Medidas.s),
          EnlaceAccion(
            key: const Key('borrar-propuesta'),
            texto: 'Borrar lo escrito',
            icono: Icons.delete,
            peligro: true,
            alPulsar: _borrar,
          ),
        ],
      ],
      pie: [
        if (_error case final error?) ...[
          Nota(
            key: const Key('falta-propuesta'),
            texto: error,
            icono: Icons.error,
            tono: TonoNota.error,
          ),
          const SizedBox(height: Medidas.s),
        ] else if (gastadas) ...[
          const Nota(
            key: Key('propuestas-gastadas'),
            texto: 'Ya mandaste las que se pueden por hoy. Lo que escribas se queda guardado para mañana.',
            icono: Icons.info,
            tono: TonoNota.aviso,
          ),
          const SizedBox(height: Medidas.s),
        ],
        Boton(
          key: const Key('mandar-propuesta'),
          texto: 'Mandar a revisar',
          icono: Icons.send,
          cargando: _mandando,
          alPulsar: _mandar,
        ),
      ],
    );
  }
}

/// Cómo va una propuesta: sin mandar, esperando, no publicada y por qué.
class PropuestaPantalla extends ConsumerStatefulWidget {
  const new(this.propuesta, {super.key});

  final Propuesta propuesta;

  @override
  ConsumerState<PropuestaPantalla> createState() => _PropuestaPantallaState();
}

class _PropuestaPantallaState extends ConsumerState<PropuestaPantalla> {
  bool _ocupada = false;
  String? _error;

  Future<void> _quitar(Propuesta p) async {
    final rechazada = p.estado == EstadoPropuesta.rechazada;
    final si = await confirmar(
      context,
      titulo: rechazada ? '¿Dejarla?' : '¿Quitar la propuesta?',
      detalle: 'Se borra lo que escribiste.',
      si: rechazada ? 'Dejarla' : 'Quitarla',
      no: 'Volver',
      icono: Icons.delete,
    );
    if (!si || !mounted) return;
    final control = ref.read(actividadesProvider.notifier);
    setState(() {
      _ocupada = true;
      _error = null;
    });
    // La que no ha salido solo está en el teléfono.
    final String? error;
    if (p.estado == EstadoPropuesta.porMandar) {
      await control.olvidar(p.id);
      error = null;
    } else {
      error = await control.dejar(p);
    }
    if (!mounted) return;
    if (error == null) return Navigator.of(context).pop();
    setState(() {
      _ocupada = false;
      _error = error;
    });
  }

  Future<void> _mandarAhora(Propuesta p) async {
    setState(() => _ocupada = true);
    final queda = await ref.read(actividadesProvider.notifier).mandar(p);
    if (!mounted) return;
    setState(() {
      _ocupada = false;
      _error = queda.estado == EstadoPropuesta.porMandar
          ? 'Sigue sin haber internet. Sale sola cuando vuelva.'
          : null;
    });
  }

  void _corregir(Propuesta p) => unawaited(
    Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute(
        builder: (_) => ProponerPantalla(
          ref.read(actividadesProvider.notifier).porCorregir(p),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final sabida = ref
        .watch(actividadesProvider.select((e) => e.propuestas))
        .where((p) => p.id == widget.propuesta.id)
        .firstOrNull;
    // Salió y el servidor ya la tenía publicada: deja de estar entre las suyas.
    final p =
        sabida ??
        (widget.propuesta.estado == EstadoPropuesta.porMandar
            ? widget.propuesta.con(estado: EstadoPropuesta.publicada)
            : widget.propuesta);
    final cuando = [
      p.nombre,
      p.cuando(
        ref.read(relojProvider)(),
        de24: MediaQuery.alwaysUse24HourFormatOf(context),
      ),
    ].where((t) => t.isNotEmpty).join(' · ');
    final (titulo, nota) = switch (p.estado) {
      EstadoPropuesta.borrador => (
        'No se pudo mandar',
        p.fallo ?? 'Está a medio escribir.',
      ),
      EstadoPropuesta.porMandar => (
        'Sale sola al volver internet',
        'Está guardada en este teléfono. No la escribas otra vez.',
      ),
      EstadoPropuesta.porRevisar => (
        'La estamos revisando',
        'Te decimos aquí si se publica. Nadie más la ve todavía.',
      ),
      EstadoPropuesta.rechazada => (
        'No se publicó',
        'Lo demás está bien y no se pierde.',
      ),
      EstadoPropuesta.pasada => (
        'Se pasó la hora',
        'No llegamos a mirarla a tiempo. Puedes quitarla o mandarla con otro día.',
      ),
      EstadoPropuesta.publicada => (
        'Ya está publicada',
        'Ya la ven los demás.',
      ),
      EstadoPropuesta.quitada => (
        'Ya no está',
        'La quitamos de la lista.',
      ),
    };
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: 'Tu propuesta',
        accion: BotonAyuda(guia: guiaPropuesta, vidrio: false),
      ),
      cuerpo: [
        MensajeCentrado(
          key: const Key('estado-propuesta'),
          icono: iconoPropuesta(p),
          titulo: titulo,
          detalle: cuando,
          tono: switch (p.estado) {
            EstadoPropuesta.rechazada ||
            EstadoPropuesta.borrador => Tono.peligro,
            EstadoPropuesta.publicada => Tono.exito,
            _ => Tono.primario,
          },
        ),
        if (p.motivo case final motivo?
            when p.estado == EstadoPropuesta.rechazada) ...[
          Nota(
            key: const Key('motivo-propuesta'),
            texto: motivo,
            icono: Icons.error,
            tono: TonoNota.error,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        Nota(texto: nota, icono: Icons.info),
      ],
      pie: [
        if (_error case final error?) ...[
          Nota(
            key: const Key('error-propuesta'),
            texto: error,
            icono: Icons.error,
            tono: TonoNota.error,
          ),
          const SizedBox(height: Medidas.s),
        ],
        ..._botones(p),
      ],
    );
  }

  List<Widget> _botones(Propuesta p) {
    Widget corregir(String texto, TipoBoton tipo) => Boton(
      key: const Key('corregir-propuesta'),
      texto: texto,
      icono: Icons.edit,
      tipo: tipo,
      alPulsar: _ocupada ? null : () => _corregir(p),
    );
    Widget quitar(String texto) => Boton(
      key: const Key('dejar-propuesta'),
      texto: texto,
      icono: Icons.delete,
      tipo: TipoBoton.tonal,
      cargando: _ocupada && p.estado != EstadoPropuesta.porMandar,
      alPulsar: _ocupada ? null : () => _quitar(p),
    );
    const hueco = SizedBox(height: Medidas.s);
    final volver = Boton(
      key: const Key('volver-a-actividades'),
      texto: 'Volver a actividades',
      alPulsar: () => Navigator.of(context).pop(),
    );
    return switch (p.estado) {
      EstadoPropuesta.borrador => [corregir('Corregirla', TipoBoton.primario)],
      EstadoPropuesta.porMandar => [
        Boton(
          key: const Key('mandar-ahora'),
          texto: 'Mandar ahora',
          icono: Icons.send,
          cargando: _ocupada,
          alPulsar: () => _mandarAhora(p),
        ),
        hueco,
        corregir('Cambiarla', TipoBoton.tonal),
        hueco,
        quitar('Quitarla'),
      ],
      EstadoPropuesta.porRevisar => [
        volver,
        hueco,
        corregir('Cambiarla', TipoBoton.tonal),
        hueco,
        quitar('Quitarla'),
      ],
      EstadoPropuesta.rechazada => [
        corregir('Corregirla', TipoBoton.primario),
        hueco,
        quitar('Dejarla'),
      ],
      EstadoPropuesta.pasada => [
        corregir('Mandarla con otro día', TipoBoton.primario),
        hueco,
        quitar('Quitarla'),
      ],
      EstadoPropuesta.publicada || EstadoPropuesta.quitada => [volver],
    };
  }
}
