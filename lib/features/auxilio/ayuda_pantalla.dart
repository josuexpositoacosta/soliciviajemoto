import 'dart:async';

import 'package:flutter/material.dart';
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
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_listas.dart';
import 'package:soliciviajemoto/features/auxilio/ayuda_en_mapa.dart';
import 'package:soliciviajemoto/features/auxilio/piezas_auxilio.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores_vista.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart'
    show haceTexto;
import 'package:soliciviajemoto/features/pedidos/domicilio_listas.dart'
    show FichaDomicilio;
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/ubicacion/vigia_ubicacion.dart';

/// La ayuda entre conductores (docs/17, 4): pedirla (AU1) y, con alguien en camino, hasta terminar (AU3), para el que la
/// pide y para el que va. Enseña lo que toque según [auxilioProvider]: quien la abre no tiene que decir nada.
class AyudaPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AyudaPantalla> createState() => _AyudaPantallaState();
}

class _AyudaPantallaState extends ConsumerState<AyudaPantalla> {
  /// A más de esto, «Ya llegué» pregunta antes.
  static const _lejos = 500;

  static const _guiaMapa = BotonAyuda(guia: guiaAyudaEnCamino);

  /// Mientras se va la pantalla no cambia, aunque lo que enseñaba ya no exista.
  bool _saliendo = false;
  Widget? _ultima;

  /// Por qué no salió «Ya llegué».
  String? _fallo;

