import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/conductores/numeros_ficha.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/sitio.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart'
    show primerNombre;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';

/// Lo que se tocó en el mapa, con su botón de cerrar.
class _Cabeza extends StatelessWidget {
  const new({
    required this.icono,
    required this.tono,
    required this.titulo,
    required this.detalle,
    required this.alCerrar,
    this.claveDetalle = const Key('detalle-tarjeta'),
  });

  final Key claveDetalle;
  final IconData icono;
  final Tono tono;
  final String titulo;
  final String detalle;
  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      IconoCirculo(icono: icono, tono: tono),
      const SizedBox(width: Medidas.sm),
      Expanded(
        child: Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titulo,
                key: const Key('titulo-tarjeta'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: Medidas.xxs),
              Text(
                detalle,
                key: claveDetalle,
                style: TextStyle(
                  fontSize: Letra.pequeno,
                  color: Paleta.de(context).tenue,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(width: Medidas.s),
      BotonRedondo(
        key: const Key('cerrar-tarjeta'),
        icono: Icons.close,
        descripcion: 'Cerrar',
        alPulsar: alCerrar,
      ),
    ],
  );
}

/// El punto que se tocó en el mapa y qué hacer con él.
class TarjetaPunto extends StatelessWidget {
  const new({
    required this.lugar,
    required this.metros,
    required this.camino,
    required this.conPedido,
    required this.alIr,
    required this.alRecoger,
    required this.alGuardar,
    required this.alCerrar,
    super.key,
    this.desdePunto = false,
    this.alEstar,
    this.sinGps = false,
  });

  /// «Estoy aquí»; null = no hace falta decirlo.
  final VoidCallback? alEstar;

  /// Nadie sabe dónde está: decirlo es lo que más falta hace después de ir.
  final bool sinGps;

  /// Se mide desde el punto que confirmó, no desde donde está.
  final bool desdePunto;

  /// null mientras se busca cómo se llama.
  final LugarMapa? lugar;

  /// En línea recta desde el usuario; null si no se sabe dónde está.
  final double? metros;

  /// Por las calles, en cuanto se sabe: al cambiar solo se repinta su línea.
  final ValueListenable<ResumenCamino?> camino;

