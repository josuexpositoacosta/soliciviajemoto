import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// La llamada `abrir_app`: registra el arranque y devuelve perfil, licencia y pedido en curso.
Apertura aperturaSupabase(SupabaseClient supabase) => Apertura(
  pedir: () async {
    try {
      final r = await supabase
          .rpc<dynamic>('abrir_app', params: await SupabaseUso.telefono())
          .timeout(SupabaseUso.espera);
      // Sin perfil (la primera entrada falló a medias) no hay nada que juntar.
      return r is Map<String, dynamic> && r['perfil'] != null ? r : null;
    } on PostgrestException {
      // El servidor aún no tiene la función, o no pudo: cada parte se pide por separado, como antes.
      return null;
    }
  },
);
