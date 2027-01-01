import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart'
    show haceTexto;
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';
import 'package:soliciviajemoto/features/pedidos/compartir_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_codigo.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_cerrado.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/viajes_acordados.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';

/// P08 · El viaje acordado, para el cliente: quién viene, cuándo llega, llamarlo, compartirlo, terminarlo y cancelarlo.
///
/// Con la pantalla delante escucha por dónde viene el conductor y si llega, termina o cancela; sin avisos en vivo lo mira
/// cada minuto. Sin red se ve lo último que se supo, y Llamar y SMS funcionan igual.
class ViajePantalla extends ConsumerStatefulWidget {
  const new({super.key, this.id});

  /// Cuál; null, el acordado más urgente.
  final String? id;

  @override
  ConsumerState<ViajePantalla> createState() => _ViajePantallaState();
}

class _ViajePantallaState extends ConsumerState<ViajePantalla>
    with EnPrimerPlano {
  /// Para que «llega en 4 min» y «hace 1 min» no se queden quietos. No usa la red.
  static const _tic = Duration(seconds: 30);

  final _hoja = ControlHoja();
  StreamSubscription<Aviso>? _canal;
  Timer? _reloj;
  bool _enVivo = false;
  bool _consultando = false;

  /// La última consulta falló: lo que se ve puede haber cambiado.
  bool _sinDatos = false;
  Cierre? _cerrando;

  /// El que se enseña: se queda con el mismo aunque otro pase a ser más urgente.
  String? _id;

  /// Lo elige la primera vez que lo hay.
  EnCurso? _enCurso() {
    final id = _id ??=
        widget.id ??
        ref
            .read(todoEnCursoProvider)
            .where((e) => !e.abierta)
            .firstOrNull
            ?.solicitud
            .id;
    return id == null ? null : ref.read(enCursoDeProvider(id));
  }

  /// Lo que no salió, para repetirlo de un toque.
  (Cierre, PedidoFallido)? _fallo;

  @override
  void alCambiarPlano({required bool visible}) {
    _parar();
    if (!visible) return;
    if (_enCurso()?.viaje == null) {
      unawaited(_consultar());
    }
    _canal = ref.read(avisosPedidosProvider).deCliente().listen(_alAvisar);
    var tics = 0;
    _reloj = Timer.periodic(_tic, (_) {
      setState(() {});
      if (!_enVivo && (++tics).isEven) unawaited(_consultar());
    });
  }

  void _parar() {
    _canal?.cancel().ignore();
    _canal = null;
    _reloj?.cancel();
    _enVivo = false;
  }

  void _alAvisar(Aviso a) {
    switch (a.tipo) {
      case TipoAviso.conectado:
        _enVivo = true;
        unawaited(_consultar());
      case TipoAviso.viaje:
        if (a.solicitudId case final id? when id != _id) {
          ref.read(pedidoEnCursoProvider.notifier).recomprobarOtro(id);
        } else {
          unawaited(_consultar());
        }
      case TipoAviso.caido:
        _enVivo = false;
      case TipoAviso.sinRed:
        _enVivo = false;
        if (!_sinDatos) setState(() => _sinDatos = true);
      case TipoAviso.posicion:
        if ((a.solicitudId, a.punto) case (final id?, final punto?)) {
          ref
              .read(pedidoEnCursoProvider.notifier)
              .moverConductor(id, punto, aMano: a.aMano);
        }
      case TipoAviso.ofertas ||
          TipoAviso.pedido ||
          TipoAviso.auxilio ||
          TipoAviso.auxilioPosicion:
        break;
    }
  }

  @override
  void dispose() {
    _parar();
    super.dispose();
  }

  Future<void> _consultar() async {
    if (_consultando || !mounted) return;
    if (!(_enCurso()?.asignada ?? false)) return;
    _consultando = true;
    var fallo = false;
    try {
      await ref.read(pedidoEnCursoProvider.notifier).recomprobar(_id);
    } on PedidoFallido {
      fallo = true;
    } finally {
      _consultando = false;
      if (mounted) setState(() => _sinDatos = fallo);
    }
  }

  /// [preguntar] en false: ya dijo que sí y solo se repite.
  Future<void> _cerrar(Viaje v, Cierre como, {bool preguntar = true}) async {
    if (_cerrando != null) return;
    if (preguntar) {
      final si = await confirmarCierre(
        context,
        como,
        aviso: avisoCierreCliente(
          v,
          como,
          llego: _enCurso()?.llegadaEn != null,
          ahora: ref.read(relojProvider)(),
        ),
        recogida: v.recogidaEn,
        ahora: ref.read(relojProvider)(),
        domicilio: v.domicilio != null,
      );
      if (!si || !mounted || _cerrando != null) return;
    }
    setState(() {
      _cerrando = como;
      _fallo = null;
    });
    final control = ref.read(pedidoEnCursoProvider.notifier);
    try {
      await (como == Cierre.terminar
          ? control.terminar(v.id)
          : control.cancelar(v.id));
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = (como, e));
    } finally {
      if (mounted) setState(() => _cerrando = null);
    }
  }

  Future<void> _masOpciones(Viaje v) async {
    final que = await masOpciones(
      context,
      viaje: v,
      recogida: v.referencia ?? 'Donde confirmaste al pedir',
      terminar: 'Si ya llegaste a tu destino',
      conCancelar: false,
      mapas: [
        EnlaceMapas(
          key: const Key('mapas-recogida'),
          texto: 'Abrir en mi app de mapas',
          punto: v.recogida,
          nombre: 'Recogida',
        ),
      ],
    );
    if (que != null && mounted) await _cerrar(v, que);
  }

  bool get _de24 => MediaQuery.alwaysUse24HourFormatOf(context);

  /// Cuándo llega, si aún no se sabe por dónde viene.
  String _cuandoLlega(Viaje v, DateTime ahora) {
    final min = v.llegaMin;
    if (min == null) {
      return '${primerNombre(v.nombre)} va ${v.domicilio == null ? 'por ti' : 'a recogerlo'}';
    }
    final llega = v.recogidaEn.add(Duration(minutes: min));
    final falta = (llega.difference(ahora).inSeconds / 60).ceil();
    return falta > 0
        // Con el reloj del teléfono atrasado saldría más de lo que él dijo.
        ? 'Llega en ${falta > min ? min : falta} min'
        : 'Dijo que llegaba ${aLasTexto(llega, de24: _de24)}';
  }

  /// Lo que prometió, para compararlo con lo que dice el camino.
  String? _loQueDijo(EnCurso enCurso, Viaje v) {
    if (enCurso.solicitud.hora != null) {
      return 'Quedó ${aLasTexto(v.recogidaEn, de24: _de24)}';
    }
    final min = v.llegaMin;
    if (min == null) return null;
    final llega = v.recogidaEn.add(Duration(minutes: min));
    return 'Quedó ${aLasTexto(llega, de24: _de24)}';
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(todoEnCursoProvider)
      ..listen(
        enCursoDeProvider(_enCurso()?.solicitud.id).select((e) => e?.llegadaEn),
        (antes, ahora) {
          if (antes != null || ahora == null) return;
          // Que lo note aunque no esté mirando, y que lo vea aunque tuviera la hoja más abajo.
          HapticFeedback.vibrate().ignore();
          _hoja.ir(AlturaHoja.recogida);
        },
      );
    final enCurso = _enCurso();
    if (enCurso != null && !enCurso.asignada) {
      return PedidoCerrado(solicitud: enCurso.solicitud);
    }
    final viaje = enCurso?.viaje;
    if (enCurso == null || viaje == null) return _sinViaje(enCurso);

    final ahora = ref.read(relojProvider)();
    final sinRed = _sinDatos || enCurso.fallo != null;
    // Al llegar ya está con él.
    final visto = enCurso.llegadaEn == null ? enCurso.conductor : null;
    final edad = visto == null
        ? EdadPosicion.caducada
        : EdadPosicion.de(visto.edad(ahora));
    final viene = edad == EdadPosicion.caducada ? null : visto;
    // Con una posición vieja, un camino y una hora serían inventados.
    final alDia = viene != null && !sinRed && viene.edad(ahora) <= cercaAhora;
    final d = _domicilioDe(enCurso);
    return ConCamino(
      desde: alDia ? viene.punto : null,
      // Con el paquete encima va a entregarlo.
      hasta: d?.recogidoEn == null ? viaje.recogida : viaje.destinoPunto,
      tipo: viaje.tipo ?? TipoTransporte.moto,
      builder: (context, camino) => _conViaje(
        enCurso,
        viaje,
        viene: viene,
        tenue: sinRed || edad == EdadPosicion.haceRato,
        camino: camino,
        sinRed: sinRed,
        ahora: ahora,
      ),
    );
  }

  /// Lo último que se sabe de él: la solicitud se vuelve a leer, y el viaje no.
  static Domicilio? _domicilioDe(EnCurso e) =>
      e.solicitud.domicilio ?? e.viaje?.domicilio;

  Widget _sinViaje(EnCurso? enCurso) {
    void alInicio() => context.go(Rutas.inicio);
    return PantallaConPie(
      cabecera: Cabecera(
        titulo: enCurso?.solicitud.domicilio == null
            ? 'Tu viaje'
            : 'Tu domicilio',
        alVolver: alInicio,
      ),
      cuerpo: [
        const SizedBox(height: Medidas.xxl),
        if (enCurso == null)
          const Nota(
            texto: 'No tienes ningún viaje en curso.',
            icono: Icons.info,
          )
        else if (_sinDatos)
          Nota(
            texto:
                'Sin conexión: tu ${enCurso.solicitud.domicilio == null ? 'viaje' : 'domicilio'} sigue en pie, pero no '
                'podemos traer los datos del conductor.',
            icono: Icons.cloud_off,
            tono: TonoNota.error,
          )
        else
          const Center(child: CircularProgressIndicator()),
      ],
      pie: [
        if (enCurso == null)
          Boton(texto: 'Ir al inicio', alPulsar: alInicio)
        else if (_sinDatos)
          Boton(
            key: const Key('reintentar-viaje'),
            texto: 'Reintentar',
            icono: Icons.refresh,
            alPulsar: _consultar,
          ),
      ],
    );
  }

  Widget _conViaje(
    EnCurso enCurso,
    Viaje viaje, {
    required ConductorVisto? viene,
    required bool tenue,
    required Camino camino,
    required bool sinRed,
    required DateTime ahora,
  }) {
    final nombre = primerNombre(viaje.nombre);
    final telefono = viaje.telefono;
    final destino = viaje.destinoPunto;
    final d = _domicilioDe(enCurso);
    final recogido = d?.recogidoEn;
    final lleva = recogido != null;
    final llegada = lleva ? null : enCurso.llegadaEn;
    // A dónde va ahora.
    final meta = lleva ? destino : viaje.recogida;
    final sitio = lleva ? 'la entrega' : 'la recogida';
    final luego = llegada == null && viene == null && esParaLuego(viaje, ahora);
    final icono = (viaje.tipo ?? TipoTransporte.moto).icono;
    final metros = viene == null || meta == null
        ? 0
        : (const Distance()(viene.punto, meta) / 100).round() * 100;
    // Sin red, la hora: no se sabe cuándo habrá otra.
    final cuandoVisto = viene == null
        ? null
        : sinRed
        ? 'Visto ${aLasTexto(viene.hora, de24: _de24)}'
        : 'Visto ${haceTexto(viene.edad(ahora))}';
    final va = '$nombre va ${d == null ? 'por ti' : 'a recogerlo'}';
    final hora = enCurso.solicitud.hora;
    // Lo de debajo del nombre.
    final detalles = [
      if (llegada != null)
        'Desde ${aLasTexto(llegada, de24: _de24).substring(2)}'
      else if (lleva) ...[
        'Lo entrega a ${d!.aQuien}',
        cuandoVisto ?? 'Lo recogió ${aLasTexto(recogido, de24: _de24)}',
      ] else if (viene != null) ...[
        cuandoVisto!,
        ?_loQueDijo(enCurso, viaje),
      ] else if (hora != null)
        '${d == null ? 'Te' : 'Lo'} recoge $nombre',
      if (viene?.aMano ?? false) textoAMano,
    ];
    String titulo(ResumenCamino? r) => lleva
        ? '$nombre lleva tu paquete'
        : r != null && r.llegado
        ? 'Está llegando'
        : r != null && r.porCalles
        ? 'Llega en ${r.minutos} min'
        : viene != null
        ? va
        : hora != null
        ? '${diaTexto(viaje.recogidaEn, ahora)} ${aLasTexto(viaje.recogidaEn, de24: _de24)}'
        : _cuandoLlega(viaje, ahora);
    Widget cabeza({
      bool conTitulo = true,
      bool conPersona = true,
    }) => ValueListenableBuilder(
      valueListenable: camino.resumen,
      builder: (context, r, _) => _Cabeza(
        viaje: viaje,
        titulo: !conTitulo || llegada != null ? null : titulo(r),
        conPersona: conPersona,
        // Con una posición vieja no hay camino: solo dónde estaba.
        lejos: llegada != null
            ? null
            : r != null
            ? r.llegado
                  ? 'muy cerca de $sitio'
                  : 'a ${metrosTexto(r.metros)}${r.porCalles ? ' · ${aLasTexto(ahora.add(Duration(minutes: r.minutos)), de24: _de24)}' : ' en línea recta'}'
            : viene == null || meta == null
            ? null
            : metros < 100
            ? 'Estaba muy cerca de $sitio'
            : 'Estaba ${distanciaTexto(metros)} de $sitio',
        detalles: detalles,
      ),
    );

    final pasos = d == null
        ? PasosViaje(paso: llegada == null ? 0 : 1)
        : PasosViaje(
            paso: lleva ? 1 : 0,
            pasos: const ['Recoger', 'En camino', 'Entrega'],
          );
    final chapa = llegada != null
        ? _Llego(viaje: viaje)
        : QueBuscar(viaje: viaje);
    final apretada = hojaApretada(context);
    // Sin precio fijado: se habla antes de subir, con «Llamar» al lado.
    final acordar = viaje.precio != null || lleva
        ? null
        : Nota(
            key: const Key('acordar-precio'),
            texto: d == null
                ? 'Acuerda el precio con el conductor antes de subir.'
                : 'Acuerda el precio del envío antes de dárselo.',
            icono: Icons.handshake,
            tono: TonoNota.aviso,
          );
    // Con poco sitio, «Llamar» va en la fila con los demás.
    final compacta = apretada || sinRed || acordar != null;
    void contacta(Medio medio) => contactar(
      context,
      ref,
      medio,
      telefono!,
      origen: Origen.viaje(viaje.id),
      asunto: asuntoViaje(viaje),
    );
    final llamar = telefono == null || compacta
        ? null
        : Boton(
            key: const Key('boton-llamar'),
            texto: 'Llamar a $nombre',
            icono: Icons.call,
            alPulsar: () => contacta(Medio.llamada),
          );
    final acciones = FilaAcciones(
      acciones: [
        if (telefono != null) ...[
          if (compacta)
            AccionRedonda(
              clave: const Key('boton-llamar'),
              icono: Icons.call,
              texto: 'Llamar',
              descripcion: 'Llamar a $nombre',
              tono: TonoRedondo.exito,
              alPulsar: () => contacta(Medio.llamada),
            ),
          AccionRedonda(
            clave: const Key('boton-sms'),
            icono: Icons.sms,
            texto: 'SMS',
            descripcion: 'Enviar SMS a $nombre',
            alPulsar: () => contacta(Medio.sms),
          ),
        ],
        AccionRedonda(
          clave: const Key('boton-compartir'),
          icono: Icons.share,
          texto: 'Compartir',
          descripcion: viaje.domicilio == null
              ? 'Compartir mi viaje'
              : 'Compartir quién lo lleva',
          alPulsar: () => compartirViaje(context, ref, viaje),
        ),
        // Recogido ya no se cancela. Siempre pregunta antes.
        if (!lleva)
          AccionRedonda(
            clave: const Key('boton-cancelar-viaje'),
            icono: Icons.close,
            texto: 'Cancelar',
            descripcion: d == null ? 'Cancelar el viaje' : 'Cancelar el pedido',
            tono: TonoRedondo.peligro,
            alPulsar: _cerrando != null
                ? null
                : () => _cerrar(viaje, Cierre.cancelar),
          ),
        if (d == null)
          AccionRedonda(
            clave: const Key('mas-opciones'),
            icono: Icons.more_horiz,
            texto: 'Más',
            descripcion: 'Más opciones',
            alPulsar: _cerrando != null ? null : () => _masOpciones(viaje),
          ),
      ],
    );
    // La solicitud va delante: es la que se vuelve a leer.
    final conCodigo = [
      enCurso.solicitud.domicilio,
      viaje.domicilio,
    ].nonNulls.where((d) => d.codigo != null).firstOrNull;
    final codigo = conCodigo == null
        ? null
        : CodigoDomicilio(
            domicilio: conCodigo,
            codigo: conCodigo.codigo!,
            precio: viaje.precio,
            moneda: viaje.moneda,
          );
    final aLaVista = [
      // Lo que toca hacer ahora: darle el paquete y, cuando lo lleve, el código.
      if (lleva)
        ?codigo
      else if (d != null)
        const Nota(
          key: Key('dale-el-paquete'),
          texto: 'Dale el paquete y mira que toque «Ya tengo el paquete».',
          icono: Icons.inventory_2,
          tono: TonoNota.aviso,
        ),
      if (d != null && !apretada) pasos,
      if (_cerrando case final cierre?)
        CerrandoViaje(cierre, domicilio: d != null),
      if (_fallo case (final cierre, final fallo)) ...[
        ErrorViaje(falloTexto(fallo)),
        // Recogido ya no se cancela: se habla con quien lo lleva.
        if (!lleva)
          Boton(
            key: const Key('boton-reintentar'),
            texto: 'Reintentar',
            icono: Icons.refresh,
            alPulsar: () => _cerrar(viaje, cierre, preguntar: false),
          ),
      ] else if (sinRed)
        NotaSinRed(conTelefono: telefono != null),
      if (apretada) ...[
        chapa,
        acciones,
        ?acordar,
        cabeza(conTitulo: false),
      ] else ...[
        if (llegada != null) chapa,
        cabeza(),
        // Quedaron a una hora: que no la compare con la de su teléfono.
        if (llegada == null && !lleva && hora != null) ?notaHoraCuba(ahora),
        ?acordar,
        if (llegada == null) chapa,
        ?llamar,
        acciones,
      ],
      if (apretada && llegada == null && !lleva && hora != null)
        ?notaHoraCuba(ahora),
      if (luego)
        Nota(
          key: const Key('lo-veras-venir'),
          texto:
              'Lo verás venir desde ${Cadencia.margenRecogida.inMinutes} min antes.',
          icono: Icons.visibility,
        ),
    ];
    return Scaffold(
      body: MapaViaje(
        // Mientras viene, lo que importa es él y la recogida.
        puntos: viene == null
            ? [viaje.recogida, ?destino]
            : [viene.punto, meta ?? viaje.recogida],
        seguir: viene?.punto,
        trazo: camino.trazo,
        control: _hoja,
        alVolver: () => context.go(Rutas.inicio),
        // Con poco sitio, cuándo llega va arriba: en la hoja empujaría la chapa y «Llamar».
        estado: !apretada || llegada != null
            ? null
            : ValueListenableBuilder(
                valueListenable: camino.resumen,
                builder: (context, r, _) => TarjetaSiguiente(
                  key: const Key('estado-viaje'),
                  titulo: titulo(r),
                  icono: viene == null ? Icons.schedule : Icons.route,
                ),
              ),
        ayuda: d == null
            ? const BotonAyuda(guia: guiaViajeCliente)
            : const BotonAyuda(
                key: ValueKey('ayuda-domicilio'),
                guia: guiaDomicilioEnMarcha,
              ),
        marcadores: [
          if (destino != null)
            if (lleva) marcadorMeta(destino) else marcadorDestino(destino),
          if (llegada != null)
            marcadorConductor(
              viaje.recogida,
              clave: const Key('conductor-llego'),
              icono: icono,
              hace: 'ya llegó',
              descripcion: '$nombre ya llegó a la recogida',
            )
          else if (!lleva)
            marcadorRecogida(viaje.recogida, paquete: d != null),
          if (viene != null)
            marcadorConductor(
              viene.punto,
              icono: icono,
              hace: sinRed
                  ? horaTexto(viene.hora, de24: _de24)
                  : haceTexto(viene.edad(ahora)),
              tenue: tenue,
              descripcion:
                  '$nombre. $cuandoVisto${meta == null ? '' : ', ${distanciaTexto(metros)} de $sitio'}',
            ),
        ],
        hoja: Hoja(
          separacion: Medidas.s,
          recogidos: aLaVista.length,
          children: [
            ...aLaVista,
            if (telefono == null)
              const Nota(
                key: Key('sin-telefono'),
                texto: 'El conductor no tiene un teléfono visible.',
                icono: Icons.phone_disabled,
              )
            else
              TelefonoEscrito(telefono),
            if (d != null && !lleva) ?codigo,
            if (d == null || apretada) pasos,
          ],
        ),
      ),
    );
  }
}

