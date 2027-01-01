import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/cerca/cerca_control.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores_vista.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart'
    show haceTexto;
import 'package:soliciviajemoto/features/niveles/insignia.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/cuenta_atras.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/ofertas_control.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_cerrado.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show letraMuyGrande;
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/pedidos/viajes_acordados.dart';
import 'package:soliciviajemoto/features/perfil/telefono_cliente.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/uso/contactos.dart';

/// P07 · El pedido abierto: esperando precios y eligiendo.
class OfertasPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<OfertasPantalla> createState() => _OfertasPantallaState();
}

class _OfertasPantallaState extends ConsumerState<OfertasPantalla>
    with EnPrimerPlano {
  OfertasControl get _control => ref.read(ofertasProvider.notifier);

  /// El pedido que se abrió: al cerrarse pasa a ir delante otro viaje, que no es este.
  String? _id;

  EnCurso? _enCurso() => ref.read(
    enCursoDeProvider(
      _id ??= ref.read(pedidoEnCursoProvider).value?.solicitud.id,
    ),
  );

  @override
  void alCambiarPlano({required bool visible}) {
    if (visible && _salir(_enCurso())) return;
    _control.delante(visible: visible);
  }

  /// Sin pedido, al inicio; con conductor, a sus datos. true si se va.
  bool _salir(EnCurso? enCurso) {
    if (enCurso != null && !enCurso.asignada) return false;
    // Si hay una pregunta abierta encima («¿Cancelar?»), se cierra con la pantalla.
    Navigator.of(context).popUntil((r) => r is! PopupRoute);
    if (enCurso == null) {
      context.go(Rutas.inicio);
    } else {
      context.pushReplacement(Rutas.miViaje(enCurso.solicitud.id));
    }
    return true;
  }

  /// Lo de arriba del todo, para volver ahí al cambiar el orden.
  final GlobalKey _claveLista = GlobalKey();

  void _arriba() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final c = _claveLista.currentContext;
    if (c != null) Scrollable.maybeOf(c)?.position.jumpTo(0);
  });

  void _cambiar(Solicitud s) {
    ref.read(borradorProvider).cambiar(s, puntos: _enCurso()?.puntos);
    context.pushReplacement(Rutas.pedir);
  }

  Future<void> _menu(Solicitud s, OfertasEstado estado) async {
    // Las que tiene delante ahora: si llega otra con el menú abierto, no entra.
    final ids = {
      for (final o in estado.vistas)
        if (estado.sigue(o)) o.id,
    };
    final que = await abrirHoja<_Opcion>(
      context,
      titulo: 'Tu pedido',
      cuerpo: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.destino case final destino?) ...[
            Ruta(
              recogida: s.referencia ?? 'Donde confirmaste',
              destino: destino,
            ),
            const SizedBox(height: Medidas.sm),
          ],
          FilaAccion(
            key: const Key('cambiar-pedido'),
            suelta: true,
            icono: Icons.edit,
            titulo: 'Cambiar el pedido',
            detalle: 'Se cierra este y se abre otro igual',
            alPulsar: () => Navigator.of(context).pop(_Opcion.cambiar),
          ),
          if (ids.isNotEmpty)
            FilaAccion(
              key: const Key('boton-rechazar'),
              suelta: true,
              icono: Icons.thumb_down,
              titulo: ids.length == 1
                  ? 'Rechazar este precio'
                  : 'Rechazar estos ${ids.length} precios',
              detalle: 'El pedido sigue abierto',
              alPulsar: () => Navigator.of(context).pop(_Opcion.rechazar),
            ),
        ],
      ),
      pie: (context) => [
        Boton(
          key: const Key('cerrar-menu'),
          texto: 'Cerrar',
          tipo: TipoBoton.tonal,
          alPulsar: () => Navigator.of(context).pop(),
        ),
      ],
    );
    if (!mounted) return;
    switch (que) {
      case _Opcion.cambiar:
        _cambiar(s);
      case _Opcion.rechazar:
        await _control.rechazar(ids);
      case null:
        break;
    }
  }

  Future<void> _cancelar() async {
    final hay = ref.read(ofertasProvider).ofertas?.isNotEmpty ?? false;
    final si = await confirmar(
      context,
      titulo: '¿Cancelar el pedido?',
      detalle:
          'Los conductores dejarán de verlo${hay ? ' y se pierden sus precios' : ''}. Podrás pedir otro cuando quieras.',
      si: 'Sí, cancelar',
      no: 'Dejarlo abierto',
      icono: Icons.cancel,
    );
    if (si && mounted) await _control.cancelar();
  }

  /// Vibra al llegar una oferta con la pantalla delante (no con las que ya había al abrirla) y cuando algo no sale.
  void _vibrar(OfertasEstado? antes, OfertasEstado ahora) {
    final habia = antes?.ofertas;
    final llego =
        habia != null &&
        !identical(habia, ahora.ofertas) &&
        ahora.ofertas!.any((o) => !habia.any((h) => h.id == o.id));
    final fallo = ahora.aviso != null && antes?.aviso != ahora.aviso;
    if (llego || fallo) unawaited(HapticFeedback.mediumImpact());
  }

  bool _soloEl(EnCurso e) =>
      (e.preferente?.falta(ref.read(relojProvider)()) ?? Duration.zero) >
      Duration.zero;

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(enCursoDeProvider(_enCurso()?.solicitud.id ?? _id), (
        antes,
        ahora,
      ) {
        final estado = ref.read(ofertasProvider);
        final cerrado =
            (estado.caducada && estado.accion == null) ||
            !(antes?.abierta ?? true);
        // En la pantalla de «cerrado», a dónde ir lo deciden sus botones.
        if (ahora == null && cerrado) return;
        _salir(ahora);
      })
      ..listen(ofertasProvider, _vibrar);
    final enCurso = ref.watch(enCursoDeProvider(_id));
    final estado = ref.watch(ofertasProvider);
    if (enCurso == null || enCurso.asignada) {
      // Un instante, mientras se cambia de pantalla.
      return const Scaffold(body: SizedBox.expand());
    }
    final s = enCurso.solicitud;
    if (!enCurso.abierta) return PedidoCerrado(solicitud: s);
    if (estado.caducada && estado.accion == null) {
      return PedidoCerrado(solicitud: s.conEstado(EstadoSolicitud.caducada));
    }
    final esperando = estado.vistas.isEmpty;
    final domicilio = s.domicilio != null;
    final titulo = !esperando
        ? switch (estado.vivas) {
            0 => 'Precios',
            _ when domicilio => 'Elige quién lo lleva',
            final n => preciosTexto(n),
          }
        : estado.sinRed
        ? 'Tus precios'
        : _soloEl(enCurso)
        ? 'Esperando a ${primerNombre(enCurso.preferente!.nombre)}'
        : 'Esperando precios';
    // Con la letra muy grande, fijo arriba no dejaría sitio al pie en un teléfono pequeño: se desplaza con lo demás.
    final suelto = letraMuyGrande(context);
    final resumen = esperando
        ? null
        : Padding(
            padding: suelto
                ? const EdgeInsets.only(bottom: Medidas.sm)
                : const EdgeInsets.fromLTRB(Medidas.m, 0, Medidas.m, Medidas.s),
            child: _estado(
              titulo,
              estado,
              CuentaAtras(
                caduca: enCurso.caduca,
                construir: (_, falta) => _queda(falta),
              ),
            ),
          );
    return PantallaConPie(
      enBarra: true,
      cabecera: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Cabecera(
            titulo: titulo,
            // Salir no toca el pedido: sigue abierto y a mano en el inicio.
            alVolver: esperando ? () => context.go(Rutas.inicio) : null,
            accion: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                BotonAyuda(
                  key: ValueKey(esperando),
                  guia: esperando ? guiaEspera : guiaOfertas,
                  vidrio: false,
                ),
                if (!esperando) ...[
                  const SizedBox(width: Medidas.s),
                  BotonRedondo(
                    key: const Key('mas-opciones'),
                    icono: Icons.more_vert,
                    descripcion: 'Más opciones',
                    alPulsar: estado.accion != null
                        ? null
                        : () => _menu(s, estado),
                  ),
                ],
              ],
            ),
          ),
          if (!suelto) ?resumen,
        ],
      ),
      cuerpo: esperando ? _espera(enCurso, estado, titulo) : const [],
      porPartes: esperando
          ? null
          : [
              if (suelto) SliverToBoxAdapter(child: resumen),
              ..._lista(enCurso, estado),
            ],
      pie: esperando ? _pieEspera(enCurso, estado) : _pieLista(estado),
    );
  }

  /// Si se está al día y cuánto queda. El título cambia solo al llegar precios: el lector lo dice.
  Widget _estado(String titulo, OfertasEstado estado, Widget queda) =>
      Semantics(
        container: true,
        explicitChildNodes: true,
        liveRegion: true,
        label: titulo,
        child: Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [queda, _conexion(estado)],
        ),
      );

  Widget _queda(Duration falta, {bool puedeSalir = false}) => Semantics(
    label:
        'El pedido caduca en ${restanteTexto(falta)}${puedeSalir ? '. Puedes salir' : ''}',
    excludeSemantics: true,
    child: Text(
      '${quedaTexto(falta)}${puedeSalir ? ' · puedes salir' : ''}',
      key: const Key('cuenta-atras'),
      style: TextStyle(
        fontSize: Letra.cuerpo,
        fontWeight: FontWeight.w600,
        color: Paleta.de(context).tenue,
      ),
    ),
  );

  Widget _conexion(OfertasEstado e) => e.sinRed
      ? const Etiqueta(
          texto: 'Sin conexión',
          icono: Icons.cloud_off,
          tono: Tono.peligro,
        )
      : e.enVivo
      ? const Etiqueta(texto: 'En vivo', icono: Icons.wifi_tethering)
      : e.ofertas == null
      ? const Etiqueta(
          texto: 'Conectando…',
          icono: Icons.sync,
          tono: Tono.neutro,
        )
      : Etiqueta(
          texto: 'Se actualiza cada ${e.cada.inSeconds} s',
          icono: Icons.sync,
          tono: Tono.neutro,
        );

  // ── Con ofertas ──

  List<Widget> _lista(EnCurso enCurso, OfertasEstado estado) {
    final vistas = estado.vistas;
    final orden = estado.ordenReal;
    final ocupado = estado.accion != null;
    // Lo del teléfono: no consulta.
    final cerca = ref.watch(cercaProvider).value?.guardado;
    final recogida = enCurso.puntos?.recogida;
    return [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(key: _claveLista),
            if (enCurso.solicitud.domicilio != null) ...[
              const Nota(
                key: Key('solo-el-envio'),
                texto: 'Elige un conductor para que lo lleve. El precio es solo el envío.',
                icono: Icons.touch_app,
              ),
              const SizedBox(height: Medidas.sm),
            ],
            // Sin ningún precio no hay «más barata» que elegir.
            if (vistas.length > 1 &&
                !estado.variasMonedas &&
                vistas.any((o) => o.precio != null)) ...[
              Segmentado<Orden>(
                valor: orden,
                opciones: const [
                  (valor: Orden.barata, texto: 'Más barato', icono: null),
                  (valor: Orden.antes, texto: 'Más rápido', icono: null),
                ],
                alCambiar: (o) {
                  _control.ordenar(o);
                  _arriba();
                },
              ),
              const SizedBox(height: Medidas.sm),
            ],
          ],
        ),
      ),
      ListaPorPartes<Oferta>(
        filas: vistas,
        clave: (o) => o.id,
        separador: const SizedBox(height: Medidas.sm),
        fila: (context, o, i) => TarjetaOferta(
          key: Key('oferta-${o.id}'),
          oferta: o,
          distancia: recogida == null
              ? null
              : cerca?.distanciaDeOferta(
                  nombre: o.nombre,
                  tipo: o.tipo,
                  marca: o.marca,
                  color: o.color,
                  recogida: recogida,
                  segunOferta: o.distancia,
                ),
          // Con uno solo no hay con qué comparar, pero es el que se elige.
          mejor: i == 0,
          sigue: estado.sigue(o),
          cargando: estado.ofertaElegida == o.id,
          reintentar: estado.reintentar == o.id,
          alElegir: ocupado
              ? null
              : () => unawaited(_elegir(o, repetir: estado.reintentar == o.id)),
        ),
        // Debajo: al acabar su minuto se quita, y encima movería las ofertas.
        fin: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (enCurso.solicitud.domicilio case final d?) ...[
              const SizedBox(height: Medidas.m),
              CuentasDeQuienManda(d),
            ],
            if (_soloEl(enCurso)) ...[
              const SizedBox(height: Medidas.m),
              _preferente(enCurso),
            ],
            const PideTelefono(),
          ],
        ),
      ),
    ];
  }

  /// Sin precio fijado se avisa antes de elegir; repetir lo ya pedido no vuelve a preguntar.
  Future<void> _elegir(Oferta o, {required bool repetir}) async {
    if (o.precio == null && !repetir) {
      final nombre = primerNombre(o.nombre);
      final domicilio = _enCurso()?.solicitud.domicilio != null;
      final si = await confirmar(
        context,
        titulo: domicilio
            ? 'Acuerda el precio del envío antes de dárselo'
            : 'Acuerda el precio con el conductor antes de subir',
        detalle:
            '$nombre no ha puesto precio. Al elegirlo verás su teléfono, con el botón «Llamar».',
        si: 'Elegir a $nombre',
        no: 'Ver los precios',
        icono: Icons.handshake,
        peligro: false,
      );
      if (!si || !mounted) return;
    }
    final fallo = await _control.aceptar(o);
    if (fallo == null || !mounted) return;
    if (fallo.campo == topeAcordados) {
      return ensenarAcordados(context, ref, fallo.mensaje);
    }
    await _aunqueNoSeVea(o, fallo);
  }

  /// No se sabe del conductor hace rato: puede no venir. Decide el cliente, y al elegirlo ya tiene su teléfono.
  Future<void> _aunqueNoSeVea(Oferta o, PedidoFallido fallo) async {
    final nombre = primerNombre(o.nombre);
    final que = await abrirHoja<bool>(
      context,
      titulo: fallo.campo == noDisponible
          ? '$nombre ya no está disponible'
          : fallo.minutos == null
          ? 'No vemos a $nombre hace rato'
          : 'No vemos a $nombre desde ${haceTexto(Duration(minutes: fallo.minutos!))}',
      cuerpo: (_, _) => const Text(
        'Puede que no venga. Si lo eliges, llámalo para estar seguro.',
      ),
      pie: (context) => [
        Boton(
          key: const Key('elegir-y-llamar'),
          texto: 'Elegirlo y llamar',
          icono: Icons.call,
          alPulsar: () => Navigator.of(context).pop(true),
        ),
        Boton(
          key: const Key('elegir-igual'),
          texto: 'Elegirlo sin llamar',
          tipo: TipoBoton.tonal,
          alPulsar: () => Navigator.of(context).pop(false),
        ),
        Boton(
          key: const Key('ver-otros-precios'),
          texto: 'Ver otros precios',
          tipo: TipoBoton.tonal,
          alPulsar: () => Navigator.of(context).pop(),
        ),
      ],
    );
    if (que == null || !mounted) return;
    final id = _id;
    // La pantalla cambia a la del viaje antes de llamar.
    final caja = ProviderScope.containerOf(context, listen: false);
    final otro = await _control.aceptar(o, aunqueNoSeVea: true);
    if (otro != null) {
      if (mounted) await ensenarAcordados(context, ref, otro.mensaje);
      return;
    }
    final viaje = caja.read(enCursoDeProvider(id))?.viaje;
    if (que && viaje?.telefono != null) {
      caja.read(telefonoProvider).llamar(viaje!.telefono!).ignore();
      unawaited(
        caja
            .read(contactosProvider)
            .apuntar(Medio.llamada, Origen.viaje(viaje.id)),
      );
    }
  }

  /// Lo nuevo sale aquí abajo y no encima de la lista: ahí la empujaría, y elegir es de un toque.
  List<Widget> _pieLista(OfertasEstado estado) {
    final nuevas = estado.nuevas.length;
    return [
      if (estado.aviso case final aviso?) _aviso(aviso),
      if (estado.accion == Accion.rechazar)
        const Boton(
          texto: 'Rechazando…',
          tipo: TipoBoton.tonal,
          alto: Medidas.altoToque,
          cargando: true,
          alPulsar: _nada,
        )
      else if (nuevas > 0 && estado.accion != Accion.cancelar)
        _Aparecer(
          child: Semantics(
            liveRegion: true,
            child: Boton(
              key: const Key('ver-nuevas'),
              texto: nuevas == 1
                  ? '1 precio nuevo · verlo'
                  : '$nuevas precios nuevos · verlos',
              tipo: TipoBoton.tonal,
              icono: Icons.arrow_upward,
              alto: Medidas.altoToque,
              alPulsar: estado.accion != null
                  ? null
                  : () {
                      _control.verNuevas();
                      _arriba();
                    },
            ),
          ),
        ),
      const SizedBox(height: Medidas.s),
      // Abajo del todo: lo que aparezca encima no lo mueve.
      _botonCancelar(estado, 'Cancelar pedido'),
    ];
  }

  Widget _botonCancelar(OfertasEstado estado, String texto) {
    final cancelando = estado.accion == Accion.cancelar;
    return Boton(
      key: const Key('boton-cancelar-pedido'),
      texto: cancelando ? 'Cancelando…' : texto,
      icono: Icons.cancel,
      tipo: TipoBoton.peligro,
      alto: Medidas.altoToque,
      margen: Medidas.sm,
      cargando: cancelando,
      alPulsar: estado.accion == null || cancelando ? _cancelar : null,
    );
  }

  static void _nada() {}

  Widget _aviso(String texto) => Padding(
    padding: const EdgeInsets.only(bottom: Medidas.s),
    // Con la letra muy grande se desplaza en vez de comerse la lista.
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height / 5,
      ),
      child: SingleChildScrollView(
        child: Nota(
          key: const Key('aviso-ofertas'),
          texto: texto,
          icono: Icons.error,
          tono: TonoNota.error,
        ),
      ),
    ),
  );

  // ── Esperando ──

  /// Sin precios tanto rato, se dice cuánto lleva.
  static const _esperaLarga = Duration(minutes: 5);

  List<Widget> _espera(EnCurso enCurso, OfertasEstado estado, String titulo) {
    // Lo del teléfono: no consulta.
    final guardados =
        ref.watch(misConductoresProvider.select((e) => e.visibles)) ??
        const <ConductorGuardado>[];
    return [
      // Cambia de minuto en minuto.
      CuentaAtras(
        caduca: enCurso.caduca,
        construir: (context, falta) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _estado(titulo, estado, _queda(falta, puedeSalir: true)),
            if (_trayecto(enCurso.solicitud) case final trayecto?) ...[
              const SizedBox(height: Medidas.xs),
              Text(
                trayecto,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: Letra.pequeno,
                  color: Paleta.de(context).tenue,
                ),
              ),
            ],
            const SizedBox(height: Medidas.sm),
            if (estado.sinRed) ...[
              const Nota(
                texto: 'Sin conexión: no podemos ver tus precios.',
                icono: Icons.cloud_off,
                tono: TonoNota.error,
              ),
              const SizedBox(height: Medidas.sm),
            ] else if (enCurso.preferente != null) ...[
              _preferente(enCurso),
              const SizedBox(height: Medidas.sm),
            ],
            _hueco(enCurso, estado, (duracionPedido - falta).inMinutes),
            const PideTelefono(),
            if (guardados.isNotEmpty) ..._losTuyos(guardados),
          ],
        ),
      ),
    ];
  }

  static String? _trayecto(Solicitud s) => switch ((s.referencia, s.destino)) {
    (final r?, final d?) => 'De $r a $d',
    (null, final d?) => 'A $d',
    (final r?, null) => 'De $r',
    _ => null,
  };

  /// El sitio del primer precio, con lo que se sabe mientras tanto.
  Widget _hueco(EnCurso enCurso, OfertasEstado estado, int minutos) {
    final p = Paleta.de(context);
    final enviado = enCurso.conductoresCerca;
    final (titulo, detalle) = estado.sinRed
        ? ('Sigue abierto', 'Lo volvemos a mirar solos')
        : (
            estado.rechazo ? 'Aquí sale el siguiente' : 'Aquí sale el primero',
            estado.rechazo || _soloEl(enCurso)
                ? null
                : minutos >= _esperaLarga.inMinutes
                ? '$minutos min sin precios todavía'
                : switch (enviado) {
                    null => null,
                    0 => 'No había conductores cerca al pedirlo. Si alguno se pone disponible, lo verá.',
                    1 => '1 conductor cerca al pedirlo',
                    final n => '$n conductores cerca al pedirlo',
                  },
          );
    return MergeSemantics(
      child: Container(
        key: const Key('primer-precio'),
        constraints: const BoxConstraints(minHeight: 80),
        padding: const EdgeInsets.all(Medidas.m),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
          border: Border.all(color: p.borde, width: 2),
        ),
        child: Row(
          children: [
            // Quieto: una rueda girando no deja de gastar batería.
            Icon(Icons.hourglass_top, size: 32, color: p.tenue),
            const SizedBox(width: Medidas.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    style: const TextStyle(
                      fontSize: Letra.cuerpo,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (detalle != null)
                    Text(
                      detalle,
                      style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Hasta tres guardados con teléfono, los libres primero, y la lista entera.
  List<Widget> _losTuyos(List<ConductorGuardado> guardados) {
    final conTelefono = [
      for (final c in guardados)
        if (c.telefono != null && c.disponible == true) c,
      for (final c in guardados)
        if (c.telefono != null && c.disponible != true) c,
    ].take(3).toList();
    final enColumna = letraMuyGrande(context);
    final tarjetas = [for (final c in conTelefono) _tuyo(c, enColumna)];
    return [
      const SizedBox(height: Medidas.m),
      Semantics(
        header: true,
        child: Text(
          'Mientras, llama a los tuyos',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      const SizedBox(height: Medidas.s),
      if (enColumna)
        for (final t in tarjetas) ...[t, const SizedBox(height: Medidas.s)]
      else if (tarjetas.isNotEmpty)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: Medidas.s),
                Expanded(
                  child: i < tarjetas.length
                      ? tarjetas[i]
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      EnlaceAccion(
        key: const Key('llamar-guardado'),
        texto: 'Ver todos mis conductores',
        icono: Icons.people,
        alPulsar: () => ConductoresSoloVer.abrir(context, guardados),
      ),
    ];
  }

  Widget _tuyo(ConductorGuardado c, bool enFila) {
    final p = Paleta.de(context);
    final nombre = primerNombre(c.nombre);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    final texto = [
      Text(
        nombre,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: Letra.cuerpo,
          fontWeight: FontWeight.w700,
        ),
      ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.call, size: 16, color: p.exito),
          const SizedBox(width: Medidas.xs),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Llamar',
                style: TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                  color: p.exito,
                ),
              ),
            ),
          ),
        ],
      ),
    ];
    final avatar = Avatar(iniciales: inicialesDe(c.nombre));
    return Semantics(
      button: true,
      label: 'Llamar a $nombre',
      excludeSemantics: true,
      onTap: () => _llamar(c),
      child: Material(
        key: Key('llamar-${c.id}'),
        color: p.superficie,
        borderRadius: radio,
        child: InkWell(
          borderRadius: radio,
          onTap: () => _llamar(c),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Medidas.xs,
              vertical: Medidas.sm,
            ),
            // Con la letra muy grande, una fila cada uno.
            child: enFila
                ? Row(
                    children: [
                      const SizedBox(width: Medidas.s),
                      avatar,
                      const SizedBox(width: Medidas.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: texto,
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      avatar,
                      const SizedBox(height: Medidas.xs),
                      ...texto,
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  void _llamar(ConductorGuardado c) => contactar(
    context,
    ref,
    Medio.llamada,
    c.telefono!,
    origen: Origen.guardado(c.id),
  );

  Widget _preferente(EnCurso enCurso) => AvisoPreferente(
    // Otro pedido, otra cuenta.
    key: ValueKey(enCurso.solicitud.id),
    preferente: enCurso.preferente!,
    alAcabar: () => setState(() {}),
  );

  List<Widget> _pieEspera(EnCurso enCurso, OfertasEstado estado) {
    final cambiar = Boton(
      key: const Key('cambiar-pedido'),
      texto: 'Cambiar',
      icono: Icons.edit,
      tipo: TipoBoton.tonal,
      margen: Medidas.sm,
      alto: Medidas.altoToque,
      alPulsar: estado.accion != null
          ? null
          : () => _cambiar(enCurso.solicitud),
    );
    final cancelar = _botonCancelar(estado, 'Cancelar');
    return [
      if (estado.aviso case final aviso?) _aviso(aviso),
      if (letraMuyGrande(context)) ...[
        cambiar,
        const SizedBox(height: Medidas.s),
        cancelar,
      ] else
        Row(
          children: [
            Expanded(child: cambiar),
            const SizedBox(width: Medidas.s),
            Expanded(child: cancelar),
          ],
        ),
    ];
  }
}

enum _Opcion { cambiar, rechazar }

/// Aparece en 200 ms sin mover nada; con las animaciones apagadas, de golpe.
class _Aparecer extends StatelessWidget {
  const new({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200),
    builder: (_, valor, hijo) => Opacity(opacity: valor, child: hijo),
    child: child,
  );
}

/// «Yunior lo ve primero · 45 s» y, al acabar, que ya lo ven todos.
class AvisoPreferente extends ConsumerStatefulWidget {
  const new({required this.preferente, required this.alAcabar, super.key});

  final Preferente preferente;

  /// Se acabó su minuto con la pantalla delante.
  final VoidCallback alAcabar;

  @override
  ConsumerState<AvisoPreferente> createState() => _AvisoPreferenteState();
}

class _AvisoPreferenteState extends ConsumerState<AvisoPreferente> {
  Timer? _reloj;

  Duration get _falta => widget.preferente.falta(ref.read(relojProvider)());

  @override
  void initState() {
    super.initState();
    if (_falta == Duration.zero) return;
    _reloj = Timer.periodic(const Duration(seconds: 1), (reloj) {
      setState(() {});
      if (_falta > Duration.zero) return;
      reloj.cancel();
      widget.alAcabar();
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nombre = primerNombre(widget.preferente.nombre);
    final falta = _falta;
    final segundos = (falta.inMilliseconds / 1000).ceil();
    final corre = falta > Duration.zero;
    final (primero, despues) = corre
        ? ('$nombre lo ve primero', 'Después, todos los de cerca')
        : widget.preferente.hasta == null
        ? ('$nombre no podía recibirlo ahora', 'Salió para todos los de cerca')
        : ('$nombre lo vio primero', 'Ya lo ven todos los de cerca');
    return Semantics(
      key: const Key('aviso-preferente'),
      // Se dice al cambiar de fase, no a cada segundo.
      liveRegion: true,
      label: '$primero${corre ? ', durante un minuto' : ''}. $despues',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LineaEstado(
            key: corre ? const Key('cuenta-preferente') : null,
            texto: corre ? '$primero · $segundos\u00a0s' : primero,
            avance: corre ? Avance.ahora : Avance.hecho,
          ),
          const SizedBox(height: Medidas.sm),
          LineaEstado(
            texto: despues,
            avance: corre ? Avance.falta : Avance.hecho,
          ),
        ],
      ),
    );
  }
}

/// Un precio: primero cuánto, luego quién y en qué, y «Elegir». La primera, con borde y botón amarillos.
///
/// Mide lo mismo cambie lo que cambie su botón: una lista que se mueve sola haría elegir a otro.
class TarjetaOferta extends StatelessWidget {
  const new({
    required this.oferta,
    required this.mejor,
    required this.alElegir,
    super.key,
    this.distancia,
    this.sigue = true,
    this.cargando = false,
    this.reintentar = false,
  });

  final Oferta oferta;

  /// La misma que en la lista de conductores; null si solo se sabe la de la oferta.
  final int? distancia;
  final bool mejor;

  /// false: el conductor la retiró o ya no vale. Se queda en su sitio, apagada, para no mover las demás.
  final bool sigue;
  final bool cargando;

  /// Se intentó elegir y no se sabe si llegó.
  final bool reintentar;
  final VoidCallback? alElegir;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final o = oferta;
    final tipo = o.tipo;
    final transporte = [
      if (tipo != null && tipo != TipoTransporte.otro) tipo.nombre,
      ?o.marca,
      ?o.color?.toLowerCase(),
    ].join(' · ');
    final min = o.llegaMin;
    final tenue = TextStyle(
      fontSize: Letra.pequeno,
      fontWeight: FontWeight.w500,
      color: p.tenue,
    );
    final mejor = this.mejor && sigue;
    final nombre = primerNombre(o.nombre);
    final precio = o.precio == null
        ? Text(
            precioAAcordar,
            style: Letra.titular(Letra.subtitulo, color: p.primarioTexto),
          )
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${precioTexto(o.precio!)} ${o.moneda}',
              style: Letra.titular(Letra.titulo, color: p.primarioTexto),
            ),
          );
    final datos = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // El primero, para la ayuda.
        KeyedSubtree(
          key: this.mejor ? const Key('precio-primera-oferta') : null,
          child: precio,
        ),
        Text(
          [nombre, if (min != null) '$min min'].join(' · '),
          semanticsLabel: min == null
              ? nombre
              : '$nombre, llega en $min ${min == 1 ? 'minuto' : 'minutos'}',
          style: const TextStyle(
            fontSize: Letra.cuerpo,
            fontWeight: FontWeight.w700,
          ),
        ),
        Wrap(
          spacing: Medidas.s,
          children: [
            if (transporte.isNotEmpty) Text(transporte, style: tenue),
            Text(distanciaTexto(distancia ?? o.distancia), style: tenue),
          ],
        ),
        if (o.aMano) Text(textoAMano, style: tenue),
        if (o.nivel case final nivel?) InsigniaNivel(nivel),
      ],
    );
    final enColumna = letraMuyGrande(context);
    final boton = KeyedSubtree(
      key: this.mejor ? const Key('elegir-primera') : null,
      child: Boton(
        key: Key('elegir-${o.id}'),
        texto: !sigue
            ? 'Ya no está'
            : cargando
            ? 'Avisando…'
            : reintentar
            ? 'Reintentar'
            : 'Elegir',
        tipo: mejor || (reintentar && sigue)
            ? TipoBoton.primario
            : TipoBoton.tonal,
        alto: Medidas.altoToque,
        margen: Medidas.s,
        encoger: true,
        cargando: cargando,
        alPulsar: sigue ? alElegir : null,
      ),
    );
    final tarjeta = Container(
      // El borde no cambia lo que mide: se dibuja por encima.
      padding: const EdgeInsets.symmetric(
        horizontal: Medidas.m,
        vertical: Medidas.sm,
      ),
      decoration: BoxDecoration(
        color: p.superficie,
        borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
        border: Border.all(
          color: mejor ? Colores.primario : p.borde,
          width: mejor ? 2 : 1,
        ),
      ),
      child: enColumna
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                datos,
                const SizedBox(height: Medidas.sm),
                boton,
              ],
            )
          : Row(
              children: [
                Expanded(child: datos),
                const SizedBox(width: Medidas.sm),
                SizedBox(
                  width: MediaQuery.textScalerOf(context)
                      .scale(92)
                      .clamp(92, 128),
                  child: boton,
                ),
              ],
            ),
    );
    return sigue ? tarjeta : Opacity(opacity: 0.6, child: tarjeta);
  }
}
