/// Vigila que no aparezca una lista que pueda crecer sin «ListaPorPartes» (regla: solo se construye lo que se ve).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Lo que cada archivo recorre para poner piezas seguidas, y por qué no hace falta «ListaPorPartes».
const recorridos = <String, Set<String>>{
  // Pasos de una guía.
  'lib/core/ayuda/capa_ayuda.dart': {'guia.pasos'},
  // Marcas del mapa.
  'lib/core/mapa/motor_mapa.dart': {'d.marcadores'},
  // Puntos de un trazo.
  'lib/core/mapa/trazo.dart': {'puntos'},
  // Destinos de la barra.
  'lib/core/ui/barra.dart': {'destinos.indexed'},
  // Pasos del viaje.
  'lib/core/ui/estado_viaje.dart': {'acciones', 'pasos.indexed'},
  // «ListaFilas», solo para listas cortas y fijas.
  'lib/core/ui/fila.dart': {'filas.indexed'},
  // Los trozos fijos de una hoja: lo que puede crecer va en «FilasDeHoja».
  'lib/core/ui/mapa_con_hoja.dart': {'hijos.indexed', 'trozos'},
  // Opciones y pasos.
  'lib/core/ui/piezas.dart': {
    'chips.indexed',
    'opciones',
    'var i = 1; i <= total; i++',
  },
  // Archivos y parches: no son filas.
  'lib/features/actualizar/actualizar_control.dart': {'[…]', 'i.parches'},
  // Lo que se guarda y los textos fijos: no son filas.
  'lib/features/auxilio/ayuda_pantalla.dart': {
    '_frases',
    'var i = 0; i < tipos.length; i += columnas',
    'var j = i; j < i + columnas; j++',
  },
  // Los números de emergencia: los pone control, muy pocos.
  'lib/features/auxilio/piezas_auxilio.dart': {
    'ref.watch(listasAuxilioProvider).emergencias',
  },
  // Filtros fijos.
  'lib/features/cerca/filtros_cerca.dart': {
    'filtro.paradas.reversed',
    'TipoTransporte.values',
    'tipos',
  },
  // Botones de una tarjeta.
  'lib/features/conductores/acciones_conductor.dart': {'redondos'},
  // Cruza datos; las filas van por partes.
  'lib/features/conductores/buscar_conductor_pantalla.dart': {
    '[…]',
    '_delServidor ?? const <Ficha>[]',
    'buscarPorNombre(_texto, lista, (g) => g.nombre)',
    'cerca?.buscar(_texto, ahora: ahora) ?? const <ConductorCerca>[]',
    'cerca?.vistos( ahora: ahora, filtro: const FiltroCerca(metros: FiltroCerca.sinTope), ) ?? const <ConductorCerca>[]',
    'lista',
    'servidor.values',
  },
  // Las novedades: tres como mucho, en una hoja corta.
  'lib/features/funciones/tira_novedades.dart': {'destinos', 'textos'},
  // Qué se borra y qué se queda: textos fijos.
  'lib/features/perfil/borrar_cuenta_pantalla.dart': {'[…]'},
  // Privacidad: textos fijos.
  'lib/features/auth/privacidad_pantalla.dart': {'_partes', 'lineas'},
  // Los tres niveles.
  'lib/features/niveles/nivel_pantalla.dart': {'var n = 1; n <= 3; n++'},
  // Cuadros de la hoja: tres, o los tipos de domicilio (12 como mucho, lo limita el servidor); y los servicios, tres.
  'lib/features/inicio/piezas_inicio.dart': {
    '[…]',
    'cuadros.indexed',
    'opciones',
    'servicios',
    'var i = 0; i < 3; i++',
    'var i = 0; i < cuadros.length; i += _porFila',
    'var j = i; j < i + _porFila; j++',
  },
  // Datos para el mapa, los tres primeros, los tipos de domicilio y dos categorías de negocio.
  'lib/features/inicio/cliente_inicio.dart': {
    'abiertos.take(letraMuyGrande(context) ? 2 : 3)',
    'categorias',
    'conductores',
    'conductores.take(cuantos).indexed',
    'listas.tipos',
    'mios',
    'negocios',
    'piezas.indexed',
    'todos',
  },
  // Los filtros guardados: no son filas.
  'lib/features/inicio/memoria_inicio.dart': {
    'filtro.tipos',
    'prefs.getStringList(_claveTipos) ?? const <String>[]',
  },
  // Datos.
  'lib/features/inicio/compartir_posicion.dart': {
    'ref.read(recogidasProvider)',
    'ref.read(viajesQueLlevaProvider) ?? const <Viaje>[]',
    'quedan',
  },
  // Los viajes acordados del cliente, con el pedido abierto: once como mucho, lo limita el servidor; casi siempre uno.
  'lib/features/pedidos/pedido_en_curso.dart': {
    "datos['otros'] as List? ?? const []",
    '_todos',
    'actuales',
    'leidos',
    'lista',
    'nuevos',
    'ref.read(otrosViajesProvider)',
    'ref.watch(todoEnCursoProvider)',
    'suyos.values',
    'todos',
    'todos.indexed',
    'viajes',
  },
  // Los mismos, en la hoja del tope, y los botones de su tarjeta.
  'lib/features/pedidos/viajes_acordados.dart': {
    'botones',
    'los(ref)',
    'ref.watch(todoEnCursoProvider)',
  },
  // Avisos, ajustes del teléfono (dos como mucho) y lo que hay que contestar: muy pocos. Las solicitudes van por partes.
  'lib/features/inicio/conductor_inicio.dart': {
    '[…]',
    'abribles',
    'avisos',
    'ref.watch(entregasProvider).values',
    'viajes',
  },
  // Los ajustes del teléfono: dos como mucho, y se enseña uno.
  'lib/features/inicio/segundo_plano.dart': {
    'abribles',
    'fondo.faltan.take(1)',
  },
  // Llamar sin red: los que quepan según «maximo».
  'lib/features/inicio/hojas_inicio.dart': {'guardados'},
  // Puntos del mapa.
  'lib/features/inicio/mapa_cerca.dart': {
    'anterior.conductores',
    'widget.conductores',
    'widget.conductores.indexed.toList().reversed',
  },
  // Datos, accesos fijos y los títulos de grupo; las filas van por partes.
  'lib/features/lugares/buscar_lugar_pantalla.dart': {
    '[…]',
    '_encontrados',
    '_primeroLosMios( guardados.where((l) => !fijos.contains(l.nombre)).take(3), )',
    '_sugeridos',
    '_tipos',
    'grupos.indexed',
    'guardados',
    'lugares',
    'mios',
    'var n = sitio.length; n > 0; n--',
  },
  // Clases de lugar.
  'lib/features/lugares/guardar_lugar_pantalla.dart': {'ClaseLugar.values'},
  // Datos.
  'lib/features/lugares/mis_lugares.dart': {
    r"f['guardados'] as List",
    r"f['recientes'] as List",
    'guardados',
    'm.guardados',
    'm.recientes',
    'recientes',
  },
  // Los últimos destinos son 5 como mucho.
  'lib/features/lugares/mis_lugares_pantalla.dart': {
    'filas.indexed',
    'mios.recientes',
  },
  // Los premios ganados: los 20 últimos como mucho, lo limita el servidor; casi siempre uno.
  'lib/features/invitar/invitar_pantalla.dart': {'premios'},
  // Los contactos de ayuda: diez como mucho, lo limita el servidor.
  'lib/features/pago/ayuda_pago_pantalla.dart': {'contactos'},
  // Las que cuadran con su pago, de diez como mucho.
  // Lo que no cuadra de un pago son 2 cosas como mucho: la tarjeta y el importe o la moneda.
  'lib/features/pago/confirma_sms.dart': {'espera.opciones', 'noCuadra'},
  // Trazos de un dibujo.
  'lib/features/pago/dibujos_paso.dart': {'const [20.0, 32.0, 44.0, 56.0]'},
  // Números para comparar.
  'lib/features/pago/espera_sms.dart': {'r.read(pagoGuardadoProvider).fichas'},
  // Datos del diario; no son filas.
  'lib/features/pago/pago_guardado.dart': {'state.fichas'},
  // Los datos de un pago, en una tarjeta.
  'lib/features/pago/piezas_pago.dart': {'datos.indexed'},
  // Los tres tramos de pagar por código.
  'lib/features/pago/piezas_guia.dart': {
    'tramos.indexed',
    'var i = 0; i < _nombres.length; i++',
  },
  // Las 4 casillas y las 11 teclas del código.
  'lib/features/pedidos/entregar_pantalla.dart': {
    "const ['123', '456', '789', ' 0<']",
    "fila.split('')",
    'var i = 0; i < _EntregarPantallaState._cifras; i++',
  },
  // Monedas fijas.
  'lib/features/pedidos/hoja_moneda.dart': {'_monedas'},
  // Sumas: una por moneda.
  'lib/features/pedidos/mi_dia.dart': {
    r"copia['ganado'] as List",
    'filas',
    'ganado',
    'ganado!',
  },
  // Cinco líneas de cuentas, como mucho.
  'lib/features/pedidos/piezas_domicilio.dart': {'cuentas.indexed'},
  // Precios y minutos rápidos.
  'lib/features/pedidos/ofertar_pantalla.dart': {
    '_rapidos.indexed',
    'const [1, 2, 5, 10]',
    'minutos',
    '{..._minutos, ?_llega}.toList()..sort()',
  },
  // Datos y las tres tarjetas de «los tuyos»; los precios van por partes.
  'lib/features/pedidos/ofertas_pantalla.dart': {
    'conTelefono',
    'estado.vistas',
    'guardados',
    'tarjetas',
    'var i = 0; i < 3; i++',
  },
  // Las dos o tres líneas de debajo del nombre.
  'lib/features/pedidos/viaje_pantalla.dart': {'detalles.indexed'},
  // Siete días, los transportes, Casa y Trabajo; tipos (12 como mucho) y tamaños (5) de domicilio, lo limita el servidor.
  'lib/features/pedidos/pedir_pantalla.dart': {
    '[…]',
    'TipoTransporte.values',
    'dias.indexed',
    'listas.tamanos',
    'listas.tipos',
    'var i = 0; i < 7; i++',
  },
  // Cuadros de elegir: los de arriba.
  'lib/features/pedidos/piezas_pedir.dart': {
    'cuadros.skip(i).take(n)',
    'var i = 0; i < cuadros.length; i += n',
  },
  // Botones.
  'lib/features/pedidos/piezas_viaje.dart': {'redondos'},
  // Los viajes en curso y los domicilios sin cerrar cuentas, muy pocos.
  'lib/features/pedidos/solicitudes_conductor.dart': {
    'estado.viajes ?? const <Viaje>[]',
    'ref.watch(entregasProvider).values',
  },
  // Lo que le pagan y, en un domicilio, lo que cobra para otro: una o dos líneas.
  'lib/features/pedidos/viaje_conductor_pantalla.dart': {'lineas.indexed'},
  // Cuatro motivos y las categorías (30 como mucho) en sus fichas; los primeros artículos de una ficha; los tres huecos
  // de «Buscando». Las filas de la búsqueda van por partes.
  'lib/features/negocios/negocio_pantalla.dart': {
    '[…]',
    'articulos',
    'ofertas',
    'widget.motivos',
  },
  // Dos artículos de un negocio, en la hoja del inicio.
  'lib/features/negocios/negocio_hoja.dart': {'articulos'},
  'lib/features/negocios/negocios_pantalla.dart': {
    'filas',
    'listas.categorias',
    'var i = 0; i < 3; i++',
  },
  // Los negocios de uno y sus ofertas: los que admite el servidor, uno o dos.
  'lib/features/negocios/mi_negocio_pantalla.dart': {
    '[…]',
    'n.ofertas',
    'todos',
  },
  // «Lo que vendo»: las filas van por partes; lo demás son datos y las secciones (12 como mucho).
  'lib/features/negocios/mis_articulos_pantalla.dart': {
    '_filas!',
    '_lista()',
    '_pendientes.entries',
    '_secciones',
    'cargadas',
    'filas',
    'mandados',
  },
  // Las unidades y las secciones, muy pocas; y los datos del cambio.
  'lib/features/negocios/articulo_pantalla.dart': {
    '_secciones',
    'puesto.entries',
    'unidades',
  },
  // Los días de la semana y los tramos del horario, 14 como mucho.
  'lib/features/negocios/negocio_hojas.dart': {
    '_dias.indexed',
    '_tramos.indexed',
    'var d = 1; d <= 7; d++',
  },
  // Las categorías (30 como mucho) en cuadros y fichas, los artículos del alta (12) y lo que falta por dato.
  'lib/features/negocios/poner_negocio_pantalla.dart': {
    '[…]',
    '_articulos',
    'todas',
    'todos.entries',
    'var i = 0; i < visibles.length; i += columnas',
    'var j = i; j < i + columnas; j++',
  },
  // Las secciones (12 como mucho) en sus fichas; lo demás son datos, y los artículos van por partes.
  'lib/features/negocios/catalogo_pantalla.dart': {
    '_secciones',
    'crudas',
    'filas',
  },
  // Las propias sin publicar (20 como mucho, lo limita el servidor); lo demás son datos, y las filas van por partes.
  'lib/features/actividades/actividades_pantalla.dart': {
    'lista?.filas ?? const <Actividad>[]',
    'propuestas',
  },
  // Los tipos: 12 como mucho.
  'lib/features/actividades/proponer_pantalla.dart': {
    'e.lista?.tipos ?? const <TipoActividad>[]',
  },
  // Marcas y pie del mapa: no son filas, y el mapa solo dibuja las que caen dentro. Las actividades, 30 como mucho.
  'lib/features/pedidos/solicitudes_mapa.dart': {
    'actividades .where((a) => a.esDeHoy(hora) && !a.pasada(hora)) .take(_maxActividades)',
    'hijos.indexed',
    'mirada.nuevas',
    'sitios.entries',
    'widget.contenido',
    'widget.pie.indexed',
  },
  // Los nombres de los lugares, para una frase; y tres cuadros.
  'lib/features/perfil/perfil_pantalla.dart': {
    'cuadros.indexed',
    'mios.guardados',
  },
  // Transportes y colores: valores fijos.
  'lib/features/registro/transporte_pantalla.dart': {
    '_colores',
    'malos',
    'todos ? TipoTransporte.values : _comunes',
  },
  // Dos acciones.
  'lib/features/ubicacion/boton_ubicarse.dart': {'[…]'},
  // Unas pocas calles parecidas.
  'lib/features/ubicacion/escribir_calle_pantalla.dart': {
    '_encontrados',
    'todos',
  },
  // Tres frases.
  'lib/features/ubicacion/ubicacion_pantalla.dart': {'[…]'},
  // PENDIENTE: los días con uso, 30 como mucho.
  'lib/features/uso/mi_uso.dart': {
    r"(f['dias'] as List?) ?? const []",
    'uso.dias',
  },
};

