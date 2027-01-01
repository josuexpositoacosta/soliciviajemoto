import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/actualizar/aviso_version.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/confirmar_salir.dart';
import 'package:soliciviajemoto/features/auxilio/piezas_auxilio.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores_vista.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/volver_a_comprobar.dart';
import 'package:soliciviajemoto/features/numero/numero_pantalla.dart';
import 'package:soliciviajemoto/features/pago/ayuda_pago_pantalla.dart';
import 'package:soliciviajemoto/features/pago/boton_pagar.dart';
import 'package:soliciviajemoto/features/pago/pagar_pantalla.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// P12 · La licencia no deja usar la app en este teléfono: por qué y qué hacer.
/// Un título, una explicación y un botón por causa.
///
/// Un viaje acordado antes se puede acabar: su tarjeta sale aquí. Lo nuevo no, y el servidor también lo impide.
class LicenciaPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<LicenciaPantalla> createState() => _LicenciaPantallaState();

  /// Título y explicación según por qué está en pausa. Al cliente no se le habla de planes.
  static (String, String) textos(Licencia? l, {bool conductor = true}) {
    if (l == null) return ('Comprobando tu cuenta…', '');
    if (!l.esteTelefono && l.estado == EstadoLicencia.activa) {
      return (
        'Tu cuenta está en otro teléfono',
        'Cada conductor trabaja con un solo teléfono. No has perdido nada: pide al administrador que la pase a este.',
      );
    }
    if (l.estado == EstadoLicencia.sinComprobar) {
      if (l.horaMal) {
        return (
          'La hora de tu teléfono no está bien',
          'Conéctate un momento para comprobar tu ${conductor ? 'plan' : 'cuenta'}. A veces pasa al quedarse sin batería.',
        );
      }
      return (
        'Conéctate para seguir',
        'Llevamos demasiado tiempo sin poder comprobar tu cuenta. Activa los datos o el Wi-Fi un momento y toca «Volver a comprobar».',
      );
    }
    final motivo = l.motivo?.trim() ?? '';
    final porQue = motivo.isEmpty
        ? ''
        : '${motivo.endsWith('.') ? motivo : '$motivo.'} ';
    return switch (l.enPausaPor) {
      'sin_pagar' when conductor && l.porSuPago != null => (
        'Falta completar tu pago',
        '${l.porSuPago} No has perdido nada.',
      ),
      'pago_en_revision' when conductor && l.porSuPago != null => (
        'Tu cuenta está en pausa',
        '${l.porSuPago} No has perdido nada.',
      ),
      'sin_pagar' when conductor => (
        l.tipo == TipoLicencia.prueba
            ? 'Tu tiempo de prueba terminó'
            : 'Tu plan terminó',
        'No has perdido nada. Para volver a recibir viajes hay que activar tu plan; si ya pagaste, toca «Volver a comprobar».',
      ),
      'pago_en_revision' when conductor => (
        'Estamos revisando tu pago',
        'No has perdido nada y no tienes que pagar otra vez. En cuanto se confirme vuelves a trabajar; toca «Volver a comprobar» dentro de un rato.',
      ),
      'sin_uso' => (
        'Tu cuenta está en pausa por falta de uso',
        '${porQue}No has perdido nada. Habla con el administrador para volver.',
      ),
      'numero_repetido' => (
        'Estamos revisando tu cuenta',
        'Tu número o tu teléfono ya se usó con otra cuenta. No has perdido nada: en cuanto lo revisemos podrás seguir. Si es un error, habla con el administrador.',
      ),
      'numero_sin_comprobar' when conductor => (
        'Falta comprobar tu número',
        'No has perdido nada. Manda el SMS desde el teléfono de tu cuenta. Si ya lo mandaste, puede tardar en leerse: toca «Volver a comprobar» dentro de un rato.',
      ),
      'bloqueado' => (
        'Tu cuenta está desactivada',
        '${porQue}Tus datos siguen guardados. Habla con el administrador para volver a activarla.',
      ),
      'version' => (
        'Hay que actualizar la app',
        'Esta versión ya no sirve para empezar viajes nuevos. Instala la nueva: no pierdes nada y los viajes acordados siguen.',
      ),
      // Una causa que esta versión aún no conoce.
      _ => (
        'Tu cuenta está en pausa',
        '${porQue}No has perdido nada. Toca «Volver a comprobar»; si sigue igual, actualiza la app o habla con el administrador.',
      ),
    };
  }
}

