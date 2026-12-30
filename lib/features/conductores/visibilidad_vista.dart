import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/conductores/nombre_publico.dart';
import 'package:soliciviajemoto/features/conductores/numeros_ficha.dart';
import 'package:soliciviajemoto/features/conductores/opciones.dart';
import 'package:soliciviajemoto/features/conductores/tarifa_pantalla.dart';
import 'package:soliciviajemoto/features/conductores/visibilidad.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/niveles/insignia.dart';
import 'package:soliciviajemoto/features/niveles/nivel.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que ven de él los clientes ahora mismo. Lo apagado sin que el servidor lo sepa todavía se ve, y se dice.
@immutable
class LoQueVen {
  const new({
    required this.ficha,
    required this.telefono,
    required this.chapa,
    this.tarifa = false,
  });

  /// [telefono] y [chapa]: si los tiene puestos y se pueden enseñar.
  factory de(
    VisibilidadEstado estado, {
    required bool telefono,
    required bool chapa,
    bool tarifa = false,
  }) {
    bool seVe(Permiso p) =>
        (estado.permisos?.de(p) ?? false) || estado.porApagar.contains(p);
    final ficha = seVe(Permiso.ficha);
    return LoQueVen(
      ficha: ficha,
      telefono: ficha && telefono && seVe(Permiso.telefono),
      chapa: ficha && chapa && seVe(Permiso.chapa),
      tarifa: ficha && tarifa && seVe(Permiso.tarifa),
    );
  }

  final bool ficha;
  final bool telefono;
  final bool chapa;
  final bool tarifa;

  String get texto {
    if (!ficha)
      return 'Solo tu transporte y tu distancia, hasta que te eligen.';
    final cosas = [
      'tu nombre',
      'tu transporte',
      if (telefono) 'tu teléfono',
      if (chapa) 'tu chapa',
      if (tarifa) 'tu tarifa',
    ];
    final ultima = cosas.removeLast();
    return 'Ahora ven ${cosas.join(', ')} y $ultima.';
  }
}

/// D3 y D12 · Lo primero del perfil del conductor: qué ven de él ahora mismo y los interruptores que lo cambian. Encender
/// la ficha enseña antes cómo se verá; apagar es siempre un toque.
class VisibilidadConductor extends ConsumerWidget {
  const new({super.key});

  void _cambiarFicha(BuildContext context, WidgetRef ref, bool si) {
    if (si) return VistaFicha.abrir(context);
    unawaited(ref.read(visibilidadProvider.notifier).apagar(Permiso.ficha));
  }