/// Cuándo llega y el precio; debajo, quién es, a cuánto está y desde cuándo se sabe.
class _Cabeza extends StatelessWidget {
  const new({
    required this.viaje,
    required this.titulo,
    required this.conPersona,
    required this.lejos,
    required this.detalles,
  });

  final Viaje viaje;

  /// null si ya llegó (lo dice su tarjeta) o si va aparte.
  final String? titulo;
  final bool conPersona;
  final String? lejos;
  final List<String> detalles;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final importe = importeTexto(viaje.precio, viaje.moneda);
    final precio = Text(
      importe,
      semanticsLabel: viaje.precio == null
          ? importe
          : 'Precio acordado: $importe',
      style: Letra.titular(Letra.grande, color: p.primarioTexto, espaciado: 0),
    );
    final arriba = titulo == null
        ? null
        : Semantics(
            key: const Key('estado-viaje'),
            container: true,
            liveRegion: true,
            child: Text(
              horaEntera(titulo!),
              key: const Key('estado-titulo'),
              style: Letra.titular(
                Letra.subtitulo,
                color: p.texto,
                espaciado: 0,
              ),
            ),
          );
    final tenue = TextStyle(fontSize: Letra.pequeno, color: p.tenue);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (arriba != null)
          // Con la letra muy grande el precio no cabe al lado.
          if (!conPersona || letraMuyGrande(context))
            arriba
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: arriba),
                const SizedBox(width: Medidas.s),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 130),
                  child: precio,
                ),
              ],
            ),
        if (conPersona) ...[
          Text(
            viaje.nombre,
            key: const Key('viaje-nombre'),
            style: const TextStyle(
              fontSize: Letra.cuerpo,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (lejos case final lejos?)
            Text(
              horaEntera(lejos),
              key: const Key('camino-detalle'),
              style: tenue,
            ),
          for (final (i, detalle) in detalles.indexed)
            Text(
              horaEntera(detalle),
              key: i == 0 ? const Key('estado-detalle') : null,
              style: tenue,
            ),
          if (titulo == null || letraMuyGrande(context)) precio,
        ],
      ],
    );
  }
}

/// «Yunior ya llegó», con la chapa que hay que buscar.
class _Llego extends StatelessWidget {
  const new({required this.viaje});

  final Viaje viaje;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const Key('ya-llego'),
        padding: const EdgeInsets.all(Medidas.sm),
        decoration: BoxDecoration(
          color: p.exitoSuave,
          borderRadius: BorderRadius.circular(Medidas.radioControl),
          border: Border.all(color: p.exito),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.where_to_vote, size: 24, color: p.exito),
                const SizedBox(width: Medidas.s),
                Expanded(
                  child: Text(
                    '${primerNombre(viaje.nombre)} ya llegó',
                    style: TextStyle(
                      fontSize: Letra.grande,
                      fontWeight: FontWeight.w700,
                      color: p.texto,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Medidas.s),
            Wrap(
              spacing: Medidas.sm,
              runSpacing: Medidas.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (viaje.chapa case final chapa?) Chapa(chapa, pequena: true),
                Text(
                  transporteTexto(viaje),
                  style: TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w700,
                    color: p.texto,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
