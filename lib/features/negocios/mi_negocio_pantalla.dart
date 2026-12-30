import 'dart:async';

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
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/negocios/cerrar_negocio_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/foto_negocio.dart';
import 'package:soliciviajemoto/features/negocios/mi_negocio.dart';
import 'package:soliciviajemoto/features/negocios/mis_articulos_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/oferta_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/poner_negocio_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:soliciviajemoto/features/pago/piezas_pago.dart' show EstadoPago;
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart'
    show fechaLargaTexto, inicialesDe;
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart'
    show nuevoIdProvider;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show abrirFuera, letraMuyGrande;

/// NE4 · Mi negocio: una sola pantalla para todos los estados. Arriba cambia la tarjeta y abajo, lo que toca hacer. Quien
/// no tiene ninguno pasa directo a ponerlo.
class MiNegocioPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<MiNegocioPantalla> createState() => _MiNegocioPantallaState();
}

class _MiNegocioPantallaState extends ConsumerState<MiNegocioPantalla> {
  late final MisNegociosControl _control = ref.read(
    misNegociosProvider.notifier,
  );
  bool _cargando = true;
  Object? _fallo;

  /// No tiene ninguno: lo que se ve es el alta.
  BorradorNegocio? _alta;

  /// Con varios, cuál se mira.
  String? _elegido;

  /// Lo que se está haciendo, por la clave de su botón, y por qué falló.
  String? _haciendo;
  String? _error;

  /// Acaba de decir que sus precios siguen igual.
  bool _alDia = false;

  @override
  void initState() {
    super.initState();
    unawaited(_cargar());
  }

  Future<void> _cargar() async {
    await null;
    if (!mounted || !ref.read(funcionesProvider).negocios) return;
    setState(() {
      _cargando = true;
      _fallo = null;
    });
    unawaited(ref.read(listasNegociosProvider.notifier).pedir());
    Object? fallo;
    try {
      // Antes de mirar, que salga lo que quedó sin mandar: así las cuentas cuadran.
      try {
        await ref
            .read(porMandarProvider)
            .articulos
            .enviar(ref.read(servidorNegociosProvider));
      } on Exception {
        // Sigue guardado y se ve en la lista.
      }
      await _control.pedir();
      if (mounted) {
        ref
            .read(porMandarProvider)
            .fotos
            .enviar(ref.read(servidorNegociosProvider))
            .ignore();
      }
    } on Exception catch (e) {
      fallo = e;
      if (mounted) ref.read(funcionesProvider.notifier).siSeApago(e);
    }
    if (!mounted) return;
    setState(() {
      _cargando = false;
      _fallo = fallo;
      // Sin internet también se puede ir escribiendo.
      if (!ref.read(misNegociosProvider).hay &&
          (fallo == null || sinRedPara(fallo))) {
        _alta = _nuevo();
      }
    });
  }

  BorradorNegocio _nuevo() => BorradorNegocio(id: ref.read(nuevoIdProvider)());

  Future<void> _hacer(String clave, Future<void> Function() accion) async {
    if (_haciendo != null) return;
    setState(() {
      _haciendo = clave;
      _error = null;
    });
    String? error;
    try {
      await accion();
    } on Exception catch (e) {
      if (!mounted) return;
      error = falloNegocio(ref.read(funcionesProvider.notifier), e);
    }
    if (!mounted) return;
    setState(() {
      _haciendo = null;
      _error = error;
      _alDia = clave == 'precios-igual' && error == null;
      // Contestó: ya hay internet.
      if (error == null) _fallo = null;
    });
  }

