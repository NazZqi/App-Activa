import 'pedido.dart';

/// Ventas con factura, de la mas reciente a la mas antigua.
List<Pedido> facturasDe(Iterable<Pedido> pedidos) {
  return [
    for (final pedido in pedidos)
      if (pedido.cierre?.documento == DocumentoVenta.factura) pedido,
  ]..sort(
    (a, b) => (b.fechaCompletado ?? b.fechaCreacion).compareTo(
      a.fechaCompletado ?? a.fechaCreacion,
    ),
  );
}

/// Ventas con boleta, de la mas reciente a la mas antigua.
List<Pedido> boletasDe(Iterable<Pedido> pedidos) {
  return [
    for (final pedido in pedidos)
      if (pedido.cierre?.documento == DocumentoVenta.boleta) pedido,
  ]..sort(
    (a, b) => (b.fechaCompletado ?? b.fechaCreacion).compareTo(
      a.fechaCompletado ?? a.fechaCreacion,
    ),
  );
}

/// Suma de neto, IVA y total de [pedidos] (el precio cobrado incluye IVA).
({int neto, int iva, int total}) totalesFacturas(Iterable<Pedido> pedidos) {
  var neto = 0;
  var iva = 0;
  var total = 0;
  for (final pedido in pedidos) {
    final precio = pedido.cierre?.precio ?? 0;
    final partes = desglosarIva(precio);
    neto += partes.neto;
    iva += partes.iva;
    total += precio;
  }
  return (neto: neto, iva: iva, total: total);
}

String fechaHora(DateTime fecha) {
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${dos(fecha.day)}-${dos(fecha.month)}-${fecha.year} '
      '${dos(fecha.hour)}:${dos(fecha.minute)}';
}

String _celda(String valor) {
  final limpio = valor.replaceAll('\r', ' ').replaceAll('\n', ' ');
  return limpio.contains(';') || limpio.contains('"')
      ? '"${limpio.replaceAll('"', '""')}"'
      : limpio;
}

/// Las facturas como CSV con `;` (el separador que Excel en espanol abre en
/// columnas), una fila por venta.
String csvFacturas(
  Iterable<Pedido> facturas,
  String Function(String correo) nombreVendedor,
) {
  const titulos = [
    'Fecha',
    'Cliente',
    'Razón social',
    'RUT',
    'Giro',
    'Dirección',
    'Comuna',
    'Detalle',
    'Neto',
    'IVA 19%',
    'Total',
    'Estado',
    'Vendedor',
  ];
  final filas = <String>[titulos.join(';')];
  for (final pedido in facturas) {
    final cierre = pedido.cierre!;
    final partes = desglosarIva(cierre.precio);
    final datos = cierre.factura;
    final detalle = cierre.productos.isEmpty
        ? '${cierre.bidones} bidones'
        : cierre.productos
              .map((linea) => '${linea.cantidad} x ${linea.nombre}')
              .join(', ');
    filas.add(
      [
        fechaHora(pedido.fechaCompletado ?? pedido.fechaCreacion),
        pedido.cliente,
        datos?.razonSocial ?? '',
        datos?.rut ?? '',
        datos?.giro ?? '',
        pedido.direccion,
        pedido.zona,
        detalle,
        '${partes.neto}',
        '${partes.iva}',
        '${cierre.precio}',
        pedido.facturada ? 'Facturada' : 'Por facturar',
        nombreVendedor(pedido.vendedorEmail),
      ].map(_celda).join(';'),
    );
  }
  return filas.join('\r\n');
}

/// Una celda de CSV con `;`, entre comillas si hace falta.
String celdaCsv(String valor) => _celda(valor);
