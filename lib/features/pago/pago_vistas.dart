part of 'pagar_pantalla.dart';

/// Lo que se ve en cada [VistaPago].
mixin _Vistas on _Acciones {
  static String _enGrupos(String tarjeta) =>
      tarjeta.replaceAllMapped(RegExp('.{4}'), (m) => '${m[0]} ').trimRight();

  static const _ayudaYa = 'Tu PIN y tu tarjeta van solo en Transfermóvil. Aquí nunca te los pedimos.';

  /// Hasta cuándo tiene, en una frase.
  String _plazo(MiPago p) {
    final vence = p.vence;
    final para = p.para;
    if (vence == null) return '';
    if (!_ahora.isBefore(para ?? vence)) {
      return _trabajaria
          ? 'Tu cuenta está en pausa: al avisar vuelves a trabajar.'
          : 'Tu cuenta está en pausa: al confirmarse el pago vuelves a trabajar.';
    }
    if (!_ahora.isBefore(vence) && para != null) {
      return 'Venció el ${_fecha(vence)}. Paga antes del ${_fecha(para)}.';
    }
    return 'Tienes hasta el ${_fecha(vence)}.';
  }

  Widget _verSolicitudes() => Boton(
    key: const Key('ver-solicitudes'),
    texto: _trabaja ? 'Ver solicitudes' : 'Volver',
    icono: _trabaja ? Icons.notifications : Icons.arrow_back,
    alPulsar: _seguir,
  );

  Widget _enlacePagado(String texto) => EnlaceAccion(
    key: const Key('ya-esta-pagado'),
    texto: texto,
    icono: Icons.check_circle,
    alPulsar: () => _ir(VistaPago.numero),
  );

  /// «Necesito ayuda con mi pago», si el administrador puso con quién hablar.
  List<Widget> _ayuda() => [
    if (_loUltimo?.contactos.isNotEmpty ?? false)
      EnlaceAccion(
        key: const Key('pedir-ayuda'),
        texto: 'Necesito ayuda con mi pago',
        icono: Icons.support_agent,
        alPulsar: () => AyudaPagoPantalla.abrir(context),
      ),
  ];

  /// Lo mismo o, con un servidor sin contactos, el WhatsApp de siempre.
  List<Widget> _hablar() => [
    ..._ayuda(),
    if (_loUltimo case MiPago(
      contactos: [],
      whatsapp: final numero?,
    )) ...[
      EnlaceAccion(
        key: const Key('pedir-ayuda'),
        texto: 'Hablar con nosotros',
        icono: Icons.chat,
        alPulsar: () => _whatsapp(numero),
      ),
      if (_dichoWhatsapp case final dicho?)
        Semantics(
          liveRegion: true,
          child: Nota(
            key: const Key('dicho-whatsapp'),
            texto: dicho,
            icono: Icons.info,
          ),
        ),
    ],
  ];

  /// La tarjeta es la guardada: desde cuándo, y que puede haber cambiado. Va en todo sitio donde se enseña.
  List<Widget> _notaVista({bool conBoton = true}) => [
    if (_vistaHace case final hace?) ...[
      Nota(
        key: const Key('tarjeta-vista'),
        texto:
            '${_fallo == Fallo.servidor ? 'No pudimos comprobar la tarjeta.' : 'Sin internet.'} '
            'Tarjeta vista ${haceTexto(hace)}: puede haber cambiado. Si puedes, conéctate antes de pagar.',
        icono: Icons.cloud_off,
        tono: TonoNota.aviso,
      ),
      if (conBoton)
        EnlaceAccion(
          key: const Key('ver-tarjeta-hoy'),
          texto: _cargando ? 'Mirando…' : 'Ver la tarjeta de hoy',
          icono: Icons.refresh,
          alPulsar: _cargando ? null : _cargar,
        ),
      huecoPago,
    ],
  ];

  /// El teléfono no abrió el marcador: el código, a la vista para marcarlo él.
  List<Widget> _notaMarcador() => [
    if (_aMano case final codigo?) ...[
      Nota(
        key: const Key('marcar-a-mano'),
        texto: 'No pudimos abrir el teléfono. Marca tú $codigo y llama.',
        icono: Icons.dialpad,
        tono: TonoNota.error,
      ),
      huecoPago,
    ],
  ];

  /// Lo que se dice de la espera, sin tiempos ni errores: esperar es cosa del teléfono.
  /// [conPegar] false: la vista ya tiene su «Pegar mi SMS».
  List<Widget> _notaEspera({bool conPegar = true}) {
    final (texto, icono) = switch (ref.read(esperaSmsProvider)) {
      EsperaSms(nota: NotaSms.noPuede) => (
        'Este teléfono no puede leer el SMS solo. Cuando te llegue, cópialo y pégalo aquí.',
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
        'Esperando tu SMS. Puede tardar más de 30 minutos. Si ya pagaste, no pagues otra vez.',
        Icons.hourglass_top,
      ),
      _ => (null, Icons.info),
    };
    if (texto == null) return const [];
    return [
      Semantics(
        liveRegion: true,
        child: Nota(
          key: const Key('nota-sms'),
          texto: texto,
          icono: icono,
          tono: TonoNota.aviso,
        ),
      ),
      if (conPegar) _enlacePegar(),
      huecoPago,
    ];
  }

  Widget _enlacePegar() => EnlaceAccion(
    key: const Key('pegar-sms'),
    texto: 'Pegar mi SMS',
    icono: Icons.content_paste,
    alPulsar: () => _ir(VistaPago.numero),
  );

  bool get _esperandoSms =>
      ref.read(esperaSmsProvider).fase == FaseSms.esperando;

  List<Widget> _historial() {
    // En un teléfono que no es el de la cuenta, solo el pago de ahora.
    if (_enOtro) return const [];
    final pagos = _loUltimo?.historial ?? const <PagoHecho>[];
    final avisos = _loUltimo?.avisos ?? const <AvisoServidor>[];
    final todos = EnlaceAccion(
      key: const Key('ver-mis-pagos'),
      texto: 'Ver mis pagos',
      icono: Icons.receipt_long,
      alPulsar: () => MisPagosPantalla.abrir(context, desdePago: true),
    );
    if (pagos.isEmpty) {
      return [
        if (avisos.any((a) => a.paso != PasoEspera.empezado)) todos,
      ];
    }
    return [
      const SizedBox(height: Medidas.m),
      Tarjeta(
        key: const Key('historial-pagos'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const TituloPago('Tus pagos'),
            for (final h in pagos)
              Padding(
                padding: const EdgeInsets.only(bottom: Medidas.xs),
                child: Text(
                  '${_fecha(h.en)}: ${dinero(h.importe, h.moneda)}'
                  '${h.medio == 'efectivo' ? ' en efectivo' : ''}'
                  '${h.hasta == null ? '' : ', hasta el ${_fecha(h.hasta!)}'}',
                  style: const TextStyle(fontSize: Letra.cuerpo),
                ),
              ),
          ],
        ),
      ),
      todos,
    ];
  }

  /// PA1 sin internet, con la tarjeta guardada.
  _Partes _preparaGuardada(MiPago p) {
    final plan = p.plan!;
    final cobro = p.cobro!;
    final antes = p.para ?? p.vence;
    final aTiempo = antes != null && _ahora.isBefore(antes);
    return (
      [
        ..._notaVista(conBoton: false),
        DatosDelPago(
          [
            DatoPago(
              'Tu plan',
              dinero(plan.importe, plan.moneda),
              grande: true,
            ),
            DatoPago(
              'Tarjeta',
              'termina en ${DatosVistos.ultimas4(cobro.tarjeta) ?? ''}',
            ),
            if (cobro.titular case final titular?)
              DatoPago('A nombre de', titular),
            if (aTiempo) DatoPago('Paga antes del', _fecha(antes)),
          ],
          key: const Key('tarjeta-guardada'),
        ),
        huecoPago,
        if (plan.rebaja case final rebaja?) ...[
          Nota(key: const Key('rebaja'), texto: rebaja, icono: Icons.sell),
          huecoPago,
        ],
        if (!aTiempo && _plazo(p).isNotEmpty) ...[
          Nota(texto: _plazo(p), icono: Icons.info),
          huecoPago,
        ],
        if (_hayCodigo) ...[
          const Nota(
            texto: 'Por código no gasta datos. Solo hace falta cobertura.',
            icono: Icons.dialpad,
          ),
          EnlaceAccion(
            key: const Key('empezar-a-pagar'),
            texto: 'Pagar con la app Transfermóvil',
            icono: Icons.open_in_new,
            alPulsar: () => _ir(VistaPago.rellena),
          ),
        ],
        _enlacePagado('Ya está pagado'),
        ..._ayuda(),
      ],
      [
        if (_hayCodigo)
          Boton(
            key: const Key('pagar-por-codigo'),
            texto: 'Pagar por código',
            icono: Icons.dialpad,
            alPulsar: () => _ir(VistaPago.codigo),
          )
        else
          Boton(
            key: const Key('empezar-a-pagar'),
            texto: 'Empezar a pagar',
            icono: Icons.arrow_forward,
            alPulsar: () => _ir(VistaPago.rellena),
          ),
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('ver-tarjeta-hoy'),
          texto: 'Ver la tarjeta de hoy',
          icono: Icons.refresh,
          tipo: TipoBoton.tonal,
          cargando: _cargando,
          alPulsar: _cargar,
        ),
      ],
    );
  }

  _Partes _prepara(MiPago p) {
    if (_vistaHace != null) return _preparaGuardada(p);
    // El servidor de antes no sabe cuál es el pago de otro teléfono: con él no se ofrece.
    final conQr = p.confirmacion != null;
    final plan = p.plan!;
    final leeSms = ref.read(esperaSmsProvider).nota != NotaSms.noPuede;
    final obligatoria = p.confirmacion == 'obligatoria';
    return (
      [
        Tarjeta(
          key: const Key('resumen-pago'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                dinero(plan.importe, plan.moneda),
                key: const Key('titulo-pago'),
                style: Letra.titular(
                  Letra.display,
                  color: Paleta.de(context).primarioTexto,
                ),
              ),
              if (plan.rebaja case final rebaja?)
                Text(
                  rebaja,
                  key: const Key('rebaja'),
                  style: const TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              Text(
                '${p.debe ? 'Tu plan' : 'Pago por adelantado: tu plan'} de ${plan.dias} días. ${_plazo(p)}',
                style: const TextStyle(fontSize: Letra.cuerpo),
              ),
              if (p.despues case final despues?) Text(despues),
            ],
          ),
        ),
        huecoPago,
        Tarjeta(
          key: const Key('pasos-pago'),
          child: Column(
            children: [
              const PasoNumerado(
                numero: 1,
                titulo: 'Rellena la transferencia',
                detalle: 'Te damos cada dato para copiar',
                ahora: true,
              ),
              PasoNumerado(
                numero: 2,
                titulo: 'Vuelve y di si pagaste',
                detalle: _trabajaria
                    ? '${_trabaja ? 'Sigues trabajando' : 'Vuelves a trabajar'} enseguida'
                    : 'Con eso buscamos tu pago',
              ),
              PasoNumerado(
                numero: 3,
                titulo: leeSms
                    ? 'Si llega el SMS, toca «Permitir»'
                    : 'Cuando llegue el SMS, pégalo aquí',
                detalle: leeSms
                    ? 'Android te enseña solo ese mensaje'
                    : 'Lo copias de tus mensajes',
                masDetalle: obligatoria
                    ? 'Hace falta para confirmar tu pago'
                    : 'Así se confirma antes',
              ),
            ],
          ),
        ),
        huecoPago,
        const Nota(
          texto: _ayudaYa,
          icono: Icons.lock,
          tono: TonoNota.exito,
        ),
        if (_hayCodigo || conQr) ...[
          huecoPago,
          if (conQr) const TituloPago('¿De otra forma?'),
          ListaFilas(
            key: const Key('otras-formas'),
            filas: [
              if (_hayCodigo)
                FilaAccion(
                  key: const Key('pagar-por-codigo'),
                  icono: Icons.dialpad,
                  titulo: 'Sin internet: por código',
                  detalle: 'Llamas a un código. Solo hace falta cobertura',
                  alPulsar: () => _ir(VistaPago.codigo),
                ),
              if (conQr)
                FilaAccion(
                  key: const Key('pagar-desde-otro'),
                  icono: Icons.qr_code_2,
                  titulo: 'Desde otro teléfono: con un QR',
                  detalle: 'Paga otra persona, o tú desde otro móvil',
                  alPulsar: _desdeOtro,
                ),
            ],
          ),
        ],
        _enlacePagado('Ya está pagado'),
      ],
      [
        Boton(
          key: const Key('empezar-a-pagar'),
          texto: 'Empezar a pagar',
          icono: Icons.arrow_forward,
          alPulsar: () => _ir(VistaPago.rellena),
        ),
      ],
    );
  }

  /// La tarjeta, el monto y el móvil, cada uno con su «Copiar». [enLaApp]: además, lo que se elige en la app.
  List<Widget> _datosParaCopiar(MiPago p, {required bool enLaApp}) {
    final cobro = p.cobro!;
    final tarjeta = cobro.tarjeta!;
    final plan = p.plan!;
    final telefono = cobro.telefono;
    final monto = dinero(plan.importe, '').trim();
    final hechos = _hechos;
    final toca = [
      PasoPago.tarjeta,
      PasoPago.importe,
      if (telefono != null) PasoPago.telefono,
    ].where((paso) => !hechos.contains(paso)).firstOrNull;
    PasoNumerado dato(
      int numero,
      String paso,
      String titulo,
      String valor, {
      String? aLaVista,
      String? mas,
    }) {
      final hecho = hechos.contains(paso);
      return PasoNumerado(
        numero: numero,
        titulo: titulo,
        detalle: '${hecho ? 'Ya copiado: ' : ''}${aLaVista ?? valor}',
        masDetalle: mas,
        hecho: hecho,
        ahora: toca == paso,
        claveCopiar: Key('copiar-$paso'),
        copiar: () => _copiar(paso, valor),
      );
    }

    return [
      dato(
        1,
        PasoPago.tarjeta,
        'Tarjeta del destinatario',
        tarjeta,
        aLaVista: _enGrupos(tarjeta),
        mas: switch ((cobro.banco, cobro.titular)) {
          (final banco?, final titular?) =>
            '$banco, a nombre de $titular. Compruébalo',
          (_, final titular?) => 'A nombre de $titular. Compruébalo',
          (final banco?, _) => banco,
          _ => null,
        },
      ),
      dato(
        2,
        PasoPago.importe,
        'Monto',
        monto,
        aLaVista: dinero(plan.importe, plan.moneda),
        mas: plan.rebaja,
      ),
      if (enLaApp) ...[
        PasoNumerado(
          numero: 3,
          titulo: 'Moneda',
          detalle: 'Elige ${plan.moneda}',
        ),
        const PasoNumerado(
          numero: 4,
          titulo: 'Tipo de cuenta',
          detalle: 'La tuya, de donde sale el dinero',
        ),
      ],
      if (telefono != null)
        dato(
          enLaApp ? 5 : 3,
          PasoPago.telefono,
          enLaApp ? 'Móvil a confirmar' : 'Móvil a confirmar, si lo pide',
          telefono,
        ),
    ];
  }

  List<Widget> _notaCambioTarjeta() => [
    if (_cambioTarjeta) ...[
      const Nota(
        key: Key('tarjeta-cambio'),
        texto: 'La tarjeta cambió. Si todavía no has pagado, usa esta. ¿Ya pagaste a la de antes? También vale: no pagues otra vez.',
        icono: Icons.credit_card,
        tono: TonoNota.aviso,
      ),
      EnlaceAccion(
        key: const Key('pague-a-la-de-antes'),
        texto: 'Ya pagué a la de antes',
        icono: Icons.check_circle,
        alPulsar: _preguntar,
      ),
      huecoPago,
    ],
  ];

  void _casilla(String cual) => setState(() {
    if (!_casillas.remove(cual)) _casillas.add(cual);
  });

  List<Widget> _enlaceTarjetas(MiPago p) => [
    if (p.tarjetas.isNotEmpty)
      EnlaceAccion(
        key: const Key('otro-banco'),
        texto: 'Pagar a otro banco',
        icono: Icons.account_balance,
        alPulsar: _elegirTarjeta,
      ),
  ];

  Widget _yaTermine({bool segundo = true}) => Boton(
    key: const Key('ya-termine'),
    texto: 'Ya terminé allí',
    icono: Icons.check,
    tipo: segundo ? TipoBoton.tonal : TipoBoton.primario,
    alPulsar: _preguntar,
  );

  /// PA1, para pagar desde otro teléfono.
  _Partes _otroTelefono(MiPago p) {
    final cobro = p.cobro!;
    final plan = p.plan!;
    final qr = textoQr(cobro);
    final monto = dinero(plan.importe, plan.moneda);
    return (
      [
        ..._notaCambioTarjeta(),
        ..._notaVista(),
        if (qr != null) ...[
          QrPago(qr, key: const Key('qr-pago')),
          huecoPago,
        ],
        Tarjeta(
          key: const Key('pasos-otro'),
          child: Column(
            children: [
              const PasoNumerado(
                numero: 1,
                titulo: 'Escanea el QR',
                detalle: 'Con Transfermóvil, en el otro teléfono',
              ),
              PasoNumerado(
                numero: 2,
                titulo: 'Escribe el monto: $monto',
                detalle: 'El QR no lo lleva',
                masDetalle: plan.rebaja,
              ),
              const PasoNumerado(
                numero: 3,
                titulo: 'Pide el SMS del pago',
                detalle: 'Le llega al otro teléfono. Que te lo mande o te diga el número',
              ),
            ],
          ),
        ),
        huecoPago,
        const TituloPago('¿No lee el QR? Ponlo a mano'),
        DatosDelPago(
          [
            DatoPago('Tarjeta', _enGrupos(cobro.tarjeta!)),
            if (cobro.titular case final titular?)
              DatoPago('A nombre de', titular),
            if (cobro.banco case final banco?) DatoPago('Banco', banco),
            DatoPago('Monto', monto),
            if (cobro.telefono case final movil?)
              DatoPago('Móvil a confirmar', movil),
          ],
          key: const Key('datos-a-mano'),
        ),
        ..._enlaceTarjetas(p),
        ..._ayuda(),
      ],
      [
        Boton(
          key: const Key('ya-esta-pagado'),
          texto: 'Ya está pagado',
          icono: Icons.check_circle,
          alPulsar: () => _ir(VistaPago.numero),
        ),
      ],
    );
  }

  _Partes _rellena(MiPago p) {
    final salio = _salio || _hechos.contains(PasoPago.abrir);
    return (
      [
        ..._notaCambioTarjeta(),
        ..._notaVista(),
        if (_copiadoAntes.isNotEmpty) ...[
          const Nota(
            key: Key('seguimos'),
            texto: 'Seguimos donde ibas. Lo que ya copiaste está marcado.',
            icono: Icons.check_circle,
            tono: TonoNota.exito,
          ),
          huecoPago,
        ],
        const TituloPago('Así se rellena', key: Key('asi-se-rellena')),
        const Text(
          'En Transfermóvil, entra en «Transferir Efectivo» y pon esto:',
          style: TextStyle(fontSize: Letra.cuerpo),
        ),
        huecoPago,
        Tarjeta(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ..._datosParaCopiar(p, enLaApp: true),
              const Divider(),
              CasillaPago(
                key: const Key('casilla-movil'),
                titulo: 'El destinatario recibe mi número de móvil',
                detalle: 'Márcala allí: así sabemos que eres tú',
                marcada: _casillas.contains('movil'),
                alCambiar: () => _casilla('movil'),
              ),
              CasillaPago(
                key: const Key('casilla-saldo'),
                titulo: 'Omitir saldo restante en el SMS',
                detalle: 'Márcala allí: así nadie ve tu saldo',
                marcada: _casillas.contains('saldo'),
                alCambiar: () => _casilla('saldo'),
              ),
            ],
          ),
        ),
        ..._enlaceTarjetas(p),
        huecoPago,
        if (!_hayTransfermovil) ...[
          const Nota(
            key: Key('sin-transfermovil'),
            texto: 'No encontramos Transfermóvil en este teléfono. Si la tienes, ábrela tú y vuelve aquí.',
            icono: Icons.info,
            tono: TonoNota.aviso,
          ),
          if (_hayCodigo)
            EnlaceAccion(
              key: const Key('pagar-por-codigo'),
              texto: 'Pagar por código, sin la app',
              icono: Icons.dialpad,
              alPulsar: () => _ir(VistaPago.codigo),
            ),
          huecoPago,
        ],
        ..._notaEspera(),
        const Nota(
          texto: 'Si no te deja entrar, espera y prueba otra vez: eso no es haber pagado.',
          icono: Icons.info,
        ),
        ..._ayuda(),
      ],
      [
        if (_hayTransfermovil) ...[
          Boton(
            key: const Key('abrir-transfermovil'),
            texto: 'Abrir Transfermóvil',
            icono: Icons.open_in_new,
            alPulsar: _abrirTransfermovil,
          ),
          if (salio) ...[const SizedBox(height: Medidas.s), _yaTermine()],
        ] else
          _yaTermine(segundo: false),
      ],
    );
  }

  /// El banco de su tarjeta: el que tocó, el que quedó apuntado o el único que hay.
  BancoPago? get _suBanco {
    final bancos = _bancos;
    final hechos = _hechos;
    return bancos.where((b) => b.codigo == _banco?.codigo).firstOrNull ??
        bancos
            .where((b) => hechos.contains(PasoPago.banco(b.codigo)))
            .firstOrNull ??
        (bancos.length == 1 ? bancos.single : null);
  }

  _Partes _codigo(MiPago p) {
    final c = _codigos;
    final transferir = CodigosPago.limpio(c?.transferir);
    if (c == null || transferir == null) return _rellena(p);
    final banco = c.pideBanco ? _suBanco : null;
    final entrar = c.pideBanco && banco == null ? null : c.entrarCon(banco);
    final salir = CodigosPago.limpio(c.salir);
    final hayEntrar = c.entrar != null;
    final entro =
        !hayEntrar ||
        _hechos.contains(PasoPago.codigoEntrar) && !_entrarOtraVez;
    final monto = dinero(p.plan!.importe, p.plan!.moneda);
    final pasos = Tarjeta(
      key: const Key('pasos-codigo'),
      child: Column(
        children: [
          if (hayEntrar)
            PasoNumerado(
              numero: 1,
              titulo: 'Entra con tu banco',
              detalle: entro
                  ? 'Ya lo marcaste'
                  : entrar ?? 'Elige antes tu banco',
              hecho: entro,
              ahora: !entro,
            ),
          PasoNumerado(
            numero: hayEntrar ? 2 : 1,
            titulo: 'Transfiere $monto',
            detalle: transferir,
            // Ya dentro, la rebaja va en el «Monto» de abajo.
            masDetalle: entro ? null : p.plan!.rebaja,
            ahora: entro,
          ),
          if (salir != null)
            PasoNumerado(
              numero: hayEntrar ? 3 : 2,
              titulo: 'Sal',
              detalle: salir,
            ),
        ],
      ),
    );
    const llamada = Nota(
      texto: 'Tu PIN va solo en la llamada. Aquí nunca te lo pedimos.',
      icono: Icons.lock,
      tono: TonoNota.exito,
    );
    if (!entro) {
      return (
        [
          ..._notaVista(),
          if (_vistaHace == null) ...[
            const Nota(
              texto: 'Sin internet también puedes pagar. Solo hace falta cobertura.',
              icono: Icons.signal_cellular_alt,
            ),
            huecoPago,
          ],
          if (c.pideBanco) ...[
            Column(
              key: const Key('elegir-banco'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const TituloPago('¿De qué banco es tu tarjeta?'),
                Wrap(
                  spacing: Medidas.s,
                  runSpacing: Medidas.s,
                  children: [
                    for (final b in _bancos)
                      ChipOpcion(
                        key: Key('banco-${b.codigo}'),
                        texto: b.nombre,
                        seleccionado: b.codigo == banco?.codigo,
                        alPulsar: () => setState(() => _banco = b),
                      ),
                  ],
                ),
              ],
            ),
            huecoPago,
          ],
          pasos,
          huecoPago,
          ..._notaMarcador(),
          llamada,
          huecoPago,
          const Nota(
            texto: 'Si no te deja entrar, espera y marca otra vez. Eso no es haber pagado.',
            icono: Icons.info,
          ),
          if (_esperandoSms) _enlacePegar(),
          ..._ayuda(),
        ],
        [
          Boton(
            key: const Key('marcar'),
            texto: entrar == null ? 'Elige tu banco' : 'Marcar $entrar',
            icono: Icons.call,
            alPulsar: entrar == null ? null : () => _entrar(entrar, banco),
          ),
        ],
      );
    }
    return (
      [
        ..._notaCambioTarjeta(),
        ..._notaVista(),
        ..._notaMarcador(),
        const TituloPago('Lo que te va a pedir'),
        Tarjeta(
          key: const Key('copiar-codigo'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _datosParaCopiar(p, enLaApp: false),
          ),
        ),
        ..._enlaceTarjetas(p),
        huecoPago,
        pasos,
        if (hayEntrar)
          EnlaceAccion(
            key: const Key('no-entro'),
            texto: 'No entró: marcar otra vez',
            icono: Icons.refresh,
            alPulsar: () => setState(() => _entrarOtraVez = true),
          ),
        ..._notaEspera(),
        llamada,
        ..._ayuda(),
      ],
      [
        Boton(
          key: const Key('marcar'),
          texto: 'Marcar $transferir',
          icono: Icons.call,
          alPulsar: () => _transferir(transferir),
        ),
        if (_salio || _hechos.contains(PasoPago.codigoTransferir)) ...[
          const SizedBox(height: Medidas.s),
          _yaTermine(),
        ],
      ],
    );
  }

  _Partes _pregunta() {
    final fuera =
        ref.read(pagoGuardadoProvider).enCurso?.empezadaFuera ?? false;
    return (
      [
        MensajeCentrado(
          dibujo: const DibujoPropio(IconoPropio.volverAlPago),
          titulo: '¿Llegaste a pagar?',
          detalle:
              '${fuera ? 'Este pago ya estaba empezado. ' : ''}'
              'Dínoslo aunque todavía no te llegue el SMS.',
          tono: Tono.primario,
          claveTitulo: const Key('titulo-pago'),
        ),
        Boton(
          key: const Key('si-pague'),
          texto: 'Sí, pagué',
          icono: Icons.check,
          alPulsar: () => _enviar(null),
        ),
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('no-pague'),
          texto: _deAntes ? 'No' : 'Todavía no',
          icono: Icons.close,
          tipo: TipoBoton.tonal,
          alPulsar: _deAntes ? _noPague : _todaviaNo,
        ),
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('no-se'),
          texto: 'No sé',
          icono: Icons.help_outline,
          tipo: TipoBoton.tonal,
          alPulsar: _noSe,
        ),
        if (_esperandoSms) _enlacePegar(),
        huecoPago,
        const Nota(
          texto: '¿Se cortó, se apagó o dio error? Toca «No sé» y lo buscamos.',
          icono: Icons.info,
          tono: TonoNota.aviso,
        ),
        if (_trabajaria) ...[
          huecoPago,
          Nota(
            key: const Key('sigues-trabajando'),
            texto:
                'Con «Sí» o con «No sé» ${_trabaja ? 'sigues trabajando' : 'vuelves a trabajar'}.',
            icono: Icons.check_circle,
            tono: TonoNota.exito,
          ),
        ],
      ],
      const [],
    );
  }

  /// Lo que quedó sin salir, dentro de otra vista: qué pasa y cómo mandarlo ya.
  List<Widget> _todaviaNoSalio(FichaPago f) => [
    if (f.porMandar) ...[
      Nota(
        key: const Key('sin-mandar'),
        texto:
            'Tu aviso está guardado en tu teléfono. Se manda solo al volver internet.'
            '${!_trabaja && _trabajaria ? ' Al mandarse vuelves a trabajar.' : ''}',
        icono: Icons.cloud_off,
        tono: TonoNota.aviso,
      ),
      EnlaceAccion(
        key: const Key('mandar-ahora'),
        texto: 'Mandar ahora',
        icono: Icons.send,
        alPulsar: _mandarAhora,
      ),
      const SizedBox(height: Medidas.xs),
    ],
  ];

  /// Entró por código y no ha cerrado su sesión de Transfermóvil.
  List<Widget> _cerrarSesion(FichaPago? f) {
    final salir = CodigosPago.limpio(_codigos?.salir);
    return [
      if (salir != null &&
          (f?.pasos.contains(PasoPago.codigoTransferir) ?? false) &&
          !f!.pasos.contains(PasoPago.codigoSalir))
        EnlaceAccion(
          key: const Key('marcar-salir'),
          texto: 'Cerrar mi sesión: marcar $salir',
          icono: Icons.call_end,
          alPulsar: () => _salirDeTransfermovil(salir),
        ),
      ..._notaMarcador(),
    ];
  }

  _Partes _noSabe(FichaPago f) => (
    [
      const MensajeCentrado(
        icono: Icons.back_hand,
        titulo: 'No pagues otra vez todavía',
        detalle: 'Aunque se cortara o diera error, pudo salir. Vamos a mirarlo.',
        tono: Tono.primario,
        claveTitulo: Key('titulo-pago'),
      ),
      ..._todaviaNoSalio(f),
      const Nota(
        key: Key('donde-se-ve'),
        texto: 'En tus últimas operaciones se ve. Pides un SMS con las 10 últimas.',
        icono: Icons.search,
      ),
      huecoPago,
      if (_trabaja) ...[
        const Nota(
          key: Key('sigues-trabajando'),
          texto: 'Sigues trabajando mientras tanto.',
          icono: Icons.check_circle,
          tono: TonoNota.exito,
        ),
        huecoPago,
      ],
      ..._notaEspera(conPegar: false),
      EnlaceAccion(
        key: const Key('pegar-sms'),
        texto: 'Me llegó un SMS: pegarlo',
        icono: Icons.content_paste,
        alPulsar: () => _ir(VistaPago.numero),
      ),
      ..._cerrarSesion(f),
      ..._hablar(),
    ],
    [
      Boton(
        key: const Key('buscar-pago'),
        texto: 'Buscar mi pago',
        icono: Icons.search,
        alPulsar: () => _ir(VistaPago.buscar),
      ),
      const SizedBox(height: Medidas.s),
      Boton(
        key: const Key('ahora-no'),
        texto: 'No puedo ahora',
        icono: Icons.schedule,
        tipo: TipoBoton.tonal,
        alPulsar: _ahoraNo,
      ),
    ],
  );

  _Partes _luego(FichaPago f) {
    final trabaja = _trabaja;
    final cuando = cuandoTexto(f.recordar, _ahora);
    return (
      [
        EstadoPago(
          icono: Icons.check_circle,
          titulo: trabaja ? 'Sigue trabajando' : 'Está bien: búscalo luego',
          texto: f.porMandar
              ? 'Cuando salga tu aviso, nosotros también buscamos tu pago.'
              : 'Nosotros también buscamos tu pago.',
        ),
        huecoPago,
        ..._todaviaNoSalio(f),
        Tarjeta(
          key: const Key('pasos-luego'),
          child: Column(
            children: [
              if (cuando != null)
                PasoNumerado(
                  numero: 1,
                  titulo: _dejaAvisar
                      ? 'Te lo recordamos una vez'
                      : 'Te lo recordamos al abrir la app',
                  detalle: _dejaAvisar
                      ? cuando
                      : 'Tu teléfono no nos deja enseñarte avisos',
                ),
              PasoNumerado(
                numero: cuando == null ? 1 : 2,
                titulo: 'Cuando puedas, búscalo',
                detalle: 'Sale entre tus 10 últimas operaciones',
              ),
            ],
          ),
        ),
        huecoPago,
        const Nota(
          texto: 'No pagues otra vez hasta saberlo.',
          icono: Icons.back_hand,
          tono: TonoNota.aviso,
        ),
        EnlaceAccion(
          key: const Key('buscar-pago'),
          texto: 'Buscar mi pago ahora',
          icono: Icons.search,
          alPulsar: () => _ir(VistaPago.buscar),
        ),
        EnlaceAccion(
          key: const Key('pegar-sms'),
          texto: 'Pegar mi SMS',
          icono: Icons.content_paste,
          alPulsar: () => _ir(VistaPago.numero),
        ),
        ..._cerrarSesion(f),
        ..._hablar(),
      ],
      [_seguirOMirar(trabaja: trabaja)],
    );
  }

  /// Quien trabaja, a lo suyo; quien no, a ver si ya puede.
  Widget _seguirOMirar({required bool trabaja}) => trabaja
      ? _verSolicitudes()
      : Boton(
          key: const Key('comprobar-pago'),
          texto: 'Mirar cómo va',
          icono: Icons.refresh,
          cargando: _cargando,
          alPulsar: _cargar,
        );

  _Partes _ponerNumero(PagoGuardado guardado) {
    final rechazado = _loUltimo?.rechazado ?? false;
    final avisado = guardado.enRevision || (_loUltimo?.enRevision ?? false);
    final suyo = avisado || rechazado ? _suNumero : null;
    final vacio = _escrito.trim().isEmpty;
    final deOtro = guardado.enCurso?.desdeOtro ?? false;
    return (
      [
        if (suyo != null) ...[
          Nota(
            key: const Key('numero-dado'),
            texto: 'Nos diste $suyo. Compáralo con tu SMS: se confunden el 0, la O y la Q.',
            icono: Icons.receipt_long,
            tono: TonoNota.aviso,
          ),
          huecoPago,
        ],
        TituloPago(
          deOtro ? 'Pega el SMS de quien pagó' : 'Pega el SMS de Transfermóvil',
        ),
        Tarjeta(
          key: const Key('pasos-pegar'),
          child: Column(
            children: [
              PasoNumerado(
                numero: 1,
                titulo: deOtro ? 'Pídele su SMS' : 'Abre tus mensajes',
                detalle: deOtro
                    ? 'El de PAGOxMOVIL. Que te lo reenvíe o te diga el número'
                    : 'Busca el de PAGOxMOVIL',
              ),
              const PasoNumerado(
                numero: 2,
                titulo: 'Deja el dedo sobre el mensaje',
                detalle: 'Y toca «Copiar»',
              ),
              const PasoNumerado(
                numero: 3,
                titulo: 'Vuelve aquí',
                detalle: 'Y toca «Pegar mi SMS»',
              ),
            ],
          ),
        ),
        huecoPago,
        if (_errorNumero case final error?) ...[
          Nota(
            key: const Key('error-numero'),
            texto: error,
            icono: Icons.error,
            tono: TonoNota.error,
          ),
          huecoPago,
        ],
        if (_notaNumero case final nota?) ...[
          Semantics(
            liveRegion: true,
            child: Nota(
              key: const Key('nota-numero'),
              texto: nota,
              icono: Icons.check_circle,
              tono: TonoNota.exito,
            ),
          ),
          huecoPago,
        ],
        Campo(
          claveCampo: const Key('numero-transaccion'),
          etiqueta: 'O escribe el número de transacción',
          controlador: _numero,
          lineas: 3,
          conFoco: _escribirYa,
          mayusculas: TextCapitalization.characters,
          alCambiar: _alEscribir,
        ),
        const SizedBox(height: Medidas.xs),
        Nota(
          texto:
              'Está al final ${deOtro ? 'del' : 'de tu'} SMS: letras y números, sin espacios.',
          icono: Icons.info,
        ),
        huecoPago,
        Nota(
          texto: '${deOtro ? 'El' : 'Tu'} saldo no se guarda ni se manda.',
          icono: Icons.lock,
        ),
        // Quien pagó desde otro teléfono no tiene aquí sus operaciones.
        if (!rechazado && suyo == null && !(avisado && deOtro))
          EnlaceAccion(
            key: const Key('no-lo-tengo'),
            texto: avisado
                ? 'No me ha llegado: buscar mi pago'
                : 'No lo tengo: avisar que ya está pagado',
            icono: avisado ? Icons.search : Icons.arrow_forward,
            alPulsar: avisado
                ? () => _ir(VistaPago.buscar)
                : () => _enviar(null),
          ),
        ..._ayuda(),
      ],
      [
        if (vacio)
          Boton(
            key: const Key('pegar-sms'),
            texto: 'Pegar mi SMS',
            icono: Icons.content_paste,
            alPulsar: _pegar,
          )
        else
          Boton(
            key: const Key('revisar-numero'),
            texto: 'Revisar mi pago',
            icono: Icons.arrow_forward,
            alPulsar: _revisarEscrito,
          ),
      ],
    );
  }

  _Partes _buscar() {
    final codigo = CodigosPago.limpio(_codigos?.operaciones);
    final leeSms = ref.read(esperaSmsProvider).nota != NotaSms.noPuede;
    return (
      [
        const TituloPago(
          'Buscar en mis últimas operaciones',
          key: Key('titulo-buscar'),
        ),
        Tarjeta(
          key: const Key('pasos-buscar'),
          child: Column(
            children: [
              PasoNumerado(
                numero: 1,
                titulo: codigo == null
                    ? 'Abre Transfermóvil'
                    : 'Toca «Marcar» y llama',
                detalle: codigo == null
                    ? 'Mira tus últimas operaciones'
                    : '$codigo. No gasta datos',
                hecho: _pidioLista,
                ahora: !_pidioLista,
              ),
              PasoNumerado(
                numero: 2,
                titulo: 'Espera otro SMS',
                detalle: 'Trae tus 10 últimas operaciones',
                ahora: _pidioLista,
              ),
              PasoNumerado(
                numero: 3,
                titulo: leeSms ? 'Toca «Permitir»' : 'Cópialo y pégalo aquí',
                detalle: 'La app busca tu pago en la lista',
              ),
            ],
          ),
        ),
        huecoPago,
        if (_pidioLista) ...[
          const Nota(
            key: Key('lista-pedida'),
            texto: '¿No contestó o no llega el SMS? No es culpa tuya ni dice nada de tu pago. Marca otra vez en un rato.',
            icono: Icons.hourglass_top,
            tono: TonoNota.aviso,
          ),
          // Solo si ya dijo si pagó: si no, primero se le pregunta.
          if (_loUltimo?.confirmacion != null &&
              ref.read(pagoGuardadoProvider).enCurso?.respuesta != null)
            EnlaceAccion(
              key: const Key('buscar-luego'),
              texto: 'Probar más tarde: recordármelo',
              icono: Icons.schedule,
              alPulsar: _ahoraNo,
            )
          else
            huecoPago,
        ],
        ..._notaMarcador(),
        const Nota(
          texto: 'Solo usamos la línea de tu pago. Las demás no se guardan ni salen de tu teléfono.',
          icono: Icons.lock,
          tono: TonoNota.exito,
        ),
        huecoPago,
        const Nota(
          texto: 'Hazlo pronto: si haces 10 operaciones más, ya no sale.',
          icono: Icons.schedule,
        ),
        if (codigo != null && _hayTransfermovil)
          EnlaceAccion(
            key: const Key('lista-en-app'),
            texto: 'Mirarlas en Transfermóvil',
            icono: Icons.open_in_new,
            alPulsar: _listaEnTransfermovil,
          ),
        EnlaceAccion(
          key: const Key('pegar-sms'),
          texto: 'Ya me llegó el SMS: pegarlo',
          icono: Icons.content_paste,
          alPulsar: () => _ir(VistaPago.numero),
        ),
        ..._ayuda(),
      ],
      [
        if (codigo != null)
          Boton(
            key: const Key('marcar'),
            texto: 'Marcar $codigo',
            icono: Icons.call,
            alPulsar: () => _pedirLista(codigo),
          )
        else if (_hayTransfermovil)
          Boton(
            key: const Key('abrir-transfermovil'),
            texto: 'Abrir Transfermóvil',
            icono: Icons.open_in_new,
            alPulsar: _listaEnTransfermovil,
          ),
      ],
    );
  }

  _Partes _pendiente(FichaPago f) {
    final trabaja = _trabaja;
    final importe = _suImporte;
    return (
      [
        const EstadoPago(
          icono: Icons.save,
          titulo: 'Guardado en tu teléfono',
          texto: 'Se manda solo cuando vuelva internet. Puedes apagarlo.',
        ),
        huecoPago,
        DatosDelPago([
          DatoPago(
            'Dijiste',
            f.respuesta == RespuestaPago.noSe ? 'No sé si pagué' : 'Ya pagué',
          ),
          if (importe != null) DatoPago('Importe', importe),
          if (f.numero.isNotEmpty) DatoPago('Número', f.numero),
          if (f.contestadaEn case final cuando?)
            DatoPago(
              'Guardado',
              '${fechaPasadaTexto(cuando, _ahora)}, '
                  '${horaTexto(cuando, de24: MediaQuery.alwaysUse24HourFormatOf(context))}',
            ),
        ]),
        huecoPago,
        if (_errorEnvio case final error?) ...[
          Nota(
            key: const Key('error-envio'),
            texto: error,
            icono: Icons.error,
            tono: TonoNota.error,
          ),
          huecoPago,
        ],
        Nota(
          texto:
              'Abre la app cuando tengas datos y sale antes.'
              '${!trabaja && _trabajaria ? ' Vuelves a trabajar al mandarse.' : ''}',
          icono: Icons.info,
        ),
        huecoPago,
        const Nota(
          texto: 'No pagues otra vez.',
          icono: Icons.back_hand,
          tono: TonoNota.aviso,
        ),
        if (trabaja)
          EnlaceAccion(
            key: const Key('mandar-ahora'),
            texto: 'Mandar ahora',
            icono: Icons.send,
            alPulsar: _mandarAhora,
          ),
        if (f.numero.isEmpty)
          EnlaceAccion(
            key: const Key('pegar-sms'),
            texto: 'Pegar mi SMS',
            icono: Icons.content_paste,
            alPulsar: () => _ir(VistaPago.numero),
          ),
        ..._hablar(),
      ],
      [
        if (trabaja)
          _verSolicitudes()
        else
          Boton(
            key: const Key('mandar-ahora'),
            texto: 'Mandar ahora',
            icono: Icons.send,
            alPulsar: _mandarAhora,
          ),
      ],
    );
  }

  _Partes _sinGuardar(FichaPago f) => (
    [
      const EstadoPago(
        icono: Icons.sd_card_alert,
        titulo: 'No se pudo guardar',
        texto: 'Tu teléfono está lleno. Tu dinero no se pierde.',
        tono: TonoNota.error,
      ),
      huecoPago,
      Tarjeta(
        child: Column(
          children: [
            if (f.numero.isNotEmpty)
              PasoNumerado(
                numero: 1,
                titulo: 'Apunta este número',
                detalle: f.numero,
                claveCopiar: const Key('copiar-numero'),
                copiar: () =>
                    Clipboard.setData(ClipboardData(text: f.numero)),
              )
            else
              const PasoNumerado(
                numero: 1,
                titulo: 'No borres el SMS de tu pago',
                detalle: 'Con él lo encontramos',
              ),
            const PasoNumerado(
              numero: 2,
              titulo: 'Borra algo del teléfono',
              detalle: 'Fotos o vídeos que no uses',
            ),
            const PasoNumerado(
              numero: 3,
              titulo: 'Vuelve y guarda otra vez',
              detalle: 'Si hay internet, también se manda',
            ),
          ],
        ),
      ),
      ..._ayuda(),
    ],
    [
      Boton(
        key: const Key('guardar-otra-vez'),
        texto: 'Guardar otra vez',
        icono: Icons.save,
        alPulsar: _mandarAhora,
      ),
    ],
  );

  _Partes _negado(FichaPago f) {
    // Con el número incompleto, mandarlo igual no sirve.
    final corregir = f.numero.isNotEmpty && f.negado == '22023';
    Widget otra({required bool primero}) => Boton(
      key: const Key('mandar-otra-vez'),
      texto: 'Mandar otra vez',
      icono: Icons.send,
      tipo: primero ? TipoBoton.primario : TipoBoton.tonal,
      alPulsar: () => f.respuesta == RespuestaPago.noSe
          ? _noSe()
          : _enviar(
              f.numero.isEmpty ? null : f.numero,
              origen: f.origen,
            ),
    );
    return (
      [
        EstadoPago(
          icono: Icons.info,
          titulo: 'Tu aviso no salió todavía',
          texto:
              textoNegado(f.negado) ??
              _errorEnvio ??
              'Está guardado en tu teléfono. Mira el número y mándalo otra vez, o escríbenos.',
          tono: TonoNota.aviso,
        ),
        huecoPago,
        if (f.numero.isNotEmpty) ...[
          DatosDelPago([DatoPago('Número', f.numero)]),
          huecoPago,
        ],
        const Nota(
          texto: 'Eso no quiere decir que no pagaras. No pagues otra vez.',
          icono: Icons.back_hand,
        ),
        if (!corregir)
          EnlaceAccion(
            key: const Key('corregir-numero'),
            texto: f.numero.isEmpty ? 'Poner el número' : 'Corregir el número',
            icono: Icons.edit,
            alPulsar: () => _ir(VistaPago.numero),
          ),
        ..._hablar(),
      ],
      [
        if (corregir) ...[
          Boton(
            key: const Key('corregir-numero'),
            texto: 'Corregir el número',
            icono: Icons.edit,
            alPulsar: () => _ir(VistaPago.numero),
          ),
        ] else
          otra(primero: true),
      ],
    );
  }

  _Partes _esperando(PagoGuardado guardado) {
    final f = guardado.enCurso;
    final trabaja = _trabaja;
    final paso =
        guardado.espera?.paso ?? _suAviso?.paso ?? PasoEspera.esperando;
    final numero = _suNumero;
    final encontrado = paso == PasoEspera.encontrado;
    // Solo con el servidor de antes: con el de ahora sale PA5.
    final noSabe = f?.respuesta == RespuestaPago.noSe && numero == null;
    final importe = _suImporte;
    final sigue = trabaja ? ' Sigue trabajando.' : '';
    final noCuadra = _noCuadra;
    final (icono, titulo, texto) = switch (paso) {
      _ when noCuadra != null => (
        Icons.person_search,
        'Lo estamos mirando contigo',
        '$noCuadra$sigue',
      ),
      PasoEspera.encontrado => (
        Icons.payments,
        'Tu pago llegó',
        'Falta confirmarlo. No tienes que hacer nada.$sigue',
      ),
      PasoEspera.aMano => (
        Icons.person_search,
        trabaja ? 'Sigue trabajando' : 'Estamos mirando tu pago',
        'Una persona está mirando tu pago. Te avisamos aquí.',
      ),
      _ when numero != null => (
        Icons.check_circle,
        'Tu pago está apuntado',
        'No tienes que hacer nada más.$sigue',
      ),
      _ when noSabe => (
        Icons.search,
        'No pagues otra vez todavía',
        'Te ayudamos a saber si se pagó.$sigue',
      ),
      _ => (
        Icons.check_circle,
        trabaja ? 'Puedes seguir trabajando' : 'Ya tenemos tu aviso',
        '${trabaja ? 'Ya tenemos tu aviso. ' : ''}Ahora falta ver tu pago.',
      ),
    };
    final faltaNumero = numero == null && !encontrado;
    final deOtro = f?.desdeOtro ?? false;
    return (
      [
        EstadoPago(
          icono: icono,
          titulo: titulo,
          texto: texto,
          tono: noSabe || noCuadra != null ? TonoNota.aviso : TonoNota.exito,
        ),
        huecoPago,
        if (faltaNumero) ...[
          TituloPago(
            deOtro
                ? '¿Ya tienes el SMS de quien pagó?'
                : _tarda
                ? '¿Todavía no llega el SMS?'
                : '¿Ya te llegó el SMS?',
          ),
          ListaFilas(
            filas: [
              FilaAccion(
                key: const Key('pegar-sms'),
                icono: Icons.content_paste,
                tono: _tarda && !deOtro ? Tono.neutro : Tono.primario,
                titulo: deOtro ? 'Sí: pegar el SMS' : 'Sí: pegar mi SMS',
                detalle: deOtro
                    ? 'O escribir el número que te diga'
                    : 'Lo copias de tus mensajes',
                alPulsar: () => _ir(VistaPago.numero),
              ),
              if (!deOtro)
                FilaAccion(
                  key: const Key('buscar-pago'),
                  icono: Icons.search,
                  tono: _tarda ? Tono.primario : Tono.neutro,
                  titulo: 'No: buscar en mis últimas operaciones',
                  detalle: 'Pides un SMS con las 10 últimas',
                  alPulsar: () => _ir(VistaPago.buscar),
                ),
            ],
          ),
          huecoPago,
          if (_loUltimo?.confirmacion == 'obligatoria') ...[
            const Nota(
              key: Key('sms-obligatorio'),
              texto: 'Necesitamos ese SMS o su número para confirmar tu pago.',
              icono: Icons.sms,
            ),
            huecoPago,
          ],
          if (!deOtro) ..._notaEspera(conPegar: false),
          if (ref.read(esperaSmsProvider).fase != FaseSms.esperando)
            const Nota(
              texto: 'El SMS puede tardar más de 30 minutos. No pagues otra vez.',
              icono: Icons.schedule,
              tono: TonoNota.aviso,
            ),
        ] else ...[
          DatosDelPago([
            if (importe != null) DatoPago('Importe', importe),
            if (numero != null) DatoPago('Número', numero),
            const DatoPago('Falta', 'confirmarlo'),
          ]),
          huecoPago,
          const Nota(
            texto: 'Puede tardar horas. No pagues otra vez.',
            icono: Icons.schedule,
            tono: TonoNota.aviso,
          ),
          if (!encontrado)
            EnlaceAccion(
              key: const Key('corregir-numero'),
              texto: 'Corregir el número',
              icono: Icons.edit,
              alPulsar: () => _ir(VistaPago.numero),
            ),
        ],
        ..._cerrarSesion(f),
        ..._notaFallo(),
        if (trabaja)
          EnlaceAccion(
            key: const Key('comprobar-pago'),
            texto: _cargando ? 'Mirando…' : 'Mirar cómo va',
            icono: Icons.refresh,
            alPulsar: _cargando ? null : _cargar,
          ),
        ..._hablar(),
        ..._historial(),
      ],
      [_seguirOMirar(trabaja: trabaja)],
    );
  }

  /// No se pudo preguntar, y lo que se ve es de antes.
  List<Widget> _notaFallo() => [
    if (_fallo case final fallo?)
      Nota(
        key: const Key('pago-sin-cargar'),
        texto: '$fallo Esto es lo último que vimos.',
        icono: Icons.cloud_off,
      ),
  ];

  _Partes _rechazado(MiPago p) {
    final motivo = (_suAviso?.motivo ?? p.motivo)?.trim() ?? '';
    final numero = _suNumero;
    return (
      [
        EstadoPago(
          icono: Icons.error,
          titulo: 'No pudimos confirmarlo',
          texto: motivo.isEmpty
              ? 'Mira el número en tu SMS y mándalo de nuevo.'
              : 'Motivo: $motivo${motivo.endsWith('.') ? '' : '.'}',
          tono: TonoNota.error,
        ),
        huecoPago,
        if (numero != null) ...[
          DatosDelPago([DatoPago('Número', numero)]),
          huecoPago,
        ],
        const Nota(
          texto: 'Si crees que es un error, escríbenos. No borres tu SMS ni pagues otra vez sin hablar con nosotros.',
          icono: Icons.info,
          tono: TonoNota.aviso,
        ),
        ..._hablar(),
        if (p.sePuedePagar)
          EnlaceAccion(
            key: const Key('pagar-tras-rechazo'),
            texto: 'Todavía no he pagado: pagar',
            icono: Icons.payments,
            alPulsar: () => _ir(VistaPago.prepara),
          ),
        ..._notaFallo(),
        ..._historial(),
      ],
      [
        Boton(
          key: const Key('pegar-sms'),
          texto: 'Pegar otro SMS',
          icono: Icons.content_paste,
          alPulsar: () => _ir(VistaPago.numero),
        ),
      ],
    );
  }

  _Partes _confirmadoYa() => (
    [
      EstadoPago(
        icono: Icons.verified,
        titulo: 'Pago confirmado',
        texto: [
          if (_hasta case final hasta?)
            'Tu plan llega hasta el ${_fecha(hasta)}.'
          else if (_enOtro)
            'Gracias.'
          else
            'Gracias. Ya puedes trabajar.',
          if (_enOtro) 'Para trabajar, usa tu otro teléfono.',
        ].join(' '),
      ),
      ..._historial(),
    ],
    [
      if (_enOtro)
        _verSolicitudes()
      else
        Boton(
          key: const Key('ver-solicitudes'),
          texto: 'Ver solicitudes',
          icono: Icons.notifications,
          alPulsar: () => ref.read(volverAlInicioProvider.notifier).ir(context),
        ),
    ],
  );

  _Partes _noToca(MiPago p) {
    final plan = p.plan;
    return (
      [
        EstadoPago(
          icono: Icons.check_circle,
          titulo: 'Todavía no te toca pagar',
          texto: [
            _plazo(p),
            if (plan != null)
              'Tu plan: ${dinero(plan.importe, plan.moneda)} por ${plan.dias} días.',
            ?plan?.rebaja,
          ].join(' ').trim(),
        ),
        huecoPago,
        if (plan != null && _pago != null && !_enOtro)
          Boton(
            key: const Key('pagar-antes'),
            texto: 'Pagar antes de tiempo',
            icono: Icons.payments,
            tipo: TipoBoton.tonal,
            cargando: _cargando,
            alPulsar: () {
              _adelantado = true;
              unawaited(_cargar());
            },
          ),
        ..._notaFallo(),
        ..._historial(),
      ],
      const [],
    );
  }

  _Partes _sinCobro(MiPago p) => (
    [
      EstadoPago(
        icono: Icons.info,
        titulo: p.plan == null
            ? 'Todavía no hay un precio puesto'
            : 'Aún no hay tarjeta donde pagar',
        texto: 'Falta algo de nuestra parte, no tuya. Escríbenos. ${_plazo(p)}'
            .trim(),
        tono: TonoNota.aviso,
      ),
      ..._hablar(),
      _enlacePagado('Ya está pagado'),
      ..._historial(),
    ],
    [
      Boton(
        key: const Key('reintentar-pago'),
        texto: 'Mirar otra vez',
        icono: Icons.refresh,
        cargando: _cargando,
        alPulsar: _cargar,
      ),
    ],
  );

  _Partes _sinInternet() {
    final vence = ref.read(licenciaProvider).value?.pagarAntes ?? _visto?.para;
    return (
      [
        const EstadoPago(
          icono: Icons.cloud_off,
          titulo: 'Conéctate una vez',
          texto: 'Hace falta internet para ver a qué tarjeta se paga. Después podrás pagar sin internet.',
          tono: TonoNota.aviso,
        ),
        huecoPago,
        if (_fallo case final fallo?)
          Nota(
            key: const Key('pago-sin-cargar'),
            texto: '$fallo',
            icono: Icons.info,
          ),
        if (vence != null && _ahora.isBefore(vence) && _trabaja) ...[
          huecoPago,
          Nota(
            texto: 'Puedes pagar hasta el ${_fecha(vence)}. Sigue trabajando.',
            icono: Icons.check_circle,
            tono: TonoNota.exito,
          ),
        ],
        _enlacePagado('Ya está pagado'),
        ..._ayuda(),
      ],
      [
        Boton(
          key: const Key('reintentar-pago'),
          texto: 'Ver la tarjeta',
          icono: Icons.refresh,
          cargando: _cargando,
          alPulsar: _cargar,
        ),
      ],
    );
  }
}
