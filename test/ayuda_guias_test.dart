/// Vigila que ninguna pantalla se quede sin su «?» y que cada parte que nombra una guía exista.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';

/// Cada pantalla, con sus guías. Una pantalla nueva va aquí o en [sinAyuda].
const conAyuda = <String, Map<String, GuiaAyuda>>{
  'EntradaPantalla': {'guiaEntrada': guiaEntrada},
  'CargandoPantalla': {'guiaSinConexion': guiaSinConexion},
  'TipoPantalla': {'guiaTipo': guiaTipo},
  'TransportePantalla': {'guiaTransporte': guiaTransporte},
  'UbicacionPantalla': {
    'guiaUbicacion': guiaUbicacion,
    'guiaUbicacionSinMapa': guiaUbicacionSinMapa,
  },
  'EscribirCallePantalla': {'guiaCalle': guiaCalle},
  'BuscarLugarPantalla': {
    'guiaBuscarLugar': guiaBuscarLugar,
    'guiaBuscarYPedir': guiaBuscarYPedir,
  },
  'ElegirPuntoPantalla': {'guiaElegirPunto': guiaElegirPunto},
  'ClienteInicio': {
    'guiaInicioCliente': guiaInicioCliente,
    'guiaInicioConPedido': guiaInicioConPedido,
    'guiaPunto': guiaPunto,
    'guiaCerca': guiaCerca,
    'guiaConductor': guiaConductor,
    'guiaNegocio': guiaNegocio,
  },
  'PedirPantalla': {'guiaPedido': guiaPedido, 'guiaDomicilio': guiaDomicilio},
  'NoSeLlevaPantalla': {'guiaDomicilio': guiaDomicilio},
  'OfertasPantalla': {'guiaEspera': guiaEspera, 'guiaOfertas': guiaOfertas},
  'ViajePantalla': {
    'guiaViajeCliente': guiaViajeCliente,
    'guiaDomicilioEnMarcha': guiaDomicilioEnMarcha,
  },
  'DomicilioRecibido': {'guiaDomicilioRecibido': guiaDomicilioRecibido},
  'MisConductores': {'guiaMisConductores': guiaMisConductores},
  'ConductoresSoloVer': {'guiaGuardados': guiaGuardados},
  'PestanaConductores': {'guiaMisViajes': guiaMisViajes},
  'ViajePasadoPantalla': {'guiaViajePasado': guiaViajePasado},
  'BuscarConductorPantalla': {'guiaBuscarConductor': guiaBuscarConductor},
  'MisLugaresPantalla': {'guiaMisLugares': guiaMisLugares},
  'GuardarLugarPantalla': {'guiaGuardarLugar': guiaGuardarLugar},
  'PerfilPantalla': {
    'guiaPerfilCliente': guiaPerfilCliente,
    'guiaPerfilConductor': guiaPerfilConductor,
  },
  'ConductorInicio': {
    'guiaInicioConductor': guiaInicioConductor,
    'guiaSolicitudes': guiaSolicitudes,
  },
  'OfertarPantalla': {
    'guiaOfertar': guiaOfertar,
    'guiaOfertaEnviada': guiaOfertaEnviada,
  },
  'ViajeConductorPantalla': {
    'guiaViajeConductor': guiaViajeConductor,
    'guiaDomicilioConductor': guiaDomicilioConductor,
  },
  'EntregarPantalla': {'guiaEntregar': guiaEntregar},
  'DomicilioEntregado': {'guiaDomicilioCuentas': guiaDomicilioCuentas},
  'AyudaPantalla': {
    'guiaPedirAyuda': guiaPedirAyuda,
    'guiaAyudaEnCamino': guiaAyudaEnCamino,
  },
  'AyudarPantalla': {'guiaAyudar': guiaAyudar},
  'MiDiaPantalla': {'guiaMiDia': guiaMiDia},
  'TarifaPantalla': {'guiaTarifa': guiaTarifa},
  'NivelPantalla': {'guiaNivel': guiaNivel},
  'MiLicenciaPantalla': {'guiaPlan': guiaPlan},
  'VistaFicha': {'guiaFicha': guiaFicha},
  'PagarPantalla': {
    'guiaPagar': guiaPagar,
    'guiaFormas': guiaFormas,
    'guiaResumen': guiaResumen,
    'guiaPagarSinRed': guiaPagarSinRed,
    'guiaOtroTelefono': guiaOtroTelefono,
    'guiaRellenar': guiaRellenar,
    'guiaCodigo': guiaCodigo,
    'guiaAvisar': guiaAvisar,
    'guiaNoSe': guiaNoSe,
    'guiaConfirmar': guiaConfirmar,
    'guiaNumeroPago': guiaNumeroPago,
    'guiaBuscarPago': guiaBuscarPago,
  },
  'MisPagosPantalla': {'guiaMisPagos': guiaMisPagos},
  'AyudaPagoPantalla': {'guiaAyudaPago': guiaAyudaPago},
  'ConfirmaSms': {'guiaSms': guiaSms},
  'NumeroPantalla': {'guiaNumero': guiaNumero},
  'InvitarPantalla': {'guiaInvitar': guiaInvitar},
  'NegociosPantalla': {'guiaNegocios': guiaNegocios},
  'NegocioPantalla': {'guiaNegocio': guiaNegocio},
  'PonerNegocioPantalla': {'guiaPonerNegocio': guiaPonerNegocio},
  'MiNegocioPantalla': {'guiaMiNegocio': guiaMiNegocio},
  'MisArticulosPantalla': {'guiaMisArticulos': guiaMisArticulos},
  'ArticuloPantalla': {'guiaArticulo': guiaArticulo},
  'OfertaPantalla': {'guiaOferta': guiaOferta},
  'CerrarNegocioPantalla': {'guiaCerrarNegocio': guiaCerrarNegocio},
  'CatalogoPantalla': {'guiaCatalogo': guiaCatalogo},
  'MiListaPantalla': {'guiaMiLista': guiaMiLista},
  'ActividadesPantalla': {'guiaActividades': guiaActividades},
  'ActividadPantalla': {'guiaActividad': guiaActividad},
  'ProponerPantalla': {'guiaProponer': guiaProponer},
  'PropuestaPantalla': {'guiaPropuesta': guiaPropuesta},
  'BorrarCuentaPantalla': {'guiaBorrarCuenta': guiaBorrarCuenta},
  'PonerCodigoPantalla': {'guiaPonerCodigo': guiaPonerCodigo},
  'LicenciaPantalla': {'guiaPausa': guiaPausa},
  'ActualizarPantalla': {'guiaActualizar': guiaActualizar},
  'PasarAppPantalla': {'guiaPasarApp': guiaPasarApp},
};

