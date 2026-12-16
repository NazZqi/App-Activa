import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ruteando_app/directions_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ruteando_app/models/cliente.dart';
import 'package:ruteando_app/models/pedido.dart';
import 'package:ruteando_app/pantalla_ruta.dart';
import 'package:ruteando_app/pantalla_vendedor.dart';
import 'package:ruteando_app/services/pedidos_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _email = 'vendedor@demo.cl';

Pedido _pedido(String id, int orden) => Pedido(
  id: id,
  vendedorEmail: _email,
  cliente: 'Cliente $id',
  direccion: 'Calle $id',
  telefono: '+56912345678',
  zona: 'Viña del Mar',
  bidonesSolicitados: 2,
  orden: orden,
  fechaCreacion: DateTime(2026, 1, 1),
);

Future<void> _abrir(WidgetTester tester, PedidosRepository repositorio) async {
  tester.view.physicalSize = const Size(420, 900);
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

Future<List<String>> _idsRuta(PedidosRepository repositorio) async =>
    ordenarRuta(await repositorio.listar()).map((p) => p.id).toList();

void main() {
  test('una fila completada conserva el cierre', () {
    final pedido = Pedido.desdeFila({
      'id': 'p1',
      'estado': 'completado',
      'bidones': 3,
      'precio': 7500,
      'documento': 'factura',
      'forma_pago': 'link_pago',
    });

    expect(pedido.completado, isTrue);
    expect(pedido.cierre!.formaPago, FormaPago.linkPago);
    expect(formatearPesos(pedido.cierre!.precio), r'$7.500');
    expect(formatearPesos(1234567), r'$1.234.567');
  });

  test('una venta completada no se puede eliminar', () async {
    final repositorio = MemoriaPedidosRepository([_pedido('a', 0)]);
    await repositorio.completar(
      _pedido('a', 0),
      const CierrePedido(
        bidones: 1,
        precio: 2500,
        documento: DocumentoVenta.boleta,
        formaPago: FormaPago.efectivo,
      ),
    );

    await expectLater(repositorio.eliminar('a'), throwsStateError);
    expect(await repositorio.listar(), hasLength(1));
  });

  testWidgets('bajar y priorizar cambian el orden guardado', (tester) async {
    final repositorio = MemoriaPedidosRepository([
      _pedido('a', 0),
      _pedido('b', 1),
      _pedido('c', 2),
    ]);
    await _abrir(tester, repositorio);

    await tester.tap(find.byTooltip('Bajar').first);
    await tester.pumpAndSettle();
    expect(await _idsRuta(repositorio), ['b', 'a', 'c']);

    await tester.tap(find.byTooltip('Marcar prioridad').last);
    await tester.pumpAndSettle();
    expect(await _idsRuta(repositorio), ['c', 'b', 'a']);
  });

  testWidgets('completar exige documento y pago, y guarda la venta', (
    tester,
  ) async {
    final repositorio = MemoriaPedidosRepository([_pedido('a', 0)]);
    await _abrir(tester, repositorio);

    await tester.tap(find.text('Completar'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Precio total'),
      '5000',
    );
    await tester.tap(find.text('Marcar como completado'));
    await tester.pumpAndSettle();
    expect(find.text('Elige el documento y la forma de pago.'), findsOneWidget);

    await tester.tap(find.text('Boleta'));
    await tester.tap(find.text('Transferencia'));
    await tester.tap(find.text('Marcar como completado'));
    await tester.pumpAndSettle();

    final cierre = (await repositorio.listar()).single.cierre!;
    expect(cierre.bidones, 2);
    expect(cierre.precio, 5000);
    expect(cierre.documento, DocumentoVenta.boleta);
    expect(cierre.formaPago, FormaPago.transferencia);
    expect(find.text('Completados hoy (1)'), findsOneWidget);
  });

  testWidgets('el vendedor agrega un pedido a su ruta', (tester) async {
    final repositorio = MemoriaPedidosRepository();
    await _abrir(tester, repositorio);

    await tester.tap(find.byTooltip('Agregar pedido'));
    await tester.pumpAndSettle();
    for (final campo in {
      'Cliente': 'Kiosco',
      'Dirección': 'Calle 1',
      'Comuna o sector': 'Curauma',
      'Teléfono de contacto': '+56911111111',
    }.entries) {
      await tester.enterText(
        find.widgetWithText(TextFormField, campo.key),
        campo.value,
      );
    }
    await tester.ensureVisible(find.text('Guardar pedido'));
    await tester.tap(find.text('Guardar pedido'));
    await tester.pumpAndSettle();

    final pedido = (await repositorio.listar()).single;
    expect(pedido.vendedorEmail, _email);
    expect(find.text('Kiosco'), findsOneWidget);
    expect(find.text('Curauma'), findsOneWidget);
    // El cliente nuevo queda guardado para la proxima vez.
    expect((await repositorio.listarClientes()).single.nombre, 'Kiosco');
  });

  testWidgets('elegir un cliente guardado completa sus datos', (tester) async {
    final repositorio = MemoriaPedidosRepository(const [], const [
      Cliente(
        nombre: 'Panadería',
        direccion: 'Calle 9',
        zona: 'Curauma',
        telefono: '+56922222222',
      ),
    ]);
    await _abrir(tester, repositorio);

    await tester.tap(find.byTooltip('Agregar pedido'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Cliente'),
      'panaderia',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Calle 9, Curauma'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar pedido'));
    await tester.tap(find.text('Guardar pedido'));
    await tester.pumpAndSettle();

    final pedido = (await repositorio.listar()).single;
    expect(pedido.cliente, 'Panadería');
    expect(pedido.direccion, 'Calle 9');
    expect(pedido.telefono, '+56922222222');
    expect(await repositorio.listarClientes(), hasLength(1));
  });

  test('volver a guardar un cliente sin notas no borra las que tenia', () async {
    const base = Cliente(
      nombre: 'Ana',
      direccion: 'Calle 1',
      zona: 'Viña',
      telefono: '+56911111111',
      notas: 'Timbre malo',
    );
    final repositorio = MemoriaPedidosRepository(const [], const [base]);

    await repositorio.guardarClientes([base.conNotas('')], actualizar: true);

    final guardado = (await repositorio.listarClientes()).single;
    expect(guardado.notas, 'Timbre malo');
    expect(Cliente.desdePedido(_pedido('a', 0)).notas, isEmpty);
  });

  test('reconoce los titulos aunque se llamen distinto', () {
    final lectura = leerClientes(
      '\nNombre cliente;Dirección;Comuna;Teléfono\nAna;Calle 1;Viña;+56911111111',
    );

    expect(lectura.clientes.single.nombre, 'Ana');
    expect(lectura.lineasMalas, isEmpty);
  });

  test('la ruta optimizada ordena los pedidos con prioritarios primero', () {
    final ruta = [
      _pedido('a', 0),
      _pedido('b', 1),
      _pedido('c', 2).copyWith(prioridad: true),
      _pedido('d', 3),
    ];
    // Google devolvio b, c, a; d no entro en la ruta.
    final ordenada = aplicarOrdenRuta(ruta, ['b', 'c', 'a']);

    expect(ordenada.map((p) => p.id), ['c', 'b', 'a', 'd']);
    expect(ordenada.map((p) => p.orden), [0, 1, 2, 3]);
  });

  testWidgets('Rutas carga como paradas los pedidos del vendedor', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repositorio = MemoriaPedidosRepository([
      _pedido('a', 0),
      _pedido('b', 1),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: PantallaRuta(
          pedidos: repositorio,
          cargarVendedores: () async => [
            {'correo': _email, 'nombre': 'Ana'},
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cargar pedidos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ana'));
    await tester.pumpAndSettle();

    expect(find.text('Paradas (2)'), findsOneWidget);
    // Sin ruta generada no hay nada que enviar.
    expect(find.text('Enviar orden al vendedor'), findsNothing);
  });

  testWidgets('Rutas envia al vendedor el orden optimizado', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repositorio = MemoriaPedidosRepository([
      _pedido('a', 0),
      _pedido('b', 1),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: PantallaRuta(
          pedidos: repositorio,
          cargarVendedores: () async => [
            {'correo': _email, 'nombre': 'Ana'},
          ],
          // Solo responde la variante que deja la primera parada al final.
          obtenerRutas:
              ({required origen, required destino, paradas = const []}) async {
                final primera = direccionParada(_pedido('a', 0));
                if (destino != primera) return [];
                return [
                  const RutaGoogle(
                    distanciaMetros: 1000,
                    duracionSegundos: 600,
                    puntos: [LatLng(-33, -71), LatLng(-33.1, -71.1)],
                  ),
                ];
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cargar pedidos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ana'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Enviar orden al vendedor'));
    await tester.tap(find.text('Enviar orden al vendedor'));
    await tester.pumpAndSettle();

    final ruta = ordenarRuta(await repositorio.listar(vendedorEmail: _email));
    expect(ruta.map((p) => p.id), ['b', 'a']);

    // Al cambiar el origen la ruta deja de valer.
    await tester.enterText(find.widgetWithText(TextField, 'Origen'), 'Otro');
    await tester.pump();
    expect(find.text('Enviar orden al vendedor'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Rutas usa el menu comun, con acceso a pedidos', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: PantallaRuta()));
    await tester.pumpAndSettle();
    tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
    await tester.pumpAndSettle();

    // Sin sesion el rol es repartidor; el admin ve "Pedidos" en el mismo menu.
    expect(find.text('Mis pedidos'), findsOneWidget);
  });

  testWidgets('si Google falla no queda "Calculando..."', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: PantallaRuta(
          obtenerRutas:
              ({required origen, required destino, paradas = const []}) async =>
                  throw 'REQUEST_DENIED',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Optimizar ruta'));
    await tester.pumpAndSettle();

    expect(find.text('Calculando...'), findsNothing);
  });

  test('lee la lista pegada desde Excel y avisa las filas incompletas', () {
    final lectura = leerClientes(
      'Nombre\tDirección\tComuna\tTeléfono\r\n'
      'Ana\tCalle 1, depto 2\tViña\t+56911111111\r\n'
      'ana \tCalle 1,  depto 2\tViña\t+56911111111\r\n'
      'Beto\t\tViña\t+56933333333\r\n'
      'Carla;Calle 3;Curauma;+56944444444;Timbre malo\r\n',
    );

    expect(lectura.clientes.map((c) => c.nombre), ['ana', 'Carla']);
    expect(lectura.clientes.last.notas, 'Timbre malo');
    expect(lectura.lineasMalas, [4]);
  });
}
