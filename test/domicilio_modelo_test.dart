import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';

const datos = {
  'tipo': 'Paquete',
  'icono': 'paquete',
  'tamano': 'Una caja',
  'cobro': 1500,
  'paga': 'recibe',
  'recibe': 'Marta',
  'telefono': '+53 5 000 0000',
};

void main() {
  test('sin el nombre, que ya se borró, se dice «quien recibe»', () {
    const d = Domicilio(tipo: 'Paquete', tamano: 'Una caja');
    expect(d.aQuien, 'quien recibe');
    expect(d.resumen, 'Paquete · una caja');
    expect(const Domicilio(tipo: 'Otro', recibe: 'Marta Gil').aQuien, 'Marta');
  });

  test('un viaje no trae domicilio', () {
    expect(Domicilio.leer(null), isNull);
    expect(Domicilio.leer('x'), isNull);
  });

  test('se lee entero, y vuelve igual de la copia', () {
    for (final d in [
      Domicilio.leer(datos)!,
      Domicilio.leer(Domicilio.leer(datos)!.aMapa())!,
    ]) {
      expect(d.tipo, 'Paquete');
      expect(d.icono, 'paquete');
      expect(d.tamano, 'Una caja');
      expect(d.cobro, 1500);
      expect(d.paga, PagaEnvio.recibe);
      expect(d.recibe, 'Marta');
      expect(d.telefono, '+53 5 000 0000');
      expect(d.cerca, isNull);
      expect(d.codigo, isNull);
    }
  });

  test('lo que falta o viene raro no impide leer lo demás', () {
    final d = Domicilio.leer({
      'icono': 7,
      'cobro': 0,
      'paga': 'nadie',
      'recibe': ' ',
      'cerca': 'Calle Colón',
      'nuevo': [1],
    })!;
    expect(d.tipo, 'Domicilio');
    expect(d.icono, '');
    expect(d.cobro, isNull);
    expect(d.paga, PagaEnvio.manda);
    expect(d.recibe, isNull);
    expect(d.cerca, 'Calle Colón');
  });

  test('la solicitud lo conserva en la copia y al cambiar de estado', () {
    final s = Solicitud.desde({
      'id': 's1',
      'estado': 'abierta',
      'caduca_en': '2026-12-29T12:00:00Z',
      'domicilio': datos,
    });
    expect(s.conEstado(EstadoSolicitud.asignada).domicilio?.recibe, 'Marta');
    expect(Solicitud.desde(s.aMapa()).domicilio?.cobro, 1500);
  });
}
