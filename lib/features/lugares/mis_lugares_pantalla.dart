import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/lugares/guardar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// Mis lugares: tocar uno es pedir un viaje allí; aquí se añaden, se cambian y se borran.
class MisLugaresPantalla extends ConsumerWidget {
  const new({super.key, this.cerca});

  final LatLng? cerca;

  /// Abre la lista y, si se toca un lugar, Pedir con ese destino.
  static Future<void> abrir(
    BuildContext context,
    WidgetRef ref, {
    LatLng? cerca,
  }) async {
    final destino = await Navigator.of(context).push<DestinoViaje>(
      MaterialPageRoute(builder: (_) => MisLugaresPantalla(cerca: cerca)),
    );
    if (destino != null && context.mounted) pedirA(context, ref, destino);
  }

  Future<void> _borrar(
    BuildContext context,
    WidgetRef ref,
    LugarGuardado lugar,
  ) async {
    final si = await confirmar(
      context,
      titulo: '¿Borrar ${lugar.etiqueta}?',
      detalle: 'Se quita de este teléfono. Tus viajes no cambian.',
      si: 'Borrar',
      no: 'Dejarlo',
    );
    if (si) await ref.read(misLugaresProvider.notifier).quitar(lugar);
  }

  Future<void> _olvidar(BuildContext context, WidgetRef ref) async {
    final si = await confirmar(
      context,
      titulo: '¿Borrar los últimos destinos?',
      detalle: 'Se quitan de este teléfono. Casa, Trabajo y los demás lugares se quedan.',
      si: 'Borrar',
      no: 'Dejarlos',
    );
    if (si) await ref.read(misLugaresProvider.notifier).olvidarRecientes();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mios = ref.watch(misLugaresProvider).value ?? const MisLugares();
    void ir(DestinoViaje d) => Navigator.of(context).pop(d);
    Widget guardado(LugarGuardado g) => _Fila(
      key: Key('lugar-${g.etiqueta}'),
      icono: g.clase.icono,
      titulo: g.etiqueta,
      detalle: g.lugar.completo,
      alPulsar: () => ir(g.destino),
      acciones: [
        BotonRedondo(
          key: Key('cambiar-${g.etiqueta}'),
          icono: Icons.edit,
          descripcion: 'Cambiar ${g.etiqueta}',
          alPulsar: () =>
              GuardarLugarPantalla.abrir(context, antes: g, cerca: cerca),
        ),
        const SizedBox(width: Medidas.s),
        BotonRedondo(
          key: Key('borrar-${g.etiqueta}'),
          icono: Icons.delete,
          descripcion: 'Borrar ${g.etiqueta}',
          alPulsar: () => _borrar(context, ref, g),
        ),
      ],
    );
    return PantallaConPie(
      cabecera: const Cabecera(titulo: 'Mis lugares'),
      cuerpo: [
        const Nota(
          texto: 'Toca un lugar para pedir un viaje allí. Solo están en este teléfono y se borran al salir de tu cuenta.',
          icono: Icons.lock,
        ),
        const SizedBox(height: Medidas.m),
        for (final clase in [ClaseLugar.casa, ClaseLugar.trabajo])
          if (mios.de(clase) case final g?)
            guardado(g)
          else
            _Fila(
              key: Key('anadir-${clase.name}'),
              icono: clase.icono,
              titulo: 'Añadir ${clase.nombre.toLowerCase()}',
              detalle: 'Para pedir un viaje allí con un toque.',
              alPulsar: () => GuardarLugarPantalla.abrir(
                context,
                clase: clase,
                cerca: cerca,
              ),
            ),
        for (final g in mios.otros) guardado(g),
        if (mios.recientes.isNotEmpty) ...[
          const SizedBox(height: Medidas.sm),
          const EtiquetaGrupo('Últimos destinos'),
          const SizedBox(height: Medidas.s),
          for (final d in mios.recientes)
            _Fila(icono: Icons.history, titulo: d.texto, alPulsar: () => ir(d)),
          EnlaceAccion(
            key: const Key('olvidar-recientes'),
            texto: 'Borrar los últimos destinos',
            icono: Icons.delete,
            alPulsar: () => _olvidar(context, ref),
          ),
        ],
      ],
      pie: [
        Boton(
          key: const Key('boton-anadir-lugar'),
          texto: 'Añadir otro lugar',
          icono: Icons.add,
          alPulsar: () => GuardarLugarPantalla.abrir(
            context,
            clase: ClaseLugar.otro,
            cerca: cerca,
          ),
        ),
      ],
    );
  }
}

/// Un lugar: la parte del texto se toca para ir; las acciones van al lado o, con letra grande, debajo.
class _Fila extends StatelessWidget {
  const new({
    required this.icono,
    required this.titulo,
    required this.alPulsar,
    super.key,
    this.detalle,
    this.acciones = const [],
  });

  final IconData icono;
  final String titulo;
  final String? detalle;
  final VoidCallback alPulsar;
  final List<Widget> acciones;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final letraGrande = MediaQuery.textScalerOf(context).scale(10) > 15;
    final texto = Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Medidas.radioS),
        onTap: alPulsar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Medidas.altoToque),
          child: Row(
            children: [
              IconoCirculo(icono: icono, tono: Tono.neutro),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: const TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (detalle case final detalle?) ...[
                      const SizedBox(height: Medidas.xxs),
                      Text(
                        detalle,
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          color: p.tenue,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: Medidas.s),
      child: Material(
        color: p.superficie,
        borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
        child: Padding(
          padding: const EdgeInsets.all(Medidas.sm),
          child: acciones.isEmpty
              ? texto
              : letraGrande
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    texto,
                    const SizedBox(height: Medidas.s),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: acciones,
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: texto),
                    const SizedBox(width: Medidas.s),
                    ...acciones,
                  ],
                ),
        ),
      ),
    );
  }
}