/// Contenedores que construyen todo lo que llevan: cuántos «ListView(», «SingleChildScrollView(», «shrinkWrap: true» y
/// listas o rejillas ya armadas hay en cada archivo.
const enteros = <String, List<int>>{
  // El globo de la ayuda.
  'lib/core/ayuda/capa_ayuda.dart': [0, 2, 0, 0],
  // La atribución.
  'lib/core/mapa/mapa_cuba.dart': [0, 1, 0, 0],
  // «PantallaConPie» para formularios; las listas usan «porPartes».
  'lib/core/ui/cabecera.dart': [0, 2, 0, 0],
  // La hoja del mapa cuando no lleva filas que puedan crecer.
  'lib/core/ui/mapa_con_hoja.dart': [0, 1, 0, 0],
  // El detalle de un viaje.
  'lib/features/archivo/viaje_pasado_pantalla.dart': [1, 0, 0, 0],
  // La entrada.
  'lib/features/auth/entrada_pantalla.dart': [0, 1, 0, 0],
  // El menú de uno; el «shrinkWrap» es la hoja de guardados, por partes.
  'lib/features/conductores/mis_conductores_vista.dart': [0, 1, 1, 0],
  // Una tarjeta sobre el mapa.
  'lib/features/inicio/mapa_cerca.dart': [0, 1, 0, 0],
  // Los servicios, con la letra muy grande.
  'lib/features/inicio/piezas_inicio.dart': [0, 1, 0, 0],
  // Las fichas de los filtros.
  'lib/features/cerca/filtros_cerca.dart': [0, 1, 0, 0],
  // El menú de un lugar.
  'lib/features/lugares/mis_lugares_pantalla.dart': [0, 1, 0, 0],
  // Una hoja fija.
  'lib/features/pedidos/compartir_viaje.dart': [0, 1, 0, 0],
  // Una hoja fija.
  'lib/features/pedidos/hoja_moneda.dart': [0, 1, 0, 0],
  // Un aviso largo.
  'lib/features/pedidos/ofertas_pantalla.dart': [0, 1, 0, 0],
  // Hojas y diálogos.
  'lib/features/pedidos/piezas_pedido.dart': [0, 3, 0, 0],
  // Una hoja fija.
  'lib/features/pedidos/piezas_viaje.dart': [0, 1, 0, 0],
  // La hoja de la denuncia.
  'lib/features/negocios/negocio_pantalla.dart': [0, 1, 0, 0],
  // La fila de las secciones.
  'lib/features/negocios/mis_articulos_pantalla.dart': [0, 1, 0, 0],
  // La fila de categorías.
  'lib/features/negocios/negocios_pantalla.dart': [0, 1, 0, 0],
  // Las dos hojas del alta.
  'lib/features/negocios/negocio_hojas.dart': [0, 1, 0, 0],
  // La fila de las otras categorías.
  'lib/features/negocios/poner_negocio_pantalla.dart': [0, 1, 0, 0],
  // Las hojas de un artículo y de la lista.
  'lib/features/negocios/catalogo_hojas.dart': [0, 1, 0, 0],
  // La fila de secciones.
  'lib/features/negocios/catalogo_pantalla.dart': [0, 1, 0, 0],
  // La hoja con las tres cosas que se pueden hacer con la foto.
  'lib/features/negocios/foto_pantalla.dart': [0, 1, 0, 0],
  // Formulario.
  'lib/features/perfil/perfil_pantalla.dart': [0, 1, 0, 0],
};

