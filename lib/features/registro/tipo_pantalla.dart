import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart' show Nota;
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// P02 · ¿Cómo vas a usar la app? Cliente termina aquí; conductor sigue a su transporte (P03).
class TipoPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<TipoPantalla> createState() => _TipoPantallaState();
}

class _TipoPantallaState extends ConsumerState<TipoPantalla> {
  Rol? _rol;
  bool _guardando = false;
  String? _error;

  Future<void> _continuar() async {
    final rol = _rol;
    if (rol == null) return;
    if (rol == Rol.conductor) {
      await context.push(Rutas.registroTransporte);
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await ref.read(perfilProvider.notifier).completar(rol: Rol.cliente);
      // El router lleva al inicio al quedar el registro completo.
    } on RegistroFallido catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final usuario = ref.watch(usuarioProvider).value;
    final nombre = usuario?.nombre.trim().split(RegExp(r'\s+')).first ?? '';
    return PantallaConPie(
      cuerpo: [
        const ProgresoPasos(paso: 1),
        const SizedBox(height: Medidas.m),
        Text(
          'Paso 1 de 3',
          style: TextStyle(
            fontSize: Letra.mini,
            fontWeight: FontWeight.w600,
            color: p.tenue,
          ),
        ),
        const SizedBox(height: Medidas.s),
        Semantics(
          header: true,
          child: Text(
            nombre.isEmpty
                ? '¿Cómo vas a usar la app?'
                : 'Hola, $nombre. ¿Cómo vas a usar la app?',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: Medidas.l),
        _Opcion(
          key: const Key('opcion-cliente'),
          icono: Icons.hail,
          tono: Tono.primario,
          titulo: 'Necesito viajes',
          descripcion: 'Pido transporte, recibo ofertas y elijo la mejor.',
          seleccionada: _rol == Rol.cliente,
          alPulsar: () => setState(() => _rol = Rol.cliente),
        ),
        const SizedBox(height: Medidas.sm),
        _Opcion(
          key: const Key('opcion-conductor'),
          icono: Icons.commute,
          tono: Tono.acento,
          titulo: 'Soy conductor',
          descripcion: 'Moto, auto, bicitaxi… Recibo solicitudes cerca y ofrezco mi precio.',
          seleccionada: _rol == Rol.conductor,
          alPulsar: () => setState(() => _rol = Rol.conductor),
        ),
        const SizedBox(height: Medidas.m),
        Text(
          'Puedes cambiarlo cuando quieras en tu perfil.',
          style: TextStyle(fontSize: Letra.mini, color: p.tenue),
        ),
      ],
      pie: [
        if (_error case final error?) ...[
          Nota(
            key: const Key('error-registro'),
            texto: error,
            icono: Icons.error,
            error: true,
          ),
          const SizedBox(height: Medidas.s),
        ],
        Boton(
          key: const Key('boton-continuar'),
          texto: 'Continuar',
          icono: Icons.arrow_forward,
          cargando: _guardando,
          alPulsar: _rol == null ? null : _continuar,
        ),
      ],
    );
  }
}

/// Tarjeta de elección grande: toda ella se toca; marcada = borde amarillo y brillo.
class _Opcion extends StatelessWidget {
  const new({
    required this.icono,
    required this.tono,
    required this.titulo,
    required this.descripcion,
    required this.seleccionada,
    required this.alPulsar,
    super.key,
  });

  final IconData icono;
  final Tono tono;
  final String titulo;
  final String descripcion;
  final bool seleccionada;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: seleccionada,
      button: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          borderRadius: radio,
          border: Border.all(
            color: seleccionada ? Colores.primario : p.borde,
            width: seleccionada ? 2 : 1,
          ),
          boxShadow: seleccionada ? Paleta.brillo : null,
        ),
        child: Material(
          color: p.superficie,
          borderRadius: radio,
          child: InkWell(
            borderRadius: radio,
            onTap: alPulsar,
            child: Padding(
              padding: const EdgeInsets.all(Medidas.m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconoCirculo(icono: icono, tono: tono, grande: true),
                      const Spacer(),
                      Icon(
                        seleccionada
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color: seleccionada ? Colores.primario : p.tenue,
                        size: 26,
                      ),
                    ],
                  ),
                  const SizedBox(height: Medidas.sm),
                  Text(
                    titulo,
                    style: Letra.titular(
                      Letra.grande,
                      color: p.texto,
                      espaciado: 0,
                    ),
                  ),
                  const SizedBox(height: Medidas.xs),
                  Text(
                    descripcion,
                    style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
