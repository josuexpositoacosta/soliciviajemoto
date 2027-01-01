part of 'pagar_pantalla.dart';

/// Lo que sabe la pantalla del pago y lo que hace cada botón.
abstract class _Acciones extends ConsumerState<PagarPantalla> {
  /// Sin SMS todo este tiempo, se le propone buscarlo.
  static const _yaTarda = Duration(minutes: 10);

  /// Lo que se da por hecho que sigue dentro de su banco. Después se le pregunta.
  static const _dentroDura = Duration(minutes: 5);

  final _numero = TextEditingController();
  late final AppLifecycleListener _ciclo;
  late final LicenciaControl _licencia;
  late final PagoGuardadoControl _guardado;
  late final EsperaSmsControl _sms;

  MiPago? _pago;
  bool _cargando = true;

  /// La última vez no se pudo preguntar, y por qué.
  Fallo? _fallo;

  /// Lo que hay en [_pago] no se pudo comprobar ahora: cuánto hace que se vio la tarjeta.
  Duration? _vistaHace;
  bool _adelantado = false;
  bool _hayTransfermovil = true;

  /// Lo confirmado en esta visita, y hasta cuándo.
  bool _confirmado = false;
  DateTime? _hasta;

  /// Tocó «Escribir el número»: la casilla sale con el teclado puesto.
  bool _escribirYa = false;

  /// A dónde fue tocando.
  VistaPago? _elegida;

  /// Lo que pegó o escribió, por revisar.
  EsperaSms? _leido;

  /// La tarjeta que eligió entre varias, por sus 4 últimas cifras.
  String? _aEsta;

  /// La que copió ya no se usa.
  bool _cambioTarjeta = false;

  /// Lo copiado antes de decir «No», para que lo vea marcado.
  Set<String> _copiadoAntes = const {};

  /// Lo que hay que copiar otra vez, porque es de otra tarjeta.
  final _porCopiar = <String>{};

  /// Abrió donde se paga y falta preguntarle.
  bool _salio = false;

  /// Con qué banco y de qué forma paga, y por qué paso va.
  EleccionPago _eleccion = const EleccionPago();

  /// Eligió en esta visita: «atrás» vuelve a lo que eligió.
  bool _eligiendo = false;

  /// Por código, lo que acaba de tocar. null: lo que digan sus pasos.
  TramoCodigo? _tramoElegido;

  /// Cuándo dijo que entró en su banco, o lo usó. No se guarda: al abrir la app otra vez, quizá ya está fuera.
  DateTime? _entroEn;

  /// El aviso de los pasos está en la barra: puede ir y volver por las recientes, sin tocar nada aquí.
  bool _avisoPuesto = false;

  /// Las veces que salió a pagar: mientras se abre lo otro, otro toque no cuenta.
  int _salidas = 0;

  /// Su sesión del banco se está cerrando sola.
  bool _saliendo = false;

  /// Pagó por código y aún no consta que saliera, aunque su pago ya esté cerrado.
  bool _sigueDentro = false;

  /// Lo que se paga no es lo que copió.
  bool _cambioImporte = false;

  /// Cómo busca su pago. null: de la forma en que paga.
  bool? _buscarPorCodigo;

  /// Ya entró en su banco para mirar sus operaciones.
  bool _entroABuscar = false;

  /// Ya pidió sus últimas operaciones.
  bool _pidioLista = false;
  bool _tarda = false;

  /// Android deja enseñar avisos: sin eso no se le promete ninguno.
  bool _dejaAvisar = true;

  /// El código que el teléfono no pudo poner en el marcador.
  String? _aMano;
  String? _errorNumero;
  String? _notaNumero;
  String? _errorEnvio;
  String? _dichoWhatsapp;
  String _escrito = '';
  bool _enviando = false;

  /// Lo que acaba de avisar es de algo ya pagado.
  bool _deMas = false;

  /// Al salir hay que volver a mirar la licencia. Antes no: si vuelve a valer, el router cerraría esta pantalla.
  bool _cambio = false;

  DateTime get _ahora => ref.read(relojProvider)();

  /// Su cuenta está en otro teléfono: en este solo se termina el pago.
  bool get _enOtro =>
      !(ref.read(licenciaProvider).value?.esteTelefono ?? true);

  String _fecha(DateTime d) => fechaLargaTexto(d, _ahora);

  // Lo que pone [_Guiado].

  /// A dónde vuelve quien aún no ha pagado.
  VistaPago get _dondeIba;

