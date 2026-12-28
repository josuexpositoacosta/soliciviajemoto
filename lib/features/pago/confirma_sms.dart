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
    super.key,
  });

  final bool enviando;

  /// «Sí, es mi pago».
  final VoidCallback alAceptar;

  /// «No es este».
  final VoidCallback alRechazar;
  final VoidCallback alPegar;
  final VoidCallback alEscribir;
  final VoidCallback alVolverAPagar;

  static const _hueco = SizedBox(height: Medidas.sm);

  Widget _pegar(String detalle) => ListaFilas(
    key: const Key('sms-otra-via'),
    filas: [
      FilaAccion(
        key: const Key('sms-pegar'),
        icono: Icons.content_paste,
        tono: Tono.primario,
        titulo: 'Pegar mi SMS',
        detalle: detalle,
        alPulsar: alPegar,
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
    BuildContext context,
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
      'Seguir',
      Icons.arrow_forward,
      () => Navigator.of(context).maybePop(),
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
      case FaseSms.nada || FaseSms.esperando:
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
        final moneda = sms.moneda ?? 'CUP';
        return (
          [
            mensaje(
              Icons.receipt_long,
              '¿Es este tu pago?',
              'Mira el importe y la fecha.',
            ),
            if (mal?.importe != null) ...[
              Nota(
                key: const Key('sms-otro-importe'),
                texto:
                    'Pagaste otro importe: tu plan es de ${dinero(debe!, monedaDebe ?? 'CUP')}. Si es tu pago, mándalo y una persona '
                    'decide cuántos días te tocan. No mandes lo que falta ni pagues otra vez.',
                icono: Icons.warning,
                tono: TonoNota.aviso,
              ),
              _hueco,
            ],
            if (mal?.tarjetaFin != null) ...[
              Nota(
                key: const Key('sms-otra-tarjeta'),
                texto:
                    'Ese dinero fue a otra tarjeta: la nuestra termina en $tarjetaNuestra. Si es tu pago, mándalo y lo vemos '
                    'contigo. No pagues otra vez sin hablar con nosotros.',
                icono: Icons.credit_card,
                tono: TonoNota.error,
              ),
              _hueco,
            ],
            Tarjeta(
              key: const Key('sms-datos'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (sms.importe case final importe?)
                    _Dato('Importe', dinero(importe, moneda), grande: true),
                  if (sms.fecha case final fecha?)
                    _Dato('Fecha', fechaLargaTexto(fecha, ahora)),
                  if (sms.tarjetaFin case final fin?)
                    _Dato('Tarjeta', 'termina en $fin'),
                  _Dato('Número', sms.numero),
                ],
              ),
            ),
            _hueco,
            const Nota(
              texto: 'Solo mandamos estos datos. Tu saldo, nunca.',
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
      case FaseSms.noPermitio:
        return (
          [
            mensaje(
              Icons.check_circle,
              trabaja ? 'Está bien. Sigue trabajando' : 'Está bien',
              'No leímos el mensaje. Puedes darnos tu pago tú mismo.',
              Tono.exito,
            ),
            _pegar('Eliges tú qué mensaje'),
            _hueco,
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
            _hueco,
            const Nota(
              texto: '¿Lo intentaste más de una vez? Mira antes tus mensajes: pudo salir otro intento.',
              icono: Icons.back_hand,
              tono: TonoNota.aviso,
            ),
            _hueco,
            _pegar('Si otro intento sí salió'),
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
    final datos = ref.watch(pagoGuardadoProvider).enCurso?.datos;
    final (cuerpo, pie) = _partes(
      context,
      ref.watch(esperaSmsProvider),
      trabaja: ref.watch(licenciaProvider).vale,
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
        const Text(
          'Paso 4 de 4: confirma',
          style: TextStyle(
            fontSize: Letra.pequeno,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: Medidas.s),
        const ExcludeSemantics(
          child: ProgresoPasos(paso: 4, total: 4, hechosEnVerde: true),
        ),
        const SizedBox(height: Medidas.sm),
        ...cuerpo,
      ],
      pie: pie,
    );
  }
}

/// Un dato con su nombre. Con la letra grande, el valor baja a otra línea.
class _Dato extends StatelessWidget {
  const new(this.nombre, this.valor, {this.grande = false});

  final String nombre;
  final String valor;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Medidas.s),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Medidas.sm,
          children: [
            Text(
              nombre,
              style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
            ),
            Text(
              valor,
              style: grande
                  ? Letra.titular(Letra.titulo, color: p.primarioTexto)
                  : const TextStyle(
                      fontSize: Letra.cuerpo,
                      fontWeight: FontWeight.w700,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
