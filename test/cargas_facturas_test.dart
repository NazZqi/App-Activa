import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:ruteando_app/location_service.dart';
import 'package:ruteando_app/models/carga_vendedor.dart';
import 'package:ruteando_app/models/cliente.dart';
import 'package:ruteando_app/models/facturas.dart';
import 'package:ruteando_app/models/pedido.dart';
import 'package:ruteando_app/models/producto_inventario.dart';
import 'package:ruteando_app/models/rut.dart';
import 'package:ruteando_app/pantalla_pedidos_admin.dart';
import 'package:ruteando_app/pantalla_vendedor.dart';
import 'package:ruteando_app/services/cargas_service.dart';
import 'package:ruteando_app/services/pedidos_service.dart';
import 'package:ruteando_app/widgets/carga_vendedor_dialog.dart';
import 'package:ruteando_app/widgets/stock_vendedores.dart';

const _email = 'vendedor@demo.cl';
final _hoy = DateTime(2026, 12, 17, 12);

ProductoInventario _producto(String id, String nombre) => ProductoInventario(
  id: id,
  nombre: nombre,
  categoria: 'Bidones',
  descripcion: '',
  stockActual: 50,
  stockMinimo: 5,
  unidad: 'unidad',
  precioUnidad: 2500,
  estado: 'Disponible',
);

final _bidon20 = _producto('p20', '20L');
final _bidon10 = _producto('p10', '10L');

Pedido _pendiente(String id) => Pedido(
  id: id,
  vendedorEmail: _email,
  cliente: 'Cliente $id',
  direccion: 'Calle $id',
  telefono: '+56912345678',
  zona: 'Viña del Mar',
  bidonesSolicitados: 2,
  fechaCreacion: DateTime(2026, 1, 1),
);

Pedido _vendido(
  String id, {
  required DateTime cuando,
  List<LineaProducto> productos = const [],
  int bidones = 2,
  int precio = 5000,
  DocumentoVenta documento = DocumentoVenta.boleta,
  DatosFactura? factura,
  bool facturada = false,
}) => Pedido(
  id: id,
  vendedorEmail: _email,
  cliente: 'Cliente $id',
  direccion: 'Calle $id',
  telefono: '+56912345678',
  zona: 'Viña del Mar',
  bidonesSolicitados: bidones,
  fechaCreacion: DateTime(2026, 1, 1),
  fechaCompletado: cuando,
  facturada: facturada,
  cierre: CierrePedido(
    bidones: bidones,
    precio: precio,
    documento: documento,
    formaPago: FormaPago.efectivo,
    productos: productos,
    factura: factura,
  ),
);

