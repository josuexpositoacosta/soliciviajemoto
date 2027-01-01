import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseAuxilio implements AuxilioRepositorio {
  new(this._supabase);

  final SupabaseClient _supabase;

  Future<Auxilio?> _ficha(String funcion, Map<String, dynamic> datos) =>
      conFallo(() async {
        final f = await _supabase.rpc<Map<String, dynamic>?>(
          funcion,
          params: datos,
        );
        return f == null ? null : Auxilio.desde(f, ahora: ahoraDeVerdad());
      });

  Future<void> _sinRespuesta(String funcion, Map<String, dynamic> datos) =>
      conFallo(() => _supabase.rpc<void>(funcion, params: datos));

  @override
  Future<Auxilio> pedir(PedidoAuxilio p) async =>
      (await _ficha('pedir_auxilio', {
        'p_id': p.id,
        'p_tipo': p.tipo,
        'p_nota': p.nota,
        'p_pago': p.pago,
        'p_lat': p.punto.latitude,
        'p_lon': p.punto.longitude,
      }))!;

  @override
  Future<Auxilio?> actual([String? id]) =>
      _ficha('auxilio_actual', {'p_id': ?id});

  @override
  Future<Auxilio> voy(String id, {bool llegue = false}) async =>
      (await _ficha('voy', {'p_id': id, if (llegue) 'p_llegue': true}))!;

  @override
  Future<void> dejar(String id) => _sinRespuesta('dejar_auxilio', {'p_id': id});

  @override
  Future<void> cerrar(String id, {String? gracias, bool cancelar = false}) =>
      _sinRespuesta('cerrar_auxilio', {
        'p_id': id,
        'p_gracias': ?gracias,
        if (cancelar) 'p_cancelar': true,
      });

  @override
  Future<void> quieroAyudar({required bool si}) =>
      _sinRespuesta('quiero_ayudar', {'p_si': si});

  /// El servidor aún no sabe mirar los viajes: en lo que dure la app no se le pregunta más.
  bool _sinViajes = false;

  @override
  Future<RespuestaPosicion> enviarPosicion(
    LatLng punto, {
    required bool ayuda,
    List<String> viajes = const [],
  }) async {
    if (_supabase.auth.currentUser == null) {
      return (auxilio: null, cerrados: const <String>[]);
    }
    final conViajes = viajes.isNotEmpty && !_sinViajes;
    try {
      return leerPosicion(
        await _supabase.rpc<dynamic>(
          'enviar_posicion',
          params: {
            'p_lat': punto.latitude,
            'p_lon': punto.longitude,
            // La que mira los viajes pide las dos cosas.
            if (ayuda || conViajes) 'p_auxilio': ayuda,
            if (conViajes) 'p_viajes': viajes,
          },
        ),
      );
    } on PostgrestException catch (e) {
      if (!conViajes || e.code != 'PGRST202') rethrow;
      _sinViajes = true;
      return await enviarPosicion(punto, ayuda: ayuda);
    }
  }
}
