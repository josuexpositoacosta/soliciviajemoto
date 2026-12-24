import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/numero/numero.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// P7 · «Comprueba tu número»: se manda un SMS desde la app de mensajes, sin permisos. El estado se pregunta al abrir y
/// con «Comprobar otra vez», nunca solo.
class NumeroPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  static void abrir(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const NumeroPantalla()))
          .ignore();

  static const titulo = 'Comprueba tu número';

  /// Título y explicación de cada estado.
  static (String, String) textos(EstadoNumero estado) => switch (estado) {
    EstadoNumero.sinComprobar => (
      'Falta comprobar tu número',
      'Manda un mensaje desde el teléfono de tu cuenta.',
    ),
    EstadoNumero.esperando => (
      'Esperando tu SMS',
      'Si aún no lo mandaste, abre tus mensajes y toca «Enviar».',
    ),
    EstadoNumero.otroNumero => (
      'Llegó desde otra línea',
      'Mándalo desde el número de tu cuenta.',
    ),
    EstadoNumero.comprobado => (
      'Número comprobado',
      'Ya no tienes que hacer nada.',
    ),
    EstadoNumero.enRevision => (
      'Lo estamos revisando',
      'Ese número lo comprobó antes otra cuenta. Por ahora no tienes que hacer nada más.',
    ),
    EstadoNumero.deOtraCuenta => (
      'No quedó en tu cuenta',
      'Lo revisamos y ese número sigue en otra cuenta. Habla con el administrador o cambia tu número.',
    ),
    EstadoNumero.apagado => (
      'Ahora no hace falta',
      'No tienes que hacer nada.',
    ),
    EstadoNumero.desconocido => (
      'Tu número',
      'Esta versión no entiende la respuesta. Actualiza la app o habla con el administrador.',
    ),
  };

  @override
  ConsumerState<NumeroPantalla> createState() => _NumeroPantallaState();
}

class _NumeroPantallaState extends ConsumerState<NumeroPantalla> {
  late final LicenciaControl _licencia;

  Numero? _numero;
  bool _preguntando = false;
  bool _abriendo = false;

  /// Se abrieron los mensajes.
  bool _abierto = false;
  bool _noAbrio = false;

  /// Tocó «Ya lo mandé».
  bool _mandado = false;
  String? _fallo;
  String? _dicho;

  /// Quedó resuelto estando en pausa: al salir hay que volver a mirar la licencia.
  bool _cambio = false;

  @override
  void initState() {
    super.initState();
    _licencia = ref.read(licenciaProvider.notifier);
    _numero = ref.read(numeroProvider).value;
    unawaited(Future(() => _preguntar(aMano: false)));
  }

  @override
  void dispose() {
    if (_cambio) {
      scheduleMicrotask(() => unawaited(_licencia.volverAComprobar()));
    }
    super.dispose();
  }

  void _recibir(Numero? n) {
    if (n == null) return;
    ref.read(numeroProvider.notifier).poner(n);
    _numero = n;
    if (n.estado.resuelto && !ref.read(licenciaProvider).vale) _cambio = true;
  }

