import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';

/// «Cabecera» del diseño: botón redondo de volver y título corto.
class Cabecera extends StatelessWidget {
  const new({
    required this.titulo,
    super.key,
    this.alVolver,
    this.accion,
    this.icono = Icons.arrow_back,
    this.descripcion = 'Volver',
  });

  final String titulo;

  /// Por defecto, `Navigator.maybePop`.
  final VoidCallback? alVolver;

  /// Botón a la derecha (opcional).
  final Widget? accion;

  /// Botón de la izquierda: «Volver» o, en un formulario que se abandona, «Cerrar».
  final IconData icono;
  final String descripcion;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Medidas.m,
      Medidas.s,
      Medidas.m,
      Medidas.s,
    ),
    child: Row(
      children: [
        BotonRedondo(
          key: const Key('boton-volver'),
          icono: icono,
          descripcion: descripcion,
          alPulsar: alVolver ?? () => Navigator.of(context).maybePop(),
        ),
        const SizedBox(width: Medidas.sm),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              titulo,
              style: Letra.titular(
                Letra.grande,
                color: Paleta.de(context).texto,
                espaciado: 0,
              ),
            ),
          ),
        ),
        ?accion,
      ],
    ),
  );
}

/// Pantalla con el cuerpo que se desplaza y un pie fijo (botón principal) por encima del teclado. Si queda poco alto
/// (en horizontal o con el teclado abierto), el pie va al final del cuerpo en vez de taparlo.
class PantallaConPie extends StatelessWidget {
  const new({
    required this.pie,
    super.key,
    this.cabecera,
    this.cuerpo = const [],
    this.porPartes,
    this.enBarra = false,
    this.centrado = false,
  });

  final Widget? cabecera;
  final List<Widget> cuerpo;

  /// En vez de [cuerpo], cuando lleva una lista que puede crecer: slivers, con `ListaPorPartes`.
  final List<Widget>? porPartes;
  final List<Widget> pie;

  /// El pie, sobre su propia barra con línea arriba, hasta el borde de la pantalla.
  final bool enBarra;

  /// [cuerpo] a media altura, si cabe: un mensaje y poco más.
  final bool centrado;

  /// En horizontal no queda alto para un pie fijo: se desplaza todo junto. Mira el alto del teléfono y no el hueco
  /// libre, para que abrir el teclado no cambie de forma la pantalla (el campo perdería el foco).
  static bool esBaja(BuildContext context) =>
      MediaQuery.sizeOf(context).height < 480;

  @override
  Widget build(BuildContext context) {
    final margen = EdgeInsets.fromLTRB(
      Medidas.m,
      cabecera == null ? Medidas.m : Medidas.xs,
      Medidas.m,
      Medidas.m,
    );
    final porPartes = this.porPartes;
    final medio = porPartes == null
        ? Padding(
            padding: margen,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: cuerpo,
            ),
          )
        : SliverPadding(
            padding: margen,
            sliver: SliverMainAxisGroup(slivers: porPartes),
          );
    final relleno = Padding(
      padding: EdgeInsets.fromLTRB(
        Medidas.m,
        enBarra ? Medidas.sm : Medidas.s,
        Medidas.m,
        Medidas.m + (enBarra ? MediaQuery.paddingOf(context).bottom : 0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: pie,
      ),
    );
    final p = Paleta.de(context);
    final abajo = pie.isEmpty
        ? SizedBox(height: enBarra ? MediaQuery.paddingOf(context).bottom : 0)
        : enBarra
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: p.superficie,
              border: Border(top: BorderSide(color: p.borde)),
            ),
            child: relleno,
          )
        : relleno;
    return Scaffold(
      body: SafeArea(
        bottom: !enBarra,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
            child: esBaja(context)
                ? porPartes == null
                      ? SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [?cabecera, medio, abajo],
                          ),
                        )
                      : CustomScrollView(
                          slivers: [
                            SliverToBoxAdapter(child: cabecera),
                            medio,
                            SliverToBoxAdapter(child: abajo),
                          ],
                        )
                : Column(
                    children: [
                      ?cabecera,
                      Expanded(
                        child: porPartes == null
                            ? LayoutBuilder(
                                builder: (_, hueco) => SingleChildScrollView(
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      minHeight: centrado ? hueco.maxHeight : 0,
                                    ),
                                    child: centrado
                                        ? Center(child: medio)
                                        : medio,
                                  ),
                                ),
                              )
                            : CustomScrollView(slivers: [medio]),
                      ),
                      abajo,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
