/// Las hojas del catálogo y de «Mi lista», y lo que las dos hacen: preguntar al negocio y pedir a domicilio.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/negocios/lista.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_codigo.dart' show numeroConPais;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart' show abrirFuera;
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Una hoja de abajo que se desplaza si la letra es grande. Devuelve lo que se eligió.
Future<T?> abrirHoja<T>(
  BuildContext context,
  List<Widget> Function(BuildContext hoja) hijos,
) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (hoja) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(Medidas.m, 0, Medidas.m, Medidas.m),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: hijos(hoja),
    ),
  ),
);

Widget _titulo(BuildContext context, String texto) => Semantics(
  header: true,
  child: Text(texto, style: Theme.of(context).textTheme.titleLarge),
);

/// Se lleva a domicilio desde [n]: con la función encendida y yendo de cliente.
/// [leer]: `ref.watch` al pintar, `ref.read` al tocar.
bool sePideDomicilio(T Function<T>(ProviderListenable<T>) leer, Negocio n) {
  final encendido = leer(funcionesProvider.select((f) => f.domicilio != null));
  final cliente = leer(
    perfilProvider.select((v) => v.value?.rol != Rol.conductor),
  );
  return n.domicilios && encendido && cliente;
}

/// Abre WhatsApp o los mensajes con [texto] escrito. La app no manda nada. false si no se pudo.
Future<bool> preguntar(
  BuildContext context,
  WidgetRef ref,
  Negocio n,
  String texto, {
  required bool sms,
}) async {
  final numero = (sms ? n.telefono : n.whatsapp)!;
  final abriendo = sms
      ? ref.read(telefonoProvider).sms(numero, texto)
      : ref.read(telefonoPagoProvider).whatsapp(numeroConPais(numero), texto);
  await ref.read(porMandarProvider).apuntar(n.id, 'llamada');
  if (!context.mounted) return false;
  await abrirFuera(
    context,
    abriendo,
    siNo: sms
        ? 'No se pudieron abrir los mensajes. Su número es el $numero.'
        : 'No se pudo abrir WhatsApp. Prueba por SMS. Su número es el $numero.',
  );
  return abriendo;
}

/// Un domicilio con la recogida en el negocio y lo marcado en la nota. Lo demás lo dice quien pide.
void pedirDomicilioDe(
  BuildContext context,
  WidgetRef ref,
  Negocio n,
  List<Linea> lineas,
) {
  final nota = notaDomicilio(lineas);
  if (nota != null && !nota.cabe) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'No cabe todo en la nota. Mándale también la lista al negocio.',
        ),
      ),
    );
  }
  pedirCon(context, ref, (b) {
    b
      ..pideDomicilio = true
      ..recogerEn(n.punto, direccion: n.direccion)
      ..referencia = n.nombre;
    if (nota != null) b.nota = nota.nota;
  });
}

/// Lo que se puede hacer con un artículo.
enum AccionArticulo { poner, whatsapp, sms, domicilio, denunciar }