  /// Lo apagado que aún se ve porque no ha llegado al servidor.
  static String _aunSeVe(VisibilidadEstado e, LoQueVen ven) {
    final cosas = [
      if (e.pendiente(Permiso.ficha)) 'Tu ficha aún se ve.',
      if (ven.telefono && e.pendiente(Permiso.telefono))
        'Tu teléfono aún se ve.',
      if (ven.chapa && e.pendiente(Permiso.chapa)) 'Tu chapa aún se ve.',
      if (ven.tarifa && e.pendiente(Permiso.tarifa)) 'Tu tarifa aún se ve.',
      if (e.pendiente(Permiso.guardarme)) 'Aún estás en sus listas.',
    ];
    return cosas.isEmpty
        ? ''
        : '${cosas.join(' ')} Se cambiará solo al volver la conexión.';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estado = ref.watch(visibilidadProvider);
    final vehiculo = ref.watch(vehiculoGuardadoProvider).value;
    final telefono = ref.watch(
      perfilProvider.select(
        (p) => (p.value?.telefonoVisible ?? false) && p.value?.telefono != null,
      ),
    );
    final permisos = estado.permisos;
    final fallo = estado.fallo;
    // Su transporte no lleva chapa: no se habla de ella. Mientras no se sepa, sí.
    final conChapa = vehiculo == null || vehiculo.chapa != null;
    // Apagada desde la app de control, ni se enseña ni se ofrece.
    final conTarifa = ref.watch(opcionesProvider.select((o) => o.tarifa));
    final tarifa = conTarifa ? permisos?.tarifa : null;
    final ven = LoQueVen.de(
      estado,
      telefono: telefono,
      chapa: conChapa,
      tarifa: tarifa != null,
    );
    final pendiente = _aunSeVe(estado, ven);
    return Tarjeta(
      key: const Key('visibilidad'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text(
              'Mi ficha',
              style: TextStyle(
                fontSize: Letra.grande,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: Medidas.s),
          if (fallo != null) ...[
            Nota(
              key: const Key('fallo-visibilidad'),
              texto: permisos == null
                  ? fallo.mensaje
                  : '${fallo.mensaje} Esto es lo último que se sabe.',
              icono: fallo.motivo == MotivoFallo.sinRed
                  ? Icons.cloud_off
                  : Icons.error,
              tono: TonoNota.error,
            ),
            const SizedBox(height: Medidas.s),
          ],
          if (permisos == null)
            if (fallo == null)
              const Nota(
                texto: 'Mirando cómo tienes tu ficha…',
                icono: Icons.hourglass_empty,
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: ChipOpcion(
                  key: const Key('reintentar-visibilidad'),
                  texto: 'Reintentar',
                  icono: Icons.refresh,
                  seleccionado: false,
                  alPulsar: ref.read(visibilidadProvider.notifier).actualizar,
                ),
              )
          else ...[
            Nota(
              key: const Key('lo-que-ven'),
              texto: ven.texto,
              icono: ven.ficha ? Icons.visibility : Icons.visibility_off,
              tono: ven.ficha ? TonoNota.exito : TonoNota.aviso,
            ),
            if (pendiente.isNotEmpty) ...[
              const SizedBox(height: Medidas.s),
              Nota(
                key: const Key('aun-se-ve'),
                texto: pendiente,
                icono: Icons.cloud_off,
                tono: TonoNota.aviso,
              ),
            ],
            const SizedBox(height: Medidas.xs),
            FilaInterruptor(
              key: const Key('interruptor-ficha'),
              titulo: 'Que me encuentren',
              icono: Icons.badge,
              detalle: permisos.ficha
                  ? null
                  : estado.porApagar.contains(Permiso.ficha)
                  ? _faltaEnviar(estado)
                  : 'Apagada',
              valor: permisos.ficha,
              cambiando: estado.encendiendo == Permiso.ficha,
              relleno: _relleno,
              alCambiar: (si) => _cambiarFicha(context, ref, si),
            ),
            _Interruptor(
              permiso: Permiso.guardarme,
              clave: 'guardarme',
              titulo: 'Que me guarden',
              icono: Icons.bookmark,
              encendido: null,
              apagado: 'Nadie te tiene guardado.',
              estado: estado,
            ),
            if (permisos.ficha) ...[
              if (conChapa)
                _InterruptorNumero(
                  permiso: Permiso.chapa,
                  clave: 'chapa',
                  estado: estado,
                  corto: true,
                ),
              if (telefono)
                _InterruptorNumero(
                  permiso: Permiso.telefono,
                  clave: 'telefono',
                  estado: estado,
                  corto: true,
                ),
            ],
            if (ref.watch(funcionesProvider.select((f) => f.niveles)))
              const InterruptorInsignia(relleno: _relleno, corto: true),
            if (conTarifa) ...[
              if (permisos.ficha && tarifa != null)
                _InterruptorNumero(
                  permiso: Permiso.tarifa,
                  clave: 'tarifa',
                  estado: estado,
                  corto: true,
                ),
              FilaAccion(
                key: const Key('poner-tarifa'),
                suelta: true,
                icono: Icons.sell,
                titulo: 'Mi tarifa',
                detalle: tarifa?.texto ?? 'Sin poner',
                alPulsar: () => TarifaPantalla.abrir(context),
              ),
            ],
            if (permisos.ficha)
              FilaAccion(
                key: const Key('ver-ficha'),
                suelta: true,
                icono: Icons.visibility,
                titulo: 'Ver mi ficha',
                alPulsar: () => VistaFicha.abrir(context),
              ),
          ],
        ],
      ),
    );
  }
}