/// Las que no la necesitan, y por qué. Los cuadros de confirmar y las hojas de elegir una cosa (cuándo, transporte, nota,
/// moneda, «Más», compartir) tampoco: cada opción ya dice lo que hace.
const sinAyuda = <String, String>{
  'InicioPantalla': 'Solo la barra de abajo; cada pestaña tiene la suya.',
  'FotoPantalla': 'Solo la foto de un negocio, para verla en grande.',
  'PantallaConPie': 'No es una pantalla: es el armazón de varias.',
  'PrivacidadPantalla': 'Solo texto para leer.',
};

/// Dónde se ponen las partes que no están en el archivo de su pantalla.
const piezas = [
  'lib/core/ui/barra.dart',
  'lib/features/archivo/apuntar_cobrado.dart',
  'lib/features/archivo/lista_viajes.dart',
  'lib/features/archivo/pestana_conductores.dart',
  'lib/features/auxilio/ayuda_en_mapa.dart',
  'lib/features/auxilio/piezas_auxilio.dart',
  'lib/features/cerca/filtros_cerca.dart',
  'lib/features/conductores/acciones_conductor.dart',
  'lib/features/conductores/guardar_conductor.dart',
  'lib/features/conductores/mis_conductores_vista.dart',
  'lib/features/conductores/numeros_ficha.dart',
  'lib/features/conductores/visibilidad_vista.dart',
  'lib/features/inicio/hojas_inicio.dart',
  'lib/features/inicio/lista_cerca.dart',
  'lib/features/inicio/piezas_inicio.dart',
  'lib/features/inicio/resumen_cerca.dart',
  'lib/features/inicio/tarjetas_mapa.dart',
  'lib/features/licencia/volver_a_comprobar.dart',
  'lib/features/negocios/negocio_hoja.dart',
  'lib/features/negocios/negocio_pantalla.dart',
  'lib/features/pago/boton_pagar.dart',
  'lib/features/pago/confirma_sms.dart',
  'lib/features/pago/pago_vistas.dart',
  'lib/features/pago/piezas_guia.dart',
  'lib/features/pago/piezas_pago.dart',
  'lib/features/pago/vistas_elegir.dart',
  'lib/features/pago/vistas_pagando.dart',
  'lib/features/pedidos/domicilio_codigo.dart',
  'lib/features/pedidos/pedido_en_curso.dart',
  'lib/features/pedidos/pedir_domicilio.dart',
  'lib/features/pedidos/pedir_pantalla.dart',
  'lib/features/pedidos/piezas_viaje.dart',
  'lib/features/pedidos/solicitudes_conductor.dart',
  'lib/features/pedidos/solicitudes_mapa.dart',
  'lib/features/uso/mi_uso.dart',
];