  /// Está en el último paso: al volver se le pregunta.
  bool get _enElUltimo;
  Future<void> _leerEleccion();
  void _quitarAviso();
  bool get _abriendo;
  Future<void> _seguirAlAviso();
  Future<void> _yaPagoEnElAviso();

  /// Cambió algo que ya había copiado: vuelve a ese paso.
  void _volverACopiar();

  /// Pagó por código y sigue dentro de su banco.
  bool get _porSalir;
  Future<void> _salirSolo();
  Future<void> _apuntarSalida();

  @override
  void initState() {
    super.initState();
    _licencia = ref.read(licenciaProvider.notifier);
    _guardado = ref.read(pagoGuardadoProvider.notifier)
      ..pantallaAbierta = true;
    _sms = ref.read(esperaSmsProvider.notifier);
    _ciclo = AppLifecycleListener(
      onResume: () => unawaited(_alVolver()),
      onHide: () => _salio |= _avisoPuesto,
    );
    unawaited(_empezar(yaPago: widget.yaPago));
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

  Future<void> _empezar({bool yaPago = false}) async {
    unawaited(_mirarTransfermovil());
    unawaited(_mirarAvisos());
    await _guardado.listo;
    await _leerEleccion();
    if (!mounted) return;
    // Android pudo cerrar la app con el aviso puesto.
    await _seguirAlAviso();
    if (!mounted) return;
    if (yaPago) await _yaPagoEnElAviso();
    if (!mounted) return;
    final guardado = ref.read(pagoGuardadoProvider);
    _adelantado = guardado.aMedias ? guardado.adelantado : widget.adelantado;
    unawaited(_sms.alAbrir());
    await _cargar();
  }

  /// Entró otra cuenta: nada de lo que hay aquí es suyo.
  void _otraCuenta(String? id) {
    if (!mounted) return;
    _quitarAviso();
    _numero.clear();
    setState(() {
      _pago = null;
      _vistaHace = null;
      _elegida = null;
      _leido = null;
      _aEsta = null;
      _hasta = null;
      _copiadoAntes = const {};
      _porCopiar.clear();
      _eleccion = const EleccionPago();
      _tramoElegido = null;
      _entroEn = null;
      _buscarPorCodigo = null;
      _escrito = '';
      _errorNumero = _notaNumero = _errorEnvio = _dichoWhatsapp = _aMano = null;
      _confirmado = _adelantado = _deMas = _salio = _pidioLista = false;
      _cambioTarjeta = _eligiendo = _entroABuscar = _tarda = false;
      _cambioImporte = _saliendo = _sigueDentro = false;
    });
    if (id != null) unawaited(_empezar());
  }

  Future<void> _mirarTransfermovil() async {
    final hay = await ref.read(telefonoPagoProvider).hayTransfermovil();
    if (mounted) setState(() => _hayTransfermovil = hay);
  }

  Future<void> _mirarAvisos() async {
    final deja = await ref.read(servicioTurnoProvider).notificaciones();
    if (mounted) setState(() => _dejaAvisar = deja);
  }

  /// Vuelve de otra app. Si ya pudo pagar, se le pregunta; si le quedan pasos, sigue por el suyo.
  Future<void> _alVolver() async {
    unawaited(_mirarTransfermovil());
    unawaited(_mirarAvisos());
    // Quizá encendió los datos. Con dos teléfonos, quizá ya avisó en el otro.
    if (!_cargando && (_fallo != null || _enOtro && !_enviando)) {
      unawaited(_cargar());
    }
    if (_abriendo) return;
    await _seguirAlAviso();
    if (!mounted || !_salio) return;
    final toca = switch (_elegida) {
      VistaPago.paso => _enElUltimo,
      VistaPago.codigo => true,
      _ => false,
    };
    if (toca) _preguntar();
  }

  void _preguntar() => setState(() {
    _salio = false;
    _elegida = VistaPago.pregunta;
  });

  void _ir(VistaPago vista, {bool escribir = false}) => setState(() {
    _elegida = vista;
    _escribirYa = escribir;
    _errorNumero = _notaNumero = null;
  });

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _fallo = null;
    });
    try {
      var (:pago, :confirmado) = await _guardado.mirar(
        adelantado: _adelantado,
      );
      if (!mounted) return;
      // Lo empezó por adelantado en el otro teléfono: sin decirlo, el servidor no enseña con qué seguir.
      if (_enOtro &&
          !_adelantado &&
          !confirmado &&
          !pago.debe &&
          !pago.gratis &&
          !pago.enRevision &&
          pago.avisos.any((a) => a.paso == PasoEspera.empezado)) {
        _adelantado = true;
        (:pago, :confirmado) = await _guardado.mirar(adelantado: true);
      }
      final tarda = await _estaTardando();
      if (!mounted) return;
      final l = ref.read(licenciaProvider).value;
      setState(() {
        _pago = _conSuTarjeta(pago);
        _vistaHace = null;
        _tarda = tarda;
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
        // O al revés: el servidor acaba de decir que está en pausa.
        if (_parado && (l?.valida ?? false)) _cambio = true;
      });
      if (_cambioTarjeta || _cambioImporte) {
        // El aviso lleva los de antes.
        _quitarAviso();
        _volverACopiar();
      }
    } on Exception catch (e) {
      final arranque = await ref.read(arranqueProvider)();
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _fallo = Fallo.de(e);
        _usarGuardada(arranque);
      });
    }
  }

  /// No se pudo preguntar: la tarjeta guardada, si todavía vale, y desde cuándo es.
  void _usarGuardada(Arranque? arranque) {
    final guardado = ref.read(pagoGuardadoProvider);
    final tarjeta = guardado.tarjeta;
    // Con el servidor de antes no se guarda, y todo sigue como estaba.
    if (tarjeta == null) return;
    _vistaHace = tarjeta.hace(delTelefono(_ahora), arranque);
    if (_vistaHace == null) {
      // Caducó con la pantalla abierta.
      _pago = null;
    } else if (_pago == null) {
      final p = guardado.vistoConTarjeta;
      if (p != null && p.sePuedePagar && (p.debe || _adelantado)) {
        _pago = _conSuTarjeta(p);
      }
    }
  }

  Future<bool> _estaTardando() async {
    final f = ref.read(pagoGuardadoProvider).enCurso;
    if (f == null || f.numero.isNotEmpty || f.numeroServidor != null) {
      return false;
    }
    final hace = f.hace(await ref.read(arranqueProvider)());
    return hace != null && hace >= _yaTarda;
  }

  /// [pago] con la tarjeta que eligió o que estaba copiando. Si ya no está, la de ahora, y se le dice.
  MiPago _conSuTarjeta(MiPago pago) {
    final f = ref.read(pagoGuardadoProvider).enCurso;
    final aMedias = f != null && f.aMedias;
    final suya = _aEsta ?? (aMedias ? f.datos.tarjetaFin : null);
    final cobro = pago.cobro;
    _cambioTarjeta = _cambioImporte = false;
    final importe = pago.plan?.importe;
    if (aMedias &&
        importe != null &&
        f.datos.importe != null &&
        f.datos.importe != importe &&
        (f.pasos.contains(PasoPago.importe) || f.salioAPagar)) {
      _cambioImporte = true;
      _porCopiar.add(PasoPago.importe);
    }
    if (suya == null || cobro == null) return pago;
    bool es(DatosCobro t) => DatosVistos.ultimas4(t.tarjeta) == suya;
    if (es(cobro)) return pago;
    final otra = pago.tarjetas.where(es).firstOrNull;
    if (otra != null) return pago.pagandoA(otra);
    if (aMedias &&
        (f.pasos.contains(PasoPago.tarjeta) ||
            f.pasos.contains(PasoPago.otroTelefono))) {
      _cambioTarjeta = true;
    }
    _porCopiar.addAll(const [PasoPago.tarjeta, PasoPago.telefono]);
    _aEsta = null;
    return pago;
  }

  /// Lo último que se guardó en el teléfono, sin la tarjeta.
  MiPago? get _visto {
    final datos = ref.read(pagoGuardadoProvider).datos;
    return datos == null ? null : MiPago.desde(datos);
  }

  MiPago? get _loUltimo => _pago ?? _visto;

  /// Lo que tiene delante. Sin internet, lo último que se vio.
  DatosVistos get _vistos =>
      DatosVistos.de(_loUltimo, adelantado: _adelantado);

  /// Lo que se le enseñó al pagar, para comparar el SMS.
  DatosVistos get _pagado {
    final datos = ref.read(pagoGuardadoProvider).enCurso?.datos;
    return datos?.importe == null ? _vistos : datos!;
  }

  CodigosPago? get _codigos => _pago?.codigos ?? _visto?.codigos;

  List<BancoPago> get _bancos => switch (_pago?.bancos) {
    final b? when b.isNotEmpty => b,
    _ => _visto?.bancos ?? const [],
  };

  bool get _hayCodigo {
    final c = _codigos;
    if (CodigosPago.limpio(c?.transferir) == null) return false;
    return c!.entrar == null ||
        (c.pideBanco ? _bancos.isNotEmpty : c.entrarCon(null) != null);
  }

  /// Los pasos dados, para marcarlos.
  Set<String> get _hechos => {
    ...ref.read(pagoGuardadoProvider).hechos,
    ..._copiadoAntes,
  }..removeAll(_porCopiar);

  Set<String> get _copiado => _hechos.intersection(const {
    PasoPago.tarjeta,
    PasoPago.importe,
    PasoPago.telefono,
  });

  /// false: el teléfono no dejó copiarlo. [esperar]: quien abre Transfermóvil por su cuenta no pasa por el botón, y se espera
  /// su SMS desde que copia.
  Future<bool> _copiar(
    String paso,
    String valor, {
    bool esperar = true,
  }) async {
    await _guardado.paso(paso, _vistos);
    if (!await ref.read(avisoDePasosProvider).copiar(valor)) {
      // No se le marca como copiado.
      if (mounted) setState(() => _porCopiar.add(paso));
      return false;
    }
    if (esperar) unawaited(_sms.empezar(_vistos));
    if (!mounted) return true;
    setState(() {
      _porCopiar.remove(paso);
      if (paso == PasoPago.tarjeta) _cambioTarjeta = false;
      if (paso == PasoPago.importe) _cambioImporte = false;
    });
    return true;
  }

  /// Escribe [paso] y empieza a esperar el SMS, en ese orden y antes de abrir nada: el que llegue antes no se puede pedir.
  /// false: no hay que abrir nada, porque ya hay uno por mirar o se cerró la pantalla.
  Future<bool> _antesDeSalir(String paso) async {
    final vistos = _vistos;
    await _sms.empezar(vistos, alSalir: true);
    if (!mounted || ref.read(esperaSmsProvider).fase.tapa) return false;
    await _guardado.paso(paso, vistos);
    return mounted;
  }

  /// El QR. Se apunta: si se cierra la app mientras el otro paga, vuelve aquí.
  Future<void> _desdeOtro() async {
    _ir(VistaPago.otroTelefono);
    await _guardado.paso(PasoPago.otroTelefono, _vistos);
  }

  Future<void> _poner(String codigo) async {
    final abrio = await ref.read(telefonoPagoProvider).marcar(codigo);
    if (mounted) setState(() => _aMano = abrio ? null : codigo);
  }

  Future<void> _entrar(String codigo, BancoPago? banco) async {
    setState(() {
      _elegida = VistaPago.codigo;
      _salidas++;
    });
    if (banco != null) {
      await _guardado.paso(PasoPago.banco(banco.codigo), _vistos);
      if (!mounted) return;
    }
    if (!await _antesDeSalir(PasoPago.codigoEntrar)) return;
    setState(() {
      _tramoElegido = TramoCodigo.entraste;
      _entroEn = null;
    });
    await _poner(codigo);
  }

  /// Con la tarjeta ya copiada, que es lo primero que pregunta.
  Future<void> _transferir(String codigo, String tarjeta) async {
    setState(() {
      _elegida = VistaPago.codigo;
      _salidas++;
    });
    await _copiar(PasoPago.tarjeta, tarjeta, esperar: false);
    if (!mounted) return;
    if (!await _antesDeSalir(PasoPago.codigoTransferir)) return;
    setState(() {
      _salio = true;
      _entroEn = _ahora;
    });
    await _poner(codigo);
  }

  Future<void> _salirDeTransfermovil(String codigo) async {
    await _apuntarSalida();
    if (mounted) await _poner(codigo);
  }

  /// Para mirar sus operaciones primero hay que estar dentro del banco.
  Future<void> _entrarABuscar(String codigo) async {
    setState(() => _entroABuscar = true);
    await _poner(codigo);
  }

  Future<void> _pedirLista(String codigo) async {
    await _sms.empezarABuscar();
    if (!mounted || ref.read(esperaSmsProvider).fase.tapa) return;
    setState(() => _pidioLista = true);
    await _poner(codigo);
  }

  Future<void> _listaEnTransfermovil() async {
    await _sms.empezarABuscar();
    if (!mounted || ref.read(esperaSmsProvider).fase.tapa) return;
    final abrio = await ref.read(telefonoPagoProvider).abrirTransfermovil();
    if (!mounted) return;
    setState(() {
      _pidioLista = true;
      _hayTransfermovil = abrio;
    });
  }

  /// Paga a [otra] de las tarjetas de quien cobra.
  void _usarTarjeta(DatosCobro otra) {
    final pago = _pago;
    if (pago == null || identical(otra, pago.cobro)) return;
    // El aviso lleva la de antes.
    _quitarAviso();
    setState(() {
      _pago = pago.pagandoA(otra);
      _aEsta = DatosVistos.ultimas4(otra.tarjeta);
      _cambioTarjeta = false;
      _porCopiar.addAll(const [PasoPago.tarjeta, PasoPago.telefono]);
    });
  }

  /// Lo que se escribe o se pega en la casilla. De un mensaje entero solo queda el número, a la vista.
  void _alEscribir(String texto) {
    final pegado =
        texto.length > largoMaximoNumero || texto.length - _escrito.length > 6;
    if (pegado) {
      _tomar(texto);
      return;
    }
    setState(() {
      _escrito = texto;
      _errorNumero = _notaNumero = null;
    });
    _apuntarNumero(numeroValido(texto) ?? '');
  }

  void _apuntarNumero(String numero, [String origen = 'escrito']) =>
      unawaited(_guardado.anotarNumero(numero, _vistos, origen: origen));

  void _malNumero(String porQue) {
    _numero.clear();
    // Mientras lo escribía pudo quedar apuntado.
    _apuntarNumero('');
    setState(() {
      _escrito = '';
      _notaNumero = null;
      _errorNumero = porQue;
    });
  }

  /// Lo pegado: un SMS entero, la lista de sus últimas operaciones o solo el número. [revisar]: pasa ya a «¿Es este tu pago?».
  void _tomar(String texto, {bool revisar = false}) {
    if (leerLista(texto) case final lista?) return _tomarLista(lista);
    final sms = leerSms(texto);
    if (sms.tipo == TipoSms.fallo) {
      _malNumero(
        'Ese SMS dice que ese intento no se cobró${sms.motivo == null ? '' : ': «${sms.motivo}»'}. '
        'Si hiciste otro, pega el suyo.',
      );
      return;
    }
    final numero = numeroDelSms(texto);
    final cobro = _pago?.cobro;
    if (esTarjeta(texto) ||
        numero != null &&
            (numero == cobro?.tarjeta || numero == cobro?.telefono)) {
      _malNumero(
        'Eso es la tarjeta o el teléfono, no el número de transacción. Copia el SMS que te llegó al pagar.',
      );
      return;
    }
    if (numero == null) {
      _malNumero(
        'No encontré el número. Copia un solo SMS, el del pago, o escribe el número.',
      );
      return;
    }
    final eraMas = texto.trim().length > largoMaximoNumero;
    _numero.value = TextEditingValue(
      text: numero,
      selection: TextSelection.collapsed(offset: numero.length),
    );
    setState(() {
      _escrito = numero;
      _errorNumero = null;
      _notaNumero = eraMas
          ? 'Del mensaje solo tomé el número: $numero. Lo demás no se guarda ni se envía.'
          : null;
    });
    if (revisar) {
      _revisar(
        sms.tipo == TipoSms.pago
            ? sms
            : SmsPago(TipoSms.pago, numero: numero),
      );
    } else {
      _apuntarNumero(numero);
    }
  }

  void _tomarLista(List<SmsPago> lista) {
    final suyas = lasQueCuadran(lista, _pagado, usados: _yaDados);
    _numero.clear();
    _escrito = '';
    final otras = suyas.isNotEmpty
        ? const <SmsPago>[]
        : lasDeEseDia(
            lista,
            ref.read(pagoGuardadoProvider).enCurso?.pasoEn,
            usados: _yaDados,
          );
    if (otras.isNotEmpty) {
      setState(
        () => _leido = EsperaSms(
          fase: FaseSms.elegir,
          opciones: otras,
          sinCuadrar: true,
          origen: 'lista',
        ),
      );
    } else if (suyas.isEmpty) {
      _malNumero(
        'En esa lista no vemos tu pago. Puede tardar en salir: mira otra vez en un rato y no pagues de nuevo.',
      );
    } else if (suyas.length == 1) {
      _revisar(suyas.single, origen: 'lista');
    } else {
      setState(
        () => _leido = EsperaSms(
          fase: FaseSms.elegir,
          opciones: suyas,
          origen: 'lista',
        ),
      );
    }
  }

  /// Los números que el servidor ya tiene.
  Set<String> get _yaDados => {
    for (final f in ref.read(pagoGuardadoProvider).fichas)
      ?f.numeroServidor,
  };

  void _revisar(SmsPago sms, {String origen = 'escrito'}) {
    if (_yaDados.contains(sms.numero)) {
      setState(
        () => _errorNumero = 'Ese número ya nos lo diste. Mira en tu SMS si le falta o le cambia una letra.',
      );
      return;
    }
    final desde = ref.read(pagoGuardadoProvider).enCurso?.pasoEn;
    if (cuadra(sms, _pagado, desde: desde)) {
      unawaited(_enviar(sms.numero, origen: origen));
      return;
    }
    final mal = descuadre(sms, _pagado);
    // Si no cuadra se apunta cuando diga que es el suyo.
    if (mal == null) _apuntarNumero(sms.numero, origen);
    setState(() {
      _errorNumero = _notaNumero = null;
      _leido = EsperaSms(
        fase: FaseSms.revisar,
        sms: sms,
        descuadre: mal,
        origen: origen,
      );
    });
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
    _tomar(texto, revisar: true);
  }

  void _revisarEscrito() {
    final escrito = _numero.text.trim();
    final numero = esTarjeta(escrito) ? escrito : numeroDelSms(escrito);
    if (numero == null) {
      setState(
        () => _errorNumero = 'Ese número no está completo. Míralo en tu SMS, junto a «Nro. Transaccion».',
      );
      return;
    }
    _tomar(numero, revisar: true);
  }

  /// El número que quedó apuntado y sin mandar: se apagó antes de decir que era el suyo.
  EsperaSms _deLaFicha(FichaPago f) => EsperaSms(
    fase: FaseSms.revisar,
    sms: SmsPago(TipoSms.pago, numero: f.numero),
    origen: f.origen ?? 'escrito',
  );

  /// «Sí, es mi pago», con lo que trajo el SMS o con lo que puso él.
  Future<void> _esMiPago(EsperaSms? suyo) async {
    if (_enviando) return;
    final EsperaSms leido = suyo ?? ref.read(esperaSmsProvider);
    final numero = leido.sms?.numero;
    if (numero == null) return;
    setState(() => _enviando = true);
    if (suyo == null) {
      await _sms.aceptar();
      if (!mounted) return;
    }
    await _enviar(numero, origen: leido.origen, descuadre: leido.descuadre);
    if (mounted && suyo == null) _sms.cerrar();
  }

  /// «No es este».
  void _noEsEste(EsperaSms? suyo) {
    if (suyo == null) {
      unawaited(_sms.noEsEste());
      return;
    }
    _numero.clear();
    _escrito = '';
    _apuntarNumero('');
    setState(() {
      _leido = null;
      _elegida = VistaPago.numero;
    });
  }

  void _elegir(EsperaSms? suyo, SmsPago? cual) {
    if (suyo == null) {
      unawaited(_sms.elegir(cual));
    } else if (cual != null) {
      _revisar(cual, origen: 'lista');
    } else {
      setState(() => _leido = null);
      _malNumero(
        'Si ninguna es la tuya, puede tardar en salir. Mira otra vez en un rato y no pagues de nuevo.',
      );
    }
  }

  /// Deja lo que se decía del SMS y va a [vista].
  void _trasElSms(VistaPago vista, {bool escribir = false}) {
    _sms.cerrar();
    _ir(vista, escribir: escribir);
  }

  /// «Sí»: con su número, si lo tiene.
  Future<void> _enviar(
    String? numero, {
    String? origen,
    Descuadre? descuadre,
  }) async {
    setState(() {
      _enviando = true;
      _deMas = false;
      _leido = null;
      _errorNumero = _notaNumero = _errorEnvio = null;
    });
    _quitarAviso();
    // Se mira antes: si se confirma al momento, el pago ya no está aquí.
    final dentro = _porSalir;
    try {
      final r = await _guardado.avisar(
        _vistos,
        numero: numero,
        origen: numero == null ? null : origen ?? 'escrito',
        descuadre: descuadre,
      );
      if (!mounted) return;
      _cambio = true;
      final antes = _loUltimo;
      _limpiar();
      if (r.deMas) {
        setState(() {
          _enviando = false;
          _deMas = true;
        });
        // Lo que debe ahora es otra cosa, y se puede pagar. Sin esperarlo: el SMS que cuadraba se mandaría otra vez.
        unawaited(_cargar());
        return;
      }
      if (r.falta != null) {
        // Ya se contó, y es una parte: cuánto falta y a dónde se paga lo dice el servidor.
        setState(() => _enviando = false);
        unawaited(_cargar());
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
      final fallo = Fallo.de(e);
      _noEnviado(
        e is AvisoAnulado || fallo == Fallo.red ? null : fallo.mensaje,
      );
    } finally {
      // Después de mandarlo: marcar un código puede cortar los datos.
      if (dentro && mounted) unawaited(_salirSolo());
    }
  }

  /// Ese pago ya está contestado: el siguiente empieza de cero.
  void _limpiar() {
    _numero.clear();
    _escrito = '';
    _elegida = null;
    _copiadoAntes = const {};
    _porCopiar.clear();
    _tramoElegido = null;
    _buscarPorCodigo = null;
    _salio = _pidioLista = _entroABuscar = _tarda = false;
  }

  void _noEnviado(String? porQue) {
    if (!mounted) return;
    setState(() {
      _enviando = false;
      _elegida = null;
      _errorEnvio = porQue;
    });
  }

  /// «No sé»: el servidor también lo busca, y mientras puede trabajar igual que con «Sí».
  Future<void> _noSe() async {
    if (_enviando) return;
    _quitarAviso();
    setState(() {
      _enviando = true;
      _errorEnvio = null;
    });
    await _guardado.responder(RespuestaPago.noSe, _vistos);
    await _acabarDeMandar();
  }

  /// «No puedo ahora»: sigue igual, y el teléfono se lo recuerda una vez.
  Future<void> _ahoraNo() async {
    await _guardado.dejarParaLuego();
    if (!mounted) return;
    setState(() {
      _pidioLista = false;
      _elegida = null;
    });
  }

  /// Lo que quedó sin mandar. Si tampoco se pudo guardar, primero se intenta escribir.
  Future<void> _mandarAhora() async {
    if (_enviando) return;
    setState(() {
      _enviando = true;
      _errorEnvio = null;
    });
    await _acabarDeMandar();
  }

  Future<void> _acabarDeMandar() async {
    await _guardado.enviarPendientes();
    if (!mounted) return;
    final guardado = ref.read(pagoGuardadoProvider);
    final falta = guardado.aMedias && guardado.enCurso!.porMandar;
    setState(() {
      _enviando = false;
      if (falta) {
        _elegida = null;
      } else {
        _cambio = true;
        _limpiar();
      }
    });
    if (!falta) await _cargar();
  }

  /// «Todavía no»: vuelve a los datos con todo como estaba, también la espera del SMS.
  Future<void> _todaviaNo() async {
    final sePuede = _pago?.sePuedePagar ?? false;
    setState(() {
      _salio = false;
      _tramoElegido = null;
      _copiadoAntes = _copiado;
      // Sin la tarjeta no hay datos a los que volver: se intenta verla.
      _elegida = sePuede ? _dondeIba : VistaPago.sinRed;
    });
    if (!sePuede && !_cargando) await _cargar();
  }

  /// «No pagué»: se cierra lo empezado, sin más recordatorios y sin mandarle otra vez a pagar.
  Future<void> _noPague() async {
    final si = await confirmar(
      context,
      titulo: '¿Cerramos este pago?',
      detalle: 'Si pagaste, no lo cierres: toca «Volver» y dinos que sí.',
      si: 'No pagué: cerrarlo',
      no: 'Volver',
      noPrimero: true,
      icono: Icons.close,
    );
    if (!si || !mounted || _enviando) return;
    // Mientras lo pensaba pudo llegar su SMS.
    final f = ref.read(pagoGuardadoProvider).enCurso;
    if (ref.read(esperaSmsProvider).fase.tapa ||
        f != null && (!f.porPreguntar || f.numero.isNotEmpty)) {
      return;
    }
    final dentro = _porSalir;
    _quitarAviso();
    await _guardado.responder(RespuestaPago.no, _vistos);
    if (!mounted) return;
    _limpiar();
    setState(() {
      _cambio = true;
      _sigueDentro = dentro;
      _elegida = VistaPago.cerrado;
    });
  }

  Future<void> _whatsapp(String numero) async {
    final abrio = await ref
        .read(telefonoPagoProvider)
        .whatsapp(
          numero,
          textoAyudaPago(
            perfil: ref.read(perfilProvider).value,
            guardado: ref.read(pagoGuardadoProvider),
            pago: _loUltimo,
          ),
        );
    if (!mounted) return;
    setState(
      () => _dichoWhatsapp = abrio
          ? 'En WhatsApp, toca enviar. No mandes nunca tu PIN ni tu tarjeta.'
          : 'No encontramos WhatsApp en este teléfono. Escríbenos al $numero.',
    );
  }

  /// El aviso del servidor que es este pago.
  AvisoServidor? get _suAviso =>
      avisoDeAhora(ref.read(pagoGuardadoProvider), _loUltimo);

  /// Lo que no cuadra de su pago. Manda lo que llegó; si no, lo que dijo su SMS.
  Descuadre? get _suDescuadre {
    final f = ref.read(pagoGuardadoProvider).enCurso;
    final aviso = _suAviso;
    if (aviso?.descuadre case final d?) return d;
    final d = f?.descuadre;
    if (d == null || aviso?.paso == PasoEspera.encontrado) return null;
    // El servidor sabe qué tarjetas valen: si ya tiene ese número y no dice que fuera a otra, no lo fue.
    if (d.tarjetaFin == null || aviso?.numero != f!.numero) return d;
    return d.importe == null && d.moneda == null
        ? null
        : (importe: d.importe, moneda: d.moneda, tarjetaFin: null);
  }

  /// Lo más grave de lo que no cuadra, con las cifras para enseñarlo.
  ({Desajuste que, num? pagado, num? debe, String moneda, String? nuestra})?
  get _noCuadra {
    final f = ref.read(pagoGuardadoProvider).enCurso;
    final aviso = _suAviso;
    final d = _suDescuadre;
    if (d == null) return null;
    final debe = f?.datos.importe ?? aviso?.importe;
    final moneda = f?.datos.moneda ?? aviso?.moneda ?? 'CUP';
    final nuestra = f?.datos.tarjetaFin ?? aviso?.tarjetaFin;
    final cosas = explicarDescuadre(
      d,
      debe: debe,
      moneda: moneda,
      tarjetaFin: nuestra,
    );
    if (cosas.isEmpty) return null;
    return (
      que: cosas.first.$1,
      pagado: d.importe ?? debe,
      debe: debe,
      moneda: moneda,
      nuestra: nuestra,
    );
  }

  /// El número de transacción que tiene el servidor, o el que se dio aquí.
  String? get _suNumero =>
      numeroDeAhora(ref.read(pagoGuardadoProvider), _loUltimo);

  String? get _suImporte {
    final aviso = _suAviso;
    final datos = ref.read(pagoGuardadoProvider).enCurso?.datos;
    final plan = _loUltimo?.plan;
    final d = _suDescuadre;
    if (d?.importe ?? (d?.moneda == null ? null : aviso?.importe ?? datos?.importe)
        case final importe?) {
      return dinero(
        importe,
        d?.moneda ?? aviso?.moneda ?? datos?.moneda ?? 'CUP',
      );
    }
    return switch ((aviso?.importe, datos?.importe, plan?.importe)) {
      (final num n, _, _) => dinero(n, aviso?.moneda ?? 'CUP'),
      (_, final num n, _) => dinero(n, datos?.moneda ?? 'CUP'),
      (_, _, final num n) => dinero(n, plan?.moneda ?? 'CUP'),
      _ => null,
    };
  }

  /// El servidor dice, en esta visita o en la licencia, que está en pausa por su pago. Lo guardado de otro día no para a nadie.
  bool get _parado {
    final l = ref.read(licenciaProvider).value;
    return l?.enPausaPor == 'pago_en_revision' && l?.porSuPago != null ||
        _pago != null && _suPausa == 'ya';
  }

  /// Como [EnEspera.pausa], de su pago de ahora.
  String? get _suPausa =>
      ref.read(pagoGuardadoProvider).espera?.pausa ?? _suAviso?.pausa;

  /// Por qué está en pausa, con las palabras del servidor. Recién avisado la licencia todavía no las trae.
  String get _porQueParado {
    final l = ref.read(licenciaProvider).value;
    return (l?.enPausaPor == 'pago_en_revision' ? l?.porSuPago : null) ??
        'Estamos buscando tu pago. En cuanto nos llegue, vuelves a trabajar.';
  }

  bool get _trabaja {
    if (_parado) return false;
    final licencia = ref.read(licenciaProvider);
    return licencia.vale ||
        ref.read(pagoGuardadoProvider).sigueTrabajando(licencia.value);
  }

  /// Está en pausa y avisar puede bastarle para volver. No se le promete: lo dice el servidor al contestar.
  bool get _trabajaria =>
      _loUltimo?.confirmacion != null &&
      ref
          .read(pagoGuardadoProvider)
          .trabajaSiAvisa(ref.read(licenciaProvider).value);

  /// Quien puede trabajar va a sus solicitudes; quien no, a donde estaba.
  void _seguir() {
    if (_trabaja) {
      ref.read(volverAlInicioProvider.notifier).ir(context);
    } else {
      Navigator.of(context).pop();
    }
  }
}
