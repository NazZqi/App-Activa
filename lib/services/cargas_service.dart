import '../models/carga_vendedor.dart';
import '../models/producto_inventario.dart';
import 'supabase_rest_service.dart';

/// Acceso a las cargas que declaran los vendedores. Los errores se propagan:
/// una carga no puede perderse en silencio.
abstract class CargasRepository {
  /// Los productos que creo el administrador.
  Future<List<ProductoInventario>> listarProductos();

  /// Cargas de [dia]; las de todos los vendedores si [vendedorEmail] es nulo.
  Future<List<CargaVendedor>> cargasDelDia(
    DateTime dia, {
    String? vendedorEmail,
  });

  /// Guarda las cargas (una por producto); las que ya existen se reemplazan.
  Future<void> guardarCargas(List<CargaVendedor> cargas);
}

class SupabaseCargasRepository implements CargasRepository {
  SupabaseCargasRepository({SupabaseRestService? rest})
    : _rest = rest ?? supabaseRest;

  static const _tabla = 'cargas_vendedor';

  final SupabaseRestService _rest;

  @override
  Future<List<ProductoInventario>> listarProductos() async {
    // Sin filtrar por empresa: el vendedor no tiene la clave de la empresa
    // del administrador y los permisos ya limitan lo que ve.
    final filas = await _rest.select(
      'inventario_productos',
      order: 'nombre.asc',
      estricto: true,
    );
    return filas.map(ProductoInventario.fromMap).toList();
  }

  @override
  Future<List<CargaVendedor>> cargasDelDia(
    DateTime dia, {
    String? vendedorEmail,
  }) async {
    final filas = await _rest.select(
      _tabla,
      filters: {
        'fecha': SupabaseConfig.eq(diaIso(dia)),
        if (vendedorEmail != null)
          'vendedor_email': SupabaseConfig.eq(
            vendedorEmail.toLowerCase().trim(),
          ),
      },
      estricto: true,
    );
    return filas.map(CargaVendedor.desdeFila).toList();
  }

  @override
  Future<void> guardarCargas(List<CargaVendedor> cargas) {
    return _rest.insertarVarios(
      _tabla,
      [for (final carga in cargas) carga.aFila()],
      onConflict: 'id',
      actualizar: true,
    );
  }
}

/// Repositorio en memoria para la demo y las pruebas.
class MemoriaCargasRepository implements CargasRepository {
  MemoriaCargasRepository({
    Iterable<ProductoInventario> productos = const [],
    Iterable<CargaVendedor> cargas = const [],
  }) : _productos = [...productos],
       _cargas = {for (final carga in cargas) carga.id: carga};

  final List<ProductoInventario> _productos;
  final Map<String, CargaVendedor> _cargas;

  @override
  Future<List<ProductoInventario>> listarProductos() async => [..._productos];

  @override
  Future<List<CargaVendedor>> cargasDelDia(
    DateTime dia, {
    String? vendedorEmail,
  }) async => [
    for (final carga in _cargas.values)
      if (mismoDia(carga.fecha, dia) &&
          (vendedorEmail == null ||
              carga.vendedorEmail.toLowerCase().trim() ==
                  vendedorEmail.toLowerCase().trim()))
        carga,
  ];

  @override
  Future<void> guardarCargas(List<CargaVendedor> cargas) async {
    for (final carga in cargas) {
      _cargas[carga.id] = carga;
    }
  }
}
