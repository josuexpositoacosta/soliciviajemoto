import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';

Viaje viaje({bool soyConductor = false, String? destino}) => Viaje(
  soyConductor: soyConductor,
  nombre: 'Ana Torres',
  id: 's1',
  estado: EstadoSolicitud.asignada,
  precio: null,
  moneda: null,
  recogidaEn: DateTime(2027),
  recogida: const LatLng(22.4, -79.9),
  destino: destino,
);

void main() {
  test('el mensaje lleva solo el nombre de pila de quien escribe', () {
    expect(
      textoContacto('Ana Torres', asuntoEntrega),
      'Hola, soy Ana, te llevo un domicilio por SoliciViajeMoto.',
    );
    expect(
      textoContacto(null, asuntoAyuda),
      'Hola, te escribo por la ayuda en SoliciViajeMoto.',
    );
  });

  test('sobre el viaje en marcha, según quién escribe', () {
    expect(
      asuntoViaje(viaje(destino: 'Hospital')),
      'te elegí en SoliciViajeMoto para el viaje a Hospital.',
    );
    expect(asuntoViaje(viaje()), 'te elegí en SoliciViajeMoto para mi viaje.');
    expect(asuntoViaje(viaje(soyConductor: true)), asuntoConductor);
  });

  test('WhatsApp y SMS solo se abren desde las funciones que piden texto', () {
    // Las dos obligan a dar el texto; un enlace suelto se lo saltaría.
    final sueltos = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where(
          (f) => RegExp(r'''wa\.me/|whatsapp://|['"]sms:''').hasMatch(
            f.readAsStringSync().replaceAll(
              RegExp(r'^\s*//.*$', multiLine: true),
              '',
            ),
          ),
        )
        .map((f) => f.uri.pathSegments.last)
        .toSet();
    expect(sueltos, {'telefono.dart', 'telefono_pago.dart'});
  });
}
