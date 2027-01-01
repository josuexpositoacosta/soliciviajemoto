import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:soliciviajemoto/app.dart';
import 'package:soliciviajemoto/core/config/supabase_config.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/cliente_http.dart';
import 'package:soliciviajemoto/core/red/sesion_al_dia.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/actividades/actividades.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';
import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/archivo/archivo_supabase.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_listas.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_supabase.dart';
import 'package:soliciviajemoto/features/avisos/avisos_firebase.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/conductores_supabase.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/invitar/invitar.dart';
import 'package:soliciviajemoto/features/niveles/nivel.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/negocios/foto_negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:soliciviajemoto/features/numero/numero.dart';
import 'package:soliciviajemoto/features/pago/pago_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_listas.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:soliciviajemoto/features/perfil/borrar_cuenta.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/uso/abrir_app.dart';
import 'package:soliciviajemoto/features/uso/contactos.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([recuperarHoraCuba(), recuperarHora()]);
  final red = kIsWeb ? null : ClientePocosDatos();
  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.anonKey,
    httpClient: red,
  );
  await GoogleSignIn.instance.initialize(
    serverClientId: SupabaseConfig.googleWebClientId,
  );

  final supabase = Supabase.instance.client;
  if (red != null) mantenerSesionAlDia(red, supabase.auth);
  final funciones = AlmacenFunciones();
  final apertura = aperturaSupabase(supabase, funciones);
  final contactos = Contactos(
    usuario: () => supabase.auth.currentUser?.id,
    enviar: (toques) => supabase
        .rpc<void>('registrar_contactos', params: {'p_contactos': toques})
        .timeout(SupabaseUso.espera),
  );
  Future<Object?> negocios(String funcion, Map<String, dynamic> datos) =>
      supabase
          .rpc<dynamic>(funcion, params: datos)
          .timeout(
            // Unos 80 KB: con mala conexión no caben en la espera de lo demás.
            funcion == subirFoto || funcion == traerFoto
                ? const Duration(minutes: 2)
                : SupabaseUso.espera,
          );
  final porMandar = PorMandar(
    usuario: () => supabase.auth.currentUser?.id,
    servidor: negocios,
  );
  // Los toques en «Llamar» y «SMS», y lo de los negocios, van detrás de lo que la app ya estaba hablando: nunca abren
  // conexión.
  red?.alQuedarLibre = () {
    unawaited(contactos.enviar());
    unawaited(porMandar.enviar());
  };

  runApp(
    ProviderScope(
      overrides: [
        authRepositorioProvider.overrideWithValue(
          SupabaseAuthRepositorio(supabase, GoogleSignIn.instance),
        ),
        perfilRepositorioProvider.overrideWithValue(
          SupabasePerfilRepositorio(supabase, apertura),
        ),
        cercaniaProvider.overrideWithValue(SupabaseCercania(supabase)),
        almacenFuncionesProvider.overrideWithValue(funciones),
        pedirFuncionesProvider.overrideWithValue(
          pedirFuncionesSupabase(supabase),
        ),
        pedirListasProvider.overrideWithValue(
          (tiene) => supabase
              .rpc<dynamic>('domicilio_listas', params: {'p_tiene': tiene})
              .timeout(SupabaseUso.espera),
        ),
        auxilioRepositorioProvider.overrideWithValue(SupabaseAuxilio(supabase)),
        pedirListasAuxilioProvider.overrideWithValue(
          (tiene) => supabase
              .rpc<dynamic>('auxilio_listas', params: {'p_tiene': tiene})
              .timeout(SupabaseUso.espera),
        ),
        servidorInvitarProvider.overrideWithValue(
          (funcion, datos) => supabase
              .rpc<dynamic>(funcion, params: datos)
              .timeout(SupabaseUso.espera),
        ),
        servidorNivelProvider.overrideWithValue(
          (funcion, datos) => supabase
              .rpc<dynamic>(funcion, params: datos)
              .timeout(SupabaseUso.espera),
        ),
        servidorActividadesProvider.overrideWithValue(
          (funcion, datos) => supabase
              .rpc<dynamic>(funcion, params: datos)
              .timeout(SupabaseUso.espera),
        ),
        servidorAvisosProvider.overrideWithValue(
          (funcion, datos) => supabase
              .rpc<dynamic>(funcion, params: datos)
              .timeout(SupabaseUso.espera),
        ),
        if (red != null) ...[
          servicioTurnoProvider.overrideWithValue(ServicioTurnoAndroid()),
          avisoRedProvider.overrideWithValue(
            AvisoRedAndroid(alVolver: red.renovar),
          ),
        ],
        servidorBorrarCuentaProvider.overrideWithValue(
          () => supabase
              .rpc<void>('borrar_mi_cuenta')
              .timeout(SupabaseUso.espera),
        ),
        usoProvider.overrideWithValue(SupabaseUso(supabase, apertura)),
        contactosProvider.overrideWithValue(contactos),
        servidorNegociosProvider.overrideWithValue(negocios),
        porMandarProvider.overrideWithValue(porMandar),
        licenciaRepositorioProvider.overrideWithValue(
          SupabaseLicenciaRepositorio(supabase, apertura),
        ),
        pagoRepositorioProvider.overrideWithValue(
          SupabasePagoRepositorio(supabase),
        ),
        numeroRepositorioProvider.overrideWithValue(
          SupabaseNumeroRepositorio(supabase, apertura),
        ),
        versionRepositorioProvider.overrideWithValue(
          VersionDeApertura(apertura),
        ),
        pedidosRepositorioProvider.overrideWithValue(
          SupabasePedidos(supabase, apertura),
        ),
        archivoRepositorioProvider.overrideWithValue(SupabaseArchivo(supabase)),
        conductoresRepositorioProvider.overrideWithValue(
          SupabaseConductores(Supabase.instance.client),
        ),
        avisosPedidosProvider.overrideWithValue(
          SupabaseAvisosPedidos(supabase),
        ),
      ],
      child: const SoliciViajeMotoApp(),
    ),
  );
}
