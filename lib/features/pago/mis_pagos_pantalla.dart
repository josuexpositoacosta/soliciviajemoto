import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/mis_pagos.dart';
import 'package:soliciviajemoto/features/pago/pagar_pantalla.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/pago_repositorio.dart';
import 'package:soliciviajemoto/features/pago/piezas_pago.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show EtiquetaGrupo, Nota, TonoNota;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// PA6 · «Mis pagos»: arriba, lo que falta por mandar; debajo, todos los de antes con su estado en palabras. Solo se pregunta
/// al abrirla, de 20 en 20.
class MisPagosPantalla extends ConsumerStatefulWidget {
  const new({super.key, this.desdePago = false});

  /// Se abrió desde «Tu pago», que está debajo: se vuelve a ella en vez de abrir otra.
  final bool desdePago;

  static const titulo = 'Mis pagos';

  static void abrir(BuildContext context, {bool desdePago = false}) =>
      Navigator.of(context)
          .push(
            MaterialPageRoute<void>(
              builder: (_) => MisPagosPantalla(desdePago: desdePago),
            ),
          )
          .ignore();

  @override
  ConsumerState<MisPagosPantalla> createState() => _MisPagosPantallaState();
}

class _MisPagosPantallaState extends ConsumerState<MisPagosPantalla> {
  /// Lo que contestó el servidor. null: aún nada, y se enseña lo último que se vio.
  List<AvisoServidor>? _avisos;
  bool _mas = false;
  bool _cargando = false;
  bool _cargandoMas = false;
  Fallo? _fallo;
  Fallo? _falloMas;
  bool _mandando = false;

  /// Lo que pasó al tocar «Mandar ahora», y si salió bien.
  (String, bool)? _dicho;

