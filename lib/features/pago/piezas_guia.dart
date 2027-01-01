/// Las piezas que llevan de la mano al pagar: lo que paga y cómo, los pasos con su dibujo, el formulario y los tramos por código.
library;

import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pago/dibujos_paso.dart';
import 'package:soliciviajemoto/features/pago/vista_pago.dart';

/// Con la letra del teléfono al 130 % o más, lo que iba al lado baja debajo.
bool letraGrande(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) >= 13;

/// «5 000 0000», para compararlo de un vistazo. Se copia sin espacios.
String movilTexto(String movil) => movil.length == 8
    ? '${movil[0]} ${movil.substring(1, 4)} ${movil.substring(4)}'
    : movil;

/// El círculo con su número, o con la marca de hecho.
class _Cifra extends StatelessWidget {
  const new(this.numero, {this.hecho = false, this.ahora = false});

  final int numero;
  final bool hecho;
  final bool ahora;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final (fondo, frente) = hecho
        ? (p.exitoSuave, p.exito)
        : ahora
        ? (Colores.primario, Colores.sobrePrimario)
        : (p.primarioSuave, p.primarioTexto);
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: fondo, shape: BoxShape.circle),
      child: hecho
          ? Icon(Icons.check, size: 18, color: frente, semanticLabel: 'Hecho')
          : Text(
              '$numero',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: FontWeight.w700,
                color: frente,
              ),
            ),
    );
  }
}

/// El importe y debajo con qué banco y de qué forma, con su «Cambiar».
class LoQuePaga extends StatelessWidget {
  const new({
    required this.importe,
    required this.detalle,
    required this.alCambiar,
    super.key,
  });

  final String importe;
  final String detalle;
  final VoidCallback alCambiar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final textos = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          importe,
          key: const Key('titulo-pago'),
          style: Letra.titular(Letra.titulo, color: p.primarioTexto),
        ),
        Text(
          detalle,
          key: const Key('banco-y-forma'),
          style: TextStyle(
            fontSize: Letra.pequeno,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
    final cambiar = ChipOpcion(
      key: const Key('cambiar-pago'),
      texto: 'Cambiar',
      icono: Icons.edit,
      seleccionado: false,
      alPulsar: alCambiar,
    );
    return KeyedSubtree(
      key: const Key('lo-que-paga'),
      child: letraGrande(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                textos,
                const SizedBox(height: Medidas.s),
                cambiar,
              ],
            )
          : Row(
              children: [
                Expanded(child: textos),
                const SizedBox(width: Medidas.s),
                cambiar,
              ],
            ),
    );
  }
}

/// La forma que se recomienda: un botón amarillo grande con lo que es y por qué.
class BotonForma extends StatelessWidget {
  const new({
    required this.icono,
    required this.titulo,
    required this.detalle,
    required this.alPulsar,
    super.key,
  });

  final IconData icono;
  final String titulo;
  final String detalle;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final grande = letraGrande(context);
    final textos = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: const TextStyle(
            fontSize: Letra.subtitulo,
            fontWeight: FontWeight.w700,
            color: Colores.sobrePrimario,
          ),
        ),
        Text(
          detalle,
          style: const TextStyle(
            fontSize: Letra.grande,
            fontWeight: FontWeight.w600,
            color: Colores.sobrePrimario,
          ),
        ),
      ],
    );
    final dibujo = Icon(icono, size: 32, color: Colores.sobrePrimario);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          color: Colores.primario,
          borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
          child: InkWell(
            borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
            onTap: alPulsar,
            child: Padding(
              padding: const EdgeInsets.all(Medidas.m),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 72),
                child: grande
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          dibujo,
                          const SizedBox(height: Medidas.s),
                          textos,
                        ],
                      )
                    : Row(
                        children: [
                          dibujo,
                          const SizedBox(width: Medidas.sm),
                          Expanded(child: textos),
                          const Icon(
                            Icons.chevron_right,
                            color: Colores.sobrePrimario,
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Un paso de «Esto vas a hacer»: el dibujo, el número y qué se hace.
class PasoConDibujo extends StatelessWidget {
  const new({
    required this.dibujo,
    required this.numero,
    required this.titulo,
    super.key,
    this.detalle,
  });

  final DibujoPaso dibujo;
  final int numero;
  final String titulo;
  final String? detalle;

  @override
  Widget build(BuildContext context) {
    final textos = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: const TextStyle(
            fontSize: Letra.cuerpo,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (detalle case final detalle?)
          Text(
            detalle,
            style: TextStyle(
              fontSize: Letra.pequeno,
              fontWeight: FontWeight.w500,
              color: Paleta.de(context).tenue,
            ),
          ),
      ],
    );
    final dibujoYCifra = [
      EsquemaPaso(dibujo),
      const SizedBox(width: Medidas.s),
      _Cifra(numero),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Medidas.xs),
      child: MergeSemantics(
        child: letraGrande(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: dibujoYCifra),
                  const SizedBox(height: Medidas.xs),
                  textos,
                ],
              )
            : Row(
                children: [
                  ...dibujoYCifra,
                  const SizedBox(width: Medidas.s),
                  Expanded(child: textos),
                ],
              ),
      ),
    );
  }
}