  AuxilioControl get _control => ref.read(auxilioProvider.notifier);

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(listasAuxilioProvider.notifier).pedir());
  }

  void _irse() {
    _saliendo = true;
    final paginas = Navigator.of(context);
    if (paginas.canPop()) {
      paginas.pop();
    } else {
      context.go(Rutas.inicio);
    }
  }

  /// Lo que ya se vio no vuelve a salir en el inicio.
  void _volver() {
    _irse();
    _control.visto();
  }

  /// Hace [que] y se va sin esperar la respuesta: lo que pase se dice abajo.
  void _hacerEIrse(
    Future<PedidoFallido?> Function() que, {
    required String hecho,
    required String sinRed,
  }) {
    final avisos = ScaffoldMessenger.of(context);
    _irse();
    unawaited(
      que().then((fallo) {
        if (!avisos.mounted) return;
        avisos
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                fallo == null
                    ? hecho
                    : fallo.dudoso
                    ? sinRed
                    : fallo.mensaje,
              ),
            ),
          );
      }),
    );
  }

  void _cancelarAviso() => _hacerEIrse(
    _control.cancelar,
    hecho: 'Aviso cancelado.',
    sinRed: 'Sin internet: el aviso se cancela solo en cuanto vuelva.',
  );

  Future<void> _queNoVenga(Auxilio f) async {
    final nombre = otroTexto(f);
    // Ya no viene nadie: no hay a quien decírselo.
    if (f.con == null) return _cancelarAviso();
    final si = await confirmar(
      context,
      titulo: '¿Ya no hace falta?',
      detalle: '$nombre ya va hacia ti. Se lo decimos para que no siga.',
      si: 'Avisar que no venga',
      no: 'Que siga viniendo',
    );
    if (!si || !mounted || _saliendo) return;
    _hacerEIrse(
      _control.cancelar,
      hecho: 'Se lo dijimos a $nombre.',
      sinRed: 'Sin internet: $nombre aún no lo sabe. Llámalo o mándale un SMS.',
    );
  }

  Future<void> _noPuedoIr(Auxilio f) async {
    final nombre = otroTexto(f);
    final si = await confirmar(
      context,
      titulo: '¿Ya no puedes ir?',
      detalle: 'Se lo decimos a $nombre y avisamos otra vez a los demás.',
      si: 'Avisar que no puedo ir',
      no: 'Sigo yendo',
    );
    if (!si || !mounted || _saliendo) return;
    _hacerEIrse(
      _control.noPuedoIr,
      hecho: 'Se lo dijimos a $nombre.',
      sinRed: 'Sin internet: $nombre aún no lo sabe. Llámalo o mándale un SMS.',
    );
  }

  Future<void> _llegue(Auxilio f, double? metros) async {
    if (metros != null && metros > _lejos) {
      final si = await confirmar(
        context,
        titulo: '¿Ya llegaste?',
        detalle:
            'Según el GPS estás ${distanciaTexto((metros / 100).round() * 100)} de ${otroTexto(f)}.',
        si: 'Sí, ya llegué',
        no: 'Todavía no',
        peligro: false,
      );
      if (!si || !mounted) return;
    }
    setState(() => _fallo = null);
    final fallo = await _control.llegue();
    if (mounted && fallo != null) setState(() => _fallo = falloTexto(fallo));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (salio, _) {
      if (!salio || _saliendo) return;
      _saliendo = true;
      _control.visto();
    },
    child: _saliendo ? _ultima! : _ultima = _segun(ref.watch(auxilioProvider)),
  );

  Widget _segun(AuxilioEstado e) {
    final encendida = ref.watch(
      funcionesProvider.select((f) => f.auxilio != null),
    );
    final f = e.actual;
    if (f != null) {
      return f.vivo
          ? CadaRato(builder: (context, ahora) => _enMarcha(e, f, ahora))
          : _acabada(e, f);
    }
    if (e.pedido case final pedido? when e.noSalio && _control.pedidoVale) {
      return _SinInternet(
        pedido: pedido,
        enviando: e.enviando,
        alVolver: _volver,
        alMandar: () async {
          // Ya hace rato: hay que mirar otra vez dónde está.
          if (!_control.pedidoVale) return setState(() {});
          final fallo = await _control.mandarPedido();
          if (fallo == null || fallo.dudoso || !mounted) return;
          setState(() => _fallo = fallo.mensaje);
        },
        alDejar: () => _hacerEIrse(
          _control.olvidarPedido,
          hecho: 'No se avisó a nadie.',
          sinRed: 'Si el aviso llegó a salir, se cancela solo al volver el internet.',
        ),
      );
    }
    if (!encendida && !e.enviando) {
      return _Mensaje(
        icono: Icons.block,
        titulo: yaNoEsta,
        detalle: 'Si es urgente, llama.',
        alVolver: _volver,
        cuerpo: const [BotonHeridos()],
        pie: [
          Boton(
            key: const Key('boton-al-inicio'),
            texto: 'Volver al inicio',
            alPulsar: _volver,
          ),
        ],
      );
    }
    return _Formulario(alVolver: _volver, antes: _fallo);
  }

  Widget _enMarcha(AuxilioEstado e, Auxilio f, DateTime ahora) =>
      f.soy == SoyAuxilio.ayuda
      ? VoyAAyudar(
          estado: e,
          ahora: ahora,
          ayuda: _guiaMapa,
          fallo: _fallo,
          alVolver: _volver,
          alLlegar: (metros) => unawaited(_llegue(f, metros)),
          alTerminar: () => unawaited(_control.terminar()),
          alDejar: () => unawaited(_noPuedoIr(f)),
        )
      : f.estado == EstadoAuxilio.buscando
      ? EsperandoAyuda(
          estado: e,
          ahora: ahora,
          ayuda: _guiaMapa,
          alVolver: _volver,
          alCancelar: _cancelarAviso,
        )
      : AyudaViene(
          estado: e,
          ahora: ahora,
          ayuda: _guiaMapa,
          alVolver: _volver,
          alTerminar: () => unawaited(_control.terminar()),
          alCancelar: () => unawaited(_queNoVenga(f)),
        );

  Widget _acabada(AuxilioEstado e, Auxilio f) {
    final nombre = otroTexto(f);
    // Terminada aquí, y el otro aún no lo sabe.
    final falta = e.cierre != null && e.sinRed
        ? Nota(
            key: const Key('ayuda-sin-decir'),
            texto: 'Sin internet: $nombre se enterará en cuanto vuelva.',
            icono: Icons.cloud_off,
            tono: TonoNota.aviso,
          )
        : null;
    final otraVez = Boton(
      key: const Key('pedir-otra-vez'),
      texto: 'Pedir ayuda otra vez',
      icono: Icons.refresh,
      alPulsar: _control.visto,
    );
    final solicitudes = Boton(
      key: const Key('boton-al-inicio'),
      texto: 'Ver solicitudes',
      alPulsar: _volver,
    );
    if (f.soy == SoyAuxilio.ayuda) {
      final (icono, tono, titulo, detalle) = switch (f.estado) {
        EstadoAuxilio.terminado when f.gracias != null => (
          Icons.volunteer_activism,
          Tono.exito,
          '$nombre te da las gracias',
          '«${f.gracias}»',
        ),
        EstadoAuxilio.terminado => (
          Icons.volunteer_activism,
          Tono.exito,
          '¡Gracias por parar!',
          'La ayuda a $nombre quedó cerrada.',
        ),
        EstadoAuxilio.cancelado => (
          Icons.info,
          Tono.primario,
          '$nombre ya no necesita ayuda',
          'Canceló su aviso. No hace falta que vayas.',
        ),
        _ => (
          Icons.timer_off,
          Tono.primario,
          'La ayuda se cerró sola',
          'Pasó mucho tiempo sin que nadie dijera que terminó.',
        ),
      };
      return _Mensaje(
        icono: icono,
        tono: tono,
        titulo: titulo,
        detalle: detalle,
        alVolver: _volver,
        cuerpo: [?falta],
        pie: [solicitudes],
      );
    }
    return switch (f.estado) {
      EstadoAuxilio.terminado => _Agradecer(
        nombre: f.con == null ? null : nombre,
        falta: falta,
        alVolver: _volver,
        alMandar: (gracias) => _hacerEIrse(
          () => _control.agradecer(gracias),
          hecho: 'Le dimos las gracias a $nombre.',
          sinRed: 'Sin internet: las gracias salen solas en cuanto vuelva.',
        ),
        alPedirOtra: _control.visto,
      ),
      EstadoAuxilio.cancelado => _Mensaje(
        icono: Icons.info,
        titulo: 'Tu aviso se cerró',
        detalle: 'Si aún necesitas ayuda, pídela otra vez.',
        alVolver: _volver,
        cuerpo: const [BotonHeridos()],
        pie: [otraVez],
      ),
      // Alguien iba y no se dijo que terminó.
      _ when f.con != null => _Mensaje(
        icono: Icons.timer_off,
        titulo: 'El aviso se cerró solo',
        detalle: '$nombre iba a ayudarte. Si aún hace falta, pide otra vez.',
        alVolver: _volver,
        cuerpo: const [BotonHeridos()],
        pie: [otraVez],
      ),
      _ => _Mensaje(
        icono: Icons.person_off,
        titulo: 'Nadie pudo ir todavía',
        detalle: switch (f.avisados ?? 0) {
          0 => 'No hubo a quien avisar cerca de ti.',
          1 => 'Avisamos a 1 conductor.',
          final n => 'Avisamos a $n conductores.',
        },
        alVolver: _volver,
        cuerpo: [
          const _Guardados(),
          const SizedBox(height: Medidas.m),
          const BotonHeridos(),
        ],
        pie: [otraVez],
      ),
    };
  }
}

