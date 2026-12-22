import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lo último que ofreció el conductor, guardado en el teléfono: la moneda casi nunca cambia y el precio es un buen
/// punto de partida.
class MemoriaOferta {
  const new();

  static const _moneda = 'oferta_moneda';
  static const _precio = 'oferta_precio';

  Future<({String moneda, double? precio})> leer() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      moneda: prefs.getString(_moneda) ?? 'CUP',
      precio: prefs.getDouble(_precio),
    );
  }

  Future<void> guardar(String moneda, double precio) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_moneda, moneda);
    await prefs.setDouble(_precio, precio);
  }
}

final memoriaOfertaProvider = Provider<MemoriaOferta>(
  (ref) => const MemoriaOferta(),
);
