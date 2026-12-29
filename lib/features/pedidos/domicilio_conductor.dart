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
import 'package:soliciviajemoto/core/ui/estado_viaje.dart' show horaEntera;
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/archivo/apuntar_cobrado.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/entregar_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/entregas.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart'
    show FilaAbrir;
import 'package:soliciviajemoto/features/pedidos/telefono.dart';

/// El [punto] en la app de mapas del teléfono.
void comoLlegar(
  BuildContext context,
  WidgetRef ref,
  LatLng punto,
  String nombre,
) => abrirFuera(
  context,
  ref.read(telefonoProvider).mapa(punto, nombre),
  siNo: 'No encontramos una app de mapas en este teléfono.',
).ignore();

/// Lo que hay que hacer al entregar, antes de llegar: cuánto cobrar y en qué orden.
class QueHacerAlEntregar extends StatelessWidget {
  const new(this.viaje, {super.key});

  final Viaje viaje;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final cobrar = queCobrar(viaje);
    return Tarjeta(
      color: p.superficieAlta,
      relleno: const EdgeInsets.all(Medidas.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            cobrar == null ? 'No le cobres nada' : 'Cóbrale $cobrar',
            style: Letra.titular(
              Letra.grande,
              color: p.primarioTexto,
              espaciado: 0,
            ),
          ),
          if (desgloseCobro(viaje) case final desglose?)
            Text(
              desglose,
              style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
            ),
          const SizedBox(height: Medidas.xs),
          Text(
            cobrar == null
                ? '1. Pide el código   2. Da el paquete'
                : '1. Cobra   2. Pide el código   3. Da el paquete',
            style: const TextStyle(
              fontSize: Letra.pequeno,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// «No lo llevo»: por qué, y dejarlo. null si se arrepiente.
Future<MotivoNoLlevar?> preguntarPorQueNo(
  BuildContext context, {
  required String nombre,
}) {
  MotivoNoLlevar? elegido;
  return abrirHoja<MotivoNoLlevar>(
    context,
    titulo: '¿Por qué no lo llevas?',
    cuerpo: (context, poner) {
      Widget opcion(
        MotivoNoLlevar motivo,
        String clave,
        String texto,
        String detalle,
      ) => OpcionMotivo(
        key: Key(clave),
        texto: texto,
        detalle: detalle,
        elegido: elegido == motivo,
        alPulsar: () => poner(() => elegido = motivo),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          opcion(
            MotivoNoLlevar.noEsLoQueDecia,
            'no-es-lo-que-decia',
            'No es lo que decía',
            'Es otra cosa o es más grande',
          ),
          opcion(
            MotivoNoLlevar.prohibido,
            'prohibido',
            'No se puede llevar',
            'Está en la lista de lo prohibido',
          ),
          opcion(
            MotivoNoLlevar.noPuedo,
            'no-puedo',
            'No puedo ir',
            'Me salió un problema',
          ),
          const SizedBox(height: Medidas.sm),
          Nota(
            texto: '$nombre verá el motivo y buscará otro conductor.',
            icono: Icons.info,
          ),
        ],
      );
    },
    pie: (context) => [
      Boton(
        key: const Key('dejar-domicilio'),
        texto: 'Dejar este domicilio',
        tipo: TipoBoton.peligro,
        alPulsar: elegido == null
            ? null
            : () => Navigator.of(context).pop(elegido),
      ),
      Boton(
        key: const Key('seguir-domicilio'),
        texto: 'Sí lo llevo',
        tipo: TipoBoton.tonal,
        alPulsar: () => Navigator.of(context).pop(),
      ),
    ],
  );
}

/// Un domicilio que ya no está en marcha: entregado, con las cuentas y el dinero por llevar, o cancelado por quien lo mandó.
/// Sale entero del teléfono: funciona sin internet y después de cerrar la app.
class DomicilioEntregado extends ConsumerStatefulWidget {
  const new(this.entrega, {super.key});

  final EntregaLocal entrega;

  @override
  ConsumerState<DomicilioEntregado> createState() => _DomicilioEntregadoState();
}

class _DomicilioEntregadoState extends ConsumerState<DomicilioEntregado> {
  /// Ya leyó «Entregado y guardado».
  bool _aLasCuentas = false;

  EntregaLocal get _e => widget.entrega;
  Viaje get _v => _e.viaje;
  Domicilio get _d => _e.domicilio;
  String get _manda => primerNombre(_v.nombre);

  String _hora(DateTime hora) => horaDelDia(
    context,
    hora,
    ref.read(relojProvider)(),
  );

  void _irAlInicio() => context.go(Rutas.inicio);

  void _volver() => Navigator.of(context).canPop()
      ? Navigator.of(context).pop()
      : _irAlInicio();

  @override
  Widget build(BuildContext context) {
    if (_e.rechazo == Rechazo.cancelado) return _cancelado();
    if (_e.sinComprobar && !_aLasCuentas) return _guardado();
    return _d.devueltoEn != null ? _dado() : _cuentas();
  }

  Cabecera _cabecera() => Cabecera(
    titulo: 'Tu domicilio',
    alVolver: _volver,
    accion: const BotonAyuda(guia: guiaDomicilioCuentas, vidrio: false),
  );

  List<Widget> _titulo(String texto, String? detalle, {required Widget icono}) =>
      [
        Center(child: icono),
        const SizedBox(height: Medidas.sm),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            texto,
            key: const Key('domicilio-titulo'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        if (detalle != null) ...[
          const SizedBox(height: Medidas.xs),
          Text(
            horaEntera(detalle),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: Letra.cuerpo,
              color: Paleta.de(context).tenue,
            ),
          ),
        ],
        const SizedBox(height: Medidas.m),
      ];

  /// Lo que no se pudo guardar en el teléfono se pierde al cerrar.
  List<Widget> _sinEscribir() => [
    if (!ref.read(entregasProvider.notifier).escrito) ...[
      const NotaSinGuardar(),
      const SizedBox(height: Medidas.sm),
    ],
  ];

  Widget _alInicio() {
    final conLicencia = ref.watch(licenciaProvider).vale;
    return Boton(
      key: const Key('boton-al-inicio'),
      texto: conLicencia ? 'Ver solicitudes' : 'Listo',
      icono: conLicencia ? Icons.notifications : Icons.check,
      alPulsar: _irAlInicio,
    );
  }

  void _llamar(String telefono) =>
      contactar(context, ref, Medio.llamada, telefono, origen: null);

  Cuenta _ganas(String que) => Cuenta(que, importeTexto(_v.precio, _v.moneda));

  Cuenta? _leLlevas(String que) => switch (_d.cobro) {
    final cobro? => Cuenta(
      que,
      importeTexto(cobro.toDouble(), 'CUP'),
      grande: true,
    ),
    null => null,
  };

  Widget _guardado() => PantallaConPie(
    cabecera: _cabecera(),
    cuerpo: [
      ..._titulo(
        'Entregado y guardado',
        _d.motivo == null && _toqueConCodigo
            ? 'No hay internet. El código se comprueba solo cuando vuelva.'
            : 'No hay internet. Se manda solo cuando vuelva.',
        icono: const IconoCirculo(icono: Icons.schedule_send, grande: true),
      ),
      ..._sinEscribir(),
      Nota(
        key: const Key('puedes-irte'),
        texto: 'No tienes que hacer nada más con ${_d.aQuien}. Puedes irte.',
        icono: Icons.check_circle,
        tono: TonoNota.exito,
      ),
      const SizedBox(height: Medidas.sm),
      TablaCuentas([?_leLlevas('Le llevas a $_manda'), _ganas('Ganas')]),
    ],
    pie: [
      Boton(
        key: const Key('ver-lo-que-falta'),
        texto: _d.cobro == null ? 'Ver las cuentas' : 'Ver lo que falta',
        icono: Icons.arrow_forward,
        alPulsar: () => setState(() => _aLasCuentas = true),
      ),
    ],
  );

  bool get _toqueConCodigo => _e.pendientes.any((t) => t.codigo != null);

  Widget _cuentas() {
    final telefono = _v.telefono;
    final cobrado = queCobrar(_v);
    final debe = _e.debeDinero;
    return PantallaConPie(
      cabecera: _cabecera(),
      cuerpo: [
        ..._titulo(
          'Entregado a ${_d.aQuien}',
          _hora(_d.entregadoEn!),
          icono: const IconoCirculo(
            icono: Icons.check_circle,
            tono: Tono.exito,
            grande: true,
          ),
        ),
        ..._sinEscribir(),
        if (_e.sinComprobar) ...[
          Nota(
            key: const Key('sin-mandar'),
            texto: _toqueConCodigo
                ? 'Guardado en tu teléfono. El código aún no se ha comprobado: se hace solo cuando haya internet.'
                : 'Guardado en tu teléfono. Se manda solo cuando haya internet.',
            icono: Icons.schedule_send,
            tono: TonoNota.aviso,
          ),
          const SizedBox(height: Medidas.sm),
        ] else if (_d.entrega == Entrega.porAclarar) ...[
          Nota(
            key: const Key('por-aclarar'),
            texto:
                'Por aclarar: ${enMedio(_d.porQue ?? 'Se entregó sin comprobar el código')}. $_manda lo ve; háblalo si hace falta.',
            icono: Icons.info,
            tono: TonoNota.aviso,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        KeyedSubtree(
          key: const Key('cuentas-entrega'),
          child: TablaCuentas([
            ?_leLlevas('Le llevas a $_manda'),
            if (cobrado != null) Cuenta('Cobraste a ${_d.aQuien}', cobrado),
            _ganas('Ganas'),
          ]),
        ),
        const SizedBox(height: Medidas.sm),
        Nota(
          texto: switch (_d.paga) {
            PagaEnvio.recibe =>
              'Tu envío lo paga ${_d.aQuien}, al recibir el paquete.',
            PagaEnvio.manda when debe =>
              '$_manda te paga el envío cuando le lleves el dinero.',
            PagaEnvio.manda => '$_manda te paga el envío.',
          },
          icono: Icons.payments,
        ),
        // El servidor solo lo apunta cuando ya sabe que se entregó.
        if (_v.precio == null && !_e.sinComprobar) ...[
          const SizedBox(height: Medidas.sm),
          ApuntarCobrado(solicitudId: _v.id),
        ],
        if (telefono != null)
          EnlaceAccion(
            key: const Key('llamar-manda'),
            texto: 'Llamar a $_manda',
            icono: Icons.call,
            alPulsar: () => _llamar(telefono),
          ),
        if (debe)
          EnlaceAccion(
            key: const Key('boton-al-inicio'),
            texto: ref.watch(licenciaProvider).vale
                ? 'Ver solicitudes'
                : 'Ir al inicio',
            icono: Icons.list,
            alPulsar: _irAlInicio,
          ),
      ],
      pie: !debe
          ? [_alInicio()]
          : [
              Boton(
                key: const Key('llegar-a-manda'),
                texto: 'Cómo llegar a $_manda',
                icono: Icons.directions,
                tipo: TipoBoton.tonal,
                alPulsar: () => comoLlegar(
                  context,
                  ref,
                  _v.recogida,
                  _v.referencia ?? _manda,
                ),
              ),
              const SizedBox(height: Medidas.s),
              Boton(
                key: const Key('dinero-dado'),
                texto: 'Ya le di el dinero',
                inicio: const DibujoPropio(IconoPropio.llevarDinero, lado: 22),
                alPulsar: () => ref
                    .read(entregasProvider.notifier)
                    .dinero(_v.id, devuelto: true),
              ),
            ],
    );
  }

  Widget _dado() => PantallaConPie(
    cabecera: _cabecera(),
    cuerpo: [
      ..._titulo(
        'Listo con $_manda',
        'Apuntado ${enMedio(_hora(_d.devueltoEn!))}',
        icono: const IconoCirculo(
          icono: Icons.check_circle,
          tono: Tono.exito,
          grande: true,
        ),
      ),
      ..._sinEscribir(),
      TablaCuentas([?_leLlevas('Le diste a $_manda'), _ganas('Ganaste')]),
      const SizedBox(height: Medidas.sm),
      const Nota(
        texto: 'Solo queda apuntado para ti. La app no cobra ni reclama dinero.',
        icono: Icons.info,
      ),
      EnlaceAccion(
        key: const Key('deshacer-dinero'),
        texto: 'Fue sin querer: deshacer',
        icono: Icons.undo,
        alPulsar: () => ref
            .read(entregasProvider.notifier)
            .dinero(_v.id, devuelto: false),
      ),
    ],
    pie: [_alInicio()],
  );

  Widget _cancelado() {
    final telefono = _v.telefono;
    return PantallaConPie(
      cabecera: _cabecera(),
      cuerpo: [
        ..._titulo(
          '$_manda lo había cancelado',
          null,
          icono: const IconoCirculo(
            icono: Icons.cancel,
            tono: Tono.peligro,
            grande: true,
          ),
        ),
        Text(
          'Lo canceló antes de que tu teléfono pudiera avisar. Llama a $_manda para ver qué hacen con el paquete'
          '${_d.cobro == null ? '' : ' y con el dinero'}.',
          key: const Key('domicilio-cancelado'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: Letra.cuerpo),
        ),
      ],
      pie: [
        if (telefono != null) ...[
          Boton(
            key: const Key('llamar-manda'),
            texto: 'Llamar a $_manda',
            icono: Icons.call,
            alPulsar: () => _llamar(telefono),
          ),
          const SizedBox(height: Medidas.s),
        ],
        Boton(
          key: const Key('quitar-cancelado'),
          texto: 'Ya está: quitar el aviso',
          tipo: TipoBoton.tonal,
          alPulsar: () {
            final entregas = ref.read(entregasProvider.notifier);
            _irAlInicio();
            entregas.olvidar(_v.id).ignore();
          },
        ),
      ],
    );
  }
}

/// En el inicio: lo que queda por hacer de un domicilio ya entregado.
class FilaEntrega extends StatelessWidget {
  const new(this.entrega, {super.key});

  final EntregaLocal entrega;

  @override
  Widget build(BuildContext context) {
    final e = entrega;
    final manda = primerNombre(e.viaje.nombre);
    final (icono, titulo, detalle) = e.rechazo == Rechazo.cancelado
        ? (
            Icons.cancel,
            '$manda canceló el domicilio',
            'Llama para ver qué hacen',
          )
        : e.debeDinero
        ? (
            Icons.payments,
            'Llévale ${importeTexto(e.domicilio.cobro!.toDouble(), 'CUP')} a $manda',
            'Ya entregaste a ${e.domicilio.aQuien}',
          )
        : (
            Icons.schedule_send,
            'Entregado a ${e.domicilio.aQuien}',
            'Se manda solo cuando haya internet',
          );
    return FilaAbrir(
      key: Key('entrega-${e.viaje.id}'),
      icono: icono,
      tono: e.rechazo == Rechazo.cancelado ? Tono.peligro : Tono.primario,
      titulo: titulo,
      detalle: detalle,
      alPulsar: () => context.push(Rutas.viajeConductor(e.viaje.id)).ignore(),
    );
  }
}
