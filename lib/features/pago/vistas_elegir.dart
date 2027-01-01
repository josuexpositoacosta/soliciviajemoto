part of 'pagar_pantalla.dart';

/// Antes de pagar: de qué banco, de qué forma y «Esto vas a hacer».
mixin _VistasElegir on _Guiado, _Vistas {
  /// Lo que paga y cuánto tiempo tiene.
  List<Widget> _cuanto(MiPago p) {
    final plan = p.plan!;
    return [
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
        '${p.partes != null ? 'Es lo que falta de tu plan' : p.debe ? 'Tu plan' : 'Pago por adelantado: tu plan'} de ${plan.dias} días. ${_plazo(p)}',
        key: const Key('plazo-pago'),
        style: const TextStyle(fontSize: Letra.grande),
      ),
      if (p.despues case final despues?) Text(despues),
    ];
  }

  Widget _loQuePaga(MiPago p, String detalle) => LoQuePaga(
    importe: dinero(p.plan!.importe, p.plan!.moneda),
    detalle: detalle,
    alCambiar: detalle == _suBanco?.nombre
        ? () => _ir(VistaPago.banco)
        : _cambiar,
  );

  Widget _enlaceOtras() => EnlaceAccion(
    key: const Key('otras-formas'),
    texto: 'Copiar los datos y otras formas',
    icono: Icons.more_horiz,
    alPulsar: () => _ir(VistaPago.formas),
  );

  _Partes _elegirElBanco(MiPago p) => (
    [
      ..._notaVista(),
      Column(
        key: const Key('resumen-pago'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            dinero(p.plan!.importe, p.plan!.moneda),
            key: const Key('titulo-pago'),
            style: Letra.titular(
              Letra.display,
              color: Paleta.de(context).primarioTexto,
            ),
          ),
          ..._cuanto(p),
        ],
      ),
      huecoPago,
      const TituloPago('¿De qué banco es tu tarjeta?', grande: true),
      ListaFilas(
        key: const Key('elegir-banco'),
        filas: [
          for (final b in _susBancos)
            FilaAccion(
              key: Key('banco-${b.banco}'),
              icono: b.esOtro ? Icons.help : Icons.account_balance,
              tono: Tono.primario,
              titulo: b.nombre,
              detalle: b.nombreLargo,
              alPulsar: () => _elegirBanco(b),
            ),
        ],
      ),
      huecoPago,
      const Nota(
        texto: 'Aquí nunca te pedimos tu PIN ni tu tarjeta.',
        icono: Icons.verified_user,
        tono: TonoNota.exito,
      ),
      _enlaceOtras(),
      ..._ayuda(),
    ],
    const [],
  );

  _Partes _elegirLaForma(MiPago p) => (
    [
      ..._notaVista(),
      _loQuePaga(p, _suBanco?.nombre ?? ''),
      huecoPago,
      const TituloPago('¿Cómo quieres pagar?', grande: true),
      BotonForma(
        key: const Key('pagar-con-app'),
        icono: Icons.smartphone,
        titulo: 'Con Transfermóvil',
        detalle: 'Lo más fácil',
        alPulsar: () => _elegirForma(FormaPago.app),
      ),
      huecoPago,
      ListaFilas(
        filas: [
          FilaAccion(
            key: const Key('pagar-por-codigo'),
            icono: Icons.dialpad,
            tono: Tono.primario,
            titulo: 'Por código, desde aquí',
            detalle: 'Sin internet',
            alPulsar: () => _elegirForma(FormaPago.codigo),
          ),
        ],
      ),
      _enlaceOtras(),
      ..._ayuda(),
    ],
    const [],
  );

  _Partes _resumen(MiPago p) => _porCodigo ? _resumenCodigo(p) : _resumenApp(p);

  /// Lo que se dice arriba en las dos formas. Quien entra directo aquí no pasó por el primer paso: también hasta cuándo tiene.
  List<Widget> _alEmpezar(MiPago p, String detalle) => [
    ..._notaCambioTarjeta(),
    ..._notaVista(),
    _loQuePaga(p, detalle),
    huecoPago,
    if (!_eligiendo) ...[..._cuanto(p), huecoPago],
  ];

  _Partes _resumenApp(MiPago p) {
    final banco = _suBanco;
    final pasos = _pasos;
    return (
      [
        ..._alEmpezar(p, '${banco?.nombre ?? 'Otro'}, Transfermóvil'),
        Column(
          key: const Key('pasos-pago'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, paso) in pasos.indexed)
              if (!paso.enFormulario)
                PasoConDibujo(
                  dibujo: DibujoPaso.de(paso.tipo),
                  numero: i + 1,
                  titulo: paso.titulo,
                  detalle: paso.detalle,
                ),
          ],
        ),
        huecoPago,
        const TituloPago('Ahí rellenas esto'),
        ..._formulario(pasos),
        ..._sinTransfermovil(),
        _enlaceOtras(),
        ..._ayuda(),
      ],
      [
        if (_hayTransfermovil)
          Boton(
            key: const Key('abrir-transfermovil'),
            texto: 'Abrir Transfermóvil',
            icono: Icons.open_in_new,
            alPulsar: () {
              // Ya los hizo todos: es empezar otra vez.
              if (_enElUltimo) _ponerPaso(0);
              unawaited(_abrirTransfermovil());
            },
          )
        else
          Boton(
            key: const Key('copiar-datos'),
            texto: 'Copiar los datos',
            icono: Icons.copy,
            alPulsar: () => _ir(VistaPago.copiar),
          ),
      ],
    );
  }

  /// Los campos de ese banco. [ahora]: por cuál va; los anteriores y los ya copiados, hechos.
  List<Widget> _formulario(List<PasoBanco> pasos, {int? ahora}) {
    final datos = _datosPaso!;
    final hechos = _hechos;
    EstadoCampo estado(int i, CampoPago? campo) => ahora == null
        ? EstadoCampo.normal
        : i == ahora
        ? EstadoCampo.ahora
        : i < ahora || campo != null && hechos.contains(_Guiado._pasoDe(campo))
        ? EstadoCampo.hecho
        : EstadoCampo.normal;
    return [
      for (final (i, paso) in pasos.indexed)
        if (paso.enFormulario) ...[
          CampoGuia(
            key: Key('campo-${i + 1}'),
            numero: i + 1,
            etiqueta: paso.rotulo ?? paso.titulo,
            valor: switch (paso.campo) {
              CampoPago.tarjeta => _Vistas._enGrupos(datos.tarjeta),
              CampoPago.movil => movilTexto(datos.movil ?? ''),
              final campo? => valorDe(campo, datos) ?? '',
              null when paso.tipo == TipoPaso.revisar => paraRevisar(datos),
              null => paso.valor ?? '',
            },
            estado: estado(i, paso.campo),
          ),
          if (paso.marcar case final casilla?) CasillaGuia(
              casilla,
              ahora: ahora == null || i == ahora,
              marcada: ahora == null || i <= ahora,
            ),
        ],
    ];
  }

  /// Sin la app en el teléfono, o sin internet: por código se puede.
  List<Widget> _sinTransfermovil() => [
    if (!_hayTransfermovil)
      const Nota(
        key: Key('sin-transfermovil'),
        texto: 'No encontramos Transfermóvil en este teléfono. Si la tienes, ábrela tú y vuelve aquí.',
        icono: Icons.info,
        tono: TonoNota.aviso,
      ),
    if ((!_hayTransfermovil || _vistaHace != null) && _hayCodigo)
      EnlaceAccion(
        key: const Key('pagar-por-codigo'),
        texto: 'Pagar por código, sin internet',
        icono: Icons.dialpad,
        alPulsar: () => _hayCodigoEn(_suBanco)
            ? _elegirForma(FormaPago.codigo)
            : _ir(VistaPago.banco),
      ),
  ];

  _Partes _resumenCodigo(MiPago p) {
    final c = _codigos!;
    final banco = _suBanco;
    final entrar = c.entrarCon(_paraEntrar(banco));
    final salir = CodigosPago.limpio(c.salir);
    final numero = entrar == null ? 1 : 2;
    final nombre = banco?.nombre ?? 'tu banco';
    return (
      [
        ..._alEmpezar(p, '$nombre, por código'),
        Column(
          key: const Key('pasos-pago'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (entrar != null)
              PasoConDibujo(
                dibujo: DibujoPaso.llamar,
                numero: 1,
                titulo: 'Entra en $nombre',
                detalle: 'Sale $entrar. Toca llamar y contesta',
              ),
            PasoConDibujo(
              dibujo: DibujoPaso.ventana,
              numero: numero,
              titulo: 'Transfiere',
              detalle:
                  'Sale ${CodigosPago.limpio(c.transferir)}. Toca llamar y contesta con esto:',
            ),
            ..._contesta(p),
            if (salir != null)
              PasoConDibujo(
                dibujo: DibujoPaso.llamar,
                numero: numero + 1,
                titulo: 'Sal de tu banco',
                detalle: 'Sale $salir. Toca llamar',
              ),
          ],
        ),
        const Nota(
          texto: 'Tu PIN va solo en la ventana de la operadora.',
          icono: Icons.lock,
        ),
        _enlaceOtras(),
        ..._ayuda(),
      ],
      [
        Boton(
          key: const Key('empezar-a-pagar'),
          texto: 'Empezar',
          icono: Icons.arrow_forward,
          alPulsar: _empezarPorCodigo,
        ),
      ],
    );
  }

  /// Lo que pregunta el código y lo que se contesta. [copiar]: cada dato se copia tocándolo.
  List<Widget> _contesta(MiPago p, {bool copiar = false}) {
    final datos = _datosPaso!;
    final hechos = _hechos;
    Widget dato(CampoPago campo, String etiqueta, String valor) => CampoGuia(
      key: Key('copiar-${_Guiado._pasoDe(campo)}'),
      etiqueta: etiqueta,
      valor: valor,
      estado: copiar && hechos.contains(_Guiado._pasoDe(campo))
          ? EstadoCampo.hecho
          : EstadoCampo.normal,
      alCopiar: copiar ? () => unawaited(_copiarCampo(campo)) : null,
    );
    return [
      dato(CampoPago.tarjeta, 'Tarjeta', _Vistas._enGrupos(datos.tarjeta)),
      dato(CampoPago.monto, 'Monto', datos.monto),
      if (datos.movil case final movil?)
        dato(CampoPago.movil, 'Móvil, si te lo pide', movilTexto(movil)),
      CampoGuia(etiqueta: 'Antes de aceptar, mira', valor: paraRevisar(datos)),
    ];
  }
}
