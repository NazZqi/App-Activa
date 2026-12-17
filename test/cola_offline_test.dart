import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ruteando_app/models/pedido.dart';
import 'package:ruteando_app/services/cola_offline.dart';
import 'package:ruteando_app/services/pedidos_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _email = 'ana@demo.cl';

Pedido _pedido(String id) => Pedido(
  id: id,
  vendedorEmail: _email,
  cliente: 'Cliente $id',
  direccion: 'Calle $id',
  telefono: '+56912345678',
  zona: 'Curauma',
  bidonesSolicitados: 2,
  fechaCreacion: DateTime(2026, 1, 1),
);

const _cierre = CierrePedido(
  bidones: 2,
  precio: 5000,
  documento: DocumentoVenta.factura,
  formaPago: FormaPago.porCobrar,
  productos: [LineaProducto(id: 'b20', nombre: 'Bidon 20L', cantidad: 2)],
  factura: DatosFactura(
    rut: '11.111.111-1',
    razonSocial: 'Ana SpA',
    giro: 'Agua',
  ),
);

/// Memoria que se puede dejar "sin señal".
class _ConSenal extends MemoriaPedidosRepository {
  _ConSenal(super.iniciales);

  bool senal = true;

  void _revisar() {
    if (!senal) throw http.ClientException('sin señal');
  }

  @override
  Future<List<Pedido>> listar({String? vendedorEmail}) {
    _revisar();
    return super.listar(vendedorEmail: vendedorEmail);
  }

  @override
  Future<void> completar(Pedido pedido, CierrePedido cierre) {
    _revisar();
    return super.completar(pedido, cierre);
  }

  @override
  Future<void> marcarNoEntregado(Pedido pedido, String motivo) {
    _revisar();
    return super.marcarNoEntregado(pedido, motivo);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('sin señal guarda la venta y la envia al volver', () async {
    final base = _ConSenal([_pedido('a'), _pedido('b')]);
    final repo = RepositorioConCola(base, vendedorEmail: _email);
    await repo.listar(vendedorEmail: _email);

    base.senal = false;
    await repo.completar(_pedido('a'), _cierre);
    await repo.marcarNoEntregado(_pedido('b'), 'Cliente ausente');
    expect(await repo.pendientes(), 2);

    // Sin señal se sigue viendo la ruta, con los cambios ya aplicados.
    final local = await repo.listar(vendedorEmail: _email);
    expect(local.firstWhere((p) => p.id == 'a').completado, isTrue);
    expect(local.firstWhere((p) => p.id == 'b').noEntregado, isTrue);
    expect((await base.listarSinSenal()).every((p) => p.pendiente), isTrue);

    base.senal = true;
    final remota = await repo.listar(vendedorEmail: _email);
    expect(await repo.pendientes(), 0);
    final a = remota.firstWhere((p) => p.id == 'a');
    expect(a.cierre!.factura!.razonSocial, 'Ana SpA');
    expect(a.cierre!.productos.single.cantidad, 2);
    expect(a.porCobrar, isTrue);
    expect(
      remota.firstWhere((p) => p.id == 'b').motivoNoEntrega,
      'Cliente ausente',
    );
  });

  test('un rechazo de la base no se encola', () async {
    final repo = RepositorioConCola(
      MemoriaPedidosRepository(),
      vendedorEmail: _email,
    );
    // El pedido no existe: Memoria no lo cambia, pero tampoco hay falta de red.
    await repo.completar(_pedido('x'), _cierre);
    expect(await repo.pendientes(), 0);
    expect(esFaltaDeSenal(StateError('rls')), isFalse);
    expect(esFaltaDeSenal(http.ClientException('red')), isTrue);
  });
}

extension on _ConSenal {
  /// Lo que hay en la "base", sin pasar por la falta de señal.
  Future<List<Pedido>> listarSinSenal() async {
    final antes = senal;
    senal = true;
    final lista = await listar();
    senal = antes;
    return lista;
  }
}
