part of 'pagar_pantalla.dart';

/// Lleva de la mano a quien paga: qué banco y qué forma eligió, por qué paso va, el aviso que le acompaña fuera de la app y salir
/// de su banco al terminar por código.
mixin _Guiado on _Acciones {
  late final AvisoDePasos _aviso;
  StreamSubscription<String>? _toques;

  /// De camino a Transfermóvil: volver de la pregunta de los avisos no es volver de pagar.
  @override
  bool _abriendo = false;

  @override
  void initState() {
    super.initState();
    _aviso = ref.read(avisoDePasosProvider);
    _toques = _aviso.toques.listen(_alTocarAviso);
  }

  @override
  void dispose() {
    unawaited(_toques?.cancel());
    super.dispose();
  }

  @override
  Future<void> _leerEleccion() async {
    final usuario = ref.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    final datos = await ref
        .read(copiaLocalProvider)
        .leer(usuario, ParteCopia.formaPago);
    if (mounted && usuario == ref.read(usuarioConPerfilProvider)) {
      setState(() => _eleccion = EleccionPago.desde(datos));
    }
  }

  void _guardarEleccion(EleccionPago nueva) {
    setState(() => _eleccion = nueva);
    final usuario = ref.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    unawaited(
      ref
          .read(copiaLocalProvider)
          .guardar(usuario, ParteCopia.formaPago, nueva.aMapa()),
    );
  }

  /// Los que puede elegir: los de los pasos y los que el servidor solo conoce por su código.
  List<PasosBanco> get _susBancos {
    final lista = ref.read(pagoGuardadoProvider).bancos;
    final otro = lista.last;
    return [
      ...lista.where((b) => !b.esOtro),
      for (final b in _bancos)
        if (!lista.any((l) => l.codigo == b.codigo))
          PasosBanco(banco: b.codigo, nombre: b.nombre, pasos: otro.pasos),
      otro,
    ];
  }

  /// El que eligió o, si empezó con una versión anterior, el que quedó en su pago.
  PasosBanco? get _suBanco {
    final pasos = ref.read(pagoGuardadoProvider).enCurso?.pasos ?? const {};
    final todos = _susBancos;
    return todos.where((b) => b.banco == _eleccion.banco).firstOrNull ??
        todos
            .where(
              (b) =>
                  b.codigo != null && pasos.contains(PasoPago.banco(b.codigo!)),
            )
            .firstOrNull;
  }

  /// Con qué se entra por código en [banco]. null: hay código, pero no para ese.
  BancoPago? _paraEntrar(PasosBanco? banco) =>
      _bancos.where((b) => b.codigo == banco?.codigo).firstOrNull;

  bool _hayCodigoEn(PasosBanco? banco) =>
      _hayCodigo && (!_codigos!.pideBanco || _paraEntrar(banco) != null);

  /// Paga por código. Si ya no se puede, por Transfermóvil.
  bool get _porCodigo {
    if (!_hayCodigoEn(_suBanco)) return false;
    final forma = _eleccion.forma;
    return forma == null
        ? ref.read(pagoGuardadoProvider).enCurso?.porCodigo ?? false
        : forma == FormaPago.codigo;
  }

  /// Por dónde empieza: quien ya eligió va directo a «Esto vas a hacer».
  VistaPago get _entrada {
    final banco = _suBanco;
    if (banco == null) return VistaPago.banco;
    return _eleccion.forma == null && _hayCodigoEn(banco) && !_porCodigo
        ? VistaPago.forma
        : VistaPago.resumen;
  }

  @override
  VistaPago get _dondeIba => _porCodigo
      ? VistaPago.codigo
      : _suBanco == null
      ? VistaPago.copiar
      : VistaPago.paso;

  void _elegirBanco(PasosBanco banco) {
    final otro = banco.banco != _suBanco?.banco;
    _guardarEleccion(_eleccion.conBanco(banco.banco));
    if (otro) {
      _quitarAviso();
      // Estaba dentro de otro banco: hay que entrar en este.
      _tramoElegido = TramoCodigo.entrar;
      _entroEn = null;
    }
    _eligiendo = true;
    _ir(_hayCodigoEn(banco) ? VistaPago.forma : VistaPago.resumen);
  }

  void _elegirForma(FormaPago forma) {
    _guardarEleccion(_eleccion.conForma(forma));
    if (forma == FormaPago.codigo) _quitarAviso();
    _eligiendo = true;
    _ir(VistaPago.resumen);
  }

  void _cambiar() {
    _eligiendo = true;
    _ir(_hayCodigoEn(_suBanco) ? VistaPago.forma : VistaPago.banco);
  }

  // Por Transfermóvil, paso a paso.

  /// Lo que se pone en Transfermóvil. null: no se sabe a dónde pagar.
  DatosPaso? get _datosPaso {
    final cobro = _pago?.cobro;
    final plan = _pago?.plan;
    final tarjeta = cobro?.tarjeta;
    if (tarjeta == null || plan == null) return null;
    return (
      tarjeta: tarjeta,
      monto: dinero(plan.importe, '').trim(),
      moneda: plan.moneda,
      movil: cobro?.telefono,
    );
  }

  List<PasoBanco> get _pasos =>
      (_suBanco ?? ref.read(pagoGuardadoProvider).bancos.last).para(
        conMovil: _datosPaso?.movil != null,
      );

  /// El del pago que está haciendo. El ya contestado no cuenta: lo siguiente es otro pago.
  String? get _idFicha {
    final f = ref.read(pagoGuardadoProvider).enCurso;
    return f == null || f.recibida || f.respuesta == RespuestaPago.no
        ? null
        : f.id;
  }

  /// Por cuál va, desde 0. Si control quitó pasos mientras pagaba, el último.
  int get _pasoActual => _eleccion.ficha == _idFicha
      ? _eleccion.paso.clamp(0, _pasos.length - 1)
      : 0;

  @override
  bool get _enElUltimo => _pasoActual == _pasos.length - 1;

  void _ponerPaso(int i) => _guardarEleccion(
    _eleccion.enPaso(max(i, 0), _idFicha),
  );

  /// Con las flechas. El aviso de la barra, si está, va con él.
  Future<void> _irAPaso(int i) async {
    _ponerPaso(i);
    final datos = _datosPaso;
    if (datos == null || await _aviso.pasoActual() == null || !mounted) return;
    await _mostrarAviso(i, pasosDelAviso(_pasos, datos));
  }

  Future<bool> _mostrarAviso(int i, List<PasoDelAviso> avisos) {
    final ultimo = i == avisos.length - 1;
    return _aviso.mostrar(
      paso: i + 1,
      total: avisos.length,
      titulo: avisos[i].titulo,
      detalle: avisos[i].detalle,
      copiar: ultimo ? null : avisos[i + 1].copiar,
      ultimo: ultimo,
    );
  }

  static String _pasoDe(CampoPago campo) => switch (campo) {
    CampoPago.tarjeta => PasoPago.tarjeta,
    CampoPago.monto => PasoPago.importe,
    CampoPago.movil => PasoPago.telefono,
  };

  Future<bool> _copiarCampo(CampoPago campo, {bool esperar = true}) async {
    final datos = _datosPaso;
    final valor = datos == null ? null : valorDe(campo, datos);
    return valor != null &&
        await _copiar(_pasoDe(campo), valor, esperar: esperar);
  }

  /// El siguiente dato que le falta copiar o, si no queda ninguno, el último paso.
  int get _siguienteSinCopiar {
    final hechos = _hechos;
    final pasos = _pasos;
    final i = pasos.indexWhere(
      (p) => p.campo != null && !hechos.contains(_pasoDe(p.campo!)),
    );
    return i < 0 ? pasos.length - 1 : i;
  }

  /// La primera vez, si el teléfono no deja enseñar avisos, se le pide.
  Future<void> _pedirAvisos() async {
    if (_dejaAvisar || _eleccion.pidioAvisos) return;
    _guardarEleccion(_eleccion.conPermisoPedido());
    final deja = await ref.read(servicioTurnoProvider).pedirNotificaciones();
    if (mounted) setState(() => _dejaAvisar = deja);
  }

  /// Copia lo que toca y abre Transfermóvil, con el aviso del paso delante. Sin aviso, al volver le espera el dato siguiente.
  Future<void> _abrirTransfermovil() async {
    if (_abriendo) return;
    _abriendo = true;
    try {
      await _salirATransfermovil();
    } finally {
      _abriendo = false;
    }
  }

  Future<void> _salirATransfermovil() async {
    await _pedirAvisos();
    final datos = _datosPaso;
    if (!mounted || datos == null) return;
    setState(() {
      _elegida = VistaPago.paso;
      _salidas++;
    });
    final pasos = _pasos;
    final i = _pasoActual;
    final avisos = pasosDelAviso(pasos, datos);
    await _aviso.cargar(avisos);
    // Hasta llegar al formulario, la tarjeta ya va copiada.
    final antes = i < pasos.indexWhere((p) => p.campo != null);
    final campo = antes ? CampoPago.tarjeta : pasos[i].campo;
    if (campo != null) await _copiarCampo(campo, esperar: false);
    if (!mounted || !await _antesDeSalir(PasoPago.abrir)) {
      return _quitarAviso();
    }
    // Con la primera copia, el pago ya tiene su ficha.
    _ponerPaso(i);
    final avisa = await _mostrarAviso(i, avisos);
    if (!mounted) return _quitarAviso();
    final abrio = await ref.read(telefonoPagoProvider).abrirTransfermovil();
    if (!abrio || !avisa) _quitarAviso();
    if (!mounted) return;
    _avisoPuesto = abrio && avisa;
    setState(() {
      _hayTransfermovil = abrio;
      _salio = abrio;
    });
    if (abrio && !avisa) _ponerPaso(max(i, _siguienteSinCopiar));
  }

  @override
  void _quitarAviso() {
    _avisoPuesto = false;
    unawaited(_aviso.quitar());
  }

  /// Por dónde va en el aviso, que se mueve también con la app cerrada. El de otro pago, ya cerrado, se quita.
  @override
  Future<void> _seguirAlAviso() async {
    final usuario = ref.read(usuarioConPerfilProvider);
    final paso = await _aviso.pasoActual();
    if (!mounted || usuario != ref.read(usuarioConPerfilProvider)) return;
    if (paso == null) {
      _avisoPuesto = false;
    } else if (ref.read(pagoGuardadoProvider).aMedias &&
        _eleccion.ficha == _idFicha) {
      _avisoPuesto = true;
      _ponerPaso(paso - 1);
    } else {
      _quitarAviso();
    }
  }

  /// Lo que toca en el aviso, con Transfermóvil delante.
  void _alTocarAviso(String toque) =>
      unawaited(toque == 'ya_pague' ? _yaPagoEnElAviso() : _seguirAlAviso());

  /// «Ya pagué» en el aviso, quizá con la app recién abierta: se le pregunta, que pudo tocarlo sin querer.
  @override
  Future<void> _yaPagoEnElAviso() async {
    await _guardado.listo;
    final f = ref.read(pagoGuardadoProvider).enCurso;
    if (!mounted || _enviando || f == null) return;
    if (f.aMedias && f.porPreguntar && f.salioAPagar) _preguntar();
  }

  @override
  void _volverACopiar() {
    final i = _pasos.indexWhere(
      (p) => p.campo != null && _porCopiar.contains(_pasoDe(p.campo!)),
    );
    if (i >= 0 && i < _pasoActual) _ponerPaso(i);
  }

  // Por código.

  TramoCodigo get _tramo =>
      _tramoElegido ??
      tramoCodigo(
        _hechos,
        hayEntrar: _codigos?.entrar != null,
        dentro: _dentroAhora,
      );

  /// Dijo hace poco que entró.
  bool get _dentroAhora =>
      _entroEn != null &&
      _ahora.difference(_entroEn!).abs() < _Acciones._dentroDura;

  void _marcarOtraVez() => setState(() => _tramoElegido = TramoCodigo.entrar);

  /// «Empezar». Aunque antes dijera que entró, se le pregunta. Si cambió de banco, entra en el nuevo.
  void _empezarPorCodigo() {
    if (_tramoElegido != TramoCodigo.entrar) _tramoElegido = null;
    _entroEn = null;
    _ir(VistaPago.codigo);
  }

  Future<void> _yaEntro() async {
    setState(() {
      _elegida = VistaPago.codigo;
      _tramoElegido = null;
      _entroEn = _ahora;
    });
    await _guardado.paso(PasoPago.codigoDentro, _vistos);
  }

  @override
  bool get _porSalir =>
      _porCodigo &&
      CodigosPago.limpio(_codigos?.salir) != null &&
      (_sigueDentro || _dentroEnSuPago);

  bool get _dentroEnSuPago {
    final pasos = ref.read(pagoGuardadoProvider).enCurso?.pasos ?? const {};
    return pasos.contains(PasoPago.codigoTransferir) &&
        !pasos.contains(PasoPago.codigoSalir);
  }

  /// Ya salió. Si el pago se cerró entre medias, no hay dónde apuntarlo.
  @override
  Future<void> _apuntarSalida() async {
    _sigueDentro = false;
    _entroEn = null;
    if (_dentroEnSuPago) await _guardado.pasoDeEste(PasoPago.codigoSalir);
  }

  @override
  Future<void> _salirSolo() async {
    final usuario = ref.read(usuarioConPerfilProvider);
    setState(() => _saliendo = _sigueDentro = true);
    final r = await ref.read(salirDelBancoProvider).salir(explicar: _explicar);
    if (!mounted || usuario != ref.read(usuarioConPerfilProvider)) return;
    if (r == SalirDelBanco.hecho) await _apuntarSalida();
    if (mounted) setState(() => _saliendo = false);
  }

  Future<bool> _explicar() async {
    if (!mounted) return false;
    setState(() => _saliendo = false);
    final quiere = await confirmar(
      context,
      titulo: '¿Salimos de tu banco por ti?',
      detalle: 'Android te va a pedir permiso para llamar. Es solo para salir de tu banco por ti, al terminar de pagar.',
      si: 'Sí, salir por mí',
      no: 'No, salgo yo',
      peligro: false,
      icono: Icons.logout,
    );
    if (mounted) setState(() => _saliendo = quiere);
    return quiere;
  }

  // Buscar su pago.

  /// Busca llamando a un código y no en Transfermóvil.
  bool get _buscaPorCodigo {
    if (CodigosPago.limpio(_codigos?.operaciones) == null) return false;
    final f = ref.read(pagoGuardadoProvider).enCurso;
    return !_hayTransfermovil ||
        (_buscarPorCodigo ?? (_porCodigo || (f?.porCodigo ?? false)));
  }
}