  void _abrir(Widget Function(BuildContext context) pantalla) {
    setState(() {
      _error = null;
      _alDia = false;
    });
    Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: pantalla))
        .ignore();
  }

  void _escribir(BorradorNegocio b) => _abrir(
    (context) => PonerNegocioPantalla(
      borrador: b,
      alAcabar: () => Navigator.of(context).pop(),
    ),
  );

  void _cambiar(MiNegocio n) => _escribir(
    ref.read(misNegociosProvider).borradores[n.id] ?? BorradorNegocio.de(n),
  );

  void _ficha(MiNegocio n) {
    final negocio = Negocio.leer({...n.crudo, 'nombre': n.nombre});
    if (negocio == null) return;
    NegocioPantalla.abrir(context, negocio, mia: true, sinPublicar: !n.aprobado);
  }

  void _preguntar(MiNegocio n, String numero) => abrirFuera(
    context,
    ref
        .read(telefonoPagoProvider)
        .whatsapp(
          numero,
          [
            'Hola. Mi negocio «${n.nombre}» no se publicó y tengo una duda.',
            if (n.motivo case final motivo?) 'Me dieron este motivo: $motivo',
          ].join(' '),
        ),
    siNo: 'No se pudo abrir WhatsApp. Escríbenos al +$numero.',
  ).ignore();

  /// Elige otra y sale sola, sin pasar por «Cambiar datos».
  Future<void> _otraFoto(MiNegocio n) async {
    if (_haciendo != null) return;
    setState(() {
      _haciendo = 'otra-foto';
      _error = null;
    });
    final fotos = ref.read(porMandarProvider).fotos;
    var (:jpg, :fallo) = await elegirFoto();
    if (!mounted) return;
    if (jpg != null) {
      if (await fotos.poner(n.id, ref.read(nuevoIdProvider)(), jpg)) {
        await fotos.soltar(n.id);
        if (mounted) {
          fotos.enviar(ref.read(servidorNegociosProvider)).ignore();
        }
      } else {
        fallo = noSeGuardoFoto;
      }
    }
    if (!mounted) return;
    setState(() {
      _haciendo = null;
      _error = fallo;
    });
  }

  Future<void> _borrar(MiNegocio n, {required bool sinMandar}) async {
    final si = await confirmar(
      context,
      titulo: sinMandar ? '¿Borrar lo que escribiste?' : '¿Borrar «${n.nombre}»?',
      detalle: sinMandar
          ? 'Tendrás que empezar de nuevo.'
          : 'Se borran la ficha, la foto, los precios, las ofertas y las visitas. No se puede deshacer.'
                '${n.fase == FaseNegocio.publicado ? ' Si es por unos días, mejor «Cerrar unos días».' : ''}',
      si: 'Sí, borrar',
      no: 'No, dejarlo',
      icono: Icons.delete,
    );
    if (!si || !mounted) return;
    await _hacer('borrar-negocio', () => _control.borrar(n.id));
    if (!mounted || _error != null) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Borrado.')));
    if (!ref.read(misNegociosProvider).hay) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final mios = ref.watch(misNegociosProvider);
    final encendido = ref.watch(funcionesProvider.select((f) => f.negocios));
    if (encendido) {
      if (_alta case final alta?) {
        return PonerNegocioPantalla(
          borrador: alta,
          alAcabar: () => setState(() => _alta = null),
        );
      }
    }
    final empezado = mios.empezado;
    final todos = [
      ...mios.filas,
      if (empezado != null)
        MiNegocio({
          ...empezado.datos,
          'id': empezado.id,
          'estado': 'borrador',
        }),
    ];
    final n =
        todos.where((v) => v.id == _elegido).firstOrNull ?? todos.firstOrNull;
    const cabecera = Cabecera(
      titulo: 'Mi negocio',
      accion: BotonAyuda(guia: guiaMiNegocio, vidrio: false),
    );
    if (!encendido || n == null) {
      return PantallaConPie(
        cabecera: cabecera,
        cuerpo: [
          if (!encendido)
            const MensajeCentrado(icono: Icons.storefront, titulo: yaNoEsta)
          else if (_fallo case final fallo?)
            MensajeCentrado(
              key: const Key('fallo-mi-negocio'),
              icono: Icons.error,
              titulo: 'No se pudo abrir',
              detalle: falloNegocio(ref.read(funcionesProvider.notifier), fallo),
            )
          else if (_cargando)
            const Padding(
              padding: EdgeInsets.all(Medidas.xl),
              child: Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Buscando tu negocio',
                ),
              ),
            ),
        ],
        pie: [
          if (encendido && _fallo != null)
            Boton(
              key: const Key('reintentar-mi-negocio'),
              texto: 'Reintentar',
              icono: Icons.refresh,
              alPulsar: _cargar,
            ),
        ],
      );
    }
    return PantallaConPie(
      cabecera: cabecera,
      enBarra: true,
      cuerpo: _cuerpo(mios, todos, n),
      pie: [?_boton(n)],
    );
  }

  List<Widget> _cuerpo(MisNegocios mios, List<MiNegocio> todos, MiNegocio n) {
    final p = Paleta.de(context);
    final ahora = ref.read(relojProvider)();
    final listas = ref.watch(listasNegociosProvider);
    final sinMandar = mios.fila(n.id) == null;
    final foto = ref.watch(fotoSinSubirProvider(n.id)).value;
    const hueco = SizedBox(height: Medidas.sm);
    final categorias = [
      for (final id in [
        n.crudo['categoria'],
        if (n.crudo['otras'] case final List<dynamic> o) ...o,
      ])
        if (id is int) ?listas.categoria(id)?.nombre,
    ].join(' y ');
    final (icono, titulo, texto, tono) = _estado(n, ahora, listas);
    final filas = _filas(
      mios,
      n,
      ahora,
      listas,
      conFoto: foto != null && !foto.lista,
    );
    return [
      if (_fallo != null) ...[
        Nota(
          key: const Key('mi-negocio-guardado'),
          texto: mios.en == null
              ? 'No se pudo mirar si hay algo nuevo.'
              : '${sinRedPara(_fallo!) ? 'Sin internet' : 'No se pudo mirar si hay algo nuevo'}. Esto es '
                    '${deCuandoTexto(mios.en!, ahora, de24: MediaQuery.alwaysUse24HourFormatOf(context))}.',
          icono: Icons.cloud_off,
          tono: TonoNota.aviso,
        ),
        hueco,
      ],
      if (todos.length > 1) ...[
        Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.s,
          children: [
            for (final v in todos)
              ChipOpcion(
                key: Key('ver-${v.id}'),
                texto: v.nombre,
                seleccionado: v.id == n.id,
                alPulsar: () => setState(() {
                  _elegido = v.id;
                  _error = null;
                  _alDia = false;
                }),
              ),
          ],
        ),
        hueco,
      ],
      Row(
        children: [
          Avatar(iniciales: inicialesDe(n.nombre)),
          const SizedBox(width: Medidas.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  n.nombre,
                  style: const TextStyle(
                    fontSize: Letra.grande,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (categorias.isNotEmpty)
                  Text(
                    categorias,
                    style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                  ),
              ],
            ),
          ),
        ],
      ),
      hueco,
      EstadoPago(icono: icono, titulo: titulo, texto: texto, tono: tono),
      if (_nota(n) case (final icono, final texto, final tono)?) ...[
        hueco,
        Nota(
          key: const Key('nota-mi-negocio'),
          texto: texto,
          icono: icono,
          tono: tono,
        ),
      ],
      if (n.ayuda case final numero?) ...[
        hueco,
        Boton(
          key: const Key('ayuda-negocio'),
          texto: 'Preguntar por WhatsApp',
          icono: Icons.chat,
          tipo: TipoBoton.tonal,
          alPulsar: () => _preguntar(n, numero),
        ),
      ],
      if (_error case final error?) ...[
        hueco,
        Nota(
          key: const Key('error-mi-negocio'),
          texto: error,
          icono: Icons.error,
          tono: TonoNota.error,
        ),
      ],
      if (foto != null && (foto.lista || foto.motivo != null)) ...[
        hueco,
        Nota(
          key: const Key('foto-sin-subir'),
          texto: foto.motivo == null
              ? 'Tu foto está guardada en este teléfono y se manda sola cuando haya internet.'
              : 'No se puso tu foto: ${foto.motivo}. Toca «Cambiar datos» para elegir otra.',
          icono: foto.motivo == null ? Icons.image : Icons.error,
          tono: foto.motivo == null ? null : TonoNota.error,
        ),
      ],
      if (n.motivoFoto case final motivo?
          when foto == null || !foto.lista || foto.motivo != null) ...[
        hueco,
        Nota(
          key: const Key('foto-quitada'),
          texto:
              'Quitamos la foto de tu negocio: $motivo\nLo demás sigue igual.',
          icono: Icons.hide_image,
          tono: TonoNota.aviso,
        ),
        hueco,
        Boton(
          key: const Key('otra-foto'),
          texto: 'Poner otra foto',
          icono: Icons.add_a_photo,
          tipo: TipoBoton.tonal,
          cargando: _haciendo == 'otra-foto',
          alPulsar: () => unawaited(_otraFoto(n)),
        ),
      ],
      if (n.semana case final s? when n.fase == FaseNegocio.publicado) ...[
        hueco,
        Flex(
          key: const Key('cifras-negocio'),
          direction: letraMuyGrande(context) ? Axis.vertical : Axis.horizontal,
          mainAxisSize: MainAxisSize.min,
          spacing: Medidas.sm,
          children: [
            _Cifra(s.visitas, 'visitas esta semana'),
            _Cifra(s.llamadas, 'llamadas esta semana'),
          ],
        ),
      ],
      if (filas.isNotEmpty) ...[hueco, ListaFilas(filas: filas)],
      hueco,
      if (mios.filas.isNotEmpty && mios.puedeOtro && mios.empezado == null)
        EnlaceAccion(
          key: const Key('poner-otro'),
          texto: 'Poner otro negocio',
          icono: Icons.add_business,
          alPulsar: () => _escribir(_nuevo()),
        ),
      EnlaceAccion(
        key: const Key('borrar-negocio'),
        texto: _haciendo == 'borrar-negocio'
            ? 'Borrando…'
            : sinMandar
            ? 'Borrar lo que escribí'
            : 'Borrar mi negocio',
        icono: Icons.delete,
        peligro: true,
        alPulsar: _haciendo == null
            ? () => _borrar(n, sinMandar: sinMandar)
            : null,
      ),
    ];
  }

  (IconData, String, String, TonoNota) _estado(
    MiNegocio n,
    DateTime ahora,
    ListasNegocios listas,
  ) {
    String dia(DateTime d) => fechaLargaTexto(d, ahora);
    final hasta = n.hasta;
    switch (n.fase) {
      case FaseNegocio.borrador:
        return (
          Icons.edit_note,
          'Sin terminar',
          'Nadie lo ve todavía. Sigue donde lo dejaste.',
          TonoNota.aviso,
        );
      case FaseNegocio.porRevisar:
        return (
          Icons.hourglass_top,
          'Lo estamos revisando',
          'Te avisamos aquí cuando se publique.',
          TonoNota.aviso,
        );
      case FaseNegocio.rechazado:
        return (
          Icons.cancel,
          'No se publicó',
          n.motivo ?? 'Revisa tus datos.',
          TonoNota.error,
        );
      case FaseNegocio.vencido:
        return (
          Icons.event_busy,
          'Ya no se ve',
          '${hasta == null ? '' : 'Se vio hasta el ${dia(hasta)}. '}¿Sigues abierto?',
          TonoNota.aviso,
        );
      case FaseNegocio.pausado:
        if (n.motivoPausa case final motivo?) {
          return (Icons.block, 'Lo pausamos nosotros', motivo, TonoNota.error);
        }
        final abre = n.abreEl;
        return (
          Icons.pause_circle,
          abre == null ? 'Cerrado por ahora' : 'Cerrado hasta el ${dia(abre)}',
          abre == null
              ? 'Lo abres tú cuando quieras.'
              : 'Ese día vuelves a salir solo.',
          TonoNota.aviso,
        );
      case FaseNegocio.publicado:
        final precios = n.edadPrecios(ahora);
        final preciosHasta = n.preciosHasta;
        if (_alDia && !n.renovar && preciosHasta != null) {
          return (
            Icons.check_circle,
            'Precios al día',
            n.precios == 1
                ? 'El tuyo vale ${listas.diasPrecio} días más, hasta el ${dia(preciosHasta)}.'
                : 'Los ${n.precios} valen ${listas.diasPrecio} días más, hasta el ${dia(preciosHasta)}.',
            TonoNota.exito,
          );
        }
        if (n.renovar && hasta != null) {
          return (
            Icons.event,
            'Está por vencer',
            'Se ve hasta el ${dia(hasta)}. ¿Sigues abierto?',
            TonoNota.aviso,
          );
        }
        return (
          Icons.check_circle,
          'Publicado',
          [
            if (hasta == null)
              'La gente ya lo ve.'
            else
              'Se ve hasta el ${dia(hasta)}.',
            ?precios,
          ].join(' '),
          TonoNota.exito,
        );
    }
  }

  /// Lo que hay que saber además del estado.
  (IconData, String, TonoNota?)? _nota(MiNegocio n) {
    switch (n.cambios) {
      case CambiosNegocio.porRevisar:
        return (
          Icons.hourglass_top,
          'Estamos revisando tus cambios. Mientras, la gente ve los datos de antes.',
          TonoNota.aviso,
        );
      case CambiosNegocio.rechazados:
        return (
          Icons.error,
          'No aprobamos tus cambios: ${n.motivo ?? 'revisa los datos.'} La gente sigue viendo los de antes. '
              'Toca «Cambiar datos» para corregirlos.',
          TonoNota.error,
        );
      case CambiosNegocio.sinEnviar:
        return (
          Icons.info,
          'Tienes cambios que no llegaste a mandar. Toca «Cambiar datos» y mándalos.',
          TonoNota.aviso,
        );
      case null:
        break;
    }
    return switch (n.fase) {
      FaseNegocio.rechazado => (
        Icons.info,
        'Corrígelo y mándalo otra vez. Lo demás no se pierde.',
        null,
      ),
      FaseNegocio.vencido => (
        Icons.info,
        'Vuelve a salir hoy mismo, con los mismos datos.',
        null,
      ),
      FaseNegocio.pausado when n.motivoPausa == null => (
        Icons.info,
        'Tus precios y tu ficha están guardados.',
        null,
      ),
      FaseNegocio.pausado => (
        Icons.info,
        'La gente no lo ve. Puedes corregir tus datos: volver a enseñarlo lo decidimos nosotros.',
        null,
      ),
      _ => null,
    };
  }

  List<Widget> _filas(
    MisNegocios mios,
    MiNegocio n,
    DateTime ahora,
    ListasNegocios listas, {
    required bool conFoto,
  }) {
    final pendiente = conFoto || mios.borradores[n.id] != null;
    final cambiar = FilaAccion(
      key: const Key('cambiar-datos'),
      icono: Icons.edit,
      tono: Tono.neutro,
      titulo: 'Cambiar datos',
      detalle: pendiente
          ? 'Tienes cambios escritos sin guardar'
          : n.aprobado
          ? 'Nombre, sitio y foto se revisan antes'
          : 'Nombre, sitio, teléfono y horario',
      alPulsar: () => _cambiar(n),
    );
    void abrirLista() => _abrir((_) => MisArticulosPantalla(negocio: n.id));
    final vendo = FilaAccion(
      key: const Key('lo-que-vendo'),
      icono: Icons.list_alt,
      tono: Tono.neutro,
      titulo: 'Lo que vendo y ofrezco',
      detalle: n.loQueOfrece,
      alPulsar: abrirLista,
    );
    final revisar = FilaAccion(
      key: const Key('revisar-precios'),
      icono: Icons.price_change,
      tono: Tono.primario,
      titulo: 'Revisar mis precios',
      detalle: n.preciosViejos == 1
          ? 'Uno ya no se ve por viejo'
          : '${n.preciosViejos} ya no se ven por viejos',
      alPulsar: abrirLista,
    );
    final precios = FilaAccion(
      key: const Key('precios-igual'),
      icono: Icons.update,
      tono: Tono.neutro,
      titulo: 'Mis precios siguen igual',
      detalle: n.edadPrecios(ahora),
      flecha: false,
      cargando: _haciendo == 'precios-igual',
      alPulsar: () => _precios(n),
    );
    return switch (n.fase) {
      FaseNegocio.borrador || FaseNegocio.rechazado => const [],
      FaseNegocio.porRevisar => [
        cambiar,
        FilaAccion(
          key: const Key('ver-mi-ficha'),
          icono: Icons.visibility,
          tono: Tono.neutro,
          titulo: 'Ver mi ficha',
          detalle: 'Como la verá la gente',
          alPulsar: () => _ficha(n),
        ),
      ],
      FaseNegocio.vencido => [
        vendo,
        if (n.preciosViejos > 0) revisar,
        if (n.precios > 0) precios,
        cambiar,
      ],
      FaseNegocio.pausado => [
        vendo,
        if (n.preciosViejos > 0) revisar,
        cambiar,
        if (n.renovar)
          FilaAccion(
            key: const Key('renovar-negocio'),
            icono: Icons.event,
            tono: Tono.neutro,
            titulo: 'Sí, sigo con el negocio',
            detalle: n.hasta == null
                ? null
                : 'Vence el ${fechaLargaTexto(n.hasta!, ahora)}',
            flecha: false,
            cargando: _haciendo == 'renovar-negocio',
            alPulsar: () => _renovar(n),
          ),
      ],
      FaseNegocio.publicado => [
        vendo,
        if (n.preciosViejos > 0) revisar,
        if (n.renovar && n.precios > 0) precios,
        cambiar,
        for (final o in n.ofertas)
          FilaAccion(
            key: Key('oferta-${o.id}'),
            icono: Icons.local_offer,
            tono: Tono.primario,
            titulo: 'Tu oferta, hasta el ${fechaLargaTexto(o.hasta, ahora)}',
            detalle: '${o.texto}. Toca para cambiarla o quitarla',
            alPulsar: () => _oferta(n, o),
          ),
        if (n.ofertas.length < listas.ofertas)
          FilaAccion(
            key: const Key('poner-oferta'),
            icono: Icons.local_offer,
            tono: Tono.neutro,
            titulo: 'Poner una oferta',
            detalle: listas.ofertas == 1
                ? 'Una a la vez, con fecha de fin'
                : 'Hasta ${listas.ofertas} a la vez, con fecha de fin',
            alPulsar: () => _oferta(n, null),
          ),
        FilaAccion(
          key: const Key('cerrar-unos-dias'),
          icono: Icons.pause_circle,
          tono: Tono.neutro,
          titulo: 'Cerrar unos días',
          detalle: 'Deja de salir hasta que vuelvas',
          alPulsar: () => _abrir((_) => CerrarNegocioPantalla(n.id)),
        ),
      ],
    };
  }

  void _oferta(MiNegocio n, Oferta? o) =>
      _abrir((_) => OfertaPantalla(negocio: n.id, oferta: o));

  void _precios(MiNegocio n) => unawaited(
    _hacer('precios-igual', () => _control.confirmarPrecios(n.id)),
  );

  void _renovar(MiNegocio n) =>
      unawaited(_hacer('renovar-negocio', () => _control.renovar(n.id)));

  /// Lo que toca ahora, uno solo.
  Widget? _boton(MiNegocio n) {
    final renovar = Boton(
      key: const Key('renovar-negocio'),
      texto: 'Sí, sigo abierto',
      icono: Icons.check,
      cargando: _haciendo == 'renovar-negocio',
      alPulsar: () => _renovar(n),
    );
    return switch (n.fase) {
      FaseNegocio.borrador => Boton(
        key: const Key('seguir-borrador'),
        texto: 'Seguir',
        icono: Icons.arrow_forward,
        alPulsar: () => _cambiar(n),
      ),
      FaseNegocio.porRevisar => null,
      FaseNegocio.rechazado => Boton(
        key: const Key('corregir-negocio'),
        texto: 'Corregir y mandar',
        icono: Icons.edit,
        alPulsar: () => _cambiar(n),
      ),
      FaseNegocio.vencido => renovar,
      FaseNegocio.pausado when n.motivoPausa != null => null,
      FaseNegocio.pausado => Boton(
        key: const Key('abrir-negocio'),
        texto: 'Abrir hoy',
        icono: Icons.storefront,
        cargando: _haciendo == 'abrir-negocio',
        alPulsar: () => unawaited(
          _hacer('abrir-negocio', () => _control.abrir(n.id)),
        ),
      ),
      FaseNegocio.publicado when n.renovar => renovar,
      FaseNegocio.publicado when n.precios > 0 && !_alDia => Boton(
        key: const Key('precios-igual'),
        texto: 'Mis precios siguen igual',
        icono: Icons.check,
        cargando: _haciendo == 'precios-igual',
        alPulsar: () => _precios(n),
      ),
      FaseNegocio.publicado => Boton(
        key: const Key('ver-mi-ficha'),
        texto: 'Ver mi ficha',
        icono: Icons.visibility,
        tipo: TipoBoton.tonal,
        alPulsar: () => _ficha(n),
      ),
    };
  }
}

/// «48 visitas esta semana». Al lado de la otra o, con la letra muy grande, debajo.
class _Cifra extends StatelessWidget {
  const new(this.cuantas, this.que);

  final int cuantas;
  final String que;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final tarjeta = MergeSemantics(
      child: Tarjeta(
        relleno: const EdgeInsets.all(Medidas.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('$cuantas', style: Letra.titular(Letra.titulo, color: p.texto)),
            Text(que, style: TextStyle(fontSize: Letra.pequeno, color: p.tenue)),
          ],
        ),
      ),
    );
    return letraMuyGrande(context)
        ? SizedBox(width: double.infinity, child: tarjeta)
        : Expanded(child: tarjeta);
  }
}
