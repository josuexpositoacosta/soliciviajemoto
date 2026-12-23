/// Entrada de demostración para mirar la app en un navegador, sin Google ni Supabase ni datos reales.
///
/// No entra en el APK: la app publicada arranca en lib/main.dart y nada de lib/ importa este archivo.
/// Cómo se usa: docs/10-comprobar-sin-telefono.md. Se elige por la URL:
/// `?escenario=cliente&letra=1.4&tema=oscuro`.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/app.dart';
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';
import 'package:soliciviajemoto/core/mapa/motor_mapa.dart';
import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';

import '../archivo_falso.dart';
import '../conductores_falso.dart';
import '../falsos.dart';
import '../pedidos_falso.dart';

/// Los falsos con los que arranca un escenario.
class Escenario {
  AuthFalso auth = AuthFalso(conSesion: AuthFalso.yunior);
  PerfilFalso perfil = PerfilFalso();
  LicenciaFalsa licencia = LicenciaFalsa();
  final gps = GpsFalso();
  final geo = GeoFalso();
  final cercania = CercaniaFalsa();
  final conductores = ConductoresFalso()..lista = [yunior, dayana];
}

/// Valores de `?escenario=`. Si se añade uno, añadir también su recorrido en tool/comprobar_web.mjs.
final Map<String, void Function(Escenario)> escenarios = {
  'sin-sesion': (e) => e.auth = AuthFalso(),
  'entrada-falla': (e) => e.auth = AuthFalso(
    fallo: const EntradaFallida(
      'Sin conexión con el servidor. Inténtalo de nuevo.',
    ),
  ),
  'alta': (e) => e.perfil = PerfilFalso(registroCompleto: false)..ciudad = null,
  'cliente': (_) {},
  'conductor': (e) {
    e.perfil
      ..rol = Rol.conductor
      ..telefono = '+53 5 123 4567'
      ..telefonoVisible = true
      ..vehiculo = const Vehiculo(
        tipo: TipoTransporte.moto,
        marca: 'Suzuki GN 125',
        chapa: 'P123456',
        color: 'Rojo',
      );
    e.licencia = LicenciaFalsa(
      const Licencia(
        estado: EstadoLicencia.activa,
        tipo: TipoLicencia.prueba,
        dias: 5,
      ),
    );
  },
  'licencia-caducada': (e) => e.licencia = LicenciaFalsa(
    const Licencia(
      estado: EstadoLicencia.caducada,
      tipo: TipoLicencia.prueba,
      dias: 0,
    ),
  ),
  'licencia-otro-telefono': (e) => e.licencia = LicenciaFalsa(
    const Licencia(
      estado: EstadoLicencia.activa,
      tipo: TipoLicencia.suscripcion,
      dias: 20,
      esteTelefono: false,
    ),
  ),
  'sin-red': (e) => e.perfil = PerfilFalso(falloLeer: Exception('sin red')),
  // El perfil llegó a cargar y después se perdió la conexión.
  'cliente-sin-red': (e) {
    e.cercania.sinRed = true;
    e.geo.sinRed = true;
    e.conductores.sinConexion = true;
  },
  'sin-gps': (e) => e.gps.fallo = const GpsNoDisponible(
    'La ubicación del teléfono está apagada.',
    ajustes: AjustesGps.ubicacion,
  ),
};

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Flutter pinta en un lienzo: con la semántica, el recorrido encuentra los textos y los botones.
  SemanticsBinding.instance.ensureSemantics();

  final url = Uri.base.queryParameters;
  final nombre = url['escenario'] ?? 'sin-sesion';
  final preparar = escenarios[nombre];
  if (preparar == null) {
    runApp(_Desconocido(nombre));
    return;
  }
  final e = Escenario();
  preparar(e);
  // El recorrido lo comprueba: sin asserts no se avisaría de los desbordes.
  debugPrint('demo: $nombre · debug=$kDebugMode');

  runApp(
    ProviderScope(
      overrides: [
        authRepositorioProvider.overrideWithValue(e.auth),
        perfilRepositorioProvider.overrideWithValue(e.perfil),
        gpsProvider.overrideWithValue(e.gps),
        geocodificadorProvider.overrideWithValue(e.geo),
        buscadorLugaresProvider.overrideWithValue(LugaresFalso()),
        archivoMapaProvider.overrideWithValue(ArchivoMapaFalso()),
        motorMapaProvider.overrideWithValue(MotorFalso.new),
        cercaniaProvider.overrideWithValue(e.cercania),
        usoProvider.overrideWithValue(UsoFalso()),
        licenciaRepositorioProvider.overrideWithValue(e.licencia),
        pedidosRepositorioProvider.overrideWithValue(PedidosFalso()),
        conductoresRepositorioProvider.overrideWithValue(e.conductores),
        archivoRepositorioProvider.overrideWithValue(ArchivoFalso()),
        avisosPedidosProvider.overrideWithValue(AvisosFalsos()),
        telefonoProvider.overrideWithValue(TelefonoFalso()),
      ],
      child: _Ajustes(
        letra: double.tryParse(url['letra'] ?? '') ?? 1,
        tema: url['tema'],
        child: const SoliciViajeMotoApp(),
      ),
    ),
  );
}

/// Tamaño de letra y tema que en el teléfono pondría Android (sin `tema`, el del navegador).
class _Ajustes extends StatelessWidget {
  const new({required this.letra, required this.tema, required this.child});

  final double letra;
  final String? tema;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final datos = MediaQuery.of(context);
    return MediaQuery(
      data: datos.copyWith(
        textScaler: TextScaler.linear(letra),
        platformBrightness: switch (tema) {
          'oscuro' => Brightness.dark,
          'claro' => Brightness.light,
          _ => null,
        },
      ),
      child: child,
    );
  }
}

class _Desconocido extends StatelessWidget {
  const new(this.nombre);

  final String nombre;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'No existe el escenario «$nombre». Hay: ${escenarios.keys.join(', ')}.',
        ),
      ),
    ),
  );
}