const _relleno = EdgeInsets.symmetric(vertical: Medidas.s);

/// Apagado aquí; el servidor aún no lo sabe.
String _faltaEnviar(VisibilidadEstado e) =>
    e.sinEnviar ? 'Falta enviarlo' : 'Enviándolo…';

/// Un permiso que se apaga al momento, también sin red, y para encenderse necesita al servidor. Lo que falle sale debajo.
class _Interruptor extends ConsumerStatefulWidget {
  const new({
    required this.permiso,
    required this.clave,
    required this.titulo,
    required this.encendido,
    required this.apagado,
    required this.estado,
    this.icono,
  });

  final Permiso permiso;

  /// Para las claves de sus piezas.
  final String clave;
  final String titulo;

  final IconData? icono;

  /// Lo que se explica debajo, según esté. Encendido puede no decir nada: lo explica el «?».
  final String? encendido;
  final String apagado;
  final VisibilidadEstado estado;

  @override
  ConsumerState<_Interruptor> createState() => _InterruptorState();
}

class _InterruptorState extends ConsumerState<_Interruptor> {
  /// Por qué no se pudo encender.
  PedidoFallido? _fallo;

  Future<void> _cambiar(bool si) async {
    final control = ref.read(visibilidadProvider.notifier);
    setState(() => _fallo = null);
    if (!si) return control.apagar(widget.permiso);
    try {
      await control.encender(widget.permiso);
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final permisos = w.estado.permisos;
    final si = permisos?.de(w.permiso) ?? false;
    // Con la ficha apagada, sus números no los ve nadie: no hay de qué avisar. Si aún falta apagarla, sí.
    final seVe =
        w.permiso == Permiso.guardarme ||
        (permisos?.ficha ?? false) ||
        w.estado.porApagar.contains(Permiso.ficha);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilaInterruptor(
          key: Key('interruptor-${w.clave}'),
          titulo: w.titulo,
          icono: w.icono,
          detalle: si
              ? w.encendido
              : seVe && w.estado.porApagar.contains(w.permiso)
              ? _faltaEnviar(w.estado)
              : w.apagado,
          valor: si,
          cambiando: w.estado.encendiendo == w.permiso,
          relleno: _relleno,
          alCambiar: (si) => unawaited(_cambiar(si)),
        ),
        if (_fallo case final fallo?)
          Nota(
            key: Key('fallo-${w.clave}'),
            texto: 'Sigue apagado. ${fallo.mensaje}',
            icono: Icons.error,
            tono: TonoNota.error,
          ),
      ],
    );
  }
}

/// «Enseñar mi tarifa», el mismo del perfil, para la pantalla de la tarifa.
class InterruptorTarifa extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _InterruptorNumero(
    permiso: Permiso.tarifa,
    clave: 'pantalla-tarifa',
    estado: ref.watch(visibilidadProvider),
  );
}

/// Teléfono, chapa o tarifa en la ficha. El mismo texto en el perfil y en la vista previa.
class _InterruptorNumero extends StatelessWidget {
  const new({
    required this.permiso,
    required this.clave,
    required this.estado,
    this.corto = false,
  });

  final Permiso permiso;
  final String clave;
  final VisibilidadEstado estado;

  /// En el perfil, bajo «Mi ficha»: título corto y, encendido, sin explicación.
  final bool corto;

