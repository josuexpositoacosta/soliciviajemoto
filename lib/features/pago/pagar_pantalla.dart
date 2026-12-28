import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/confirma_sms.dart';
import 'package:soliciviajemoto/features/pago/envio_pago.dart';
import 'package:soliciviajemoto/features/pago/espera_sms.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/numero_sms.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show Nota, TonoNota;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// P5 · «Pagar mi plan»: cuánto y hasta cuándo, tres pasos para la transferencia en Transfermóvil y «Ya pagué».
///
/// `mi_pago` solo se pide con esta pantalla abierta. La tarjeta vive en la memoria de la pantalla y en ningún otro sitio.
class PagarPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  static const titulo = 'Pagar mi plan';

  static void abrir(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const PagarPantalla()))
          .ignore();

  @override
  ConsumerState<PagarPantalla> createState() => _PagarPantallaState();
}

class _PagarPantallaState extends ConsumerState<PagarPantalla> {
  final _numero = TextEditingController();
  late final AppLifecycleListener _ciclo;
  late final LicenciaControl _licencia;
  late final PagoGuardadoControl _guardado;
  late final EsperaSmsControl _sms;

  /// Dónde se pega o se escribe el número.
  final _casilla = GlobalKey();

  MiPago? _pago;
  bool _cargando = true;
  String? _fallo;
  bool _adelantado = false;
  bool _hayTransfermovil = true;

  /// Lo confirmado en esta visita, y hasta cuándo.
  bool _confirmado = false;
  DateTime? _hasta;

  /// El paso en el que se acaba de tocar algo y lo que se le contesta.
  (String, String)? _hecho;
  String? _errorNumero;
  String? _notaNumero;
  String _escrito = '';
  bool _enviando = false;

  /// Lo que acaba de avisar es de algo ya pagado.
  bool _deMas = false;

  /// Al salir hay que volver a mirar la licencia. Antes no: si vuelve a valer, el router cerraría esta pantalla.
  bool _cambio = false;

  DateTime get _ahora => ref.read(relojProvider)();

  @override
  void initState() {
    super.initState();
    _licencia = ref.read(licenciaProvider.notifier);
    _guardado = ref.read(pagoGuardadoProvider.notifier)
      ..pantallaAbierta = true;
    _sms = ref.read(esperaSmsProvider.notifier);
    // Vuelve de otra app: si antes no se pudo cargar (quizá encendió los datos), se intenta otra vez.
    _ciclo = AppLifecycleListener(
      onResume: () {
        unawaited(_mirarTransfermovil());
        if (_fallo != null && !_cargando) unawaited(_cargar());
      },
    );
    unawaited(_empezar());
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _numero.dispose();
    _guardado.pantallaAbierta = false;
    scheduleMicrotask(_sms.alSalir);
    if (_cambio) {
      scheduleMicrotask(() => unawaited(_licencia.volverAComprobar()));
    }
    super.dispose();
  }

  Future<void> _empezar() async {
    unawaited(_mirarTransfermovil());
    await _guardado.listo;
    if (!mounted) return;
    final guardado = ref.read(pagoGuardadoProvider);
    if (guardado.aMedias) {
      _adelantado = guardado.adelantado;
      _numero.text = _escrito = guardado.numero;
    }
    unawaited(_sms.alAbrir());
    await _cargar();
  }

