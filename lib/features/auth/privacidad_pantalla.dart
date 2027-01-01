import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';

/// «Privacidad»: lo que hace la app con los datos, sin internet. Si cambia un plazo en control o lo que se guarda, cambia
/// aquí (docs/03-datos.md).
class PrivacidadPantalla extends StatelessWidget {
  const new({super.key});

  /// Sin ruta propia: se abre también sin sesión.
  static void abrir(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const PrivacidadPantalla()))
      .ignore();

  static const _partes = [
    (
      'privacidad-que',
      'Qué guardamos',
      [
        'Tu nombre, correo y foto de Google.',
        'Tu teléfono, si lo pones.',
        'Dónde estás mientras usas la app. Si conduces, también con la app escondida mientras estás disponible.',
        'Tus pedidos y viajes, y a quién llamas o escribes desde la app.',
        'El modelo de tu teléfono, la versión de la app y cuándo la abres.',
        'Si conduces: tu transporte, tu chapa y los pagos de tu plan. El SMS del pago, solo si lo permites en ese momento.',
        'Lo que escribas en un domicilio (también quién lo recibe), un negocio, una actividad o una denuncia.',
        'Tu casa, tu trabajo y tus lugares guardados no salen de tu teléfono.',
      ],
    ),
    (
      'privacidad-quien',
      'Quién lo ve',
      [
        'El conductor que elijas: tu nombre, tu teléfono y tu viaje.',
        'Los conductores cercanos: lo que pides, tu referencia y tu nota, sin tu nombre ni tu teléfono.',
        'Si conduces, los clientes ven tu transporte y dónde andas; tu nombre y tu teléfono, con un viaje o si los enseñas en tu ficha.',
        'Quienes administran la app, para ayudar, cobrar y revisar denuncias.',
        'Google, para que entres con tu cuenta. El servidor de la app está en internet.',
        'No vendemos tus datos.',
      ],
    ),
    (
      'privacidad-cuanto',
      'Cuánto tiempo',
      [
        'Tu cuenta: hasta que la borres.',
        'Pedidos y viajes: 12 meses.',
        'Tu última ubicación: se borra tras 30 días sin usar la app.',
        'Cuándo abres la app: 90 días.',
        'A quién llamaste: 13 meses.',
        'Pagos del plan: 5 años.',
      ],
    ),
    (
      'privacidad-borrar',
      'Borrar tu cuenta',
      [
        'En Perfil, «Borrar mi cuenta».',
        // Tal cual en docs/03-datos.md.
        'Al borrar tu cuenta se borran tus datos al momento. Solo guardamos durante 90 días, por seguridad, quién llevó a quién en tus viajes: nombre, teléfono, chapa, fecha y si el viaje se hizo o se canceló. Nadie lo ve en la app, solo lo consultamos si pasa algo serio, y después se borra solo.',
        'De los pagos queda el importe, la fecha y el número, sin tu nombre. Si condujiste, también una marca cifrada de que ya tuviste tus días gratis.',
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) => PantallaConPie(
    cabecera: const Cabecera(titulo: 'Privacidad'),
    pie: const [],
    cuerpo: [
      for (final (clave, titulo, lineas) in _partes) ...[
        Column(
          key: Key(clave),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                titulo,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final linea in lineas) ...[
              const SizedBox(height: Medidas.s),
              Text(linea, style: const TextStyle(fontSize: Letra.cuerpo)),
            ],
          ],
        ),
        const SizedBox(height: Medidas.l),
      ],
    ],
  );
}
