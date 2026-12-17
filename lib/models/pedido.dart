enum DocumentoVenta {
  boleta('boleta', 'Boleta'),
  factura('factura', 'Factura');

  const DocumentoVenta(this.valor, this.etiqueta);

  final String valor;
  final String etiqueta;

  static DocumentoVenta? desdeValor(Object? valor) {
    for (final item in values) {
      if (item.valor == valor) return item;
    }
    return null;
  }
}

enum FormaPago {
  efectivo('efectivo', 'Efectivo'),
  tarjeta('tarjeta', 'Tarjeta'),
  transferencia('transferencia', 'Transferencia'),
  linkPago('link_pago', 'Link de pago'),

  /// Fiado: se entrega ahora y se cobra despues.
  porCobrar('por_cobrar', 'Por cobrar');

  const FormaPago(this.valor, this.etiqueta);

  final String valor;
  final String etiqueta;

  static FormaPago? desdeValor(Object? valor) {
    for (final item in values) {
      if (item.valor == valor) return item;
    }
    return null;
  }
}

/// Un producto entregado en una venta y cuantas unidades.
class LineaProducto {
  const LineaProducto({
    required this.id,
    required this.nombre,
    required this.cantidad,
  });

  final String id;
  final String nombre;
  final int cantidad;

  Map<String, dynamic> aMapa() => {
    'id': id,
    'nombre': nombre,
    'cantidad': cantidad,
  };

  factory LineaProducto.desdeMapa(Map<String, dynamic> datos) => LineaProducto(
    id: datos['id']?.toString() ?? '',
    nombre: datos['nombre']?.toString() ?? '',
    cantidad: datos['cantidad'] is num
        ? (datos['cantidad'] as num).toInt()
        : int.tryParse('${datos['cantidad']}') ?? 0,
  );
}

/// Datos del comprador que pide una factura.
class DatosFactura {
  const DatosFactura({
    required this.rut,
    required this.razonSocial,
    required this.giro,
  });

  final String rut;
  final String razonSocial;
  final String giro;
}

/// Datos que el vendedor registra al completar un pedido.
class CierrePedido {
  const CierrePedido({
    required this.bidones,
    required this.precio,
    required this.documento,
    required this.formaPago,
    this.productos = const [],
    this.factura,
  });

  /// Con [productos], la suma de sus cantidades.
  final int bidones;

  /// Total cobrado, en pesos.
  final int precio;
  final DocumentoVenta documento;
  final FormaPago formaPago;

  /// Lo que se entrego, por producto. Vacio en las ventas anteriores.
  final List<LineaProducto> productos;

  /// Solo cuando el documento es factura.
  final DatosFactura? factura;
}

/// El precio cobrado incluye IVA: separa el neto del impuesto (19 %).
({int neto, int iva}) desglosarIva(int total) {
  final neto = (total / 1.19).round();
  return (neto: neto, iva: total - neto);
}

class Pedido {
  const Pedido({
    required this.id,
    required this.vendedorEmail,
    required this.cliente,
    required this.direccion,
    required this.telefono,
    required this.zona,
    required this.bidonesSolicitados,
    required this.fechaCreacion,
    this.notas = '',
    this.prioridad = false,
    this.orden = 0,
    this.cierre,
    this.fechaCompletado,
    this.facturada = false,
    this.noEntregado = false,
    this.motivoNoEntrega = '',
    this.fechaNoEntregado,
    this.pagado = true,
    this.fechaPagado,
  });

  final String id;
  final String vendedorEmail;
  final String cliente;
  final String direccion;
  final String telefono;

  /// Comuna o sector; agrupa la ruta del dia.
  final String zona;
  final int bidonesSolicitados;
  final String notas;
  final bool prioridad;
  final int orden;
  final DateTime fechaCreacion;
  final CierrePedido? cierre;
  final DateTime? fechaCompletado;

  /// El administrador ya emitio la factura de esta venta.
  final bool facturada;

  /// El vendedor fue y no pudo entregar; el administrador lo reprograma.
  final bool noEntregado;
  final String motivoNoEntrega;
  final DateTime? fechaNoEntregado;

  /// Una venta "por cobrar" queda sin pagar hasta que el admin la cobra.
  final bool pagado;
  final DateTime? fechaPagado;

  bool get completado => cierre != null;

  /// Sigue en la ruta del vendedor.
  bool get pendiente => !completado && !noEntregado;

