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
  Future<Auxilio> pedir(PedidoAuxilio p) async => (await _ficha(
    'pedir_auxilio',
    {
      'p_id': p.id,
      'p_tipo': p.tipo,
      'p_nota': p.nota,
      'p_pago': p.pago,
      'p_lat': p.punto.latitude,
      'p_lon': p.punto.longitude,
    },
  ))!;

  @override
  Future<Auxilio?> actual([String? id]) =>
      _ficha('auxilio_actual', {'p_id': ?id});

  @override
  Future<Auxilio> voy(String id, {bool llegue = false}) async =>
      (await _ficha('voy', {'p_id': id, if (llegue) 'p_llegue': true}))!;

  @override
  Future<void> dejar(String id) =>
      _sinRespuesta('dejar_auxilio', {'p_id': id});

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

  @override
  Future<AuxilioDicho?> enviarPosicion(LatLng punto) async {
    if (_supabase.auth.currentUser == null) return null;
    return leerDicho(
      await _supabase.rpc<dynamic>(
        'enviar_posicion',
        params: {
          'p_lat': punto.latitude,
          'p_lon': punto.longitude,
          'p_auxilio': true,
        },
      ),
    );
  }
}