/// Los «for» que van dentro de una lista (no los de instrucciones, que abren llave): lo que recorre cada uno.
Set<String> recorre(String codigo) {
  final hallados = <String>{};
  for (final m in RegExp(r'\bfor \(').allMatches(codigo)) {
    final linea = codigo.substring(
      codigo.lastIndexOf('\n', m.start) + 1,
      m.start,
    );
    if (linea.contains('//')) continue;
    var i = m.end;
    for (var abiertos = 1; abiertos > 0; i++) {
      if (codigo[i] == '(') abiertos++;
      if (codigo[i] == ')') abiertos--;
    }
    if (codigo.substring(i).trimLeft().startsWith('{')) continue;
    var que = codigo.substring(m.end, i - 1).split(RegExp(r'\s+')).join(' ');
    final en = que.indexOf(' in ');
    if (en >= 0) que = que.substring(en + 4);
    hallados.add(que.startsWith('[') ? '[…]' : que);
  }
  return hallados;
}

List<int> cuenta(String codigo) => [
  for (final patron in [
    r'\bListView\(',
    r'\bSingleChildScrollView\(',
    r'\bshrinkWrap: true',
    r'SliverList\.list\(|SliverChildListDelegate\(|GridView\(|PageView\(',
  ])
    RegExp(patron).allMatches(codigo).length,
];