/// Cómo acabó, y qué se puede hacer.
class _Mensaje extends StatelessWidget {
  const new({
    required this.icono,
    required this.titulo,
    required this.detalle,
    required this.alVolver,
    required this.cuerpo,
    required this.pie,
    this.tono = Tono.primario,
  });

  final IconData icono;
  final Tono tono;
  final String titulo;
  final String detalle;
  final VoidCallback alVolver;
  final List<Widget> cuerpo;
  final List<Widget> pie;

  @override
  Widget build(BuildContext context) => PantallaConPie(
    enBarra: true,
    cabecera: Cabecera(titulo: 'Ayuda', alVolver: alVolver),
    cuerpo: [
      MensajeCentrado(
        icono: icono,
        tono: tono,
        titulo: titulo,
        detalle: detalle,
        claveTitulo: const Key('ayuda-final'),
      ),
      ...cuerpo,
    ],
    pie: pie,
  );
}

/// «¿Qué le dices?», para quien recibió la ayuda.
class _Agradecer extends StatefulWidget {
  const new({
    required this.nombre,
    required this.falta,
    required this.alVolver,
    required this.alMandar,
    required this.alPedirOtra,
  });

  /// null si ya no se sabe quién fue.
  final String? nombre;
  final Widget? falta;
  final VoidCallback alVolver;
  final ValueChanged<String> alMandar;
  final VoidCallback alPedirOtra;

  @override
  State<_Agradecer> createState() => _AgradecerState();
}

class _AgradecerState extends State<_Agradecer> {
  static const _frases = ['Muchas gracias', 'Muy rápido', 'Sabe lo que hace'];

  String _dice = _frases.first;

