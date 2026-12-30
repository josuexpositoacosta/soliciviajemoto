/// La ayuda en marcha, sobre el mapa: esperando a alguien, viéndolo venir o yendo a ayudar.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart' show Hoja;
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/auxilio/piezas_auxilio.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart'
    show haceTexto;
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';
import 'package:soliciviajemoto/features/rutas/fila_camino.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

PasosViaje _pasos(int paso) => PasosViaje(
  key: const Key('pasos-ayuda'),
  paso: paso,
  pasos: const ['Aviso', 'En camino', 'Ayuda'],
);

/// Lo último que se supo, con su hora: sin internet no se sabe cuándo habrá más.
Widget _sinRed(BuildContext context, AuxilioEstado e, String porque) => Nota(
  key: const Key('ayuda-sin-red'),
  texto:
      'Sin internet. $porque${e.visto == null ? '' : ' Lo último que supimos es de ${aLasTexto(e.visto!, de24: MediaQuery.alwaysUse24HourFormatOf(context))}.'}',
  icono: Icons.cloud_off,
  tono: TonoNota.error,
);

/// El pago es cosa de los dos.
Nota _trato(Auxilio f) => Nota(
  key: const Key('ayuda-trato'),
  texto: switch (f.soy) {
    SoyAuxilio.pide when f.pago =>
      'Dijiste que pagas: acuerden cuánto entre ustedes dos. La app no cobra.',
    SoyAuxilio.pide => 'La app no cobra: si hay pago, lo acuerdan ustedes dos.',
    _ => 'Si cobras algo, lo acuerdan ustedes dos. La app no cobra.',
  },
  icono: Icons.handshake,
);

/// Quién es la otra parte: a quién buscar, o qué le pasa.
class _Otro extends StatelessWidget {
  const new({required this.con, this.detalle});

