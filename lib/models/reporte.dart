import 'facturas.dart';
import 'pedido.dart';

/// Suma de ventas de un grupo (un vendedor, un producto, un dia...).
class TotalVentas {
  const TotalVentas({this.ventas = 0, this.unidades = 0, this.monto = 0});

  final int ventas;
  final int unidades;
  final int monto;

  TotalVentas mas({
    int ventas = 1,
    required int unidades,
    required int monto,
  }) => TotalVentas(
    ventas: this.ventas + ventas,
    unidades: this.unidades + unidades,
    monto: this.monto + monto,
  );

  /// Monto promedio por venta.
  int get promedio => ventas == 0 ? 0 : (monto / ventas).round();
}

/// Resumen de las ventas cerradas entre dos fechas.
class ReporteVentas {
  const ReporteVentas({
    required this.desde,
    required this.hasta,
    required this.total,
    required this.porVendedor,
    required this.porProducto,
    required this.porFormaPago,
    required this.porDia,
    required this.ventas,
    required this.noEntregados,
    required this.porCobrar,
  });

  /// Inclusive, sin hora.
  final DateTime desde;
  final DateTime hasta;
  final TotalVentas total;

  /// Por correo del vendedor, en minusculas.
  final Map<String, TotalVentas> porVendedor;

  /// Por nombre del producto; "Sin detalle" las ventas antiguas.
  final Map<String, TotalVentas> porProducto;
  final Map<FormaPago, TotalVentas> porFormaPago;

  /// Por dia ("2026-12-17"), en orden.
  final Map<String, TotalVentas> porDia;

  /// Las ventas del periodo, de la mas reciente a la mas antigua.
  final List<Pedido> ventas;

  /// Pedidos marcados como no entregados en el periodo.
  final int noEntregados;

  /// Lo que quedo sin cobrar de las ventas del periodo.
  final TotalVentas porCobrar;
}

DateTime _dia(DateTime fecha) => DateTime(fecha.year, fecha.month, fecha.day);

String _diaIso(DateTime fecha) {
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${fecha.year}-${dos(fecha.month)}-${dos(fecha.day)}';
}

bool _dentro(DateTime? fecha, DateTime desde, DateTime hasta) {
  if (fecha == null) return false;
  final dia = _dia(fecha.toLocal());
  return !dia.isBefore(_dia(desde)) && !dia.isAfter(_dia(hasta));
}

ReporteVentas reporteVentas(
  Iterable<Pedido> pedidos,
  DateTime desde,
  DateTime hasta,
) {
  var total = const TotalVentas();
  var porCobrar = const TotalVentas();
  var noEntregados = 0;
  final porVendedor = <String, TotalVentas>{};
  final porProducto = <String, TotalVentas>{};
  final porFormaPago = <FormaPago, TotalVentas>{};
  final porDia = <String, TotalVentas>{};
  final ventas = <Pedido>[];

  for (final pedido in pedidos) {
    if (pedido.noEntregado &&
        _dentro(
          pedido.fechaNoEntregado ?? pedido.fechaCreacion,
          desde,
          hasta,
        )) {
      noEntregados++;
    }
    final cierre = pedido.cierre;
    if (cierre == null || !_dentro(pedido.fechaCompletado, desde, hasta)) {
      continue;
    }
    ventas.add(pedido);
    final unidades = cierre.productos.isEmpty
        ? cierre.bidones
        : cierre.productos.fold(0, (suma, l) => suma + l.cantidad);
    total = total.mas(unidades: unidades, monto: cierre.precio);
    if (pedido.porCobrar) {
      porCobrar = porCobrar.mas(unidades: unidades, monto: cierre.precio);
    }

    final vendedor = pedido.vendedorEmail.toLowerCase().trim();
    porVendedor[vendedor] = (porVendedor[vendedor] ?? const TotalVentas()).mas(
      unidades: unidades,
      monto: cierre.precio,
    );
    porFormaPago[cierre.formaPago] =
        (porFormaPago[cierre.formaPago] ?? const TotalVentas()).mas(
          unidades: unidades,
          monto: cierre.precio,
        );
    final dia = _diaIso(pedido.fechaCompletado!.toLocal());
    porDia[dia] = (porDia[dia] ?? const TotalVentas()).mas(
      unidades: unidades,
      monto: cierre.precio,
    );

    if (cierre.productos.isEmpty) {
      porProducto['Sin detalle'] =
          (porProducto['Sin detalle'] ?? const TotalVentas()).mas(
            unidades: cierre.bidones,
            monto: cierre.precio,
          );
    } else {
      // El precio es de la venta completa: se reparte segun las unidades.
      var repartido = 0;
      for (final (i, linea) in cierre.productos.indexed) {
        final ultima = i == cierre.productos.length - 1;
        final parte = ultima
            ? cierre.precio - repartido
            : (cierre.precio * linea.cantidad / unidades).round();
        repartido += parte;
        porProducto[linea.nombre] =
            (porProducto[linea.nombre] ?? const TotalVentas()).mas(
              unidades: linea.cantidad,
              monto: parte,
            );
      }
    }
  }

  ventas.sort((a, b) => b.fechaCompletado!.compareTo(a.fechaCompletado!));
  final dias = porDia.keys.toList()..sort();
  return ReporteVentas(
    desde: _dia(desde),
    hasta: _dia(hasta),
    total: total,
    porVendedor: porVendedor,
    porProducto: porProducto,
    porFormaPago: porFormaPago,
    porDia: {for (final dia in dias) dia: porDia[dia]!},
    ventas: ventas,
    noEntregados: noEntregados,
    porCobrar: porCobrar,
  );
}

/// Las ventas del reporte como CSV con `;`, una fila por venta.
String csvVentas(
  ReporteVentas reporte,
  String Function(String correo) nombreVendedor,
) {
  const titulos = [
    'Fecha',
    'Vendedor',
    'Cliente',
    'Dirección',
    'Comuna',
    'Detalle',
    'Unidades',
    'Total',
    'Documento',
    'Forma de pago',
    'Pagado',
  ];
  final filas = <String>[titulos.join(';')];
  for (final pedido in reporte.ventas) {
    final cierre = pedido.cierre!;
    final unidades = cierre.productos.isEmpty
        ? cierre.bidones
        : cierre.productos.fold(0, (suma, l) => suma + l.cantidad);
    final detalle = cierre.productos.isEmpty
        ? '${cierre.bidones} bidones'
        : cierre.productos
              .map((linea) => '${linea.cantidad} x ${linea.nombre}')
              .join(', ');
    filas.add(
      [
        fechaHora(pedido.fechaCompletado!),
        nombreVendedor(pedido.vendedorEmail),
        pedido.cliente,
        pedido.direccion,
        pedido.zona,
        detalle,
        '$unidades',
        '${cierre.precio}',
        cierre.documento.etiqueta,
        cierre.formaPago.etiqueta,
        pedido.pagado ? 'Si' : 'No',
      ].map(celdaCsv).join(';'),
    );
  }
  return filas.join('\r\n');
}
