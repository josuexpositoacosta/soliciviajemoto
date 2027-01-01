part of 'pagar_pantalla.dart';

/// Lleva de la mano a quien paga: qué banco y qué forma eligió, por qué paso va, el aviso que le acompaña fuera de la app y salir
/// de su banco al terminar por código.
mixin _Guiado on _Acciones {
  late final AvisoDePasos _aviso;
  StreamSubscription<String>? _toques;

  @override
  void initState() {
    super.initState();
    _aviso = ref.read(avisoDePasosProvider);
    _toques = _aviso.toques.listen(_alTocarAviso);
  }

  @override
  void dispose() {
    unawaited(_toques?.cancel());
    _quitarAviso();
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
    _eligiendo = true;
    // Estaba dentro de otro banco: hay que entrar en este.
    if (otro && _hechos.contains(PasoPago.codigoEntrar)) {
      _tramoElegido = TramoCodigo.entrar;
    }
    _ir(_hayCodigoEn(banco) ? VistaPago.forma : VistaPago.resumen);
  }

  void _elegirForma(FormaPago forma) {
    _guardarEleccion(_eleccion.conForma(forma));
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

  String? get _idFicha => ref.read(pagoGuardadoProvider).enCurso?.id;

  /// Por cuál va, desde 0. Si control quitó pasos mientras pagaba, el último.
  int get _pasoActual => _eleccion.ficha == _idFicha
      ? _eleccion.paso.clamp(0, _pasos.length - 1)
      : 0;

  @override
  bool get _enElUltimo => _pasoActual == _pasos.length - 1;

  void _ponerPaso(int i) => _guardarEleccion(
    _eleccion.enPaso(i.clamp(0, _pasos.length - 1), _idFicha),
  );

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
    await _pedirAvisos();
    if (!mounted) return;
    setState(() => _elegida = VistaPago.paso);
    final pasos = _pasos;
    final i = _pasoActual;
    // Hasta llegar al formulario, la tarjeta ya va copiada.
    final antes = i < pasos.indexWhere((p) => p.campo != null);
    final campo = antes ? CampoPago.tarjeta : pasos[i].campo;
    final copiado = campo != null && await _copiarCampo(campo, esperar: false);
    if (!mounted || !await _antesDeSalir(PasoPago.abrir)) return;
    // Con la primera copia, el pago ya tiene su ficha.
    _ponerPaso(i);
    final avisa = await _mostrarAviso(copiado: copiado);
    if (!mounted) return;
    final abrio = await ref.read(telefonoPagoProvider).abrirTransfermovil();
    if (!mounted) return;
    setState(() {
      _hayTransfermovil = abrio;
      _salio = abrio;
    });
    if (!abrio) {
      _quitarAviso();
    } else if (!avisa) {
      _ponerPaso(max(i, _siguienteSinCopiar));
    }
  }

  Future<bool> _mostrarAviso({required bool copiado}) async {
    final datos = _datosPaso;
    if (datos == null) return false;
    final pasos = _pasos;
    final i = _pasoActual;
    final (:titulo, :detalle, :copiar) = textoDelAviso(
      pasos,
      i,
      datos,
      copiado: copiado,
    );
    try {
      return await _aviso.mostrar(
        paso: i + 1,
        total: pasos.length,
        titulo: titulo,
        detalle: detalle,
        copiar: copiar,
        ultimo: i == pasos.length - 1,
      );
    } on Exception {
      // Sin aviso se sigue dentro de la app.
      return false;
    }
  }

  @override
  void _quitarAviso() => unawaited(_aviso.quitar().catchError((_) {}));

  /// Lo que toca en el aviso, con Transfermóvil delante.
  void _alTocarAviso(String toque) {
    final dijo = ref.read(pagoGuardadoProvider).enCurso?.respuesta != null;
    // Uno que llegue tarde no manda otro aviso.
    if (!mounted || _enviando || _confirmado || dijo || _datosPaso == null) {
      return;
    }
    final i = _pasoActual;
    switch (toque) {
      case 'siguiente' || 'copiar':
        unawaited(_moverAviso(i + 1));
      case 'atras':
        unawaited(_moverAviso(i - 1));
      case 'datos':
        unawaited(
          _moverAviso(max(i, _pasos.indexWhere((p) => p.campo != null))),
        );
      case 'ya_pague':
        unawaited(_enviar(null));
    }
  }

  /// Copia el dato de ese paso, si lo lleva, y cambia el aviso.
  Future<void> _moverAviso(int i) async {
    _ponerPaso(i);
    final campo = _pasos[_pasoActual].campo;
    final copiado = campo != null && await _copiarCampo(campo, esperar: false);
    if (mounted) await _mostrarAviso(copiado: copiado);
  }

  // Por código.

  TramoCodigo get _tramo =>
      _tramoElegido ??
      tramoCodigo(_hechos, hayEntrar: _codigos?.entrar != null);

  void _marcarOtraVez() => setState(() => _tramoElegido = TramoCodigo.entrar);

  Future<void> _yaEntro() async {
    setState(() {
      _elegida = VistaPago.codigo;
      _tramoElegido = TramoCodigo.transferir;
    });
    await _guardado.paso(PasoPago.codigoDentro, _vistos);
  }

  @override
  bool get _porSalir {
    final pasos = ref.read(pagoGuardadoProvider).enCurso?.pasos ?? const {};
    return CodigosPago.limpio(_codigos?.salir) != null &&
        pasos.contains(PasoPago.codigoTransferir) &&
        !pasos.contains(PasoPago.codigoSalir);
  }

  @override
  Future<void> _salirSolo() async {
    setState(() => _saliendo = true);
    var r = SalirDelBanco.noSePudo;
    try {
      r = await ref.read(salirDelBancoProvider).salir();
    } on Exception {
      // Le queda el botón.
    }
    if (r == SalirDelBanco.hecho) {
      await _guardado.pasoDeEste(PasoPago.codigoSalir);
    }
    if (mounted) setState(() => _saliendo = false);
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
