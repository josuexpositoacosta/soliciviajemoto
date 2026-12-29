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
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/invitar/invitar.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';

/// «Invitar»: cuánto falta para el premio, el código, el botón para mandarlo y cada invitado en una línea.
class InvitarPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<InvitarPantalla> createState() => _InvitarPantallaState();
}

class _InvitarPantallaState extends ConsumerState<InvitarPantalla> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(invitarProvider.notifier).abrir());
    });
  }

  String _mensaje(String codigo) => textoInvitar(
    primerNombre(ref.read(usuarioProvider).value?.nombre ?? ''),
    codigo,
  );

  /// Abre WhatsApp y la persona elige a quién; sin WhatsApp, lo que elija para compartir.
  Future<void> _mandar(String codigo) async {
    final texto = _mensaje(codigo);
    final compartir = ref.read(telefonoProvider);
    if (await ref.read(telefonoPagoProvider).whatsapp('', texto)) return;
    if (!mounted) return;
    await abrirFuera(
      context,
      compartir.compartir(texto),
      siNo: 'No se pudo abrir el menú de compartir.',
    );
  }

  Future<void> _copiar(String codigo) async {
    await Clipboard.setData(ClipboardData(text: codigo));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Código copiado')));
  }

  void _verMensaje(String codigo) => unawaited(
    abrirHoja<void>(
      context,
      titulo: 'Esto les llega',
      cuerpo: (context, _) => Tarjeta(
        color: Paleta.de(context).superficieAlta,
        child: Text(
          _mensaje(codigo),
          key: const Key('mensaje-invitar'),
          style: const TextStyle(fontSize: Letra.cuerpo),
        ),
      ),
      pie: (context) => [
        const Nota(
          texto: 'Se abre ya escrito. Lo mandas tú.',
          icono: Icons.touch_app,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ajustes = ref.watch(funcionesProvider.select((f) => f.referidos));
    final estado = ref.watch(invitarProvider);
    final datos = estado.datos;
    final cabecera = Cabecera(
      titulo: 'Invitar',
      accion: const BotonAyuda(guia: guiaInvitar, vidrio: false),
    );
    if (ajustes == null || datos == null) {
      final fallo = estado.fallo;
      return PantallaConPie(
        cabecera: cabecera,
        cuerpo: [
          if (ajustes == null)
            const MensajeCentrado(titulo: yaNoEsta, icono: Icons.block)
          else if (fallo != null)
            MensajeCentrado(titulo: fallo, icono: Icons.cloud_off)
          else
            const Padding(
              padding: EdgeInsets.all(Medidas.l),
              child: Center(
                child: CircularProgressIndicator(semanticsLabel: 'Cargando'),
              ),
            ),
        ],
        pie: [
          if (ajustes != null && fallo != null)
            Boton(
              key: const Key('reintentar-invitar'),
              texto: 'Reintentar',
              icono: Icons.refresh,
              alPulsar: () => ref.read(invitarProvider.notifier).abrir(),
            ),
        ],
      );
    }
    final p = Paleta.de(context);
    final ahora = ref.read(relojProvider)();
    // Sin «gana» (servidor o copia de antes), la meta de los ajustes, como siempre.
    final gana = datos.gana;
    final meta = gana?.meta ?? ajustes.meta;
    final dias = gana?.dias ?? ajustes.premioDias;
    final gano = gana != null && gana.faltan == null;
    final faltan = gana == null ? meta - datos.cuentan : gana.faltan ?? 0;
    final premios = datos.premios;
    final celebra =
        gano && premios.isNotEmpty && premios.first.estado != 'quitado';
    final sinNadie = datos.filas.isEmpty && datos.cuentan == 0;
    final vacio = sinNadie && !gano && premios.isEmpty;
    final descuento = datos.descuento;
    // Mientras va por la primera meta y aún no ganó nada, la segunda no se enseña (RE1).
    final conSegunda =
        descuento != null &&
        (premios.isNotEmpty || faltan <= 0 || descuento.faltan == null);
    final regla =
        'Un invitado cuenta cuando termina ${viajesTexto(ajustes.viajes)} en ${ajustes.plazoDias} días.';
    final tenue = TextStyle(fontSize: Letra.pequeno, color: p.tenue);
    final meInvito = estado.meInvito;
    final ponerHasta = datos.ponerHasta;
    final puedePoner = ponerHasta != null && ponerHasta.isAfter(ahora);
    void irAlCodigo() => context.push(Rutas.ponerCodigo).ignore();
    return PantallaConPie(
      cabecera: cabecera,
      porPartes: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (estado.fallo case final fallo?) ...[
                Nota(
                  key: const Key('invitar-guardado'),
                  texto: switch (estado.visto) {
                    final visto? =>
                      '$fallo Esto es lo visto: ${fechaPasadaTexto(visto, ahora).toLowerCase()}, '
                          '${horaTexto(visto, de24: MediaQuery.alwaysUse24HourFormatOf(context))}.',
                    null => fallo,
                  },
                  icono: Icons.cloud_off,
                  tono: TonoNota.aviso,
                ),
                const SizedBox(height: Medidas.sm),
              ],
              if (celebra)
                MensajeCentrado(
                  key: const Key('premio-ganado'),
                  titulo: '¡Ganaste ${_dias(premios.first.dias)} gratis!',
                  detalle: datos.cuentan == 1
                      ? '1 invitado tuyo ya cuenta.'
                      : '${datos.cuentan} invitados tuyos ya cuentan.',
                  icono: Icons.emoji_events,
                  tono: Tono.primario,
                ),
              for (final premio in premios) ...[
                _NotaPremio(premio, ahora),
                const SizedBox(height: Medidas.sm),
              ],
              if (vacio)
                MensajeCentrado(
                  titulo: 'Gana ${_dias(dias)} gratis',
                  detalle: 'Invita a $meta conductores. $regla',
                  icono: Icons.card_giftcard,
                  tono: Tono.primario,
                )
              else if (faltan > 0)
                _Avance(
                  cuantos: meta - faltan,
                  meta: meta,
                  premio: '${_dias(dias)} gratis',
                  texto: '${_teFaltan(faltan)}. $regla',
                  claveCuantos: const Key('invitar-cuantos'),
                )
              else if (!gano || premios.isEmpty)
                // El premio lo dirá el servidor: aquí no se promete nada.
                Tarjeta(
                  child: Text(
                    'Ya cuentan ${datos.cuentan} invitados tuyos.',
                    key: const Key('invitar-cuantos'),
                    style: Letra.titular(Letra.grande, color: p.texto),
                  ),
                ),
              if (conSegunda) ...[
                const SizedBox(height: Medidas.sm),
                _segunda(descuento),
              ],
              const SizedBox(height: Medidas.sm),
              Tarjeta(
                key: const Key('tu-codigo'),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Tu código', style: tenue),
                          // Entero en una línea: se encoge si no cabe.
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              datos.codigo,
                              key: const Key('codigo-invitar'),
                              style: Letra.titular(
                                Letra.display,
                                color: p.primarioTexto,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    BotonRedondo(
                      key: const Key('copiar-codigo'),
                      icono: Icons.content_copy,
                      descripcion: 'Copiar el código',
                      alPulsar: () => unawaited(_copiar(datos.codigo)),
                    ),
                  ],
                ),
              ),
              EnlaceAccion(
                key: const Key('ver-mensaje'),
                texto: 'Ver el mensaje que les llega',
                icono: Icons.visibility,
                alPulsar: () => _verMensaje(datos.codigo),
              ),
              if (meInvito != null)
                FilaAccion(
                  key: const Key('fila-me-invito'),
                  suelta: true,
                  icono: Icons.how_to_reg,
                  titulo: meInvito.nombre == null
                      ? 'El código que pusiste'
                      : 'Te invitó ${meInvito.nombre}',
                  detalle: estadoMio(meInvito),
                  alPulsar: irAlCodigo,
                )
              else if (puedePoner || estado.pendiente != null)
                FilaAccion(
                  key: const Key('fila-poner-codigo'),
                  suelta: true,
                  icono: Icons.group_add,
                  titulo: '¿Te invitó alguien a ti?',
                  detalle: switch (estado.pendiente) {
                    (codigo: _, error: null) => 'Código guardado, sin mandar',
                    (codigo: _, error: _) => 'Tu código no valió: míralo',
                    null => _quedan(ponerHasta!, ahora),
                  },
                  alPulsar: irAlCodigo,
                ),
              if (!sinNadie) ...[
                const SizedBox(height: Medidas.sm),
                const EtiquetaGrupo('Tus invitados', key: Key('tus-invitados')),
                const SizedBox(height: Medidas.s),
              ],
            ],
          ),
        ),
        ListaPorPartes<Invitado>(
          filas: datos.filas,
          fila: (context, fila, _) => _Fila(fila),
          separador: Divider(height: 1, color: p.borde),
          tarjeta: datos.filas.isEmpty
              ? null
              : const EdgeInsets.symmetric(horizontal: Medidas.m),
          hayMas: datos.tras != null,
          pedirMas: (_) => unawaited(ref.read(invitarProvider.notifier).mas()),
          pidiendoMas: estado.pidiendoMas,
          refrescando: estado.cargando,
          fallo: estado.falloMas,
        ),
      ],
      pie: [
        Boton(
          key: const Key('mandar-whatsapp'),
          texto: gano && premios.isNotEmpty
              ? 'Invitar a otro'
              : 'Mandar por WhatsApp',
          icono: Icons.share,
          alPulsar: () => _mandar(datos.codigo),
        ),
      ],
    );
  }

  static Widget _segunda(Descuento d) {
    const clave = Key('segunda-meta');
    final menos = '${d.porciento} % menos';
    final conCuantos = 'Con ${d.meta} pagas un $menos mientras sigas activo.';
    if (d.tiene) {
      return Nota(
        key: clave,
        texto:
            'Conseguido: tienes un ${d.porciento} % de descuento por tus invitados. Dura mientras sigas activo.',
        icono: Icons.check_circle,
        tono: TonoNota.exito,
      );
    }
    final faltan = d.faltan;
    if (faltan == null) {
      return Nota(
        key: clave,
        texto:
            'Ya llegaste a ${d.meta} invitados. Tu ${d.porciento} % de descuento vuelve en cuanto llegues al mínimo de '
            'viajes del mes.',
        icono: Icons.pause_circle,
        tono: TonoNota.aviso,
      );
    }
    return _Avance(
      key: clave,
      cuantos: d.meta - faltan,
      meta: d.meta,
      premio: menos,
      texto: '${_teFaltan(faltan)}. $conCuantos',
    );
  }

  static String _teFaltan(int n) => n == 1 ? 'Te falta 1' : 'Te faltan $n';

  static String _quedan(DateTime hasta, DateTime ahora) {
    final dias = hasta.difference(ahora).inDays;
    return switch (dias) {
      0 => 'Te queda menos de 1 día para poner su código',
      1 => 'Te queda 1 día para poner su código',
      _ => 'Te quedan $dias días para poner su código',
    };
  }
}

