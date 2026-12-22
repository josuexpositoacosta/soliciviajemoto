import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_cerrado.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';

/// Los datos del conductor tras aceptar, con Llamar y SMS. Provisional: P08 completa (mapa, terminar, cancelar) es de
/// la ola 3. Con la pantalla delante escucha si el conductor cancela.
class ViajePantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ViajePantalla> createState() => _ViajePantallaState();
}

class _ViajePantallaState extends ConsumerState<ViajePantalla>
    with EnPrimerPlano {
  StreamSubscription<Aviso>? _canal;
  bool _consultando = false;
  bool _fallo = false;

  @override
  void alCambiarPlano({required bool visible}) {
    _canal?.cancel().ignore();
    _canal = null;
    if (!visible) return;
    if (ref.read(pedidoEnCursoProvider).value?.viaje == null) {
      unawaited(_consultar());
    }
    _canal = ref.read(avisosPedidosProvider).deCliente().listen((a) {
      if (a.tipo == TipoAviso.conectado || a.tipo == TipoAviso.viaje) {
        unawaited(_consultar());
      }
    });
  }

  @override
  void dispose() {
    _canal?.cancel().ignore();
    super.dispose();
  }

  Future<void> _consultar() async {
    if (_consultando || !mounted) return;
    if (!(ref.read(pedidoEnCursoProvider).value?.asignada ?? false)) return;
    _consultando = true;
    if (_fallo) setState(() => _fallo = false);
    try {
      await ref.read(pedidoEnCursoProvider.notifier).recomprobar();
    } on PedidoFallido {
      if (mounted) setState(() => _fallo = true);
    } finally {
      _consultando = false;
    }
  }

  Future<void> _abrir(Future<bool> Function(String) como, String numero) async {
    if (await como(numero) || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('No se pudo abrir. Marca tú el $numero.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enCurso = ref.watch(pedidoEnCursoProvider).value;
    if (enCurso != null && !enCurso.asignada) {
      return PedidoCerrado(solicitud: enCurso.solicitud);
    }
    void alInicio() => context.go(Rutas.inicio);
    final viaje = enCurso?.viaje;
    if (viaje == null) {
      return PantallaConPie(
        cabecera: Cabecera(titulo: 'Tu viaje', alVolver: alInicio),
        cuerpo: [
          const SizedBox(height: Medidas.xxl),
          if (enCurso == null)
            const Nota(
              texto: 'No tienes ningún viaje en curso.',
              icono: Icons.info,
            )
          else if (_fallo)
            const Nota(
              texto: 'Sin conexión: tu viaje sigue en pie, pero no podemos traer los datos del conductor.',
              icono: Icons.cloud_off,
              error: true,
            )
          else
            const Center(child: CircularProgressIndicator()),
        ],
        pie: [
          if (_fallo)
            Boton(
              key: const Key('reintentar-viaje'),
              texto: 'Reintentar',
              icono: Icons.refresh,
              alPulsar: _consultar,
            )
          else if (enCurso == null)
            Boton(texto: 'Ir al inicio', alPulsar: alInicio),
        ],
      );
    }
    final p = Paleta.de(context);
    final telefono = viaje.telefono;
    final marcador = ref.read(telefonoProvider);
    final min = viaje.llegaMin;
    final ahora = ref.read(relojProvider)();
    final hora = enCurso?.solicitud.hora;
    final cuando = hora != null
        ? '${diaTexto(viaje.recogidaEn, ahora)} a las '
              '${horaTexto(viaje.recogidaEn, de24: MediaQuery.alwaysUse24HourFormatOf(context))}'
        : min == null
        ? 'Va a por ti ahora'
        : 'Dijo que tarda unos $min min';
    return PantallaConPie(
      cabecera: Cabecera(titulo: 'Tu viaje', alVolver: alInicio),
      cuerpo: [
        Align(
          alignment: Alignment.centerLeft,
          child: Etiqueta(texto: cuando, icono: Icons.schedule),
        ),
        const SizedBox(height: Medidas.m),
        Row(
          children: [
            Avatar(iniciales: inicialesDe(viaje.nombre), grande: true),
            const SizedBox(width: Medidas.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    viaje.nombre,
                    key: const Key('viaje-nombre'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (telefono != null)
                    SelectableText(
                      telefono,
                      style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Medidas.m),
        _transporte(viaje),
        const SizedBox(height: Medidas.m),
        Tarjeta(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Ruta(
                recogida: viaje.referencia ?? 'Donde confirmaste al pedir',
                destino: viaje.destino,
              ),
              const SizedBox(height: Medidas.m),
              Text(
                'Precio acordado',
                style: TextStyle(fontSize: Letra.mini, color: p.tenue),
              ),
              const SizedBox(height: Medidas.xxs),
              Text(
                '${precioTexto(viaje.precio)} ${viaje.moneda}',
                style: Letra.titular(Letra.titulo, color: p.primarioTexto),
              ),
              if (viaje.nota case final nota?) ...[
                const SizedBox(height: Medidas.sm),
                Nota(texto: nota, icono: Icons.sticky_note_2),
              ],
            ],
          ),
        ),
      ],
      pie: [
        if (telefono == null)
          const Nota(
            texto: 'El conductor no tiene un teléfono visible.',
            icono: Icons.phone_disabled,
          )
        else ...[
          Boton(
            key: const Key('boton-llamar'),
            texto: 'Llamar',
            icono: Icons.call,
            alPulsar: () => _abrir(marcador.llamar, telefono),
          ),
          const SizedBox(height: Medidas.s),
          Boton(
            key: const Key('boton-sms'),
            texto: 'Enviar SMS',
            tipo: TipoBoton.tonal,
            icono: Icons.sms,
            alPulsar: () => _abrir(marcador.sms, telefono),
          ),
        ],
      ],
    );
  }

  Widget _transporte(Viaje v) {
    final p = Paleta.de(context);
    final chapa = v.chapa;
    return Tarjeta(
      color: p.superficieAlta,
      child: Wrap(
        spacing: Medidas.m,
        runSpacing: Medidas.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (chapa != null)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Medidas.sm,
                vertical: Medidas.xs,
              ),
              decoration: BoxDecoration(
                color: Colores.blanco,
                borderRadius: BorderRadius.circular(Medidas.s),
                border: Border.all(color: Colores.sobrePrimario, width: 2),
              ),
              child: Text(
                chapa,
                semanticsLabel: 'Chapa $chapa',
                style: Letra.titular(
                  Letra.titulo,
                  color: Colores.sobrePrimario,
                  espaciado: 1,
                ),
              ),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Busca este transporte',
                style: TextStyle(
                  fontSize: Letra.mini,
                  fontWeight: FontWeight.w600,
                  color: p.tenue,
                ),
              ),
              const SizedBox(height: Medidas.xxs),
              Text(
                [
                  ?v.tipo?.nombre,
                  ?v.marca,
                  ?v.color?.toLowerCase(),
                ].join(' · '),
                style: const TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
