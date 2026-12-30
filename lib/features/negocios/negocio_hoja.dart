import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/inicio/piezas_inicio.dart'
    show EnlaceCorto;
import 'package:soliciviajemoto/features/negocios/catalogo_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/ficha_negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/negocios_pantalla.dart'
    show EstadoNegocio;
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart'
    show sinRedPara;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show letraMuyGrande;

/// El negocio tocado, en la hoja del inicio: lo justo para decidir, y a un toque su ficha entera. Con lo de la búsqueda se
/// ve al momento; el teléfono y lo que vende se piden una vez, como al abrir la ficha.
class TarjetaNegocio extends ConsumerStatefulWidget {
  const new({
    required this.negocio,
    required this.alCerrar,
    super.key,
    this.desde,
    this.puedePedir = true,
  });

  final Negocio negocio;
  final VoidCallback alCerrar;

  /// Desde dónde se mide la distancia.
  final LatLng? desde;

  /// Con un pedido abierto no se empieza otro.
  final bool puedePedir;

  @override
  ConsumerState<TarjetaNegocio> createState() => _TarjetaNegocioState();
}

class _TarjetaNegocioState extends ConsumerState<TarjetaNegocio>
    with FichaDeNegocio {
  @override
  Negocio get negocio => widget.negocio;

  @override
  void initState() {
    super.initState();
    apuntar('visita');
    unawaited(cargar());
  }

  /// Lo guardado sin internet se vuelve a pedir allí: pudo volver la red.
  void _verFicha() => NegocioPantalla.abrir(
    context,
    negocio,
    desde: widget.desde,
    traida: de == null ? ficha : null,
    visitado: true,
  );

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final ficha = this.ficha;
    final n = ficha ?? negocio;
    final ahora = ref.read(relojProvider)();
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final listas = ref.watch(listasNegociosProvider);
    final tenue = TextStyle(fontSize: Letra.pequeno, color: p.tenue);
    final abre = de == null && !n.horario.abierto(ahora)
        ? n.horario.proximaApertura(ahora, de24: de24)
        : null;
    final cabeza = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Medidas.xs,
            children: [
              Semantics(
                header: true,
                liveRegion: true,
                child: Text(
                  n.nombre,
                  key: const Key('titulo-negocio'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (!borrado)
                EstadoNegocio(n, desde: widget.desde, viejo: de != null),
              if (abre != null && !borrado) Text(abre, style: tenue),
            ],
          ),
        ),
        const SizedBox(width: Medidas.s),
        BotonRedondo(
          key: const Key('cerrar-negocio'),
          icono: Icons.close,
          descripcion: 'Cerrar',
          alPulsar: widget.alCerrar,
        ),
      ],
    );
    if (borrado) {
      return _columna([
        cabeza,
        const Nota(
          key: Key('negocio-no-esta'),
          texto: 'Este negocio ya no está.',
          icono: Icons.storefront,
          tono: TonoNota.aviso,
        ),
      ]);
    }
    final telefono = ficha?.telefono;
    final aDomicilio = widget.puedePedir && conDomicilio;
    final principal = cargando
        ? const SizedBox(
            height: Medidas.altoControl,
            child: Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Trayendo la ficha',
              ),
            ),
          )
        : aDomicilio
        ? Boton(
            key: const Key('pedir-domicilio-negocio'),
            texto: 'Pedir a domicilio',
            icono: Icons.inventory_2,
            alPulsar: () => pedirDomicilio(ficha!),
          )
        : telefono != null
        ? Boton(
            key: const Key('llamar-negocio'),
            texto: 'Llamar',
            icono: Icons.call,
            alPulsar: () => llamar(telefono),
          )
        : ficha == null
        ? Boton(
            key: const Key('reintentar-ficha'),
            texto: 'Reintentar',
            icono: Icons.refresh,
            tipo: TipoBoton.tonal,
            alPulsar: cargar,
          )
        : null;
    // Lo que vende. Sin ficha, lo que trajo la búsqueda.
    final articulos = [
      ...(ficha == null ? [?n.articulo] : ficha.articulos).take(2),
    ];
    final queEs = n.descripcion ?? listas.categoria(n.categoria)?.nombre;
    final vende = [
      if (articulos.isEmpty && queEs != null)
        Text(queEs, maxLines: 2, overflow: TextOverflow.ellipsis, style: tenue),
      for (final a in articulos)
        // El precio baja de renglón si no cabe al lado.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: Medidas.s,
          children: [
            Text(
              a.nombre,
              style: const TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              a.hay ? a.precioDicho(ahora, listas.diasPrecio) : 'Agotado',
              style: TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: FontWeight.w700,
                color: a.hay ? p.primarioTexto : p.tenue,
              ),
            ),
          ],
        ),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: Medidas.m,
        children: [
          if (ficha != null && ficha.cuantosArticulos > 0)
            EnlaceCorto(
              key: const Key('ver-todo'),
              texto: ficha.cuantosArticulos == 1
                  ? 'Lo que vende'
                  : 'Ver los ${ficha.cuantosArticulos}',
              alPulsar: () => CatalogoPantalla.abrir(context, ficha),
            ),
          EnlaceCorto(
            key: const Key('ver-ficha-negocio'),
            texto: 'Ver su ficha',
            alPulsar: _verFicha,
          ),
        ],
      ),
    ];
    final aviso = de != null
        ? Nota(
            key: const Key('ficha-guardada'),
            texto:
                'Sin internet. Esto es ${deCuandoTexto(de!, ahora, de24: de24)} y puede haber cambiado.',
            icono: Icons.cloud_off,
            tono: TonoNota.aviso,
          )
        : ficha == null && fallo != null
        ? Nota(
            key: const Key('fallo-ficha'),
            texto: sinRedPara(fallo!)
                ? 'Sin internet: falta su teléfono.'
                : 'No se pudo traer la ficha.',
            icono: sinRedPara(fallo!) ? Icons.cloud_off : Icons.error,
            tono: TonoNota.aviso,
          )
        : null;
    final acciones = Wrap(
      alignment: WrapAlignment.spaceEvenly,
      spacing: Medidas.m,
      runSpacing: Medidas.sm,
      children: [
        if (telefono != null && aDomicilio)
          AccionNegocio(
            key: const Key('llamar-negocio'),
            icono: Icons.call,
            texto: 'Llamar',
            tono: TonoRedondo.exito,
            alPulsar: () => llamar(telefono),
          ),
        if (ficha?.whatsapp case final numero?)
          AccionNegocio(
            key: const Key('whatsapp-negocio'),
            icono: Icons.chat,
            texto: 'WhatsApp',
            alPulsar: () => escribirWhatsapp(numero),
          ),
        AccionNegocio(
          key: const Key('como-llegar-negocio'),
          icono: Icons.directions,
          texto: 'Cómo llegar',
          alPulsar: () => comoLlegar(n),
        ),
      ],
    );
    // Con la letra muy grande, el botón primero: debajo se saldría de la vista.
    return _columna(
      letraMuyGrande(context)
          ? [cabeza, ?principal, ?aviso, ...vende, acciones]
          : [cabeza, ?aviso, ...vende, ?principal, acciones],
    );
  }

  static Widget _columna(List<Widget> hijos) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Medidas.s,
    children: hijos,
  );
}
