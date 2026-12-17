import 'package:flutter/foundation.dart' show debugPrint;

import '../models/cliente.dart';
import '../models/pedido.dart';
import 'supabase_rest_service.dart';

/// Acceso a pedidos. Los errores se propagan: una venta no puede perderse en
/// silencio.
abstract class PedidosRepository {
  /// Todos los pedidos si [vendedorEmail] es nulo.
  Future<List<Pedido>> listar({String? vendedorEmail});

  Future<void> crear(Pedido pedido);

  /// Guarda posicion y prioridad de cada pedido de la ruta.
  Future<void> guardarOrden(List<Pedido> ruta);

  Future<void> completar(Pedido pedido, CierrePedido cierre);

  /// Solo el administrador: marca (o desmarca) que la factura ya se emitio.
  Future<void> marcarFacturada(Pedido pedido, bool facturada);

  /// Solo pedidos sin vender: una venta completada no se borra.
  Future<void> eliminar(String id);

  /// El vendedor fue y no pudo entregar; sale de la ruta.
  Future<void> marcarNoEntregado(Pedido pedido, String motivo);

  /// Solo el administrador: un "no entregado" vuelve a la ruta.
  Future<void> reprogramar(Pedido pedido);

  /// Solo el administrador: corrige los datos o lo reasigna a otro vendedor.
  Future<void> actualizarPedido(Pedido pedido);

  /// Solo el administrador: registra (o deshace) el cobro de una venta
  /// por cobrar.
  Future<void> marcarPagado(Pedido pedido, bool pagado);

  Future<List<Cliente>> listarClientes();

  /// Reemplaza la posicion del vendedor; no se guarda historial.
  Future<void> guardarUbicacion(String vendedorEmail, double lat, double lng);

  Future<Ubicacion?> ubicacion(String vendedorEmail);

  /// Las de varios vendedores en una sola consulta, por correo en minusculas.
  /// Quien no tiene posicion no aparece.
  Future<Map<String, Ubicacion>> ubicaciones(List<String> correos);

  /// Corrige telefono, comuna y notas de un cliente (solo el administrador
  /// tiene permiso); el nombre y la direccion forman su identidad.
  Future<void> actualizarCliente(Cliente cliente);

  /// Guarda los que no existan; con [actualizar] tambien corrige los que ya
  /// estan (solo el administrador tiene permiso).
  Future<void> guardarClientes(
    List<Cliente> clientes, {
    bool actualizar = false,
  });
}

class SupabasePedidosRepository implements PedidosRepository {
  SupabasePedidosRepository({SupabaseRestService? rest})
    : _rest = rest ?? supabaseRest;

  static const _tabla = 'pedidos';

  final SupabaseRestService _rest;

  @override
  Future<List<Pedido>> listar({String? vendedorEmail}) async {
    final filas = await _rest.select(
      _tabla,
      filters: {
        if (vendedorEmail != null)
          'vendedor_email': SupabaseConfig.eq(
            vendedorEmail.toLowerCase().trim(),
          ),
      },
      order: 'creado.desc',
      estricto: true,
    );
    return filas.map(Pedido.desdeFila).toList();
  }

  static const _tablaUbicaciones = 'ubicaciones_vendedores';

