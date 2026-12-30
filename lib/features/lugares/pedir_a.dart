import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/cerca/cerca_control.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/lugares/buscar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart'
    show buscadorLugaresProvider;
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedir_domicilio.dart'
    show cercaDe;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/sitio_sabido.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// Con un pedido abierto, o enviándose, lleva a él, avisando, y devuelve true: desde ningún acceso se empieza otro.
bool irAlAbierto(BuildContext context, WidgetRef ref) {
  if (ref.read(borradorProvider).enviando) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Todavía se está enviando tu pedido.')),
    );
    abrirPedido(context, ref);
    return true;
  }
  if (!(ref.read(pedidoEnCursoProvider).value?.abierta ?? false)) return false;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text(
        'Ya tienes un pedido abierto. Cancélalo si quieres pedir otro.',
      ),
    ),
  );
  abrirPedido(context, ref);
  return true;
}

/// Abre Pedir con lo que ponga [rellenar]. No envía nada, salvo que ya lo pidiera en el buscador ([Borrador.mandarAlAbrir]).
void pedirCon(
  BuildContext context,
  WidgetRef ref,
  void Function(Borrador borrador) rellenar,
) {
  if (irAlAbierto(context, ref)) return;
  final b = ref.read(borradorProvider)
    ..empezar()
    ..preferido = null;
  rellenar(b);
  b.anotar();
  abrirPedido(context, ref);
}

/// «Pedir a Yunior»: él lo ve primero y, un minuto después, todos.
void pedirAConductor(BuildContext context, WidgetRef ref, Ficha ficha) =>
    pedirCon(context, ref, (b) {
      b.preferido = ficha;
      // Pidiendo otro transporte no le llegaría.
      if (b.tipo != ficha.tipo) b.tipo = null;
    });

/// Pedir a un destino. [otraVez]: también en el mismo tipo de transporte. [recogida] y [mandar]: lo que dijo en el buscador.
void pedirA(
  BuildContext context,
  WidgetRef ref,
  DestinoViaje destino, {
  bool otraVez = false,
  Recogida? recogida,
  bool mandar = false,
}) => pedirCon(context, ref, (b) {
  if (recogida != null) b.recogerDonde(recogida);
  b.irA(destino.texto, punto: destino.punto);
  // Es un viaje, aunque lo último fuera un domicilio: ese tiene su propio botón.
  b.pideDomicilio = false;
  if (otraVez) b.tipo = destino.tipo;
  b.mandarAlAbrir = mandar;
});

/// La posición que ya tiene el inicio, si sirve para empezar. Una más vieja puede quedar lejos: se espera a la nueva.
({LecturaGps lectura, DateTime en})? lecturaReciente(WidgetRef ref) {
  final u = ref.read(ultimaLecturaProvider);
  return u != null &&
          ref.read(relojProvider)().difference(u.en).abs() <
              const Duration(minutes: 5)
      ? u
      : null;
}

/// Dónde se le recogería si pide ahora, sin internet ni otra lectura del GPS. null si no se sabe, o si lo que se sabe es de
/// hace rato: entonces lo mira y lo pregunta «Tu pedido».
Future<Recogida?> _recogidaSabida(WidgetRef ref) async {
  final borrador = ref.read(borradorProvider);
  final puesta = borrador.recogidaPuesta;
  if (puesta != null && (puesta.enMapa || borrador.hayEnvioSinRespuesta)) {
    return puesta;
  }
  final ahora = ref.read(relojProvider)();
  final reciente = lecturaReciente(ref);
  final usuario = ref.read(perfilProvider).value?.id;
  final correccion = ref.read(correccionProvider.notifier);
  final sabido = ref.read(sitioSabidoProvider.future);
  final buscador = ref.read(buscadorLugaresProvider);
  final geocodificador = ref.read(geocodificadorProvider);
  try {
    if (reciente == null) {
      final suyo = (await sabido).confirmado;
      return suyo == null || suyo.viejo(ahora)
          ? null
          : (
              punto: suyo.punto,
              enMapa: false,
              direccion: suyo.nombre,
              ciudad: suyo.ciudad,
              de: suyo.en,
            );
    }
    final (:lectura, :en) = reciente;
    final corregido = usuario == null
        ? null
        : await correccion.puntoPara(
            usuario,
            lectura.punto,
            precision: lectura.precision,
          );
    // Puede estar a varias cuadras: que lo vea en «Tu pedido».
    if (corregido == null && gpsFlojo(lectura.precision)) return null;
    final punto = corregido ?? lectura.punto;
    return (
      punto: punto,
      enMapa: corregido != null,
      direccion: await cercaDe(buscador, punto),
      ciudad: await geocodificador.ciudadSinRed(punto),
      de: en,
    );
  } on Object catch (e) {
    debugPrint('Sin recogida sabida: $e');
    return null;
  }
}

/// «¿A dónde vas?»: el buscador, donde ya se puede pedir. Con lo elegido se abre Pedir, que lo manda si tocó «Pedir precios».
Future<void> buscarYPedir(
  BuildContext context,
  WidgetRef ref, {
  LatLng? cerca,
}) async {
  if (irAlAbierto(context, ref)) return;
  final mios = ref.read(misLugaresProvider).value ?? const MisLugares();
  final borrador = ref.read(borradorProvider);
  final pedir = PedirAlBuscar(
    recogida: _recogidaSabida(ref),
    seguir:
        borrador.conMas ||
        borrador.recogidaEnMapa && borrador.recogidaPorConfirmar ||
        ref.read(cercaProvider).value?.fallo == Fallo.red,
  );
  final elegido = await BuscarLugarPantalla.abrir(
    context,
    titulo: '¿A dónde vas?',
    cerca: cerca,
    sugeridos: mios.sugeridos,
    paraViaje: true,
    pedir: pedir,
  );
  if (elegido == null || !context.mounted) return;
  // Pudo añadir o cambiar un lugar mientras buscaba.
  final ahora = ref.read(misLugaresProvider).value ?? mios;
  pedirA(
    context,
    ref,
    ahora.destinoDe(elegido),
    recogida: pedir.puesta,
    mandar: pedir.mandar,
  );
}

/// «Pedir domicilio»: dónde se entrega y, con eso puesto, «Tu pedido».
Future<void> buscarYMandar(
  BuildContext context,
  WidgetRef ref, {
  LatLng? cerca,
}) async {
  if (irAlAbierto(context, ref)) return;
  const titulo = '¿Dónde se entrega?';
  final mios = ref.read(misLugaresProvider).value ?? const MisLugares();
  final elegido = await BuscarLugarPantalla.abrir(
    context,
    titulo: titulo,
    nota: 'Es a donde llega el paquete. Dónde se recoge lo dices después.',
    cerca: cerca,
    sugeridos: mios.sugeridos,
    paraViaje: true,
  );
  if (elegido == null || !context.mounted) return;
  // Pudo añadir o cambiar un lugar mientras buscaba.
  final ahora = ref.read(misLugaresProvider).value ?? mios;
  final destino = ahora.destinoDe(elegido);
  var punto = destino.punto;
  // Escrito a mano no tiene punto, y un domicilio lo necesita. Si vuelve sin señalarlo, «Tu pedido» lo pide.
  if (punto == null) {
    final marcado = await ElegirPuntoPantalla.abrir(
      context,
      titulo: titulo,
      boton: 'Usar este punto',
      inicial: cerca,
    );
    if (!context.mounted) return;
    punto = marcado?.punto;
  }
  pedirCon(context, ref, (b) {
    b
      ..irA(destino.texto, punto: punto)
      ..pideDomicilio = true;
  });
}
