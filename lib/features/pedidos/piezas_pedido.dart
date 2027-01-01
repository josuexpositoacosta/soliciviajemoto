import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/toque_seguido.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';

/// Donde se lee o se elige la hora de una recogida, si el teléfono marca otra que la de Cuba. null si marca la misma.
Nota? notaHoraCuba(DateTime ahora) {
  final minutos = adelantoDelTelefono(ahora);
  if (minutos.abs() < 2) return null;
  final va = switch (minutos) {
    >= 58 && <= 62 => 'va 1 hora adelantado',
    >= -62 && <= -58 => 'va 1 hora atrasado',
    _ => 'marca otra',
  };
  return Nota(
    key: const Key('hora-de-cuba'),
    texto: 'Las horas son las de Cuba. Tu teléfono $va.',
    icono: Icons.schedule,
    tono: TonoNota.aviso,
  );
}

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
    final texto = sinPuntoDoble(this.texto);
    if (tono case final tono?) return _enCaja(tono, texto, p);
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

  Widget _enCaja(TonoNota tono, String texto, Paleta p) {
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

/// Pregunta antes de algo que no se deshace. true si se confirma. Con [noPrimero], el «no» va arriba y es el botón
/// principal: para lo que no puede salir de tocar sin mirar.
Future<bool> confirmar(
  BuildContext context, {
  required String titulo,
  required String detalle,
  required String si,
  required String no,
  bool peligro = true,
  bool noPrimero = false,
  IconData? icono,
}) async {
  final respuesta = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => SinToqueSeguido(
      child: SingleChildScrollView(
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
            if (!noPrimero)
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
              tipo: noPrimero ? TipoBoton.primario : TipoBoton.tonal,
              alPulsar: () => Navigator.of(context).pop(false),
            ),
            if (noPrimero)
              Boton(
                key: const Key('confirmar-si'),
                texto: si,
                icono: icono,
                tipo: peligro ? TipoBoton.peligro : TipoBoton.primario,
                alPulsar: () => Navigator.of(context).pop(true),
              ),
            SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    ),
  );
  return respuesta ?? false;
}
