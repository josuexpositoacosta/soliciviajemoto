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
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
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

/// Paso 1, bajo el trayecto: qué se lleva, cuánto ocupa y qué es.
class PasoQue extends StatelessWidget {
  const new({
    required this.borrador,
    required this.listas,
    required this.nota,
    required this.referencia,
    required this.conErrores,
    required this.alCambiar,
    super.key,
  });

  final Borrador borrador;
  final ListasDomicilio listas;
  final TextEditingController nota;
  final TextEditingController referencia;
  final bool conErrores;

  /// Hace el cambio y lo deja guardado.
  final void Function(VoidCallback cambio) alCambiar;

  @override
  Widget build(BuildContext context) {
    final d = borrador.domicilio;
    const hueco = SizedBox(height: Medidas.m);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Fichas(
          key: const Key('fichas-tipo'),
          pregunta: '¿Qué se lleva?',
          fichas: [
            for (final t in listas.tipos)
              ChipOpcion(
                key: Key('que-${t.nombre}'),
                texto: t.nombre,
                icono: d.tipo == t.nombre ? Icons.check : iconoDeClave(t.icono),
                seleccionado: d.tipo == t.nombre,
                alPulsar: () => alCambiar(
                  () => d
                    ..tipo = t.nombre
                    ..icono = t.icono ?? claveOtros,
                ),
              ),
          ],
        ),
        hueco,
        _Fichas(
          pregunta: '¿Cuánto ocupa?',
          fichas: [
            for (final t in listas.tamanos)
              ChipOpcion(
                key: Key('ocupa-$t'),
                texto: t,
                icono: d.tamano == t ? Icons.check : null,
                seleccionado: d.tamano == t,
                alPulsar: () => alCambiar(() => d.tamano = t),
              ),
          ],
        ),
        hueco,
        Campo(
          claveCampo: const Key('campo-que-es'),
          etiqueta: 'Di qué es (opcional)',
          controlador: nota,
          icono: Icons.edit_note,
          pista: 'Dos pares de zapatos',
          mayusculas: TextCapitalization.sentences,
          error: conErrores ? borrador.errorNota : null,
          alCambiar: (t) => alCambiar(() => borrador.nota = t),
        ),
        hueco,
        Campo(
          claveCampo: const Key('campo-referencia'),
          etiqueta: '¿Cómo se llega a la recogida? (opcional)',
          controlador: referencia,
          icono: Icons.place,
          pista: 'Frente a la farmacia',
          mayusculas: TextCapitalization.sentences,
          error: conErrores ? borrador.errorReferencia : null,
          alCambiar: (t) => alCambiar(() => borrador.referencia = t),
        ),
        const SizedBox(height: Medidas.s),
        const Nota(
          key: Key('sin-datos-de-nadie'),
          texto: 'Esto lo ven todos los conductores: no pongas teléfonos ni nombres.',
          icono: Icons.visibility,
        ),
      ],
    );
  }
}

/// Una pregunta y sus opciones en una fila que se desplaza.
class _Fichas extends StatelessWidget {
  const new({required this.pregunta, required this.fichas, super.key});

  final String pregunta;
  final List<Widget> fichas;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Pregunta(pregunta),
      const SizedBox(height: Medidas.s),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(spacing: Medidas.s, children: fichas),
      ),
    ],
  );
}

class _Pregunta extends StatelessWidget {
  const new(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Text(
    texto,
    style: const TextStyle(
      fontSize: Letra.cuerpo,
      fontWeight: FontWeight.w700,
    ),
  );
}

/// Paso 2: quién recibe, si se le cobra algo y quién paga el envío.
class PasoQuien extends StatelessWidget {
  const new({
    required this.domicilio,
    required this.recibe,
    required this.telefono,
    required this.cobro,
    required this.cobroMax,
    required this.conErrores,
    required this.alCambiar,
    super.key,
  });

  final DomicilioEscrito domicilio;
  final TextEditingController recibe;
  final TextEditingController telefono;
  final TextEditingController cobro;

  /// 0: no se puede cobrar. null: no se sabe.
  final int? cobroMax;
  final bool conErrores;
  final void Function(VoidCallback cambio) alCambiar;

