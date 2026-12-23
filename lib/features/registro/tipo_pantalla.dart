import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show Nota, TonoNota;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/registro/paso.dart';

/// P02 · ¿Cómo vas a usar la app? Tocar ya continúa: el cliente termina aquí; el conductor sigue a su transporte (P03).
class TipoPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<TipoPantalla> createState() => _TipoPantallaState();
}

class _TipoPantallaState extends ConsumerState<TipoPantalla> {
  bool _guardando = false;
  String? _error;

  Future<void> _cliente() async {
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await ref.read(perfilProvider.notifier).completar(rol: Rol.cliente);
      // El router sigue al quedar el registro completo.
    } on RegistroFallido catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  void _conductor() {
    setState(() => _error = null);
    context.push(Rutas.registroTransporte).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final usuario = ref.watch(usuarioProvider).value;
    final nombre = usuario?.nombre.trim().split(RegExp(r'\s+')).first ?? '';
    return PantallaConPie(
      cuerpo: [
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: PasoRegistro(paso: 1)),
            SizedBox(width: Medidas.s),
            BotonAyuda(guia: guiaTipo, vidrio: false),
          ],
        ),
        const SizedBox(height: Medidas.m),
        Semantics(
          header: true,
          child: Text(
            nombre.isEmpty
                ? '¿Cómo vas a usar la app?'
                : 'Hola, $nombre. ¿Cómo vas a usar la app?',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: Medidas.m),
        _Opcion(
          key: const Key('opcion-cliente'),
          icono: Icons.hail,
          tono: Tono.primario,
          titulo: 'Necesito viajes',
          descripcion: 'Pido y elijo precio. Queda 1 paso.',
          cargando: _guardando,
          alPulsar: _guardando ? null : _cliente,
        ),
        if (_error case final error?) ...[
          const SizedBox(height: Medidas.s),
          Nota(
            key: const Key('error-registro'),
            texto: '$error Toca otra vez «Necesito viajes» para reintentar.',
            icono: Icons.error,
            tono: TonoNota.error,
          ),
        ],
        const SizedBox(height: Medidas.m),
        _Opcion(
          key: const Key('opcion-conductor'),
          icono: Icons.commute,
          tono: Tono.acento,
          titulo: 'Soy conductor',
          descripcion: 'Moto, auto, bicitaxi… Pongo mi precio. Quedan 2 pasos.',
          alPulsar: _guardando ? null : _conductor,
        ),
        const SizedBox(height: Medidas.m),
        const Nota(
          texto: 'Puedes cambiarlo cuando quieras en tu perfil.',
          icono: Icons.info,
        ),
      ],
      pie: const [],
    );
  }
}

/// Tarjeta de elección: toda ella se toca.
class _Opcion extends StatelessWidget {
  const new({
    required this.icono,
    required this.tono,
    required this.titulo,
    required this.descripcion,
    required this.alPulsar,
    super.key,
    this.cargando = false,
  });

  final IconData icono;
  final Tono tono;
  final String titulo;
  final String descripcion;
  final bool cargando;
  final VoidCallback? alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    return Semantics(
      container: true,
      button: true,
      enabled: alPulsar != null,
      child: Material(
        color: p.superficie,
        shape: RoundedRectangleBorder(
          borderRadius: radio,
          side: BorderSide(color: p.borde),
        ),
        child: InkWell(
          borderRadius: radio,
          onTap: alPulsar,
          child: Padding(
            padding: const EdgeInsets.all(Medidas.m),
            child: Row(
              children: [
                IconoCirculo(icono: icono, tono: tono, grande: true),
                const SizedBox(width: Medidas.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titulo,
                        style: const TextStyle(
                          fontSize: Letra.grande,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: Medidas.xs),
                      Text(
                        descripcion,
                        style: TextStyle(
                          fontSize: Letra.cuerpo,
                          fontWeight: FontWeight.w500,
                          color: p.tenue,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Medidas.s),
                if (cargando)
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  )
                else
                  Icon(Icons.chevron_right, color: p.tenue),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