  @override
  Future<void> guardarUbicacion(String vendedorEmail, double lat, double lng) {
    return _rest.upsert(
      _tablaUbicaciones,
      {
        'email': vendedorEmail.toLowerCase().trim(),
        'lat': lat,
        'lng': lng,
        'actualizado': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'email',
      estricto: true,
    );
  }

  @override
  Future<Ubicacion?> ubicacion(String vendedorEmail) async {
    final filas = await _rest.select(
      _tablaUbicaciones,
      filters: {'email': SupabaseConfig.eq(vendedorEmail.toLowerCase().trim())},
      limit: 1,
      estricto: true,
    );
    if (filas.isEmpty) return null;
    return _ubicacionDesdeFila(filas.first);
  }

  @override
  Future<Map<String, Ubicacion>> ubicaciones(List<String> correos) async {
    if (correos.isEmpty) return {};
    final lista = [
      for (final correo in correos) '"${correo.toLowerCase().trim()}"',
    ].join(',');
    final filas = await _rest.select(
      _tablaUbicaciones,
      filters: {'email': 'in.($lista)'},
      estricto: true,
    );
    final resultado = <String, Ubicacion>{};
    for (final fila in filas) {
      // Una fila mala no debe ocultar a los demas.
      try {
        resultado[fila['email'] as String] = _ubicacionDesdeFila(fila);
      } catch (e) {
        debugPrint('Ubicacion ilegible de ${fila['email']}: $e');
      }
    }
    return resultado;
  }

  static Ubicacion _ubicacionDesdeFila(Map<String, dynamic> fila) => Ubicacion(
    lat: (fila['lat'] as num).toDouble(),
    lng: (fila['lng'] as num).toDouble(),
    actualizado: DateTime.parse(fila['actualizado'] as String),
  );

  @override
  Future<void> crear(Pedido pedido) {
    return _rest.insert(_tabla, pedido.aFilaNueva(), estricto: true);
  }

  @override
  Future<void> guardarOrden(List<Pedido> ruta) async {
    if (ruta.isEmpty) return;
    // Toda la ruta en una sola transaccion: no queda a medio ordenar.
    final cambiados = await _rest.rpc('ruteando_guardar_orden', {
      'p_orden': [
        for (final pedido in ruta)
          {
            'id': pedido.id,
            'orden': pedido.orden,
            'prioridad': pedido.prioridad,
          },
      ],
    });
    if (cambiados is num && cambiados < ruta.length) {
      throw StateError('Algunos pedidos ya no estaban en la ruta.');
    }
  }

  @override
  Future<void> completar(Pedido pedido, CierrePedido cierre) {
    return _actualizar(pedido.id, {
      'estado': 'completado',
      'bidones': cierre.bidones,
      'precio': cierre.precio,
      'documento': cierre.documento.valor,
      'forma_pago': cierre.formaPago.valor,
      // Sin productos no se envia la columna: las ventas sin detalle siguen
      // funcionando aunque la base aun no la tenga.
      if (cierre.productos.isNotEmpty)
        'productos': [for (final linea in cierre.productos) linea.aMapa()],
      if (cierre.factura != null) ...{
        'factura_rut': cierre.factura!.rut,
        'factura_razon_social': cierre.factura!.razonSocial,
        'factura_giro': cierre.factura!.giro,
      },
      'completado': DateTime.now().toUtc().toIso8601String(),
    });
  }

  @override
  Future<void> marcarFacturada(Pedido pedido, bool facturada) async {
    final filas = await _rest.update(
      _tabla,
      {'facturada': facturada},
      filters: {'id': SupabaseConfig.eq(pedido.id)},
    );
    if (filas.isEmpty) {
      throw StateError('El pedido ${pedido.id} no se pudo actualizar.');
    }
  }

  @override
  Future<void> eliminar(String id) async {
    final filas = await _rest.deleteDevolviendo(
      _tabla,
      filters: {'id': SupabaseConfig.eq(id), 'estado': 'neq.completado'},
    );
    if (filas.isEmpty) {
      throw StateError('El pedido $id ya no estaba pendiente.');
    }
  }

  @override
  Future<void> marcarNoEntregado(Pedido pedido, String motivo) {
    return _actualizar(pedido.id, {
      'estado': 'no_entregado',
      'motivo_no_entrega': motivo.trim(),
      'no_entregado': DateTime.now().toUtc().toIso8601String(),
    });
  }

  @override
  Future<void> reprogramar(Pedido pedido) {
    return _actualizar(pedido.id, {
      'estado': 'pendiente',
      'motivo_no_entrega': '',
      'no_entregado': null,
    });
  }

  @override
  Future<void> actualizarPedido(Pedido pedido) {
    return _actualizar(pedido.id, {
      'vendedor_email': pedido.vendedorEmail.toLowerCase().trim(),
      'cliente': pedido.cliente,
      'direccion': pedido.direccion,
      'telefono': pedido.telefono,
      'zona': pedido.zona,
      'notas': pedido.notas,
      'bidones_solicitados': pedido.bidonesSolicitados,
      'prioridad': pedido.prioridad,
      'orden': pedido.orden,
    });
  }

  @override
  Future<void> marcarPagado(Pedido pedido, bool pagado) {
    return _actualizar(pedido.id, {
      'pagado': pagado,
      'pagado_en': pagado ? DateTime.now().toUtc().toIso8601String() : null,
    });
  }

  @override
  Future<List<Cliente>> listarClientes() async {
    // Supabase entrega como maximo 1000 filas por consulta.
    const pagina = 1000;
    final clientes = <Cliente>[];
    while (true) {
      final filas = await _rest.select(
        'clientes',
        filters: {'offset': '${clientes.length}'},
        limit: pagina,
        order: 'nombre,id',
        estricto: true,
      );
      clientes.addAll(filas.map(Cliente.desdeFila));
      if (filas.length < pagina) return clientes;
    }
  }

  @override
  Future<void> actualizarCliente(Cliente cliente) async {
    final filas = await _rest.update(
      'clientes',
      {
        'zona': cliente.zona,
        'telefono': cliente.telefono,
        // Aqui si se envian vacias: asi se pueden borrar las notas.
        'notas': cliente.notas,
        // Los datos de factura son opcionales: vacios quedan en NULL.
        'rut': cliente.rut.isEmpty ? null : cliente.rut,
        'razon_social': cliente.razonSocial.isEmpty
            ? null
            : cliente.razonSocial,
        'giro': cliente.giro.isEmpty ? null : cliente.giro,
      },
      filters: {'id': SupabaseConfig.eq(cliente.id)},
    );
    // Sin permiso (RLS) Supabase responde 200 con cero filas.
    if (filas.isEmpty) {
      throw StateError('El cliente ${cliente.nombre} no se pudo actualizar.');
    }
  }

  @override
  Future<void> guardarClientes(
    List<Cliente> clientes, {
    bool actualizar = false,
  }) async {
    final filas = [for (final cliente in clientes) cliente.aFila()];
    // Supabase exige las mismas columnas en todas las filas de un envio.
    final grupos = <String, List<Map<String, dynamic>>>{};
    for (final fila in filas) {
      final columnas = (fila.keys.toList()..sort()).join(',');
      grupos.putIfAbsent(columnas, () => []).add(fila);
    }
    for (final grupo in grupos.values) {
      await _rest.insertarVarios(
        'clientes',
        grupo,
        onConflict: 'id',
        actualizar: actualizar,
      );
    }
  }

  Future<void> _actualizar(String id, Map<String, dynamic> datos) async {
    final filas = await _rest.update(
      _tabla,
      datos,
      filters: {'id': SupabaseConfig.eq(id)},
    );
    // Sin permiso (RLS) Supabase responde 200 con cero filas.
    if (filas.isEmpty) {
      throw StateError('El pedido $id no se pudo actualizar.');
    }
  }
}

/// Repositorio en memoria para la demo y las pruebas.
class MemoriaPedidosRepository implements PedidosRepository {
  MemoriaPedidosRepository([
    Iterable<Pedido> iniciales = const [],
    Iterable<Cliente> clientes = const [],
  ]) : _pedidos = [...iniciales],
       _clientes = {for (final cliente in clientes) cliente.id: cliente};

