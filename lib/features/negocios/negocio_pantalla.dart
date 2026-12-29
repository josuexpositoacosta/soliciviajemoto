import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/negocios/catalogo_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocios_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uuid/uuid.dart';

/// NE2 · La ficha. Se abre con lo de la lista y se completa; sin internet, con la guardada de los últimos 7 días.
class NegocioPantalla extends ConsumerStatefulWidget {
  const new({required this.negocio, super.key, this.desde});

  final Negocio negocio;

  /// Desde dónde se mide la distancia.
  final LatLng? desde;

  static void abrir(BuildContext context, Negocio negocio, {LatLng? desde}) =>
      Navigator.of(context)
          .push<void>(
            MaterialPageRoute(
              builder: (_) =>
                  NegocioPantalla(negocio: negocio, desde: desde),
            ),
          )
          .ignore();

  @override
  ConsumerState<NegocioPantalla> createState() => _NegocioPantallaState();
}

class _NegocioPantallaState extends ConsumerState<NegocioPantalla> {
  Negocio? _ficha;

  /// Lo que se ve es lo guardado, de entonces.
  DateTime? _de;
  bool _cargando = true;
  bool _yaNoEsta = false;
  Object? _fallo;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(porMandarProvider).apuntar(widget.negocio.id, 'visita'));
    unawaited(_cargar());
  }

  Future<void> _cargar() async {
    await null;
    if (!mounted) return;
    setState(() {
      _cargando = true;
      _fallo = null;
    });
    final id = widget.negocio.id;
    final guardados = ref.read(negociosGuardadosProvider);
    try {
      final r = await ref.read(negociosRepositorioProvider).ficha(id);
      if (!mounted) return;
      final ficha = Negocio.leer(r);
      setState(() {
        _cargando = false;
        _ficha = ficha;
        _de = null;
      });
      if (ficha != null) await guardados.guardarFicha(id, r);
    } on Exception catch (e) {
      if (!mounted) return;
      ref.read(funcionesProvider.notifier).siSeApago(e);
      if (e is PostgrestException && e.code == 'PT404') {
        setState(() {
          _cargando = false;
          _yaNoEsta = true;
        });
        return guardados.guardarFicha(id, null);
      }
      final g = sinRedPara(e) ? await guardados.ficha(id) : null;
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _fallo = e;
        if (g == null) return;
        _ficha = Negocio.leer(g.ficha);
        _de = g.en;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final encendido = ref.watch(funcionesProvider.select((f) => f.negocios));
    final ficha = _ficha;
    final n = ficha ?? widget.negocio;
    final cabecera = Cabecera(
      titulo: n.nombre,
      accion: const BotonAyuda(guia: guiaNegocio, vidrio: false),
    );
    if (!encendido || _yaNoEsta) {
      return PantallaConPie(
        cabecera: cabecera,
        cuerpo: [
          MensajeCentrado(
            key: const Key('negocio-no-esta'),
            icono: Icons.storefront,
            titulo: encendido ? 'Este negocio ya no está' : yaNoEsta,
          ),
        ],
        pie: [
          Boton(
            texto: 'Volver',
            icono: Icons.arrow_back,
            alPulsar: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }
    final p = Paleta.de(context);
    final listas = ref.watch(listasNegociosProvider);
    final ahora = ref.read(relojProvider)();
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final categorias = [
      for (final id in [?n.categoria, ...n.otras]) ?listas.categoria(id)?.nombre,
    ].join(' y ');
    final telefono = ficha?.telefono;
    final domicilio =
        ficha != null &&
        ficha.domicilios &&
        ref.watch(funcionesProvider.select((f) => f.domicilio != null)) &&
        // Pide quien va de cliente.
        ref.watch(perfilProvider.select((v) => v.value?.rol != Rol.conductor));
    return PantallaConPie(
      cabecera: cabecera,
      enBarra: true,
      cuerpo: [
        if (_de case final de?) ...[
          Nota(
            key: const Key('ficha-guardada'),
            texto:
                'Sin internet. Esto es ${deCuandoTexto(de, ahora, de24: de24)} y puede haber cambiado.',
            icono: Icons.cloud_off,
            tono: TonoNota.aviso,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconoCirculo(
              icono: iconoDeClave(listas.categoria(n.categoria)?.icono),
              grande: true,
            ),
            const SizedBox(width: Medidas.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EstadoNegocio(n, desde: widget.desde, viejo: _de != null),
                  if (categorias.isNotEmpty)
                    Text(
                      categorias,
                      style: TextStyle(
                        fontSize: Letra.pequeno,
                        color: p.tenue,
                      ),
                    ),
                  if (_de == null && !n.horario.abierto(ahora))
                    if (n.horario.proximaApertura(ahora, de24: de24)
                        case final abre?)
                      Text(
                        abre,
                        style: const TextStyle(fontSize: Letra.pequeno),
                      ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Medidas.sm),
        Wrap(
          alignment: WrapAlignment.spaceEvenly,
          spacing: Medidas.l,
          runSpacing: Medidas.sm,
          children: [
            if (ficha?.whatsapp case final numero?)
              _Accion(
                key: const Key('whatsapp-negocio'),
                icono: Icons.chat,
                texto: 'WhatsApp',
                alPulsar: () => _whatsapp(numero),
              ),
            _Accion(
              key: const Key('como-llegar-negocio'),
              icono: Icons.directions,
              texto: 'Cómo llegar',
              alPulsar: () => abrirFuera(
                context,
                ref.read(telefonoProvider).mapa(n.punto, n.nombre),
                siNo: 'No hay ninguna app de mapas.',
              ).ignore(),
            ),
          ],
        ),
        if (_cargando) ...[
          const SizedBox(height: Medidas.m),
          const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Trayendo la ficha',
            ),
          ),
        ],
        if (ficha == null && _fallo != null) ...[
          const SizedBox(height: Medidas.sm),
          Nota(
            key: const Key('fallo-ficha'),
            texto: sinRedPara(_fallo!)
                ? 'Sin internet: esta ficha no la habías abierto en los últimos días.'
                : 'No se pudo traer la ficha.',
            icono: sinRedPara(_fallo!) ? Icons.cloud_off : Icons.error,
            tono: TonoNota.aviso,
          ),
        ],
        if (ficha != null) ...[
          if (ficha.descripcion case final d?) ...[
            const SizedBox(height: Medidas.sm),
            Text(d, style: const TextStyle(fontSize: Letra.cuerpo)),
          ],
          const SizedBox(height: Medidas.sm),
          if (ficha.articulos.isEmpty)
            const Nota(
              key: Key('sin-articulos'),
              texto: 'Pregunta por teléfono qué tiene y a cuánto.',
              icono: Icons.call,
            )
          else
            _Precios(
              ficha,
              alVerTodo: () => CatalogoPantalla.abrir(context, ficha),
            ),
          const SizedBox(height: Medidas.sm),
          ListaFilas(
            filas: [
              FilaAccion(
                key: const Key('direccion-negocio'),
                icono: Icons.place,
                titulo: [?ficha.direccion, ?ficha.ciudad].join(', '),
                detalle: ficha.horario.vacio
                    ? null
                    : ficha.horario.resumen(de24: de24),
                flecha: false,
                alPulsar: null,
              ),
              if (domicilio)
                FilaAccion(
                  key: const Key('pedir-domicilio-negocio'),
                  icono: Icons.inventory_2,
                  titulo: 'Pedir a domicilio',
                  detalle: 'Te lo lleva un conductor',
                  alPulsar: () => _pedirDomicilio(ficha),
                ),
            ],
          ),
          if (listas.denuncias.isNotEmpty) ...[
            const SizedBox(height: Medidas.xs),
            EnlaceAccion(
              key: const Key('denunciar-negocio'),
              texto: 'Denunciar este negocio',
              icono: Icons.flag,
              alPulsar: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                showDragHandle: true,
                builder: (_) =>
                    DenunciaHoja(negocio: ficha.id, motivos: listas.denuncias),
              ).ignore(),
            ),
          ],
        ],
      ],
      pie: [
        if (telefono != null)
          Boton(
            key: const Key('llamar-negocio'),
            texto: 'Llamar',
            icono: Icons.call,
            alPulsar: () => _llamar(telefono),
          )
        else if (ficha == null && _fallo != null)
          Boton(
            key: const Key('reintentar-ficha'),
            texto: 'Reintentar',
            icono: Icons.refresh,
            alPulsar: _cargar,
          ),
      ],
    );
  }

  void _llamar(String numero) {
    abrirFuera(
      context,
      ref.read(telefonoProvider).llamar(numero),
      siNo: 'No se pudo abrir. Marca tú al $numero.',
    ).ignore();
    unawaited(ref.read(porMandarProvider).apuntar(widget.negocio.id, 'llamada'));
  }

  void _whatsapp(String numero) {
    abrirFuera(
      context,
      ref.read(telefonoProvider).whatsapp(numero),
      siNo: 'No se pudo abrir WhatsApp. Su número es el $numero.',
    ).ignore();
    unawaited(ref.read(porMandarProvider).apuntar(widget.negocio.id, 'llamada'));
  }

  /// Un domicilio con la recogida puesta en el negocio. Lo demás lo dice quien pide.
  void _pedirDomicilio(Negocio n) => pedirCon(
    context,
    ref,
    (b) => b
      ..pideDomicilio = true
      ..recogerEn(n.punto, direccion: n.direccion)
      ..referencia = n.nombre,
  );
}

/// Un botón redondo con su palabra debajo.
class _Accion extends StatelessWidget {
  const new({
    required this.icono,
    required this.texto,
    required this.alPulsar,
    super.key,
  });

  final IconData icono;
  final String texto;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      BotonRedondo(
        icono: icono,
        descripcion: texto,
        grande: true,
        alPulsar: alPulsar,
      ),
      const SizedBox(height: Medidas.xs),
      ExcludeSemantics(
        child: Text(
          texto,
          style: const TextStyle(
            fontSize: Letra.pequeno,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}

/// Los primeros que puso, con de cuándo es cada precio, y «Ver todo».
class _Precios extends ConsumerWidget {
  const new(this.negocio, {required this.alVerTodo});

  final Negocio negocio;
  final VoidCallback alVerTodo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final ahora = ref.read(relojProvider)();
    final dias = ref.watch(listasNegociosProvider.select((l) => l.diasPrecio));
    return Tarjeta(
      key: const Key('precios-negocio'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final a in negocio.articulos) ...[
            // El precio baja de renglón si no cabe al lado.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: Medidas.s,
              children: [
                Text(
                  a.nombre,
                  style: const TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  a.precioDicho(ahora, dias),
                  style: TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w700,
                    color: p.primarioTexto,
                  ),
                ),
              ],
            ),
            Text(
              a.resumen(ahora, dias),
              style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
            ),
            const SizedBox(height: Medidas.s),
          ],
          EnlaceAccion(
            key: const Key('ver-todo'),
            texto: 'Ver todo (${negocio.cuantosArticulos})',
            icono: Icons.list,
            alPulsar: alVerTodo,
          ),
        ],
      ),
    );
  }
}

/// «¿Qué está mal aquí?»: un motivo y una nota. Sin internet se guarda y sale sola.
class DenunciaHoja extends ConsumerStatefulWidget {
  const new({
    required this.negocio,
    required this.motivos,
    super.key,
    this.articulo,
  });

  final String negocio;

  /// Solo ese artículo, no el negocio entero.
  final String? articulo;
  final List<MotivoDenuncia> motivos;

  @override
  ConsumerState<DenunciaHoja> createState() => _DenunciaHojaState();
}

class _DenunciaHojaState extends ConsumerState<DenunciaHoja> {
  static const _maximoNota = 300;

  final _nota = TextEditingController();

  /// El mismo en cada intento: repetirla no duplica.
  final _id = const Uuid().v4();
  String? _motivo;
  bool _mandando = false;
  String? _error;

  /// Lo que se dice al acabar.
  String? _hecho;

  @override
  void dispose() {
    _nota.dispose();
    super.dispose();
  }

  Future<void> _mandar() async {
    final nota = _nota.text.trim();
    if (nota.runes.length > _maximoNota) {
      return setState(() => _error = 'La nota, como mucho $_maximoNota letras.');
    }
    final datos = {
      'p_id': _id,
      'p_negocio': widget.negocio,
      'p_articulo': ?widget.articulo,
      'p_motivo': _motivo,
      if (nota.isNotEmpty) 'p_nota': nota,
    };
    setState(() {
      _mandando = true;
      _error = null;
    });
    String? hecho;
    String? error;
    try {
      await ref.read(negociosRepositorioProvider).denunciar(datos);
      hecho =
          'Lo mira una persona. Si hace falta, quitamos el ${widget.articulo == null ? 'negocio' : 'artículo'}.';
    } on PostgrestException catch (e) {
      final apagada = ref.read(funcionesProvider.notifier).siSeApago(e);
      if (e.code == 'PT404') {
        hecho = e.details == 'articulo'
            ? 'Ese artículo ya no está.'
            : 'Ese negocio ya no está.';
      } else {
        error =
            apagada ??
            (e.code == 'PT409'
                ? 'Ya mandaste muchas hoy. Prueba mañana.'
                : e.details == 'propio'
                ? 'Este negocio es tuyo.'
                : 'No se pudo mandar.');
      }
    } on Exception catch (e) {
      if (sinRedPara(e)) {
        await ref.read(porMandarProvider).apuntarDenuncia(datos);
        hecho = 'Guardada. Se manda sola cuando vuelva internet.';
      } else {
        error = 'No se pudo mandar. Inténtalo otra vez.';
      }
    }
    if (!mounted) return;
    setState(() {
      _mandando = false;
      _hecho = hecho;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final hecho = _hecho;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        Medidas.m,
        0,
        Medidas.m,
        Medidas.m + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: hecho != null
            ? [
                MensajeCentrado(
                  key: const Key('denuncia-hecha'),
                  icono: Icons.check_circle,
                  tono: Tono.exito,
                  titulo: 'Gracias por avisar',
                  detalle: hecho,
                ),
                Boton(
                  texto: 'Volver al negocio',
                  icono: Icons.arrow_back,
                  alPulsar: () => Navigator.of(context).pop(),
                ),
              ]
            : [
                Semantics(
                  header: true,
                  child: Text(
                    '¿Qué está mal aquí?',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: Medidas.s),
                for (final m in widget.motivos)
                  Semantics(
                    selected: _motivo == m.nombre,
                    child: FilaAccion(
                      key: Key('motivo-${m.nombre}'),
                      icono: _motivo == m.nombre
                          ? Icons.check
                          : iconoDeClave(m.icono),
                      tono: _motivo == m.nombre ? Tono.primario : Tono.neutro,
                      titulo: m.nombre,
                      detalle: m.dato,
                      suelta: true,
                      flecha: false,
                      alPulsar: () => setState(() => _motivo = m.nombre),
                    ),
                  ),
                const SizedBox(height: Medidas.s),
                Campo(
                  claveCampo: const Key('nota-denuncia'),
                  etiqueta: 'Algo más (opcional)',
                  controlador: _nota,
                  mayusculas: TextCapitalization.sentences,
                  lineas: 3,
                  error: _error,
                ),
                const SizedBox(height: Medidas.sm),
                Boton(
                  key: const Key('mandar-denuncia'),
                  texto: 'Mandar la denuncia',
                  icono: Icons.send,
                  cargando: _mandando,
                  alPulsar: _motivo == null ? null : _mandar,
                ),
              ],
      ),
    );
  }
}