enum EstadoCampo { normal, ahora, hecho }

/// Un campo del formulario, con el nombre que tiene en ese banco y lo que se pone. Con [alCopiar], se copia tocándolo.
class CampoGuia extends StatelessWidget {
  const new({
    required this.etiqueta,
    required this.valor,
    super.key,
    this.numero,
    this.estado = EstadoCampo.normal,
    this.alCopiar,
  });

  final String etiqueta;
  final String valor;

  /// null: no es un paso numerado.
  final int? numero;
  final EstadoCampo estado;
  final VoidCallback? alCopiar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final ahora = estado == EstadoCampo.ahora;
    final hecho = estado == EstadoCampo.hecho;
    final nombre = Text(
      etiqueta,
      style: TextStyle(
        fontSize: Letra.pequeno,
        fontWeight: FontWeight.w600,
        color: ahora ? p.texto : p.tenue,
      ),
    );
    final dato = Text(
      valor,
      style: const TextStyle(
        fontSize: Letra.cuerpo,
        fontWeight: FontWeight.w700,
      ),
    );
    final copiar = alCopiar;
    final radio = BorderRadius.circular(Medidas.radioS);
    return Padding(
      padding: const EdgeInsets.only(bottom: Medidas.xs),
      child: MergeSemantics(
        child: Semantics(
          button: copiar != null,
          liveRegion: copiar != null && hecho,
          onTapHint: copiar == null ? null : 'copiar',
          child: Material(
            color: ahora ? p.primarioSuave : p.superficieAlta,
            shape: RoundedRectangleBorder(
              borderRadius: radio,
              side: ahora
                  ? const BorderSide(color: Colores.primario, width: 2)
                  : BorderSide(color: p.borde),
            ),
            child: InkWell(
              borderRadius: radio,
              onTap: copiar,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: copiar == null ? 42 : Medidas.altoToque,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Medidas.s,
                    Medidas.xs,
                    Medidas.sm,
                    Medidas.xs,
                  ),
                  child: Row(
                    children: [
                      if (numero case final numero?) ...[
                        _Cifra(numero, hecho: hecho, ahora: ahora),
                        const SizedBox(width: Medidas.s),
                      ],
                      Expanded(
                        child: letraGrande(context) || valor.length > 20
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [nombre, dato],
                              )
                            : LayoutBuilder(
                                builder: (_, sitio) => Row(
                                  children: [
                                    Expanded(child: nombre),
                                    const SizedBox(width: Medidas.s),
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxWidth: sitio.maxWidth * 0.7,
                                      ),
                                      child: dato,
                                    ),
                                  ],
                                ),
                              ),
                      ),
                      if (copiar != null) ...[
                        const SizedBox(width: Medidas.s),
                        Icon(
                          hecho ? Icons.check : Icons.copy,
                          size: 22,
                          color: hecho ? p.exito : p.primarioTexto,
                          semanticLabel: hecho ? 'Copiado' : null,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La casilla que hay que marcar allí.
class CasillaGuia extends StatelessWidget {
  const new(
    this.casilla, {
    required this.ahora,
    required this.marcada,
    super.key,
  });

  final String casilla;

  /// Es lo que toca: se dice que la marque.
  final bool ahora;

  /// Ya la marcó, o la marca en este paso.
  final bool marcada;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Medidas.s),
      child: Row(
        children: [
          Icon(
            marcada ? Icons.check_box : Icons.check_box_outline_blank,
            size: 22,
            color: p.primarioTexto,
          ),
          const SizedBox(width: Medidas.s),
          Expanded(
            child: Text(
              ahora ? 'Marca «$casilla»' : '«$casilla»',
              style: TextStyle(
                fontSize: Letra.pequeno,
                fontWeight: ahora ? FontWeight.w600 : FontWeight.w500,
                color: ahora ? p.texto : p.tenue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// «‹ Paso 5 de 8 ›» y sus rayas.
class PasoYFlechas extends StatelessWidget {
  const new({
    required this.paso,
    required this.total,
    required this.alAnterior,
    required this.alSiguiente,
    super.key,
  });

  /// Desde 1.
  final int paso;
  final int total;
  final VoidCallback? alAnterior;
  final VoidCallback alSiguiente;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          if (alAnterior == null)
            const SizedBox(width: Medidas.altoToque)
          else
            BotonRedondo(
              key: const Key('paso-anterior'),
              icono: Icons.chevron_left,
              descripcion: 'Paso anterior',
              alPulsar: alAnterior,
            ),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                'Paso $paso de $total',
                key: const Key('paso-pago'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: Letra.grande,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          BotonRedondo(
            key: const Key('paso-siguiente'),
            icono: Icons.chevron_right,
            descripcion: 'Paso siguiente',
            alPulsar: alSiguiente,
          ),
        ],
      ),
      const SizedBox(height: Medidas.s),
      ExcludeSemantics(
        child: ProgresoPasos(paso: paso, total: total, hechosEnVerde: true),
      ),
      const SizedBox(height: Medidas.m),
    ],
  );
}

/// Por código: «Entrar», «Transferir» y «Salir», con los hechos en verde. [hechos]: cuántos.
class TramosCodigo extends StatelessWidget {
  const new(this.hechos, {super.key});

  factory de(TramoCodigo tramo) =>
      TramosCodigo(tramo == TramoCodigo.transferir ? 1 : 0);

  final int hechos;

  static const _nombres = ['Entrar', 'Transferir', 'Salir'];

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final grande = letraGrande(context);
    Widget uno(int i) {
      final hecho = i < hechos;
      final ahora = i == hechos;
      return Padding(
        padding: const EdgeInsets.only(bottom: Medidas.xs),
        child: MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 4,
                decoration: BoxDecoration(
                  color: hecho
                      ? p.exito
                      : ahora
                      ? Colores.primario
                      : p.superficieAlta,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: Medidas.xs),
              Row(
                children: [
                  if (hecho)
                    Icon(
                      Icons.check_circle,
                      size: 18,
                      color: p.exito,
                      semanticLabel: 'Hecho',
                    )
                  else
                    Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: Letra.pequeno,
                        fontWeight: FontWeight.w700,
                        color: ahora ? p.primarioTexto : p.tenue,
                      ),
                    ),
                  const SizedBox(width: Medidas.xs),
                  Flexible(
                    child: Text(
                      _nombres[i],
                      style: TextStyle(
                        fontSize: Letra.pequeno,
                        fontWeight: ahora ? FontWeight.w700 : FontWeight.w500,
                        color: ahora || hecho ? p.texto : p.tenue,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final tramos = [for (var i = 0; i < _nombres.length; i++) uno(i)];
    return Padding(
      key: const Key('tramos-codigo'),
      padding: const EdgeInsets.only(bottom: Medidas.sm),
      child: grande
          ? Column(children: tramos)
          : Row(
              children: [
                for (final (i, t) in tramos.indexed) ...[
                  if (i > 0) const SizedBox(width: Medidas.s),
                  Expanded(child: t),
                ],
              ],
            ),
    );
  }
}

/// Lo que va a ver al marcar un código: el teléfono con el código puesto y la ventana de la operadora.
class LoQueVera extends StatelessWidget {
  const new(this.codigo, {super.key});

  final String codigo;

  @override
  Widget build(BuildContext context) {
    Widget uno(DibujoPaso dibujo, String titulo, String detalle) => Tarjeta(
      child: MergeSemantics(
        child: Column(
          children: [
            EsquemaPaso(dibujo),
            const SizedBox(height: Medidas.s),
            Text(
              titulo,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              detalle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: Letra.pequeno),
            ),
          ],
        ),
      ),
    );
    final llamar = uno(DibujoPaso.llamar, 'Toca llamar', codigo);
    final contestar = uno(DibujoPaso.ventana, 'Contesta', 'en la ventana');
    return letraGrande(context)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              llamar,
              const SizedBox(height: Medidas.s),
              contestar,
            ],
          )
        : IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: llamar),
                const SizedBox(width: Medidas.s),
                Expanded(child: contestar),
              ],
            ),
          );
  }
}
