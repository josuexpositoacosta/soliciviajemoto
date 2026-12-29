/// Los iconos que el servidor nombra con una clave, y los siete dibujos propios aprobados (docs/17).
library;

import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/ui/dibujos.dart';

/// La clave de «Otros»: también la de cualquiera que esta app no conozca.
const claveOtros = 'otros';

/// Para las fichas de control: categorías, tipos de cosa, de ayuda y de actividad.
const iconosClave = <String, IconData>{
  claveOtros: Icons.category,
  // Domicilio
  'comida': Icons.restaurant,
  'medicina': Icons.medication,
  'papeles': Icons.description,
  'paquete': Icons.inventory_2,
  'dinero': Icons.payments,
  'fuego': Icons.local_fire_department,
  'animales': Icons.pets,
  'ropa': Icons.checkroom,
  'regalo': Icons.card_giftcard,
  'flores': Icons.local_florist,
  // Auxilio y emergencias
  'ponche': Icons.tire_repair,
  'gasolina': Icons.local_gas_station,
  'averia': Icons.car_crash,
  'remolque': Icons.rv_hookup,
  'bateria': Icons.battery_charging_full,
  'policia': Icons.local_police,
  'bomberos': Icons.fire_truck,
  'ambulancia': Icons.local_hospital,
  // Actividades
  'musica': Icons.music_note,
  'feria': Icons.festival,
  'deporte': Icons.sports_baseball,
  'fiesta': Icons.celebration,
  // Negocios
  'mecanico': Icons.build,
  'ponchera': Icons.tire_repair,
  'piezas': Icons.settings,
  'combustible': Icons.oil_barrel,
  'tienda': Icons.storefront,
  'mipyme': Icons.store,
  'mercado': Icons.shopping_basket,
  'panaderia': Icons.bakery_dining,
  'cafeteria': Icons.local_cafe,
  'farmacia': Icons.local_pharmacy,
  'salud': Icons.health_and_safety,
  'ferreteria': Icons.hardware,
  'construccion': Icons.construction,
  'electricidad': Icons.electrical_services,
  'electronica': Icons.devices,
  'celulares': Icons.smartphone,
  'muebles': Icons.chair,
  'belleza': Icons.spa,
  'barberia': Icons.content_cut,
  'lavado': Icons.local_car_wash,
  'hospedaje': Icons.hotel,
  'moto': Icons.two_wheeler,
  'bicicleta': Icons.pedal_bike,
  'carro': Icons.directions_car,
  'agua': Icons.water_drop,
  // Denuncias de un negocio
  'sitio': Icons.wrong_location,
  'telefono': Icons.phone_disabled,
  'prohibido': Icons.gpp_bad,
};

IconData iconoDeClave(String? clave) =>
    iconosClave[clave] ?? iconosClave[claveOtros]!;

/// Los dibujos propios, sacados del lienzo de la ola 8 (caja de 24). Siempre con su palabra al lado.
enum IconoPropio {
  /// «Recoger».
  recoger(
    'M8 1.5H17Q18 1.5 18 2.5V11Q18 12 17 12H8Q7 12 7 11V2.5Q7 1.5 8 1.5ZM11.2 1.5Q10.8 1.5 10.8 1.9V5.3Q10.8 5.7 11.2 5.7H13.8Q14.2 5.7 14.2 5.3V1.9Q14.2 1.5 13.8 1.5ZM1.5 14H5V22.5H1.5ZM6.5 14H11L14.5 15.6C15.5 16.1 15.2 17.6 14 17.6H11.2V18.6H15.2L20.3 16.3C21.9 15.6 22.9 17.5 21.5 18.5L15 22.5L6.5 20.6Z',
  ),

  /// «Llevar el dinero».
  llevarDinero(
    'M5.3 2.5H19.7Q21 2.5 21 3.8V10.7Q21 12 19.7 12H5.3Q4 12 4 10.7V3.8Q4 2.5 5.3 2.5ZM12.5 4.95C11.23 4.95 10.2 5.98 10.2 7.25C10.2 8.52 11.23 9.55 12.5 9.55C13.77 9.55 14.8 8.52 14.8 7.25C14.8 5.98 13.77 4.95 12.5 4.95ZM7 6.45C6.56 6.45 6.2 6.81 6.2 7.25C6.2 7.69 6.56 8.05 7 8.05C7.44 8.05 7.8 7.69 7.8 7.25C7.8 6.81 7.44 6.45 7 6.45ZM18 6.45C17.56 6.45 17.2 6.81 17.2 7.25C17.2 7.69 17.56 8.05 18 8.05C18.44 8.05 18.8 7.69 18.8 7.25C18.8 6.81 18.44 6.45 18 6.45ZM1.5 14H5V22.5H1.5ZM6.5 14H11L14.5 15.6C15.5 16.1 15.2 17.6 14 17.6H11.2V18.6H15.2L20.3 16.3C21.9 15.6 22.9 17.5 21.5 18.5L15 22.5L6.5 20.6Z',
  ),

