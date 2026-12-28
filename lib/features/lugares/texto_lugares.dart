/// De lo que se escribe a cómo suena en Cuba, para encontrar un nombre aunque tenga faltas.
library;

const _sinTilde = {
  'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a', 'å': 'a', //
  'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e', //
  'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i', //
  'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o', //
  'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u', //
  'ñ': 'n', 'ç': 's', 'º': '', 'ª': '', '̃': '', '́': '', '̈': '',
};

final Map<int, int> _simple = {
  for (final MapEntry(:key, :value) in _sinTilde.entries)
    key.codeUnitAt(0): value.isEmpty ? 0 : value.codeUnitAt(0),
};

/// Abreviaturas y números de orden: se escriben de muchas maneras.
const _igualA = {
  'ave': 'avenida',
  'av': 'avenida',
  'avda': 'avenida',
  'rpto': 'reparto',
  'rep': 'reparto',
  'hosp': 'hospital',
  'hptal': 'hospital',
  'policl': 'policlinico',
  'carr': 'carretera',
  'ctra': 'carretera',
  'dr': 'doctor',
  'dra': 'doctora',
  'gral': 'general',
  'sta': 'santa',
  'sto': 'santo',
  'stgo': 'santiago',
  'primera': '1',
  'primero': '1',
  'segunda': '2',
  'segundo': '2',
  'tercera': '3',
  'tercero': '3',
  'cuarta': '4',
  'quinta': '5',
  'sexta': '6',
  'septima': '7',
  'octava': '8',
  'novena': '9',
  'decima': '10',
};

/// Cómo llama la gente a algunos municipios y provincias, además de su nombre oficial.
const otrosNombres = {
  'Santiago': 'Santiago de Cuba',
  'Habana': 'La Habana',
  'Habana Vieja': 'La Habana Vieja',
  '10 de Octubre': 'Diez de Octubre',
  'Pinar': 'Pinar del Río',
  'Isla de Pinos': 'Isla de la Juventud',
  'Songo': 'Songo - La Maya',
  'La Maya': 'Songo - La Maya',
};

final _orden = RegExp(
  r'^(\d+)(?:ra|ro|er|era|da|do|ta|to|ma|mo|va|vo|na|no|a|o)$',
);

bool _esLetra(int c) => c >= 97 && c <= 122;
bool _esCifra(int c) => c >= 48 && c <= 57;

/// [texto] ya nombra a [lugar], con sus palabras enteras y seguidas: «Parque Martí (Sueño)» nombra «Sueño».
bool yaNombra(String texto, String lugar) =>
    ' ${comoSuena(texto).join(' ')} '.contains(' ${comoSuena(lugar).join(' ')} ');

/// Las palabras de [texto] tal como suenan: «Ospital provinsial» y «Hospital Provincial» dan lo mismo.
List<String> comoSuena(String texto) {
  final salida = <String>[];
  final palabra = <int>[];
  void cierra() {
    if (palabra.isEmpty) return;
    var p = String.fromCharCodes(palabra);
    palabra.clear();
    p = _igualA[p] ?? p;
    if (_esCifra(p.codeUnitAt(0))) {
      salida.add(_orden.firstMatch(p)?[1] ?? p);
      return;
    }
    final s = _suena(p);
    // Una letra suelta es el nombre de una calle: la C no es la K.
    salida.add(s.length < 2 ? p : s);
  }

  for (var c in texto.toLowerCase().codeUnits) {
    if (c > 127) {
      c = _simple[c] ?? 32;
      if (c == 0) continue;
    }
    if (_esLetra(c) || _esCifra(c)) {
      palabra.add(c);
    } else if (c != 39 && c != 46) {
      // El apóstrofo y el punto no separan: «P.N.R.».
      cierra();
    }
  }
  cierra();
  return salida;
}

const _a = 97, _b = 98, _c = 99, _e = 101, _f = 102, _g = 103, _h = 104;
const _i = 105, _j = 106, _k = 107, _l = 108, _m = 109, _n = 110, _p = 112;
const _q = 113, _s = 115, _u = 117, _v = 118, _w = 119, _x = 120, _y = 121;
const _z = 122;

