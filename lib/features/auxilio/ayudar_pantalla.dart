import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart' show Hoja;
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/auxilio/avisos_ayuda.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart'
    show FilaAbrir;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';

/// En el inicio, con los demás avisos: alguien necesita ayuda cerca. No se abre sola: las solicitudes siguen delante.
class FilaAyudar extends StatelessWidget {
  const new(this.cerca, {super.key});

  final Auxilio cerca;

  @override
  Widget build(BuildContext context) => FilaAbrir(
    key: const Key('fila-ayudar'),
    icono: Icons.sos,
    titulo: queYDonde(cerca),
    detalle: 'Un conductor necesita ayuda',
    alPulsar: () => context.push(Rutas.ayudar).ignore(),
  );
}

/// En Perfil: «Quiero ayudar a otros». Vale al tocarlo; sin internet se manda al volver.
class FilaQuieroAyudar extends ConsumerWidget {
  const new({super.key});

  Future<void> _cambiar(BuildContext context, WidgetRef ref, bool si) async {
    final avisos = ScaffoldMessenger.of(context);
    final fallo = await ref
        .read(auxilioProvider.notifier)
        .quieroAyudar(si: si);
    if (fallo == null || fallo.dudoso || !avisos.mounted) return;
    avisos.showSnackBar(SnackBar(content: Text(fallo.mensaje)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final km = ref.watch(funcionesProvider.select((f) => f.auxilio?.km ?? 5));
    final estado = ref.watch(auxilioProvider);
    final si = quiereAyudar(estado, ref.watch(perfilProvider).value);
    return FilaInterruptor(
      key: const Key('interruptor-ayudar'),
      titulo: 'Quiero ayudar a otros',
      detalle: estado.quiere != null && estado.sinRed
          ? 'Sin internet. Se guarda en cuanto vuelva'
          : si
          ? 'Te avisamos a menos de $km km si estás disponible'
          : 'Apagado. Enciéndelo y te avisamos a menos de $km km',
      valor: si,
      alCambiar: (si) => unawaited(_cambiar(context, ref, si)),
    );
  }
}

/// AU2 · Lo que le pasa a otro y a cuánto está, para decir si va. Antes de ir, ni nombre, ni teléfono, ni el sitio exacto.
class AyudarPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AyudarPantalla> createState() => _AyudarPantallaState();
}

class _AyudarPantallaState extends ConsumerState<AyudarPantalla> {
  /// La que se enseña: no cambia mientras se contesta ni mientras se va la pantalla.
  Auxilio? _ultima;
  bool _yendo = false;
  bool _saliendo = false;

  /// Por qué ya no puede ir.
  PedidoFallido? _fin;

  /// Por qué no salió «Voy a ayudar». Se puede repetir.
  String? _fallo;

  AuxilioControl get _control => ref.read(auxilioProvider.notifier);

  void _irse() {
    if (_saliendo) return;
    _saliendo = true;
    final paginas = Navigator.of(context);
    if (paginas.canPop()) {
      paginas.pop();
    } else {
      context.go(Rutas.inicio);
    }
  }

  void _abrirAyuda() {
    if (_saliendo) return;
    _saliendo = true;
    context.pushReplacement(Rutas.ayuda).ignore();
  }

  Future<void> _voy(String id) async {
    setState(() {
      _yendo = true;
      _fallo = null;
    });
    final fallo = await _control.voy(id);
    if (!mounted || _saliendo) return;
    if (ref.read(auxilioProvider).actual?.id == id) {
      return _abrirAyuda();
    }
    setState(() {
      _yendo = false;
      if (fallo == null) return;
      if (fallo.dudoso) {
        _fallo = falloTexto(fallo);
      } else {
        _fin = fallo;
      }
    });
  }

  void _ahoraNo() {
    _irse();
    unawaited(_control.ahoraNo());
  }

