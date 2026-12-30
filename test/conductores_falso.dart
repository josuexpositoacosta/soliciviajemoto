import 'dart:async';

import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

import 'pedidos_falso.dart' show sinRed;

const yunior = ConductorGuardado(
  id: 'g1',
  nombre: 'Yunior Pérez Muñoz',
  tipo: TipoTransporte.moto,
  marca: 'Suzuki GN 125',
  color: 'Roja',
  telefono: '+53 5 123 4567',
  ficha: 'abcDEF123_-x',
  disponible: true,
);

/// Sin ficha activa ni permiso para el teléfono.
const dayana = ConductorGuardado(
  id: 'g2',
  nombre: 'Dayana Díaz',
  tipo: TipoTransporte.bicitaxi,
  marca: 'Azul con techo',
  color: 'Azul',
);

/// «Mis conductores» y los permisos del conductor, en memoria.
class ConductoresFalso implements ConductoresRepositorio {
  /// Cada llamada, en orden: «quitar g1», «ficha true»…
  final llamadas = <String>[];

  List<ConductorGuardado> lista = const [];

  /// Lo que encuentra `buscar`, sea lo que sea lo escrito.
  List<Ficha> encontrados = const [];
  bool ficha = false;
  bool guardable = true;
  bool telefono = true;
  bool chapa = true;
  bool verTarifa = true;
  Tarifa? tarifa;

  /// Lo que enseña cada ficha, por su identificador.
  final numerosDe = <String, NumerosFicha>{};

  /// Si no es null, los que siguen a los primeros veinte fallan con esto.
  PedidoFallido? falloMas;

  /// Todo falla hasta que se ponga a false.
  bool sinConexion = false;

  /// Lo siguiente falla con esto, una vez.
  PedidoFallido? fallo;

  /// El servidor lo hace, pero la respuesta se pierde.
  bool seGuardaPeroFalla = false;

  /// Si no es null, las operaciones esperan a que se complete.
  Completer<void>? freno;

  int veces(String funcion) =>
      llamadas.where((l) => l.split(' ').first == funcion).length;

  Future<T> _hacer<T>(String llamada, T Function() hecho) async {
    llamadas.add(llamada);
    await freno?.future;
    final f = sinConexion ? sinRed : fallo;
    fallo = null;
    if (f != null) {
      if (seGuardaPeroFalla) hecho();
      throw f;
    }
    return hecho();
  }

  @override
  Future<PaginaConductores> misConductores({String? antes, String? antesId}) {
    if (antesId != null) fallo ??= falloMas;
    return _hacer('lista${antesId == null ? '' : ' $antesId'}', () {
      // Como el servidor: vale aunque a ese ya lo hayan quitado.
      final siguen = antes != null
          ? lista.where((c) => c.guardadoEn!.compareTo(antes) < 0)
          : lista.skip(lista.indexWhere((c) => c.id == antesId) + 1);
      return PaginaConductores(
        siguen.take(20).toList(),
        mas: siguen.length > 20,
      );
    });
  }

  @override
  Future<String> guardar(String solicitudId) =>
      _hacer('guardar $solicitudId', () {
        if (!lista.any((c) => c.id == yunior.id)) lista = [yunior, ...lista];
        return yunior.id;
      });

  @override
  Future<void> quitar(String id) => _hacer('quitar $id', () {
    lista = [
      for (final c in lista)
        if (c.id != id) c,
    ];
  });

  @override
  Future<List<Ficha>> buscar(String texto) =>
      _hacer('buscar $texto', () => encontrados);

  @override
  Future<Permisos> permisos() => _hacer(
    'permisos',
    () => Permisos(
      ficha: ficha,
      telefono: telefono,
      chapa: chapa,
      guardarme: guardable,
      verTarifa: verTarifa,
      tarifa: tarifa,
    ),
  );

  @override
  Future<void> ponerTarifa(Tarifa? tarifa) =>
      _hacer('tarifa ${tarifa?.texto}', () => this.tarifa = tarifa);

  @override
  Future<NumerosFicha> numeros(String ficha) =>
      _hacer('numeros $ficha', () => numerosDe[ficha] ?? const NumerosFicha());

  @override
  Future<void> permitir(
    Permiso permiso, {
    required bool si,
    Permisos? viendo,
  }) => _hacer('${permiso.name} $si', () {
    switch (permiso) {
      case Permiso.ficha:
        ficha = si;
        if (si) {
          telefono = viendo?.telefono ?? false;
          chapa = viendo?.chapa ?? false;
        }
      case Permiso.telefono:
        telefono = si;
      case Permiso.chapa:
        chapa = si;
      case Permiso.guardarme:
        guardable = si;
      case Permiso.tarifa:
        verTarifa = si;
    }
  });
}
