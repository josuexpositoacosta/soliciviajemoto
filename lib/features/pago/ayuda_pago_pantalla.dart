import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pago/ayuda_pago.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/piezas_pago.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show Nota, TonoNota;
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// PA7 · «Ayuda con mi pago»: los contactos que puso el administrador, también sin internet. Cada uno abre su app con el
/// mensaje ya escrito, o el marcador: enviarlo o llamar lo toca siempre la persona.
class AyudaPagoPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  static void abrir(BuildContext context) =>
      Navigator.of(context)
          .push(
            MaterialPageRoute<void>(builder: (_) => const AyudaPagoPantalla()),
          )
          .ignore();

  @override
  ConsumerState<AyudaPagoPantalla> createState() => _AyudaPagoPantallaState();
}

class _AyudaPagoPantallaState extends ConsumerState<AyudaPagoPantalla> {
  late final AppLifecycleListener _ciclo;
  late final StreamSubscription<void> _vuelve;

  /// El teléfono está conectado. Mientras no se sabe, se da por hecho.
  bool _hayRed = true;

  /// El que no se pudo abrir.
  ContactoAyuda? _noAbrio;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(onResume: () => unawaited(_mirarRed()));
    _vuelve = ref
        .read(avisoRedProvider)
        .vuelve
        .listen((_) => unawaited(_mirarRed()));
    unawaited(_mirarRed());
  }

  @override
  void dispose() {
    _ciclo.dispose();
    unawaited(_vuelve.cancel());
    super.dispose();
  }

  Future<void> _mirarRed() async {
    final hay = await ref.read(telefonoPagoProvider).hayInternet();
    if (mounted && hay != _hayRed) setState(() => _hayRed = hay);
  }

  Future<void> _abrir(ContactoAyuda c, String texto) async {
    final pago = ref.read(telefonoPagoProvider);
    final telefono = ref.read(telefonoProvider);
    final abrio = await switch (c.canal) {
      CanalAyuda.whatsapp => pago.whatsapp(c.dato, texto),
      CanalAyuda.telegram => pago.telegram(c.dato, texto),
      CanalAyuda.sms => telefono.sms(c.dato, textoParaSms(texto)),
      CanalAyuda.llamada => telefono.llamar(c.dato),
    };
    if (mounted) setState(() => _noAbrio = abrio ? null : c);
  }

  Widget _lista(
    List<ContactoAyuda> contactos,
    String texto, {
    required Key clave,
    bool sePuede = true,
  }) => ListaFilas(
    key: clave,
    filas: [
      for (final c in contactos)
        FilaAccion(
          key: Key('ayuda-${c.canal.name}-${c.dato}'),
          icono: switch (c.canal) {
            CanalAyuda.whatsapp => Icons.chat,
            CanalAyuda.telegram => Icons.send,
            CanalAyuda.sms => Icons.sms,
            CanalAyuda.llamada => Icons.call,
          },
          tono: !sePuede
              ? Tono.neutro
              : c.canal == CanalAyuda.whatsapp
              ? Tono.exito
              : Tono.acento,
          titulo: c.canal.titulo,
          detalle: [
            ?c.nombre,
            c.horario ??
                switch (c.canal) {
                  CanalAyuda.sms || CanalAyuda.llamada => 'No gasta datos',
                  _ => 'Necesita internet',
                },
          ].join(' · '),
          flecha: sePuede,
          alPulsar: sePuede ? () => _abrir(c, texto) : null,
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final guardado = ref.watch(pagoGuardadoProvider);
    final visto = guardado.visto;
    final contactos = visto?.contactos ?? const <ContactoAyuda>[];
    final texto = textoAyudaPago(
      perfil: ref.watch(perfilProvider).value,
      guardado: guardado,
      pago: visto,
    );
    final ahora = _hayRed
        ? contactos
        : contactos.where((c) => !c.canal.pideInternet).toList();
    final luego = _hayRed
        ? const <ContactoAyuda>[]
        : contactos.where((c) => c.canal.pideInternet).toList();
    final escribe = contactos.any((c) => c.canal != CanalAyuda.llamada);
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: 'Ayuda con mi pago',
        accion: BotonAyuda(guia: guiaAyudaPago, vidrio: false),
      ),
      cuerpo: [
        if (contactos.isEmpty)
          const MensajeCentrado(
            icono: Icons.support_agent,
            titulo: 'Ahora no hay con quién hablar',
            detalle: 'Vuelve atrás y mira otra vez con internet.',
          )
        else ...[
          if (!_hayRed) ...[
            Semantics(
              liveRegion: true,
              child: Nota(
                key: const Key('ayuda-sin-red'),
                texto: switch ((
                  ahora.any((c) => c.canal == CanalAyuda.sms),
                  ahora.any((c) => c.canal == CanalAyuda.llamada),
                )) {
                  (true, true) => 'No tienes internet. Manda un SMS o llama.',
                  (true, false) => 'No tienes internet. Manda un SMS.',
                  (false, true) => 'No tienes internet. Llama.',
                  _ => 'No tienes internet. Conéctate para escribirnos.',
                },
                icono: Icons.cloud_off,
                tono: TonoNota.aviso,
              ),
            ),
            huecoPago,
          ],
          if (_noAbrio case final c?) ...[
            Semantics(
              liveRegion: true,
              child: Nota(
                key: const Key('ayuda-no-abrio'),
                texto:
                    'No pudimos abrir ${c.canal == CanalAyuda.llamada ? 'el teléfono' : c.canal.titulo}. '
                    'Hazlo tú: ${c.aLaVista}.',
                icono: Icons.info,
                tono: TonoNota.aviso,
              ),
            ),
            huecoPago,
          ],
          if (ahora.isNotEmpty)
            _lista(ahora, texto, clave: const Key('canales-ayuda')),
          if (luego.isNotEmpty) ...[
            if (ahora.isNotEmpty) const SizedBox(height: Medidas.m),
            const TituloPago('Cuando vuelva internet'),
            _lista(
              luego,
              texto,
              clave: const Key('canales-luego'),
              sePuede: false,
            ),
          ],
          const SizedBox(height: Medidas.m),
          TituloPago(
            escribe ? 'Esto ya va escrito' : 'Ten esto a mano al llamar',
          ),
          Tarjeta(
            key: const Key('texto-ayuda'),
            child: Text(
              texto,
              style: const TextStyle(fontSize: Letra.cuerpo),
            ),
          ),
          huecoPago,
          Nota(
            texto:
                '${escribe ? 'Tú lo envías. ' : ''}No mandes ni digas nunca tu PIN ni tu tarjeta.',
            icono: Icons.lock,
          ),
        ],
      ],
      pie: const [],
    );
  }
}
