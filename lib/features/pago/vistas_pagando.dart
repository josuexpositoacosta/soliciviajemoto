part of 'pagar_pantalla.dart';

/// Mientras paga: el paso de Transfermóvil por el que va, los tres tramos por código y las otras formas.
mixin _VistasPagando on _VistasElegir {
  _Partes _paso(MiPago p) {
    if (!_hayTransfermovil) return _copiarDatos(p);
    final pasos = _pasos;
    final i = _pasoActual;
    final paso = pasos[i];
    final datos = _datosPaso!;
    final campo = paso.campo;
    return (
      [
        ..._notaCambioTarjeta(),
        ..._notaVista(),
        PasoYFlechas(
          key: const Key('paso-y-flechas'),
          paso: i + 1,
          total: pasos.length,
          alAnterior: i == 0 ? null : () => _irAPaso(i - 1),
          alSiguiente: i == pasos.length - 1
              ? _preguntar
              : () => _irAPaso(i + 1),
        ),
        TituloPago(paso.titulo, grande: true, key: const Key('titulo-paso')),
        if (paso.detalle case final detalle?) ...[
          Text(detalle, style: const TextStyle(fontSize: Letra.cuerpo)),
          huecoPago,
        ],
        Column(
          key: const Key('asi-se-rellena'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _formulario(pasos, ahora: i),
        ),
        huecoPago,
        ..._notaEspera(),
        _yaPague(),
        EnlaceAccion(
          key: const Key('ver-pasos'),
          texto: 'Ver todos los pasos',
          icono: Icons.list,
          alPulsar: () => _ir(VistaPago.resumen),
        ),
        ..._ayuda(),
      ],
      [
        Boton(
          key: const Key('abrir-transfermovil'),
          texto: campo == null
              ? 'Volver a Transfermóvil'
              : 'Copiar ${campo == CampoPago.monto ? datos.monto : campo.corto} y volver',
          icono: campo == null ? Icons.open_in_new : Icons.copy,
          alPulsar: _abrirTransfermovil,
        ),
      ],
    );
  }

  Widget _yaPague() => EnlaceAccion(
    key: const Key('ya-termine'),
    texto: 'Ya pagué',
    icono: Icons.check,
    alPulsar: _preguntar,
  );

  // Por código.

  _Partes _codigo(MiPago p) {
    final c = _codigos;
    final transferir = CodigosPago.limpio(c?.transferir);
    if (c == null || transferir == null) return _resumenApp(p);
    final tramo = _tramo;
    final (cuerpo, pie) = switch (tramo) {
      TramoCodigo.entrar => _entrarEnElBanco(p, c),
      TramoCodigo.entraste => _siEntro(
        antes: _tramoElegido == null && estuvoDentro(_hechos),
      ),
      TramoCodigo.transferir => _ahoraTransfiere(p, transferir),
    };
    return (
      [
        ..._notaCambioTarjeta(),
        ..._notaVista(),
        if (c.entrar != null) TramosCodigo.de(tramo),
        ...cuerpo,
      ],
      pie,
    );
  }

  static const _contestaPronto = Nota(
    texto: 'Contesta pronto: la ventana se cierra sola.',
    icono: Icons.timer,
    tono: TonoNota.aviso,
  );

  static const _dosLineas = Nota(
    texto: '¿Tienes dos líneas? Elige la de tu banco.',
    icono: Icons.call,
  );

  _Partes _entrarEnElBanco(MiPago p, CodigosPago c) {
    final banco = _suBanco;
    final codigo = c.entrarCon(_paraEntrar(banco));
    // Ya no hay código para su banco.
    if (codigo == null) return _resumenApp(p);
    return (
      [
        TituloPago('Entra en ${banco?.nombre ?? 'tu banco'}', grande: true),
        LoQueVera(codigo, key: const Key('lo-que-vera')),
        huecoPago,
        ..._notaMarcador(),
        const Nota(
          texto: 'Tu PIN lo escribes en la ventana de la operadora. Nosotros no lo vemos ni guardamos nada.',
          icono: Icons.verified_user,
          tono: TonoNota.exito,
        ),
        huecoPago,
        _contestaPronto,
        huecoPago,
        _dosLineas,
        if (_esperandoSms) _enlacePegar(),
        ..._ayuda(),
      ],
      [
        Boton(
          key: const Key('marcar'),
          texto: 'Entrar en mi banco',
          icono: Icons.call,
          alPulsar: () => _entrar(codigo, _paraEntrar(banco)),
        ),
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('ya-entre'),
          texto: 'Ya entré',
          icono: Icons.check,
          tipo: TipoBoton.tonal,
          alPulsar: _yaEntro,
        ),
      ],
    );
  }

  /// [antes]: ya dijo que entró, pero hace rato o en otra visita.
  _Partes _siEntro({required bool antes}) => (
    [
      MensajeCentrado(
        icono: Icons.account_balance,
        titulo: antes
            ? '¿Sigues dentro de tu banco?'
            : '¿Entraste en tu banco?',
        detalle: antes
            ? 'El banco te saca solo al rato. Si no estás seguro, entra otra vez.'
            : 'Si la ventana se cerró, márcalo otra vez.',
        tono: Tono.primario,
        claveTitulo: const Key('titulo-entraste'),
      ),
      ..._notaMarcador(),
      _dosLineas,
      ..._ayuda(),
    ],
    [
      Boton(
        key: const Key('si-entro'),
        texto: 'Sí: ahora transferir',
        icono: Icons.arrow_forward,
        alPulsar: _yaEntro,
      ),
      const SizedBox(height: Medidas.s),
      Boton(
        key: const Key('no-entro'),
        texto: antes ? 'No: entrar otra vez' : 'No: marcar otra vez',
        icono: Icons.replay,
        tipo: TipoBoton.tonal,
        alPulsar: _marcarOtraVez,
      ),
    ],
  );

  _Partes _ahoraTransfiere(MiPago p, String codigo) {
    final otraVez = _hechos.contains(PasoPago.codigoTransferir);
    return (
      [
        TituloPago(
          otraVez ? 'Transfiere otra vez' : 'Ahora, transfiere',
          grande: true,
        ),
        if (otraVez) ...[
          const Nota(
            key: Key('no-lo-repitas'),
            texto: 'Si ya aceptaste allí, no lo repitas.',
            icono: Icons.back_hand,
            tono: TonoNota.aviso,
          ),
          huecoPago,
        ],
        LoQueVera(codigo, key: const Key('lo-que-vera')),
        huecoPago,
        ..._notaMarcador(),
        const TituloPago('Cuando pregunte, contesta:'),
        Column(
          key: const Key('copiar-codigo'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _contesta(p, copiar: true),
        ),
        _contestaPronto,
        huecoPago,
        ..._notaEspera(),
        if (otraVez) _yaPague(),
        if (_codigos?.entrar != null)
          EnlaceAccion(
            key: const Key('no-entro'),
            texto: 'Entrar otra vez en mi banco',
            icono: Icons.replay,
            alPulsar: _marcarOtraVez,
          ),
        ..._ayuda(),
      ],
      [
        Boton(
          key: const Key('marcar'),
          texto: 'Copiar tarjeta y marcar',
          icono: otraVez ? Icons.replay : Icons.call,
          alPulsar: () => _transferir(codigo, _datosPaso!.tarjeta),
        ),
      ],
    );
  }

  // Otras formas.

  _Partes _otrasFormas(MiPago p) => (
    [
      const TituloPago('Pagar'),
      ListaFilas(
        key: const Key('formas-de-pagar'),
        filas: [
          FilaAccion(
            key: const Key('copiar-datos'),
            icono: Icons.copy,
            tono: Tono.primario,
            titulo: 'Copiar los datos',
            detalle: 'Tarjeta, monto y móvil',
            alPulsar: () => _ir(VistaPago.copiar),
          ),
          // El servidor de antes no sabe cuál es el pago de otro teléfono: con él no se ofrece.
          if (p.confirmacion != null)
            FilaAccion(
              key: const Key('pagar-desde-otro'),
              icono: Icons.qr_code_2,
              tono: Tono.primario,
              titulo: 'Desde otro teléfono',
              detalle: 'Con un código QR',
              alPulsar: _desdeOtro,
            ),
          if (p.tarjetas.isNotEmpty)
            FilaAccion(
              key: const Key('otro-banco'),
              icono: Icons.credit_card,
              tono: Tono.primario,
              titulo: 'A otra tarjeta nuestra',
              detalle: 'Si con esta no puedes',
              alPulsar: () => _ir(VistaPago.otraTarjeta),
            ),
        ],
      ),
      const SizedBox(height: Medidas.m),
      const TituloPago('Ya pagué'),
      ListaFilas(
        filas: [
          FilaAccion(
            key: const Key('ya-esta-pagado'),
            icono: Icons.task_alt,
            tono: Tono.primario,
            titulo: 'Ya está pagado',
            detalle: 'Pagué yo, u otra persona por mí',
            alPulsar: () => _ir(VistaPago.numero),
          ),
          FilaAccion(
            key: const Key('buscar-pago'),
            icono: Icons.search,
            tono: Tono.primario,
            titulo: 'Buscar mi pago',
            detalle: 'No sé si salió',
            alPulsar: () => _ir(VistaPago.buscar),
          ),
        ],
      ),
      ..._ayuda(),
    ],
    const [],
  );

  _Partes _copiarDatos(MiPago p) {
    final datos = _datosPaso!;
    final cobro = p.cobro!;
    final hechos = _hechos;
    Widget dato(CampoPago campo, String etiqueta, String valor) => CampoGuia(
      key: Key('copiar-${_Guiado._pasoDe(campo)}'),
      etiqueta: etiqueta,
      valor: valor,
      estado: hechos.contains(_Guiado._pasoDe(campo))
          ? EstadoCampo.hecho
          : EstadoCampo.normal,
      alCopiar: () => unawaited(_copiarCampo(campo)),
    );
    return (
      [
        ..._notaCambioTarjeta(),
        ..._notaVista(),
        ..._sinTransfermovil(),
        huecoPago,
        Column(
          key: const Key('datos-para-copiar'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            dato(
              CampoPago.tarjeta,
              'Tarjeta',
              _Vistas._enGrupos(datos.tarjeta),
            ),
            dato(CampoPago.monto, 'Monto', datos.monto),
            if (datos.movil case final movil?)
              dato(CampoPago.movil, 'Móvil a confirmar', movilTexto(movil)),
          ],
        ),
        huecoPago,
        if (_deQuien(cobro) case final quien?) ...[
          Nota(key: const Key('de-quien'), texto: quien, icono: Icons.person),
          huecoPago,
        ],
        const Nota(
          texto: 'Al pagar, marca «El destinatario recibe mi número de móvil».',
          icono: Icons.check_box,
        ),
        huecoPago,
        Nota(
          texto:
              'Antes de aceptar: que termine en ${DatosVistos.ultimas4(datos.tarjeta)} y sean ${datos.monto} ${datos.moneda}.',
          icono: Icons.visibility,
        ),
        huecoPago,
        ..._notaEspera(),
        ..._ayuda(),
      ],
      [
        Boton(
          key: const Key('ya-termine'),
          texto: 'Ya pagué',
          icono: Icons.check,
          alPulsar: _preguntar,
        ),
      ],
    );
  }

  static String? _deQuien(DatosCobro c) => switch ((c.banco, c.titular)) {
    (final banco?, final titular?) => '$banco, a nombre de $titular.',
    (_, final titular?) => 'A nombre de $titular.',
    (final banco?, _) => banco,
    _ => null,
  };

  /// Para pagar desde otro teléfono.
  _Partes _otroTelefono(MiPago p) {
    final cobro = p.cobro!;
    final plan = p.plan!;
    final qr = textoQr(cobro);
    return (
      [
        ..._notaCambioTarjeta(),
        ..._notaVista(),
        const TituloPago(
          'Lee este QR con el Transfermóvil del otro teléfono',
        ),
        if (qr != null) ...[QrPago(qr, key: const Key('qr-pago')), huecoPago],
        // El QR no lleva el monto.
        DatosDelPago([
          DatoPago('Monto', dinero(plan.importe, plan.moneda), grande: true),
          DatoPago('Tarjeta', _Vistas._enGrupos(cobro.tarjeta!)),
          if (cobro.titular case final titular?)
            DatoPago('A nombre de', titular),
          if (cobro.banco case final banco?) DatoPago('Banco', banco),
          if (cobro.telefono case final movil?)
            DatoPago('Móvil a confirmar', movilTexto(movil)),
        ], key: const Key('datos-a-mano')),
        huecoPago,
        const Nota(
          texto: 'El SMS llega al otro teléfono. Pide que te lo reenvíen.',
          icono: Icons.sms,
          tono: TonoNota.aviso,
        ),
        ..._ayuda(),
      ],
      [
        Boton(
          key: const Key('ya-esta-pagado'),
          texto: 'Ya está pagado',
          icono: Icons.task_alt,
          alPulsar: () => _ir(VistaPago.numero),
        ),
      ],
    );
  }

  _Partes _otraTarjeta(MiPago p) => (
    [
      const TituloPago('¿A cuál quieres pagar?', grande: true),
      ListaFilas(
        filas: [
          for (final t in [?p.cobro, ...p.tarjetas])
            FilaAccion(
              key: Key('tarjeta-${DatosVistos.ultimas4(t.tarjeta)}'),
              icono: identical(t, p.cobro)
                  ? Icons.check_circle
                  : Icons.credit_card,
              tono: Tono.primario,
              titulo: t.banco ?? t.nombre ?? 'Otra tarjeta',
              detalle: [
                'Termina en ${DatosVistos.ultimas4(t.tarjeta)}',
                if (identical(t, p.cobro)) 'Tienes esta',
                ?t.titular,
              ].join(' · '),
              alPulsar: () {
                if (!identical(t, p.cobro)) {
                  _usarTarjeta(t);
                  // Hay que pegar la tarjeta otra vez, iba por donde iba.
                  _ponerPaso(0);
                }
                _ir(_entrada);
              },
            ),
        ],
      ),
      huecoPago,
      const Nota(
        texto: 'Todas son nuestras. El importe es el mismo.',
        icono: Icons.info,
      ),
    ],
    const [],
  );
}