Future<void> _abrirVendedor(
  WidgetTester tester,
  MemoriaPedidosRepository pedidos,
  MemoriaCargasRepository cargas,
) async {
  tester.view.physicalSize = const Size(600, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: PantallaVendedor(
        repositorio: pedidos,
        cargas: cargas,
        vendedorEmail: _email,
        nombre: 'Ana',
        ubicar: () async =>
            const UbicacionActual(latitude: -33.1, longitude: -71.5),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('RUT', () {
    test('valida el digito verificador', () {
      expect(esRutValido('76.123.456-7'), isFalse);
      expect(esRutValido('11.111.111-1'), isTrue);
      expect(esRutValido('12345678-5'), isTrue);
      expect(esRutValido('12345678-9'), isFalse);
      expect(esRutValido('abc'), isFalse);
      expect(esRutValido(''), isFalse);
    });

    test('lo formatea con puntos y guion', () {
      expect(formatearRut('111111111'), '11.111.111-1');
      expect(formatearRut('12345678-5'), '12.345.678-5');
    });
  });

  group('resumenCarga', () {
    test('suma lo entregado por producto solo de ese dia', () {
      final filas = resumenCarga(
        [
          CargaVendedor(
            vendedorEmail: _email,
            fecha: _hoy,
            productoId: 'p20',
            productoNombre: '20L',
            cargados: 30,
            retornados: 4,
            danados: 1,
          ),
        ],
        [
          _vendido(
            'a',
            cuando: DateTime(2026, 12, 17, 9),
            bidones: 5,
            productos: const [
              LineaProducto(id: 'p20', nombre: '20L', cantidad: 5),
            ],
          ),
          _vendido(
            'ayer',
            cuando: DateTime(2026, 12, 16, 9),
            productos: const [
              LineaProducto(id: 'p20', nombre: '20L', cantidad: 9),
            ],
          ),
          _vendido('sin', cuando: DateTime(2026, 12, 17, 10), bidones: 3),
        ],
        _hoy,
      );

      expect(filas.map((f) => f.nombre), ['20L', 'Sin detalle']);
      expect(filas[0].cargados, 30);
      expect(filas[0].entregados, 5);
      expect(filas[0].quedan, 24); // 30 - 5 entregados - 1 dañado
      expect(filas[1].entregados, 3);
      expect(filas[1].quedan, 0); // sin producto no resta de la carga
    });
  });

  group('facturas', () {
    test('el precio cobrado incluye IVA', () {
      final partes = desglosarIva(11900);
      expect(partes.neto, 10000);
      expect(partes.iva, 1900);
    });

    test('el CSV lleva los datos de cada factura', () {
      final csv = csvFacturas([
        _vendido(
          'f',
          cuando: DateTime(2026, 12, 17, 9, 5),
          precio: 11900,
          documento: DocumentoVenta.factura,
          productos: const [
            LineaProducto(id: 'p20', nombre: '20L', cantidad: 2),
          ],
          factura: const DatosFactura(
            rut: '76.123.456-7',
            razonSocial: 'Panadería "El Trigo"; SpA',
            giro: 'Panadería',
          ),
        ),
      ], (_) => 'Ana');

      final lineas = csv.split('\r\n');
      expect(lineas.first, startsWith('Fecha;Cliente;Razón social;RUT;Giro'));
      expect(
        lineas[1],
        '17-12-2026 09:05;Cliente f;"Panadería ""El Trigo""; SpA";'
        '76.123.456-7;Panadería;Calle f;Viña del Mar;2 x 20L;10000;1900;'
        '11900;Por facturar;Ana',
      );
    });
  });

  testWidgets('cierra la venta eligiendo productos y guarda lo entregado', (
    tester,
  ) async {
    final pedidos = MemoriaPedidosRepository([_pendiente('a')]);
    final cargas = MemoriaCargasRepository(productos: [_bidon10, _bidon20]);
    await _abrirVendedor(tester, pedidos, cargas);

    await tester.tap(find.text('Completar'));
    await tester.pumpAndSettle();
    // Parte con una linea: el primer producto y la cantidad pedida.
    expect(find.text('Agregar otro producto'), findsOneWidget);

    await tester.tap(find.text('Agregar otro producto'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('20L').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Cantidad').last,
      '3',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Precio total'),
      '12500',
    );
    await tester.tap(find.text('Boleta'));
    await tester.tap(find.text('Efectivo'));
    await tester.pump();
    await tester.ensureVisible(find.text('Marcar como completado'));
    await tester.tap(find.text('Marcar como completado'));
    await tester.pumpAndSettle();

    final cierre = (await pedidos.listar()).single.cierre!;
    expect(cierre.productos.map((l) => '${l.cantidad} ${l.nombre}'), [
      '2 10L',
      '3 20L',
    ]);
    expect(cierre.bidones, 5);
    expect(find.text('Completados hoy (1)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('con factura pide un RUT valido, razon social y giro', (
    tester,
  ) async {
    final pedidos = MemoriaPedidosRepository([_pendiente('a')]);
    final cargas = MemoriaCargasRepository(productos: [_bidon20]);
    await _abrirVendedor(tester, pedidos, cargas);

    await tester.tap(find.text('Completar'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Precio total'),
      '11900',
    );
    await tester.tap(find.text('Factura'));
    await tester.tap(find.text('Transferencia'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'RUT para la factura'),
      '76.123.456-7',
    );
    await tester.ensureVisible(find.text('Marcar como completado'));
    await tester.tap(find.text('Marcar como completado'));
    await tester.pumpAndSettle();
    expect(find.text('RUT no válido'), findsOneWidget);
    expect(find.text('Campo obligatorio'), findsNWidgets(2));
    expect((await pedidos.listar()).single.completado, isFalse);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'RUT para la factura'),
      '111111111',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Razón social'),
      'Panadería El Trigo SpA',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Giro'),
      'Panadería',
    );
    await tester.ensureVisible(find.text('Marcar como completado'));
    await tester.tap(find.text('Marcar como completado'));
    await tester.pumpAndSettle();

    final cierre = (await pedidos.listar()).single.cierre!;
    expect(cierre.factura?.rut, '11.111.111-1');
    expect(cierre.factura?.razonSocial, 'Panadería El Trigo SpA');
    expect(cierre.factura?.giro, 'Panadería');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('el vendedor declara su carga y ve lo que le queda', (
    tester,
  ) async {
    final pedidos = MemoriaPedidosRepository([
      _vendido(
        'a',
        cuando: DateTime.now().subtract(const Duration(minutes: 5)),
        bidones: 4,
        productos: [const LineaProducto(id: 'p20', nombre: '20L', cantidad: 4)],
      ),
    ]);
    final cargas = MemoriaCargasRepository(productos: [_bidon10, _bidon20]);
    await _abrirVendedor(tester, pedidos, cargas);

    await tester.tap(find.text('Mi carga de hoy'));
    await tester.pumpAndSettle();
    expect(find.text('Entregados hoy: 4 · Le quedan: -4'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Cargados').last,
      '20',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Dañados').last, '1');
    await tester.pump();
    expect(find.text('Entregados hoy: 4 · Le quedan: 15'), findsOneWidget);

    await tester.tap(find.text('Guardar carga'));
    await tester.pumpAndSettle();

    final guardadas = await cargas.cargasDelDia(DateTime.now());
    expect(guardadas, hasLength(1));
    expect(guardadas.single.productoNombre, '20L');
    expect(guardadas.single.cargados, 20);
    expect(guardadas.single.danados, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('el admin elige entre los vendedores registrados', (
    tester,
  ) async {
    final pedidos = MemoriaPedidosRepository();
    final cargas = MemoriaCargasRepository(productos: [_bidon20]);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => abrirCargaVendedor(
              context,
              cargas: cargas,
              pedidos: pedidos,
              vendedores: () async => [
                (correo: _email, nombre: 'Ana'),
                (correo: 'beto@demo.cl', nombre: 'Beto'),
              ],
              ahora: () => _hoy,
            ),
            child: const Text('Abrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(
      find.text('Elige un vendedor para ver o anotar su carga.'),
      findsOneWidget,
    );

    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beto').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Cargados'), '12');
    await tester.tap(find.text('Guardar carga'));
    await tester.pumpAndSettle();

    final guardadas = await cargas.cargasDelDia(_hoy);
    expect(guardadas.single.vendedorEmail, 'beto@demo.cl');
    expect(guardadas.single.cargados, 12);
  });

  testWidgets('Inventario resume el stock de cada vendedor', (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cargas = MemoriaCargasRepository(
      productos: [_bidon20],
      cargas: [
        CargaVendedor(
          vendedorEmail: _email,
          fecha: _hoy,
          productoId: 'p20',
          productoNombre: '20L',
          cargados: 30,
          retornados: 2,
          danados: 1,
        ),
      ],
    );
    final pedidos = MemoriaPedidosRepository([
      _vendido(
        'a',
        cuando: DateTime(2026, 12, 17, 9),
        bidones: 5,
        productos: const [LineaProducto(id: 'p20', nombre: '20L', cantidad: 5)],
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StockVendedores(
            cargas: cargas,
            pedidos: pedidos,
            vendedores: () async => [(correo: _email, nombre: 'Ana')],
            ahora: () => _hoy,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('Le quedan 24'), findsOneWidget);
    expect(find.text('30'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  group('pedidos del admin', () {
    final factura = _vendido(
      'f',
      cuando: DateTime(2026, 12, 17, 9),
      precio: 11900,
      documento: DocumentoVenta.factura,
      factura: const DatosFactura(
        rut: '76.123.456-7',
        razonSocial: 'Panadería El Trigo SpA',
        giro: 'Panadería',
      ),
    );

    Future<MemoriaPedidosRepository> abrir(
      WidgetTester tester, {
      List<Pedido>? pedidos,
      Future<bool> Function(String, String)? descargar,
    }) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repositorio = MemoriaPedidosRepository(
        pedidos ?? [factura, _vendido('b', cuando: DateTime(2026, 12, 17, 10))],
        [
          const Cliente(
            nombre: 'Cliente f',
            direccion: 'Calle f',
            zona: 'Viña del Mar',
            telefono: '+56912345678',
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PantallaPedidosAdmin(
            repositorio: repositorio,
            cargarVendedores: () async => [
              {'correo': _email, 'nombre': 'Ana'},
            ],
            ubicar: (_) async => const LatLng(-33.0, -71.0),
            ahora: () => _hoy,
            descargar: descargar,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return repositorio;
    }

    testWidgets(
      'las facturas tienen su propia pestaña, aparte de las boletas',
      (tester) async {
        await abrir(tester);

        expect(find.text('Boletas (1)'), findsOneWidget);
        expect(find.text('Facturas (1)'), findsOneWidget);

        await tester.tap(find.text('Facturas (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Panadería El Trigo SpA'), findsOneWidget);
        expect(find.text('RUT 76.123.456-7 · Giro: Panadería'), findsOneWidget);
        expect(find.text('Neto \$10.000'), findsWidgets);
        expect(find.text('IVA \$1.900'), findsWidgets);
        expect(find.text('Total \$11.900'), findsWidgets);
        expect(find.text('Cliente b'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('marcar facturada guarda los datos en el cliente', (
      tester,
    ) async {
      final repositorio = await abrir(tester);

      await tester.tap(find.text('Facturas (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marcar facturada'));
      await tester.pumpAndSettle();

      expect(
        (await repositorio.listar()).firstWhere((p) => p.id == 'f').facturada,
        isTrue,
      );
      final cliente = (await repositorio.listarClientes()).single;
      expect(cliente.rut, '76.123.456-7');
      expect(cliente.razonSocial, 'Panadería El Trigo SpA');
      expect(cliente.giro, 'Panadería');
      // Ya emitida: sale de "Por facturar" y sigue en "Todas".
      expect(find.text('No hay facturas por emitir.'), findsOneWidget);
      await tester.tap(find.text('Todas (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Deshacer'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('exporta las facturas a Excel', (tester) async {
      String? archivo;
      String? contenido;
      await abrir(
        tester,
        descargar: (nombre, texto) async {
          archivo = nombre;
          contenido = texto;
          return true;
        },
      );

      await tester.tap(find.text('Facturas (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exportar a Excel'));
      await tester.pumpAndSettle();

      expect(archivo, 'facturas_2026-12-17.csv');
      expect(contenido, contains('Panadería El Trigo SpA;76.123.456-7'));
      expect(find.text('Se descargó facturas_2026-12-17.csv.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