  Future<void> _mirarTransfermovil() async {
    final hay = await ref.read(telefonoPagoProvider).hayTransfermovil();
    if (mounted) setState(() => _hayTransfermovil = hay);
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _fallo = null;
    });
    try {
      final (:pago, :confirmado) = await _guardado.mirar(
        adelantado: _adelantado,
      );
      if (!mounted) return;
      final l = ref.read(licenciaProvider).value;
      setState(() {
        _pago = pago;
        _cargando = false;
        if (confirmado) {
          _confirmado = true;
          _hasta = pago.vence;
        }
        // La licencia guardada dice que debe y el servidor que no.
        if (!pago.debe && l != null && (!l.valida || l.pagarAntes != null)) {
          _cambio = true;
        }
        // Lo tiene el servidor y aquí sigue en pausa: puede que ya le deje trabajar.
        if (pago.enRevision && l != null && !l.valida) _cambio = true;
      });
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _fallo = Fallo.de(e).mensaje;
      });
    }
  }

  /// Lo que tiene delante. Sin internet, lo último que se vio.
  DatosVistos get _vistos {
    final datos = ref.read(pagoGuardadoProvider).datos;
    return DatosVistos.de(
      _pago ?? (datos == null ? null : MiPago.desde(datos)),
      adelantado: _adelantado,
    );
  }

  Future<void> _copiar(String paso, String valor, String dicho) async {
    await _guardado.paso(paso, _vistos);
    await Clipboard.setData(ClipboardData(text: valor));
    // Quien abre Transfermóvil por su cuenta no pasa por el botón: se espera desde que copia.
    unawaited(_sms.empezar(_vistos));
    if (!mounted) return;
    setState(() => _hecho = (paso, dicho));
  }

  Future<void> _abrirTransfermovil() async {
    final vistos = _vistos;
    // Primero la espera: un SMS que llega antes de empezarla no se puede pedir.
    await _sms.empezar(vistos);
    // Ya había uno por preguntar: puede que no tenga que pagar otra vez.
    if (!mounted || ref.read(esperaSmsProvider).fase.tapa) return;
    await _guardado.paso(PasoPago.abrir, vistos);
    if (!mounted) return;
    final abrio = await ref.read(telefonoPagoProvider).abrirTransfermovil();
    if (!mounted) return;
    setState(() {
      _hecho = abrio
          ? ('abrir', 'Cuando termines, vuelve aquí y toca «Ya pagué».')
          : null;
      _hayTransfermovil = abrio;
    });
  }

  /// Lo que se escribe o se pega en la casilla. De un mensaje entero solo queda el número, a la vista.
  void _alEscribir(String texto) {
    final pegado =
        texto.length > largoMaximoNumero || texto.length - _escrito.length > 6;
    if (pegado) {
      _tomar(texto);
    } else {
      _escrito = texto;
      if (_errorNumero != null || _notaNumero != null) {
        setState(() => _errorNumero = _notaNumero = null);
      }
      _apuntarNumero(numeroValido(texto) ?? '');
    }
  }

  void _apuntarNumero(String numero) =>
      unawaited(_guardado.anotarNumero(numero, _vistos, origen: 'escrito'));

  void _tomar(String texto) {
    final numero = numeroDelSms(texto);
    final cobro = _pago?.cobro;
    final esOtraCosa =
        numero != null &&
        (numero == cobro?.tarjeta || numero == cobro?.telefono);
    if (numero == null || esOtraCosa) {
      _numero.clear();
      _escrito = '';
      setState(() {
        _notaNumero = null;
        _errorNumero = esOtraCosa
            ? 'Eso es la tarjeta o el teléfono, no el número de transacción. Copia el SMS que te llegó al pagar.'
            : 'No encontré el número. Copia un solo SMS, el del pago, o escribe el número.';
      });
      return;
    }
    final eraMas = texto.trim().length > largoMaximoNumero;
    _numero.value = TextEditingValue(
      text: numero,
      selection: TextSelection.collapsed(offset: numero.length),
    );
    _escrito = numero;
    setState(() {
      _errorNumero = null;
      _notaNumero = eraMas
          ? 'Del mensaje solo tomé el número: $numero. Lo demás no se guarda ni se envía.'
          : null;
    });
    _apuntarNumero(numero);
  }

  Future<void> _pegar() async {
    final texto = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (!mounted) return;
    if (texto == null || texto.trim().isEmpty) {
      setState(
        () => _errorNumero = 'No hay nada copiado. En tus mensajes, deja el dedo sobre el SMS del pago y toca «Copiar».',
      );
      return;
    }
    _tomar(texto);
  }

  Future<void> _yaPague() async {
    final escrito = _numero.text.trim();
    final numero = escrito.isEmpty ? null : numeroDelSms(escrito);
    if (escrito.isNotEmpty && numero == null) {
      setState(
        () => _errorNumero = 'Ese número no está completo. Míralo en tu SMS, junto a «Nro. Transaccion».',
      );
      return;
    }
    if (numero == null && !await _seguro()) return;
    if (!mounted) return;
    await _enviar(numero, 'escrito');
  }

  /// «Sí, es mi pago», con el número que trajo el SMS.
  Future<void> _esMiPago() async {
    final numero = ref.read(esperaSmsProvider).sms?.numero;
    if (numero == null || _enviando) return;
    setState(() => _enviando = true);
    await _sms.aceptar();
    if (!mounted) return;
    _numero.text = _escrito = numero;
    await _enviar(numero, 'sms');
    if (!mounted) return;
    _sms.cerrar();
    // Si no salió, el porqué está junto al número.
    if (_errorNumero != null) _verCasilla();
  }

  void _verCasilla() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final casilla = _casilla.currentContext;
    if (casilla != null) Scrollable.ensureVisible(casilla).ignore();
  });

  void _aLaCasilla() {
    _sms.cerrar();
    _verCasilla();
  }

  Future<void> _enviar(String? numero, String origen) async {
    setState(() {
      _enviando = true;
      _deMas = false;
      _errorNumero = _notaNumero = null;
    });
    try {
      final r = await _guardado.avisar(
        _vistos,
        numero: numero,
        origen: numero == null ? null : origen,
      );
      if (!mounted) return;
      _cambio = true;
      final datos = ref.read(pagoGuardadoProvider).datos;
      final antes = _pago ?? (datos == null ? null : MiPago.desde(datos));
      _numero.clear();
      _escrito = '';
      if (r.deMas) {
        setState(() {
          _enviando = false;
          _deMas = true;
        });
        // Lo que debe ahora es otra cosa, y se puede pagar.
        await _cargar();
        return;
      }
      setState(() {
        _enviando = false;
        _confirmado = r.confirmado;
        _hasta = r.hasta;
        _pago = (antes ?? const MiPago()).conResultado(r);
      });
    } on PostgrestException catch (e) {
      _noEnviado(textoRechazo(e));
    } on Exception catch (e) {
      _noEnviado(
        '${Fallo.de(e).mensaje} Tu número sigue escrito. No pagues otra vez.',
      );
    }
  }

  void _noEnviado(String porQue) {
    if (!mounted) return;
    setState(() {
      _enviando = false;
      _errorNumero = porQue;
    });
  }

  /// Sin número, por si se tocó sin querer.
  Future<bool> _seguro() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('¿Ya hiciste la transferencia?'),
          content: const Text(
            'Si pones el número de transacción se encuentra antes. También puedes avisar sin él.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Volver'),
            ),
            TextButton(
              key: const Key('confirmar-ya-pague'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Sí, ya pagué'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _whatsapp(String numero, Plan? plan) async {
    final perfil = ref.read(perfilProvider).value;
    final tel = perfil?.telefono;
    final abrio = await ref
        .read(telefonoPagoProvider)
        .whatsapp(
          numero,
          'Hola. Soy ${perfil?.nombre ?? ''}${tel == null ? '' : ', teléfono $tel'}. '
          'Te mando la captura del pago de mi plan'
          '${plan == null ? '' : ' (${dinero(plan.importe, plan.moneda)})'}.',
        );
    if (!mounted) return;
    setState(
      () => _hecho = (
        'whatsapp',
        abrio
            ? 'En WhatsApp, añade la captura y envía.'
            : 'No encontramos WhatsApp en este teléfono. Manda la captura al $numero.',
      ),
    );
  }

  Widget? _respuesta(String paso) {
    final hecho = _hecho;
    if (hecho == null || hecho.$1 != paso) return null;
    return Padding(
      padding: const EdgeInsets.only(top: Medidas.s),
      child: Semantics(
        liveRegion: true,
        child: Nota(
          texto: hecho.$2,
          icono: Icons.check_circle,
          tono: TonoNota.exito,
        ),
      ),
    );
  }

  /// Título y explicación de cómo está el pago.
  (IconData, String, String) _resumen(MiPago p, {required bool trabaja}) {
    String fecha(DateTime d) => fechaLargaTexto(d, _ahora);
    final plan = p.plan;
    if (_confirmado) {
      final hasta = _hasta;
      return (
        Icons.check_circle,
        'Pago confirmado',
        hasta == null ? 'Ya está.' : 'Tienes hasta el ${fecha(hasta)}.',
      );
    }
    if (p.enRevision) {
      return (
        Icons.hourglass_top,
        'Estamos revisando tu pago',
        trabaja
            ? 'Sigue trabajando mientras tanto. No pagues otra vez.'
            : 'Puede tardar unos minutos. No pagues otra vez.',
      );
    }
    if (p.rechazado) {
      final motivo = p.motivo?.trim() ?? '';
      return (
        Icons.error,
        'No pudimos confirmar tu pago',
        '${motivo.isEmpty ? '' : '$motivo${motivo.endsWith('.') ? '' : '.'} '}'
            'Mira el número en tu SMS y mándalo de nuevo, o escríbenos por WhatsApp. '
            'No pagues otra vez sin hablar con nosotros.',
      );
    }
    if (p.gratis) {
      return (
        Icons.check_circle,
        'Ahora es gratis',
        'No tienes que pagar nada.',
      );
    }
    final vence = p.vence;
    final para = p.para;
    final hasta = vence == null
        ? ''
        : !_ahora.isBefore(para ?? vence)
        ? 'Tu cuenta está en pausa: al confirmarse el pago vuelves a trabajar.'
        : !_ahora.isBefore(vence) && para != null
        ? 'Venció el ${fecha(vence)}. Paga antes del ${fecha(para)} para no quedar en pausa.'
        : 'Tienes hasta el ${fecha(vence)}.';
    if (plan == null) {
      return (
        Icons.info,
        'Todavía no hay un precio puesto',
        'Escríbenos. $hasta',
      );
    }
    final precio = '${dinero(plan.importe, plan.moneda)} por ${plan.dias} días';
    if (p.debe || _adelantado) {
      return (
        Icons.payments,
        p.debe
            ? 'Te toca pagar ${dinero(plan.importe, plan.moneda)}'
            : 'Pago por adelantado',
        '$precio. $hasta',
      );
    }
    return (
      Icons.check_circle,
      'Todavía no te toca pagar',
      '$hasta Tu plan: $precio.',
    );
  }

  static String _enGrupos(String tarjeta) =>
      tarjeta.replaceAllMapped(RegExp('.{4}'), (m) => '${m[0]} ').trimRight();

  Widget _paso(String clave, String titulo, List<Widget> hijos) => Padding(
    key: Key(clave),
    padding: const EdgeInsets.only(top: Medidas.sm),
    child: Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              titulo,
              style: const TextStyle(
                fontSize: Letra.grande,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: Medidas.s),
          ...hijos,
        ],
      ),
    ),
  );

  Widget _dato(String valor) =>
      Text(valor, style: Letra.titular(Letra.titulo, espaciado: 0));

  List<Widget> _pasos(MiPago p, DatosCobro cobro, Set<String> hechos) {
    final tarjeta = cobro.tarjeta;
    final plan = p.plan;
    final telefono = cobro.telefono;
    Widget copiar(String paso, String texto, String valor, String dicho) =>
        Boton(
          key: Key('copiar-$paso'),
          texto: texto,
          icono: hechos.contains(paso) ? Icons.check : Icons.copy,
          tipo: TipoBoton.tonal,
          alPulsar: () => _copiar(paso, valor, dicho),
        );
    const hueco = SizedBox(height: Medidas.s);
    return [
      if (tarjeta != null)
        _paso('paso-tarjeta', '1. Copia la tarjeta', [
          _dato(_enGrupos(tarjeta)),
          if (cobro.titular case final titular?) Text('A nombre de $titular'),
          hueco,
          copiar('tarjeta', 'Copiar la tarjeta', tarjeta, 'Tarjeta copiada.'),
          ?_respuesta('tarjeta'),
        ]),
      if (plan != null)
        _paso(
          'paso-importe',
          telefono == null
              ? '2. Copia el importe'
              : '2. Copia el importe y el teléfono',
          [
            const Text('Importe'),
            _dato(dinero(plan.importe, plan.moneda)),
            hueco,
            copiar(
              'importe',
              'Copiar el importe',
              dinero(plan.importe, '').trim(),
              'Importe copiado.',
            ),
            ?_respuesta('importe'),
            if (telefono != null) ...[
              hueco,
              const Text('Teléfono'),
              _dato(telefono),
              hueco,
              copiar(
                'telefono',
                'Copiar el teléfono',
                telefono,
                'Teléfono copiado.',
              ),
              ?_respuesta('telefono'),
            ],
          ],
        ),
      _paso('paso-abrir', '3. Paga en Transfermóvil', [
        const Text(
          'Haz una transferencia normal a esa tarjeta, con ese importe y ese teléfono. Después vuelve aquí.',
        ),
        if (ref.read(esperaSmsProvider).nota != NotaSms.noPuede) ...[
          hueco,
          const Nota(
            texto: 'Cuando te llegue el SMS, Android te enseñará ese mensaje. Toca «Permitir»: solo leemos ese.',
            icono: Icons.sms,
          ),
        ],
        hueco,
        if (_hayTransfermovil)
          Boton(
            key: const Key('abrir-transfermovil'),
            texto: 'Abrir Transfermóvil',
            icono: Icons.open_in_new,
            tipo: TipoBoton.tonal,
            alPulsar: _abrirTransfermovil,
          )
        else
          const Nota(
            key: Key('sin-transfermovil'),
            texto: 'No encontramos Transfermóvil en este teléfono. Si la tienes, ábrela tú y vuelve aquí.',
            icono: Icons.info,
            tono: TonoNota.aviso,
          ),
        ?_respuesta('abrir'),
      ]),
    ];
  }

  Widget _yaPagueCaja(MiPago p) => KeyedSubtree(
    key: _casilla,
    child: _paso('ya-pague', p.enRevision ? '¿Tienes el número?' : 'Ya pagué', [
      Text(
        p.enRevision ? 'Si no lo pusiste, añádelo y se encuentra antes.' : 'Pega el SMS de Transfermóvil o escribe el número de transacción. Solo se envía el número.',
      ),
      const SizedBox(height: Medidas.s),
      Boton(
        key: const Key('pegar-sms'),
        texto: 'Pegar mi SMS',
        icono: Icons.content_paste,
        tipo: TipoBoton.tonal,
        alPulsar: _pegar,
      ),
      const SizedBox(height: Medidas.sm),
      Campo(
        claveCampo: const Key('numero-transaccion'),
        etiqueta: 'Número de transacción',
        controlador: _numero,
        lineas: 3,
        alCambiar: _alEscribir,
      ),
      if (_errorNumero case final error?) ...[
        const SizedBox(height: Medidas.s),
        Nota(
          key: const Key('error-numero'),
          texto: error,
          icono: Icons.error,
          tono: TonoNota.error,
        ),
      ],
      if (_notaNumero case final nota?) ...[
        const SizedBox(height: Medidas.s),
        Semantics(
          liveRegion: true,
          child: Nota(
            texto: nota,
            icono: Icons.check_circle,
            tono: TonoNota.exito,
          ),
        ),
      ],
      const SizedBox(height: Medidas.sm),
      Boton(
        key: const Key('boton-ya-pague'),
        texto: p.enRevision ? 'Enviar el número' : 'Ya pagué',
        tipo: p.enRevision ? TipoBoton.tonal : TipoBoton.primario,
        cargando: _enviando,
        alPulsar: _yaPague,
      ),
    ]),
  );

  /// Lo que se dice de la espera, sin tiempos ni errores: esperar es cosa del teléfono.
  Widget? _notaEspera(EsperaSms espera) {
    final (texto, icono) = switch (espera) {
      EsperaSms(nota: NotaSms.noPuede) => (
        'Este teléfono no puede leer el SMS solo. Cuando te llegue, cópialo y pégalo aquí abajo.',
        Icons.info,
      ),
      EsperaSms(fase: FaseSms.esperando, nota: NotaSms.otro) => (
        'Ese mensaje no era el de tu pago. Seguimos esperando el SMS.',
        Icons.hourglass_top,
      ),
      EsperaSms(fase: FaseSms.esperando, nota: NotaSms.repetido) => (
        'Ese SMS es de un pago que ya nos diste. Seguimos esperando el de este.',
        Icons.hourglass_top,
      ),
      EsperaSms(fase: FaseSms.esperando) => (
        'Esperando tu SMS. Puede tardar más de media hora. Si ya pagaste, no pagues otra vez.',
        Icons.hourglass_top,
      ),
      _ => (null, Icons.info),
    };
    if (texto == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: Medidas.sm),
      child: Semantics(
        liveRegion: true,
        child: Nota(
          key: const Key('nota-sms'),
          texto: texto,
          icono: icono,
          tono: TonoNota.aviso,
        ),
      ),
    );
  }

  List<Widget> _historial(List<PagoHecho> pagos) => [
    if (pagos.isNotEmpty)
      _paso('historial-pagos', 'Tus pagos', [
        for (final h in pagos)
          Padding(
            padding: const EdgeInsets.only(bottom: Medidas.xs),
            child: Text(
              '${fechaLargaTexto(h.en, _ahora)}: ${dinero(h.importe, h.moneda)}'
              '${h.medio == 'efectivo' ? ' en efectivo' : ''}'
              '${h.hasta == null ? '' : ', hasta el ${fechaLargaTexto(h.hasta!, _ahora)}'}',
              style: const TextStyle(fontSize: Letra.cuerpo),
            ),
          ),
      ]),
  ];

  @override
  Widget build(BuildContext context) {
    // Salió solo un aviso que estaba pendiente: lo que se ve ya es de antes.
    ref.listen(pagoGuardadoProvider.select((g) => g.respuestasSolas), (_, n) {
      if (n == 0) return;
      _cambio = true;
      if (!_enviando) unawaited(_cargar());
    });
    final guardado = ref.watch(pagoGuardadoProvider);
    final trabaja = guardado.sigueTrabajando(
      ref.watch(licenciaProvider).value,
    );
    final espera = ref.watch(esperaSmsProvider);
    if (espera.fase.tapa) {
      return ConfirmaSms(
        enviando: _enviando,
        alAceptar: _esMiPago,
        alRechazar: () => unawaited(_sms.noEsEste()),
        alPegar: () {
          _aLaCasilla();
          unawaited(_pegar());
        },
        alEscribir: _aLaCasilla,
        alVolverAPagar: _sms.cerrar,
      );
    }
    final datos = guardado.datos;
    // Sin internet, lo último que se vio (sin la tarjeta).
    final p = _pago ?? (datos == null ? null : MiPago.desde(datos));
    final actual = _pago != null && _fallo == null;
    final cobro = actual && !_confirmado && !p!.enRevision ? p.cobro : null;
    final porPagar =
        p != null &&
        !_confirmado &&
        !p.gratis &&
        (p.debe || p.enRevision || p.rechazado || _adelantado);
    final whatsapp = p?.whatsapp;
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: PagarPantalla.titulo,
        accion: BotonAyuda(guia: guiaPagar, vidrio: false),
      ),
      cuerpo: [
        if (_cargando)
          const Nota(texto: 'Mirando tu pago…', icono: Icons.hourglass_empty),
        if (_fallo case final fallo?) ...[
          Nota(
            key: const Key('pago-sin-cargar'),
            texto:
                '$fallo Para ver la tarjeta y pagar hace falta internet un momento.',
            icono: Icons.cloud_off,
            tono: TonoNota.error,
          ),
          const SizedBox(height: Medidas.sm),
          Boton(
            key: const Key('reintentar-pago'),
            texto: 'Reintentar',
            icono: Icons.refresh,
            alPulsar: _cargar,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (_deMas) ...[
          Semantics(
            liveRegion: true,
            child: const Nota(
              key: Key('pago-de-mas'),
              texto: 'Eso ya estaba pagado con otro pago. Este lo buscamos por si pagaste dos veces.',
              icono: Icons.info,
            ),
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (p != null) ...[
          Builder(
            builder: (context) {
              final (icono, titulo, texto) = _resumen(p, trabaja: trabaja);
              return Tarjeta(
                key: const Key('resumen-pago'),
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      IconoCirculo(icono: icono, grande: true),
                      const SizedBox(height: Medidas.s),
                      Text(
                        titulo,
                        key: const Key('titulo-pago'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: Medidas.s),
                      Text(
                        texto,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: Letra.cuerpo),
                      ),
                      if (p.despues case final despues?) Text(despues),
                    ],
                  ),
                ),
              );
            },
          ),
          if (actual &&
              !porPagar &&
              !_confirmado &&
              !p.gratis &&
              p.plan != null) ...[
            const SizedBox(height: Medidas.sm),
            Boton(
              key: const Key('pagar-antes'),
              texto: 'Pagar antes de tiempo',
              tipo: TipoBoton.tonal,
              alPulsar: () {
                _adelantado = true;
                unawaited(_cargar());
              },
            ),
          ],
          if (porPagar) ?_notaEspera(espera),
          if (cobro != null && porPagar)
            ..._pasos(p, cobro, guardado.hechos)
          else if (actual && porPagar && !p.enRevision) ...[
            const SizedBox(height: Medidas.sm),
            const Nota(
              texto: 'Aún no hay tarjeta donde pagar. Escríbenos.',
              icono: Icons.info,
            ),
          ],
          if (porPagar) _yaPagueCaja(p),
          if (_confirmado) ...[
            const SizedBox(height: Medidas.sm),
            Boton(
              key: const Key('seguir-tras-pago'),
              texto: 'Seguir',
              alPulsar: () => Navigator.of(context).maybePop(),
            ),
          ],
          if (p.enRevision) ...[
            const SizedBox(height: Medidas.sm),
            Boton(
              key: const Key('comprobar-pago'),
              texto: 'Comprobar otra vez',
              icono: Icons.refresh,
              cargando: _cargando,
              alPulsar: _cargar,
            ),
          ],
          if (whatsapp != null && porPagar) ...[
            const SizedBox(height: Medidas.sm),
            Boton(
              key: const Key('captura-whatsapp'),
              texto: 'Mandar captura por WhatsApp',
              icono: Icons.chat,
              tipo: TipoBoton.tonal,
              alPulsar: () => _whatsapp(whatsapp, p.plan),
            ),
            ?_respuesta('whatsapp'),
          ],
          ..._historial(p.historial),
        ],
      ],
      pie: const [],
    );
  }
}
