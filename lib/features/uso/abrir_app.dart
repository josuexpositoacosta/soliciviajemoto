import 'package:package_info_plus/package_info_plus.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// La llamada `abrir_app`: registra el arranque y devuelve perfil, licencia y pedido en curso. Las funciones y las
/// novedades que traiga se guardan aquí mismo, al llegar: no caducan como el resto.
Apertura aperturaSupabase(
  SupabaseClient supabase,
  AlmacenFunciones almacen,
) => Apertura(
  pedir: () async {
    final usuario = supabase.auth.currentUser?.id;
    final tiene = usuario == null
        ? {'p_funciones': '0', 'p_novedad': 0}
        : await almacen.parametros(usuario);
    try {
      final r = await supabase
          .rpc<dynamic>(
            'abrir_app',
            params: {...await SupabaseUso.telefono(), ...tiene},
          )
          .timeout(SupabaseUso.espera);
      if (r is Map<String, dynamic>) await recibirHoraCuba(r['hora_cuba']);
      // Sin perfil (la primera entrada falló a medias) no hay nada que juntar.
      if (r is! Map<String, dynamic> || r['perfil'] == null) return null;
      // Si entretanto salió de la cuenta, no se guarda.
      if (usuario != null && supabase.auth.currentUser?.id == usuario) {
        await almacen.recibir(
          usuario,
          funciones: r['funciones'],
          novedades: r['novedades'],
        );
      }
      return r;
    } on PostgrestException {
      // El servidor aún no tiene la función (o estos datos de más), o no pudo: cada parte se pide por separado, como
      // antes.
      return null;
    }
  },
);

/// Lo mismo que trae `abrir_app`, sin lo demás: para cuando algo se apagó con la app abierta.
PedirFunciones pedirFuncionesSupabase(SupabaseClient supabase) =>
    (tiene) async => supabase
        .rpc<dynamic>(
          'funciones_al_telefono',
          params: {
            'p_version_app': (await PackageInfo.fromPlatform()).version,
            'p_tiene': tiene,
          },
        )
        .timeout(SupabaseUso.espera);
