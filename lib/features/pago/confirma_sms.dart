import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/espera_sms.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/piezas_pago.dart';
import 'package:soliciviajemoto/features/pago/sms_pago.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show Nota, TonoNota;

/// PA3 · «Tu pago», paso 4 de 4: lo que pasa con el SMS. La pone `PagarPantalla` en su sitio mientras hay algo que decir.
/// Cada final tiene salida y ninguno dice que no se pagó.
class ConfirmaSms extends ConsumerWidget {
  const new({
    required this.enviando,
    required this.alAceptar,
    required this.alRechazar,
    required this.alPegar,
    required this.alEscribir,
    required this.alVolverAPagar,
    required this.alBuscar,
    required this.alElegir,
    required this.alSeguirEsperando,
    required this.alSeguir,
    super.key,
    this.leido,
  });

  /// Lo que pegó o escribió él, para que diga si es el suyo igual que el SMS leído. null: lo que diga la espera.
  final EsperaSms? leido;

  final bool enviando;

  /// «Sí, es mi pago».
  final VoidCallback alAceptar;

  /// «No es este».
  final VoidCallback alRechazar;
  final VoidCallback alPegar;
  final VoidCallback alEscribir;
  final VoidCallback alVolverAPagar;

  /// «Buscar en mis últimas operaciones».
  final VoidCallback alBuscar;

  /// Cuál es la suya entre varias; null, ninguna.
  final void Function(SmsPago? cual) alElegir;
  final VoidCallback alSeguir;

  /// No permitió leer uno que no era el de su pago.
  final VoidCallback alSeguirEsperando;

  /// Los dos caminos de siempre. Sin [pegar], solo buscar.
  Widget _vias({String? pegar, String buscar = 'Pides un SMS con las 10 últimas'}) =>
      ListaFilas(
        key: const Key('sms-otra-via'),
        filas: [
          if (pegar != null)
            FilaAccion(
              key: const Key('sms-pegar'),
              icono: Icons.content_paste,
              tono: Tono.primario,
              titulo: 'Pegar mi SMS',
              detalle: pegar,
              alPulsar: alPegar,
            ),
          FilaAccion(
            key: const Key('sms-buscar'),
            icono: Icons.search,
            tono: Tono.primario,
            titulo: 'Buscar en mis últimas operaciones',
            detalle: buscar,
            alPulsar: alBuscar,
          ),
        ],
      );

  static Widget _boton(
    String clave,
    String texto,
    IconData icono,
    VoidCallback alPulsar, {
    bool segundo = false,
    bool cargando = false,
  }) => Boton(
    key: Key(clave),
    texto: texto,
    icono: icono,
    tipo: segundo ? TipoBoton.tonal : TipoBoton.primario,
    cargando: cargando,
    alPulsar: alPulsar,
  );

