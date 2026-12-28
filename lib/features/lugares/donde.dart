/// Dónde está un sitio y cómo se escribe, igual en toda la app. Sin Flutter.
library;

import 'package:soliciviajemoto/features/lugares/texto_lugares.dart';

/// El grupo de un resultado de búsqueda, respecto a donde está quien busca.
enum GrupoLugar {
  tuMunicipio,

  /// De otro municipio, pero a pocos kilómetros: va con los del tuyo.
  muyCerca,
  tuProvincia,
  resto,

  /// Se parecen bastante menos que otros: van al final, aunque estén cerca.
  parecidos,
}

/// Un resultado que no es un sitio sino un municipio o una provincia entera.
enum ClaseAmbito { municipio, provincia }

/// Lo que se sabe de dónde está un punto, sin internet.
class Donde {
  const new({
    this.calle,
    this.barrio,
    this.ciudad,
    this.municipio,
    this.provincia,
  });

  /// La calle con nombre más próxima; null si no se sabe o el sitio ya es una calle.
  final String? calle;
  final String? barrio;
  final String? ciudad;
  final String? municipio;
  final String? provincia;

  /// Del barrio a la provincia, sin repetir: «Santiago de Cuba» una vez y no tres. Lo que ya diga [ya] tampoco sale.
  List<String> partes({String? ya}) {
    String clave(String texto) => comoSuena(texto).join(' ');
    final dichas = {
      if (ya != null)
        for (final trozo in ya.split(',')) clave(trozo),
    };
    // El barrio suele ir dentro del nombre, entre paréntesis.
    final barrioDicho = ya != null && barrio != null && yaNombra(ya, barrio!);
    return [
      for (final p in [if (!barrioDicho) barrio, ciudad, municipio, provincia])
        if (p != null && dichas.add(clave(p))) p,
    ];
  }

  String texto({String? ya}) => partes(ya: ya).join(', ');
}
