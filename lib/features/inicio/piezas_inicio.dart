import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/inicio/memoria_inicio.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/lugares/guardar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show letraMuyGrande;

/// Una cosa que se toca en la hoja del inicio: un conductor, un lugar, qué se manda o un negocio.
class Cuadro {
  const new({
    required this.clave,
    required this.icono,
    required this.texto,
    required this.alPulsar,
    this.cifra,
    this.cifraDicha,
    this.dicho,
    this.ayuda,
    this.tono,
    this.verde = false,
  });

  final String clave;
  final IconData icono;
  final String texto;
  final VoidCallback alPulsar;

  /// En grande, encima de [texto]: los minutos o la distancia.
  final String? cifra;

  /// [cifra] y [texto], para el lector de pantalla, si se quedan cortos.
  final String? cifraDicha;
  final String? dicho;

  /// Qué pasa al tocarla, para el lector de pantalla.
  final String? ayuda;

  /// Con el icono en su círculo; null = solo el icono.
  final Tono? tono;

  /// [cifra] es una acción que no gasta datos, como llamar.
  final bool verde;
}

/// De tres en tres, al lado. Con la letra muy grande, uno por fila.
class Cuadros extends StatelessWidget {
  const new(this.cuadros, {super.key});

  static const _porFila = 3;

  final List<Cuadro> cuadros;

  @override
  Widget build(BuildContext context) {
    final enFilas = letraMuyGrande(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (enFilas)
          for (final (i, c) in cuadros.indexed) ...[
            if (i > 0) const SizedBox(height: Medidas.xs),
            _VistaCuadro(c, enFila: true),
          ]
        else
          for (var i = 0; i < cuadros.length; i += _porFila) ...[
            if (i > 0) const SizedBox(height: Medidas.s),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < i + _porFila; j++) ...[
                    if (j > i) const SizedBox(width: Medidas.s),
                    Expanded(
                      child: j < cuadros.length
                          ? _VistaCuadro(cuadros[j], enFila: false)
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ],
      ],
    );
  }
}

class _VistaCuadro extends StatelessWidget {
  const new(this.cuadro, {required this.enFila});

  final Cuadro cuadro;
  final bool enFila;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final c = cuadro;
    final radio = BorderRadius.circular(Medidas.radioControl);
    final tono = c.tono;
    final icono = tono == null
        ? Icon(c.icono, size: 24, color: p.primarioTexto)
        : IconoCirculo(icono: c.icono, tono: tono);
    final texto = Text(
      c.texto,
      semanticsLabel: c.dicho,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: enFila ? TextAlign.start : TextAlign.center,
      style: TextStyle(
        fontSize: Letra.pequeno,
        fontWeight: FontWeight.w600,
        color: p.texto,
      ),
    );
    final cifra = switch (c.cifra) {
      final cifra? => Text(
        cifra,
        semanticsLabel: c.cifraDicha,
        maxLines: 1,
        style: c.verde
            ? TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: FontWeight.w700,
                color: p.exito,
              )
            : Letra.titular(
                Letra.grande,
                color: tono == Tono.neutro ? p.tenue : p.primarioTexto,
                espaciado: 0,
              ),
      ),
      null => null,
    };
    return MergeSemantics(
      child: Semantics(
        button: true,
        hint: c.ayuda,
        child: Material(
          color: p.superficieAlta,
          borderRadius: radio,
          child: InkWell(
            key: Key(c.clave),
            borderRadius: radio,
            onTap: c.alPulsar,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Medidas.altoToque),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: enFila ? Medidas.sm : Medidas.xs,
                  vertical: enFila ? Medidas.xxs : Medidas.s,
                ),
                child: enFila
                    ? Row(
                        children: [
                          icono,
                          const SizedBox(width: Medidas.sm),
                          Expanded(child: texto),
                          if (cifra != null) ...[
                            const SizedBox(width: Medidas.s),
                            cifra,
                          ],
                        ],
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          icono,
                          const SizedBox(height: Medidas.xs),
                          if (cifra != null)
                            FittedBox(fit: BoxFit.scaleDown, child: cifra),
                          texto,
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

/// Mientras se mira quién hay: el sitio de las [Cuadros], para que la hoja no salte al llegar.
class HuecosCuadros extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final enFilas = letraMuyGrande(context);
    Widget hueco(double alto) => Container(
      height: alto,
      decoration: BoxDecoration(
        color: Paleta.de(context).superficieAlta,
        borderRadius: BorderRadius.circular(Medidas.radioControl),
      ),
    );
    return enFilas
        ? Column(
            children: [
              hueco(Medidas.altoToque),
              const SizedBox(height: Medidas.xs),
              hueco(Medidas.altoToque),
            ],
          )
        : Row(
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: Medidas.s),
                Expanded(child: hueco(104)),
              ],
            ],
          );
  }
}

/// El título de la hoja y, a su derecha, lo que se puede hacer con lo que enseña.
class CabezaHoja extends StatelessWidget {
  const new({required this.titulo, super.key, this.accion});