  /// Con un pedido abierto no se empieza otro: el botón lleva a ese.
  final bool conPedido;
  final VoidCallback alIr;
  final VoidCallback alRecoger;
  final VoidCallback alGuardar;
  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) {
    final lugar = this.lugar;
    final metros = this.metros;
    return Column(
      key: const Key('tarjeta-punto'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ValueListenableBuilder(
          valueListenable: camino,
          builder: (context, r, _) => _Cabeza(
            icono: Icons.location_on,
            tono: Tono.primario,
            titulo: lugar?.completo ?? 'Buscando cómo se llama…',
            detalle: metros == null
                ? 'Sin tu ubicación no sabemos a qué distancia está.'
                : r != null && r.porCalles
                ? '${caminoTexto(r)} en moto${desdePunto ? ', desde tu punto' : ''}'
                : '${lineaRecta(metros)} ${desdePunto ? 'desde tu punto' : 'de ti'}, en línea recta',
            alCerrar: alCerrar,
          ),
        ),
        LineaSitio(lugar?.puntoConocido, ya: lugar?.completo),
        const SizedBox(height: Medidas.sm),
        if (conPedido) ...[
          const Nota(
            texto:
                'Ya tienes un pedido abierto: cancélalo si quieres pedir otro.',
            icono: Icons.info,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        Boton(
          key: const Key('ir-aqui'),
          texto: conPedido ? 'Ir a tu pedido' : 'Ir aquí',
          icono: conPedido ? Icons.sell : Icons.arrow_forward,
          alPulsar: alIr,
        ),
        const SizedBox(height: Medidas.s),
        if (alEstar case final estar?) ...[
          if (sinGps) ...[
            Boton(
              key: const Key('estoy-aqui'),
              texto: 'Estoy aquí',
              icono: Icons.person_pin_circle,
              tipo: TipoBoton.tonal,
              alto: Medidas.altoToque,
              alPulsar: estar,
            ),
            const SizedBox(height: Medidas.s),
          ],
          // Con cuatro, los otros van en fila: la tarjeta no puede tapar el punto que se tocó.
          Wrap(
            spacing: Medidas.s,
            runSpacing: Medidas.xs,
            children: [
              if (!sinGps)
                ChipOpcion(
                  key: const Key('estoy-aqui'),
                  texto: 'Estoy aquí',
                  icono: Icons.person_pin_circle,
                  seleccionado: false,
                  alPulsar: estar,
                ),
              ChipOpcion(
                key: const Key('recogerme-aqui'),
                texto: 'Solo recogerme',
                descripcion:
                    'Solo recogerme aquí en este pedido, sin decir que estoy',
                icono: Icons.hail,
                seleccionado: false,
                alPulsar: alRecoger,
              ),
              ChipOpcion(
                key: const Key('guardar-punto'),
                texto: 'Guardar',
                descripcion: 'Guardar este lugar',
                icono: Icons.bookmark_add,
                seleccionado: false,
                alPulsar: alGuardar,
              ),
            ],
          ),
        ] else ...[
          if (!conPedido) ...[
            Boton(
              key: const Key('recogerme-aqui'),
              texto: 'Recogerme aquí',
              icono: Icons.hail,
              tipo: TipoBoton.tonal,
              alto: Medidas.altoToque,
              alPulsar: alRecoger,
            ),
            const SizedBox(height: Medidas.s),
          ],
          Boton(
            key: const Key('guardar-punto'),
            texto: 'Guardar este lugar',
            icono: Icons.bookmark_add,
            tipo: TipoBoton.tonal,
            alto: Medidas.altoToque,
            alPulsar: alGuardar,
          ),
        ],
      ],
    );
  }
}

/// El conductor elegido. Sin ficha, solo qué transporte es y a cuánto está; con ella, quién es ([DatosConductor], lo mismo
/// que él ve en su vista previa). Lo que tarda va en grande: es lo que se compara.
class TarjetaTransporte extends StatelessWidget {
  const new({
    required this.tipo,
    required this.conductor,
    required this.camino,
    required this.ficha,
    required this.disponible,
    required this.alCerrar,
    super.key,
    this.sinFicha,
    this.desdePunto = false,
  });

  /// Va al punto que confirmó, no a donde está.
  final bool desdePunto;

  final TipoTransporte tipo;

  /// null si no se sabe dónde está: se encontró en el buscador, o ya no sale entre los cercanos.
  final ConductorCerca? conductor;

  /// El suyo por las calles hasta el cliente.
  final ValueListenable<ResumenCamino?> camino;
  final Ficha? ficha;

  /// null = no se sabe si lo sigue estando.
  final bool? disponible;
  final VoidCallback alCerrar;

  /// Tiene ficha y no se puede enseñar todavía: por qué.
  final String? sinFicha;

  @override
  Widget build(BuildContext context) {
    final ficha = this.ficha;
    final c = conductor;
    return Column(
      key: const Key('tarjeta-transporte'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ficha != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: DatosConductor(
                    nombre: ficha.nombre,
                    tipo: ficha.tipo,
                    marca: ficha.marca,
                    color: ficha.color,
                    // Con él en el mapa va en la línea de abajo, junto a cuándo se vio.
                    disponible: c == null ? disponible : null,
                  ),
                ),
              ),
              const SizedBox(width: Medidas.s),
              BotonRedondo(
                key: const Key('cerrar-tarjeta'),
                icono: Icons.close,
                descripcion: 'Cerrar',
                alPulsar: alCerrar,
              ),
            ],
          )
        else
          _Cabeza(
            icono: tipo.icono,
            tono: c == null || c.estado == EdadPosicion.haceRato
                ? Tono.neutro
                : Tono.exito,
            titulo: tipo.nombre,
            detalle: c == null
                ? 'Ya no sale en el mapa: pudo moverse o dejar de estar disponible.'
                : sinFicha ?? 'No enseña su nombre ni su chapa',
            claveDetalle: sinFicha == null
                ? const Key('detalle-tarjeta')
                : const Key('sin-ficha'),
            alCerrar: alCerrar,
          ),
        if (c != null) ...[
          const SizedBox(height: Medidas.s),
          ValueListenableBuilder(
            valueListenable: camino,
            builder: (context, r, _) => _Llegada(
              conductor: c,
              camino: r != null && r.porCalles ? r : null,
              disponible: disponible ?? false,
              desdePunto: desdePunto,
            ),
          ),
        ] else if (ficha != null) ...[
          const SizedBox(height: Medidas.s),
          const Nota(
            key: Key('detalle-tarjeta'),
            texto: 'Ahora no sale entre los conductores cerca de ti.',
            icono: Icons.location_off,
          ),
        ],
      ],
    );
  }
}

