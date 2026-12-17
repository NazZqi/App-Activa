import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:ruteando_app/models/pedido.dart';
import 'package:ruteando_app/pantalla_pedidos_admin.dart';
import 'package:ruteando_app/pantalla_vendedor.dart';
import 'package:ruteando_app/services/pedidos_service.dart';

const _email = 'vendedor@demo.cl';

Pedido _pedido(String id, {int orden = 0}) => Pedido(
  id: id,
  vendedorEmail: _email,
  cliente: 'Cliente $id',
  direccion: 'Calle $id',
  telefono: '+56912345678',
  zona: 'Curauma',
  bidonesSolicitados: 2,
  orden: orden,
  fechaCreacion: DateTime(2026, 1, 1),
);

Future<void> _abrirVendedor(
  WidgetTester tester,
  PedidosRepository repositorio,
) async {
  tester.view.physicalSize = const Size(420, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: PantallaVendedor(
        repositorio: repositorio,
        vendedorEmail: _email,
        nombre: 'Ana',
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _abrirAdmin(
  WidgetTester tester,
  PedidosRepository repositorio,
) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: PantallaPedidosAdmin(
        repositorio: repositorio,
        cargarVendedores: () async => [
          {'correo': _email, 'nombre': 'Ana'},
          {'correo': 'beto@demo.cl', 'nombre': 'Beto'},
        ],
        ubicar: (_) async => const LatLng(-33.0, -71.0),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('lee de la base el "no entregado" y el cobro pendiente', () {
    final noEntregado = Pedido.desdeFila({
      'id': 'x',
      'estado': 'no_entregado',
      'motivo_no_entrega': 'Cliente ausente',
      'bidones_solicitados': 1,
    });
    expect(noEntregado.noEntregado, isTrue);
    expect(noEntregado.pendiente, isFalse);
    expect(noEntregado.motivoNoEntrega, 'Cliente ausente');
    expect(ordenarRuta([noEntregado]), isEmpty);

    final fiado = Pedido.desdeFila({
      'id': 'y',
      'estado': 'completado',
      'bidones': 1,
      'precio': 3000,
      'documento': 'boleta',
      'forma_pago': 'por_cobrar',
      'completado': '2026-12-17T12:00:00Z',
      'pagado': false,
    });
    expect(fiado.porCobrar, isTrue);
    expect(fiado.cierre!.formaPago, FormaPago.porCobrar);

    // Las filas de antes de la columna "pagado" se cobraron al momento.
    expect(
      Pedido.desdeFila({
        'id': 'z',
        'estado': 'completado',
        'bidones': 1,
        'precio': 3000,
        'documento': 'boleta',
        'forma_pago': 'efectivo',
        'completado': '2026-12-17T12:00:00Z',
      }).pagado,
      isTrue,
    );
  });

  testWidgets('el vendedor marca un pedido como no entregado', (tester) async {
    final repositorio = MemoriaPedidosRepository([
      _pedido('a'),
      _pedido('b', orden: 1),
    ]);
    await _abrirVendedor(tester, repositorio);

    await tester.tap(find.text('No entregado').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cliente ausente'));
    await tester.pumpAndSettle();

    final a = (await repositorio.listar()).firstWhere((p) => p.id == 'a');
    expect(a.noEntregado, isTrue);
    expect(a.motivoNoEntrega, 'Cliente ausente');
    expect(find.textContaining('1 pendientes'), findsOneWidget);
    expect(find.text('No entregados (1)'), findsOneWidget);
  });

  testWidgets('una venta por cobrar la cobra el administrador', (tester) async {
    final repositorio = MemoriaPedidosRepository([_pedido('a')]);
    await _abrirVendedor(tester, repositorio);

    await tester.tap(find.text('Completar'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Precio total'),
      '5000',
    );
    await tester.tap(find.text('Boleta'));
    await tester.tap(find.text('Por cobrar'));
    await tester.tap(find.text('Marcar como completado'));
    await tester.pumpAndSettle();
    expect((await repositorio.listar()).single.porCobrar, isTrue);

    await _abrirAdmin(tester, repositorio);
    await tester.tap(find.text('Fiado por cobrar (1)'));
    await tester.pumpAndSettle();
    expect(find.text(r'Total por cobrar: $5.000'), findsOneWidget);

    await tester.tap(find.text('Cobrado'));
    await tester.pumpAndSettle();
    final venta = (await repositorio.listar()).single;
    expect(venta.pagado, isTrue);
    expect(venta.fechaPagado, isNotNull);
    expect(find.text('Fiado por cobrar (0)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('el admin vuelve a la ruta un pedido no entregado', (
    tester,
  ) async {
    final repositorio = MemoriaPedidosRepository([
      _pedido('a').copyWith(noEntregado: true, motivoNoEntrega: 'Cerrado'),
    ]);
    await _abrirAdmin(tester, repositorio);

    await tester.tap(find.text('Entregas fallidas (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cerrado'), findsOneWidget);

    await tester.tap(find.byTooltip('Volver a la ruta'));
    await tester.pumpAndSettle();

    final pedido = (await repositorio.listar()).single;
    expect(pedido.pendiente, isTrue);
    expect(pedido.motivoNoEntrega, isEmpty);
    expect(find.text('Entregas fallidas (0)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('las pestañas vacías explican qué se cuenta en ellas', (
    tester,
  ) async {
    final repositorio = MemoriaPedidosRepository([_pedido('a')]);
    await _abrirAdmin(tester, repositorio);

    await tester.tap(find.text('Entregas fallidas (0)'));
    await tester.pumpAndSettle();
    expect(find.text('No hay entregas fallidas.'), findsOneWidget);
    expect(find.textContaining('Los pendientes están en En ruta'), findsOneWidget);

    await tester.tap(find.text('Fiado por cobrar (0)'));
    await tester.pumpAndSettle();
    expect(find.text('No hay ventas fiadas por cobrar.'), findsOneWidget);
    expect(find.textContaining('hasta que las marques como cobradas'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('el admin corrige y reasigna un pedido', (tester) async {
    final repositorio = MemoriaPedidosRepository([_pedido('a')]);
    await _abrirAdmin(tester, repositorio);

    await tester.tap(find.byTooltip('Editar'));
    await tester.pumpAndSettle();
    expect(find.text('Editar pedido'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Dirección'),
      'Calle nueva 123',
    );
    await tester.tap(find.text('Ana').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beto').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar cambios'));
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();

    final pedido = (await repositorio.listar()).single;
    expect(pedido.direccion, 'Calle nueva 123');
    expect(pedido.vendedorEmail, 'beto@demo.cl');
    expect(pedido.id, 'a');
    await tester.pumpWidget(const SizedBox());
  });
}
