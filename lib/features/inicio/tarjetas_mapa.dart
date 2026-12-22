import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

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

/// El transporte que se tocó en el mapa: qué es y a cuánto está. Ni quién es ni dónde exactamente.
class TarjetaTransporte extends StatelessWidget {
  const new({
    required this.transporte,
    required this.edad,
    required this.alCerrar,
    super.key,
  });

  final TransporteEnMapa transporte;
  final Duration edad;
  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('tarjeta-transporte'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Cabeza(
        icono: transporte.tipo.icono,
        tono: Tono.exito,
        titulo: transporte.tipo.nombre,
        detalle:
            '${mayuscula(aUnos(transporte.distancia))}, unos ${transporte.minutos} min · ${haceVisto(transporte, edad)}',
        alCerrar: alCerrar,
      ),
      const SizedBox(height: Medidas.s),
      const NotaParaTodos(),
    ],
  );
}
