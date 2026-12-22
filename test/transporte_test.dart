import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

void main() {
  test('los tipos y los roles son los de la base', () {
    expect(TipoTransporte.values.map((t) => t.name), [
      'moto',
      'motocarro',
      'bicitaxi',
      'auto',
      'furgoneta',
      'otro',
    ]);
    expect(Rol.values.map((r) => r.name), ['cliente', 'conductor']);
    expect(TipoTransporte.values.where((t) => !t.chapaObligatoria), [
      TipoTransporte.bicitaxi,
      TipoTransporte.otro,
    ]);
  });

  test('lee la fila de vehiculos, con chapa vacía y tipos desconocidos', () {
    final v = Vehiculo.desde(const {
      'tipo': 'bicitaxi',
      'marca': 'Techo azul',
      'chapa': null,
      'color': 'Azul',
      'plazas': 2,
    });
    expect((v.tipo, v.chapa, v.plazas), (TipoTransporte.bicitaxi, null, 2));
    expect(TipoTransporte.desde('barco'), TipoTransporte.otro);
  });
}