  /// Lo que se pidió antes de otra consulta ya no vale: pudo cambiar la cuenta.
  int _vez = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_cargar());
  }

  Future<void> _cargar() async {
    final vez = ++_vez;
    setState(() {
      _cargando = true;
      _cargandoMas = false;
      _fallo = _falloMas = null;
    });
    List<AvisoServidor>? avisos;
    var mas = false;
    Fallo? fallo;
    try {
      (:avisos, :mas) = paginaAvisos(
        await ref.read(pagoRepositorioProvider).misAvisos(),
      );
    } on PostgrestException catch (e) {
      // El servidor de antes no tiene esta lista: queda lo que mandó con «Tu pago».
      if (e.code != 'PGRST202') fallo = Fallo.servidor;
    } on Exception catch (e) {
      fallo = Fallo.de(e);
    }
    if (!mounted || vez != _vez) return;
    setState(() {
      _cargando = false;
      _fallo = fallo;
      if (fallo == null) {
        _avisos = avisos;
        _mas = mas;
      }
    });
  }

  Future<void> _verMas() async {
    final antes = _avisos;
    final desde = antes?.lastOrNull?.corto;
    if (antes == null || desde == null || _cargandoMas) return;
    final vez = _vez;
    setState(() {
      _cargandoMas = true;
      _falloMas = null;
    });
    PaginaAvisos? pagina;
    Fallo? fallo;
    try {
      pagina = paginaAvisos(
        await ref.read(pagoRepositorioProvider).misAvisos(desde: desde),
      );
    } on Exception catch (e) {
      fallo = Fallo.de(e);
    }
    if (!mounted || vez != _vez) return;
    setState(() {
      _cargandoMas = false;
      _falloMas = fallo;
      if (pagina case (:final avisos, :final mas)?) {
        _avisos = [...antes, ...avisos];
        // Sin filas nuevas no hay desde dónde seguir.
        _mas = mas && avisos.isNotEmpty;
      }
    });
  }

  Future<void> _mandar() async {
    if (_mandando) return;
    setState(() {
      _mandando = true;
      _dicho = null;
    });
    await ref.read(pagoGuardadoProvider.notifier).enviarPendientes();
    if (!mounted) return;
    final guardado = ref.read(pagoGuardadoProvider);
    setState(() {
      _mandando = false;
      _dicho = guardado.pendientes.any((f) => f.sinMandar)
          ? (
              'No salió todavía. Sigue guardado en tu teléfono: no pagues otra vez.',
              false,
            )
          : ('Mandado. Ya lo tenemos.', true);
    });
  }

  void _abrirPago() {
    if (widget.desdePago) {
      Navigator.of(context).pop();
    } else {
      PagarPantalla.abrir(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref
      // Salió algo que estaba pendiente.
      ..listen(pagoGuardadoProvider.select((g) => g.respuestasSolas), (_, n) {
        if (n > 0) unawaited(_cargar());
      })
      ..listen(usuarioConPerfilProvider, (antes, id) {
        if (antes == null || antes == id) return;
        _avisos = null;
        _mas = false;
        _dicho = null;
        if (id != null) unawaited(_cargar());
      });
    final guardado = ref.watch(pagoGuardadoProvider);
    final ahora = ref.read(relojProvider)();
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final pendientes = guardado.pendientes.reversed.toList();
    final porMandar = pendientes.any((f) => f.porMandar);
    final datos = guardado.datos;
    final antes = pagosDeAntes(
      servidor: _avisos,
      visto: datos == null ? null : MiPago.desde(datos),
      mas: _mas,
      aqui: {...pendientes.map((f) => f.idAviso)},
    );
    final sinSaber = _avisos == null && _cargando;
    return PantallaConPie(
      enBarra: porMandar,
      cabecera: const Cabecera(
        titulo: MisPagosPantalla.titulo,
        accion: BotonAyuda(guia: guiaMisPagos, vidrio: false),
      ),
      porPartes: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_dicho case (final texto, final bien)?) ...[
                Semantics(
                  liveRegion: true,
                  child: Nota(
                    key: const Key('dicho-mandar'),
                    texto: texto,
                    icono: bien ? Icons.check_circle : Icons.info,
                    tono: bien ? TonoNota.exito : TonoNota.aviso,
                  ),
                ),
                huecoPago,
              ],
              if (_fallo case final fallo?) ...[
                Nota(
                  key: const Key('mis-pagos-sin-cargar'),
                  texto: '$fallo Esto es lo último que vimos.',
                  icono: Icons.cloud_off,
                  tono: TonoNota.aviso,
                ),
                const SizedBox(height: Medidas.s),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ChipOpcion(
                    key: const Key('reintentar-mis-pagos'),
                    texto: 'Reintentar',
                    icono: Icons.refresh,
                    seleccionado: false,
                    alPulsar: _cargando ? null : _cargar,
                  ),
                ),
                huecoPago,
              ],
              if (pendientes.isNotEmpty) ...[
                const EtiquetaGrupo('Sin mandar', key: Key('grupo-sin-mandar')),
                const SizedBox(height: Medidas.s),
              ],
            ],
          ),
        ),
        if (pendientes.isNotEmpty)
          ListaPorPartes<FichaPago>(
            filas: pendientes,
            clave: (f) => f.id,
            tarjeta: EdgeInsets.zero,
            separador: const Divider(height: 1),
            fila: (context, f, _) => _Fila(
              key: Key('pago-pendiente-${f.id}'),
              importe: _importe(f.datos.importe, f.datos.moneda),
              etiqueta: _comoVaAqui(f),
              detalle: switch (f.contestadaEn) {
                final cuando? =>
                  '${fechaPasadaTexto(cuando, ahora)}, ${horaTexto(cuando, de24: de24)}',
                null => 'Guardado en tu teléfono',
              },
              alPulsar: _abrirPago,
            ),
          ),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (porMandar) ...[
                huecoPago,
                const Nota(
                  texto: 'Se manda solo al volver internet. O toca «Mandar ahora».',
                  icono: Icons.wifi,
                ),
              ],
              if (pendientes.isNotEmpty) const SizedBox(height: Medidas.l),
              if (antes.isNotEmpty) ...[
                const EtiquetaGrupo('Antes', key: Key('pagos-de-antes')),
                const SizedBox(height: Medidas.s),
              ],
            ],
          ),
        ),
        ListaPorPartes<PagoDeAntes>(
          filas: sinSaber && antes.isEmpty ? null : antes,
          clave: (p) => p.clave,
          tarjeta: EdgeInsets.zero,
          separador: const Divider(height: 1),
          fila: (context, p, _) => _Fila(
            key: Key('pago-de-antes-${p.clave}'),
            importe: _importe(p.importe, p.moneda),
            etiqueta: p.parte ? _unaParte : _comoVa(p.paso),
            detalle: [
              if (p.en case final en?) fechaLargaTexto(en, ahora),
              if (p.corto case final corto?) 'aviso $corto',
              if (p.efectivo) 'en efectivo',
            ].join(' · '),
            masDetalle: _queMas(p, ahora),
            alPulsar: p.abierto ? _abrirPago : null,
          ),
          hayMas: _mas,
          pedirMas: (_) => unawaited(_verMas()),
          pidiendoMas: _cargandoMas,
          refrescando: _cargando,
          fallo: _falloMas?.mensaje,
          mientras: const Padding(
            padding: EdgeInsets.all(Medidas.l),
            child: Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Buscando tus pagos',
              ),
            ),
          ),
          vacio: pendientes.isNotEmpty
              ? null
              : _fallo != null
              ? const MensajeCentrado(
                  icono: Icons.cloud_off,
                  titulo: 'No pudimos mirar tus pagos',
                  detalle: 'En este teléfono no hay ninguno guardado. Mira otra vez con internet.',
                )
              : const MensajeCentrado(
                  icono: Icons.receipt_long,
                  titulo: 'Todavía no hay pagos',
                  detalle: 'Aquí saldrán cuando nos avises de uno.',
                ),
        ),
      ],
      pie: [
        if (porMandar)
          Boton(
            key: const Key('mandar-ahora'),
            texto: 'Mandar ahora',
            icono: Icons.send,
            cargando: _mandando,
            alPulsar: _mandar,
          ),
      ],
    );
  }

  static String _importe(num? importe, String? moneda) =>
      importe == null ? 'Tu pago' : dinero(importe, moneda ?? 'CUP');

  static Etiqueta _comoVaAqui(FichaPago f) => f.sinContestar
      ? const Etiqueta(
          texto: '¿Llegaste a pagar?',
          icono: Icons.help,
          tono: Tono.primario,
        )
      : f.porMandar
      ? const Etiqueta(
          texto: 'Sin mandar',
          icono: Icons.cloud_off,
          tono: Tono.primario,
        )
      : const Etiqueta(
          texto: 'Falta terminarlo',
          icono: Icons.edit,
          tono: Tono.primario,
        );

  static const _unaParte = Etiqueta(
    texto: 'Una parte',
    icono: Icons.pie_chart,
    tono: Tono.primario,
  );

  /// Solo se dice «Confirmado» si lo dice el servidor.
  static Etiqueta _comoVa(PasoEspera paso) => switch (paso) {
    PasoEspera.confirmado => const Etiqueta(
      texto: 'Confirmado',
      icono: Icons.check_circle,
    ),
    PasoEspera.rechazado => const Etiqueta(
      texto: 'No pudimos confirmarlo',
      icono: Icons.error,
      tono: Tono.primario,
    ),
    PasoEspera.encontrado => const Etiqueta(
      texto: 'Llegó: falta confirmarlo',
      icono: Icons.payments,
      tono: Tono.neutro,
    ),
    PasoEspera.aMano => const Etiqueta(
      texto: 'Lo mira una persona',
      icono: Icons.person_search,
      tono: Tono.neutro,
    ),
    _ => const Etiqueta(
      texto: 'Buscándolo',
      icono: Icons.hourglass_top,
      tono: Tono.neutro,
    ),
  };

  static String? _queMas(PagoDeAntes p, DateTime ahora) {
    final motivo = p.motivo?.trim() ?? '';
    final texto = [
      if (p.paso == PasoEspera.rechazado && motivo.isNotEmpty)
        'Motivo: $motivo${motivo.endsWith('.') ? '' : '.'}',
      if (p.paso == PasoEspera.rechazado)
        'Tócalo para arreglarlo. No pagues otra vez sin hablar con nosotros.',
      if (p.paso.loTiene) 'No pagues otra vez.',
      if (p.falta case final falta?)
        'Te faltan ${dinero(falta, p.moneda ?? 'CUP')}. Tócalo para pagarlos.'
      else if (p.parte)
        'Contó para completar tu plan.',
      if (p.deMas) 'Lo de ese mes ya estaba pagado con otro.',
      if (p.hasta case final hasta?)
        'Tu plan, hasta el ${fechaLargaTexto(hasta, ahora)}.',
    ].join(' ');
    return texto.isEmpty ? null : texto;
  }
}

