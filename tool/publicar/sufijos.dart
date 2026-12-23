import 'dart:math';
import 'dart:typed_data';

/// Los sufijos de [s] en orden alfabético, en tiempo lineal (SA-IS). Con 16 MB tarda unos segundos.
///
/// Sigue el algoritmo de AtCoder Library, de dominio público (CC0).
Int32List ordenarSufijos(Uint8List s) => _saIs(s, 255);

Int32List _saIs(List<int> s, int tope) {
  final n = s.length;
  if (n == 0) return Int32List(0);
  if (n == 1) return Int32List(1);
  if (n == 2) {
    return Int32List.fromList(s[0] < s[1] ? [0, 1] : [1, 0]);
  }
  final sa = Int32List(n);
  // 1 si el sufijo va antes que el siguiente.
  final ls = Uint8List(n);
  for (var i = n - 2; i >= 0; i--) {
    ls[i] = s[i] == s[i + 1] ? ls[i + 1] : (s[i] < s[i + 1] ? 1 : 0);
  }
  final sumaL = Int32List(tope + 2);
  final sumaS = Int32List(tope + 2);
  for (var i = 0; i < n; i++) {
    if (ls[i] == 0) {
      sumaS[s[i]]++;
    } else {
      sumaL[s[i] + 1]++;
    }
  }
  for (var i = 0; i <= tope; i++) {
    sumaS[i] += sumaL[i];
    if (i < tope) sumaL[i + 1] += sumaS[i];
  }

  void inducir(Int32List lms) {
    sa.fillRange(0, n, -1);
    final buf = Int32List.fromList(sumaS);
    for (final d in lms) {
      if (d == n) continue;
      sa[buf[s[d]]++] = d;
    }
    buf.setAll(0, sumaL);
    sa[buf[s[n - 1]]++] = n - 1;
    for (var i = 0; i < n; i++) {
      final v = sa[i];
      if (v >= 1 && ls[v - 1] == 0) sa[buf[s[v - 1]]++] = v - 1;
    }
    buf.setAll(0, sumaL);
    for (var i = n - 1; i >= 0; i--) {
      final v = sa[i];
      if (v >= 1 && ls[v - 1] == 1) sa[--buf[s[v - 1] + 1]] = v - 1;
    }
  }

  final mapaLms = Int32List(n + 1)..fillRange(0, n + 1, -1);
  var m = 0;
  for (var i = 1; i < n; i++) {
    if (ls[i - 1] == 0 && ls[i] == 1) mapaLms[i] = m++;
  }
  final lms = Int32List(m);
  for (var i = 1, j = 0; i < n; i++) {
    if (ls[i - 1] == 0 && ls[i] == 1) lms[j++] = i;
  }
  inducir(lms);
  if (m == 0) return sa;

  final ordenados = Int32List(m);
  var k = 0;
  for (final v in sa) {
    if (mapaLms[v] != -1) ordenados[k++] = v;
  }
  final recortado = Int32List(m);
  var arriba = 0;
  recortado[mapaLms[ordenados[0]]] = 0;
  for (var i = 1; i < m; i++) {
    var l = ordenados[i - 1];
    var r = ordenados[i];
    final finL = mapaLms[l] + 1 < m ? lms[mapaLms[l] + 1] : n;
    final finR = mapaLms[r] + 1 < m ? lms[mapaLms[r] + 1] : n;
    var iguales = finL - l == finR - r;
    if (iguales) {
      while (l < finL) {
        if (s[l] != s[r]) break;
        l++;
        r++;
      }
      if (l == n || s[l] != s[r]) iguales = false;
    }
    if (!iguales) arriba++;
    recortado[mapaLms[ordenados[i]]] = arriba;
  }
  final saRecortado = _saIs(recortado, arriba);
  for (var i = 0; i < m; i++) {
    ordenados[i] = lms[saRecortado[i]];
  }
  inducir(ordenados);
  return sa;
}

/// Dónde está en [viejo] el trozo más largo igual a lo que empieza en `nuevo[desde]`.
({int pos, int largo}) buscarSufijo(
  Int32List sa,
  Uint8List viejo,
  Uint8List nuevo,
  int desde,
) {
  int comunes(int a) {
    final tope = min(viejo.length - a, nuevo.length - desde);
    var i = 0;
    while (i < tope && viejo[a + i] == nuevo[desde + i]) {
      i++;
    }
    return i;
  }

  var bajo = 0;
  var alto = sa.length - 1;
  while (alto - bajo > 1) {
    final medio = (bajo + alto) >> 1;
    final a = sa[medio];
    final i = comunes(a);
    final menor =
        a + i == viejo.length ||
        desde + i < nuevo.length && viejo[a + i] < nuevo[desde + i];
    if (menor) {
      bajo = medio;
    } else {
      alto = medio;
    }
  }
  final x = comunes(sa[bajo]);
  final y = comunes(sa[alto]);
  return x > y ? (pos: sa[bajo], largo: x) : (pos: sa[alto], largo: y);
}