class _LicenciaPantallaState extends ConsumerState<LicenciaPantalla> {
  Future<void> _salir() async {
    final auth = ref.read(authRepositorioProvider);
    if (await confirmarSalir(context, ref)) await auth.salir();
  }

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(licenciaProvider).value;
    final rol = ref.watch(perfilProvider.select((v) => v.value?.rol));
    // Lo guardado en el teléfono: aquí no se consulta.
    final guardados = rol == Rol.cliente
        ? ref.watch(misConductoresProvider.select((e) => e.visibles)) ??
              const []
        : const <ConductorGuardado>[];
    final conductor = rol == Rol.conductor;
    final (titulo, texto) = LicenciaPantalla.textos(l, conductor: conductor);
    final actualizar =
        ref.watch(nivelVersionProvider) == NivelVersion.obligatoria;
    final enOtro = conductor && l != null && !l.esteTelefono;
    // Con la cuenta en otro teléfono, aquí se termina el pago y nada más: solo si hay uno que hacer o a medias.
    final pagarAqui =
        enOtro &&
        l.estado == EstadoLicencia.activa &&
        (l.sePaga(ref.read(relojProvider)()) ||
            l.espera != null ||
            ref.watch(
              pagoGuardadoProvider.select(
                (g) => g.enRevision || g.aMedias || g.pendientes.isNotEmpty,
              ),
            ));
    final pagar =
        pagarAqui ||
        conductor &&
            (l?.enPausaPor == 'sin_pagar' ||
                l?.enPausaPor == 'pago_en_revision');
    final numero = conductor && l?.enPausaPor == 'numero_sin_comprobar';
    // Su pago lo tiene que ver con alguien: eso es lo primero.
    final aclarar =
        conductor &&
        l?.enPausaPor == 'pago_en_revision' &&
        l?.porSuPago != null;
    final pedirAyuda =
        aclarar &&
        ref.watch(
          pagoGuardadoProvider.select(
            (g) => g.visto?.contactos.isNotEmpty ?? false,
          ),
        );
    return PantallaConPie(
      cuerpo: [
        const Align(
          alignment: Alignment.centerRight,
          child: BotonAyuda(guia: guiaPausa, vidrio: false),
        ),
        MensajeCentrado(
          icono: l?.estado == EstadoLicencia.sinComprobar
              ? (l?.horaMal ?? false)
                    ? Icons.schedule
                    : Icons.cloud_off
              : Icons.lock,
          tono: Tono.primario,
          titulo: titulo,
          claveTitulo: const Key('titulo-licencia'),
          detalle: texto,
        ),
        // Un viaje acordado antes se puede acabar.
        if (rol == Rol.conductor) ...[
          const ViajesConductor(),
          if (l?.enPausaPor != 'bloqueado' && AccesoAyuda.hay(ref))
            const AccesoAyuda(),
        ] else if (rol == Rol.cliente)
          const AvisoPedidoEnCurso(soloViaje: true),
        const SizedBox(height: Medidas.m),
        if (enOtro && pagar) ...[
          const Nota(
            key: Key('pago-desde-aqui'),
            texto: 'Tu pago sí lo puedes terminar aquí. Para trabajar, usa tu otro teléfono.',
            icono: Icons.payments,
          ),
          const SizedBox(height: Medidas.s),
        ],
        Nota(
          texto: rol == Rol.conductor
              ? 'Tus datos y tu transporte siguen ahí.'
              : 'Tus datos y tus conductores guardados siguen ahí.',
          icono: Icons.check_circle,
        ),
        // Aquí no se llega a Perfil, que es donde está.
        if (conductor && l?.enPausaPor != null)
          EnlaceAccion(
            key: const Key('borrar-cuenta-pausa'),
            texto: 'Borrar mi cuenta',
            icono: Icons.delete,
            alPulsar: () => context.push(Rutas.borrarCuenta).ignore(),
          ),
      ],
      pie: [
        const BotonActualizar(),
        if (pedirAyuda) ...[
          Boton(
            key: const Key('pedir-ayuda'),
            texto: 'Pedir ayuda',
            icono: Icons.support_agent,
            tipo: actualizar ? TipoBoton.tonal : TipoBoton.primario,
            alPulsar: () => AyudaPagoPantalla.abrir(context),
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (pagar) ...[
          BotonPagar(
            tipo:
                (pagarAqui ||
                        l?.enPausaPor == 'sin_pagar' ||
                        aclarar && !pedirAyuda) &&
                    !actualizar
                ? TipoBoton.primario
                : TipoBoton.tonal,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (numero) ...[
          Boton(
            key: const Key('comprobar-mi-numero'),
            texto: 'Comprobar mi número',
            icono: Icons.sms,
            tipo: actualizar ? TipoBoton.tonal : TipoBoton.primario,
            alPulsar: () => NumeroPantalla.abrir(context),
          ),
          const SizedBox(height: Medidas.sm),
        ],
        VolverAComprobar(
          // Si hay que actualizar, o que pagar, eso es lo primero.
          tipo:
              actualizar ||
                  numero ||
                  pagarAqui ||
                  aclarar ||
                  l?.enPausaPor == 'sin_pagar' && conductor
              ? TipoBoton.tonal
              : TipoBoton.primario,
        ),
        if (guardados.isNotEmpty) ...[
          const SizedBox(height: Medidas.sm),
          Boton(
            key: const Key('ver-mis-conductores'),
            texto: 'Llamar a un guardado',
            tipo: TipoBoton.tonal,
            icono: Icons.call,
            alPulsar: () => ConductoresSoloVer.abrir(context, guardados),
          ),
        ],
        const SizedBox(height: Medidas.sm),
        Boton(
          key: const Key('salir-pausa'),
          texto: 'Salir',
          tipo: TipoBoton.tonal,
          alPulsar: _salir,
        ),
      ],
    );
  }
}

/// El aviso pequeño de pago en el inicio del conductor: solo cuando el servidor manda una fecha (docs/15).
class AvisoLicencia extends ConsumerWidget {
  const new({super.key});

  /// En los días de margen, lo que falta para la pausa, por días del calendario.
  static String _quedan(DateTime antes, DateTime ahora) =>
      switch (enCuba(antes).fecha.difference(enCuba(ahora).fecha).inDays) {
        <= 0 => 'Es hoy.',
        1 => 'Queda 1 día.',
        final n => 'Quedan $n días.',
      };

  /// null = no hay nada que avisar.
  static String? texto(Licencia l, DateTime ahora) {
    final cobro = l.cobroDesde;
    final antes = l.pagarAntes;
    if (cobro != null && ahora.isBefore(cobro)) {
      final empieza = 'El ${fechaLargaTexto(cobro, ahora)} se empieza a pagar.';
      return antes == null
          ? empieza
          : '$empieza Sigues gratis hasta el ${fechaLargaTexto(antes, ahora)}.';
    }
    if (antes == null) return null;
    final fecha = fechaLargaTexto(antes, ahora);
    return switch (l.dias) {
      <= 0 =>
        'Paga tu plan antes del $fecha para no quedar en pausa. ${_quedan(antes, ahora)}',
      1 => 'Te queda 1 día: paga tu plan antes del $fecha.',
      final n => 'Te quedan $n días: paga tu plan antes del $fecha.',
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(licenciaProvider).value;
    if (l == null || !l.porAvisar) return const SizedBox.shrink();
    final ahora = ref.read(relojProvider)();
    final aviso = l.porAclarar
        ? 'Hay que aclarar tu pago. Míralo antes de que se acaben tus días, para no quedar en pausa.'
        : l.esperando
        ? 'Estamos revisando tu pago. Sigue trabajando: no pagues otra vez.'
        : texto(l, ahora);
    if (aviso == null) return const SizedBox.shrink();
    final guardado = ref.watch(pagoGuardadoProvider);
    final revisando =
        l.esperando || l.pagarAntes != null && guardado.enRevision;
    void abrir() =>
        PagarPantalla.abrir(context, adelantado: l.antesDelCobro(ahora));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Mucha gente toca el recuadro. TalkBack tiene el enlace de debajo, que hace lo mismo.
        GestureDetector(
          excludeFromSemantics: true,
          onTap: abrir,
          child: Nota(
            key: const Key('aviso-licencia'),
            texto: revisando && !l.esperando
                ? 'Estamos revisando tu pago. Puede tardar unos minutos: no pagues otra vez.'
                : aviso,
            icono: revisando ? Icons.hourglass_top : Icons.schedule,
            tono: TonoNota.aviso,
          ),
        ),
        EnlaceAccion(
          key: const Key('aviso-pagar'),
          texto: revisando
              ? 'Ver mi pago'
              : guardado.aMedias
              ? 'Seguir pagando donde lo dejaste'
              : 'Pagar mi plan',
          icono: Icons.payments,
          alPulsar: abrir,
        ),
      ],
    );
  }
}
