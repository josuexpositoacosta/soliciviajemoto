import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// Lo que se tocó en el mapa, con su botón de cerrar.
class _Cabeza extends StatelessWidget {
  const new({
    required this.icono,
    required this.tono,
    required this.titulo,
    required this.detalle,
    required this.alCerrar,
  });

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
                key: const Key('detalle-tarjeta'),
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
    required this.conPedido,
    required this.alIr,
    required this.alRecoger,
    required this.alGuardar,
    required this.alCerrar,
    super.key,
  });

  /// null mientras se busca cómo se llama.
  final LugarMapa? lugar;

  /// En línea recta desde el usuario; null si no se sabe dónde está.
  final double? metros;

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
        _Cabeza(
          icono: Icons.location_on,
          tono: Tono.primario,
          titulo: lugar?.completo ?? 'Buscando cómo se llama…',
          detalle: metros == null
              ? 'Sin tu ubicación no sabemos a qué distancia está.'
              : '${lineaRecta(metros)} de ti, en línea recta',
          alCerrar: alCerrar,
        ),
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
        Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.s,
          children: [
            if (!conPedido)
              ChipOpcion(
                key: const Key('recogerme-aqui'),
                texto: 'Recogerme aquí',
                icono: Icons.hail,
                seleccionado: false,
                alPulsar: alRecoger,
              ),
            ChipOpcion(
              key: const Key('guardar-punto'),
              texto: 'Guardar',
              icono: Icons.bookmark_add,
              seleccionado: false,
              alPulsar: alGuardar,
            ),
          ],
        ),
      ],
    );
  }
}

/// El conductor elegido. Sin ficha, solo qué transporte es y a cuánto está; con ella, quién es ([DatosConductor], lo mismo
/// que él ve en su vista previa). Su teléfono y su chapa, si los enseña, van debajo del botón de pedir.
class TarjetaTransporte extends StatelessWidget {
  const new({
    required this.tipo,
    required this.conductor,
    required this.ficha,
    required this.disponible,
    required this.alCerrar,
    super.key,
    this.primero = false,
    this.sinFicha,
  });

  final TipoTransporte tipo;

  /// null si no se sabe dónde está: se encontró en el buscador, o ya no sale entre los cercanos.
  final ConductorCerca? conductor;
  final Ficha? ficha;

  /// null = no se sabe si lo sigue estando.
  final bool? disponible;
  final VoidCallback alCerrar;

  /// Se le puede pedir a él antes que a los demás.
  final bool primero;

  /// Tiene ficha y no se puede enseñar todavía: por qué.
  final String? sinFicha;

  String? get _donde {
    final c = conductor;
    if (c == null) return null;
    final t = c.transporte;
    return '${mayuscula(aUnos(t.distancia))}, unos ${t.minutos} min · ${haceVisto(c)}';
  }

  @override
  Widget build(BuildContext context) {
    final ficha = this.ficha;
    final haceRato = conductor?.estado == EdadPosicion.haceRato;
    return Column(
      key: const Key('tarjeta-transporte'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ficha != null) ...[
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
                    disponible: disponible,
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
          ),
          const SizedBox(height: Medidas.s),
          Nota(
            key: const Key('detalle-tarjeta'),
            texto: _donde ?? 'Ahora no sale entre los conductores cerca de ti.',
            icono: haceRato
                ? Icons.schedule
                : conductor == null
                ? Icons.location_off
                : Icons.near_me,
          ),
        ] else
          _Cabeza(
            icono: tipo.icono,
            tono: haceRato || conductor == null ? Tono.neutro : Tono.exito,
            titulo: tipo.nombre,
            detalle: _donde ?? 'Ya no sale en el mapa: pudo moverse o dejar de estar disponible.',
            alCerrar: alCerrar,
          ),
        if (sinFicha case final motivo?) ...[
          const SizedBox(height: Medidas.s),
          Nota(
            key: const Key('sin-ficha'),
            texto: motivo,
            icono: Icons.person_search,
          ),
        ],
        const SizedBox(height: Medidas.s),
        if (primero && ficha != null)
          NotaPrimero(nombre: ficha.nombre)
        else
          const NotaParaTodos(),
      ],
    );
  }
}
