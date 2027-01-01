/// Los textos de la ayuda «?», todos aquí y en los `guias_*.dart`: de estos mismos datos saldrá la guía en PDF. Sin
/// Flutter, para poder leerlos desde donde se genere el PDF.
///
/// Para dar ayuda a otra pantalla: se añade su [GuiaAyuda] en el archivo de su rol y en [guiasAyuda], y se pone en ella un
/// `BotonAyuda`.
library;

import 'package:soliciviajemoto/core/ayuda/guia.dart';
import 'package:soliciviajemoto/core/ayuda/guias_cliente.dart';
import 'package:soliciviajemoto/core/ayuda/guias_comunes.dart';
import 'package:soliciviajemoto/core/ayuda/guias_conductor.dart';

export 'package:soliciviajemoto/core/ayuda/guia.dart';
export 'package:soliciviajemoto/core/ayuda/guias_cliente.dart';
export 'package:soliciviajemoto/core/ayuda/guias_comunes.dart';
export 'package:soliciviajemoto/core/ayuda/guias_conductor.dart';

/// Todas, en el orden de la guía escrita.
const guiasAyuda = [
  guiaEntrada,
  guiaTipo,
  guiaTransporte,
  guiaUbicacionSinMapa,
  guiaUbicacion,
  guiaCalle,
  guiaInicioCliente,
  guiaInicioConPedido,
  guiaPunto,
  guiaCerca,
  guiaConductor,
  guiaBuscarLugar,
  guiaBuscarYPedir,
  guiaElegirPunto,
  guiaPedido,
  guiaDomicilio,
  guiaEspera,
  guiaOfertas,
  guiaViajeCliente,
  guiaDomicilioEnMarcha,
  guiaDomicilioRecibido,
  guiaMisConductores,
  guiaMisViajes,
  guiaBuscarConductor,
  guiaGuardados,
  guiaMisLugares,
  guiaGuardarLugar,
  guiaPerfilCliente,
  guiaInicioConductor,
  guiaSolicitudes,
  guiaOfertar,
  guiaOfertaEnviada,
  guiaViajeConductor,
  guiaDomicilioConductor,
  guiaEntregar,
  guiaDomicilioCuentas,
  guiaPedirAyuda,
  guiaAyudaEnCamino,
  guiaAyudar,
  guiaMiDia,
  guiaPerfilConductor,
  guiaFicha,
  guiaTarifa,
  guiaNivel,
  guiaPlan,
  guiaPagar,
  guiaFormas,
  guiaResumen,
  guiaRellenar,
  guiaOtroTelefono,
  guiaCodigo,
  guiaPagarSinRed,
  guiaAvisar,
  guiaNoSe,
  guiaConfirmar,
  guiaNumeroPago,
  guiaBuscarPago,
  guiaSms,
  guiaMisPagos,
  guiaAyudaPago,
  guiaNumero,
  guiaInvitar,
  guiaPonerCodigo,
  guiaBorrarCuenta,
  guiaViajePasado,
  guiaSinConexion,
  guiaPausa,
  guiaActualizar,
  guiaPasarApp,
  guiaNegocios,
  guiaNegocio,
  guiaPonerNegocio,
  guiaMiNegocio,
  guiaMisArticulos,
  guiaArticulo,
  guiaOferta,
  guiaCerrarNegocio,
  guiaCatalogo,
  guiaMiLista,
  guiaActividades,
  guiaActividad,
  guiaProponer,
  guiaPropuesta,
];