String _dias(int n) => n == 1 ? '1 día' : '$n días';

/// Cuánto va de una meta, qué se gana y su barra.
class _Avance extends StatelessWidget {
  const new({
    required this.cuantos,
    required this.meta,
    required this.premio,
    required this.texto,
    this.claveCuantos,
    super.key,
  });

  final int cuantos;
  final int meta;
  final String premio;
  final String texto;
  final Key? claveCuantos;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Medidas.s,
            children: [
              Text(
                '$cuantos de $meta',
                key: claveCuantos,
                style: Letra.titular(Letra.grande, color: p.texto),
              ),
              Text(
                premio,
                style: TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                  color: p.primarioTexto,
                ),
              ),
            ],
          ),
          const SizedBox(height: Medidas.s),
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: cuantos / meta,
              minHeight: 8,
              borderRadius: BorderRadius.circular(Medidas.radioPildora),
              color: Colores.primario,
              backgroundColor: p.superficieAlta,
            ),
          ),
          const SizedBox(height: Medidas.s),
          Text(
            texto,
            style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
          ),
        ],
      ),
    );
  }
}

/// Un premio en palabras sencillas, según en qué está.
class _NotaPremio extends StatelessWidget {
  const new(this.premio, this.ahora);

  final Premio premio;
  final DateTime ahora;

