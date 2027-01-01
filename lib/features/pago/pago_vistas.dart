part of 'pagar_pantalla.dart';

/// Lo que se ve en cada [VistaPago].
mixin _Vistas on _Guiado {
  static String _enGrupos(String tarjeta) =>
      tarjeta.replaceAllMapped(RegExp('.{4}'), (m) => '${m[0]} ').trimRight();

  /// Hasta cuándo tiene, en una frase.
  String _plazo(MiPago p) {
    final vence = p.vence;
    final para = p.para;
    if (vence == null) return '';
    if (!_ahora.isBefore(para ?? vence)) {
      return _trabajaria
          ? 'Tu cuenta está en pausa. Al avisar te decimos si ya puedes trabajar.'
          : 'Tu cuenta está en pausa: al confirmarse el pago vuelves a trabajar.';
    }
    if (!_ahora.isBefore(vence) && para != null) {
      return 'Venció el ${_fecha(vence)}. Paga antes del ${_fecha(para)}.';
    }
    return 'Tienes hasta el ${_fecha(vence)}.';
  }

  Widget _verSolicitudes([TipoBoton tipo = TipoBoton.primario]) => Boton(
    key: const Key('ver-solicitudes'),
    tipo: tipo,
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
      ..._notaWhatsapp(),
    ],
  ];

  /// «Pedir ayuda» como botón principal, con el mensaje ya escrito. null: no hay con quién hablar.
  Widget? _botonAyuda() {
    final p = _loUltimo;
    final numero = p?.whatsapp;
    final conContactos = p?.contactos.isNotEmpty ?? false;
    if (!conContactos && numero == null) return null;
    return Boton(
      key: const Key('pedir-ayuda'),
      texto: 'Pedir ayuda',
      icono: Icons.support_agent,
      alPulsar: conContactos
          ? () => AyudaPagoPantalla.abrir(context)
          : () => _whatsapp(numero!),
    );
  }

  /// Lo que pasó al abrir WhatsApp.
  List<Widget> _notaWhatsapp() => [
    if (_dichoWhatsapp case final dicho?)
      Semantics(
        liveRegion: true,
        child: Nota(
          key: const Key('dicho-whatsapp'),
          texto: dicho,
          icono: Icons.info,
        ),
      ),
  ];

  /// La tarjeta es la guardada: desde cuándo, y que puede haber cambiado. Va en todo sitio donde se enseña.
  List<Widget> _notaVista({bool conBoton = true}) => [
    if (_vistaHace case final hace?) ...[
      Nota(
        key: const Key('tarjeta-vista'),
        texto:
            '${switch (_fallo) {
              Fallo.red || null => 'Sin internet.',
              Fallo.fecha => 'Mira la fecha y la hora de tu teléfono.',
              Fallo.espera || Fallo.servidor => 'No pudimos comprobar la tarjeta.',
            }} '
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
                  '${h.parte ? ', una parte de tu plan' : ''}'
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
    if (_cambioImporte) ...[
      const Nota(
        key: Key('importe-cambio'),
        texto: 'El importe cambió. Si todavía no has pagado, usa este. ¿Ya pagaste el de antes? No pagues otra vez.',
        icono: Icons.payments,
        tono: TonoNota.aviso,
      ),
      EnlaceAccion(
        key: const Key('pague-el-de-antes'),
        texto: 'Ya pagué el de antes',
        icono: Icons.check_circle,
        alPulsar: _preguntar,
      ),
      huecoPago,
    ],
  ];

  _Partes _pregunta() {
    final fuera =
        ref.read(pagoGuardadoProvider).enCurso?.empezadaFuera ?? false;
    final porCodigo = _porCodigo;
    return (
      [
        if (porCodigo && _codigos?.entrar != null) const TramosCodigo(1),
        MensajeCentrado(
          dibujo: const DibujoPropio(IconoPropio.volverAlPago),
          titulo: '¿Ya pagaste?',
          detalle:
              '${fuera ? 'Este pago ya estaba empezado. ' : ''}'
              'Dínoslo aunque no te haya llegado el SMS.',
          tono: Tono.primario,
          claveTitulo: const Key('titulo-pago'),
        ),
        const Nota(
          texto: 'Si no estás seguro, no pagues otra vez.',
          icono: Icons.back_hand,
          tono: TonoNota.aviso,
        ),
        // Quien ya trabaja no gana nada con saberlo.
        if (_trabajaria && !_trabaja) ...[
          huecoPago,
          const Nota(
            key: Key('sigues-trabajando'),
            texto: 'Al contestar te decimos si ya puedes trabajar.',
            icono: Icons.info,
          ),
        ],
        huecoPago,
        EnlaceAccion(
          key: const Key('todavia-no'),
          texto: porCodigo
              ? 'Todavía no: volver al paso 2'
              : 'Todavía no: volver a mi paso',
          icono: Icons.arrow_back,
          alPulsar: _todaviaNo,
        ),
        EnlaceAccion(
          key: const Key('no-pague'),
          texto: 'No pagué: cerrar este pago',
          icono: Icons.close,
          alPulsar: _noPague,
        ),
        if (_esperandoSms) _enlacePegar(),
      ],
      [
        Boton(
          key: const Key('si-pague'),
          texto: 'Sí, ya pagué',
          icono: Icons.check,
          alPulsar: () => _enviar(null),
        ),
        const SizedBox(height: Medidas.s),
        Boton(
          key: const Key('no-se'),
          texto: 'No sé, o dio error',
          icono: Icons.help,
          tipo: TipoBoton.tonal,
          alPulsar: _noSe,
        ),
      ],
    );
  }

  _Partes _pagoCerrado() => (
    [
      const EstadoPago(
        icono: Icons.check_circle,
        titulo: 'Pago cerrado',
        texto: 'No te lo recordamos más. Cuando quieras pagar, entra otra vez.',
        centrado: true,
      ),
      ..._notaMarcador(),
      ..._ayuda(),
    ],
    _pieRegistrado(_verSolicitudes),
  );

  /// Lo que quedó sin salir, dentro de otra vista: qué pasa y cómo mandarlo ya.
  List<Widget> _todaviaNoSalio(FichaPago f) => [
    if (f.porMandar) ...[
      Nota(
        key: const Key('sin-mandar'),
        texto:
            'Tu aviso está guardado en tu teléfono. Se manda solo al volver internet.'
            '${!_trabaja && _trabajaria ? ' Al mandarse te decimos si ya puedes trabajar.' : ''}',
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

  /// Pagó por código y no pudo salir solo de su banco.
  List<Widget> _cerrarSesion() => [
    if (_porSalir && !_saliendo)
      EnlaceAccion(
        key: const Key('marcar-salir'),
        texto: 'Salir de mi banco',
        icono: Icons.logout,
        alPulsar: _marcarSalir,
      ),
    ..._notaMarcador(),
  ];

  void _marcarSalir() => unawaited(
    _salirDeTransfermovil(CodigosPago.limpio(_codigos?.salir)!),
  );

  /// Ya registrado, por código: primero salir del banco y después lo demás.
  List<Widget> _pieRegistrado(Widget Function(TipoBoton tipo) seguir) => [
    if (_porSalir) ...[
      Boton(
        key: const Key('marcar-salir'),
        texto: _saliendo ? 'Saliendo de tu banco…' : 'Salir de mi banco',
        icono: Icons.logout,
        cargando: _saliendo,
        alPulsar: _marcarSalir,
      ),
      const SizedBox(height: Medidas.s),
      seguir(TipoBoton.tonal),
    ] else
      seguir(TipoBoton.primario),
  ];

  /// Los tres tramos, mientras haya algo que hacer con el último.
  List<Widget> _tramosAlFinal() => [
    if (_porSalir && _codigos?.entrar != null) const TramosCodigo(2),
  ];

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
        ..._cerrarSesion(),
        ..._hablar(),
      ],
      [_seguirOMirar(TipoBoton.primario)],
    );
  }

  /// Quien trabaja, a lo suyo; quien no, a ver si ya puede.
  Widget _seguirOMirar(TipoBoton tipo) => _trabaja
      ? _verSolicitudes(tipo)
      : Boton(
          key: const Key('comprobar-pago'),
          tipo: tipo,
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
    final escribe =
        _escribirYa || !vacio || suyo != null || _errorNumero != null;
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
        MensajeCentrado(
          key: const Key('pasos-pegar'),
          icono: Icons.sms,
          titulo: deOtro
              ? '¿Tienes el SMS de quien pagó?'
              : '¿Tienes el SMS del pago?',
          detalle: 'Es de PAGOxMOVIL. Cópialo, vuelve aquí y toca «Pegar mi SMS».',
          tono: Tono.primario,
          claveTitulo: const Key('titulo-numero'),
        ),
        if (!avisado || deOtro) ...[
          Nota(
            texto: deOtro
                ? 'Le llegó a su teléfono. Pide que te lo reenvíe y pégalo aquí.'
                : '¿Pagó otra persona? Pide que te reenvíe su SMS y pégalo igual.',
            icono: Icons.group_add,
          ),
          huecoPago,
        ],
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
        if (escribe) ...[
          Campo(
            claveCampo: const Key('numero-transaccion'),
            etiqueta: 'El número de transacción',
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
        ] else
          EnlaceAccion(
            key: const Key('escribir-numero'),
            texto: 'Prefiero escribir el número',
            icono: Icons.dialpad,
            alPulsar: () => _ir(VistaPago.numero, escribir: true),
          ),
        Nota(
          texto: '${deOtro ? 'El' : 'Tu'} saldo no se guarda ni se manda.',
          icono: Icons.lock,
        ),
        // Avisar basta: sin el SMS también se busca.
        if (!rechazado && !avisado)
          EnlaceAccion(
            key: const Key('no-lo-tengo'),
            texto: 'No lo tengo: avisar que ya está pagado',
            icono: Icons.check,
            alPulsar: _preguntar,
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
        // Quien pagó desde otro teléfono no tiene aquí sus operaciones.
        if (vacio && !rechazado && suyo == null && !deOtro) ...[
          const SizedBox(height: Medidas.s),
          Boton(
            key: const Key('buscar-pago'),
            texto: 'No lo tengo: buscar mi pago',
            icono: Icons.search,
            tipo: TipoBoton.tonal,
            alPulsar: () => _ir(VistaPago.buscar),
          ),
        ],
      ],
    );
  }

  /// Sus últimas operaciones, en Transfermóvil o por código. También es lo que ve quien dijo «No sé».
  _Partes _buscar(FichaPago? f) {
    final porCodigo = _buscaPorCodigo;
    final operaciones = CodigosPago.limpio(_codigos?.operaciones);
    final banco = _suBanco;
    final nombre = banco?.nombre ?? 'tu banco';
    final entrar = porCodigo
        ? _codigos?.entrarCon(_paraEntrar(banco))
        : null;
    final dentro = entrar == null || _entroABuscar || _dentroAhora;
    final leeSms = ref.read(esperaSmsProvider).nota != NotaSms.noPuede;
    final pasos = [
      if (!porCodigo) ...[
        (
          DibujoPaso.menu,
          banco?.pasos.where((p) => p.tipo == TipoPaso.ir).firstOrNull?.titulo ??
              'Menú → Bancos → tu banco',
          'Y autentícate',
        ),
        (
          DibujoPaso.lista,
          'Pide tus últimas operaciones',
          'Están en Operaciones',
        ),
      ] else ...[
        if (entrar != null)
          (DibujoPaso.llamar, 'Entra en $nombre', 'Sale $entrar. Toca llamar'),
        (
          DibujoPaso.llamar,
          'Pide tus últimas operaciones',
          'Sale $operaciones. Toca llamar',
        ),
      ],
      (
        DibujoPaso.sms,
        leeSms ? 'Llega un SMS: toca «Permitir»' : 'Llega un SMS: pégalo aquí',
        'La app busca tu pago ahí',
      ),
    ];
    final dijo = f?.respuesta != null && _loUltimo?.confirmacion != null;
    return (
      [
        Nota(
          key: const Key('titulo-buscar'),
          texto:
              'No pagues otra vez todavía.${_trabaja ? ' Puedes seguir trabajando.' : ''}',
          icono: Icons.back_hand,
          tono: TonoNota.aviso,
        ),
        huecoPago,
        if (f != null) ..._todaviaNoSalio(f),
        Column(
          key: const Key('pasos-buscar'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, (dibujo, titulo, detalle)) in pasos.indexed)
              PasoConDibujo(
                dibujo: dibujo,
                numero: i + 1,
                titulo: titulo,
                detalle: detalle,
              ),
          ],
        ),
        if (_entroABuscar && entrar != null)
          EnlaceAccion(
            key: const Key('no-entro'),
            texto: 'No entré: marcar otra vez',
            icono: Icons.replay,
            alPulsar: () => _entrarABuscar(entrar),
          ),
        huecoPago,
        if (_pidioLista) ...[
          const Nota(
            key: Key('lista-pedida'),
            texto: '¿No llega el SMS? No dice nada de tu pago. Pídelo otra vez en un rato.',
            icono: Icons.hourglass_top,
            tono: TonoNota.aviso,
          ),
          huecoPago,
        ],
        ..._notaMarcador(),
        const Nota(
          texto: 'Solo consulta: no mueve dinero.',
          icono: Icons.visibility,
        ),
        huecoPago,
        const Nota(
          texto: 'Salen las 10 últimas. Solo usamos la línea de tu pago: las demás no se guardan.',
          icono: Icons.lock,
        ),
        huecoPago,
        ..._notaEspera(conPegar: false),
        EnlaceAccion(
          key: const Key('pegar-sms'),
          texto: 'Ya me llegó el SMS: pegarlo',
          icono: Icons.content_paste,
          alPulsar: () => _ir(VistaPago.numero),
        ),
        if (operaciones != null && _hayTransfermovil)
          EnlaceAccion(
            key: const Key('buscar-otra-forma'),
            texto: 'Buscarlo de otra forma',
            icono: Icons.swap_horiz,
            alPulsar: () => setState(() => _buscarPorCodigo = !porCodigo),
          ),
        // Solo si ya dijo si pagó: si no, primero se le pregunta.
        if (dijo)
          EnlaceAccion(
            key: const Key('ahora-no'),
            texto: 'No puedo ahora: recordármelo',
            icono: Icons.schedule,
            alPulsar: _ahoraNo,
          ),
        ..._cerrarSesion(),
        ..._hablar(),
      ],
      [
        if (porCodigo && !dentro)
          Boton(
            key: const Key('entrar-a-buscar'),
            texto: 'Entrar en mi banco',
            icono: Icons.call,
            alPulsar: () => _entrarABuscar(entrar),
          )
        else if (porCodigo)
          Boton(
            key: const Key('marcar'),
            texto: 'Pedir mis operaciones',
            icono: Icons.call,
            alPulsar: () => _pedirLista(operaciones!),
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
    // No es por internet: qué pasa. Lo de la fecha solo lo arregla él.
    final error =
        _errorEnvio ?? (_fallo == Fallo.fecha ? Fallo.fecha.mensaje : null);
    return (
      [
        ..._tramosAlFinal(),
        EstadoPago(
          icono: Icons.check_circle,
          // Con «No sé» no hay pago que dar por registrado.
          titulo: f.respuesta == RespuestaPago.noSe
              ? 'Guardado en tu teléfono'
              : 'Tu pago quedó registrado',
          texto: trabaja
              ? 'Sigue trabajando. No pagues otra vez.'
              : 'No pagues otra vez.',
          centrado: true,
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
        if (error != null) ...[
          Nota(
            key: const Key('error-envio'),
            texto: error,
            icono: Icons.error,
            tono: TonoNota.error,
          ),
          huecoPago,
        ],
        Nota(
          key: const Key('se-manda-solo'),
          texto: error != null
              ? 'Se manda solo más tarde.'
                    '${!trabaja && _trabajaria ? ' Al mandarse te decimos si ya puedes trabajar.' : ''}'
              : !trabaja && _trabajaria
              ? 'Conéctate un momento: al mandarse te decimos si ya puedes trabajar.'
              : 'Se manda solo cuando vuelva internet. Puedes apagarlo.',
          icono: error == null ? Icons.cloud_off : Icons.schedule,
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
      _pieRegistrado(
        (tipo) => trabaja
            ? _verSolicitudes(tipo)
            : Boton(
                key: const Key('mandar-ahora'),
                texto: error == null ? 'Ya me conecté' : 'Mandar otra vez',
                icono: error == null ? Icons.wifi : Icons.send,
                tipo: tipo,
                alPulsar: _mandarAhora,
              ),
      ),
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

  /// Registrado, pero no como debía: qué pasó, las cifras y que no pague otra vez.
  _Partes _noCuadraSuPago(
    ({Desajuste que, num? pagado, num? debe, String moneda, String? nuestra}) n,
  ) {
    final d = _suDescuadre!;
    final numero = _suNumero;
    final otraTarjeta = n.que == Desajuste.otraTarjeta;
    String importe(num v) => dinero(v, n.moneda);
    final pago = switch (n.pagado) {
      final num v => dinero(v, d.moneda ?? n.moneda),
      null => null,
    };
    final plan = switch (n.debe) {
      final num v => importe(v),
      null => null,
    };
    // Solo con las dos cifras hay algo que falte o que sobre.
    final resto = switch ((n.pagado, n.debe)) {
      (final num a, final num b) => importe(((a - b).abs() * 100).round() / 100),
      _ => '',
    };
    // Ahí lo que toca es hablar con alguien.
    final parado = _parado;
    final pedir = otraTarjeta || parado ? _botonAyuda() : null;
    final conBoton =
        pedir != null &&
        (parado || (_loUltimo?.contactos.isNotEmpty ?? false));
    final (icono, titulo, dato, nota) = switch (n.que) {
      Desajuste.otraTarjeta => (
        Icons.credit_card,
        'Ese pago fue a otra tarjeta',
        null,
        'No pagues otra vez todavía. Lo vemos contigo.',
      ),
      Desajuste.otraMoneda => (
        Icons.warning,
        'Pagaste en otra moneda',
        null,
        'No pagues otra vez todavía. Lo vemos contigo.',
      ),
      Desajuste.deMenos => (
        Icons.warning,
        'Faltan $resto',
        'Faltan',
        'No mandes lo que falta todavía. Te decimos aquí qué hacer.',
      ),
      Desajuste.deMas => (
        Icons.info,
        'Pagaste $resto de más',
        'Sobran',
        'No pagues otra vez. Te decimos aquí qué pasa con lo que sobra.',
      ),
    };
    return (
      [
        ..._tramosAlFinal(),
        EstadoPago(
          icono: icono,
          titulo: titulo,
          texto: !otraTarjeta
              ? 'Lo que pagaste quedó registrado.'
                    '${parado
                        ? ' Tu cuenta está en pausa. $_porQueParado'
                        : _trabaja
                        ? ' Sigue trabajando.'
                        : ''}'
              : parado
              ? 'No nos llegó a nosotros. Le puede pasar a cualquiera. Tu cuenta está en pausa hasta aclararlo.'
              : _suPausa == 'al_vencer'
              ? 'No nos llegó a nosotros. Aclarémoslo antes de que se acaben tus días, para que no quedes en pausa.'
              : 'No nos llegó a nosotros.',
          tono: otraTarjeta ? TonoNota.error : TonoNota.aviso,
        ),
        huecoPago,
        DatosDelPago(key: Key('no-cuadra-${n.que.name}'), [
          if (otraTarjeta) ...[
            DatoPago('La de tu SMS', 'termina en ${d.tarjetaFin}'),
            if (n.nuestra case final nuestra?)
              DatoPago('La nuestra', 'termina en $nuestra'),
          ],
          if (pago != null) DatoPago('Pagaste', pago),
          if (!otraTarjeta && plan != null) DatoPago('Tu plan', plan),
          if (dato != null) DatoPago(dato, resto, grande: true),
          if (numero != null) DatoPago('Número', numero),
        ]),
        huecoPago,
        if (otraTarjeta) ...[
          const Nota(
            texto: 'Guarda ese SMS: tu banco lo necesita para reclamar.',
            icono: Icons.account_balance,
          ),
          huecoPago,
        ],
        Nota(texto: nota, icono: Icons.back_hand, tono: TonoNota.aviso),
        huecoPago,
        if (otraTarjeta && parado) ...[
          const Nota(
            key: Key('pago-a-la-nuestra'),
            texto: '¿También pagaste a la nuestra? Pon el número de ese pago: en cuanto nos llegue, vuelves a trabajar.',
            icono: Icons.info,
          ),
          huecoPago,
        ],
        if (numero == null)
          _enlacePegar()
        else
          EnlaceAccion(
            key: const Key('corregir-numero'),
            texto: otraTarjeta && parado
                ? 'Poner el número de otro pago'
                : 'Corregir el número',
            icono: Icons.edit,
            alPulsar: () => _ir(VistaPago.numero),
          ),
        if (conBoton) ..._cerrarSesion() else ..._notaMarcador(),
        ..._notaFallo(),
        if (_trabaja)
          EnlaceAccion(
            key: const Key('comprobar-pago'),
            texto: _cargando ? 'Mirando…' : 'Mirar cómo va',
            icono: Icons.refresh,
            alPulsar: _cargando ? null : _cargar,
          ),
        if (conBoton) ..._notaWhatsapp() else ..._hablar(),
        ..._historial(),
      ],
      conBoton
          ? [
              pedir,
              const SizedBox(height: Medidas.s),
              _seguirOMirar(TipoBoton.tonal),
            ]
          : _pieRegistrado(_seguirOMirar),
    );
  }

  _Partes _esperando(PagoGuardado guardado) {
    if (_noCuadra case final n?) return _noCuadraSuPago(n);
    final f = guardado.enCurso;
    final trabaja = _trabaja;
    final paso =
        guardado.espera?.paso ?? _suAviso?.paso ?? PasoEspera.esperando;
    final numero = _suNumero;
    final encontrado = paso == PasoEspera.encontrado;
    // Solo con el servidor de antes: con el de ahora sale PA5.
    final noSabe = f?.respuesta == RespuestaPago.noSe && numero == null;
    final importe = _suImporte;
    final parado = _parado && !encontrado;
    final sigue = trabaja ? ' Sigue trabajando.' : '';
    final (icono, titulo, texto) = switch (paso) {
      _ when parado => (
        Icons.person_search,
        'Tu cuenta está en pausa',
        _porQueParado,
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
        'Tu pago quedó registrado',
        'No pagues otra vez.$sigue',
      ),
      _ when noSabe => (
        Icons.search,
        'No pagues otra vez todavía',
        'Te ayudamos a saber si se pagó.$sigue',
      ),
      _ => (
        Icons.check_circle,
        'Tu pago quedó registrado',
        'No pagues otra vez.$sigue',
      ),
    };
    final faltaNumero = numero == null && !encontrado;
    final deOtro = f?.desdeOtro ?? false;
    // Con el SMS recién pagado no se le pide nada; si tarda o hace falta, se le ayuda a encontrarlo.
    final falta =
        faltaNumero &&
        (_tarda ||
            parado ||
            deOtro ||
            noSabe ||
            _loUltimo?.confirmacion == 'obligatoria');
    // Ya dio su número: lo que queda es hablarlo.
    final pedir = parado && !falta ? _botonAyuda() : null;
    return (
      [
        ..._tramosAlFinal(),
        EstadoPago(
          centrado: !falta && !parado,
          icono: icono,
          titulo: titulo,
          texto: texto,
          tono: noSabe || parado ? TonoNota.aviso : TonoNota.exito,
        ),
        huecoPago,
        if (_suPausa == 'al_vencer' && !encontrado) ...[
          const Nota(
            key: Key('pausa-al-vencer'),
            texto: 'Tienes los días que te quedan. Si se acaban antes de que llegue tu pago, quedas en pausa hasta que llegue.',
            icono: Icons.event,
            tono: TonoNota.aviso,
          ),
          huecoPago,
        ],
        if (falta) ...[
          TituloPago(
            deOtro
                ? '¿Ya tienes el SMS de quien pagó?'
                : '¿Te llegó el SMS? Ayúdanos a encontrarlo',
            grande: true,
          ),
          Tarjeta(
            key: const Key('pasos-falta'),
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
          Nota(
            texto: '${deOtro ? 'El' : 'Tu'} saldo no se guarda ni se manda.',
            icono: Icons.lock,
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
          if (trabaja)
            EnlaceAccion(
              key: const Key('ver-solicitudes'),
              texto: 'Ahora no: ver solicitudes',
              icono: Icons.notifications,
              alPulsar: _seguir,
            ),
        ] else if (faltaNumero) ...[
          const Nota(
            texto: 'Te avisamos aquí cuando esté confirmado.',
            icono: Icons.notifications,
          ),
          huecoPago,
          ..._notaEspera(conPegar: false),
          EnlaceAccion(
            key: const Key('pegar-sms'),
            texto: 'Ya me llegó el SMS: pegarlo',
            icono: Icons.content_paste,
            alPulsar: () => _ir(VistaPago.numero),
          ),
          EnlaceAccion(
            key: const Key('buscar-pago'),
            texto: 'No me llegó: buscar mi pago',
            icono: Icons.search,
            alPulsar: () => _ir(VistaPago.buscar),
          ),
        ] else ...[
          DatosDelPago([
            if (importe != null) DatoPago('Importe', importe),
            if (numero != null) DatoPago('Número', numero),
            const DatoPago('Falta', 'confirmarlo'),
          ]),
          huecoPago,
          const Nota(
            texto: 'Puede tardar horas. Te avisamos aquí cuando esté confirmado.',
            icono: Icons.notifications,
          ),
          if (!encontrado)
            EnlaceAccion(
              key: const Key('corregir-numero'),
              texto: 'Corregir el número',
              icono: Icons.edit,
              alPulsar: () => _ir(VistaPago.numero),
            ),
        ],
        ..._notaMarcador(),
        if (falta || pedir != null) ..._cerrarSesion(),
        ..._notaFallo(),
        if (trabaja || parado && falta)
          EnlaceAccion(
            key: const Key('comprobar-pago'),
            texto: _cargando ? 'Mirando…' : 'Mirar cómo va',
            icono: Icons.refresh,
            alPulsar: _cargando ? null : _cargar,
          ),
        if (pedir == null) ..._hablar() else ..._notaWhatsapp(),
        ..._historial(),
      ],
      falta
          ? [
              Boton(
                key: const Key('pegar-sms'),
                texto: deOtro ? 'Pegar el SMS' : 'Pegar mi SMS',
                icono: Icons.content_paste,
                alPulsar: () => _ir(VistaPago.numero),
              ),
              if (!deOtro) ...[
                const SizedBox(height: Medidas.s),
                Boton(
                  key: const Key('buscar-pago'),
                  texto: 'No me llegó: buscar mi pago',
                  icono: Icons.search,
                  tipo: TipoBoton.tonal,
                  alPulsar: () => _ir(VistaPago.buscar),
                ),
              ],
            ]
          : pedir != null
          ? [
              pedir,
              const SizedBox(height: Medidas.s),
              _seguirOMirar(TipoBoton.tonal),
            ]
          : _pieRegistrado(_seguirOMirar),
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
            alPulsar: () => _ir(_entrada),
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
        centrado: true,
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
      // Se confirmó antes de poder salir solo de su banco.
      ..._cerrarSesion(),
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

  /// Llegó una parte de lo que debe: cuánto falta, y pagarlo con un toque.
  _Partes _unaParte(MiPago p) {
    final (:total, :pagado, :falta, :moneda) = p.partes!;
    final dias = p.plan?.dias;
    return (
      [
        ..._notaVista(),
        EstadoPago(
          icono: Icons.payments,
          titulo:
              'Recibimos ${dinero(pagado, '').trim()} de ${dinero(total, moneda)}',
          texto: 'Te faltan ${dinero(falta, moneda)}. ${_plazo(p)}'.trim(),
          tono: TonoNota.aviso,
        ),
        huecoPago,
        DatosDelPago(key: const Key('partes-pago'), [
          DatoPago('Tu plan', dinero(total, moneda)),
          DatoPago('Ya pagaste', dinero(pagado, moneda)),
          DatoPago('Te faltan', dinero(falta, moneda), grande: true),
        ]),
        huecoPago,
        Nota(
          texto: dias == null
              ? 'Al completarlo recibes todos tus días.'
              : 'Al completarlo recibes tus $dias días.',
          icono: Icons.event_available,
        ),
        ..._notaFallo(),
        _enlacePagado('Ya pagué lo que falta'),
        ..._hablar(),
        ..._historial(),
      ],
      [
        Boton(
          key: const Key('pagar-lo-que-falta'),
          texto: 'Pagar los ${dinero(falta, '').trim()} que faltan',
          icono: Icons.payments,
          cargando: _cargando,
          alPulsar: () {
            _ir(_entrada);
            if (p.sePuedePagar) return;
            // Aún le quedan días: el servidor enseña a dónde pagar si lo pide.
            _adelantado = true;
            unawaited(_cargar());
          },
        ),
      ],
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
        switch (_fallo) {
          Fallo.fecha => const EstadoPago(
            icono: Icons.schedule,
            titulo: 'Mira la fecha y la hora',
            texto: 'Las de tu teléfono están mal. Ponlas en automático en sus ajustes y vuelve aquí.',
            tono: TonoNota.aviso,
          ),
          Fallo.espera => const EstadoPago(
            icono: Icons.schedule,
            titulo: 'Espera un minuto',
            texto: 'Fueron muchos intentos seguidos. Después podrás ver a qué tarjeta se paga.',
            tono: TonoNota.aviso,
          ),
          _ => const EstadoPago(
            icono: Icons.cloud_off,
            titulo: 'Conéctate una vez',
            texto: 'Hace falta internet para ver a qué tarjeta se paga. Después podrás pagar sin internet.',
            tono: TonoNota.aviso,
          ),
        },
        huecoPago,
        if (_fallo case final fallo?
            when fallo == Fallo.red || fallo == Fallo.servidor)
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