  final List<Pedido> _pedidos;
  final Map<String, Cliente> _clientes;

  @override
  Future<List<Cliente>> listarClientes() async =>
      _clientes.values.toList()..sort((a, b) => a.nombre.compareTo(b.nombre));

  @override
  Future<void> actualizarCliente(Cliente cliente) async {
    if (!_clientes.containsKey(cliente.id)) {
      throw StateError('El cliente ${cliente.nombre} no se pudo actualizar.');
    }
    _clientes[cliente.id] = cliente;
  }

  @override
  Future<void> guardarClientes(
    List<Cliente> clientes, {
    bool actualizar = false,
  }) async {
    for (final cliente in clientes) {
      final anterior = _clientes[cliente.id];
      if (anterior == null) {
        _clientes[cliente.id] = cliente;
      } else if (actualizar) {
        _clientes[cliente.id] = cliente.notas.isEmpty
            ? cliente.conNotas(anterior.notas)
            : cliente;
      }
    }
  }

  @override
  Future<List<Pedido>> listar({String? vendedorEmail}) async => [
    for (final pedido in _pedidos)
      if (vendedorEmail == null || pedido.vendedorEmail == vendedorEmail)
        pedido,
  ];

  final Map<String, Ubicacion> _ubicaciones = {};

  @override
  Future<void> guardarUbicacion(
    String vendedorEmail,
    double lat,
    double lng,
  ) async {
    _ubicaciones[vendedorEmail.toLowerCase().trim()] = Ubicacion(
      lat: lat,
      lng: lng,
      actualizado: DateTime.now(),
    );
  }

