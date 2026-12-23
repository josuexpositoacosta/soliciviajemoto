import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:soliciviajemoto/app.dart';
import 'package:soliciviajemoto/core/config/supabase_config.dart';
import 'package:soliciviajemoto/core/red/cliente_http.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/conductores_supabase.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.anonKey,
    httpClient: kIsWeb ? null : ClientePocosDatos(),
  );
  await GoogleSignIn.instance.initialize(
    serverClientId: SupabaseConfig.googleWebClientId,
  );

  runApp(
    ProviderScope(
      overrides: [
        authRepositorioProvider.overrideWithValue(
          SupabaseAuthRepositorio(
            Supabase.instance.client,
            GoogleSignIn.instance,
          ),
        ),
        perfilRepositorioProvider.overrideWithValue(
          SupabasePerfilRepositorio(Supabase.instance.client),
        ),
        cercaniaProvider.overrideWithValue(
          SupabaseCercania(Supabase.instance.client),
        ),
        if (!kIsWeb)
          servicioTurnoProvider.overrideWithValue(ServicioTurnoAndroid()),
        usoProvider.overrideWithValue(SupabaseUso(Supabase.instance.client)),
        licenciaRepositorioProvider.overrideWithValue(
          SupabaseLicenciaRepositorio(Supabase.instance.client),
        ),
        pedidosRepositorioProvider.overrideWithValue(
          SupabasePedidos(Supabase.instance.client),
        ),
        conductoresRepositorioProvider.overrideWithValue(
          SupabaseConductores(Supabase.instance.client),
        ),
        avisosPedidosProvider.overrideWithValue(
          SupabaseAvisosPedidos(Supabase.instance.client),
        ),
      ],
      child: const SoliciViajeMotoApp(),
    ),
  );
}
