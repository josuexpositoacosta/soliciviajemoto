import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/inicio/volver_al_inicio.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/ayuda_pago.dart';
import 'package:soliciviajemoto/features/pago/ayuda_pago_pantalla.dart';
import 'package:soliciviajemoto/features/pago/confirma_sms.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';
import 'package:soliciviajemoto/features/pago/envio_pago.dart';
import 'package:soliciviajemoto/features/pago/espera_sms.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/hora_recordatorio.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/mis_pagos_pantalla.dart';
import 'package:soliciviajemoto/features/pago/numero_sms.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/piezas_pago.dart';
import 'package:soliciviajemoto/features/pago/qr_pago.dart';
import 'package:soliciviajemoto/features/pago/sms_pago.dart';
import 'package:soliciviajemoto/features/pago/tarjeta_guardada.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';
import 'package:soliciviajemoto/features/pago/vista_pago.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show EnlaceAccion, Nota, TonoNota, abrirHoja;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

part 'pago_acciones.dart';
part 'pago_vistas.dart';

/// «Tu pago»: PA1, PA2, PA4 y PA5 en una sola pantalla que cambia según en qué está el pago (`vistaPago`). Todo lo que lleva al
/// pago abre esta, y siempre sale donde iba.
///
/// `mi_pago` solo se pide con ella abierta. La tarjeta se guarda unos días para pagar sin internet (`TarjetaGuardada`), y
/// entonces se dice desde cuándo es. Aquí nunca se pide el PIN ni la tarjeta de quien paga, ni se hace la transferencia ni
/// se llama: se abre Transfermóvil o el marcador.
class PagarPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  /// Lo que dicen los botones que la abren.
  static const titulo = 'Pagar mi plan';

  static void abrir(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const PagarPantalla()))
          .ignore();

  @override
  ConsumerState<PagarPantalla> createState() => _PagarPantallaState();
}

/// El cuerpo de una vista y sus botones de abajo.
typedef _Partes = (List<Widget> cuerpo, List<Widget> pie);

class _PagarPantallaState extends _Acciones with _Vistas {
  _Partes _partes(VistaPago vista, PagoGuardado guardado, MiPago? p) =>
      switch (vista) {
        VistaPago.cargando => (
          const [Nota(texto: 'Mirando tu pago…', icono: Icons.hourglass_empty)],
          const [],
        ),
        VistaPago.sinRed => _sinInternet(),
        VistaPago.gratis => (
          [
            const EstadoPago(
              icono: Icons.check_circle,
              titulo: 'Ahora es gratis',
              texto: 'No tienes que pagar nada.',
            ),
            ..._historial(),
          ],
          const [],
        ),
        VistaPago.noToca => _noToca(p!),
        VistaPago.sinCobro => _sinCobro(p!),
        VistaPago.prepara => _prepara(p!),
        VistaPago.rellena => _rellena(p!),
        VistaPago.codigo => _codigo(p!),
        VistaPago.otroTelefono => _otroTelefono(p!),
        VistaPago.pregunta => _pregunta(),
        VistaPago.noSe => _noSabe(guardado.enCurso!),
        VistaPago.luego => _luego(guardado.enCurso!),
        VistaPago.numero => _ponerNumero(guardado),
        VistaPago.buscar => _buscar(),
        VistaPago.mandando => (
          const [
            EstadoPago(
              icono: Icons.send,
              titulo: 'Mandando…',
              texto: 'Ya quedó guardado en tu teléfono. No pagues otra vez.',
            ),
          ],
          const [],
        ),
        // La pinta ConfirmaSms.
        VistaPago.revisar => (const [], const []),
        VistaPago.guardado => _pendiente(guardado.enCurso!),
        VistaPago.noGuardado => _sinGuardar(guardado.enCurso!),
        VistaPago.negado => _negado(guardado.enCurso!),
        VistaPago.esperando => _esperando(guardado),
        VistaPago.rechazado => _rechazado(p!),
        VistaPago.confirmado => _confirmadoYa(),
      };

