import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ruteando_app/models/cliente.dart';
import 'package:ruteando_app/models/pedido.dart';
import 'package:ruteando_app/pantalla_clientes.dart';
import 'package:ruteando_app/pantalla_vendedor.dart';
import 'package:ruteando_app/services/pedidos_service.dart';

const _vendedor = 'ana@activa.cl';

Pedido _pedido(
  String id,
  String cliente, {
  String direccion = 'Av. Uno 100',
  int? precio,
  int bidones = 2,
  DateTime? completado,
}) => Pedido(
  id: id,
  vendedorEmail: _vendedor,
  cliente: cliente,
  direccion: direccion,
  telefono: '+56911112222',
  zona: 'Viña del Mar',
  bidonesSolicitados: bidones,
  fechaCreacion: DateTime(2026, 1, 1),
  cierre: precio == null
      ? null
      : CierrePedido(
          bidones: bidones,
          precio: precio,
          documento: DocumentoVenta.boleta,
          formaPago: FormaPago.efectivo,
        ),
  fechaCompletado: completado,
);

const _rosa = Cliente(
  nombre: 'Rosa Pérez',
  direccion: 'Av. Uno 100',
  zona: 'Viña del Mar',
  telefono: '+56911112222',
  notas: 'Portón verde',
);

Future<void> _abrir(WidgetTester tester, Widget pantalla) async {
  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: pantalla));
  await tester.pumpAndSettle();
}

void main() {
  test('el resumen cuenta solo pedidos completados, por cliente', () {
    final resumen = resumenCompras([
      _pedido('1', 'rosa pérez', precio: 5000, completado: DateTime(2026, 3)),
      _pedido('2', 'Rosa Pérez ', precio: 7500, completado: DateTime(2026, 5)),
      _pedido('3', 'Rosa Pérez'), // pendiente: no cuenta
      _pedido('4', 'Otro', precio: 1000, completado: DateTime(2026, 4)),
    ]);

    final rosa = resumen[_rosa.id]!;
    expect(rosa.compras, 2);
    expect(rosa.bidones, 4);
    expect(rosa.total, 12500);
    expect(rosa.ultima, DateTime(2026, 5));
    expect(resumen.length, 2);
  });

  testWidgets('el admin ve cada cliente con sus compras', (tester) async {
    final repositorio = MemoriaPedidosRepository(
      [
        _pedido('1', 'Rosa Pérez', precio: 5000, completado: DateTime(2026, 3)),
        _pedido('2', 'Rosa Pérez', precio: 7500, completado: DateTime(2026, 5)),
      ],
      [
        _rosa,
        const Cliente(
          nombre: 'Luis Soto',
          direccion: 'Calle Dos 5',
          zona: 'Valparaíso',
          telefono: '+56933334444',
        ),
      ],
    );

    await _abrir(tester, PantallaClientes(repositorio: repositorio));

    expect(find.text('Rosa Pérez'), findsOneWidget);
    expect(find.text('Luis Soto'), findsOneWidget);
    expect(find.text(r'$12.500'), findsOneWidget);
    expect(find.text('Última compra'), findsOneWidget);
    expect(find.text('01/05/2026'), findsOneWidget);
    expect(find.text('Nuevo cliente'), findsOneWidget);
    expect(find.text('Cargar desde Excel'), findsOneWidget);
  });

  testWidgets('el buscador filtra la tabla', (tester) async {
    final repositorio = MemoriaPedidosRepository(const [], [
      _rosa,
      const Cliente(
        nombre: 'Luis Soto',
        direccion: 'Calle Dos 5',
        zona: 'Valparaíso',
        telefono: '+56933334444',
      ),
    ]);
    await _abrir(tester, PantallaClientes(repositorio: repositorio));

    await tester.enterText(find.byType(TextField), 'luis');
    await tester.pumpAndSettle();

    expect(find.text('Luis Soto'), findsOneWidget);
    expect(find.text('Rosa Pérez'), findsNothing);
  });

  testWidgets('el admin crea un cliente y uno repetido no se duplica', (
    tester,
  ) async {
    final repositorio = MemoriaPedidosRepository(const [], [_rosa]);
    await _abrir(tester, PantallaClientes(repositorio: repositorio));

    Future<void> crear(String nombre, String direccion) async {
      await tester.tap(find.text('Nuevo cliente'));
      await tester.pumpAndSettle();
      final campos = find.byType(TextFormField);
      await tester.enterText(campos.at(0), nombre);
      await tester.enterText(campos.at(1), direccion);
      await tester.enterText(campos.at(2), 'Concón');
      await tester.enterText(campos.at(3), '+56955556666');
      await tester.tap(find.text('Guardar cliente'));
      await tester.pumpAndSettle();
    }

    await crear('Marta Díaz', 'Pasaje Tres 9');
    expect((await repositorio.listarClientes()).length, 2);
    expect(find.text('Marta Díaz'), findsOneWidget);

    await crear('marta díaz', 'pasaje tres 9');
    expect((await repositorio.listarClientes()).length, 2);
    expect(find.text('Ese cliente ya existe.'), findsOneWidget);
  });

  testWidgets('el admin corrige el teléfono y borra las notas', (tester) async {
    final repositorio = MemoriaPedidosRepository(
      [_pedido('1', 'Rosa Pérez', precio: 5000, completado: DateTime(2026, 3))],
      [_rosa],
    );
    await _abrir(tester, PantallaClientes(repositorio: repositorio));

    await tester.tap(find.text('Rosa Pérez'));
    await tester.pumpAndSettle();
    expect(find.text('Compras (1)'), findsOneWidget);
    expect(find.text('Notas: Portón verde'), findsOneWidget);

    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();
    final campos = find.byType(TextFormField);
    // Nombre y dirección no se pueden cambiar.
    expect(tester.widget<TextFormField>(campos.at(0)).enabled, isFalse);
    expect(tester.widget<TextFormField>(campos.at(1)).enabled, isFalse);
    await tester.enterText(campos.at(3), '+56900000000');
    await tester.enterText(campos.at(4), '');
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();

    final guardado = (await repositorio.listarClientes()).single;
    expect(guardado.telefono, '+56900000000');
    expect(guardado.notas, isEmpty);
    expect(find.text('Cliente actualizado.'), findsOneWidget);
  });

  test('corregir un cliente que no existe falla', () async {
    final repositorio = MemoriaPedidosRepository();

    expect(() => repositorio.actualizarCliente(_rosa), throwsStateError);
  });

  testWidgets('el repartidor crea un cliente desde su pantalla', (
    tester,
  ) async {
    final repositorio = MemoriaPedidosRepository();
    await _abrir(
      tester,
      PantallaVendedor(
        repositorio: repositorio,
        vendedorEmail: _vendedor,
        nombre: 'Ana',
      ),
    );

    await tester.tap(find.byTooltip('Nuevo cliente'));
    await tester.pumpAndSettle();
    final campos = find.byType(TextFormField);
    await tester.enterText(campos.at(0), 'Marta Díaz');
    await tester.enterText(campos.at(1), 'Pasaje Tres 9');
    await tester.enterText(campos.at(2), 'Concón');
    await tester.enterText(campos.at(3), '+56955556666');
    await tester.tap(find.text('Guardar cliente'));
    await tester.pumpAndSettle();

    final clientes = await repositorio.listarClientes();
    expect(clientes.single.nombre, 'Marta Díaz');
    expect(find.text('Cliente guardado.'), findsOneWidget);
  });
}
