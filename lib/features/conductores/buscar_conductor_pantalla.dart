import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/cerca/buscar_guardados.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/cerca/cerca_control.dart';
import 'package:soliciviajemoto/features/cerca/conductor_elegido.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/numeros_ficha.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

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
    unawaited(ref.read(misConductoresProvider.notifier).abrir());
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
  void _abrir(Ficha ficha) {
    ref.read(conductorElegidoProvider.notifier).abrir(ficha);
    context.go(Rutas.inicio);
  }

  @override
  Widget build(BuildContext context) {
    const cabecera = Cabecera(titulo: 'Buscar conductor');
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
          const SizedBox(height: Medidas.sm),
          Boton(
            key: const Key('boton-buscar'),
            texto: 'Buscar',
            icono: Icons.search,
            cargando: _buscando,
            alPulsar: _larga || _clase == ClaseBusqueda.corta ? null : _buscar,
          ),
        ],
      ),
    );
    final abajo = Padding(
      padding: const EdgeInsets.fromLTRB(Medidas.m, 0, Medidas.m, Medidas.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _cuerpo(),
      ),
    );
    Widget desplazable(List<Widget> hijos) => SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: hijos,
      ),
    );
    // El campo y el botón se desplazan con lo encontrado: fijos, con el teclado abierto no dejarían verlo.
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
            child: PantallaConPie.esBaja(context)
                ? desplazable([cabecera, arriba, abajo])
                : Column(
                    children: [
                      cabecera,
                      Expanded(child: desplazable([arriba, abajo])),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  List<Widget> _cuerpo() {
    if (_texto.isEmpty) {
      return const [
        Nota(
          texto: 'Por nombre se busca en tu ciudad; por teléfono o por chapa, en todas. Los números, escríbelos enteros.',
          icono: Icons.info,
        ),
        SizedBox(height: Medidas.s),
        Nota(
          texto: 'Solo aparecen los que activaron su ficha pública, y por lo que enseñan en ella. Si uno oculta su teléfono o su chapa, por ahí no aparece.',
          icono: Icons.badge,
        ),
      ];
    }
    if (_larga || _clase == ClaseBusqueda.corta) {
      return [
        Nota(
          key: const Key('aviso-letras'),
          texto: _larga
              ? 'Escribe como mucho $_maximoLetras letras.'
              : 'Escribe al menos ${ClaseBusqueda.minimo} letras o números.',
          icono: Icons.info,
        ),
      ];
    }
    final numero = _clase == ClaseBusqueda.numero;
    final (guardados, encontrados) = _hallados(numero: numero);
    final preguntado = _delServidor != null;
    return [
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
      if (guardados.isNotEmpty) ...[
        const _Titulo('En tu teléfono'),
        for (final h in guardados) _tarjeta(h),
      ],
      if (encontrados.isNotEmpty) ...[
        const _Titulo('Encontrados'),
        for (final h in encontrados) _tarjeta(h),
        if (_delServidor!.length >= _maximoFichas)
          const Nota(
            texto:
                'Salen los $_maximoFichas más parecidos. Añade el apellido para ver otros.',
            icono: Icons.info,
          ),
      ] else if (preguntado)
        guardados.isEmpty
            ? _NoAparece(numero: numero)
            : Semantics(
                liveRegion: true,
                child: const Nota(
                  key: Key('nadie-mas'),
                  texto: 'No aparece nadie más.',
                  icono: Icons.search_off,
                ),
              )
      else if (!numero && _fallo == null && !_buscando)
        Nota(
          key: const Key('toca-buscar'),
          texto: guardados.isEmpty
              ? 'No está entre los de tu teléfono. Toca «Buscar» para mirar en toda tu ciudad.'
              : '¿No es ninguno? Toca «Buscar» para mirar en toda tu ciudad.',
          icono: Icons.info,
        ),
    ];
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
    error: true,
  );

  /// Los del teléfono y, aparte, los que añade el servidor. Nadie sale dos veces, y de cada uno se junta lo que se sabe.
  (List<_Hallado>, List<_Hallado>) _hallados({required bool numero}) {
    final ahora = ref.read(relojProvider)();
    final mios = ref.watch(misConductoresProvider);
    final cerca = ref.watch(cercaProvider).value?.guardado;
    final lista = mios.lista ?? const <ConductorGuardado>[];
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

  Widget _tarjeta(_Hallado h) => Padding(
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
              nombre: h.nombre,
              tipo: h.tipo,
              marca: h.marca,
              color: h.color,
              disponible: h.disponible,
            ),
            if (h.mio case final g?) ...[
              const SizedBox(height: Medidas.sm),
              const Nota(
                texto: 'Está en «Mis conductores».',
                icono: Icons.bookmark,
              ),
              const SizedBox(height: Medidas.sm),
              if (g.telefono case final telefono?)
                Contacto(telefono: telefono, principal: false)
              else
                const Nota(
                  texto: 'No tiene el teléfono visible.',
                  icono: Icons.phone_disabled,
                ),
            ],
            if (h.cerca case final c?) ...[
              const SizedBox(height: Medidas.sm),
              Nota(
                texto: 'Está entre los de cerca, visto ${haceTexto(c.edad)}.',
                icono: Icons.near_me,
              ),
            ],
            // De uno en uno y con un toque: cada ficha gasta datos y cuenta para el tope por hora.
            if (h.ficha case final ficha?) ...[
              const SizedBox(height: Medidas.sm),
              if (_abiertas.contains(ficha.id))
                NumerosDeFicha(
                  ficha: ficha.id,
                  conTelefono: h.mio?.telefono == null,
                  pedidos: true,
                )
              else
                EnlaceAccion(
                  key: const Key('ver-numeros'),
                  texto: h.mio?.telefono == null
                      ? 'Ver su teléfono y su chapa'
                      : 'Ver su chapa',
                  icono: Icons.badge,
                  alPulsar: () => setState(() => _abiertas.add(ficha.id)),
                ),
            ],
            // Lejos y sin estar disponible no se le puede pedir.
            if (h.ficha case final ficha?
                when h.cerca != null || (h.disponible ?? false)) ...[
              const SizedBox(height: Medidas.sm),
              Boton(
                key: const Key('ver-en-mapa'),
                texto: h.cerca != null ? 'Ver en el mapa' : 'Pedirle un viaje',
                tipo: TipoBoton.tonal,
                icono: h.cerca != null ? Icons.map : Icons.hail,
                alto: Medidas.altoToque,
                alPulsar: () => _abrir(ficha),
              ),
            ],
          ],
        ),
      ),
    ),
  );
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
class _NoAparece extends StatelessWidget {
  const new({required this.numero});

  final bool numero;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      key: const Key('no-aparece'),
      padding: const EdgeInsets.symmetric(vertical: Medidas.l),
      child: Column(
        children: [
          const IconoCirculo(
            icono: Icons.search_off,
            tono: Tono.neutro,
            grande: true,
          ),
          const SizedBox(height: Medidas.m),
          Text(
            'No aparece',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: Medidas.s),
          Text(
            '${numero ? 'Revisa que el número esté entero y bien escrito.' : 'Prueba con otra forma de escribirlo o con el apellido.'} '
            'También puede ser que no use la app, que no haya activado su ficha${numero ? ' o que oculte ese número' : ''}.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: Letra.cuerpo,
              color: Paleta.de(context).tenue,
            ),
          ),
        ],
      ),
    ),
  );
}
