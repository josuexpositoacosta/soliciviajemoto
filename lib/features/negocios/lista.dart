/// «Mi lista»: lo marcado de un solo negocio, para preguntar por todo de una vez. No es una compra: vive en el teléfono
/// hasta que se manda, se vacía o pasan 24 h.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart' show precioTexto;
import 'package:soliciviajemoto/features/perfil/perfil.dart';

typedef Linea = ({Articulo articulo, int cantidad});

typedef MiLista = ({Negocio? negocio, List<Linea> lineas});

const MiLista listaVacia = (negocio: null, lineas: []);

/// El mismo artículo aunque se vuelva a traer.
String claveArticulo(Articulo a) => a.id ?? a.nombre;

/// Se suma solo si todo tiene precio fijo y vigente.
int? totalDe(List<Linea> lineas, DateTime ahora, int dias) {
  var total = 0;
  for (final (:articulo, :cantidad) in lineas) {
    final precio = articulo.desde || articulo.acordar
        ? null
        : articulo.precioAl(ahora, dias);
    if (precio == null) return null;
    total += precio * cantidad;
  }
  return lineas.isEmpty ? null : total;
}

String _linea(Linea l) {
  final unidad = l.articulo.unidad;
  return '${l.cantidad} × ${l.articulo.nombre}${unidad == null ? '' : ' ($unidad)'}';
}

/// El mensaje de WhatsApp o SMS, ya escrito.
String mensajeLista(List<Linea> lineas, {int? total}) => [
  'Hola, le escribo por SoliciViajeMoto. Quiero preguntar por:',
  for (final l in lineas) '- ${_linea(l)}',
  if (total != null) 'Total aproximado: ${precioTexto(total.toDouble())} CUP.',
  '¿Tiene? ¿Cuánto sería?',
].join('\n');

/// La nota del domicilio: solo productos que hay. Si no caben en [max] letras, los que quepan y cuántos faltan.
/// null: no hay nada que llevar.
({String nota, bool cabe})? notaDomicilio(
  List<Linea> lineas, {
  int max = Borrador.maxNota,
}) {
  final cosas = [
    for (final l in lineas)
      if (!l.articulo.servicio && l.articulo.hay)
        '${l.cantidad} × ${l.articulo.nombre}',
  ];
  if (cosas.isEmpty) return null;
  String con(int n) =>
      'Recoger: ${cosas.take(n).join(', ')}${n < cosas.length ? ' y ${cosas.length - n} más' : ''}';
  var n = cosas.length;
  while (n > 0 && con(n).runes.length > max) {
    n--;
  }
  return (nota: con(n), cabe: n == cosas.length);
}

class MiListaControl extends Notifier<MiLista> {
  static const dura = Duration(hours: 24);
  static const maxCantidad = 99;

  /// Cuándo se tocó por última vez: desde ahí cuentan las 24 h.
  int _en = 0;

  @override
  MiLista build() {
    ref.watch(usuarioConPerfilProvider);
    return listaVacia;
  }

  /// Lo guardado en el teléfono; lo de hace más de un día no vuelve.
  Future<void> cargar() async {
    final usuario = ref.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    final d = await ref
        .read(copiaLocalProvider)
        .leer(usuario, ParteCopia.negociosLista);
    if (!ref.mounted) return;
    final desde = ref
        .read(relojProvider)()
        .subtract(dura)
        .millisecondsSinceEpoch;
    if (d case {
      'en': final int en,
      'negocio': final Map<String, dynamic> negocio,
      'lineas': final List<dynamic> lineas,
    } when en >= desde) {
      _en = en;
      state = (
        negocio: Negocio.leer(negocio),
        lineas: [
          for (final l in lineas)
            if (l case {'cantidad': final int cantidad})
              if (Articulo.leer(l['articulo']) case final a?)
                (articulo: a, cantidad: cantidad),
        ],
      );
    } else {
      state = listaVacia;
    }
  }

  int cantidadDe(Articulo a) =>
      state.lineas
          .where((l) => claveArticulo(l.articulo) == claveArticulo(a))
          .firstOrNull
          ?.cantidad ??
      0;

  /// Pone o cambia la cantidad de [a]; con 0 se quita. Si la lista era de otro negocio, se empieza de nuevo: eso se
  /// pregunta antes. false si ya no caben más.
  bool poner(Negocio n, Articulo a, int cantidad, {required int tope}) {
    final lineas = state.negocio?.id == n.id ? [...state.lineas] : <Linea>[];
    final i = lineas.indexWhere(
      (l) => claveArticulo(l.articulo) == claveArticulo(a),
    );
    final linea = (articulo: a, cantidad: cantidad.clamp(0, maxCantidad));
    if (cantidad <= 0) {
      if (i >= 0) lineas.removeAt(i);
    } else if (i >= 0) {
      lineas[i] = linea;
    } else {
      if (lineas.length >= tope) return false;
      lineas.add(linea);
    }
    restaurar((negocio: lineas.isEmpty ? null : n, lineas: lineas));
    return true;
  }

  void vaciar() => restaurar(listaVacia);

  /// Deja la lista así y la guarda: vale para «Deshacer».
  void restaurar(MiLista lista) {
    _en = ref.read(relojProvider)().millisecondsSinceEpoch;
    _guardar(lista);
  }

  void _guardar(MiLista lista) {
    state = lista;
    final usuario = ref.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    final n = lista.negocio;
    unawaited(
      ref.read(copiaLocalProvider).guardar(usuario, ParteCopia.negociosLista, {
        if (n != null) ...{
          'en': _en,
          'negocio': {
            'id': n.id,
            'nombre': n.nombre,
            'lat': n.punto.latitude,
            'lon': n.punto.longitude,
            'telefono': ?n.telefono,
            'whatsapp': ?n.whatsapp,
            'direccion': ?n.direccion,
            'domicilios': n.domicilios,
          },
          'lineas': [
            for (final l in lista.lineas)
              {'cantidad': l.cantidad, 'articulo': l.articulo.aMapa()},
          ],
        },
      }),
    );
  }

  /// Lo recién traído pone al día precios y «Hay» de lo marcado.
  void ponerAlDia(Negocio n, List<Articulo> frescos) {
    if (state.negocio?.id != n.id) return;
    final por = {for (final a in frescos) claveArticulo(a): a};
    _guardar((
      negocio: n,
      lineas: [
        for (final l in state.lineas)
          (
            articulo: por[claveArticulo(l.articulo)] ?? l.articulo,
            cantidad: l.cantidad,
          ),
      ],
    ));
  }
}

final miListaProvider = NotifierProvider<MiListaControl, MiLista>(
  MiListaControl.new,
);
