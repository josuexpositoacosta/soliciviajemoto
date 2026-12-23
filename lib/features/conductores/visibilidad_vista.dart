import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/conductores/numeros_ficha.dart';
import 'package:soliciviajemoto/features/conductores/visibilidad.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// D3 y D12 · En el perfil del conductor: su ficha pública, si enseña teléfono y chapa, y si le pueden guardar. Encender la
/// ficha enseña antes cómo se verá; apagar es siempre un toque.
class VisibilidadConductor extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<VisibilidadConductor> createState() =>
      _VisibilidadConductorState();
}

class _VisibilidadConductorState extends ConsumerState<VisibilidadConductor> {
  /// Su transporte no lleva chapa: no se habla de ella. Sale de la copia del teléfono, sin pedir nada.
  bool _sinChapa = false;

  @override
  void initState() {
    super.initState();
    unawaited(_mirarChapa());
  }

  Future<void> _mirarChapa() async {
    final usuario = ref.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    final datos = await ref
        .read(copiaLocalProvider)
        .leer(usuario, ParteCopia.vehiculo);
    if (!mounted || datos == null) return;
    setState(() => _sinChapa = datos['chapa'] == null);
  }

  Future<void> _verFicha() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _HojaFicha(),
    );
    // La vista previa trajo los datos de su transporte.
    if (mounted) await _mirarChapa();
  }

  void _cambiarFicha(bool si) {
    if (si) return unawaited(_verFicha());
    unawaited(ref.read(visibilidadProvider.notifier).apagar(Permiso.ficha));
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(visibilidadProvider);
    final permisos = estado.permisos;
    final fallo = estado.fallo;
    return Column(
      key: const Key('visibilidad'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EtiquetaGrupo('Cómo te ven los clientes'),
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
            error: true,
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
          FilaInterruptor(
            key: const Key('interruptor-ficha'),
            titulo: 'Ficha pública',
            detalle: permisos.ficha
                ? 'Encendida: te encuentran por lo que enseñas en ella.'
                : estado.porApagar.contains(Permiso.ficha)
                ? 'Se apagará en cuanto llegue al servidor.'
                : 'Apagada: solo se ve qué transporte llevas y a qué distancia estás.',
            valor: permisos.ficha,
            cambiando: estado.encendiendo == Permiso.ficha,
            alCambiar: _cambiarFicha,
          ),
          if (estado.pendiente(Permiso.ficha))
            const _PorApagar(key: Key('ficha-por-apagar')),
          const SizedBox(height: Medidas.s),
          if (permisos.ficha) ...[
            _InterruptorNumero(
              permiso: Permiso.telefono,
              clave: 'telefono',
              estado: estado,
            ),
            const SizedBox(height: Medidas.s),
            if (!_sinChapa) ...[
              _InterruptorNumero(
                permiso: Permiso.chapa,
                clave: 'chapa',
                estado: estado,
              ),
              const SizedBox(height: Medidas.s),
            ],
            EnlaceAccion(
              key: const Key('ver-ficha'),
              texto: 'Ver mi ficha',
              icono: Icons.visibility,
              alPulsar: _verFicha,
            ),
          ],
          _Interruptor(
            permiso: Permiso.guardarme,
            clave: 'guardarme',
            titulo: 'Que me guarden mis clientes',
            encendido: 'Quien ya viajó contigo puede guardarte para llamarte otro día. Si lo apagas, sales de todas sus listas.',
            apagado: 'Nadie te tiene guardado. Si lo enciendes, tendrán que guardarte de nuevo.',
            apagando:
                'Saldrás de todas sus listas en cuanto llegue al servidor.',
            estado: estado,
          ),
        ],
      ],
    );
  }
}

/// Un permiso que se apaga al momento, también sin red, y para encenderse necesita al servidor. Lo que falte o falle sale debajo.
class _Interruptor extends ConsumerStatefulWidget {
  const new({
    required this.permiso,
    required this.clave,
    required this.titulo,
    required this.encendido,
    required this.apagado,
    required this.apagando,
    required this.estado,
  });

  final Permiso permiso;

  /// Para las claves de sus piezas.
  final String clave;
  final String titulo;

  /// Lo que se explica debajo, según esté. [apagando]: el servidor aún no lo sabe, así que no se da por hecho.
  final String encendido;
  final String apagado;
  final String apagando;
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
          detalle: si
              ? w.encendido
              : seVe && w.estado.porApagar.contains(w.permiso)
              ? w.apagando
              : w.apagado,
          valor: si,
          cambiando: w.estado.encendiendo == w.permiso,
          alCambiar: (si) => unawaited(_cambiar(si)),
        ),
        if (seVe && w.estado.pendiente(w.permiso))
          _PorApagar(key: Key('${w.clave}-por-apagar')),
        if (_fallo case final fallo?) ...[
          const SizedBox(height: Medidas.s),
          Nota(
            key: Key('fallo-${w.clave}'),
            texto: 'Sigue apagado. ${fallo.mensaje}',
            icono: Icons.error,
            error: true,
          ),
        ],
      ],
    );
  }
}

/// Teléfono o chapa en la ficha. El mismo texto en el perfil y en la vista previa.
class _InterruptorNumero extends StatelessWidget {
  const new({required this.permiso, required this.clave, required this.estado});

  final Permiso permiso;
  final String clave;
  final VisibilidadEstado estado;