  @override
  Widget build(BuildContext context) {
    final (titulo, encendido, apagado) = switch (permiso) {
      Permiso.telefono => (
        'Enseñar mi teléfono',
        'Se ve en tu ficha y te buscan por él',
        'Oculto: solo quien te elige',
      ),
      Permiso.tarifa => (
        'Enseñar mi tarifa',
        'Se ve en tu ficha',
        'Oculta: no se ve en tu ficha',
      ),
      _ => (
        'Enseñar mi chapa',
        'Se ve en tu ficha y te buscan por ella',
        'Oculta: solo quien te elige',
      ),
    };
    return _Interruptor(
      permiso: permiso,
      clave: clave,
      titulo: !corto
          ? titulo
          : switch (permiso) {
              Permiso.telefono => 'Mi teléfono',
              Permiso.tarifa => 'Enseñar tarifa',
              _ => 'Mi chapa',
            },
      icono: !corto
          ? null
          : switch (permiso) {
              Permiso.telefono => Icons.call,
              Permiso.tarifa => Icons.visibility,
              _ => Icons.pin,
            },
      encendido: corto ? null : encendido,
      apagado: apagado,
      estado: estado,
    );
  }
}

/// La ficha tal como la verán, qué significa activarla y el botón de hacerlo.
class VistaFicha extends ConsumerStatefulWidget {
  const new({super.key});

  static void abrir(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const VistaFicha()))
          .ignore();

  @override
  ConsumerState<VistaFicha> createState() => _VistaFichaState();
}

class _VistaFichaState extends ConsumerState<VistaFicha> {
  late Future<Vehiculo?> _vehiculo = _leer();
  PedidoFallido? _fallo;

  Future<Vehiculo?> _leer() => ref.read(perfilProvider.notifier).vehiculo();

  Future<void> _activar() async {
    setState(() => _fallo = null);
    try {
      await ref.read(visibilidadProvider.notifier).encender(Permiso.ficha);
      if (mounted) Navigator.of(context).pop();
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    }
  }