  /// Venta entregada que todavia no se cobra.
  bool get porCobrar => completado && !pagado;

  Pedido copyWith({
    String? vendedorEmail,
    String? cliente,
    String? direccion,
    String? telefono,
    String? zona,
    int? bidonesSolicitados,
    String? notas,
    bool? prioridad,
    int? orden,
    CierrePedido? cierre,
    DateTime? fechaCompletado,
    bool? facturada,
    bool? noEntregado,
    String? motivoNoEntrega,
    DateTime? fechaNoEntregado,
    bool? pagado,
    DateTime? fechaPagado,
  }) {
    return Pedido(
      id: id,
      vendedorEmail: vendedorEmail ?? this.vendedorEmail,
      cliente: cliente ?? this.cliente,
      direccion: direccion ?? this.direccion,
      telefono: telefono ?? this.telefono,
      zona: zona ?? this.zona,
      bidonesSolicitados: bidonesSolicitados ?? this.bidonesSolicitados,
      fechaCreacion: fechaCreacion,
      notas: notas ?? this.notas,
      prioridad: prioridad ?? this.prioridad,
      orden: orden ?? this.orden,
      cierre: cierre ?? this.cierre,
      fechaCompletado: fechaCompletado ?? this.fechaCompletado,
      facturada: facturada ?? this.facturada,
      noEntregado: noEntregado ?? this.noEntregado,
      motivoNoEntrega: motivoNoEntrega ?? this.motivoNoEntrega,
      fechaNoEntregado: noEntregado == false
          ? null
          : fechaNoEntregado ?? this.fechaNoEntregado,
      pagado: pagado ?? this.pagado,
      fechaPagado: fechaPagado ?? this.fechaPagado,
    );
  }

  /// Vuelve a la ruta: deja de estar "no entregado".
  Pedido reprogramado() => copyWith(noEntregado: false, motivoNoEntrega: '');

  factory Pedido.desdeFila(Map<String, dynamic> fila) {
    final documento = DocumentoVenta.desdeValor(fila['documento']);
    final formaPago = FormaPago.desdeValor(fila['forma_pago']);
    final completado =
        fila['estado'] == 'completado' &&
        documento != null &&
        formaPago != null;

    return Pedido(
      id: fila['id'].toString(),
      vendedorEmail: fila['vendedor_email']?.toString() ?? '',
      cliente: fila['cliente']?.toString() ?? '',
      direccion: fila['direccion']?.toString() ?? '',
      telefono: fila['telefono']?.toString() ?? '',
      zona: fila['zona']?.toString() ?? '',
      bidonesSolicitados: _entero(fila['bidones_solicitados']),
      notas: fila['notas']?.toString() ?? '',
      prioridad: fila['prioridad'] == true,
      orden: _entero(fila['orden']),
      fechaCreacion: _fecha(fila['creado']) ?? DateTime.now(),
      cierre: completado
          ? CierrePedido(
              bidones: _entero(fila['bidones']),
              precio: _entero(fila['precio']),
              documento: documento,
              formaPago: formaPago,
              productos: _productos(fila['productos']),
              factura: documento == DocumentoVenta.factura
                  ? DatosFactura(
                      rut: fila['factura_rut']?.toString() ?? '',
                      razonSocial:
                          fila['factura_razon_social']?.toString() ?? '',
                      giro: fila['factura_giro']?.toString() ?? '',
                    )
                  : null,
            )
          : null,
      fechaCompletado: _fecha(fila['completado']),
      facturada: fila['facturada'] == true,
      noEntregado: fila['estado'] == 'no_entregado',
      motivoNoEntrega: fila['motivo_no_entrega']?.toString() ?? '',
      fechaNoEntregado: _fecha(fila['no_entregado']),
      // Sin la columna (base antigua) la venta se cobro al momento.
      pagado: fila['pagado'] != false,
      fechaPagado: _fecha(fila['pagado_en']),
    );
  }

  static List<LineaProducto> _productos(Object? valor) => [
    if (valor is List)
      for (final item in valor)
        if (item is Map)
          LineaProducto.desdeMapa(Map<String, dynamic>.from(item)),
  ];

