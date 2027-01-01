import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/toque_seguido.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/inicio/volver_al_inicio.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/aviso_pasos.dart';
import 'package:soliciviajemoto/features/pago/ayuda_pago.dart';
import 'package:soliciviajemoto/features/pago/ayuda_pago_pantalla.dart';
import 'package:soliciviajemoto/features/pago/confirma_sms.dart';
import 'package:soliciviajemoto/features/pago/dibujos_paso.dart';
import 'package:soliciviajemoto/features/pago/eleccion_pago.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';
import 'package:soliciviajemoto/features/pago/envio_pago.dart';
import 'package:soliciviajemoto/features/pago/espera_sms.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/hora_recordatorio.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/mis_pagos_pantalla.dart';
import 'package:soliciviajemoto/features/pago/numero_sms.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/pasos_banco.dart';
import 'package:soliciviajemoto/features/pago/piezas_guia.dart';
import 'package:soliciviajemoto/features/pago/piezas_pago.dart';
import 'package:soliciviajemoto/features/pago/qr_pago.dart';
import 'package:soliciviajemoto/features/pago/sms_pago.dart';
import 'package:soliciviajemoto/features/pago/tarjeta_guardada.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';
import 'package:soliciviajemoto/features/pago/vista_pago.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show EnlaceAccion, Nota, TonoNota, confirmar;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

part 'pago_acciones.dart';
part 'pago_guiado.dart';
part 'pago_vistas.dart';
part 'vistas_elegir.dart';
part 'vistas_pagando.dart';

/// «Tu pago» (docs/diseno/pago-directo.lienzo.json): todo el pago en una sola pantalla que cambia según en qué está el pago (`vistaPago`). Todo lo que lleva al
/// pago abre esta, y siempre sale donde iba.
///
/// `mi_pago` solo se pide con ella abierta. La tarjeta se guarda unos días para pagar sin internet (`TarjetaGuardada`), y
/// entonces se dice desde cuándo es. Aquí nunca se pide el PIN ni la tarjeta de quien paga, ni se hace la transferencia ni
/// se llama: se abre Transfermóvil o el marcador.
class PagarPantalla extends ConsumerStatefulWidget {
  const new({super.key, this.yaPago = false, this.adelantado = false});

  /// Tocó «Ya pagué» en el aviso de los pasos.
  final bool yaPago;

  /// Aún no le toca y viene a pagar: se le enseña a dónde sin preguntarle otra vez.
  final bool adelantado;

  /// Lo que dicen los botones que la abren.
  static const titulo = 'Pagar mi plan';

  static void abrir(
    BuildContext context, {
    bool yaPago = false,
    bool adelantado = false,
  }) => Navigator.of(context)
      .push(
        MaterialPageRoute<void>(
          builder: (_) =>
              PagarPantalla(yaPago: yaPago, adelantado: adelantado),
        ),
      )
      .ignore();

  @override
  ConsumerState<PagarPantalla> createState() => _PagarPantallaState();
}

/// El cuerpo de una vista y sus botones de abajo.
typedef _Partes = (List<Widget> cuerpo, List<Widget> pie);

class _PagarPantallaState extends _Acciones
    with _Guiado, _Vistas, _VistasElegir, _VistasPagando {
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
        VistaPago.parte => _unaParte(p!),
        VistaPago.banco => _elegirElBanco(p!),
        VistaPago.forma => _elegirLaForma(p!),
        VistaPago.resumen => _resumen(p!),
        VistaPago.paso => _paso(p!),
        VistaPago.codigo => _codigo(p!),
        VistaPago.formas => _otrasFormas(p!),
        VistaPago.copiar => _copiarDatos(p!),
        VistaPago.otroTelefono => _otroTelefono(p!),
        VistaPago.otraTarjeta => _otraTarjeta(p!),
        VistaPago.pregunta => _pregunta(),
        VistaPago.noSe || VistaPago.buscar => _buscar(guardado.enCurso),
        VistaPago.luego => _luego(guardado.enCurso!),
        VistaPago.numero => _ponerNumero(guardado),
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
        VistaPago.cerrado => _pagoCerrado(),
      };

  GuiaAyuda _guia(VistaPago vista) => switch (vista) {
    VistaPago.banco ||
    VistaPago.forma ||
    VistaPago.resumen when _vistaHace != null => guiaPagarSinRed,
    VistaPago.forma || VistaPago.formas => guiaFormas,
    VistaPago.resumen => guiaResumen,
    VistaPago.paso || VistaPago.copiar => guiaRellenar,
    VistaPago.codigo => guiaCodigo,
    VistaPago.otroTelefono => guiaOtroTelefono,
    VistaPago.pregunta => guiaAvisar,
    VistaPago.luego => guiaNoSe,
    VistaPago.numero => guiaNumeroPago,
    VistaPago.noSe || VistaPago.buscar => guiaBuscarPago,
    VistaPago.cargando ||
    VistaPago.sinRed ||
    VistaPago.gratis ||
    VistaPago.noToca ||
    VistaPago.sinCobro ||
    VistaPago.parte ||
    VistaPago.banco => guiaPagar,
    _ => guiaConfirmar,
  };

  String _titulo(VistaPago vista) => switch (vista) {
    VistaPago.resumen => 'Esto vas a hacer',
    VistaPago.codigo => 'Por código',
    VistaPago.pregunta when _porCodigo => 'Por código',
    VistaPago.formas => 'Otras formas',
    VistaPago.copiar => 'Copiar los datos',
    VistaPago.otroTelefono => 'Otro teléfono',
    VistaPago.otraTarjeta => 'Otra tarjeta nuestra',
    VistaPago.numero => 'Ya está pagado',
    VistaPago.noSe || VistaPago.buscar => 'Buscar mi pago',
    _ => 'Tu pago',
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
      VistaPago.paso || VistaPago.codigo => () => _ir(VistaPago.resumen),
      // Quien vuelve otro día entra aquí, y «atrás» sale. Quien está eligiendo, a lo que eligió.
      VistaPago.resumen when _eligiendo => _cambiar,
      VistaPago.forma => () => _ir(VistaPago.banco),
      VistaPago.copiar || VistaPago.otroTelefono || VistaPago.otraTarjeta => () =>
          _ir(VistaPago.formas),
      VistaPago.formas => () => _ir(_entrada),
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
      entrada: _entrada,
      // Si ya no hay código para su banco, por Transfermóvil.
      forma: _porCodigo
          ? FormaPago.codigo
          : _suBanco == null
          ? null
          : FormaPago.app,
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
        key: ValueKey((vista, vista == VistaPago.codigo ? _tramo : null)),
        enBarra: pie.isNotEmpty,
        centrado: switch (cuerpo.firstOrNull) {
          MensajeCentrado() => true,
          EstadoPago(:final centrado) => centrado,
          _ => false,
        },
        cabecera: Cabecera(
          titulo: _titulo(vista),
          accion: BotonAyuda(
            key: ValueKey(guia.id),
            guia: guia,
            vidrio: false,
          ),
        ),
        cuerpo: [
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
      child: SinToqueSeguido(
        momento: (
          vista,
          vista == VistaPago.codigo ? _tramo : null,
          espera.fase.tapa ? espera.fase : null,
          _leido?.fase,
          _salidas,
        ),
        child: pantalla,
      ),
    );
  }
}
