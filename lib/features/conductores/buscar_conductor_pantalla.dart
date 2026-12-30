import 'dart:async';

import 'package:flutter/material.dart';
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
import 'package:soliciviajemoto/features/cerca/buscar_guardados.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/cerca/cerca_control.dart';
import 'package:soliciviajemoto/features/cerca/conductor_elegido.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/acciones_conductor.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/numeros_ficha.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// D5 · Buscar un conductor por nombre, teléfono o chapa. Al escribir se mira lo que ya está en el teléfono, sin red; al
/// servidor se le pregunta solo con «Buscar». Lo buscado no se guarda en ningún sitio.
class BuscarConductorPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<BuscarConductorPantalla> createState() =>
      _BuscarConductorPantallaState();
}

class _BuscarConductorPantallaState
    extends ConsumerState<BuscarConductorPantalla> {
  /// Los límites del servidor.
  static const _maximoLetras = 60;
  static const _maximoFichas = 10;

  final _campo = TextEditingController();
  final _claveCampo = GlobalKey();

  /// Número de la última búsqueda: las respuestas de las anteriores ya no valen.
  int _consulta = 0;
  bool _buscando = false;

  /// Lo que contestó el servidor sobre el texto de ahora; null = no se le ha preguntado.
  List<Ficha>? _delServidor;
  PedidoFallido? _fallo;

  /// Fichas de las que se pidieron los números.
  final _abiertas = <String>{};

  String get _texto => _campo.text.trim();
  ClaseBusqueda get _clase => ClaseBusqueda.de(_texto);
  bool get _larga => _texto.runes.length > _maximoLetras;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(misConductoresProvider.notifier).abrir(todos: true));
    // Los nombres de los cercanos. Los que ya están en el teléfono no se piden.
    unawaited(ref.read(cercaProvider.notifier).pedirFichas());
  }

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  void _alEscribir([String? _]) {
    _consulta++;
    setState(() {
      _buscando = false;
      _delServidor = null;
      _fallo = null;
    });
  }

  Future<void> _buscar() async {
    if (_buscando || _larga || _clase == ClaseBusqueda.corta) return;
    FocusScope.of(context).unfocus();
    final consulta = ++_consulta;
    setState(() {
      _buscando = true;
      _delServidor = null;
      _fallo = null;
    });
    List<Ficha>? fichas;
    PedidoFallido? fallo;
    try {
      fichas = await ref.read(conductoresRepositorioProvider).buscar(_texto);
    } on PedidoFallido catch (e) {
      fallo = e;
    }
    if (!mounted || consulta != _consulta) return;
    setState(() {
      _buscando = false;
      _delServidor = fichas;
      _fallo = fallo;
    });
  }

  /// Su tarjeta está en el inicio, con el mapa y «Pedir a…».
  void _enElMapa(Ficha ficha) {
    ref.read(conductorElegidoProvider.notifier).abrir(ficha);
    context.go(Rutas.inicio);
  }

  @override
  Widget build(BuildContext context) {
    const cabecera = Cabecera(
      titulo: 'Buscar conductor',
      accion: BotonAyuda(guia: guiaBuscarConductor, vidrio: false),
    );
    final arriba = Padding(
      padding: const EdgeInsets.fromLTRB(
        Medidas.m,
        Medidas.xs,
        Medidas.m,
        Medidas.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Campo(
            key: _claveCampo,
            claveCampo: const Key('campo-buscar-conductor'),
            etiqueta: 'Nombre, teléfono o chapa',
            controlador: _campo,
            icono: Icons.search,
            pista: 'Yunior, 51234567…',
            mayusculas: TextCapitalization.words,
            conFoco: true,
            accion: TextInputAction.search,
            alEnviar: _buscar,
            alCambiar: _alEscribir,
            alFinal: _campo.text.isEmpty
                ? null
                : IconButton(
                    key: const Key('boton-borrar-busqueda'),
                    icon: const Icon(Icons.close),
                    color: Paleta.de(context).tenue,
                    tooltip: 'Borrar',
                    onPressed: () {
                      _campo.clear();
                      _alEscribir();
                    },
                  ),
          ),
          // Sin nada escrito, o ya con la respuesta, estorba.
          if (_texto.isNotEmpty && _delServidor == null) ...[
            const SizedBox(height: Medidas.sm),
            Boton(
              key: const Key('boton-buscar'),
              texto: _fallo == null ? 'Buscar' : 'Reintentar',
              icono: _fallo == null ? Icons.search : Icons.refresh,
              cargando: _buscando,
              alPulsar: _larga || _clase == ClaseBusqueda.corta
                  ? null
                  : _buscar,
            ),
          ],
        ],
      ),
    );
    final abajo = SliverPadding(
      padding: const EdgeInsets.fromLTRB(Medidas.m, 0, Medidas.m, Medidas.m),
      sliver: SliverMainAxisGroup(slivers: _cuerpo()),
    );
    Widget desplazable(List<Widget> slivers) => CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: slivers,
    );
    // El campo y el botón se desplazan con lo encontrado: fijos, con el teclado abierto no dejarían verlo.
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
            child: PantallaConPie.esBaja(context)
                ? desplazable([
                    const SliverToBoxAdapter(child: cabecera),
                    SliverToBoxAdapter(child: arriba),
                    abajo,
                  ])
                : Column(
                    children: [
                      cabecera,
                      Expanded(
                        child: desplazable([
                          SliverToBoxAdapter(child: arriba),
                          abajo,
                        ]),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  /// Lo que no crece, en un solo bloque.
  Widget _fijo(List<Widget> hijos) => SliverToBoxAdapter(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: hijos,
    ),
  );

  List<Widget> _sinEscribir() {
    final mios =
        ref.watch(misConductoresProvider.select((e) => e.visibles)) ??
        const <ConductorGuardado>[];
    return [
      _fijo([
        const Nota(
          key: Key('que-sale'),
          texto: 'Solo salen los que enseñan su ficha. Por nombre, en tu ciudad; por teléfono o chapa, en todas y enteros.',
          icono: Icons.info,
        ),
        if (mios.isNotEmpty) ...[
          const SizedBox(height: Medidas.m),
          const _Titulo('Tus guardados'),
        ],
      ]),
      if (mios.isNotEmpty)
        ListaPorPartes<ConductorGuardado>(
          filas: mios,
          clave: (g) => g.id,
          tarjeta: const EdgeInsets.symmetric(vertical: Medidas.xs),
          separador: Divider(
            height: 1,
            thickness: 1,
            indent: Medidas.m,
            endIndent: Medidas.m,
            color: Paleta.de(context).borde,
          ),
          fila: (context, g, _) => FilaAccion(
            key: Key('mio-${g.id}'),
            icono: g.tipo?.icono ?? Icons.person,
            titulo: g.nombre,
            detalle: [
              ?g.tipo?.nombre,
              ?g.marca,
              ?g.color?.toLowerCase(),
            ].join(' · '),
            alPulsar: () {
              FocusScope.of(context).unfocus();
              _campo.text = g.nombre;
              _alEscribir();
            },
          ),
        ),
    ];
  }

  List<Widget> _cuerpo() {
    if (_texto.isEmpty) return _sinEscribir();
    if (_larga || _clase == ClaseBusqueda.corta) {
      return [
        _fijo([
          Nota(
            key: const Key('aviso-letras'),
            texto: _larga
                ? 'Escribe como mucho $_maximoLetras letras.'
                : 'Escribe al menos ${ClaseBusqueda.minimo} letras o números.',
            icono: Icons.info,
          ),
        ]),
      ];
    }
    final numero = _clase == ClaseBusqueda.numero;
    final (guardados, encontrados) = _hallados(numero: numero);
    final preguntado = _delServidor != null;
    return [
      _fijo([
        if (numero && !preguntado) ...[
          const Nota(
            key: Key('aviso-entero'),
            texto:
                'Escribe el teléfono o la chapa enteros: por partes no aparecen.',
            icono: Icons.info,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (_fallo case final fallo?) ...[
          _notaFallo(fallo, numero: numero),
          const SizedBox(height: Medidas.sm),
        ],
        if (guardados.isNotEmpty) const _Titulo('En tu teléfono'),
      ]),
      if (guardados.isNotEmpty)
        ListaPorPartes<_Hallado>(
          filas: guardados,
          clave: (h) => h.clave,
          fila: (context, h, i) => _tarjeta(h, primero: i == 0),
        ),
      if (encontrados.isNotEmpty) ...[
        _fijo([_Titulo(_donde(numero: numero))]),
        ListaPorPartes<_Hallado>(
          filas: encontrados,
          clave: (h) => h.clave,
          fila: (context, h, i) =>
              _tarjeta(h, primero: guardados.isEmpty && i == 0),
          fin: _delServidor!.length >= _maximoFichas
              ? const Nota(
                  texto:
                      'Salen los $_maximoFichas más parecidos. Añade el apellido para ver otros.',
                  icono: Icons.info,
                )
              : null,
        ),
      ] else if (preguntado)
        _fijo([
          if (guardados.isEmpty)
            _NoAparece(texto: _texto, numero: numero)
          else
            Semantics(
              liveRegion: true,
              child: const Nota(
                key: Key('nadie-mas'),
                texto: 'No aparece nadie más.',
                icono: Icons.search_off,
              ),
            ),
        ])
      else if (!numero && _fallo == null && !_buscando)
        _fijo([
          Nota(
            key: const Key('toca-buscar'),
            texto: guardados.isEmpty
                ? 'No está entre los de tu teléfono. Toca «Buscar» para mirar en toda tu ciudad.'
                : '¿No es ninguno? Toca «Buscar» para mirar en toda tu ciudad.',
            icono: Icons.info,
          ),
        ]),
    ];
  }

  /// Por nombre solo se busca en su ciudad.
  String _donde({required bool numero}) {
    final ciudad = ref.watch(perfilProvider.select((p) => p.value?.ciudad));
    return numero || ciudad == null ? 'Encontrados' : 'Encontrados en $ciudad';
  }

  Widget _notaFallo(PedidoFallido fallo, {required bool numero}) => Nota(
    key: const Key('fallo-buscar'),
    texto: switch (fallo.motivo) {
      MotivoFallo.sinRed when numero => 'Sin conexión. Un teléfono o una chapa que no estén en tu teléfono solo se pueden buscar con internet.',
      MotivoFallo.sinRed => 'Sin conexión: solo se puede buscar entre los que ya están en tu teléfono.',
      MotivoFallo.yaNoSePuede => 'Has hecho muchas búsquedas en una hora. Espera un rato y prueba otra vez.',
      _ => fallo.mensaje,
    },
    icono: switch (fallo.motivo) {
      MotivoFallo.sinRed => Icons.cloud_off,
      MotivoFallo.yaNoSePuede => Icons.hourglass_top,
      _ => Icons.error,
    },
    tono:
        fallo.motivo == MotivoFallo.sinRed ||
            fallo.motivo == MotivoFallo.yaNoSePuede
        ? TonoNota.aviso
        : TonoNota.error,
  );

  /// Los del teléfono y, aparte, los que añade el servidor. Nadie sale dos veces, y de cada uno se junta lo que se sabe.
  (List<_Hallado>, List<_Hallado>) _hallados({required bool numero}) {
    final ahora = ref.read(relojProvider)();
    final mios = ref.watch(misConductoresProvider);
    final cerca = ref.watch(cercaProvider).value?.guardado;
    final lista = mios.visibles ?? const <ConductorGuardado>[];
    final vistos = {
      for (final c
          in cerca?.vistos(
                ahora: ahora,
                filtro: const FiltroCerca(metros: FiltroCerca.sinTope),
              ) ??
              const <ConductorCerca>[])
        if (c.transporte.ficha case final id?) id: c,
    };
    final miosPorFicha = {
      for (final g in lista)
        if (g.ficha case final id?) id: g,
    };
    final servidor = {for (final f in _delServidor ?? const <Ficha>[]) f.id: f};

    _Hallado deMio(ConductorGuardado g) => _Hallado(
      clave: g.id,
      nombre: g.nombre,
      tipo: g.tipo,
      marca: g.marca,
      color: g.color,
      disponible:
          servidor[g.ficha]?.disponible ??
          (mios.reciente(ahora) ? g.disponible : null),
      mio: g,
      cerca: vistos[g.ficha],
      ficha: servidor[g.ficha] ?? vistos[g.ficha]?.ficha,
    );
    _Hallado deFicha(Ficha f) => switch (miosPorFicha[f.id]) {
      final g? => deMio(g),
      _ => _Hallado(
        clave: f.id,
        nombre: f.nombre,
        tipo: f.tipo,
        marca: f.marca,
        color: f.color,
        // La ficha guardada no dice si está disponible ahora.
        disponible: servidor[f.id]?.disponible,
        cerca: vistos[f.id],
        ficha: f,
      ),
    };

    // Sin repetir a quien está en los dos sitios.
    final guardados = <String, _Hallado>{
      if (numero)
        for (final g in lista)
          if (_esSuTelefono(g)) g.id: deMio(g),
      if (!numero) ...{
        for (final g in buscarPorNombre(_texto, lista, (g) => g.nombre))
          g.id: deMio(g),
        for (final h in [
          for (final c
              in cerca?.buscar(_texto, ahora: ahora) ??
                  const <ConductorCerca>[])
            deFicha(c.ficha!),
        ])
          h.clave: h,
      },
    };
    return (
      [...guardados.values],
      [
        for (final f in servidor.values)
          if (deFicha(f) case final h when !guardados.containsKey(h.clave)) h,
      ],
    );
  }

  /// Entero, como en el servidor. La chapa no está en el teléfono.
  bool _esSuTelefono(ConductorGuardado g) {
    final suyo = telefonoNormal(g.telefono ?? '');
    return suyo.isNotEmpty &&
        !_texto.contains(RegExp(r'\p{L}', unicode: true)) &&
        telefonoNormal(_texto) == suyo;
  }

  Widget _tarjeta(_Hallado h, {required bool primero}) {
    final suyo = h.mio?.telefono;
    final guardado = h.mio == null ? null : Origen.guardado(h.mio!.id);
    final ficha = h.ficha;
    final abierta = ficha != null && _abiertas.contains(ficha.id);
    final queVer = suyo == null ? 'Ver su teléfono y su chapa' : 'Ver su chapa';
    void ver() => setState(() => _abiertas.add(ficha!.id));
    // Lejos y sin estar disponible no se le puede pedir.
    final sePide =
        ficha != null && (h.cerca != null || (h.disponible ?? false));
    return Padding(
      padding: const EdgeInsets.only(bottom: Medidas.sm),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        child: Tarjeta(
          key: Key('hallado-${h.clave}'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DatosConductor(
                key: primero ? const Key('primer-hallado') : null,
                nombre: h.nombre,
                tipo: h.tipo,
                marca: h.marca,
                color: h.color,
                disponible: h.disponible,
                nivel: h.ficha?.nivel,
              ),
              if (h.mio != null) ...[
                const SizedBox(height: Medidas.sm),
                const Nota(
                  texto: 'Está en «Mis conductores».',
                  icono: Icons.bookmark,
                ),
                if (suyo == null) ...[
                  const SizedBox(height: Medidas.s),
                  const Nota(
                    texto: 'No tiene el teléfono visible.',
                    icono: Icons.phone_disabled,
                  ),
                ],
              ],
              if (h.cerca case final c?) ...[
                const SizedBox(height: Medidas.sm),
                Nota(
                  texto: 'Está entre los de cerca, visto ${haceTexto(c.edad)}.',
                  icono: Icons.near_me,
                ),
              ],
              // De uno en uno y con un toque: cada ficha gasta datos y cuenta para el tope por hora.
              if (abierta) ...[
                const SizedBox(height: Medidas.sm),
                NumerosDeFicha(
                  ficha: ficha.id,
                  conTelefono: suyo == null,
                  pedidos: true,
                ),
              ],
              if (sePide) ...[
                const SizedBox(height: Medidas.sm),
                PedirleYMas(
                  nombre: h.nombre,
                  telefono: suyo,
                  origen: guardado,
                  alPedir: () => pedirAConductor(context, ref, ficha),
                  otros: [
                    if (h.cerca != null)
                      BotonRedondo(
                        key: const Key('ver-en-mapa'),
                        icono: Icons.map,
                        descripcion: 'Ver en el mapa',
                        alPulsar: () => _enElMapa(ficha),
                      ),
                    if (!abierta)
                      BotonRedondo(
                        key: const Key('ver-numeros'),
                        icono: Icons.badge,
                        descripcion: queVer,
                        alPulsar: ver,
                      ),
                  ],
                ),
              ] else ...[
                if (ficha != null && !abierta) ...[
                  const SizedBox(height: Medidas.xs),
                  EnlaceAccion(
                    key: const Key('ver-numeros'),
                    texto: queVer,
                    icono: Icons.badge,
                    alPulsar: ver,
                  ),
                ],
                if (suyo != null) ...[
                  const SizedBox(height: Medidas.sm),
                  Contacto(telefono: suyo, principal: false, origen: guardado),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Un conductor encontrado, con lo que se sabe de él por los tres lados.
class _Hallado {
  const new({
    required this.clave,
    required this.nombre,
    this.tipo,
    this.marca,
    this.color,
    this.disponible,
    this.mio,
    this.cerca,
    this.ficha,
  });

  /// El id de lo guardado si está en «Mis conductores»; si no, el de su ficha.
  final String clave;
  final String nombre;
  final TipoTransporte? tipo;
  final String? marca;
  final String? color;

  /// null = no se sabe.
  final bool? disponible;
  final ConductorGuardado? mio;
  final ConductorCerca? cerca;

  /// Para abrir su tarjeta; null si no la tiene activa o no se ha traído.
  final Ficha? ficha;
}

class _Titulo extends StatelessWidget {
  const new(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Medidas.s),
    child: Semantics(
      header: true,
      liveRegion: true,
      child: EtiquetaGrupo(texto),
    ),
  );
}

/// Lo mismo si no existe que si no activó su ficha o lo oculta: no se puede averiguar de quién es un número.
class _NoAparece extends ConsumerWidget {
  const new({required this.texto, required this.numero});

  final String texto;
  final bool numero;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    key: const Key('no-aparece'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: Medidas.s),
      Semantics(
        liveRegion: true,
        header: true,
        child: Text(
          'No sale nadie con «$texto»',
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ),
      const SizedBox(height: Medidas.s),
      Text(
        '${numero ? 'Revisa que esté entero y bien escrito.' : 'Prueba a escribirlo de otra forma o con el apellido.'} '
        'Puede que ese conductor no use la app o no enseñe su ficha${numero ? ' o ese número' : ''}.',
        style: TextStyle(
          fontSize: Letra.cuerpo,
          fontWeight: FontWeight.w500,
          color: Paleta.de(context).tenue,
        ),
      ),
      const SizedBox(height: Medidas.m),
      Boton(
        key: const Key('pedir-a-todos'),
        texto: 'Pedir a todos',
        icono: Icons.hail,
        alPulsar: () => buscarYPedir(context, ref).ignore(),
      ),
    ],
  );
}
