import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';

/// Cómo suena una [Nota]. Sin tono, es texto suelto; con tono, va en su caja de color.
enum TonoNota { aviso, exito, error }

/// Aviso de una línea o varias con icono: lo que falló o lo que conviene saber.
class Nota extends StatelessWidget {
  const new({
    required this.texto,
    required this.icono,
    super.key,
    this.error = false,
    this.tono,
  });

  final String texto;
  final IconData icono;
  final bool error;
  final TonoNota? tono;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    if (tono case final tono?) return _enCaja(tono, p);
    return Semantics(
      liveRegion: error,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 18, color: error ? p.peligro : p.tenue),
          const SizedBox(width: Medidas.s),
          Expanded(
            child: Text(
              texto,
              style: TextStyle(
                fontSize: Letra.pequeno,
                color: error ? p.peligro : p.tenue,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _enCaja(TonoNota tono, Paleta p) {
    final (fondo, frente) = switch (tono) {
      TonoNota.aviso => (p.primarioSuave, p.primarioTexto),
      TonoNota.exito => (p.exitoSuave, p.exito),
      TonoNota.error => (p.peligroSuave, p.peligro),
    };
    return Semantics(
      container: true,
      liveRegion: tono == TonoNota.error,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fondo,
          borderRadius: BorderRadius.circular(Medidas.radioControl),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Medidas.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icono, size: 20, color: frente),
              const SizedBox(width: Medidas.s),
              Expanded(
                child: Text(
                  texto,
                  style: TextStyle(
                    fontSize: Letra.pequeno,
                    fontWeight: FontWeight.w600,
                    color: p.texto,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Qué pasa al pedirle a uno: lo ve antes, pero después lo ven todos. Se dice siempre antes de pedir.
class NotaPrimero extends StatelessWidget {
  const new({required this.nombre, super.key});

  final String nombre;

  @override
  Widget build(BuildContext context) => Nota(
    key: const Key('lo-ve-primero'),
    texto:
        '${primerNombre(nombre)} lo ve 1 minuto antes. Después lo ven todos los conductores cercanos: te mandan su precio y '
        'tú eliges.',
    icono: Icons.timer,
  );
}

/// Etiqueta de un grupo de opciones, igual que la de un campo.
class EtiquetaGrupo extends StatelessWidget {
  const new(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) => Text(
    texto,
    style: TextStyle(
      fontSize: Letra.pequeno,
      fontWeight: FontWeight.w600,
      color: Paleta.de(context).tenue,
    ),
  );
}

/// Acción de texto con icono, en amarillo («Añadir nota…») o, con [peligro], en rojo: fila entera de 48 dp.
class EnlaceAccion extends StatelessWidget {
  const new({
    required this.texto,
    required this.icono,
    required this.alPulsar,
    super.key,
    this.peligro = false,
  });

  final String texto;
  final IconData icono;
  final VoidCallback? alPulsar;
  final bool peligro;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final color = peligro ? p.peligro : p.primarioTexto;
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Medidas.radioS),
        onTap: alPulsar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Medidas.altoToque),
          child: Row(
            children: [
              Icon(icono, size: 22, color: color),
              const SizedBox(width: Medidas.s),
              Expanded(
                child: Text(
                  texto,
                  style: TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una opción con su explicación, que lleva a otra parte: «Cambiar el pedido · Se cierra este y se abre otro igual».
class FilaOpcion extends StatelessWidget {
  const new({
    required this.icono,
    required this.titulo,
    required this.detalle,
    required this.alPulsar,
    super.key,
    this.tono = Tono.neutro,
  });

  final IconData icono;
  final String titulo;
  final String detalle;
  final VoidCallback alPulsar;
  final Tono tono;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Medidas.radioS),
        onTap: alPulsar,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Medidas.s),
          child: Row(
            children: [
              IconoCirculo(icono: icono, tono: tono),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: const TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: Medidas.xxs),
                    Text(
                      detalle,
                      style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: p.tenue),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hoja desde abajo con título y [pie] siempre a la vista: si no cabe, se desplaza lo de en medio. En horizontal, todo.
Future<T?> abrirHoja<T>(
  BuildContext context, {
  required String titulo,
  required Widget Function(BuildContext context, StateSetter poner) cuerpo,
  required List<Widget> Function(BuildContext context) pie,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => StatefulBuilder(
    builder: (context, poner) {
      final baja = PantallaConPie.esBaja(context);
      final medio = cuerpo(context, poner);
      final hoja = Hoja(
        separacion: Medidas.sm,
        children: [
          Semantics(
            header: true,
            child: Text(titulo, style: Theme.of(context).textTheme.titleLarge),
          ),
          if (baja)
            medio
          else
            Flexible(child: SingleChildScrollView(child: medio)),
          ...pie(context),
          SizedBox(height: MediaQuery.paddingOf(context).bottom),
        ],
      );
      return Padding(
        // Por encima del teclado.
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: baja ? SingleChildScrollView(child: hoja) : hoja,
      );
    },
  ),
);

/// Pregunta antes de algo que no se deshace. true si se confirma.
Future<bool> confirmar(
  BuildContext context, {
  required String titulo,
  required String detalle,
  required String si,
  required String no,
  bool peligro = true,
  IconData? icono,
}) async {
  final respuesta = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => SingleChildScrollView(
      child: Hoja(
        children: [
          Text(titulo, style: Theme.of(context).textTheme.titleLarge),
          Text(
            detalle,
            style: TextStyle(
              fontSize: Letra.cuerpo,
              color: Paleta.de(context).tenue,
            ),
          ),
          Boton(
            key: const Key('confirmar-si'),
            texto: si,
            icono: icono,
            tipo: peligro ? TipoBoton.peligro : TipoBoton.primario,
            alPulsar: () => Navigator.of(context).pop(true),
          ),
          Boton(
            key: const Key('confirmar-no'),
            texto: no,
            tipo: TipoBoton.tonal,
            alPulsar: () => Navigator.of(context).pop(false),
          ),
          SizedBox(height: MediaQuery.paddingOf(context).bottom),
        ],
      ),
    ),
  );
  return respuesta ?? false;
}
