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
import 'package:soliciviajemoto/features/cerca/cerca_control.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores_vista.dart';
import 'package:soliciviajemoto/features/niveles/insignia.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/cuenta_atras.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/ofertas_control.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_cerrado.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show letraMuyGrande;
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// P07 · Las ofertas del pedido abierto.
class OfertasPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<OfertasPantalla> createState() => _OfertasPantallaState();
}

class _OfertasPantallaState extends ConsumerState<OfertasPantalla>
    with EnPrimerPlano {
  OfertasControl get _control => ref.read(ofertasProvider.notifier);

  @override
  void alCambiarPlano({required bool visible}) {
    if (visible && _salir(ref.read(pedidoEnCursoProvider).value)) return;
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
      context.pushReplacement(Rutas.viaje);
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
    ref
        .read(borradorProvider)
        .cambiar(s, puntos: ref.read(pedidoEnCursoProvider).value?.puntos);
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
                  ? 'Rechazar esta oferta'
                  : 'Rechazar estas ${ids.length} ofertas',
              detalle: 'El pedido sigue abierto',
              alPulsar: () => Navigator.of(context).pop(_Opcion.rechazar),
            ),
          const Divider(height: Medidas.l),
          EnlaceAccion(
            key: const Key('boton-cancelar-pedido'),
            texto: 'Cancelar el pedido',
            icono: Icons.cancel,
            peligro: true,
            alPulsar: () => Navigator.of(context).pop(_Opcion.cancelar),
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
      case _Opcion.cancelar:
        await _cancelar();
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
          'Los conductores dejarán de verlo${hay ? ' y se pierden sus ofertas' : ''}. Podrás pedir otro cuando quieras.',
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
      ..listen(pedidoEnCursoProvider, (antes, ahora) {
        final estado = ref.read(ofertasProvider);
        final cerrado =
            (estado.caducada && estado.accion == null) ||
            !(antes?.value?.abierta ?? true);
        // En la pantalla de «cerrado», a dónde ir lo deciden sus botones.
        if (ahora.value == null && cerrado) return;
        _salir(ahora.value);
      })
      ..listen(ofertasProvider, _vibrar);
    final enCurso = ref.watch(pedidoEnCursoProvider).value;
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
            0 => 'Ofertas',
            _ when domicilio => 'Elige quién lo lleva',
            final n => ofertasTexto(n),
          }
        : estado.sinRed
        ? 'Tus ofertas'
        : _soloEl(enCurso)
        ? 'Esperando a ${primerNombre(enCurso.preferente!.nombre)}'
        : domicilio
        ? 'Esperando precios'
        : 'Buscando ofertas';
    // Con la letra muy grande, fijo arriba no dejaría sitio al pie en un teléfono pequeño: se desplaza con lo demás.
    final suelto = letraMuyGrande(context);
    final resumen = _resumen(titulo, enCurso, estado, suelto: suelto);
    return PantallaConPie(
      enBarra: true,
      cabecera: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Cabecera(
            titulo: titulo,
            accion: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!esperando) ...[
                  BotonRedondo(
                    key: const Key('mas-opciones'),
                    icono: Icons.more_vert,
                    descripcion: 'Más opciones',
                    alPulsar: estado.accion != null
                        ? null
                        : () => _menu(s, estado),
                  ),
                  const SizedBox(width: Medidas.s),
                ],
                BotonAyuda(
                  key: ValueKey(esperando),
                  guia: esperando ? guiaEspera : guiaOfertas,
                  vidrio: false,
                ),
              ],
            ),
          ),
          if (!suelto) resumen,
        ],
      ),
      cuerpo: esperando
          ? [if (suelto) resumen, ..._espera(enCurso, estado)]
          : const [],
      porPartes: esperando
          ? null
          : [
              if (suelto) SliverToBoxAdapter(child: resumen),
              ..._lista(enCurso, estado),
            ],
      pie: esperando ? _pieEspera(estado) : _pieLista(estado),
    );
  }

  /// A dónde va, si se está al día y cuánto queda. Siempre a la vista, salvo [suelto].
  Widget _resumen(
    String titulo,
    EnCurso enCurso,
    OfertasEstado estado, {
    required bool suelto,
  }) {
    final s = enCurso.solicitud;
    final trayecto = switch ((s.referencia, s.destino)) {
      (final r?, final d?) => 'De $r a $d',
      (null, final d?) => 'A $d',
      (final r?, null) => 'De $r',
      _ => null,
    };
    return Padding(
      padding: suelto
          ? const EdgeInsets.only(bottom: Medidas.sm)
          : const EdgeInsets.fromLTRB(Medidas.m, 0, Medidas.m, Medidas.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (trayecto != null) ...[
            Semantics(
              // El título cambia solo al llegar ofertas: hay que decirlo.
              liveRegion: true,
              label: '$titulo. $trayecto',
              excludeSemantics: true,
              child: Text(
                trayecto,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: Letra.pequeno,
                  fontWeight: FontWeight.w500,
                  color: Paleta.de(context).tenue,
                ),
              ),
            ),
            const SizedBox(height: Medidas.s),
          ],
          Wrap(
            spacing: Medidas.s,
            runSpacing: Medidas.xs,
            children: [
              _conexion(estado),
              CuentaAtras(
                caduca: enCurso.caduca,
                construir: (_, falta) => Semantics(
                  label: 'El pedido caduca en ${restanteTexto(falta)}',
                  excludeSemantics: true,
                  child: Etiqueta(
                    key: const Key('cuenta-atras'),
                    texto: quedaTexto(falta),
                    icono: Icons.timer,
                    tono: Tono.neutro,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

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
                  (valor: Orden.barata, texto: 'Más barata', icono: null),
                  (valor: Orden.antes, texto: 'Llega antes', icono: null),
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
          mejor: i == 0,
          sigue: estado.sigue(o),
          etiqueta: _etiqueta(vistas, o, orden),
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
          ],
        ),
      ),
    ];
  }

  /// En qué es la mejor la primera; null si no hay con qué comparar.
  static String? _etiqueta(List<Oferta> vistas, Oferta o, Orden orden) {
    if (vistas.length < 2) return null;
    if (orden == Orden.barata) {
      final conPrecio = vistas.where((x) => x.precio != null).length;
      if (conPrecio > 1) return 'Más barata';
      // Todas a acordar, o con varias monedas: no es «más barata».
      if (conPrecio == 1) return null;
    }
    final min = o.llegaMin;
    return min != null && vistas.every((x) => (x.llegaMin ?? 999) >= min)
        ? 'Llega antes'
        : null;
  }

  /// Sin precio fijado se avisa antes de elegir; repetir lo ya pedido no vuelve a preguntar.
  Future<void> _elegir(Oferta o, {required bool repetir}) async {
    if (o.precio == null && !repetir) {
      final nombre = primerNombre(o.nombre);
      final domicilio =
          ref.read(pedidoEnCursoProvider).value?.solicitud.domicilio != null;
      final si = await confirmar(
        context,
        titulo: domicilio
            ? 'Acuerda el precio del envío antes de dárselo'
            : 'Acuerda el precio con el conductor antes de subir',
        detalle:
            '$nombre no ha puesto precio. Al elegirlo verás su teléfono, con el botón «Llamar».',
        si: 'Elegir a $nombre',
        no: 'Ver las ofertas',
        icono: Icons.handshake,
        peligro: false,
      );
      if (!si || !mounted) return;
    }
    await _control.aceptar(o);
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
      else if (estado.accion == Accion.cancelar)
        const Boton(
          texto: 'Cancelando…',
          tipo: TipoBoton.peligro,
          alto: Medidas.altoToque,
          cargando: true,
          alPulsar: _nada,
        )
      else if (nuevas > 0)
        _Aparecer(
          child: Semantics(
            liveRegion: true,
            child: Boton(
              key: const Key('ver-nuevas'),
              texto: nuevas == 1
                  ? '1 oferta nueva · verla'
                  : '$nuevas ofertas nuevas · verlas',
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
    ];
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

  /// Sin ofertas tanto rato, conviene ofrecer otra salida.
  static const _esperaLarga = Duration(minutes: 5);

  List<Widget> _espera(EnCurso enCurso, OfertasEstado estado) {
    // Lo del teléfono: no consulta.
    final guardados =
        ref.watch(misConductoresProvider.select((e) => e.visibles)) ??
        const <ConductorGuardado>[];
    return [
      // Cambia de minuto en minuto.
      CuentaAtras(
        caduca: enCurso.caduca,
        construir: (context, falta) =>
            _esperaCon(enCurso, estado, falta, guardados: guardados),
      ),
    ];
  }

  Widget _esperaCon(
    EnCurso enCurso,
    OfertasEstado estado,
    Duration falta, {
    required List<ConductorGuardado> guardados,
  }) {
    final minutos = (duracionPedido - falta).inMinutes;
    final larga =
        !estado.sinRed &&
        !_soloEl(enCurso) &&
        minutos >= _esperaLarga.inMinutes;
    final llamar = FilaAccion(
      key: const Key('llamar-guardado'),
      suelta: true,
      icono: Icons.call,
      tono: Tono.exito,
      titulo: 'Llamar a un guardado',
      detalle: 'Funciona sin internet',
      alPulsar: () => ConductoresSoloVer.abrir(context, guardados),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (estado.sinRed) ...[
          const Nota(
            texto: 'Sin conexión: no podemos ver tus ofertas.',
            icono: Icons.cloud_off,
            tono: TonoNota.error,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        _hechos(enCurso, estado, falta, larga ? minutos : null),
        const SizedBox(height: Medidas.sm),
        if (larga) ...[
          Semantics(
            header: true,
            child: Text(
              'Mientras tanto puedes',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: Medidas.s),
          Tarjeta(
            relleno: const EdgeInsets.symmetric(
              horizontal: Medidas.m,
              vertical: Medidas.s,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (guardados.isNotEmpty) ...[llamar, const Divider(height: 1)],
                FilaAccion(
                  key: const Key('cambiar-pedido'),
                  suelta: true,
                  icono: Icons.edit,
                  titulo: 'Cambiar el pedido',
                  detalle: enCurso.solicitud.domicilio == null
                      ? 'Otro transporte u otra hora'
                      : 'Qué se lleva, a dónde o quién recibe',
                  alPulsar: () => _cambiar(enCurso.solicitud),
                ),
              ],
            ),
          ),
        ] else if (estado.sinRed) ...[
          if (guardados.isNotEmpty) Tarjeta(child: llamar),
        ] else
          const Nota(
            texto: 'Vuelve cuando quieras: el pedido sigue abierto.',
            icono: Icons.home,
            tono: TonoNota.exito,
          ),
      ],
    );
  }

  /// Qué ha pasado ya con el pedido y qué se espera.
  Widget _hechos(
    EnCurso enCurso,
    OfertasEstado estado,
    Duration falta,
    int? minutosSinOfertas,
  ) {
    final enviado = aLasTexto(
      enCurso.pedidoEn,
      de24: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final cerca = enCurso.conductoresCerca;
    final solo = _soloEl(enCurso);
    final lineas = [
      LineaEstado(texto: 'Pedido enviado $enviado', avance: Avance.hecho),
      if (estado.sinRed) ...const [
        LineaEstado(texto: 'Sigue abierto', avance: Avance.hecho),
        LineaEstado(texto: 'Lo volvemos a mirar solos', avance: Avance.ahora),
      ] else ...[
        if (enCurso.preferente != null) _preferente(enCurso),
        if (!solo && cerca != null && minutosSinOfertas == null)
          LineaEstado(
            texto: switch (cerca) {
              0 => 'No había conductores cerca al pedirlo',
              1 => '1 conductor cerca al pedirlo',
              final n => '$n conductores cerca al pedirlo',
            },
            avance: Avance.hecho,
          ),
        if (!solo)
          LineaEstado(
            texto: estado.rechazo
                ? 'Esperando otras ofertas'
                : minutosSinOfertas != null
                ? '$minutosSinOfertas min sin ofertas todavía'
                : cerca == 0
                ? 'Si alguno se pone disponible, lo verá'
                : 'Esperando sus precios',
            avance: Avance.ahora,
          ),
      ],
    ];
    return Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, linea) in lineas.indexed) ...[
            if (i > 0) const SizedBox(height: Medidas.sm),
            linea,
          ],
          if (!estado.sinRed && !solo) ...[
            const SizedBox(height: Medidas.sm),
            // El tiempo ya se lee arriba.
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: falta.inSeconds / duracionPedido.inSeconds,
                  minHeight: 4,
                  color: Colores.primario,
                  backgroundColor: Paleta.de(context).superficieAlta,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _preferente(EnCurso enCurso) => AvisoPreferente(
    // Otro pedido, otra cuenta.
    key: ValueKey(enCurso.solicitud.id),
    preferente: enCurso.preferente!,
    alAcabar: () => setState(() {}),
  );

  List<Widget> _pieEspera(OfertasEstado estado) => [
    if (estado.aviso case final aviso?) _aviso(aviso),
    Boton(
      key: const Key('volver-al-inicio'),
      texto: 'Volver al inicio',
      tipo: TipoBoton.tonal,
      icono: Icons.home,
      alPulsar: () => context.go(Rutas.inicio),
    ),
    const SizedBox(height: Medidas.xs),
    EnlaceAccion(
      key: const Key('boton-cancelar-pedido'),
      texto: estado.accion == Accion.cancelar
          ? 'Cancelando…'
          : 'Cancelar pedido',
      icono: Icons.cancel,
      peligro: true,
      alPulsar: estado.accion != null ? null : _cancelar,
    ),
  ];
}

enum _Opcion { cambiar, rechazar, cancelar }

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

/// «Tarjeta de oferta» del diseño: precio y minutos en grande; la mejor, con borde y botón amarillos.
class TarjetaOferta extends StatelessWidget {
  const new({
    required this.oferta,
    required this.mejor,
    required this.alElegir,
    super.key,
    this.distancia,
    this.etiqueta,
    this.sigue = true,
    this.cargando = false,
    this.reintentar = false,
  });

  final Oferta oferta;

  /// La misma que en la lista de conductores; null si solo se sabe la de la oferta.
  final int? distancia;
  final bool mejor;

  /// En qué es la mejor: «Más barata». null si no hay con qué comparar.
  final String? etiqueta;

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
    final tarjeta = Container(
      // El borde no cambia lo que mide: se dibuja por encima.
      padding: const EdgeInsets.all(Medidas.m),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (etiqueta case final etiqueta? when this.mejor) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: Etiqueta(
                texto: sigue ? etiqueta : 'Ya no está',
                icono: sigue ? Icons.sell : Icons.block,
                tono: sigue ? Tono.solido : Tono.neutro,
              ),
            ),
            const SizedBox(height: Medidas.sm),
          ],
          Row(
            children: [
              Avatar(iniciales: inicialesDe(o.nombre)),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      o.nombre,
                      style: const TextStyle(
                        fontSize: Letra.grande,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (transporte.isNotEmpty) ...[
                      const SizedBox(height: Medidas.xxs),
                      Row(
                        children: [
                          Icon(
                            tipo?.icono ?? Icons.commute,
                            size: 16,
                            color: p.primarioTexto,
                          ),
                          const SizedBox(width: Medidas.xs),
                          Expanded(child: Text(transporte, style: tenue)),
                        ],
                      ),
                    ],
                    if (o.nivel case final nivel?) InsigniaNivel(nivel),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Medidas.sm),
          // Con la letra grande, los minutos bajan a otra línea en vez de cortarse.
          Wrap(
            // El primero, para la ayuda.
            key: this.mejor ? const Key('precio-primera-oferta') : null,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: Medidas.sm,
            runSpacing: Medidas.xs,
            children: [
              if (o.precio == null)
                Text(
                  precioAAcordar,
                  style: Letra.titular(Letra.titulo, color: p.primarioTexto),
                )
              else
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(
                      text: precioTexto(o.precio!),
                      style: Letra.titular(
                        Letra.display,
                        color: p.primarioTexto,
                      ),
                      children: [
                        TextSpan(
                          text: ' ${o.moneda}',
                          style: TextStyle(
                            fontFamily: Letra.texto,
                            fontSize: Letra.pequeno,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0,
                            color: p.tenue,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (min != null)
                    Text(
                      '$min min',
                      semanticsLabel: min == 1
                          ? 'Llega en 1 minuto'
                          : 'Llega en $min minutos',
                      style: Letra.titular(Letra.subtitulo, color: p.texto),
                    ),
                  Text(distanciaTexto(distancia ?? o.distancia), style: tenue),
                ],
              ),
            ],
          ),
          const SizedBox(height: Medidas.sm),
          KeyedSubtree(
            key: this.mejor ? const Key('elegir-primera') : null,
            child: Boton(
              key: Key('elegir-${o.id}'),
              texto: !sigue
                  ? 'Ya no está disponible'
                  : cargando
                  ? 'Avisando a $nombre…'
                  : reintentar
                  ? 'Reintentar con $nombre'
                  : 'Elegir a $nombre',
              tipo: mejor || (reintentar && sigue)
                  ? TipoBoton.primario
                  : TipoBoton.tonal,
              alto: Medidas.altoToque,
              cargando: cargando,
              alPulsar: sigue ? alElegir : null,
            ),
          ),
        ],
      ),
    );
    return sigue ? tarjeta : Opacity(opacity: 0.6, child: tarjeta);
  }
}
