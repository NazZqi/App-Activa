import 'pedido.dart';

class Cliente {
  const Cliente({
    required this.nombre,
    required this.direccion,
    required this.zona,
    required this.telefono,
    this.notas = '',
    this.rut = '',
    this.razonSocial = '',
    this.giro = '',
  });

  final String nombre;
  final String direccion;
  final String zona;
  final String telefono;
  final String notas;

  /// Datos para emitirle facturas; el administrador los completa.
  final String rut;
  final String razonSocial;
  final String giro;

  bool get tieneDatosFactura =>
      rut.isNotEmpty && razonSocial.isNotEmpty && giro.isNotEmpty;

  /// Mismo nombre y direccion es el mismo cliente, sin importar mayusculas,
  /// tildes ni espacios.
  String get id => '${normalizar(nombre)}|${normalizar(direccion)}';

  Cliente conNotas(String notas) => Cliente(
    nombre: nombre,
    direccion: direccion,
    zona: zona,
    telefono: telefono,
    notas: notas,
    rut: rut,
    razonSocial: razonSocial,
    giro: giro,
  );

  /// Completa lo que falte con los datos de factura de [datos].
  Cliente conDatosFactura(DatosFactura datos) => Cliente(
    nombre: nombre,
    direccion: direccion,
    zona: zona,
    telefono: telefono,
    notas: notas,
    rut: rut.isEmpty ? datos.rut : rut,
    razonSocial: razonSocial.isEmpty ? datos.razonSocial : razonSocial,
    giro: giro.isEmpty ? datos.giro : giro,
  );

  bool coincide(String texto) {
    final buscado = normalizar(texto);
    return buscado.isNotEmpty &&
        normalizar('$nombre $direccion $telefono').contains(buscado);
  }

  factory Cliente.desdePedido(Pedido pedido) => Cliente(
    nombre: pedido.cliente,
    direccion: pedido.direccion,
    zona: pedido.zona,
    telefono: pedido.telefono,
    // Las notas del pedido son de esa entrega, no del cliente.
  );

  factory Cliente.desdeFila(Map<String, dynamic> fila) => Cliente(
    nombre: fila['nombre']?.toString() ?? '',
    direccion: fila['direccion']?.toString() ?? '',
    zona: fila['zona']?.toString() ?? '',
    telefono: fila['telefono']?.toString() ?? '',
    notas: fila['notas']?.toString() ?? '',
    rut: fila['rut']?.toString() ?? '',
    razonSocial: fila['razon_social']?.toString() ?? '',
    giro: fila['giro']?.toString() ?? '',
  );

  Map<String, dynamic> aFila() => {
    'id': id,
    'nombre': nombre,
    'direccion': direccion,
    'zona': zona,
    'telefono': telefono,
    // Sin notas no se envia la columna: asi no se borran las guardadas.
    if (notas.isNotEmpty) 'notas': notas,
    // Igual con los datos de factura: solo viajan cuando se escribieron.
    if (rut.isNotEmpty) 'rut': rut,
    if (razonSocial.isNotEmpty) 'razon_social': razonSocial,
    if (giro.isNotEmpty) 'giro': giro,
  };
}

/// Lo que un cliente ha comprado: solo cuentan los pedidos completados.
class ResumenCompras {
  const ResumenCompras({
    this.compras = 0,
    this.bidones = 0,
    this.total = 0,
    this.ultima,
  });

  final int compras;
  final int bidones;

  /// Pesos cobrados.
  final int total;
  final DateTime? ultima;

  ResumenCompras mas(Pedido pedido) {
    final cierre = pedido.cierre!;
    final fecha = pedido.fechaCompletado;
    return ResumenCompras(
      compras: compras + 1,
      bidones: bidones + cierre.bidones,
      total: total + cierre.precio,
      ultima: fecha != null && (ultima == null || fecha.isAfter(ultima!))
          ? fecha
          : ultima,
    );
  }
}

/// Compras de cada cliente, por [Cliente.id]. Un pedido se asigna al cliente
/// con el mismo nombre y direccion.
Map<String, ResumenCompras> resumenCompras(Iterable<Pedido> pedidos) {
  final resumen = <String, ResumenCompras>{};
  for (final pedido in pedidos) {
    if (!pedido.completado) continue;
    final id = Cliente.desdePedido(pedido).id;
    resumen[id] = (resumen[id] ?? const ResumenCompras()).mas(pedido);
  }
  return resumen;
}

/// Pedidos completados de [cliente], del mas reciente al mas antiguo.
List<Pedido> comprasDe(Cliente cliente, Iterable<Pedido> pedidos) {
  return [
    for (final pedido in pedidos)
      if (pedido.completado && Cliente.desdePedido(pedido).id == cliente.id)
        pedido,
  ]..sort(
    (a, b) => (b.fechaCompletado ?? b.fechaCreacion).compareTo(
      a.fechaCompletado ?? a.fechaCreacion,
    ),
  );
}

String normalizar(String texto) {
  const conTilde = 'áéíóúü';
  const sinTilde = 'aeiouu';
  var limpio = texto.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  for (var i = 0; i < conTilde.length; i++) {
    limpio = limpio.replaceAll(conTilde[i], sinTilde[i]);
  }
  return limpio;
}

/// Lee una lista pegada desde Excel (tabulaciones) o un CSV con `;`, con las
/// columnas nombre, direccion, comuna, telefono y notas (opcional).
({List<Cliente> clientes, List<int> lineasMalas}) leerClientes(String texto) {
  final clientes = <String, Cliente>{};
  final lineasMalas = <int>[];
  final lineas = texto.split('\n');
  var esPrimera = true;

  for (var i = 0; i < lineas.length; i++) {
    if (lineas[i].trim().isEmpty) continue;
    final columnas = lineas[i]
        .split(lineas[i].contains('\t') ? '\t' : ';')
        .map((columna) => columna.trim())
        .toList();
    final completa =
        columnas.length >= 4 && columnas.take(4).every((c) => c.isNotEmpty);
    final conNumero = completa && columnas[3].contains(RegExp(r'\d'));
    // Fila de titulos: la primera, sin ningun numero como telefono.
    final titulos = esPrimera && completa && !conNumero;
    esPrimera = false;
    if (titulos) continue;
    if (!conNumero) {
      lineasMalas.add(i + 1);
      continue;
    }
    final cliente = Cliente(
      nombre: columnas[0],
      direccion: columnas[1],
      zona: columnas[2],
      telefono: columnas[3],
      notas: columnas.length > 4 ? columnas[4] : '',
    );
    clientes[cliente.id] = cliente;
  }
  return (clientes: clientes.values.toList(), lineasMalas: lineasMalas);
}