  GuiaAyuda _guia(VistaPago vista) => switch (vista) {
    VistaPago.prepara when _vistaHace != null => guiaPagarSinRed,
    VistaPago.rellena => guiaRellenar,
    VistaPago.codigo => guiaCodigo,
    VistaPago.otroTelefono => guiaOtroTelefono,
    VistaPago.pregunta => guiaAvisar,
    VistaPago.noSe || VistaPago.luego => guiaNoSe,
    VistaPago.numero => guiaNumeroPago,
    VistaPago.buscar => guiaBuscarPago,
    VistaPago.cargando ||
    VistaPago.sinRed ||
    VistaPago.gratis ||
    VistaPago.noToca ||
    VistaPago.sinCobro ||
    VistaPago.prepara => guiaPagar,
    _ => guiaConfirmar,
  };

  Widget _confirma(EsperaSms? suyo) => ConfirmaSms(
    leido: suyo,
    enviando: _enviando,
    alAceptar: () => _esMiPago(suyo),
    alRechazar: () => _noEsEste(suyo),
    alPegar: () {
      _trasElSms(VistaPago.numero);
      unawaited(_pegar());
    },
    alEscribir: () => _trasElSms(VistaPago.numero, escribir: true),
    alBuscar: () => _trasElSms(VistaPago.buscar),
    alElegir: (cual) => _elegir(suyo, cual),
    alVolverAPagar: _sms.cerrar,
    alSeguirEsperando: _sms.seguirEsperando,
    alSeguir: _seguir,
  );

  /// A dónde lleva «atrás» sin salir de la pantalla. null: sale.
  VoidCallback? _atras(VistaPago vista) {
    if (_enviando) return null;
    if (_leido != null) {
      return () => setState(() {
        _leido = null;
        _elegida = VistaPago.numero;
      });
    }
    return switch (vista) {
      VistaPago.numero || VistaPago.buscar => () => setState(() {
        _elegida = null;
        _errorNumero = _notaNumero = null;
      }),
      VistaPago.rellena ||
      VistaPago.codigo ||
      VistaPago.otroTelefono => () => _ir(VistaPago.prepara),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    ref
      // Salió solo un aviso que estaba pendiente: lo que se ve ya es de antes.
      ..listen(pagoGuardadoProvider.select((g) => g.respuestasSolas), (_, n) {
        if (n == 0) return;
        _cambio = true;
        if (!_enviando) unawaited(_cargar());
      })
      ..listen(usuarioConPerfilProvider, (antes, id) {
        if (antes != null && antes != id) _otraCuenta(id);
      })
      ..watch(licenciaProvider);
    final guardado = ref.watch(pagoGuardadoProvider);
    final espera = ref.watch(esperaSmsProvider);
    final p = _loUltimo;
    final vista = vistaPago(
      pago: p,
      guardado: guardado,
      elegida: _elegida,
      cargando: _cargando,
      sinRed: _fallo != null,
      mandando: _enviando || espera.fase == FaseSms.cuadra,
      confirmado: _confirmado,
      adelantado: _adelantado,
    );
    final atras = espera.fase.tapa ? null : _atras(vista);
    if (espera.fase == FaseSms.cuadra && !_enviando) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(esperaSmsProvider).fase == FaseSms.cuadra) {
          unawaited(_esMiPago(null));
        }
      });
    }
    final Widget pantalla;
    if (espera.fase.tapa && espera.fase != FaseSms.cuadra) {
      pantalla = _confirma(null);
    } else if (_leido case final leido?) {
      pantalla = _confirma(leido);
    } else if (vista == VistaPago.revisar) {
      pantalla = _confirma(_deLaFicha(guardado.enCurso!));
    } else {
      final (cuerpo, pie) = _partes(vista, guardado, p);
      final guia = _guia(vista);
      pantalla = PantallaConPie(
        // Cada paso empieza arriba.
        key: ValueKey(vista),
        enBarra: pie.isNotEmpty,
        cabecera: Cabecera(
          titulo: 'Tu pago',
          accion: BotonAyuda(
            key: ValueKey(guia.id),
            guia: guia,
            vidrio: false,
          ),
        ),
        cuerpo: [
          if (vista.paso case final paso?) BarraPago(paso),
          if (_deMas) ...[
            Semantics(
              liveRegion: true,
              child: const Nota(
                key: Key('pago-de-mas'),
                texto: 'Eso ya estaba pagado con otro pago. Este lo buscamos por si pagaste dos veces.',
                icono: Icons.info,
              ),
            ),
            huecoPago,
          ],
          ...cuerpo,
        ],
        pie: pie,
      );
    }
    return PopScope(
      canPop: atras == null,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) atras?.call();
      },
      child: pantalla,
    );
  }
}