/// Un artículo: su precio, lo que dice de él y cómo preguntar.
Future<AccionArticulo?> abrirArticulo(
  BuildContext context,
  WidgetRef ref,
  Negocio n,
  Articulo a, {
  required int dias,
  required bool enLista,
  required bool domicilio,
  required bool denunciable,
}) {
  final ahora = ref.read(relojProvider)();
  final fecha = a.fechaDicha(ahora, dias);
  return abrirHoja<AccionArticulo>(context, (hoja) {
    final p = Paleta.de(hoja);
    Widget boton(
      AccionArticulo accion,
      String texto,
      IconData icono, {
      TipoBoton tipo = TipoBoton.tonal,
    }) => Padding(
      padding: const EdgeInsets.only(top: Medidas.s),
      child: Boton(
        key: Key('articulo-${accion.name}'),
        texto: texto,
        icono: icono,
        tipo: tipo,
        alPulsar: () => Navigator.of(hoja).pop(accion),
      ),
    );
    return [
      _titulo(hoja, a.nombre),
      const SizedBox(height: Medidas.s),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Medidas.s,
        runSpacing: Medidas.xs,
        children: [
          Text(
            a.precioDicho(ahora, dias),
            style: Letra.titular(Letra.grande, color: p.primarioTexto),
          ),
          if (!a.servicio)
            Etiqueta(
              texto: a.hay ? 'Hay' : 'Agotado',
              icono: a.hay ? Icons.check : Icons.block,
              tono: a.hay ? Tono.exito : Tono.neutro,
            ),
        ],
      ),
      if (a.unidad case final unidad?)
        Text(
          unidad,
          style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
        ),
      const SizedBox(height: Medidas.s),
      Text(
        [?a.detalle, if (fecha != null) 'Precio $fecha.'].join(' '),
        style: const TextStyle(fontSize: Letra.cuerpo),
      ),
      if (a.hay && !enLista)
        EnlaceAccion(
          key: const Key('articulo-poner'),
          texto: 'Poner en mi lista',
          icono: Icons.playlist_add,
          alPulsar: () => Navigator.of(hoja).pop(AccionArticulo.poner),
        ),
      const Nota(
        texto:
            'El precio y si hay los dice el negocio. Se le paga a él, no a la app.',
        icono: Icons.info,
      ),
      if (n.whatsapp != null)
        boton(
          AccionArticulo.whatsapp,
          'Preguntar por WhatsApp',
          Icons.chat,
          tipo: TipoBoton.primario,
        ),
      if (n.telefono != null)
        boton(AccionArticulo.sms, 'Preguntar por SMS', Icons.sms),
      if (domicilio && a.hay && !a.servicio)
        boton(
          AccionArticulo.domicilio,
          'Pedir a domicilio',
          Icons.inventory_2,
        ),
      if (denunciable)
        EnlaceAccion(
          key: const Key('articulo-denunciar'),
          texto: 'Denunciar este artículo',
          icono: Icons.flag,
          alPulsar: () => Navigator.of(hoja).pop(AccionArticulo.denunciar),
        ),
    ];
  });
}

/// «Ya tienes una lista» de otro negocio: true, borrarla; false, verla; null, dejarlo.
Future<bool?> abrirOtraLista(BuildContext context, MiLista lista) =>
    abrirHoja<bool>(
      context,
      (hoja) => [
        _titulo(hoja, 'Ya tienes una lista'),
        const SizedBox(height: Medidas.s),
        Text(
          'Es de ${lista.negocio!.nombre}. Cada lista es de un solo negocio: si empiezas una aquí, se borra la otra.',
          style: const TextStyle(fontSize: Letra.cuerpo),
        ),
        const SizedBox(height: Medidas.sm),
        Boton(
          key: const Key('ver-la-otra-lista'),
          texto: 'Ver la que tengo',
          icono: Icons.list_alt,
          alPulsar: () => Navigator.of(hoja).pop(false),
        ),
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('borrar-la-otra-lista'),
          texto: 'Borrarla y empezar aquí',
          icono: Icons.delete,
          tipo: TipoBoton.tonal,
          alPulsar: () => Navigator.of(hoja).pop(true),
        ),
      ],
    );

/// La app no puede saber si el mensaje salió: lo pregunta. true, ya salió; false, abrirlo otra vez.
Future<bool?> abrirYaMandaste(BuildContext context) => abrirHoja<bool>(
  context,
  (hoja) => [
    _titulo(hoja, '¿Ya mandaste la lista?'),
    const SizedBox(height: Medidas.s),
    const Text(
      'Se abrió con la lista escrita. Allí falta tocar «enviar».',
      style: TextStyle(fontSize: Letra.cuerpo),
    ),
    const SizedBox(height: Medidas.sm),
    Boton(
      key: const Key('ya-la-mande'),
      texto: 'Sí, ya la mandé',
      icono: Icons.check,
      alPulsar: () => Navigator.of(hoja).pop(true),
    ),
    const SizedBox(height: Medidas.s),
    Boton(
      key: const Key('abrirlo-otra-vez'),
      texto: 'No, volver a abrirlo',
      icono: Icons.refresh,
      tipo: TipoBoton.tonal,
      alPulsar: () => Navigator.of(hoja).pop(false),
    ),
  ],
);
