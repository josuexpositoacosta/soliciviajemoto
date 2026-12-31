import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/negocios/mi_negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Traer un negocio y lo que se hace con él: lo mismo en su ficha y en la hoja del inicio.
mixin FichaDeNegocio<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// Lo que ya se sabía de él.
  Negocio get negocio;

  /// La abre su dueño: no cuenta como visita.
  bool get mia => false;

  Negocio? ficha;

  /// Lo que se ve es lo guardado, de entonces.
  DateTime? de;
  bool cargando = true;
  bool borrado = false;
  Object? fallo;

  void apuntar(String que) {
    if (mia) return;
    unawaited(ref.read(porMandarProvider).apuntar(negocio.id, que));
  }

  /// Sin internet, la guardada de los últimos 7 días.
  Future<void> cargar() async {
    await null;
    if (!mounted) return;
    setState(() {
      cargando = true;
      fallo = null;
    });
    final id = negocio.id;
    final guardados = ref.read(negociosGuardadosProvider);
    try {
      final r = await ref.read(negociosRepositorioProvider).ficha(id);
      if (!mounted) return;
      final nueva = Negocio.leer(r);
      setState(() {
        cargando = false;
        ficha = nueva;
        de = null;
      });
      if (nueva != null) await guardados.guardarFicha(id, r);
    } on Exception catch (e) {
      if (!mounted) return;
      ref.read(funcionesProvider.notifier).siSeApago(e);
      if (e is PostgrestException && e.code == 'PT404') {
        setState(() {
          cargando = false;
          borrado = true;
        });
        unawaited(ref.read(misNegociosProvider.notifier).yaNoEsta(id));
        return guardados.guardarFicha(id, null);
      }
      final g = sinRedPara(e) ? await guardados.ficha(id) : null;
      if (!mounted) return;
      setState(() {
        cargando = false;
        fallo = e;
        if (g == null) return;
        ficha = Negocio.leer(g.ficha);
        de = g.en;
      });
    }
  }

  /// Pide quien va de cliente, si el negocio los hace y están encendidos. Solo al construir.
  bool get conDomicilio =>
      (ficha?.domicilios ?? false) &&
      ref.watch(funcionesProvider.select((f) => f.domicilio != null)) &&
      ref.watch(perfilProvider.select((v) => v.value?.rol != Rol.conductor));

  void llamar(String numero) {
    abrirFuera(
      context,
      ref.read(telefonoProvider).llamar(numero),
      siNo: 'No se pudo abrir. Marca tú al $numero.',
    ).ignore();
    apuntar('llamada');
  }

  void escribirWhatsapp(String numero) {
    abrirFuera(
      context,
      ref
          .read(telefonoProvider)
          .whatsapp(
            numero,
            'Hola, vi tu negocio «${(ficha ?? negocio).nombre}» en SoliciViajeMoto. ¿Me puedes dar información?',
          ),
      siNo: 'No se pudo abrir WhatsApp. Su número es el $numero.',
    ).ignore();
    apuntar('llamada');
  }

  void comoLlegar(Negocio n) => abrirFuera(
    context,
    ref.read(telefonoProvider).mapa(n.punto, n.nombre),
    siNo: 'No hay ninguna app de mapas.',
  ).ignore();

  /// Un domicilio con la recogida puesta en el negocio. Lo demás lo dice quien pide.
  void pedirDomicilio(Negocio n) => pedirCon(
    context,
    ref,
    (b) => b
      ..pideDomicilio = true
      ..recogerEn(n.punto, direccion: n.direccion)
      ..referencia = n.nombre,
  );
}

/// Un botón redondo con su palabra debajo.
class AccionNegocio extends StatelessWidget {
  const new({
    required this.icono,
    required this.texto,
    required this.alPulsar,
    super.key,
    this.tono = TonoRedondo.tonal,
  });

  final IconData icono;
  final String texto;
  final VoidCallback alPulsar;
  final TonoRedondo tono;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      BotonRedondo(
        icono: icono,
        descripcion: texto,
        grande: true,
        tono: tono,
        alPulsar: alPulsar,
      ),
      const SizedBox(height: Medidas.xs),
      ExcludeSemantics(
        child: Text(
          texto,
          style: const TextStyle(
            fontSize: Letra.pequeno,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}