/// Solo los archivos con pantallas o piezas.
final Map<String, String> fuentes = {
  for (final f in Directory('lib').listSync(recursive: true))
    if (f is File && f.path.endsWith('.dart'))
      if (f.readAsStringSync() case final codigo
          when RegExp(r'package:flutter/(material|widgets|cupertino)\.dart')
              .hasMatch(codigo))
        f.path.replaceAll(r'\', '/'): codigo,
};

const _ayuda =
    'Si puede pasar de 12 filas, usa «ListaPorPartes» (lib/core/ui/lista_por_partes.dart). Si es un formulario o una '
    'lista corta y fija, apúntalo aquí con su motivo. Si quitaste algo, quítalo también de aquí.';

void main() {
  test('ningún recorrido nuevo pone filas sin «ListaPorPartes»', () {
    expect(fuentes.length, greaterThan(30));
    final hay = {
      for (final MapEntry(:key, :value) in fuentes.entries)
        if (recorre(value) case final r when r.isNotEmpty) key: r,
    };
    for (final archivo in {...hay.keys, ...recorridos.keys}) {
      expect(
        hay[archivo] ?? const <String>{},
        recorridos[archivo] ?? const <String>{},
        reason: '$archivo. $_ayuda',
      );
    }
  });

  test('ningún contenedor nuevo construye todo lo que lleva', () {
    for (final MapEntry(key: archivo, value: codigo) in fuentes.entries) {
      expect(
        cuenta(codigo),
        enteros[archivo] ?? [0, 0, 0, 0],
        reason: '$archivo. $_ayuda',
      );
    }
    expect(fuentes.keys, containsAll(enteros.keys));
  });

  test('el vigilante ve una lista nueva', () {
    expect(recorre('children: [for (final v in viajes) Fila(v)],'), {'viajes'});
    expect(recorre('for (final v in viajes) {\n  suma(v);\n}'), isEmpty);
    expect(cuenta('ListView(children: filas)'), [1, 0, 0, 0]);
    expect(cuenta('ListView.builder(itemBuilder: fila)'), [0, 0, 0, 0]);
  });
}
