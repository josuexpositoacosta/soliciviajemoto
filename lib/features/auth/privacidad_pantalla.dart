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
        'Tu teléfono. Si no conduces, solo si lo pones.',
        'Dónde estás cuando usas la app. Si conduces, también con la app escondida mientras estás disponible o vas a ayudar a otro.',
        'Tus pedidos y viajes, qué conductores guardas y a quién invitas.',
        'A qué conductor tocas para llamarle o escribirle, no lo que hablan.',
        'El modelo de tu teléfono, un código que lo distingue, la versión de la app y cuándo la abres.',
        'Si conduces: tu transporte, tu chapa y los pagos de tu plan. Del SMS del pago, si lo permites, solo sus datos, no el mensaje.',
        'Lo que escribas o pongas en un pedido, un domicilio (también quién lo recibe), un negocio y sus fotos, una actividad, una denuncia o una ayuda.',
        'Tu casa, tu trabajo y tus lugares guardados se quedan en tu teléfono. Si pides ir a uno, ese sitio va en el pedido.',
      ],
    ),
    (
      'privacidad-quien',
      'Quién lo ve',
      [
        'El conductor que elijas: tu nombre, tu viaje y, hasta que acabe, tu teléfono. En un domicilio, también el nombre y el teléfono de quien recibe.',
        'Los conductores cercanos: lo que pides y más o menos dónde, sin tu nombre ni tu teléfono.',
        'Si conduces, quien usa la app ve tu transporte y más o menos dónde andas. Tu nombre, si das un precio o activas tu ficha.',
        'Tu teléfono de conductor: los clientes que te eligieron o te guardaron, también después del viaje, y todos si lo enseñas en tu ficha. Tu chapa, quien te elige, o todos si la enseñas.',
        'Quien te elige te ve venir en su mapa.',
        'Si pides ayuda en el camino: los conductores cercanos ven tu transporte, lo que escribes y más o menos dónde estás. Con quien va a ayudarte se ven el nombre, el teléfono y el sitio.',
        'Tu negocio es público: su teléfono, su dirección, sus fotos y lo que vende.',
        'Si invitas a alguien, cada uno ve el primer nombre del otro, y tú, si ya cuenta.',
        'Quienes administran la app ven lo que guardamos, para ayudar, cobrar y revisar. Solo ellos ven quién denuncia o propone una actividad.',
        'Google: que entras con tu cuenta y, si los avisos están encendidos, a qué teléfono van y de qué tipo son, sin nombres ni sitios. Si es de un pago, hasta qué día llega tu plan.',
        'Supabase, la empresa donde está el servidor de la app.',
        'No vendemos tus datos.',
      ],
    ),
    (
      'privacidad-cuanto',
      'Cuánto tiempo',
      [
        'Son los plazos de esta versión. Quien administra la app puede cambiarlos.',
        'Tu cuenta: hasta que la borres.',
        'Pedidos y viajes: hasta 12 meses.',
        'Quién recibe un domicilio: hasta 7 días después de cerrarse.',
        'Tu última ubicación: hasta 30 días después de dejar de usar la app.',
        'Cuándo y dónde abriste la app, pediste o diste un precio: hasta 90 días.',
        'A qué conductor tocaste para llamarle o escribirle: hasta 13 meses.',
        'Un teléfono que ya no usas: hasta 12 meses. El de tu plan, mientras tengas cuenta.',
        'Ayudas entre conductores: hasta 90 días. Dónde estabas y qué escribiste, un día.',
        'Tu negocio y sus fotos: hasta que lo borres, o hasta 12 meses después de vencer.',
        'Denuncias: hasta 12 meses después de revisarlas.',
        'Pagos del plan: hasta 5 años. Después quedan sin tu nombre.',
        'Si debes un pago o hay algo tuyo por revisar, se guarda hasta que se resuelva.',
      ],
    ),
    (
      'privacidad-borrar',
      'Borrar tu cuenta',
      [
        'En Perfil, «Borrar mi cuenta».',
        // Como en docs/03-datos.md.
        'Al borrar tu cuenta se borran tus datos al momento. Solo guardamos hasta 90 días, por seguridad, quién llevó a quién en tus viajes: nombre, teléfono, chapa, fecha y si el viaje se hizo o se canceló. Nadie lo ve en la app, solo lo consultamos si pasa algo serio, y después se borra solo.',
        'Sin tu nombre quedan los pagos (importe, fecha y número), los viajes que llevaste a otros y las actividades que propusiste. Si condujiste, también una marca cifrada de que ya tuviste tus días gratis.',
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