  @override
  Widget build(BuildContext context) => PantallaConPie(
    enBarra: true,
    cabecera: Cabecera(titulo: 'Ayuda', alVolver: widget.alVolver),
    cuerpo: [
      MensajeCentrado(
        icono: Icons.volunteer_activism,
        tono: Tono.exito,
        titulo: '¡Qué bueno que ya está!',
        detalle: widget.nombre == null
            ? null
            : '${widget.nombre} se paró a ayudarte.',
        claveTitulo: const Key('ayuda-final'),
      ),
      if (widget.falta case final falta?) ...[
        falta,
        const SizedBox(height: Medidas.m),
      ],
      if (widget.nombre != null) ...[
        const EtiquetaGrupo('¿Qué le dices?'),
        const SizedBox(height: Medidas.s),
        Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.s,
          children: [
            for (final f in _frases)
              ChipOpcion(
                key: Key('gracias-$f'),
                texto: f,
                seleccionado: f == _dice,
                alPulsar: () => setState(() => _dice = f),
              ),
          ],
        ),
        const SizedBox(height: Medidas.m),
      ],
      EnlaceAccion(
        key: const Key('pedir-otra-vez'),
        texto: '¿Sigues sin poder andar? Pide ayuda otra vez',
        icono: Icons.refresh,
        alPulsar: widget.alPedirOtra,
      ),
    ],
    pie: [
      if (widget.nombre != null) ...[
        Boton(
          key: const Key('mandar-gracias'),
          texto: 'Mandar las gracias',
          icono: Icons.favorite,
          alPulsar: () => widget.alMandar(_dice),
        ),
        const SizedBox(height: Medidas.sm),
      ],
      Boton(
        key: const Key('solo-terminar'),
        texto: 'Solo terminar',
        tipo: TipoBoton.tonal,
        alPulsar: widget.alVolver,
      ),
    ],
  );
}

/// Con el SMS ya escrito: qué le pasó y dónde está.
String smsAyuda(PedidoAuxilio p, String? sitio) =>
    'Necesito ayuda: ${p.tipo.toLowerCase()}. '
    '${sitio == null ? 'Estoy aquí' : 'Estoy en $sitio'}: '
    'https://maps.google.com/?q=${p.punto.latitude.toStringAsFixed(5)},${p.punto.longitude.toStringAsFixed(5)}';

/// Los conductores guardados en este teléfono, con llamar y SMS. Sin ninguno no ocupa sitio.
class _Guardados extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guardados = ref.watch(conductoresDelTelefonoProvider).value;
    return guardados == null || guardados.isEmpty
        ? const SizedBox.shrink()
        : ListaFilas(
            filas: [
              FilaAccion(
                key: const Key('llamar-guardado'),
                titulo: 'Llamar a un conductor guardado',
                detalle: 'Los que ya conoces',
                icono: Icons.group,
                alPulsar: () => ConductoresSoloVer.abrir(context, guardados),
              ),
            ],
          );
  }
}

/// Se tocó «Pedir ayuda» y no salió.
class _SinInternet extends ConsumerWidget {
  const new({
    required this.pedido,
    required this.enviando,
    required this.alVolver,
    required this.alMandar,
    required this.alDejar,
  });