/// Un pago: cuánto, en qué va y cuándo. Con la letra grande, la etiqueta baja a otra línea.
class _Fila extends StatelessWidget {
  const new({
    required this.importe,
    required this.etiqueta,
    required this.detalle,
    super.key,
    this.masDetalle,
    this.alPulsar,
  });

  final String importe;
  final Widget etiqueta;
  final String detalle;
  final String? masDetalle;

  /// null: ya está cerrado y no hay nada que hacer.
  final VoidCallback? alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final tenue = TextStyle(
      fontSize: Letra.pequeno,
      fontWeight: FontWeight.w500,
      color: p.tenue,
    );
    final cuerpo = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Medidas.m,
        vertical: Medidas.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: Medidas.s,
                  runSpacing: Medidas.xs,
                  children: [
                    Text(
                      importe,
                      style: const TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    etiqueta,
                  ],
                ),
                if (detalle.isNotEmpty) ...[
                  const SizedBox(height: Medidas.xs),
                  Text(detalle, style: tenue),
                ],
                if (masDetalle case final mas?) ...[
                  const SizedBox(height: Medidas.xs),
                  Text(mas, style: tenue),
                ],
              ],
            ),
          ),
          if (alPulsar != null) ...[
            const SizedBox(width: Medidas.s),
            Icon(Icons.chevron_right, color: p.tenue),
          ],
        ],
      ),
    );
    return Semantics(
      container: true,
      button: alPulsar != null,
      child: alPulsar == null
          ? cuerpo
          : InkWell(onTap: alPulsar, child: cuerpo),
    );
  }
}