final Map<String, String> fuentes = {
  for (final f in Directory('lib').listSync(recursive: true))
    if (f is File && f.path.endsWith('.dart'))
      f.path.replaceAll(r'\', '/'): f.readAsStringSync(),
};

/// El archivo donde se declara la clase.
String archivoDe(String clase) => fuentes.values.firstWhere(
  (s) => RegExp('class $clase\\b').hasMatch(s),
  orElse: () => fail('No existe la clase $clase'),
);

/// Si en [codigo] hay un widget con `Key(parte)`; las numeradas o por tipo se escriben con «$».
bool nombra(String codigo, String parte) =>
    codigo.contains("'$parte'") ||
    [for (final m in '-'.allMatches(parte)) parte.substring(0, m.end)]
        .any((principio) => codigo.contains("'$principio\$"));

void main() {
  test('toda pantalla de las rutas y toda «…Pantalla» tiene guía o motivo', () {
    final router = fuentes['lib/core/router/router.dart']!;
    final pantallas = {
      for (final m in RegExp(
        r'(?:=>|return)\s+(?:const\s+)?([A-Z]\w+)\(',
      ).allMatches(router.substring(router.indexOf('routes: ['))))
        m[1]!,
      for (final s in fuentes.values)
        for (final m in RegExp(
          r'^class ([A-Z]\w*Pantalla\w*) extends \w*Widget',
          multiLine: true,
        ).allMatches(s))
          m[1]!,
    }..remove('GoRoute');
    expect(pantallas.length, greaterThan(15));
    expect(
      pantallas.difference({...conAyuda.keys, ...sinAyuda.keys}),
      isEmpty,
      reason: 'Ponles un BotonAyuda o di aquí por qué no',
    );
  });

  test('cada pantalla pone su «?» y cada parte nombrada existe', () {
    final comunes = [for (final p in piezas) fuentes[p]!];
    for (final MapEntry(key: pantalla, value: guias) in conAyuda.entries) {
      final codigo = archivoDe(pantalla);
      expect(codigo, contains('BotonAyuda('), reason: pantalla);
      for (final MapEntry(key: nombre, value: guia) in guias.entries) {
        expect(
          RegExp('\\b$nombre\\b').hasMatch(codigo),
          isTrue,
          reason: '$pantalla no usa $nombre',
        );
        for (final paso in guia.pasos) {
          expect(
            [codigo, ...comunes].any((c) => nombra(c, paso.parte)),
            isTrue,
            reason: '$nombre: no hay Key(${paso.parte}) en $pantalla',
          );
        }
      }
    }
  });

  test('las guías: de 2 a 5 pasos, sin repetir y en orden para el PDF', () {
    final usadas = [for (final g in conAyuda.values) ...g.values];
    expect(usadas.toSet(), guiasAyuda.toSet());
    expect({for (final g in guiasAyuda) g.id}, hasLength(guiasAyuda.length));
    var antes = 0;
    for (final g in guiasAyuda) {
      expect(g.orden, greaterThan(antes), reason: g.id);
      antes = g.orden;
      expect(g.pasos.length, inInclusiveRange(2, 5), reason: g.id);
      expect(
        {for (final p in g.pasos) p.parte},
        hasLength(g.pasos.length),
        reason: g.id,
      );
    }
  });
}