  final PedidoAuxilio pedido;
  final bool enviando;
  final VoidCallback alVolver;
  final VoidCallback alMandar;
  final VoidCallback alDejar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final guardados =
        ref.watch(conductoresDelTelefonoProvider).value ??
        const <ConductorGuardado>[];
    final sms = smsAyuda(
      pedido,
      ref.watch(sitioAyudaProvider(pedido.punto)).value,
    );
    const hueco = SizedBox(height: Medidas.m);
    return PantallaConPie(
      enBarra: true,
      cabecera: Cabecera(titulo: 'Necesito ayuda', alVolver: alVolver),
      porPartes: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Tarjeta(
                  key: const Key('ayuda-no-salio'),
                  color: p.peligroSuave,
                  borde: p.peligro,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.cloud_off, color: p.peligro),
                      const SizedBox(width: Medidas.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tu aviso no salió',
                              style: Letra.titular(
                                Letra.subtitulo,
                                color: p.texto,
                                espaciado: 0,
                              ),
                            ),
                            const SizedBox(height: Medidas.xs),
                            const Text(
                              'No hay internet. Llama o manda un SMS a alguien que conozcas.',
                              style: TextStyle(fontSize: Letra.cuerpo),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              hueco,
              const BotonHeridos(),
              hueco,
              Boton(
                key: const Key('sms-a-alguien'),
                texto: 'Mandar un SMS con mi sitio',
                icono: Icons.sms,
                tipo: TipoBoton.tonal,
                alPulsar: () => abrirFuera(
                  context,
                  ref.read(telefonoProvider).sms('', sms),
                  siNo: 'No se pudo abrir los mensajes.',
                ),
              ),
              const SizedBox(height: Medidas.s),
              const Nota(
                texto: 'El SMS ya lleva qué te pasó y dónde estás.',
                icono: Icons.info,
              ),
              if (guardados.isNotEmpty) ...[
                hueco,
                const EtiquetaGrupo('Tus conductores guardados'),
                const SizedBox(height: Medidas.s),
              ],
            ],
          ),
        ),
        if (guardados.isNotEmpty)
          ListaPorPartes<ConductorGuardado>(
            filas: guardados,
            clave: (c) => c.id,
            separador: const SizedBox(height: Medidas.sm),
            fila: (context, c, _) => _Guardado(conductor: c, sms: sms),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: Medidas.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Nota(
                  texto: 'Con la app abierta, si vuelve el internet en ${AuxilioControl.vale.inMinutes} minutos sale solo.',
                  icono: Icons.autorenew,
                ),
                EnlaceAccion(
                  key: const Key('dejar-aviso'),
                  texto: 'Ya no hace falta',
                  icono: Icons.close,
                  alPulsar: enviando ? null : alDejar,
                ),
              ],
            ),
          ),
        ),
      ],
      pie: [
        Boton(
          key: const Key('mandar-otra-vez'),
          texto: 'Mandar otra vez',
          icono: Icons.refresh,
          cargando: enviando,
          alPulsar: alMandar,
        ),
      ],
    );
  }
}

class _Guardado extends ConsumerWidget {
  const new({required this.conductor, required this.sms});

  final ConductorGuardado conductor;
  final String sms;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final c = conductor;
    final telefono = c.telefono!;
    final nombre = primerNombre(c.nombre);
    return Row(
      children: [
        Avatar(iniciales: inicialesDe(c.nombre)),
        const SizedBox(width: Medidas.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c.nombre,
                style: const TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                [
                  ?c.marca ?? c.tipo?.nombre,
                  ?c.color?.toLowerCase(),
                ].join(' '),
                style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
              ),
            ],
          ),
        ),
        const SizedBox(width: Medidas.s),
        BotonRedondo(
          key: Key('sms-${c.id}'),
          icono: Icons.sms,
          descripcion: 'Enviar SMS a $nombre',
          alPulsar: () => abrirFuera(
            context,
            ref.read(telefonoProvider).sms(telefono, sms),
            siNo: 'No se pudo abrir. Escribe tú al $telefono.',
          ),
        ),
        const SizedBox(width: Medidas.s),
        BotonRedondo(
          key: Key('llamar-${c.id}'),
          icono: Icons.call,
          descripcion: 'Llamar a $nombre',
          tono: TonoRedondo.exito,
          alPulsar: () =>
              contactar(context, ref, Medio.llamada, telefono, origen: null),
        ),
      ],
    );
  }
}

/// Lo que aclara cada tipo, por su dibujo: los nombres los pone control.
const _aclara = {
  'ponche': 'Rueda sin aire',
  'gasolina': 'Te quedaste seco',
  'averia': 'No arranca',
  'remolque': 'Hay que llevarla',
};

/// Qué pasó y «Pedir ayuda»: dos toques. El sitio lo pone el GPS.
class _Formulario extends ConsumerStatefulWidget {
  const new({required this.alVolver, required this.antes});

  final VoidCallback alVolver;

  /// Por qué el servidor no quiso el que se estaba reintentando.
  final String? antes;

  @override
  ConsumerState<_Formulario> createState() => _FormularioState();
}