  final String titulo;
  final Widget? accion;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: Medidas.altoToque),
    child: Row(
      children: [
        Expanded(child: TituloCerca(titulo: titulo)),
        if (accion != null) ...[const SizedBox(width: Medidas.s), accion!],
      ],
    ),
  );
}

/// «Todos ›», «Hasta 5 km ›», «Probar»: lo de la derecha del título.
class EnlaceCorto extends StatelessWidget {
  const new({
    required this.texto,
    required this.alPulsar,
    super.key,
    this.icono,
  });

  final String texto;
  final VoidCallback? alPulsar;

  /// Delante; sin él, una flecha detrás.
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    final color = Paleta.de(context).primarioTexto;
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Medidas.radioS),
        onTap: alPulsar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: Medidas.altoToque,
            minWidth: Medidas.altoToque,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icono != null) ...[
                Icon(icono, size: 20, color: color),
                const SizedBox(width: Medidas.xs),
              ],
              Text(
                texto,
                style: TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              if (icono == null)
                Icon(Icons.chevron_right, size: 22, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// Más lejos que esto, quien fue allí ya está en otra provincia: con un toque sería un error. Sigue en «Últimos destinos».
bool aMano(DestinoViaje destino, LatLng? yo) {
  final punto = destino.punto;
  return punto == null || yo == null || const Distance()(yo, punto) <= 100000;
}

/// Casa, Trabajo y el último destino, a un toque de Pedir. Al que le falta la dirección, se le pone.
class Atajos extends ConsumerWidget {
  const new({super.key, this.cerca, this.conductor});

  final LatLng? cerca;

  /// A quién se le pide primero.
  final Ficha? conductor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mios = ref.watch(misLugaresProvider).value ?? const MisLugares();
    final ultimo = mios.recientes.firstOrNull;
    return Cuadros([
      for (final clase in [ClaseLugar.casa, ClaseLugar.trabajo])
        if (mios.de(clase) case final g?)
          Cuadro(
            clave: 'acceso-${g.etiqueta}',
            icono: clase.icono,
            texto: g.etiqueta,
            ayuda: 'Pedir un viaje allí',
            alPulsar: () =>
                pedirA(context, ref, g.destino, conductor: conductor),
          )
        else
          Cuadro(
            clave: 'acceso-anadir-${clase.name}',
            icono: Icons.add,
            texto: clase.nombre,
            ayuda: 'Ponerle la dirección',
            alPulsar: () =>
                GuardarLugarPantalla.abrir(context, clase: clase, cerca: cerca),
          ),
      if (ultimo != null && aMano(ultimo, cerca))
        Cuadro(
          clave: 'pedir-otra-vez',
          icono: Icons.replay,
          texto: ultimo.texto.split(',').first,
          dicho: ultimo.texto,
          ayuda: 'Ir otra vez',
          alPulsar: () =>
              pedirA(context, ref, ultimo, otraVez: true, conductor: conductor),
        ),
    ]);
  }
}

/// Arriba del mapa: qué se pide. Siempre en el mismo sitio; al cambiar solo cambian la hoja y los puntos del mapa.
class SelectorServicio extends StatelessWidget {
  const new({
    required this.servicios,
    required this.elegido,
    required this.alElegir,
    super.key,
  });

  final List<Servicio> servicios;
  final Servicio elegido;
  final ValueChanged<Servicio> alElegir;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    final grande = letraMuyGrande(context);
    final opciones = [
      for (final s in servicios)
        _Opcion(s, elegida: s == elegido, alPulsar: () => alElegir(s)),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radio,
        boxShadow: p.sombraElevada,
      ),
      child: Material(
        color: p.superficie,
        shape: RoundedRectangleBorder(
          borderRadius: radio,
          side: BorderSide(color: p.borde),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(Medidas.xs),
          // Con la letra muy grande cada una ocupa lo suyo y la fila se desliza.
          child: grande
              ? SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: opciones),
                )
              : Row(children: [for (final o in opciones) Expanded(child: o)]),
        ),
      ),
    );
  }
}

class _Opcion extends StatelessWidget {
  const new(this.servicio, {required this.elegida, required this.alPulsar});

  final Servicio servicio;
  final bool elegida;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioControl);
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: elegida,
        child: Material(
          color: elegida ? p.primarioSuave : p.superficie,
          borderRadius: radio,
          child: InkWell(
            key: Key('servicio-${servicio.name}'),
            borderRadius: radio,
            onTap: alPulsar,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: Medidas.altoToque,
                minWidth: Medidas.altoToque,
              ),
              child: Padding(
                padding: const EdgeInsets.all(Medidas.xs),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      servicio.icono,
                      size: 24,
                      color: elegida ? p.primarioTexto : p.tenue,
                    ),
                    const SizedBox(height: Medidas.xxs),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        servicio.nombre,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: Letra.mini,
                          fontWeight: FontWeight.w700,
                          color: elegida ? p.primarioTexto : p.texto,
                        ),
                      ),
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