  /// «Código».
  codigo(
    'M3.5 6H20.5Q22.5 6 22.5 8V16Q22.5 18 20.5 18H3.5Q1.5 18 1.5 16V8Q1.5 6 3.5 6ZM4.1 8Q3.5 8 3.5 8.6V15.4Q3.5 16 4.1 16H19.9Q20.5 16 20.5 15.4V8.6Q20.5 8 19.9 8ZM6.3 10.75C6.99 10.75 7.55 11.31 7.55 12C7.55 12.69 6.99 13.25 6.3 13.25C5.61 13.25 5.05 12.69 5.05 12C5.05 11.31 5.61 10.75 6.3 10.75ZM10.1 10.75C10.79 10.75 11.35 11.31 11.35 12C11.35 12.69 10.79 13.25 10.1 13.25C9.41 13.25 8.85 12.69 8.85 12C8.85 11.31 9.41 10.75 10.1 10.75ZM13.9 10.75C14.59 10.75 15.15 11.31 15.15 12C15.15 12.69 14.59 13.25 13.9 13.25C13.21 13.25 12.65 12.69 12.65 12C12.65 11.31 13.21 10.75 13.9 10.75ZM17.7 10.75C18.39 10.75 18.95 11.31 18.95 12C18.95 12.69 18.39 13.25 17.7 13.25C17.01 13.25 16.45 12.69 16.45 12C16.45 11.31 17.01 10.75 17.7 10.75Z',
  ),

  /// «Oculto».
  oculto(
    'M11.5 2H20Q22 2 22 4V12.5L18.8 15.7L8.3 5.2ZM17.5 5A1.5 1.5 0 1 0 17.5 8A1.5 1.5 0 1 0 17.5 5ZM5.6 7.9L16.1 18.4L12.5 22L2 11.5ZM2.2 3.6L3.6 2.2L21.8 20.4L20.4 21.8Z',
  ),

  /// «Mandar la lista».
  mandarLista(
    'M2.6 4H14.4Q15 4 15 4.6V5.6Q15 6.2 14.4 6.2H2.6Q2 6.2 2 5.6V4.6Q2 4 2.6 4ZM2.6 9H14.4Q15 9 15 9.6V10.6Q15 11.2 14.4 11.2H2.6Q2 11.2 2 10.6V9.6Q2 9 2.6 9ZM2.6 14H9.4Q10 14 10 14.6V15.6Q10 16.2 9.4 16.2H2.6Q2 16.2 2 15.6V14.6Q2 14 2.6 14ZM12 15.4L17.2 15.4L17.2 12.2L22.6 16.5L17.2 20.8L17.2 17.6L12 17.6Z',
  ),

  /// «Sigue abierto».
  sigueAbierto(
    'M9.5 1.5Q11 1.5 11 3V3.7C13.9 4.4 15.5 6.8 15.5 9.8V10.3C12.3 11 10 13.7 10 17H2V15.5L3.5 14V9.8C3.5 6.8 5.1 4.4 8 3.7V3Q8 1.5 9.5 1.5ZM7.6 18.2H10.2C10.4 19 10.7 19.7 11.1 20.3Q10.5 20.7 9.8 20.7Q7.6 20.6 7.6 18.2ZM17 11.5C20.04 11.5 22.5 13.96 22.5 17C22.5 20.04 20.04 22.5 17 22.5C13.96 22.5 11.5 20.04 11.5 17C11.5 13.96 13.96 11.5 17 11.5ZM16.1 13.6V17.6L19 19.4L19.8 18.1L17.6 16.8V13.6Z',
  ),

  /// «Volver al pago».
  volverAlPago(
    'M3.4 12H20.6Q22 12 22 13.4V20.6Q22 22 20.6 22H3.4Q2 22 2 20.6V13.4Q2 12 3.4 12ZM12 14.6C10.67 14.6 9.6 15.67 9.6 17C9.6 18.33 10.67 19.4 12 19.4C13.33 19.4 14.4 18.33 14.4 17C14.4 15.67 13.33 14.6 12 14.6ZM5.4 16.2C4.96 16.2 4.6 16.56 4.6 17C4.6 17.44 4.96 17.8 5.4 17.8C5.84 17.8 6.2 17.44 6.2 17C6.2 16.56 5.84 16.2 5.4 16.2ZM18.6 16.2C18.16 16.2 17.8 16.56 17.8 17C17.8 17.44 18.16 17.8 18.6 17.8C19.04 17.8 19.4 17.44 19.4 17C19.4 16.56 19.04 16.2 18.6 16.2ZM2.5 5.8L8 1.5L8 10.1ZM7 4.6H14.5C18 4.6 20.5 6.9 20.5 10.2H18.1C18.1 8.2 16.6 7 14.5 7H7Z',
  );

  new(this.trazado);

  final String trazado;
}

/// Un [IconoPropio] donde iría un `Icon`: sin [lado] ni [color], los que ponga el tema de iconos.
class DibujoPropio extends StatelessWidget {
  const new(this.icono, {super.key, this.lado, this.color});

  final IconoPropio icono;
  final double? lado;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tema = IconTheme.of(context);
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(lado ?? tema.size ?? 24),
        painter: _Pintor(icono, color ?? tema.color ?? Colors.black),
      ),
    );
  }
}

class _Pintor extends CustomPainter {
  new(this.icono, this.color);

  final IconoPropio icono;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / 24)
      ..drawPath(trazadoSvg(icono.trazado), Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _Pintor old) =>
      old.icono != icono || old.color != color;
}
