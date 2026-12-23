/// Buscar entre lo que ya está en el teléfono, sin red: conductores cerca y «Mis conductores».
library;

import 'package:soliciviajemoto/features/lugares/texto_lugares.dart';

/// Qué se está buscando, con las reglas de `buscar_conductor` en el servidor.
enum ClaseBusqueda {
  /// Menos de tres letras: todavía no se busca.
  corta,
  nombre,

  /// Con alguna cifra: un teléfono o una chapa. Valen enteros, y solo los sabe el servidor.
  numero;

  factory de(String texto) {
    final t = texto.trim();
    if (t.runes.length < minimo) return corta;
    return t.contains(RegExp('[0-9]')) ? numero : nombre;
  }

  static const minimo = 3;
}

/// Solo cifras y sin el 53 de Cuba: «+53 5 123 4567» y «51234567» son el mismo.
String telefonoNormal(String texto) => texto
    .replaceAll(RegExp('[^0-9]'), '')
    .replaceFirstMapped(RegExp(r'^(?:00)?53(\d{8})$'), (m) => m[1]!);

/// Cuánto se aparta [nombre] de lo escrito: 0 es igual, null que no se parece. Cada palabra de [texto] tiene que salir en
/// el nombre, en cualquier orden, y vale su principio; se perdona alguna letra según lo larga que sea.
int? parecidoNombre(String texto, String nombre) {
  final buscadas = comoSuena(texto);
  final suyas = comoSuena(nombre);
  if (buscadas.isEmpty) return null;
  var total = 0;
  for (final b in buscadas) {
    int? mejor;
    for (final s in suyas) {
      final v = _palabra(b, s);
      if (v != null && (mejor == null || v < mejor)) mejor = v;
    }
    if (mejor == null) return null;
    total += mejor;
  }
  return total;
}

int? _palabra(String buscada, String suya) {
  if (buscada == suya) return 0;
  if (suya.startsWith(buscada)) return 1;
  final tope = buscada.length < 4
      ? 0
      : buscada.length < 8
      ? 1
      : 2;
  final d = diferencias(buscada, suya, tope, principio: true);
  return d > tope ? null : 1 + d;
}

/// Los de [donde] cuyo nombre se parece a [texto], primero los que más. A igual parecido se quedan como venían.
List<T> buscarPorNombre<T>(
  String texto,
  Iterable<T> donde,
  String Function(T) nombre,
) {
  if (ClaseBusqueda.de(texto) != ClaseBusqueda.nombre) return const [];
  final hallados =
      [
        for (final (i, x) in donde.indexed)
          if (parecidoNombre(texto, nombre(x)) case final puntos?)
            (puntos: puntos, orden: i, valor: x),
      ]..sort(
        (a, b) =>
            a.puntos != b.puntos ? a.puntos - b.puntos : a.orden - b.orden,
      );
  return [for (final h in hallados) h.valor];
}