  @override
  Widget build(BuildContext context) {
    final desde = premio.desde;
    final hasta = premio.hasta;
    final de = 'Premio de ${_dias(premio.dias)} gratis';
    final (texto, icono, tono) = switch (premio.estado) {
      'en_espera' => (
        '$de: aún no está sumado. Se suma en unos minutos, o cuando puedas volver a trabajar.',
        Icons.hourglass_top,
        TonoNota.aviso,
      ),
      'guardado' => (
        '$de: guardado. Empieza cuando haya que pagar.',
        Icons.savings,
        TonoNota.exito,
      ),
      'sumado' => (
        desde == null || hasta == null
            ? '$de: ya sumado a tu plan.'
            : '$de: ya sumado, del ${fechaLargaTexto(desde, ahora)} al ${fechaLargaTexto(hasta, ahora)}.',
        Icons.event_available,
        TonoNota.exito,
      ),
      'quitado' => ('$de: se quitó.', Icons.block, TonoNota.error),
      _ => ('$de.', Icons.card_giftcard, TonoNota.exito),
    };
    return Nota(texto: texto, icono: icono, tono: tono);
  }
}

/// Cómo va lo de quien puso un código.
String estadoMio(Invitacion i) => switch (i.estado) {
  'apuntado' => switch (i.faltan) {
    1 => 'Te falta 1 viaje para que le cuente',
    final int n => 'Te faltan $n viajes para que le cuente',
    null => 'Su código está puesto',
  },
  'por_revisar' => 'Lo estamos revisando',
  'cuenta' => 'Ya le cuenta',
  'no_cuenta' => switch (i.causa) {
    'plazo' => 'No cuenta: se acabó el plazo',
    'cuenta_borrada' => 'No cuenta: la cuenta se borró',
    _ => 'No cuenta',
  },
  _ => 'Su código está puesto',
};