  List<Widget> _previa(Vehiculo v, Perfil perfil, VisibilidadEstado estado) {
    final suTarifa = ref.watch(opcionesProvider.select((o) => o.tarifa))
        ? estado.permisos?.tarifa
        : null;
    final tarifa = (estado.permisos?.verTarifa ?? false) ? suTarifa : null;
    final suTelefono = perfil.telefonoVisible ? perfil.telefono : null;
    final permisos = estado.permisos;
    final nivel = ref.watch(nivelProvider);
    final insignia = nivel.ensena && nivel.datos!.nivel > 1
        ? nivel.datos!.nombre
        : null;
    final telefono = (permisos?.telefono ?? false) ? suTelefono : null;
    final chapa = (permisos?.chapa ?? false) ? v.chapa : null;
    // Como lo recorta el servidor.
    final nombre = nombrePublico(perfil.nombre);
    final porDonde = switch ((telefono != null, chapa != null)) {
      (true, true) => 'tu nombre, tu teléfono y tu chapa',
      (true, false) => 'tu nombre y tu teléfono',
      (false, true) => 'tu nombre y tu chapa',
      (false, false) => 'tu nombre',
    };
    final oculto = switch ((
      suTelefono != null && telefono == null,
      v.chapa != null && chapa == null,
    )) {
      (true, true) => 'Tu teléfono y tu chapa no se ven: los tienes ocultos.',
      (true, false) => 'Tu teléfono no se ve: lo tienes oculto.',
      (false, true) => 'Tu chapa no se ve: la tienes oculta.',
      (false, false) => null,
    };
    return [
      Tarjeta(
        key: const Key('previa-ficha'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DatosConductor(
              nombre: nombre,
              tipo: v.tipo,
              marca: v.marca,
              color: v.color,
              disponible: perfil.disponible,
              nivel: insignia,
            ),
            if (telefono != null || chapa != null || tarifa != null) ...[
              const SizedBox(height: Medidas.sm),
              NumerosVista(
                telefono: telefono,
                chapa: chapa,
                tarifa: tarifa,
                soloVer: true,
                origen: null,
              ),
            ],
          ],
        ),
      ),
      if (nombre != perfil.nombre.trim()) ...[
        const SizedBox(height: Medidas.sm),
        const Nota(
          key: Key('un-apellido'),
          texto: 'Sales con un solo apellido. Quien viaja contigo ve tu nombre entero.',
          icono: Icons.person,
        ),
      ],
      if (oculto != null) ...[
        const SizedBox(height: Medidas.sm),
        Nota(
          key: const Key('numeros-ocultos'),
          texto: oculto,
          icono: Icons.visibility_off,
        ),
      ],
      const SizedBox(height: Medidas.m),
      if (suTelefono != null || v.chapa != null || suTarifa != null)
        Tarjeta(
          relleno: const EdgeInsets.symmetric(
            horizontal: Medidas.m,
            vertical: Medidas.s,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (suTelefono != null)
                _InterruptorNumero(
                  permiso: Permiso.telefono,
                  clave: 'previa-telefono',
                  estado: estado,
                ),
              if (v.chapa != null)
                _InterruptorNumero(
                  permiso: Permiso.chapa,
                  clave: 'previa-chapa',
                  estado: estado,
                ),
              if (suTarifa != null)
                _InterruptorNumero(
                  permiso: Permiso.tarifa,
                  clave: 'previa-tarifa',
                  estado: estado,
                ),
            ],
          ),
        ),
      const SizedBox(height: Medidas.sm),
      Nota(
        key: const Key('por-donde'),
        texto: 'Te encuentran por lo que se ve: $porDonde.',
        icono: Icons.search,
      ),
      if (telefono != null) ...[
        const SizedBox(height: Medidas.sm),
        const Nota(
          key: Key('aviso-llamadas'),
          texto: 'Con tu teléfono a la vista, cualquier cliente puede llamarte o escribirte, aunque no te haya pedido un viaje.',
          icono: Icons.call,
        ),
      ],
      const SizedBox(height: Medidas.sm),
      const Nota(
        texto: 'En el mapa sales solo si estás disponible, y con una posición aproximada.',
        icono: Icons.lock,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(visibilidadProvider);
    final perfil = ref.watch(perfilProvider).value;
    final activa = estado.permisos?.ficha ?? false;
    return FutureBuilder<Vehiculo?>(
      future: _vehiculo,
      builder: (context, respuesta) {
        final listo = respuesta.connectionState == ConnectionState.done;
        final v = respuesta.data;
        final previa = listo && v != null && perfil != null;
        return PantallaConPie(
          cabecera: Cabecera(
            titulo: activa ? 'Así ven tu ficha' : 'Así se verá tu ficha',
            accion: const BotonAyuda(guia: guiaFicha, vidrio: false),
          ),
          cuerpo: [
            if (previa)
              ..._previa(v, perfil, estado)
            else if (!listo)
              const Padding(
                padding: EdgeInsets.all(Medidas.xl),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              const Nota(
                key: Key('previa-sin-datos'),
                texto: 'No pudimos traer los datos de tu transporte para enseñarte la ficha.',
                icono: Icons.cloud_off,
                tono: TonoNota.error,
              ),
              const SizedBox(height: Medidas.sm),
              Boton(
                key: const Key('reintentar-previa'),
                texto: 'Reintentar',
                icono: Icons.refresh,
                tipo: TipoBoton.tonal,
                alPulsar: () => setState(() => _vehiculo = _leer()),
              ),
            ],
          ],
          pie: [
            if (_fallo case final fallo?) ...[
              Nota(
                key: const Key('fallo-activar-ficha'),
                texto: 'Tu ficha sigue apagada. ${fallo.mensaje}',
                icono: Icons.error,
                tono: TonoNota.error,
              ),
              const SizedBox(height: Medidas.s),
            ],
            if (previa && !activa) ...[
              Boton(
                key: const Key('activar-ficha'),
                texto: _fallo == null ? 'Activar mi ficha' : 'Reintentar',
                cargando: estado.encendiendo == Permiso.ficha,
                // Si se está cambiando un número, aún no se sabe qué se activaría.
                alPulsar: estado.encendiendo == null ? _activar : null,
              ),
              const SizedBox(height: Medidas.sm),
            ],
            Boton(
              key: const Key('cerrar-ficha'),
              texto: activa ? 'Cerrar' : 'Ahora no',
              tipo: TipoBoton.tonal,
              alPulsar: estado.encendiendo != null
                  ? null
                  : () => Navigator.of(context).pop(),
            ),
          ],
        );
      },
    );
  }
}
