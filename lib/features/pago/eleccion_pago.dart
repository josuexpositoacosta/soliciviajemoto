/// Con qué banco y de qué forma paga, y por qué paso iba en Transfermóvil. Se guarda para la próxima vez; de la tarjeta, nada.
library;

enum FormaPago { app, codigo }

class EleccionPago {
  const new({
    this.banco,
    this.forma,
    this.ficha,
    this.paso = 0,
    this.pidioAvisos = false,
  });

  factory desde(Map<String, dynamic>? f) {
    final paso = f?['paso'];
    return EleccionPago(
      banco: f?['banco'] is String ? f!['banco'] as String : null,
      forma: FormaPago.values.asNameMap()[f?['forma']],
      ficha: f?['ficha'] is String ? f!['ficha'] as String : null,
      paso: paso is int && paso > 0 ? paso : 0,
      pidioAvisos: f?['pidio_avisos'] == true,
    );
  }

  /// `PasosBanco.banco`.
  final String? banco;
  final FormaPago? forma;

  /// De qué pago es [paso]. Con otro, se empieza por el primero.
  final String? ficha;

  /// Desde 0.
  final int paso;

  /// Ya se le pidió permiso para los avisos: no se insiste.
  final bool pidioAvisos;

  Map<String, dynamic> aMapa() => {
    'banco': ?banco,
    'forma': ?forma?.name,
    'ficha': ?ficha,
    'paso': paso,
    'pidio_avisos': pidioAvisos,
  };

  EleccionPago conBanco(String nuevo) => EleccionPago(
    banco: nuevo,
    forma: forma,
    ficha: ficha,
    pidioAvisos: pidioAvisos,
  );

  EleccionPago conForma(FormaPago nueva) => EleccionPago(
    banco: banco,
    forma: nueva,
    ficha: ficha,
    paso: paso,
    pidioAvisos: pidioAvisos,
  );

  EleccionPago enPaso(int nuevo, String? deFicha) => EleccionPago(
    banco: banco,
    forma: forma,
    ficha: deFicha,
    paso: nuevo,
    pidioAvisos: pidioAvisos,
  );

  EleccionPago conPermisoPedido() => EleccionPago(
    banco: banco,
    forma: forma,
    ficha: ficha,
    paso: paso,
    pidioAvisos: true,
  );
}