  @override
  Widget build(BuildContext context) {
    final telefono = permiso == Permiso.telefono;
    return _Interruptor(
      permiso: permiso,
      clave: clave,
      titulo: telefono ? 'Enseñar mi teléfono' : 'Enseñar mi chapa',
      encendido: telefono
          ? 'Se ve en tu ficha y te encuentran por él. Cualquier cliente puede llamarte.'
          : 'Se ve en tu ficha y te encuentran por ella.',
      apagado: telefono
          ? 'Oculto: solo lo ve quien viaja contigo, y nadie te encuentra por él.'
          : 'Oculta: solo la ve quien viaja contigo, y nadie te encuentra por ella.',
      apagando: 'Se ocultará en cuanto llegue al servidor.',
      estado: estado,
    );
  }
}

/// Apagado en el teléfono, sin confirmar por el servidor.
class _PorApagar extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(top: Medidas.s),
    child: Nota(
      texto: 'Falta que llegue al servidor: hasta entonces los clientes pueden seguir viéndolo. Se enviará solo al volver la conexión.',
      icono: Icons.cloud_off,
      error: true,
    ),
  );
}

/// La ficha tal como la verán, qué significa activarla y el botón de hacerlo.
class _HojaFicha extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_HojaFicha> createState() => _HojaFichaState();
}

class _HojaFichaState extends ConsumerState<_HojaFicha> {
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
    final suTelefono = perfil.telefonoVisible ? perfil.telefono : null;
    final permisos = estado.permisos;
    final telefono = (permisos?.telefono ?? false) ? suTelefono : null;
    final chapa = (permisos?.chapa ?? false) ? v.chapa : null;
    final porDonde = switch ((telefono != null, chapa != null)) {
      (true, true) => 'tu nombre, tu teléfono y tu chapa',
      (true, false) => 'tu nombre y tu teléfono',
      (false, true) => 'tu nombre y tu chapa',
      (false, false) => 'tu nombre',
    };
    return [
      Tarjeta(
        key: const Key('previa-ficha'),
        color: Paleta.de(context).superficieAlta,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DatosConductor(
              nombre: perfil.nombre,
              tipo: v.tipo,
              marca: v.marca,
              color: v.color,
              disponible: perfil.disponible,
            ),
            if (telefono != null || chapa != null) ...[
              const SizedBox(height: Medidas.sm),
              NumerosVista(telefono: telefono, chapa: chapa, soloVer: true),
            ],
          ],
        ),
      ),
      Nota(
        key: const Key('por-donde'),
        texto:
            'Lo que se ve es por lo que te encuentran: $porDonde. Lo que ocultes, ni se ve ni sirve para buscarte.',
        icono: Icons.search,
      ),
      if (telefono != null)
        const Nota(
          key: Key('aviso-llamadas'),
          texto: 'Con tu teléfono a la vista, cualquier cliente puede llamarte o escribirte, aunque no te haya pedido un viaje.',
          icono: Icons.call,
        ),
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
      const Nota(
        texto: 'En el mapa solo sales cuando estás disponible, y con una posición aproximada.',
        icono: Icons.location_on,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(visibilidadProvider);
    final perfil = ref.watch(perfilProvider).value;
    final activa = estado.permisos?.ficha ?? false;
    return SingleChildScrollView(
      child: FutureBuilder<Vehiculo?>(
        future: _vehiculo,
        builder: (context, respuesta) {
          final listo = respuesta.connectionState == ConnectionState.done;
          final v = respuesta.data;
          final previa = listo && v != null && perfil != null;
          return Hoja(
            children: [
              Semantics(
                header: true,
                child: Text(
                  activa ? 'Así ven tu ficha' : 'Así se verá tu ficha',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (previa)
                ..._previa(v, perfil, estado)
              else if (!listo)
                const Center(child: CircularProgressIndicator())
              else ...[
                const Nota(
                  key: Key('previa-sin-datos'),
                  texto: 'No pudimos traer los datos de tu transporte para enseñarte la ficha.',
                  icono: Icons.cloud_off,
                  error: true,
                ),
                Boton(
                  key: const Key('reintentar-previa'),
                  texto: 'Reintentar',
                  icono: Icons.refresh,
                  tipo: TipoBoton.tonal,
                  alPulsar: () => setState(() => _vehiculo = _leer()),
                ),
              ],
              if (_fallo case final fallo?)
                Nota(
                  key: const Key('fallo-activar-ficha'),
                  texto: 'Tu ficha sigue apagada. ${fallo.mensaje}',
                  icono: Icons.error,
                  error: true,
                ),
              if (previa && !activa)
                Boton(
                  key: const Key('activar-ficha'),
                  texto: 'Activar mi ficha',
                  cargando: estado.encendiendo == Permiso.ficha,
                  // Si se está cambiando un número, aún no se sabe qué se activaría.
                  alPulsar: estado.encendiendo == null ? _activar : null,
                ),
              Boton(
                key: const Key('cerrar-ficha'),
                texto: activa ? 'Cerrar' : 'Ahora no',
                tipo: TipoBoton.tonal,
                alPulsar: estado.encendiendo != null
                    ? null
                    : () => Navigator.of(context).pop(),
              ),
              SizedBox(height: MediaQuery.paddingOf(context).bottom),
            ],
          );
        },
      ),
    );
  }
}