  /// Un mensaje, lo que lo explica y los botones.
  (List<Widget>, List<Widget>) _partes(
    EsperaSms espera, {
    required bool trabaja,
    required DateTime ahora,
    required num? debe,
    required String? monedaDebe,
    required String? tarjetaNuestra,
  }) {
    Widget mensaje(
      IconData icono,
      String titulo,
      String detalle, [
      Tono tono = Tono.primario,
    ]) => MensajeCentrado(
      key: const Key('sms-mensaje'),
      claveTitulo: const Key('sms-titulo'),
      icono: icono,
      titulo: titulo,
      detalle: detalle,
      tono: tono,
    );
    Widget seguir() => _boton(
      'sms-seguir',
      trabaja ? 'Ver solicitudes' : 'Volver',
      trabaja ? Icons.notifications : Icons.arrow_back,
      alSeguir,
    );
    // Mientras el servidor no deje trabajar a quien espera (8B2), solo se promete a quien ya puede.
    final tranquilo = Nota(
      texto: trabaja
          ? 'Sigues trabajando. Tu pago no se pierde.'
          : 'Tu pago no se pierde.',
      icono: Icons.check_circle,
      tono: TonoNota.exito,
    );
    switch (espera.fase) {
      // La de cuadra la pinta PagarPantalla: se está mandando.
      case FaseSms.nada || FaseSms.esperando || FaseSms.cuadra:
        return (const [], const []);
      case FaseSms.preguntando:
        return (
          [
            mensaje(
              Icons.sms,
              'Llegó el SMS de tu pago',
              'Toca «Permitir» abajo. Solo leemos ese mensaje.',
              Tono.acento,
            ),
          ],
          const [],
        );
      case FaseSms.revisar:
        final sms = espera.sms!;
        final mal = espera.descuadre;
        final noCuadra = mal == null
            ? const <(Desajuste, String)>[]
            : explicarDescuadre(
                mal,
                debe: debe,
                moneda: monedaDebe,
                tarjetaFin: tarjetaNuestra,
              );
        final moneda = sms.moneda ?? 'CUP';
        final soloNumero = sms.importe == null && sms.fecha == null;
        return (
          [
            mensaje(
              Icons.receipt_long,
              '¿Es este tu pago?',
              soloNumero
                  ? 'Compáralo con tu SMS, letra a letra. Se confunden el 0 y la O.'
                  : 'Mira el importe y la fecha.',
            ),
            for (final (que, texto) in noCuadra) ...[
              Nota(
                key: Key('sms-${que.name}'),
                texto: texto,
                icono: que == Desajuste.otraTarjeta
                    ? Icons.credit_card
                    : Icons.warning,
                tono: que == Desajuste.otraTarjeta
                    ? TonoNota.error
                    : TonoNota.aviso,
              ),
              huecoPago,
            ],
            Tarjeta(
              key: const Key('sms-datos'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (sms.importe case final importe?)
                    DatoPago(
                      'Importe',
                      dinero(importe, moneda),
                      grande: true,
                    ),
                  if (sms.fecha case final fecha?)
                    DatoPago('Fecha', fechaLargaTexto(fecha, ahora)),
                  if (sms.tarjetaFin case final fin?)
                    DatoPago('Tarjeta', 'termina en $fin'),
                  DatoPago('Número', sms.numero),
                ],
              ),
            ),
            huecoPago,
            Nota(
              texto: espera.origen == 'lista'
                  ? 'Solo usamos esta línea. Las demás no se guardan ni salen de tu teléfono.'
                  : 'Solo mandamos estos datos. Tu saldo, nunca.',
              icono: Icons.lock,
            ),
          ],
          [
            _boton(
              'sms-es-mio',
              'Sí, es mi pago',
              Icons.check,
              alAceptar,
              cargando: enviando,
            ),
            const SizedBox(height: Medidas.s),
            Boton(
              key: const Key('sms-no-es'),
              texto: 'No es este',
              icono: Icons.close,
              tipo: TipoBoton.tonal,
              alPulsar: enviando ? null : alRechazar,
            ),
          ],
        );
      case FaseSms.elegir:
        return (
          [
            mensaje(
              Icons.receipt_long,
              debe == null
                  ? 'Hay varias iguales'
                  : espera.sinCuadrar
                  ? 'No vemos uno de ${dinero(debe, monedaDebe ?? 'CUP')}'
                  : 'Hay ${espera.opciones.length} de ${dinero(debe, monedaDebe ?? 'CUP')}',
              espera.sinCuadrar
                  ? '¿Pusiste otro importe? Toca el tuyo.'
                  : 'Toca la de tu plan.',
            ),
            ListaFilas(
              key: const Key('sms-opciones'),
              filas: [
                for (final o in espera.opciones)
                  FilaAccion(
                    key: Key('sms-opcion-${o.numero}'),
                    icono: Icons.receipt_long,
                    tono: Tono.primario,
                    titulo: [
                      if (o.importe case final importe?)
                        dinero(importe, o.moneda ?? 'CUP'),
                      if (o.fecha case final fecha?)
                        fechaLargaTexto(fecha, ahora),
                    ].join(' · '),
                    detalle: o.numero,
                    alPulsar: () => alElegir(o),
                  ),
              ],
            ),
            huecoPago,
            Nota(
              texto: espera.sinCuadrar
                  ? 'Si no es ninguno, puede tardar en salir. No pagues otra vez todavía.'
                  : '¿No sabes cuál? Elige la que creas: nosotros miramos cuál llegó a nuestra tarjeta.',
              icono: Icons.info,
            ),
          ],
          [
            _boton(
              'sms-ninguna',
              'Ninguna es de mi plan',
              Icons.close,
              () => alElegir(null),
              segundo: true,
            ),
          ],
        );
      case FaseSms.noEsta:
        return (
          [
            mensaje(
              Icons.search_off,
              'No está entre las 10 últimas',
              'Puede tardar en salir. Mira otra vez en un rato.',
            ),
            tranquilo,
            huecoPago,
            const Nota(
              texto: 'No pagues otra vez todavía.',
              icono: Icons.back_hand,
              tono: TonoNota.aviso,
            ),
            huecoPago,
            _vias(
              pegar: 'Si ya te llegó',
              buscar: 'Mejor dentro de un rato',
            ),
          ],
          [seguir()],
        );
      case FaseSms.noPermitio:
        return (
          [
            mensaje(
              Icons.check_circle,
              trabaja ? 'Está bien. Sigue trabajando' : 'Está bien',
              'No leímos el mensaje. Puedes darnos tu pago tú mismo.',
              Tono.exito,
            ),
            ListaFilas(
              filas: [
                FilaAccion(
                  key: const Key('sms-seguir-esperando'),
                  icono: Icons.hourglass_top,
                  tono: Tono.primario,
                  titulo: 'No era el de mi pago: seguir esperando',
                  alPulsar: alSeguirEsperando,
                ),
              ],
            ),
            huecoPago,
            _vias(pegar: 'Eliges tú qué mensaje'),
            huecoPago,
            const Nota(
              texto: 'Si ya pagaste, no pagues otra vez.',
              icono: Icons.info,
            ),
          ],
          [seguir()],
        );
      case FaseSms.tarde:
        return (
          [
            mensaje(
              Icons.schedule,
              'Ya no podemos leer ese SMS',
              'Android solo deja unos minutos. El mensaje sigue en tu teléfono.',
            ),
            tranquilo,
            huecoPago,
            _vias(),
          ],
          [
            _boton(
              'sms-pegar',
              'Pegar mi SMS',
              Icons.content_paste,
              alPegar,
            ),
            const SizedBox(height: Medidas.s),
            _boton(
              'sms-escribir',
              'Escribir el número',
              Icons.edit,
              alEscribir,
              segundo: true,
            ),
          ],
        );
      case FaseSms.sinEntender:
        return (
          [
            mensaje(
              Icons.sms_failed,
              'No entendimos ese mensaje',
              'Escribe solo el número. Está en tu SMS, junto a «Nro. Transaccion».',
            ),
            tranquilo,
          ],
          [
            _boton(
              'sms-escribir',
              'Escribir el número',
              Icons.edit,
              alEscribir,
            ),
          ],
        );
      case FaseSms.fallo:
        final motivo = espera.sms?.motivo;
        return (
          [
            mensaje(
              Icons.block,
              'Ese intento no se cobró',
              motivo == null
                  ? 'Lo dice el SMS de tu banco.'
                  : 'Lo dice el SMS de tu banco: «$motivo».',
            ),
            const Nota(
              texto: 'Prueba con otra tarjeta tuya, o pregunta a tu banco.',
              icono: Icons.credit_card,
            ),
            huecoPago,
            const Nota(
              texto: '¿Lo intentaste más de una vez? Busca antes tu pago: pudo salir otro intento.',
              icono: Icons.back_hand,
              tono: TonoNota.aviso,
            ),
            huecoPago,
            _vias(pegar: 'Si otro intento sí salió'),
          ],
          [
            _boton(
              'sms-volver-a-pagar',
              'Volver a pagar',
              Icons.payments,
              alVolverAPagar,
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guardado = ref.watch(pagoGuardadoProvider);
    final datos = guardado.enCurso?.datos;
    final licencia = ref.watch(licenciaProvider);
    final (cuerpo, pie) = _partes(
      leido ?? ref.watch(esperaSmsProvider),
      trabaja: licencia.vale || guardado.sigueTrabajando(licencia.value),
      ahora: ref.read(relojProvider)(),
      debe: datos?.importe,
      monedaDebe: datos?.moneda,
      tarjetaNuestra: datos?.tarjetaFin,
    );
    return PantallaConPie(
      enBarra: true,
      cabecera: const Cabecera(
        titulo: 'Tu pago',
        accion: BotonAyuda(guia: guiaSms, vidrio: false),
      ),
      cuerpo: [
        const BarraPago(4),
        ...cuerpo,
      ],
      pie: pie,
    );
  }
}