/// «3 min» en grande, «a unos 600 m» y, debajo, cuándo se supo de él. Sin camino lo dice: «en línea recta».
class _Llegada extends StatelessWidget {
  const new({
    required this.conductor,
    required this.camino,
    required this.disponible,
    required this.desdePunto,
  });

  final bool desdePunto;

  final ConductorCerca conductor;

  /// null si no es por las calles.
  final ResumenCamino? camino;
  final bool disponible;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final t = conductor.transporte;
    final camino = this.camino;
    final minutos = camino?.minutos ?? t.minutos;
    final haceRato = conductor.estado == EdadPosicion.haceRato;
    final visto = [
      mayuscula(haceVisto(conductor)),
      if (disponible) 'Disponible ahora',
    ].join(' · ');
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: Medidas.s,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(
                '$minutos min',
                key: const Key('minutos-tarjeta'),
                semanticsLabel: 'Unos $minutos minutos',
                style: Letra.titular(
                  Letra.titulo,
                  color: haceRato ? p.tenue : p.primarioTexto,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: Medidas.xxs),
                child: Text(
                  // Su posición es aproximada: por las calles, también de 100 en 100.
                  [
                    aUnos(
                      camino == null
                          ? t.distancia
                          : (camino.metros / 100).round() * 100,
                    ),
                    if (desdePunto) 'de tu punto',
                    if (camino == null) 'en línea recta',
                  ].join(' '),
                  style: TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w600,
                    color: p.texto,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Medidas.xxs),
          Text(
            visto,
            key: const Key('detalle-llegada'),
            style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
          ),
        ],
      ),
    );
  }
}

/// La chapa y, si enseña su teléfono, SMS y Llamar. Los números se piden al abrir la tarjeta; mientras no lleguen no ocupa
/// sitio, y si falla lo dice [NumerosDeFicha].
class ContactoFicha extends ConsumerWidget {
  const new({required this.ficha, super.key});

  final Ficha ficha;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(numerosFichaProvider(ficha.id));
    if (valor.hasError) return NumerosDeFicha(ficha: ficha.id);
    final telefono = valor.value?.telefono;
    final chapa = valor.value?.chapa;
    final tarifa = valor.value?.tarifa;
    if (telefono == null && chapa == null) {
      return tarifa == null ? const SizedBox.shrink() : TarifaVista(tarifa);
    }
    final fila = Row(
      key: const Key('numeros-ficha'),
      children: [
        if (chapa != null)
          Expanded(
            flex: 3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Chapa(chapa),
            ),
          ),
        if (telefono != null)
          Expanded(
            flex: 4,
            child: AccionesTelefono(
              telefono: telefono,
              nombre: primerNombre(ficha.nombre),
              origen: Origen.ficha(ficha.id),
            ),
          ),
      ],
    );
    if (telefono == null && tarifa == null) return fila;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        fila,
        if (tarifa != null) ...[
          const SizedBox(height: Medidas.s),
          TarifaVista(tarifa),
        ],
        if (telefono != null) ...[
          const SizedBox(height: Medidas.s),
          const NotaToques(),
        ],
      ],
    );
  }
}

/// SMS y Llamar, redondos y con su nombre: no necesitan internet.
class AccionesTelefono extends ConsumerWidget {
  const new({
    required this.telefono,
    required this.nombre,
    required this.origen,
    super.key,
  });

  final String telefono;
  final String nombre;
  final Origen? origen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FilaAcciones(
      acciones: [
        AccionRedonda(
          clave: const Key('boton-sms'),
          icono: Icons.sms,
          texto: 'SMS',
          descripcion: 'Enviar un SMS a $nombre',
          alPulsar: () =>
              contactar(context, ref, Medio.sms, telefono, origen: origen),
        ),
        AccionRedonda(
          clave: const Key('boton-llamar'),
          icono: Icons.call,
          texto: 'Llamar',
          descripcion: 'Llamar a $nombre',
          tono: TonoRedondo.exito,
          alPulsar: () =>
              contactar(context, ref, Medio.llamada, telefono, origen: origen),
        ),
      ],
    );
  }
}

/// El teléfono escrito, para apuntarlo o copiarlo. Va más abajo: para llamar ya está el botón.
class TelefonoFicha extends ConsumerWidget {
  const new({required this.ficha, super.key});

  final String ficha;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      switch (ref.watch(numerosFichaProvider(ficha)).value?.telefono) {
        final telefono? => TelefonoEscrito(telefono),
        null => const SizedBox.shrink(),
      };
}