  @override
  Widget build(BuildContext context) {
    final d = domicilio;
    final max = cobroMax;
    const hueco = SizedBox(height: Medidas.m);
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
        hueco,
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
          texto: 'Solo lo ve el conductor que elijas. Se borra a los pocos días.',
          icono: Icons.lock,
        ),
        hueco,
        if (max != 0) ...[
          Tarjeta(
            child: Column(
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
                  hueco,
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
            ),
          ),
          hueco,
        ],
        const _Pregunta('¿Quién paga el envío al conductor?'),
        const SizedBox(height: Medidas.s),
        Segmentado<PagaEnvio>(
          key: const Key('quien-paga'),
          valor: d.paga,
          opciones: const [
            (valor: PagaEnvio.manda, texto: 'Yo', icono: Icons.person),
            (
              valor: PagaEnvio.recibe,
              texto: 'Quien recibe',
              icono: Icons.group,
            ),
          ],
          alCambiar: (p) => alCambiar(() => d.paga = p),
        ),
      ],
    );
  }
}

/// Paso 3: todo junto, y qué verán los conductores antes de que elija.
class PasoRevisar extends StatelessWidget {
  const new({required this.borrador, required this.listas, super.key});

  final Borrador borrador;
  final ListasDomicilio listas;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final d = borrador.domicilio.listo;
    final nota = borrador.nota.trim();
    final cerca = d.cerca;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tarjeta(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(iconoDeClave(d.icono), size: 32, color: p.primarioTexto),
                  const SizedBox(width: Medidas.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          nota.isEmpty ? d.tipo : nota,
                          style: const TextStyle(
                            fontSize: Letra.grande,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          nota.isEmpty ? d.tamano : '${d.tipo} · ${d.tamano}',
                          style: TextStyle(
                            fontSize: Letra.pequeno,
                            color: p.tenue,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: Medidas.l),
              Ruta(
                recogidaEtiqueta: 'Se recoge en',
                recogida: borrador.direccion ?? 'El punto que marcaste',
                destinoEtiqueta: 'Se entrega a',
                destino: '${borrador.destino.trim()} · ${d.recibe}',
              ),
            ],
          ),
        ),
        const SizedBox(height: Medidas.sm),
        CuentasDomicilio(d, precio: 'lo eliges tú'),
        const SizedBox(height: Medidas.sm),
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
          texto:
              'La mercancía y el dinero son un trato entre ustedes. La app no responde por ellos.',
          icono: Icons.handshake,
        ),
        if (listas.noSeLleva.isNotEmpty)
          EnlaceAccion(
            key: const Key('lo-que-no'),
            texto: 'Lo que no se puede llevar',
            icono: Icons.block,
            alPulsar: () => NoSeLlevaPantalla.abrir(context, listas.noSeLleva),
          ),
      ],
    );
  }
}

/// Cuánto se le cobra a quien recibe y quién paga el envío. Lo ve quien manda.
class CuentasDomicilio extends StatelessWidget {
  const new(this.domicilio, {super.key, this.precio});

  final Domicilio domicilio;

  /// Lo que se dice del precio del envío, si aún no hay ofertas.
  final String? precio;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final nombre = primerNombre(domicilio.recibe ?? 'quien recibe');
    final cobro = domicilio.cobro;
    final yo = domicilio.paga == PagaEnvio.manda;
    const linea = Divider(height: Medidas.l);
    Widget cuenta(String que, String cuanto, {TextStyle? estilo}) =>
        MergeSemantics(
          // Con la letra grande la cantidad baja a otra línea.
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Medidas.sm,
            children: [
              Text(
                que,
                style: TextStyle(
                  fontSize: Letra.cuerpo,
                  color: estilo == null ? p.tenue : p.texto,
                ),
              ),
              Text(
                cuanto,
                style:
                    estilo ??
                    const TextStyle(
                      fontSize: Letra.cuerpo,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
        );
    return Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          cuenta(
            'Le cobra a $nombre',
            cobro == null ? 'nada' : '${precioTexto(cobro.toDouble())} CUP',
            estilo: cobro == null
                ? null
                : Letra.titular(Letra.titulo, color: p.primarioTexto),
          ),
          linea,
          cuenta(
            yo ? 'El envío lo pagas' : 'El envío lo paga',
            yo ? 'tú' : nombre,
          ),
          if (precio case final precio?) ...[
            linea,
            cuenta('Precio del envío', precio),
          ],
        ],
      ),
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