/// b/v, s/c/z/x, ll/y, qu/k, g/j, n/m delante de p y b, h muda y letras dobles. La «ch» queda como «c», que no sale
/// de ninguna otra.
String _suena(String p) {
  final r = <int>[];
  void pon(int c) {
    if (r.isEmpty || r.last != c || _esCifra(c)) r.add(c);
  }

  final n = p.length;
  for (var i = 0; i < n; i++) {
    final c = p.codeUnitAt(i);
    final s = i + 1 < n ? p.codeUnitAt(i + 1) : 0;
    final suave = s == _e || s == _i;
    switch (c) {
      case _c when s == _h:
        r.add(_c);
        i++;
      case _c:
        pon(suave ? _s : _k);
      case _p when s == _h:
        pon(_f);
        i++;
      case _h:
        // «Hue» suena «güe», pero casi siempre se escribe con h o sin nada.
        break;
      case _q:
        pon(_k);
        if (s == _u) i++;
      case _g when suave:
        pon(_j);
      case _g
          when s == _u && i + 2 < n && _claras.contains(p.codeUnitAt(i + 2)):
        pon(_g);
        i++;
      case _l when s == _l:
        pon(_y);
        i++;
      case _y when i == n - 1:
        pon(_i);
      case _v:
        pon(_b);
      case _w:
        pon(_u);
      case _z || _x:
        pon(_s);
      case _n when s == _b || s == _v || s == _p:
        pon(_m);
      default:
        pon(c);
    }
  }
  return String.fromCharCodes(r);
}

const _claras = {_e, _i};

/// Número de una letra o cifra de [comoSuena] para los trigramas: 0 es el hueco de los extremos.
int _signo(int c) => _esCifra(c) ? c - 48 + 27 : c - _a + 1;

/// Cuántos trigramas distintos puede haber.
const int totalTrigramas = 37 * 37 * 37;

/// Los trigramas de una palabra, con dos huecos delante y uno detrás: pesan más el principio y el final.
Set<int> trigramas(String palabra) {
  final r = <int>{};
  var a = 0;
  var b = 0;
  for (var i = 0; i <= palabra.length; i++) {
    final c = i < palabra.length ? _signo(palabra.codeUnitAt(i)) : 0;
    r.add((a * 37 + b) * 37 + c);
    a = b;
    b = c;
  }
  return r;
}

/// Letras que hay que cambiar, quitar, poner o cruzar para pasar de [a] a [b]; más de [tope] da `tope + 1`. Con
/// [principio] basta con que [a] se parezca al principio de [b].
int diferencias(String a, String b, int tope, {bool principio = false}) {
  final n = a.length;
  final m = principio && b.length > n + tope ? n + tope : b.length;
  if (n - m > tope || (!principio && m - n > tope)) return tope + 1;
  var antes2 = List.filled(m + 1, 0);
  var antes = List.generate(m + 1, (j) => j);
  var fila = List.filled(m + 1, 0);
  for (var i = 1; i <= n; i++) {
    fila[0] = i;
    var menor = i;
    final x = a.codeUnitAt(i - 1);
    for (var j = 1; j <= m; j++) {
      final y = b.codeUnitAt(j - 1);
      var v = antes[j - 1] + (x == y ? 0 : 1);
      if (antes[j] + 1 < v) v = antes[j] + 1;
      if (fila[j - 1] + 1 < v) v = fila[j - 1] + 1;
      if (i > 1 &&
          j > 1 &&
          x == b.codeUnitAt(j - 2) &&
          y == a.codeUnitAt(i - 2) &&
          antes2[j - 2] + 1 < v) {
        v = antes2[j - 2] + 1;
      }
      fila[j] = v;
      if (v < menor) menor = v;
    }
    if (menor > tope) return tope + 1;
    (antes2, antes, fila) = (antes, fila, antes2);
  }
  var r = antes[m];
  if (principio) {
    for (final v in antes) {
      if (v < r) r = v;
    }
  }
  return r > tope ? tope + 1 : r;
}
