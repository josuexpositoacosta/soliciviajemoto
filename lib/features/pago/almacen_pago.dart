import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';

/// Dónde vive el diario del pago: una clave por ficha, con su cuenta en el nombre. Así una rota no estropea a las demás y
/// siempre se sabe de quién es. `CopiaLocal.borrar` (al salir) no la toca.
///
/// Aquí se dice si se escribió: quien llama no puede darlo por hecho. Nada de esto lanza.
class AlmacenPago {
  const new();

  /// Más que esto no se espera al teléfono: pagar no se impide.
  static const plazo = Duration(seconds: 3);

  static String _prefijo(String usuario) => 'diario_pago.$usuario.';

  static Future<T> _con<T>(
    Future<T> Function(SharedPreferences prefs) hacer,
    T siFalla,
  ) async {
    try {
      return await SharedPreferences.getInstance().then(hacer).timeout(plazo);
    } on Object {
      return siFalla;
    }
  }

  /// Las de [usuario], de la más vieja a la más nueva. Las que no se entienden salen como «no sé», y lo escrito se queda como
  /// está hasta que conteste.
  Future<List<FichaPago>> leer(String usuario) => _con((prefs) async {
    final prefijo = _prefijo(usuario);
    return [
      for (final clave in prefs.getKeys())
        if (clave.startsWith(prefijo))
          FichaPago.leer(clave.substring(prefijo.length), prefs.get(clave)),
    ]..sort((a, b) => a.orden.compareTo(b.orden));
  }, const []);

  /// true solo si Android dice que quedó escrito.
  Future<bool> escribir(String usuario, FichaPago f) => _con(
    (prefs) => prefs.setString('${_prefijo(usuario)}${f.id}', f.aTexto()),
    false,
  );

  Future<bool> quitar(String usuario, String id) =>
      _con((prefs) => prefs.remove('${_prefijo(usuario)}$id'), false);

  /// Lo que guardó la versión anterior, si es de [usuario]. Primero se pasa a su sitio y después, solo si se escribió, se
  /// quita de donde estaba: cortado a mitad, la próxima vez sale la misma ficha.
  Future<PagoViejo?> pasarViejo(String usuario, CopiaLocal copia) =>
      _con((prefs) async {
        final texto = prefs.get(CopiaLocal.clavePagoViejo);
        if (texto == null) return null;
        final viejo = pagoViejo(texto is String ? texto : '', usuario);
        if (viejo == null) return null;
        final ficha = viejo.ficha;
        final datos = viejo.datos;
        if (ficha != null) {
          // Si ya se pasó y solo faltó quitar lo viejo, lo que se haya hecho después no se pisa.
          final clave = '${_prefijo(usuario)}${ficha.id}';
          if (!prefs.containsKey(clave) &&
              !await prefs.setString(clave, ficha.aTexto())) {
            return viejo;
          }
        }
        if (datos != null) {
          await copia.guardar(usuario, ParteCopia.pagoVisto, datos);
        }
        await prefs.remove(CopiaLocal.clavePagoViejo);
        return viejo;
      }, null);

  /// Al borrar la cuenta, no al salir de ella. false: quedó algo sin borrar.
  Future<bool> borrarCuenta(String usuario) => _con((prefs) async {
    var todo = true;
    for (final clave in {...prefs.getKeys()}) {
      if (clave.startsWith(_prefijo(usuario))) {
        todo = await prefs.remove(clave) && todo;
      }
    }
    final viejo = prefs.get(CopiaLocal.clavePagoViejo);
    if (viejo != null &&
        pagoViejo(viejo is String ? viejo : '', usuario) != null) {
      todo = await prefs.remove(CopiaLocal.clavePagoViejo) && todo;
    }
    return todo;
  }, false);
}

final almacenPagoProvider = Provider<AlmacenPago>((ref) => const AlmacenPago());
