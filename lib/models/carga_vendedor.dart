import 'pedido.dart';

/// Lo que un vendedor declara de un producto el dia que sale con el camion.
class CargaVendedor {
  const CargaVendedor({
    required this.vendedorEmail,
    required this.fecha,
    required this.productoId,
    required this.productoNombre,
    this.cargados = 0,
    this.retornados = 0,
    this.danados = 0,
  });

  final String vendedorEmail;

  /// Solo cuenta el dia: la hora se ignora.
  final DateTime fecha;
  final String productoId;
  final String productoNombre;
  final int cargados;
  final int retornados;
  final int danados;

  bool get vacia => cargados == 0 && retornados == 0 && danados == 0;

  String get id =>
      '${vendedorEmail.toLowerCase().trim()}_${diaIso(fecha)}_$productoId';

  Map<String, dynamic> aFila() => {
    'id': id,
    'vendedor_email': vendedorEmail.toLowerCase().trim(),
    'fecha': diaIso(fecha),
    'producto_id': productoId,
    'producto_nombre': productoNombre,
    'cargados': cargados,
    'retornados': retornados,
    'danados': danados,
    'actualizado': DateTime.now().toUtc().toIso8601String(),
  };

  factory CargaVendedor.desdeFila(Map<String, dynamic> fila) => CargaVendedor(
    vendedorEmail: fila['vendedor_email']?.toString() ?? '',
    fecha: DateTime.tryParse(fila['fecha']?.toString() ?? '') ?? DateTime.now(),
    productoId: fila['producto_id']?.toString() ?? '',
    productoNombre: fila['producto_nombre']?.toString() ?? '',
    cargados: _entero(fila['cargados']),
    retornados: _entero(fila['retornados']),
    danados: _entero(fila['danados']),
  );

  static int _entero(Object? valor) =>
      valor is num ? valor.toInt() : int.tryParse('$valor') ?? 0;
}

/// "2026-12-17": el dia de [fecha] como lo guarda la base de datos.
String diaIso(DateTime fecha) {
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${fecha.year}-${dos(fecha.month)}-${dos(fecha.day)}';
}

bool mismoDia(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Producto sin detalle: ventas cerradas antes de elegir productos.
const productoSinDetalle = '_sin_detalle';

/// Una fila del resumen de un vendedor: un producto en el dia.
class FilaCarga {
  const FilaCarga({
    required this.productoId,
    required this.nombre,
    this.cargados = 0,
    this.entregados = 0,
    this.retornados = 0,
    this.danados = 0,
  });

  final String productoId;
  final String nombre;
  final int cargados;
  final int entregados;
  final int retornados;
  final int danados;

  /// Ventas sin producto: no se pueden restar de ninguna carga.
  bool get sinDetalle => productoId == productoSinDetalle;

  /// Lo que todavia va en el camion.
  int get quedan => sinDetalle ? 0 : cargados - entregados - danados;
}

/// Resumen de un vendedor en [dia]: cargas declaradas y entregas de sus
/// pedidos cerrados ese dia, una fila por producto (los que no se pudieron
/// asignar a un producto quedan en "Sin detalle", al final).
List<FilaCarga> resumenCarga(
  Iterable<CargaVendedor> cargas,
  Iterable<Pedido> pedidos,
  DateTime dia,
) {
  final nombres = <String, String>{};
  final cargados = <String, int>{};
  final retornados = <String, int>{};
  final danados = <String, int>{};
  final entregados = <String, int>{};

  for (final carga in cargas) {
    if (!mismoDia(carga.fecha, dia)) continue;
    nombres[carga.productoId] = carga.productoNombre;
    cargados[carga.productoId] =
        (cargados[carga.productoId] ?? 0) + carga.cargados;
    retornados[carga.productoId] =
        (retornados[carga.productoId] ?? 0) + carga.retornados;
    danados[carga.productoId] =
        (danados[carga.productoId] ?? 0) + carga.danados;
  }

  for (final pedido in pedidos) {
    final fecha = pedido.fechaCompletado;
    final cierre = pedido.cierre;
    if (cierre == null || fecha == null || !mismoDia(fecha, dia)) continue;
    if (cierre.productos.isEmpty) {
      nombres[productoSinDetalle] = 'Sin detalle';
      entregados[productoSinDetalle] =
          (entregados[productoSinDetalle] ?? 0) + cierre.bidones;
      continue;
    }
    for (final linea in cierre.productos) {
      nombres.putIfAbsent(linea.id, () => linea.nombre);
      entregados[linea.id] = (entregados[linea.id] ?? 0) + linea.cantidad;
    }
  }

  final filas = [
    for (final entrada in nombres.entries)
      FilaCarga(
        productoId: entrada.key,
        nombre: entrada.value,
        cargados: cargados[entrada.key] ?? 0,
        entregados: entregados[entrada.key] ?? 0,
        retornados: retornados[entrada.key] ?? 0,
        danados: danados[entrada.key] ?? 0,
      ),
  ];
  filas.sort((a, b) {
    if (a.productoId == productoSinDetalle) return 1;
    if (b.productoId == productoSinDetalle) return -1;
    return a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase());
  });
  return filas;
}
