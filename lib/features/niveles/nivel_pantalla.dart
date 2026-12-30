import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/niveles/insignia.dart';
import 'package:soliciviajemoto/features/niveles/nivel.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// NI1 · «Mi nivel»: dónde está, qué tiene, cuánto falta y, si va a bajar, hasta cuándo y cómo evitarlo.
class NivelPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<NivelPantalla> createState() => _NivelPantallaState();
}

class _NivelPantallaState extends ConsumerState<NivelPantalla> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(nivelProvider.notifier).abrir());
    });
  }

  @override
  Widget build(BuildContext context) {
    final encendida = ref.watch(funcionesProvider.select((f) => f.niveles));
    final conInvitar = ref.watch(
      funcionesProvider.select((f) => f.referidos != null),
    );
    final estado = ref.watch(nivelProvider);
    final datos = estado.datos;
    final fallo = estado.fallo;
    final cabecera = Cabecera(
      titulo: 'Mi nivel',
      accion: const BotonAyuda(guia: guiaNivel, vidrio: false),
    );
    if (!encendida || datos == null) {
      return PantallaConPie(
        cabecera: cabecera,
        cuerpo: [
          if (!encendida && !estado.cargando)
            const MensajeCentrado(titulo: yaNoEsta, icono: Icons.block)
          else if (fallo != null)
            MensajeCentrado(titulo: fallo, icono: Icons.cloud_off)
          else
            const Padding(
              padding: EdgeInsets.all(Medidas.l),
              child: Center(
                child: CircularProgressIndicator(semanticsLabel: 'Cargando'),
              ),
            ),
        ],
        pie: [
          if (encendida && fallo != null)
            Boton(
              key: const Key('reintentar-nivel'),
              texto: 'Reintentar',
              icono: Icons.refresh,
              alPulsar: () => ref.read(nivelProvider.notifier).abrir(),
            ),
        ],
      );
    }
    final ahora = ref.read(relojProvider)();
    // Guardado de hace tiempo, el plazo pudo pasar: no se dice «antes del» de una fecha vieja.
    final aviso = switch (datos.aviso) {
      final a? when a.baja.isAfter(ahora) => a,
      _ => null,
    };
    return PantallaConPie(
      cabecera: cabecera,
      cuerpo: [
        if (fallo != null) ...[
          Nota(
            key: const Key('nivel-guardado'),
            texto: switch (estado.visto) {
              final visto? =>
                '$fallo Esto es lo visto: ${fechaPasadaTexto(visto, ahora).toLowerCase()}, '
                    '${horaTexto(visto, de24: MediaQuery.alwaysUse24HourFormatOf(context))}.',
              null => fallo,
            },
            icono: Icons.cloud_off,
            tono: TonoNota.aviso,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (aviso != null) ...[
          Nota(
            key: const Key('aviso-bajar'),
            texto:
                'Haz un viaje antes del ${fechaLargaTexto(aviso.baja, ahora)}. '
                'Llevas ${aviso.dias} días sin viajes: a los ${aviso.limite} bajas a ${datos.nombres[datos.nivel - 2]}.',
            icono: Icons.warning,
            tono: TonoNota.aviso,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (datos.vuelve case final vuelve?) ...[
          Nota(
            key: const Key('nivel-vuelve'),
            texto:
                'Con un viaje terminado vuelves a ${datos.nombres[vuelve - 1]}.',
            icono: Icons.replay,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        _Camino(datos),
        const SizedBox(height: Medidas.sm),
        if (aviso != null)
          ..._perderia(datos)
        else ...[
          ..._falta(context, datos, conInvitar),
          const _Titulo('Lo que tienes'),
          ListaFilas(key: const Key('nivel-tienes'), filas: _tiene(datos)),
          if (datos.nivel > 1) ...[
            const SizedBox(height: Medidas.sm),
            const InterruptorInsignia(),
          ],
          if (datos.nivel < 3) ...[
            const SizedBox(height: Medidas.sm),
            _Titulo('Con ${datos.nombres[datos.nivel]}'),
            ListaFilas(filas: [_siguiente(datos)]),
          ],
        ],
      ],
      pie: const [],
    );
  }

  static List<Widget> _falta(
    BuildContext context,
    MiNivel d,
    bool conInvitar,
  ) {
    final p = Paleta.de(context);
    if (d.nivel == 3) {
      return const [
        Nota(
          key: Key('nivel-falta'),
          texto: 'Estás en el nivel más alto.',
          icono: Icons.emoji_events,
        ),
        SizedBox(height: Medidas.sm),
      ];
    }
    final meta = d.metasViajes[d.nivel];
    final faltan = meta - d.viajes;
    // Ya los tiene: sube con su próximo viaje, y eso lo dice «vuelve».
    if (faltan <= 0) return const [];
    final siguiente = d.nombres[d.nivel];
    final invitados = d.metasInvitados[d.nivel];
    return [
      Tarjeta(
        key: const Key('nivel-falta'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${faltan == 1 ? 'Te falta' : 'Te faltan'} ${viajesTexto(faltan)} para $siguiente',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: Medidas.s),
            ExcludeSemantics(
              child: LinearProgressIndicator(
                value: d.viajes / meta,
                minHeight: 10,
                borderRadius: BorderRadius.circular(Medidas.radioPildora),
              ),
            ),
            const SizedBox(height: Medidas.s),
            Text(
              [
                'Llevas ${d.viajes} de $meta.',
                if (conInvitar || d.invitados > 0)
                  'O con $invitados invitados que cuenten: llevas ${d.invitados}.',
              ].join(' '),
              style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
            ),
            if (d.topeCliente case final tope?) ...[
              const SizedBox(height: Medidas.xs),
              Text(
                '${tope == 1 ? 'Suma' : 'Suman hasta'} ${viajesTexto(tope)} al mes con cada cliente; '
                'los demás los cobras igual.',
                key: const Key('nivel-tope'),
                style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: Medidas.sm),
    ];
  }

  static Widget _fila(
    IconData icono,
    String titulo,
    String detalle, {
    Tono tono = Tono.exito,
  }) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: Medidas.m,
      vertical: Medidas.s,
    ),
    child: Row(
      children: [
        IconoCirculo(icono: icono, tono: tono),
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
              Text(detalle, style: const TextStyle(fontSize: Letra.pequeno)),
            ],
          ),
        ),
      ],
    ),
  );

  /// Nunca dice que algo falte: en el primer nivel tiene todo para trabajar.
  static List<Widget> _tiene(MiNivel d) {
    final km = d.km[d.nivel - 1];
    final descuento = d.descuento[d.nivel - 1];
    return [
      if (km > 0)
        _fila(
          Icons.radar,
          'Ves solicitudes $km km más lejos',
          '${d.kmBase + km} km en vez de ${d.kmBase}',
        ),
      if (descuento > 0)
        _fila(Icons.savings, 'Pagas un $descuento % menos', 'En tu plan'),
      if (km == 0 && descuento == 0)
        _fila(
          Icons.check_circle,
          'Todo para trabajar',
          'Solicitudes, ofertas y mapa',
        ),
    ];
  }

  static Widget _siguiente(MiNivel d) {
    final km = d.km[d.nivel];
    final descuento = d.descuento[d.nivel];
    final que = [
      if (km > 0) 'Ves $km km más lejos',
      if (descuento > 0) 'pagas un $descuento % menos',
    ].join(' y ');
    return _fila(
      Icons.workspace_premium,
      que.isEmpty ? 'La insignia ${d.nombres[d.nivel]}' : _mayuscula(que),
      que.isEmpty ? 'En tu ficha' : 'Y la insignia en tu ficha',
      tono: Tono.neutro,
    );
  }

  static String _mayuscula(String t) => '${t[0].toUpperCase()}${t.substring(1)}';

  /// Solo para quien ya subió: lo que cambia si baja un nivel.
  static List<Widget> _perderia(MiNivel d) {
    final i = d.nivel - 1;
    final km = d.km[i];
    final descuento = d.descuento[i];
    return [
      const _Titulo('Lo que perderías'),
      ListaFilas(
        key: const Key('nivel-tienes'),
        filas: [
          if (km > d.km[i - 1])
            _fila(
              Icons.radar,
              'Ver solicitudes $km km más lejos',
              'Volverías a ${d.kmBase + d.km[i - 1]} km',
              tono: Tono.neutro,
            ),
          if (descuento > d.descuento[i - 1])
            _fila(
              Icons.savings,
              'Pagar un $descuento % menos',
              d.descuento[i - 1] == 0
                  ? 'Volverías al precio normal'
                  : 'Volverías a un ${d.descuento[i - 1]} % menos',
              tono: Tono.neutro,
            ),
          _fila(
            Icons.badge,
            'Insignia ${d.nombre} en tu ficha',
            'Vuelve al subir otra vez',
            tono: Tono.neutro,
          ),
        ],
      ),
    ];
  }
}

class _Titulo extends StatelessWidget {
  const new(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Medidas.s),
    child: Semantics(
      header: true,
      child: Text(
        texto,
        style: const TextStyle(
          fontSize: Letra.cuerpo,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

/// Los tres niveles seguidos: hecho, el suyo y los que faltan, con icono además del color.
class _Camino extends StatelessWidget {
  const new(this.datos);

  final MiNivel datos;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Tarjeta(
      key: const Key('nivel-camino'),
      relleno: const EdgeInsets.symmetric(
        horizontal: Medidas.s,
        vertical: Medidas.m,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var n = 1; n <= 3; n++)
            Expanded(
              child: MergeSemantics(
                child: Semantics(
                  selected: n == datos.nivel,
                  child: Column(
                    children: [
                      IconoCirculo(
                        icono: n < datos.nivel
                            ? Icons.check
                            : Icons.workspace_premium,
                        tono: n < datos.nivel
                            ? Tono.exito
                            : n == datos.nivel
                            ? Tono.solido
                            : Tono.neutro,
                        grande: true,
                      ),
                      const SizedBox(height: Medidas.xs),
                      // Un nombre largo se encoge: no se parte por la mitad.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          datos.nombres[n - 1],
                          style: const TextStyle(
                            fontSize: Letra.cuerpo,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        n == 1
                            ? 'Al inicio'
                            : viajesTexto(datos.metasViajes[n - 1]),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          color: p.tenue,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