class _Fila extends StatelessWidget {
  const new(this.invitado);

  final Invitado invitado;

  @override
  Widget build(BuildContext context) {
    final i = invitado;
    final (texto, icono, tono) = switch (i.estado) {
      'apuntado' => switch (i.faltan) {
        1 => ('Le falta 1 viaje', Icons.timelapse, Tono.primario),
        final int n => ('Le faltan $n viajes', Icons.timelapse, Tono.primario),
        null => ('Se apuntó', Icons.person_add, Tono.neutro),
      },
      'por_revisar' => ('Lo estamos revisando', Icons.search, Tono.neutro),
      'cuenta' => ('Ya cuenta', Icons.check_circle, Tono.exito),
      'no_cuenta' => ('No cuenta', Icons.block, Tono.peligro),
      _ => ('Se apuntó', Icons.person_add, Tono.neutro),
    };
    // Si se anuló no se dice el porqué.
    final causa = switch (i.causa) {
      'plazo' => 'Se le acabó el plazo',
      'cuenta_borrada' => 'Borró su cuenta',
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Medidas.sm),
      // Con la letra grande, el estado pasa debajo del nombre.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Medidas.s,
        runSpacing: Medidas.xs,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                i.nombre ?? 'Cuenta borrada',
                style: const TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (causa != null)
                Text(
                  causa,
                  style: TextStyle(
                    fontSize: Letra.pequeno,
                    color: Paleta.de(context).tenue,
                  ),
                ),
            ],
          ),
          Etiqueta(texto: texto, icono: icono, tono: tono),
        ],
      ),
    );
  }
}