  /// Columnas para crear el pedido. El cierre se guarda por separado.
  Map<String, dynamic> aFilaNueva() => {
    'id': id,
    'vendedor_email': vendedorEmail.toLowerCase().trim(),
    'cliente': cliente,
    'direccion': direccion,
    'telefono': telefono,
    'zona': zona,
    'bidones_solicitados': bidonesSolicitados,
    'notas': notas,
    'prioridad': prioridad,
    'orden': orden,
    'estado': 'pendiente',
    'creado': fechaCreacion.toUtc().toIso8601String(),
  };

  static int _entero(Object? valor) =>
      valor is num ? valor.toInt() : int.tryParse('$valor') ?? 0;

  static DateTime? _fecha(Object? valor) =>
      DateTime.tryParse(valor?.toString() ?? '')?.toLocal();
}

/// Ruta pendiente en el orden que definio el vendedor.
List<Pedido> ordenarRuta(Iterable<Pedido> pedidos) {
  return pedidos.where((pedido) => pedido.pendiente).toList()..sort((a, b) {
    final porOrden = a.orden.compareTo(b.orden);
    return porOrden != 0
        ? porOrden
        : a.fechaCreacion.compareTo(b.fechaCreacion);
  });
}

/// Texto de la parada con que se busca este pedido en el mapa.
String direccionParada(Pedido pedido) =>
    '${pedido.direccion}, ${pedido.zona}, Chile';

/// Numera la ruta segun [ids], los pedidos en el orden de la ruta generada.
/// Los prioritarios quedan primero y los que no estan en [ids] al final.
List<Pedido> aplicarOrdenRuta(List<Pedido> ruta, List<String> ids) {
  int posicion(Pedido pedido) {
    final indice = ids.indexOf(pedido.id);
    return indice == -1 ? ids.length : indice;
  }

  final ordenada = [...ruta]
    ..sort((a, b) {
      if (a.prioridad != b.prioridad) return a.prioridad ? -1 : 1;
      final porParada = posicion(a).compareTo(posicion(b));
      return porParada != 0 ? porParada : a.orden.compareTo(b.orden);
    });
  return [
    for (var i = 0; i < ordenada.length; i++) ordenada[i].copyWith(orden: i),
  ];
}

/// Local de Activa: de aqui salen las rutas en la manana.
const origenActiva = 'Pasaje Chilco 70, Curauma, Chile';

/// Ultima posicion que compartio el celular de un vendedor.
class Ubicacion {
  const Ubicacion({
    required this.lat,
    required this.lng,
    required this.actualizado,
  });

  final double lat;
  final double lng;
  final DateTime actualizado;

  String get comoOrigen => '$lat,$lng';

  /// Con el telefono bloqueado deja de enviarse: pasado un rato no sirve.
  bool reciente(DateTime ahora) =>
      ahora.difference(actualizado) <= const Duration(minutes: 15);
}

/// Desde donde parte la ruta: Activa mientras no haya entregas hoy; despues,
/// donde esta el vendedor o, sin GPS reciente, su ultima entrega.
({String origen, String motivo}) puntoDePartida(
  List<Pedido> pedidos,
  Ubicacion? gps,
  DateTime ahora,
) {
  Pedido? ultima;
  for (final pedido in pedidos) {
    final fecha = pedido.fechaCompletado?.toLocal();
    if (!pedido.completado ||
        fecha == null ||
        fecha.year != ahora.year ||
        fecha.month != ahora.month ||
        fecha.day != ahora.day) {
      continue;
    }
    if (ultima == null || fecha.isAfter(ultima.fechaCompletado!)) {
      ultima = pedido;
    }
  }

  if (ultima == null) {
    return (
      origen: origenActiva,
      motivo: 'Parte desde Activa: aun no hay entregas hoy.',
    );
  }
  if (gps != null && gps.reciente(ahora)) {
    final minutos = ahora.difference(gps.actualizado).inMinutes;
    return (
      origen: gps.comoOrigen,
      motivo: 'Parte desde su ubicacion de hace $minutos min.',
    );
  }
  return (
    origen: direccionParada(ultima),
    motivo: 'Sin GPS reciente: parte desde su ultima entrega.',
  );
}

String formatearPesos(int monto) {
  final digitos = monto.abs().toString();
  final partes = StringBuffer();
  for (var i = 0; i < digitos.length; i++) {
    if (i > 0 && (digitos.length - i) % 3 == 0) partes.write('.');
    partes.write(digitos[i]);
  }
  return '${monto < 0 ? '-' : ''}\$$partes';
}
