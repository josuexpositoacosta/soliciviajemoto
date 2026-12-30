import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_escrito.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_listas.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// Lo que se enseña de la entrega antes de aceptar: la calle de [punto] según el mapa del teléfono o, si no hay, el sitio
/// más próximo. Nunca lo que escribió la persona, que puede llevar el número o un nombre. null si no se sabe.
Future<String?> cercaDe(BuscadorLugares buscador, LatLng punto) async {
  try {
    final nombre =
        (await buscador.donde(punto))?.calle ??
        (await buscador.masCercano(punto))?.nombre;
    // Lo que admite el servidor.
    return nombre == null ? null : String.fromCharCodes(nombre.runes.take(60));
  } on Exception catch (e) {
    debugPrint('Sin calle de la entrega: $e');
    return null;
  }
}

/// Lo que verán de la entrega los conductores.
final cercaDeProvider = FutureProvider.autoDispose.family<String?, LatLng>(
  (ref, punto) => cercaDe(ref.watch(buscadorLugaresProvider), punto),
);

/// «Mandas comida», «Mandas un paquete».
String mandasTexto(String tipo) => switch (tipo) {
  'Paquete' => 'Mandas un paquete',
  'Otro' => 'Mandas otra cosa',
  _ => 'Mandas ${tipo.toLowerCase()}',
};

/// Quién recibe y su teléfono.
class DatosDeQuien extends StatelessWidget {
  const new({
    required this.domicilio,
    required this.recibe,
    required this.telefono,
    required this.conErrores,
    required this.alCambiar,
    super.key,
  });

  final DomicilioEscrito domicilio;
  final TextEditingController recibe;
  final TextEditingController telefono;
  final bool conErrores;

  /// Hace el cambio y lo deja guardado.
  final void Function(VoidCallback cambio) alCambiar;

  @override
  Widget build(BuildContext context) {
    final d = domicilio;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Campo(
          claveCampo: const Key('campo-recibe'),
          etiqueta: 'Nombre',
          controlador: recibe,
          icono: Icons.person,
          mayusculas: TextCapitalization.words,
          accion: TextInputAction.next,
          error: conErrores ? d.errorRecibe : null,
          alCambiar: (t) => alCambiar(() => d.recibe = t),
        ),
        const SizedBox(height: Medidas.sm),
        Campo(
          claveCampo: const Key('campo-telefono-recibe'),
          etiqueta: 'Su teléfono',
          controlador: telefono,
          icono: Icons.call,
          teclado: TextInputType.phone,
          error: conErrores ? d.errorTelefono : null,
          alCambiar: (t) => alCambiar(() => d.telefono = t),
        ),
        const SizedBox(height: Medidas.sm),
        const Nota(
          texto:
              'Solo lo ve el conductor que elijas. Se borra a los pocos días.',
          icono: Icons.lock,
        ),
      ],
    );
  }
}

/// Si se le cobra algo a quien recibe, y cuánto.
class DatosDeCobro extends StatelessWidget {
  const new({
    required this.domicilio,
    required this.cobro,
    required this.cobroMax,
    required this.conErrores,
    required this.alCambiar,
    super.key,
  });

  final DomicilioEscrito domicilio;
  final TextEditingController cobro;

  /// null: no se sabe.
  final int? cobroMax;
  final bool conErrores;
  final void Function(VoidCallback cambio) alCambiar;

  @override
  Widget build(BuildContext context) {
    final d = domicilio;
    final max = cobroMax;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilaInterruptor(
          key: const Key('cobrar-al-entregar'),
          titulo: 'Cobrar al entregar',
          detalle: 'El conductor le cobra y te trae el dinero',
          valor: d.cobrar,
          relleno: EdgeInsets.zero,
          alCambiar: (si) => alCambiar(() => d.cobrar = si),
        ),
        if (d.cobrar) ...[
          const SizedBox(height: Medidas.m),
          Campo(
            claveCampo: const Key('campo-cobro'),
            etiqueta: max == null
                ? '¿Cuánto le cobra? En CUP'
                : '¿Cuánto le cobra? Hasta ${precioTexto(max.toDouble())} CUP',
            controlador: cobro,
            icono: Icons.payments,
            teclado: TextInputType.number,
            // Pasarse se dice al momento; que falte, al seguir.
            error: conErrores || d.pasa(max) ? d.errorCobro(max) : null,
            alCambiar: (t) => alCambiar(() => d.cobro = t),
          ),
        ],
      ],
    );
  }
}

/// Con todo puesto: qué verán los conductores antes de que elija, y de quién es el trato.
class AntesDeMandar extends ConsumerWidget {
  const new({required this.entrega, super.key});

  final LatLng entrega;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cerca = ref.watch(cercaDeProvider(entrega)).value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Nota(
          key: const Key('lo-que-ven'),
          texto:
              'Antes de que elijas, los conductores ven '
              '${cerca == null ? 'más o menos por dónde se entrega' : 'que se entrega por «$cerca»'}, '
              'qué es y cuánto cobrar. El nombre, el teléfono y el sitio exacto, solo el que elijas.',
          icono: Icons.visibility,
        ),
        const SizedBox(height: Medidas.sm),
        const Nota(
          texto: 'La mercancía y el dinero son un trato entre ustedes. La app no responde por ellos.',
          icono: Icons.handshake,
        ),
      ],
    );
  }
}

/// «No se puede llevar», con lo que se puso en control.
class NoSeLlevaPantalla extends StatelessWidget {
  const new({required this.lista, super.key});

  final List<FichaDomicilio> lista;

  static void abrir(BuildContext context, List<FichaDomicilio> lista) =>
      Navigator.of(context)
          .push<void>(
            MaterialPageRoute(builder: (_) => NoSeLlevaPantalla(lista: lista)),
          )
          .ignore();

  @override
  Widget build(BuildContext context) => PantallaConPie(
    enBarra: true,
    cabecera: const Cabecera(
      titulo: 'No se puede llevar',
      accion: BotonAyuda(guia: guiaDomicilio, vidrio: false),
    ),
    porPartes: [
      ListaPorPartes<FichaDomicilio>(
        filas: lista,
        clave: (f) => f.nombre,
        tarjeta: const EdgeInsets.symmetric(vertical: Medidas.xs),
        fila: (_, f, i) => FilaAccion(
          key: i == 0 ? const Key('lo-que-no') : null,
          icono: iconoDeClave(f.icono),
          titulo: f.nombre,
          detalle: f.dato,
          flecha: false,
          alPulsar: null,
        ),
        fin: const Padding(
          padding: EdgeInsets.only(top: Medidas.sm),
          child: Nota(
            texto: 'Si dudas, pregúntale al conductor antes de recoger.',
            icono: Icons.info,
          ),
        ),
      ),
    ],
    pie: [
      Boton(
        key: const Key('volver-al-pedido'),
        texto: 'Volver al pedido',
        icono: Icons.check,
        alPulsar: () => Navigator.of(context).pop(),
      ),
    ],
  );
}
