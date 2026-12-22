import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('cada código del contrato da su motivo y su mensaje', () {
    PedidoFallido con(String codigo, [String mensaje = 'Mensaje de la base']) =>
        falloDe(PostgrestException(message: mensaje, code: codigo));

    expect(con('PT404').motivo, MotivoFallo.noExiste);
    expect(con('PT409').motivo, MotivoFallo.yaNoSePuede);
    expect(con('PT409').mensaje, 'Mensaje de la base');
    expect(con('23514').motivo, MotivoFallo.noValido);
    expect(con('23514').mensaje, 'Mensaje de la base');
    expect(
      con('23514', 'new row violates check constraint "x"').mensaje,
      'Revisa los datos: alguno no es correcto.',
    );
    expect(con('42501').motivo, MotivoFallo.sinSesion);
    expect(con('XX000').motivo, MotivoFallo.servidor);
    expect(falloDe(TimeoutException('')).motivo, MotivoFallo.sinRed);
    expect(falloDe(Exception('socket')).dudoso, isTrue);
    expect(con('PT409').dudoso, isFalse);
  });

  test('lee las filas de cada función', () {
    final creado = PedidoCreado.desde({
      'id': 's1',
      'caduca_en': '2026-12-22T15:30:00+00:00',
      'conductores_cerca': 3,
    });
    expect(creado.conductoresCerca, 3);
    expect(creado.caducaEn.toUtc(), DateTime.utc(2026, 12, 22, 15, 30));

    final solicitud = Solicitud.desde({
      'id': 's1',
      'estado': 'cancelada',
      'caduca_en': '2026-12-22T15:30:00+00:00',
      'cancelada_por': 'conductor',
    });
    expect(solicitud.canceladaPor, ParteViaje.conductor);
    expect(solicitud.hora, isNull);

    final cercana = SolicitudCercana.desde({
      'id': 's1',
      'distancia_m': 400,
      'caduca_en': '2026-12-22T15:30:00+00:00',
      'oferta_id': 'o1',
      'oferta_estado': 'rechazada',
      'precio': 150,
      'moneda': 'CUP',
    });
    expect(cercana.oferta!.estado, EstadoOferta.rechazada);
    expect(cercana.oferta!.precio, 150);
    expect(cercana.recogida, isNull);
    expect(cercana.largo, isNull);

    final conPuntos = SolicitudCercana.desde({
      'id': 's1',
      'distancia_m': 400,
      'caduca_en': '2026-12-22T15:30:00+00:00',
      'lat': 22.3995,
      'lon': -79.9605,
      'destino_lat': 22.4130,
      'destino_lon': -79.9605,
    });
    expect(conPuntos.recogida, const LatLng(22.3995, -79.9605));
    expect(conPuntos.largo, closeTo(1495, 15));
    expect(conPuntos.conOferta(null).largo, conPuntos.largo);

    final ganado = Ganado.desde({
      'moneda': 'CUP',
      'viajes_hoy': 2,
      'ganado_hoy': 300.5,
      'viajes_semana': 3,
      'ganado_semana': 340,
    });
    expect((ganado.viajesHoy, ganado.hoy, ganado.semana), (2, 300.5, 340.0));
    expect(Ganado.desde(ganado.aMapa()).viajesSemana, 3);

    final oferta = Oferta.desde({
      'id': 'o1',
      'precio': 150.5,
      'moneda': 'CUP',
      'llega_min': 3,
      'distancia_m': 400,
      'nombre': 'Yunior',
      'tipo': 'moto',
      'marca': 'Suzuki',
      'color': 'Roja',
    });
    expect((oferta.precio, oferta.llegaMin), (150.5, 3));

    final viaje = Viaje.desde({
      'id': 's1',
      'estado': 'asignada',
      'soy_conductor': true,
      'nombre': 'Ana',
      'telefono': null,
      'precio': 150,
      'moneda': 'CUP',
      'recogida_en': '2026-12-22T15:30:00+00:00',
      'lat': 22.4,
      'lon': -79.9,
    });
    expect(viaje.recogida.longitude, -79.9);
    expect(viaje.destinoPunto, isNull);
    expect(viaje.llegadaEn, isNull);
    final llegado = viaje.conLlegada(DateTime.utc(2026, 12, 22, 15, 32));
    expect(llegado.llegadaEn!.toUtc(), DateTime.utc(2026, 12, 22, 15, 32));
    expect(llegado.nombre, 'Ana');
    expect(Viaje.desde(llegado.aMapa()).aMapa(), llegado.aMapa());
  });

  test('el aviso en vivo trae el id de la solicitud, venga como venga', () {
    expect(
      solicitudDe({
        'event': 'ofertas',
        'payload': {'solicitud': 's1', 'id': 'x'},
      }),
      's1',
    );
    expect(solicitudDe({'solicitud': 's1'}), 's1');
    expect(solicitudDe({'payload': <String, dynamic>{}}), isNull);
  });
}