  final OtroAuxilio con;
  final String? detalle;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final transporte = [
      ?con.marca ?? con.transporte?.nombre,
      ?con.color?.toLowerCase(),
    ].join(' ');
    return Row(
      children: [
        Avatar(iniciales: inicialesDe(con.nombre)),
        const SizedBox(width: Medidas.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                con.nombre,
                key: const Key('ayuda-nombre'),
                style: const TextStyle(
                  fontSize: Letra.grande,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                [
                  if (transporte.isNotEmpty) transporte,
                  ?detalle,
                ].join(' · '),
                style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
              ),
              if (con.chapa case final chapa?)
                Padding(
                  padding: const EdgeInsets.only(top: Medidas.xs),
                  child: Chapa(chapa, pequena: true),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Llamar y SMS, si enseña su teléfono, y [mas].
Widget _acciones(
  BuildContext context,
  WidgetRef ref,
  OtroAuxilio? con,
  List<AccionRedonda> mas,
) {
  final telefono = con?.telefono;
  final nombre = con == null ? '' : primerNombre(con.nombre);
  return FilaAcciones(
    acciones: [
      if (telefono != null) ...[
        AccionRedonda(
          clave: const Key('boton-llamar'),
          icono: Icons.call,
          texto: 'Llamar',
          descripcion: 'Llamar a $nombre',
          tono: TonoRedondo.exito,
          alPulsar: () =>
              contactar(context, ref, Medio.llamada, telefono, origen: null),
        ),
        AccionRedonda(
          clave: const Key('boton-sms'),
          icono: Icons.sms,
          texto: 'SMS',
          descripcion: 'Enviar SMS a $nombre',
          alPulsar: () => contactar(
            context,
            ref,
            Medio.sms,
            telefono,
            origen: null,
            asunto: asuntoAyuda,
          ),
        ),
      ],
      ...mas,
    ],
  );
}

AccionRedonda _emergencias(BuildContext context) => AccionRedonda(
  clave: const Key('hay-heridos'),
  icono: Icons.emergency,
  texto: 'Emergencias',
  descripcion: 'Hay heridos: llamar',
  alPulsar: () => abrirEmergencias(context),
);

List<Widget> _telefono(OtroAuxilio? con) => [
  if (con != null)
    if (con.telefono case final telefono?)
      TelefonoEscrito(telefono)
    else
      Nota(
        key: const Key('sin-telefono'),
        texto: '${primerNombre(con.nombre)} no enseña su teléfono en la app.',
        icono: Icons.phone_disabled,
      ),
];

/// AU1 · Pedida, y aún no va nadie.
class EsperandoAyuda extends StatelessWidget {
  const new({
    required this.estado,
    required this.ahora,
    required this.ayuda,
    required this.alVolver,
    required this.alCancelar,
    super.key,
  });

  final AuxilioEstado estado;
  final DateTime ahora;
  final Widget ayuda;
  final VoidCallback alVolver;
  final VoidCallback alCancelar;

  @override
  Widget build(BuildContext context) {
    final f = estado.actual!;
    final punto = f.punto ?? MapaCuba.cuba;
    final queda = f.caducaEn?.difference(ahora) ?? Duration.zero;
    final n = f.avisados ?? 0;
    final detalle =
        '${f.tipo} · ${haceTexto(ahora.difference(f.creadoEn ?? ahora))}';
    final nota = estado.sinRed
        ? _sinRed(context, estado, 'No sabemos si alguien va a ayudarte.')
        : Nota(
            key: const Key('ayuda-queda'),
            texto: queda <= Duration.zero
                ? 'El aviso está por cerrarse. Mirando si alguien va…'
                : 'Aquí verás quién viene. Puedes salir: el aviso sigue ${restanteTexto(queda)} más.',
            icono: Icons.timer,
          );
    final cuantos = Nota(
      key: const Key('ayuda-avisados'),
      texto: n == 0
          ? 'Ahora no hay a quien avisar cerca. Avisamos a los que se acerquen.'
          : 'Avisamos a ${n == 1 ? '1 conductor' : '$n conductores'}',
      icono: Icons.campaign,
      tono: TonoNota.aviso,
    );
    final cancelar = Boton(
      key: const Key('cancelar-ayuda'),
      texto: 'Cancelar el aviso',
      icono: Icons.close,
      tipo: TipoBoton.tonal,
      alPulsar: alCancelar,
    );
    final seFue = estado.seFue == null
        ? null
        : Nota(
            key: const Key('ayuda-se-fue'),
            texto: '${primerNombre(estado.seFue!)} ya no puede ir. Avisamos otra vez a los demás.',
            icono: Icons.info,
            tono: TonoNota.aviso,
          );
    final apretada = hojaApretada(context);
    final aLaVista = apretada
        ? [const BotonHeridos(), ?seFue, nota]
        : [
            _pasos(0),
            ?seFue,
            cuantos,
            nota,
            const BotonHeridos(),
          ];
    return Scaffold(
      body: MapaViaje(
        puntos: [punto],
        marcadores: [marcadorTu(punto)],
        alVolver: alVolver,
        ayuda: ayuda,
        estado: tarjetaViaje(
          context,
          titulo: 'Buscando quien te ayude',
          detalle: detalle,
          icono: Icons.sos,
        ),
        hoja: Hoja(
          separacion: Medidas.sm,
          recogidos: aLaVista.length,
          children: [
            ...aLaVista,
            ?detalleEnHoja(context, detalle, Icons.sos),
            if (apretada) cuantos,
            cancelar,
            if (apretada) _pasos(0),
          ],
        ),
      ),
    );
  }
}

/// AU3 · Alguien viene, para quien la pidió.
class AyudaViene extends ConsumerWidget {
  const new({
    required this.estado,
    required this.ahora,
    required this.ayuda,
    required this.alVolver,
    required this.alTerminar,
    required this.alCancelar,
    super.key,
  });

  final AuxilioEstado estado;
  final DateTime ahora;
  final Widget ayuda;
  final VoidCallback alVolver;
  final VoidCallback alTerminar;
  final VoidCallback alCancelar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = estado.actual!;
    final con = f.con;
    final aqui = f.punto ?? MapaCuba.cuba;
    final llego = f.llegadaEn != null;
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final visto = con?.visto;
    final edad = visto == null ? null : ahora.difference(visto);
    final viene =
        llego || edad == null || EdadPosicion.de(edad) == EdadPosicion.caducada
        ? null
        : con?.punto;
    // Con una posición vieja, un camino y una hora serían inventados.
    final alDia = viene != null && !estado.sinRed && edad! <= cercaAhora;
    final nombre = otroTexto(f);
    final (titulo, detalle) = con == null
        ? ('Ya no viene nadie', 'Quien iba a ayudarte borró su cuenta')
        : llego
        ? ('$nombre está contigo', 'Dile cuando termine')
        : (
            '$nombre va a ayudarte',
            viene == null
                ? 'Aún no sabemos por dónde viene'
                : estado.sinRed
                ? 'Visto ${aLasTexto(visto!, de24: de24)}'
                : 'Visto ${haceTexto(edad!)}',
          );
    final metros = viene == null
        ? 0
        : (const Distance()(viene, aqui) / 100).round() * 100;
    final terminar = con == null
        ? null
        : Boton(
            key: const Key('terminar-ayuda'),
            texto: 'Ya me ayudaron',
            icono: Icons.check_circle,
            alPulsar: alTerminar,
          );
    final acciones = _acciones(context, ref, con, [
      AccionRedonda(
        clave: const Key('cancelar-ayuda'),
        icono: Icons.close,
        texto: 'Cancelar',
        descripcion: 'Cancelar la ayuda',
        alPulsar: alCancelar,
      ),
      _emergencias(context),
    ]);
    final sinRed = estado.sinRed
        ? _sinRed(
            context,
            estado,
            con?.telefono == null
                ? 'Esto puede haber cambiado.'
                : 'Llamar y SMS funcionan.',
          )
        : null;
    final persona = con == null ? null : _Otro(con: con);
    return ConCamino(
      desde: alDia ? viene : null,
      hasta: aqui,
      tipo: con?.transporte ?? TipoTransporte.moto,
      builder: (context, camino) {
        final fila = viene == null
            ? null
            : FilaCamino(
                camino.resumen,
                alLlegar: 'muy cerca de ti',
                sinCamino: 'Estaba ${distanciaTexto(metros)} de ti',
              );
        final enHoja = detalleEnHoja(context, detalle, Icons.schedule);
        final apretada = hojaApretada(context);
        final aLaVista = apretada
            ? [?terminar, acciones, ?sinRed, ?enHoja, ?fila, ?persona]
            : [
                _pasos(llego ? 2 : 1),
                ?sinRed,
                ?enHoja,
                ?fila,
                ?persona,
                if (llego) _trato(f),
                ?terminar,
                acciones,
              ];
        return Scaffold(
          body: MapaViaje(
            puntos: [?viene, aqui],
            seguir: viene,
            trazo: camino.trazo,
            marcadores: [
              marcadorTu(aqui),
              if (viene != null)
                marcadorConductor(
                  viene,
                  icono: (con?.transporte ?? TipoTransporte.moto).icono,
                  hace: estado.sinRed
                      ? horaTexto(visto!, de24: de24)
                      : haceTexto(edad!),
                  tenue:
                      estado.sinRed ||
                      EdadPosicion.de(edad!) == EdadPosicion.haceRato,
                  descripcion:
                      '$nombre. $detalle, ${distanciaTexto(metros)} de ti',
                ),
            ],
            alVolver: alVolver,
            ayuda: ayuda,
            estado: tarjetaViaje(
              context,
              titulo: titulo,
              detalle: detalle,
              icono: Icons.handyman,
            ),
            hoja: Hoja(
              separacion: Medidas.sm,
              recogidos: aLaVista.length,
              children: [
                ...aLaVista,
                if (apretada || !llego) _trato(f),
                ..._telefono(con),
                if (apretada) _pasos(llego ? 2 : 1),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// AU3 · Yendo a ayudar. Su posición sale del GPS mientras mira la pantalla: no usa la red.
class VoyAAyudar extends ConsumerStatefulWidget {
  const new({
    required this.estado,
    required this.ahora,
    required this.ayuda,
    required this.alVolver,
    required this.alLlegar,
    required this.alTerminar,
    required this.alDejar,
    super.key,
    this.fallo,
  });

  final AuxilioEstado estado;
  final DateTime ahora;
  final Widget ayuda;
  final VoidCallback alVolver;

  /// Con lo que falta, en metros; null si no se sabe.
  final void Function(double? metros) alLlegar;
  final VoidCallback alTerminar;
  final VoidCallback alDejar;

  /// Por qué no salió «Ya llegué».
  final String? fallo;

  @override
  ConsumerState<VoyAAyudar> createState() => _VoyAAyudarState();
}

class _VoyAAyudarState extends ConsumerState<VoyAAyudar>
    with EnPrimerPlano<VoyAAyudar> {
  LecturaGps? _yo;
  StreamSubscription<LecturaGps>? _escucha;

  @override
  void alCambiarPlano({required bool visible}) {
    unawaited(_escucha?.cancel());
    _escucha = !visible
        ? null
        : ref
              .read(gpsProvider)
              .moverse(cada: const Duration(seconds: 5), metros: 10)
              .listen(
                (l) => setState(() => _yo = l),
                // Sin permiso queda el mapa con quien espera.
                onError: (Object _) {},
              );
  }

  @override
  void dispose() {
    unawaited(_escucha?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final estado = widget.estado;
    final f = estado.actual!;
    final con = f.con;
    final alli = f.punto;
    final yo = _yo?.punto;
    final llego = f.llegadaEn != null;
    final nombre = otroTexto(f);
    final metros = yo == null || alli == null
        ? null
        : const Distance()(yo, alli);
    final (titulo, detalle) = llego
        ? ('Ya estás con $nombre', 'Le avisamos que llegaste')
        : (
            'Vas a ayudar a $nombre',
            metros == null
                ? f.tipo
                : '${f.tipo} · ${distanciaTexto((metros / 100).round() * 100)}',
          );
    final principal = llego
        ? Boton(
            key: const Key('terminar-ayuda'),
            texto: 'Ya lo ayudé',
            icono: Icons.check,
            alPulsar: widget.alTerminar,
          )
        : Boton(
            key: const Key('llegue-ayuda'),
            texto: 'Ya llegué',
            icono: Icons.location_on,
            cargando: estado.enviando,
            alPulsar: () => widget.alLlegar(metros),
          );
    final acciones = _acciones(context, ref, con, [
      if (!llego)
        AccionRedonda(
          clave: const Key('cancelar-ayuda'),
          icono: Icons.close,
          texto: 'No puedo ir',
          alPulsar: widget.alDejar,
        ),
      _emergencias(context),
    ]);
    final avisos = [
      if (widget.fallo case final fallo?)
        ErrorViaje(fallo)
      else if (estado.sinRed)
        _sinRed(
          context,
          estado,
          con?.telefono == null
              ? 'Esto puede haber cambiado.'
              : 'Llamar y SMS funcionan.',
        ),
    ];
    final persona = con == null
        ? null
        : _Otro(con: con, detalle: f.tipo.toLowerCase());
    return ConCamino(
      desde: llego ? null : yo,
      hasta: alli,
      precision: _yo?.precision ?? 15,
      tipo:
          ref.watch(vehiculoGuardadoProvider).value?.tipo ??
          TipoTransporte.moto,
      builder: (context, camino) {
        final fila = llego
            ? null
            : FilaCamino(
                camino.resumen,
                alLlegar: 'estás donde $nombre',
                sinCamino: 'Buscando dónde estás…',
              );
        final enHoja = detalleEnHoja(context, detalle, Icons.sos);
        final apretada = hojaApretada(context);
        final aLaVista = apretada
            ? [principal, ...avisos, acciones, ?enHoja, ?fila, ?persona]
            : [
                _pasos(llego ? 2 : 1),
                ...avisos,
                ?enHoja,
                ?fila,
                ?persona,
                if (llego) _trato(f),
                principal,
                acciones,
              ];
        return Scaffold(
          body: MapaViaje(
            puntos: [
              ?yo,
              ?alli,
              if (yo == null && alli == null) MapaCuba.cuba,
            ],
            seguir: yo,
            trazo: camino.trazo,
            marcadores: [
              if (alli != null) marcadorAyuda(alli, nombre),
              if (yo != null) marcadorTu(yo),
            ],
            alVolver: widget.alVolver,
            ayuda: widget.ayuda,
            estado: tarjetaViaje(
              context,
              titulo: titulo,
              detalle: detalle,
              icono: llego ? Icons.check_circle : Icons.sos,
            ),
            hoja: Hoja(
              separacion: Medidas.sm,
              recogidos: aLaVista.length,
              children: [
                ...aLaVista,
                if (f.nota case final nota?)
                  Nota(texto: nota, icono: Icons.sticky_note_2),
                if (apretada || !llego) _trato(f),
                if (alli != null && !llego)
                  EnlaceMapas(
                    texto: 'Abrir en mi app de mapas',
                    punto: alli,
                    nombre: nombre,
                  ),
                ..._telefono(con),
                if (apretada) _pasos(llego ? 2 : 1),
              ],
            ),
          ),
        );
      },
    );
  }
}
