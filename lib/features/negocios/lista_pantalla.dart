import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/negocios/catalogo_hojas.dart';
import 'package:soliciviajemoto/features/negocios/lista.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart' show precioTexto;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart' show abrirFuera;
import 'package:soliciviajemoto/features/pedidos/telefono.dart';

/// «Vaciar» y quitar no preguntan: se deshace durante 6 segundos.
void avisarDeshacer(
  BuildContext context,
  MiListaControl control,
  MiLista antes,
  String texto,
) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      content: Text(texto),
      duration: const Duration(seconds: 6),
      persist: false,
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () => control.restaurar(antes),
      ),
    ),
  );

/// − cuántos +, de un artículo que está en la lista.
class CuantosVan extends StatelessWidget {
  const new({
    required this.articulo,
    required this.cantidad,
    required this.etiqueta,
    required this.alCantidad,
    super.key,
  });

  final Articulo articulo;
  final int cantidad;
  final String etiqueta;
  final ValueChanged<int> alCantidad;

  @override
  Widget build(BuildContext context) {
    final clave = claveArticulo(articulo);
    final puesto = cantidad > 0;
    // Con cero solo se ve el «+», en el mismo sitio y con el mismo alto.
    Widget siPuesto(Widget hijo) => Visibility(
      visible: puesto,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: hijo,
    );
    return Padding(
      padding: const EdgeInsets.only(top: Medidas.xs),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Medidas.s,
        children: [
          siPuesto(
            Text(
              etiqueta,
              style: const TextStyle(
                fontSize: Letra.pequeno,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              siPuesto(
                BotonRedondo(
                  key: Key('menos-$clave'),
                  icono: Icons.remove,
                  descripcion: 'Uno menos de ${articulo.nombre}',
                  alPulsar: () => alCantidad(cantidad - 1),
                ),
              ),
              siPuesto(
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Medidas.sm),
                  child: Text(
                    '$cantidad',
                    style: const TextStyle(
                      fontSize: Letra.cuerpo,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              BotonRedondo(
                key: Key(puesto ? 'mas-$clave' : 'poner-$clave'),
                icono: Icons.add,
                descripcion: puesto
                    ? 'Uno más de ${articulo.nombre}'
                    : 'Poner ${articulo.nombre} en mi lista',
                alPulsar: () => alCantidad(cantidad + 1),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// NE5 · Mi lista: se manda escrita al negocio. No es una compra.
class MiListaPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  static void abrir(BuildContext context) => Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => const MiListaPantalla()))
      .ignore();

  @override
  ConsumerState<MiListaPantalla> createState() => _MiListaPantallaState();
}

class _MiListaPantallaState extends ConsumerState<MiListaPantalla> {
  @override
  void initState() {
    super.initState();
    unawaited(Future(() => ref.read(miListaProvider.notifier).cargar()));
  }

  Future<void> _mandar(Negocio n, String texto, {required bool sms}) async {
    final abierto = await preguntar(context, ref, n, texto, sms: sms);
    if (!abierto || !mounted) return;
    final mandada = await abrirYaMandaste(context);
    if (!mounted || mandada == null) return;
    if (!mandada) return _mandar(n, texto, sms: sms);
    ref.read(miListaProvider.notifier).vaciar();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    const cabecera = Cabecera(
      titulo: 'Mi lista',
      accion: BotonAyuda(guia: guiaMiLista, vidrio: false),
    );
    final encendido = ref.watch(funcionesProvider.select((f) => f.negocios));
    final lista = ref.watch(miListaProvider);
    final n = lista.negocio;
    final dias = ref.watch(listasNegociosProvider.select((l) => l.diasPrecio));
    final tope = ref.watch(listasNegociosProvider.select((l) => l.listaMax));
    final cobroMax = ref.watch(
      funcionesProvider.select((f) => f.domicilio?.cobroMax),
    );
    if (!encendido || n == null) {
      return PantallaConPie(
        cabecera: cabecera,
        cuerpo: [
          MensajeCentrado(
            key: const Key('lista-vacia'),
            icono: Icons.list_alt,
            titulo: encendido ? 'Tu lista está vacía' : yaNoEsta,
            detalle: encendido
                ? 'Toca «+» en lo que vende un negocio y se pone aquí.'
                : null,
          ),
        ],
        pie: [
          Boton(
            texto: 'Volver',
            icono: Icons.arrow_back,
            alPulsar: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }
    final ahora = ref.read(relojProvider)();
    final total = totalDe(lista.lineas, ahora, dias);
    final mensaje = mensajeLista(lista.lineas, total: total);
    final domicilio =
        sePideDomicilio(ref.watch, n) && notaDomicilio(lista.lineas) != null;
    final control = ref.read(miListaProvider.notifier);
    final porWhatsapp = n.whatsapp != null;
    const hueco = SizedBox(height: Medidas.sm);
    return PantallaConPie(
      cabecera: cabecera,
      enBarra: true,
      porPartes: [
        SliverToBoxAdapter(
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Medidas.s,
            children: [
              Text(
                n.nombre,
                style: const TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                ),
              ),
              TextButton.icon(
                key: const Key('vaciar-lista'),
                icon: const Icon(Icons.delete),
                label: const Text('Vaciar'),
                onPressed: () {
                  control.vaciar();
                  avisarDeshacer(context, control, lista, 'Lista vaciada');
                },
              ),
            ],
          ),
        ),
        ListaPorPartes<Linea>(
          filas: lista.lineas,
          clave: (l) => claveArticulo(l.articulo),
          tarjeta: const EdgeInsets.symmetric(vertical: Medidas.xs),
          separador: Divider(
            height: 1,
            thickness: 1,
            indent: Medidas.m,
            endIndent: Medidas.m,
            color: Paleta.de(context).borde,
          ),
          fila: (_, l, _) => _FilaLinea(
            l,
            dias: dias,
            alCantidad: (c) {
              control.poner(n, l.articulo, c, tope: tope);
              if (c == 0) {
                avisarDeshacer(context, control, lista, 'Quitado de tu lista');
              }
            },
          ),
        ),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              hueco,
              Wrap(
                key: const Key('total-lista'),
                alignment: WrapAlignment.spaceBetween,
                spacing: Medidas.s,
                children: [
                  Text(
                    total == null ? 'Total' : 'Total aproximado',
                    style: const TextStyle(fontSize: Letra.cuerpo),
                  ),
                  Text(
                    total == null
                        ? 'Pregunta el total'
                        : '${precioTexto(total.toDouble())} CUP',
                    style: const TextStyle(
                      fontSize: Letra.cuerpo,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              hueco,
              const Nota(
                texto:
                    'No es una compra: se le paga al negocio, y él te dice si hay. Se abre el mensaje escrito y tú lo envías.',
                icono: Icons.info,
              ),
              if (domicilio &&
                  total != null &&
                  cobroMax != null &&
                  total > cobroMax) ...[
                hueco,
                Nota(
                  key: const Key('pasa-del-cobro'),
                  texto:
                      'Pasa de ${precioTexto(cobroMax.toDouble())} CUP: no se puede cobrar al entregar. Págale antes al negocio.',
                  icono: Icons.error,
                  tono: TonoNota.aviso,
                ),
              ],
              if (porWhatsapp && n.telefono != null)
                EnlaceAccion(
                  key: const Key('lista-por-sms'),
                  texto: 'Sin internet: mandar por SMS (gasta saldo)',
                  icono: Icons.sms,
                  alPulsar: () => _mandar(n, mensaje, sms: true),
                ),
              if (n.telefono case final numero?)
                EnlaceAccion(
                  key: const Key('lista-llamar'),
                  texto: 'Llamar',
                  icono: Icons.call,
                  alPulsar: () => abrirFuera(
                    context,
                    ref.read(telefonoProvider).llamar(numero),
                    siNo: 'No se pudo abrir. Marca tú al $numero.',
                  ).ignore(),
                ),
            ],
          ),
        ),
      ],
      pie: [
        if (porWhatsapp || n.telefono != null)
          Boton(
            key: const Key('mandar-lista'),
            texto: porWhatsapp ? 'Mandar por WhatsApp' : 'Mandar por SMS',
            icono: porWhatsapp ? Icons.chat : Icons.sms,
            alPulsar: () => _mandar(n, mensaje, sms: !porWhatsapp),
          ),
        if (domicilio) ...[
          const SizedBox(height: Medidas.s),
          Boton(
            key: const Key('pedir-lista-domicilio'),
            texto: 'Pedir a domicilio',
            icono: Icons.inventory_2,
            tipo: TipoBoton.tonal,
            alPulsar: () => pedirDomicilioDe(context, ref, n, lista.lineas),
          ),
        ],
      ],
    );
  }
}

class _FilaLinea extends ConsumerWidget {
  const new(this.linea, {required this.dias, required this.alCantidad});

  final Linea linea;
  final int dias;
  final ValueChanged<int> alCantidad;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final ahora = ref.read(relojProvider)();
    final (:articulo, :cantidad) = linea;
    final precio = articulo.precioAl(ahora, dias);
    final suelto = [
      articulo.precioDicho(ahora, dias),
      ?articulo.unidad,
    ].join(' ');
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Medidas.m,
        vertical: Medidas.s,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: Medidas.s,
            children: [
              Text(
                articulo.nombre,
                style: const TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (precio != null && !articulo.desde && !articulo.acordar)
                Text(
                  '${precioTexto((precio * cantidad).toDouble())} CUP',
                  style: TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w700,
                    color: p.primarioTexto,
                  ),
                ),
            ],
          ),
          Text(
            articulo.hay ? suelto : 'Agotado · $suelto',
            style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
          ),
          CuantosVan(
            articulo: articulo,
            cantidad: cantidad,
            etiqueta: '¿Cuántos?',
            alCantidad: alCantidad,
          ),
        ],
      ),
    );
  }
}
