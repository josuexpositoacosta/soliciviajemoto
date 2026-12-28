import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/lugares/guardar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/lugares/sitio.dart';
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
    final destino = await elegir(context, cerca: cerca);
    if (destino != null && context.mounted) pedirA(context, ref, destino);
  }

  /// Abre la lista y devuelve el que se toque.
  static Future<DestinoViaje?> elegir(BuildContext context, {LatLng? cerca}) =>
      Navigator.of(context).push<DestinoViaje>(
        MaterialPageRoute(builder: (_) => MisLugaresPantalla(cerca: cerca)),
      );

  /// Lo que se puede hacer con un lugar.
  Future<void> _menu(
    BuildContext context,
    WidgetRef ref,
    LugarGuardado g,
  ) async {
    final que = await showModalBottomSheet<_Accion>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Paleta.de(context).superficie,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(Medidas.radioHoja),
        ),
      ),
      builder: (_) => _MenuLugar(lugar: g),
    );
    if (que == null || !context.mounted) return;
    switch (que) {
      case _Accion.pedir:
        Navigator.of(context).pop(g.destino);
      case _Accion.cambiar:
        await GuardarLugarPantalla.abrir(context, antes: g, cerca: cerca);
      case _Accion.borrar:
        await _borrar(context, ref, g);
    }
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
      punto: g.lugar.punto,
      alPulsar: () => ir(g.destino),
      accion: BotonRedondo(
        key: Key('opciones-${g.etiqueta}'),
        icono: Icons.more_vert,
        descripcion: 'Opciones de ${g.etiqueta}',
        alPulsar: () => _menu(context, ref, g),
      ),
    );
    Widget anadir(ClaseLugar clase) => _Fila(
      key: Key('anadir-${clase.name}'),
      icono: clase.icono,
      titulo: 'Añadir ${clase.nombre.toLowerCase()}',
      detalle: 'Para pedir un viaje allí con un toque.',
      alPulsar: () =>
          GuardarLugarPantalla.abrir(context, clase: clase, cerca: cerca),
    );
    Widget fijado(ClaseLugar clase) => switch (mios.de(clase)) {
      final g? => guardado(g),
      null => anadir(clase),
    };
    final otros = mios.otros;
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: 'Mis lugares',
        accion: BotonAyuda(guia: guiaMisLugares, vidrio: false),
      ),
      porPartes: [
        ListaPorPartes<int>(
          // La primera fila son Casa y Trabajo, juntas: es lo que señala la ayuda.
          filas: List.generate(otros.length + 1, (i) => i),
          tarjeta: const EdgeInsets.symmetric(horizontal: Medidas.m),
          separador: const Divider(height: 1),
          fila: (context, i, _) => i == 0
              ? Column(
                  key: const Key('lugares-guardados'),
                  children: [
                    fijado(ClaseLugar.casa),
                    const Divider(height: 1),
                    fijado(ClaseLugar.trabajo),
                  ],
                )
              : guardado(otros[i - 1]),
        ),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: Medidas.s),
              EnlaceAccion(
                key: const Key('boton-anadir-lugar'),
                texto: 'Añadir otro lugar',
                icono: Icons.add,
                alPulsar: () => GuardarLugarPantalla.abrir(
                  context,
                  clase: ClaseLugar.otro,
                  cerca: cerca,
                ),
              ),
              if (mios.recientes.isNotEmpty) ...[
                const SizedBox(height: Medidas.m),
                const EtiquetaGrupo('Últimos destinos'),
                const SizedBox(height: Medidas.s),
                // Cinco como mucho.
                _tarjeta([
                  for (final d in mios.recientes)
                    _Fila(
                      icono: Icons.history,
                      titulo: d.texto,
                      punto: d.punto,
                      alPulsar: () => ir(d),
                    ),
                ]),
                const SizedBox(height: Medidas.s),
                EnlaceAccion(
                  key: const Key('olvidar-recientes'),
                  texto: 'Borrar los últimos destinos',
                  icono: Icons.delete,
                  alPulsar: () => _olvidar(context, ref),
                ),
              ],
            ],
          ),
        ),
      ],
      pie: const [
        Nota(
          texto: 'Solo en este teléfono. Se borran al salir de tu cuenta.',
          icono: Icons.lock,
        ),
      ],
    );
  }
}

Widget _tarjeta(List<Widget> filas) => Tarjeta(
  relleno: const EdgeInsets.symmetric(horizontal: Medidas.m),
  child: Material(
    type: MaterialType.transparency,
    child: Column(
      children: [
        for (final (i, fila) in filas.indexed) ...[
          if (i > 0) const Divider(height: 1),
          fila,
        ],
      ],
    ),
  ),
);

/// Un lugar: la fila se toca para ir, y a la derecha van sus opciones.
class _Fila extends StatelessWidget {
  const new({
    required this.icono,
    required this.titulo,
    required this.alPulsar,
    super.key,
    this.detalle,
    this.accion,
    this.punto,
  });

  /// El del lugar, para decir debajo dónde queda.
  final LatLng? punto;

  final IconData icono;
  final String titulo;
  final String? detalle;
  final VoidCallback alPulsar;
  final Widget? accion;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Medidas.s),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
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
                                color: Paleta.de(context).tenue,
                              ),
                            ),
                          ],
                          LineaSitio(punto, ya: detalle ?? titulo),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (accion case final accion?) ...[
          const SizedBox(width: Medidas.s),
          accion,
        ],
      ],
    ),
  );
}

enum _Accion { pedir, cambiar, borrar }

/// Las opciones de un lugar, en una hoja.
class _MenuLugar extends StatelessWidget {
  const new({required this.lugar});

  final LugarGuardado lugar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    Widget opcion(
      _Accion que,
      IconData icono,
      String titulo, {
      required String clave,
      String? detalle,
      Color? color,
    }) => Semantics(
      button: true,
      child: InkWell(
        key: Key('$clave-${lugar.etiqueta}'),
        borderRadius: BorderRadius.circular(Medidas.radioS),
        onTap: () => Navigator.of(context).pop(que),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Medidas.altoControl),
          child: Row(
            children: [
              Icon(icono, color: color ?? p.texto),
              const SizedBox(width: Medidas.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w600,
                        color: color ?? p.texto,
                      ),
                    ),
                    if (detalle != null)
                      Text(
                        detalle,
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
        ),
      ),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Medidas.m),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              lugar.etiqueta,
              style: Letra.titular(
                Letra.subtitulo,
                color: p.texto,
                espaciado: 0,
              ),
            ),
          ),
          const SizedBox(height: Medidas.xxs),
          Text(
            lugar.lugar.completo,
            style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
          ),
          const SizedBox(height: Medidas.s),
          opcion(
            _Accion.pedir,
            Icons.hail,
            'Pedir viaje allí',
            clave: 'pedir-a',
          ),
          opcion(
            _Accion.cambiar,
            Icons.edit,
            lugar.clase == ClaseLugar.otro ? 'Cambiar' : 'Cambiar la dirección',
            detalle: lugar.clase == ClaseLugar.otro ? 'Nombre y sitio' : null,
            clave: 'cambiar',
          ),
          const Divider(height: Medidas.m),
          opcion(
            _Accion.borrar,
            Icons.delete,
            'Borrar este lugar',
            color: p.peligro,
            clave: 'borrar',
          ),
          const SizedBox(height: Medidas.s),
          Boton(
            key: const Key('cerrar-menu'),
            texto: 'Cerrar',
            tipo: TipoBoton.tonal,
            alto: Medidas.altoToque,
            alPulsar: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}
