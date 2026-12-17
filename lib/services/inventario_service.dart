import 'dart:async';

import '../models/movimiento_inventario.dart';
import '../models/producto_inventario.dart';
import '../persistencia_rutas.dart';
import 'supabase_auth_service.dart';
import 'supabase_rest_service.dart';

class InventarioService {
  static final StreamController<void> _cambiosController =
      StreamController<void>.broadcast();

  Stream<List<ProductoInventario>> observarProductos() async* {
    yield await _cargarProductos();
    yield* _cambiosController.stream.asyncMap((_) => _cargarProductos());
  }

  Stream<List<MovimientoInventario>> obtenerUltimosMovimientos({
    int limite = 8,
  }) async* {
    yield await _cargarMovimientos(limite: limite);
    yield* _cambiosController.stream.asyncMap(
      (_) => _cargarMovimientos(limite: limite),
    );
  }

  Stream<List<MovimientoInventario>> observarUltimosMovimientos({
    int limite = 8,
  }) {
    return obtenerUltimosMovimientos(limite: limite);
  }

  Stream<List<ProductoInventario>> obtenerAlertasStock() {
    return observarProductos().map((productos) {
      return productos
          .where(
            (producto) =>
                producto.stockActual <= ProductoInventario.limiteStockBajo,
          )
          .toList(growable: false);
    });
  }

  Future<List<Map<String, String>>> cargarRepartidoresVinculados() {
    return cargarConductoresVinculados();
  }

  Future<List<ProductoInventario>> listarProductos() {
    return _cargarProductos();
  }

  Future<void> crearProducto(ProductoInventario producto) async {
    final id = producto.id.isNotEmpty
        ? producto.id
        : 'producto_${DateTime.now().microsecondsSinceEpoch}';
    final ahora = DateTime.now();
    final guardado = producto.copyWith(
      id: id,
      creadoEn: producto.creadoEn ?? ahora,
      actualizadoEn: ahora,
    );

    await _guardarProducto(guardado);
    _notificarCambios();
  }

  /// Si cambia el stock, la base anota un "Ajuste" en la misma transaccion:
  /// ningun cambio de stock queda sin movimiento.
  Future<void> actualizarProducto(
    ProductoInventario producto, {
    String responsable = '',
    String email = '',
  }) async {
    await _rpc('ruteando_actualizar_producto', {
      'p_empresa_key': await empresaOperativaKey(),
      'p_producto': _productoPayload(producto),
      'p_responsable': responsable,
      'p_email': email.isNotEmpty
          ? email
          : supabaseAuth.currentUser?.email.toLowerCase() ?? '',
    });
    _notificarCambios();
  }

  Future<void> eliminarProducto(String id) async {
    await supabaseRest.delete(
      'inventario_productos',
      filters: {
        'empresa_key': SupabaseConfig.eq(await empresaOperativaKey()),
        'id': SupabaseConfig.eq(id),
      },
      estricto: true,
    );
    _notificarCambios();
  }

  /// El stock se calcula y guarda en la base en una sola transaccion: dos
  /// administradores a la vez no se pisan.
  Future<void> registrarMovimiento(MovimientoInventario movimiento) async {
    final guardado = MovimientoInventario(
      id: 'movimiento_${DateTime.now().microsecondsSinceEpoch}',
      productoId: movimiento.productoId,
      productoNombre: movimiento.productoNombre,
      tipo: movimiento.tipo,
      cantidad: movimiento.cantidad,
      responsable: movimiento.responsable,
      email: movimiento.email,
      observacion: movimiento.observacion,
      fecha: DateTime.now(),
    );

    await _rpc('ruteando_registrar_movimiento', {
      'p_empresa_key': await empresaOperativaKey(),
      'p_movimiento': guardado.toMap(),
    });
    _notificarCambios();
  }

  Future<void> eliminarMovimiento(MovimientoInventario movimiento) async {
    if (movimiento.id.trim().isEmpty) {
      throw StateError('El movimiento seleccionado no tiene identificador.');
    }

    await _rpc('ruteando_eliminar_movimiento', {
      'p_empresa_key': await empresaOperativaKey(),
      'p_id': movimiento.id,
    });
    _notificarCambios();
  }

  Future<void> _rpc(String funcion, Map<String, dynamic> parametros) async {
    try {
      await supabaseRest.rpc(funcion, parametros);
    } on SupabaseRestException catch (e) {
      // El mensaje de la base ya viene en castellano para el usuario.
      throw StateError(e.message);
    }
  }

  Future<List<ProductoInventario>> _cargarProductos() async {
    final rows = await supabaseRest.select(
      'inventario_productos',
      filters: {'empresa_key': SupabaseConfig.eq(await empresaOperativaKey())},
      order: 'nombre.asc',
    );
    return rows.map(ProductoInventario.fromMap).toList();
  }

  Future<List<MovimientoInventario>> _cargarMovimientos({
    required int limite,
  }) async {
    final rows = await supabaseRest.select(
      'inventario_movimientos',
      filters: {'empresa_key': SupabaseConfig.eq(await empresaOperativaKey())},
      order: 'fecha.desc',
      limit: limite,
    );
    return rows.map(MovimientoInventario.fromMap).toList();
  }

  Future<void> _guardarProducto(ProductoInventario producto) async {
    await supabaseRest.upsert('inventario_productos', {
      'empresa_key': await empresaOperativaKey(),
      ..._productoPayload(producto),
    }, onConflict: 'empresa_key,id');
  }

  Map<String, dynamic> _productoPayload(ProductoInventario producto) {
    return {
      'id': producto.id,
      'nombre': producto.nombre,
      'categoria': producto.categoria,
      'descripcion': producto.descripcion,
      'stockActual': producto.stockActual,
      'stockMinimo': producto.stockMinimo,
      'unidad': producto.unidad,
      'precioUnidad': producto.precioUnidad,
      'estado': producto.estadoCalculado,
      'actualizado': DateTime.now().toIso8601String(),
    };
  }

  void _notificarCambios() {
    _cambiosController.add(null);
  }
}