class _FormularioState extends ConsumerState<_Formulario>
    with EnPrimerPlano<_Formulario> {
  static const _maxNota = 200;

  /// Una posición más vieja no es donde está ahora: hay que confirmarla.
  static const _reciente = Duration(minutes: 2);

  final _nota = TextEditingController();
  late final _vigia = VigiaUbicacion(
    gps: () => ref.read(gpsProvider),
    alEncender: _localizar,
  );

  String? _tipo;
  bool _pago = true;
  bool _conNota = false;
  bool _intentado = false;
  late String? _fallo;

  /// El de antes no salió, y ya hace rato.
  late final bool _deAntes;

  LatLng? _punto;
  DateTime? _leido;
  double? _precision;
  bool _enMapa = false;

  /// La posición no es de ahora y aún no dijo que sigue ahí.
  bool _vieja = false;
  bool _localizando = false;
  GpsNoDisponible? _errorGps;

  @override
  void initState() {
    super.initState();
    final antes = ref.read(auxilioProvider).pedido;
    _deAntes = antes != null;
    _fallo = widget.antes;
    if (antes != null) {
      _tipo = antes.tipo;
      _pago = antes.pago;
      _nota.text = antes.nota ?? '';
      _conNota = antes.nota != null;
    }
  }

  @override
  void didUpdateWidget(_Formulario anterior) {
    super.didUpdateWidget(anterior);
    if (widget.antes != anterior.antes) _fallo = widget.antes;
  }

  @override
  void dispose() {
    _vigia.mirar(si: false);
    _nota.dispose();
    super.dispose();
  }

  DateTime get _ahora => ref.read(relojProvider)();

  /// Al abrir y al volver a la app: pudo moverse, o encender la ubicación.
  @override
  void alCambiarPlano({required bool visible}) {
    if (!visible || _enMapa) return;
    final leido = _leido;
    if (leido == null || _ahora.difference(leido) > _reciente) {
      unawaited(_localizar());
    }
  }

  /// [pedir]: el permiso, solo por un toque.
  Future<void> _localizar({bool pedir = false}) async {
    if (_localizando) return;
    setState(() {
      _localizando = true;
      _errorGps = null;
    });
    try {
      final l = await ref
          .read(busquedaGpsProvider.notifier)
          .leer(pedir: pedir);
      if (mounted) _poner(l);
    } on GpsNoDisponible catch (e) {
      if (mounted) setState(() => _errorGps = e);
    } finally {
      if (mounted) setState(() => _localizando = false);
    }
  }

  void _poner(LecturaGps l) {
    // Lo señaló a mano mientras tanto.
    if (_enMapa) return;
    setState(() {
      _punto = l.punto;
      _precision = l.precision;
      _leido = _ahora.subtract(l.hace);
      _vieja = l.hace > _reciente;
      _errorGps = null;
    });
  }

  Future<void> _corregir() async {
    final elegido = await ElegirPuntoPantalla.abrir(
      context,
      titulo: '¿Dónde estás?',
      boton: 'Estoy aquí',
      inicial: _punto,
    );
    if (elegido == null || !mounted) return;
    setState(() {
      _punto = elegido.punto;
      _enMapa = true;
      _vieja = false;
      _precision = null;
      _errorGps = null;
    });
  }

  String? get _falta => _tipo == null
      ? 'Toca qué te pasó.'
      : _punto == null
      ? 'Falta saber dónde estás.'
      : _vieja
      ? 'Di si sigues en ese sitio.'
      : null;

  Future<void> _pedir(List<FichaDomicilio> tipos) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _intentado = true;
      _fallo = null;
    });
    if (_falta != null) return;
    final nota = _nota.text.trim();
    final fallo = await ref
        .read(auxilioProvider.notifier)
        .pedir(
          tipo: _tipo!,
          icono: tipos.where((t) => t.nombre == _tipo).firstOrNull?.icono,
          pago: _pago,
          nota: nota.isEmpty ? null : nota,
          punto: _punto!,
        );
    // Si no se sabe, lo cuenta la pantalla entera.
    if (!mounted || fallo == null || fallo.dudoso) return;
    setState(() => _fallo = fallo.mensaje);
  }

  @override
  Widget build(BuildContext context) {
    _vigia.mirar(si: _errorGps?.apagada ?? false);
    ref.listen(busquedaGpsProvider, (_, b) {
      if (b.encontrada case final l?) _poner(l);
    });
    final tipos = ref.watch(listasAuxilioProvider.select((l) => l.tipos));
    final enviando = ref.watch(auxilioProvider.select((e) => e.enviando));
    // Control lo quitó mientras elegía.
    if (_tipo != null && !tipos.any((t) => t.nombre == _tipo)) _tipo = null;
    const hueco = SizedBox(height: Medidas.m);
    final falta = _intentado ? _falta : null;
    return PantallaConPie(
      enBarra: true,
      cabecera: Cabecera(
        titulo: 'Necesito ayuda',
        alVolver: widget.alVolver,
        accion: const BotonAyuda(guia: guiaPedirAyuda, vidrio: false),
      ),
      cuerpo: [
        const BotonHeridos(),
        hueco,
        if (_deAntes) ...[
          const Nota(
            key: Key('aviso-de-antes'),
            texto: 'Tu aviso de antes no salió. Mira si el sitio está bien y pídelo otra vez.',
            icono: Icons.info,
            tono: TonoNota.aviso,
          ),
          hueco,
        ],
        // Mientras se manda no se cambia lo que se está mandando.
        IgnorePointer(
          ignoring: enviando,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const EtiquetaGrupo('¿Qué te pasó?'),
              const SizedBox(height: Medidas.s),
              _Tipos(
                key: const Key('que-paso'),
                tipos: tipos,
                elegido: _tipo,
                alElegir: (t) => setState(() => _tipo = t),
              ),
              hueco,
              const EtiquetaGrupo('¿Le pagas a quien te ayude?'),
              const SizedBox(height: Medidas.s),
              Wrap(
                key: const Key('pagas'),
                spacing: Medidas.s,
                runSpacing: Medidas.s,
                children: [
                  ChipOpcion(
                    key: const Key('pago-si'),
                    texto: 'Sí, pago',
                    icono: _pago ? Icons.check : Icons.payments,
                    seleccionado: _pago,
                    alPulsar: () => setState(() => _pago = true),
                  ),
                  ChipOpcion(
                    key: const Key('pago-no'),
                    texto: 'No, gratis',
                    icono: _pago ? Icons.handshake : Icons.check,
                    seleccionado: !_pago,
                    alPulsar: () => setState(() => _pago = false),
                  ),
                ],
              ),
              const SizedBox(height: Medidas.s),
              const Nota(
                texto: 'Cuánto, lo acuerdan ustedes dos. La app no cobra.',
                icono: Icons.info,
              ),
              hueco,
              ..._sitio(),
              const SizedBox(height: Medidas.s),
              if (_conNota)
                Campo(
                  claveCampo: const Key('campo-detalle'),
                  etiqueta: 'Un detalle (opcional)',
                  controlador: _nota,
                  icono: Icons.edit_note,
                  pista: 'Rueda de atrás, estoy en la sombra',
                  mayusculas: TextCapitalization.sentences,
                  error: _nota.text.trim().runes.length > _maxNota
                      ? 'Hasta $_maxNota letras.'
                      : null,
                  alCambiar: (_) => setState(() {}),
                )
              else
                EnlaceAccion(
                  key: const Key('anadir-detalle'),
                  texto: 'Añadir un detalle',
                  icono: Icons.edit_note,
                  alPulsar: () => setState(() => _conNota = true),
                ),
            ],
          ),
        ),
      ],
      pie: [
        if ((_fallo ?? falta) case final texto?) ...[
          Nota(
            key: const Key('ayuda-falta'),
            texto: texto,
            icono: Icons.error,
            tono: TonoNota.error,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        Boton(
          key: const Key('boton-pedir-ayuda'),
          texto: enviando ? 'Mandando…' : 'Pedir ayuda',
          icono: Icons.sos,
          cargando: enviando,
          alPulsar: _nota.text.trim().runes.length > _maxNota
              ? null
              : () => _pedir(tipos),
        ),
      ],
    );
  }

  /// Dónde está, o por qué no se sabe y cómo arreglarlo.
  List<Widget> _sitio() {
    final punto = _punto;
    final busqueda = ref.watch(busquedaGpsProvider);
    final error = busqueda.apagada ? gpsApagado : _errorGps;
    final precision = _precision;
    final nombre = punto == null
        ? null
        : ref.watch(sitioAyudaProvider(punto)).value;
    const hueco = SizedBox(height: Medidas.s);
    return [
      ListaFilas(
        filas: [
          FilaAccion(
            key: const Key('sitio-ayuda'),
            icono: Icons.location_on,
            titulo: punto != null
                ? nombre ??
                      (_enMapa ? 'Punto elegido en el mapa' : 'Tu sitio por GPS')
                : _localizando || busqueda.buscando
                ? 'Buscando dónde estás…'
                : 'No sabemos dónde estás',
            detalle: punto == null
                ? 'Toca para señalarlo en el mapa'
                : 'Tu sitio. Toca para corregirlo',
            alPulsar: _corregir,
          ),
        ],
      ),
      if (punto != null && _vieja) ...[
        hueco,
        Nota(
          key: const Key('sitio-viejo'),
          texto: 'Este sitio es de ${haceTexto(_ahora.difference(_leido!))}, no de ahora. ¿Sigues ahí?',
          icono: Icons.help,
          tono: TonoNota.aviso,
        ),
        hueco,
        Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.s,
          children: [
            ChipOpcion(
              key: const Key('sigo-aqui'),
              texto: 'Sí, sigo ahí',
              icono: Icons.check,
              seleccionado: false,
              alPulsar: () => setState(() => _vieja = false),
            ),
            ChipOpcion(
              key: const Key('mirar-otra-vez'),
              texto: 'Mirar otra vez',
              icono: Icons.refresh,
              seleccionado: false,
              alPulsar: _localizar,
            ),
          ],
        ),
      ] else if (punto != null && precision != null && gpsFlojo(precision)) ...[
        hueco,
        Nota(
          texto: '${textoGpsFlojo(precision)}. Mira si el sitio está bien.',
          icono: Icons.gps_not_fixed,
        ),
      ] else if (punto == null && busqueda.buscando && !busqueda.apagada) ...[
        hueco,
        Nota(
          key: const Key('buscando-satelites'),
          texto: '${busqueda.titulo} ${busqueda.consejo}',
          icono: Icons.satellite_alt,
        ),
      ],
      if (punto == null &&
          error != null &&
          !(error.sinLectura && busqueda.buscando)) ...[
        hueco,
        Nota(
          key: const Key('sin-gps'),
          texto: error.mensaje,
          icono: Icons.gps_off,
          tono: TonoNota.error,
        ),
        hueco,
        Boton(
          key: const Key('arreglar-gps'),
          texto: error.textoArreglo,
          icono: Icons.my_location,
          tipo: TipoBoton.tonal,
          alPulsar: () => error.ajustes == AjustesGps.ninguno
              ? _localizar(pedir: true)
              : ref.read(gpsProvider).abrirAjustes(error.ajustes),
        ),
      ],
    ];
  }
}

