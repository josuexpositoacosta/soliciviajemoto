import 'package:flutter_riverpod/flutter_riverpod.dart';

/// La hora del teléfono. En las pruebas se sustituye por un reloj que se puede adelantar.
final relojProvider = Provider<DateTime Function()>((ref) => DateTime.now);