  Future<void> _preguntar({required bool aMano}) async {
    if (!mounted) return;
    setState(() {
      _preguntando = true;
      _fallo = _dicho = null;
    });
    try {
      final r = await ref.read(numeroRepositorioProvider).miNumero();
      if (!mounted) return;
      setState(() {
        _preguntando = false;
        _recibir(Numero.desde(r));
        if (aMano) _dicho = 'Comprobado ahora mismo.';
      });
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _preguntando = false;
        _fallo = Fallo.de(e).mensaje;
      });
    }
  }

  Future<void> _abrirMensajes() async {
    setState(() {
      _abriendo = true;
      _noAbrio = false;
      _fallo = _dicho = null;
    });
    try {
      var n = _numero;
      // El código solo se pide la primera vez: repetirlo gasta datos para nada.
      if (n?.texto == null || n?.enviarA == null) {
        final r = await ref.read(numeroRepositorioProvider).pedirCodigo();
        if (!mounted) return;
        n = Numero.desde(r);
        setState(() => _recibir(n));
      }
      final (texto, enviarA) = (n?.texto, n?.enviarA);
      if (texto == null || enviarA == null || !n!.estado.porMandar) return;
      final abrio = await ref.read(telefonoProvider).sms(enviarA, texto);
      if (!mounted) return;
      setState(() {
        _abierto = abrio;
        _noAbrio = !abrio;
      });
    } on Exception catch (e) {
      if (!mounted) return;
      setState(
        () => _fallo = e is PostgrestException && e.code == 'PT409'
            ? 'Hoy ya pediste varios códigos. Inténtalo mañana.'
            : Fallo.de(e).mensaje,
      );
    } finally {
      if (mounted) setState(() => _abriendo = false);
    }
  }

  Future<void> _copiar(String valor, String dicho) async {
    await Clipboard.setData(ClipboardData(text: valor));
    if (mounted) setState(() => _dicho = dicho);
  }

  Future<void> _cambiarNumero() async {
    await context.push<void>(Rutas.conductor);
    await _preguntar(aMano: false);
  }

  Widget _anunciado(Widget nota) => Padding(
    padding: const EdgeInsets.only(bottom: Medidas.sm),
    child: Semantics(liveRegion: true, child: nota),
  );

  @override
  Widget build(BuildContext context) {
    final licencia = ref.watch(licenciaProvider);
    final puedeTrabajar = licencia.vale;
    final n = _numero;
    final estado = n?.estado;
    final (titulo, detalle) = estado != null
        ? NumeroPantalla.textos(estado)
        : _preguntando
        ? ('Preguntando…', '')
        : ('Tu número', 'Toca «Comprobar otra vez» cuando tengas conexión.');
    final porMandar = estado?.porMandar ?? false;
    final ahora = ref.read(relojProvider)();
    final antes = n?.antes;
    final conEspera = porMandar && (_abierto || estado != .sinComprobar);
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: NumeroPantalla.titulo,
        accion: BotonAyuda(guia: guiaNumero, vidrio: false),
      ),
      cuerpo: [
        MensajeCentrado(
          icono: estado == .comprobado ? Icons.check_circle : Icons.sms,
          tono: estado == .comprobado ? Tono.exito : Tono.primario,
          titulo: titulo,
          claveTitulo: const Key('titulo-numero'),
          detalle: detalle,
        ),
        if (porMandar) ...[
          const Nota(
            key: Key('para-que-numero'),
            texto: 'Sirve para confirmar que el número de tu cuenta es tuyo. Cuesta un SMS normal.',
            icono: Icons.info,
          ),
          const SizedBox(height: Medidas.sm),
          if (puedeTrabajar && antes != null && antes.isAfter(ahora)) ...[
            Nota(
              key: const Key('plazo-numero'),
              texto:
                  'Mientras tanto puedes trabajar. Mándalo antes del ${fechaLargaTexto(antes, ahora)}.',
              icono: Icons.schedule,
            ),
            const SizedBox(height: Medidas.sm),
          ],
        ],
        if (porMandar && (n?.sinLeer ?? false))
          _anunciado(
            const Nota(
              key: Key('sin-leer'),
              texto: 'Aún no hemos leído los mensajes. No tienes que mandarlo otra vez.',
              icono: Icons.hourglass_top,
              tono: TonoNota.aviso,
            ),
          ),
        if (porMandar && _mandado)
          _anunciado(
            Nota(
              key: const Key('puede-tardar'),
              texto: puedeTrabajar
                  ? 'Puede tardar: depende del teléfono del administrador. Mientras tanto puedes trabajar igual.'
                  : 'Puede tardar: depende del teléfono del administrador. Toca «Comprobar otra vez» dentro de un rato.',
              icono: Icons.hourglass_top,
              tono: TonoNota.aviso,
            ),
          ),
        if (porMandar && _noAbrio)
          if ((n?.enviarA, n?.texto) case (final enviarA?, final texto?)) ...[
            _anunciado(
              Nota(
                key: const Key('copiar-sms'),
                texto:
                    'No se pudieron abrir tus mensajes. Manda este texto: $texto, al número $enviarA.',
                icono: Icons.error,
                tono: TonoNota.error,
              ),
            ),
            EnlaceAccion(
              key: const Key('copiar-numero'),
              texto: 'Copiar el número',
              icono: Icons.copy,
              alPulsar: () => _copiar(enviarA, 'Número copiado.'),
            ),
            EnlaceAccion(
              key: const Key('copiar-texto'),
              texto: 'Copiar el texto',
              icono: Icons.copy,
              alPulsar: () => _copiar(texto, 'Texto copiado.'),
            ),
          ],
        if (_fallo case final fallo?)
          _anunciado(
            Nota(
              key: const Key('fallo-numero'),
              texto: fallo,
              icono: Icons.error,
              tono: TonoNota.error,
            ),
          ),
        if (_dicho case final dicho?)
          _anunciado(
            Nota(
              key: const Key('dicho-numero'),
              texto: dicho,
              icono: Icons.check_circle,
              tono: TonoNota.exito,
            ),
          ),
      ],
      pie: [
        if (porMandar) ...[
          Boton(
            key: const Key('abrir-mensajes'),
            texto: 'Abrir mis mensajes',
            icono: Icons.sms,
            tipo: _mandado || (n?.sinLeer ?? false)
                ? TipoBoton.tonal
                : TipoBoton.primario,
            cargando: _abriendo,
            alPulsar: _abrirMensajes,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (conEspera && !_mandado) ...[
          Boton(
            key: const Key('ya-lo-mande'),
            texto: 'Ya lo mandé',
            tipo: TipoBoton.tonal,
            alPulsar: () => setState(() => _mandado = true),
          ),
          const SizedBox(height: Medidas.sm),
        ],
        // En pausa no se puede salir a cambiar el transporte.
        if (estado == .deOtraCuenta && puedeTrabajar) ...[
          Boton(
            key: const Key('cambiar-numero'),
            texto: 'Cambiar mi número',
            icono: Icons.edit,
            alPulsar: _cambiarNumero,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (estado?.resuelto ?? false)
          Boton(
            key: const Key('cerrar-numero'),
            texto: 'Listo',
            icono: Icons.check,
            alPulsar: () => Navigator.of(context).maybePop(),
          )
        else
          Boton(
            key: const Key('comprobar-otra-vez'),
            texto: 'Comprobar otra vez',
            icono: Icons.refresh,
            tipo: TipoBoton.tonal,
            cargando: _preguntando,
            alPulsar: () => _preguntar(aMano: true),
          ),
      ],
    );
  }
}