/// «¿Qué te pasó?», en cuadros grandes: de dos en dos, o de uno en uno con la letra muy grande.
class _Tipos extends StatelessWidget {
  const new({
    required this.tipos,
    required this.elegido,
    required this.alElegir,
    super.key,
  });

  final List<FichaDomicilio> tipos;
  final String? elegido;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    final columnas = letraMuyGrande(context) ? 1 : 2;
    return Column(
      children: [
        for (var i = 0; i < tipos.length; i += columnas) ...[
          if (i > 0) const SizedBox(height: Medidas.s),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = i; j < i + columnas; j++) ...[
                  if (j > i) const SizedBox(width: Medidas.s),
                  Expanded(
                    child: j < tipos.length
                        ? _Tipo(
                            ficha: tipos[j],
                            elegido: tipos[j].nombre == elegido,
                            alPulsar: () => alElegir(tipos[j].nombre),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Tipo extends StatelessWidget {
  const new({
    required this.ficha,
    required this.elegido,
    required this.alPulsar,
  });

  final FichaDomicilio ficha;
  final bool elegido;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final aclara = ficha.dato ?? _aclara[ficha.icono];
    return Semantics(
      button: true,
      selected: elegido,
      child: Material(
        key: Key('tipo-${ficha.nombre}'),
        color: elegido ? p.primarioSuave : p.superficie,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
          side: BorderSide(
            color: elegido ? p.primarioTexto : p.borde,
            width: elegido ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: alPulsar,
          child: Padding(
            padding: const EdgeInsets.all(Medidas.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Icon(iconoDeClave(ficha.icono), size: 32, color: p.primarioTexto),
                    if (elegido) Icon(Icons.check_circle, color: p.primarioTexto),
                  ],
                ),
                const SizedBox(height: Medidas.s),
                Text(
                  ficha.nombre,
                  style: const TextStyle(
                    fontSize: Letra.grande,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (aclara != null)
                  Text(
                    aclara,
                    style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