  @override
  Future<Ubicacion?> ubicacion(String vendedorEmail) async =>
      _ubicaciones[vendedorEmail.toLowerCase().trim()];

  @override
  Future<Map<String, Ubicacion>> ubicaciones(List<String> correos) async => {
    for (final correo in correos)
      correo.toLowerCase().trim(): ?_ubicaciones[correo.toLowerCase().trim()],
  };

  @override
  Future<void> crear(Pedido pedido) async => _pedidos.add(pedido);

  @override
  Future<void> guardarOrden(List<Pedido> ruta) async {
    ruta.forEach(_reemplazar);
  }

  @override
  Future<void> completar(Pedido pedido, CierrePedido cierre) async {
    final pagado = cierre.formaPago != FormaPago.porCobrar;
    _reemplazar(
      pedido.copyWith(
        cierre: cierre,
        fechaCompletado: DateTime.now(),
        pagado: pagado,
        fechaPagado: pagado ? DateTime.now() : null,
      ),
    );
  }

  @override
  Future<void> marcarNoEntregado(Pedido pedido, String motivo) async {
    _reemplazar(
      pedido.copyWith(
        noEntregado: true,
        motivoNoEntrega: motivo.trim(),
        fechaNoEntregado: DateTime.now(),
      ),
    );
  }

  @override
  Future<void> reprogramar(Pedido pedido) async {
    _reemplazar(pedido.reprogramado());
  }

  @override
  Future<void> actualizarPedido(Pedido pedido) async {
    _reemplazar(pedido);
  }

  @override
  Future<void> marcarPagado(Pedido pedido, bool pagado) async {
    _reemplazar(
      pedido.copyWith(
        pagado: pagado,
        fechaPagado: pagado ? DateTime.now() : null,
      ),
    );
  }

  @override
  Future<void> marcarFacturada(Pedido pedido, bool facturada) async {
    _reemplazar(pedido.copyWith(facturada: facturada));
  }

  @override
  Future<void> eliminar(String id) async {
    final antes = _pedidos.length;
    _pedidos.removeWhere((pedido) => pedido.id == id && !pedido.completado);
    if (_pedidos.length == antes) {
      throw StateError('El pedido $id ya no estaba pendiente.');
    }
  }

  void _reemplazar(Pedido pedido) {
    final indice = _pedidos.indexWhere((item) => item.id == pedido.id);
    if (indice != -1) _pedidos[indice] = pedido;
  }
}