  @override
  Widget build(BuildContext context) {
    // «Voy» llegó aunque se perdiera la respuesta.
    ref.listen(auxilioProvider.select((e) => e.actual?.id), (_, id) {
      if (!_yendo && id != null && id == _ultima?.id) _abrirAyuda();
    });
    // Le salió un viaje, o dejó de estar disponible: esto no lo tapa.
    ref.listen(ayudaCercaProvider, (_, ahora) {
      if (ahora != null ||
          _yendo ||
          _fin != null ||
          ref.read(auxilioProvider).cerca == null) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _irse();
      });
    });
    final cerca = ref.watch(ayudaCercaProvider);
    if (!_yendo && !_saliendo) _ultima = cerca;
    final f = _ultima;
    return _fin != null || f == null ? _acabo() : _ficha(f);
  }

  Widget _ficha(Auxilio f) {
    final p = Paleta.de(context);
    final yo = ref.watch(
      compartirPosicionProvider.select((e) => e.lectura?.punto),
    );
    final alli = f.punto ?? MapaCuba.cuba;
    final que = Semantics(
      header: true,
      child: Text(
        queYDonde(f),
        key: const Key('ayudar-que'),
        style: Letra.titular(Letra.titulo, color: p.primarioTexto),
      ),
    );
    final etiquetas = Wrap(
      spacing: Medidas.s,
      runSpacing: Medidas.s,
      children: [
        const Etiqueta(
          texto: 'Necesita ayuda',
          icono: Icons.sos,
          tono: Tono.primario,
        ),
        Etiqueta(
          texto: f.pago ? 'Paga, a acordar' : 'Gratis',
          icono: f.pago ? Icons.payments : Icons.volunteer_activism,
          tono: Tono.neutro,
        ),
      ],
    );
    final nota = f.nota == null
        ? null
        : Nota(texto: '«${f.nota}»', icono: Icons.sticky_note_2);
    final transporte = [
      ?f.con?.transporte?.nombre,
      [?f.con?.marca, ?f.con?.color?.toLowerCase()].join(' '),
    ].where((t) => t.isNotEmpty).join(' · ');
    final quien = transporte.isEmpty
        ? null
        : Row(
            children: [
              IconoCirculo(
                icono: (f.con?.transporte ?? TipoTransporte.moto).icono,
                tono: Tono.neutro,
              ),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Text(
                  transporte,
                  style: const TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          );
    final fallo = _fallo == null ? null : ErrorViaje(_fallo!);
    final voy = Boton(
      key: const Key('voy-a-ayudar'),
      texto: 'Voy a ayudar',
      icono: Icons.check_circle,
      alto: 64,
      cargando: _yendo,
      alPulsar: () => unawaited(_voy(f.id)),
    );
    final ahoraNo = Boton(
      key: const Key('ahora-no'),
      texto: 'Ahora no',
      tipo: TipoBoton.tonal,
      alPulsar: _yendo ? null : _ahoraNo,
    );
    final aLaVista = hojaApretada(context)
        ? [que, ?fallo, voy, ahoraNo, etiquetas, ?nota, ?quien]
        : [que, etiquetas, ?nota, ?quien, ?fallo, voy, ahoraNo];
    return ConCamino(
      desde: yo,
      hasta: alli,
      tipo:
          ref.watch(vehiculoGuardadoProvider).value?.tipo ??
          TipoTransporte.moto,
      builder: (context, camino) => Scaffold(
        body: MapaViaje(
          puntos: [?yo, alli],
          seguir: yo,
          trazo: camino.trazo,
          marcadores: [
            marcadorAyuda(alli, 'Quien pide ayuda'),
            if (yo != null) marcadorTu(yo),
          ],
          alVolver: _irse,
          ayuda: const BotonAyuda(guia: guiaAyudar),
          hoja: Hoja(
            separacion: Medidas.sm,
            recogidos: aLaVista.length,
            children: [
              ...aLaVista,
              const Nota(
                texto: 'El sitio es aproximado. El exacto lo verás si dices que vas.',
                icono: Icons.info,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Otro llegó antes, o ya no hace falta. No se sabe quién la pidió: no se le nombra.
  Widget _acabo() {
    final (icono, tono, titulo, detalle) = switch (_fin) {
      PedidoFallido(campo: 'otro') => (
        Icons.volunteer_activism,
        Tono.exito,
        'Ya va otra persona',
        'No está solo. Gracias por querer ir.',
      ),
      PedidoFallido(cambioDeEstado: true, campo: 'cerrado' || null) || null => (
        Icons.info,
        Tono.primario,
        'Ya no hace falta',
        'Va otra persona o se cerró el aviso. Gracias por querer ir.',
      ),
      PedidoFallido(:final mensaje) => (
        Icons.info,
        Tono.primario,
        'Ahora no puedes ir',
        mensaje,
      ),
    };
    return PantallaConPie(
      enBarra: true,
      cabecera: Cabecera(titulo: 'Ayuda', alVolver: _irse),
      cuerpo: [
        MensajeCentrado(
          icono: icono,
          tono: tono,
          titulo: titulo,
          detalle: detalle,
          claveTitulo: const Key('ayudar-final'),
        ),
      ],
      pie: [
        Boton(
          key: const Key('boton-al-inicio'),
          texto: 'Ver solicitudes',
          alPulsar: _irse,
        ),
      ],
    );
  }
}
