import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ruteando_app/models/pedido.dart';
import 'package:ruteando_app/models/reporte.dart';
import 'package:ruteando_app/pantalla_reportes.dart';
import 'package:ruteando_app/services/pedidos_service.dart';

Pedido _venta(
  String id,
  DateTime cuando, {
  String vendedor = 'ana@demo.cl',
  int precio = 6000,
  FormaPago pago = FormaPago.efectivo,
  List<LineaProducto> productos = const [],
  bool pagado = true,
}) => Pedido(
  id: id,
  vendedorEmail: vendedor,
  cliente: 'Cliente $id',
  direccion: 'Calle $id',
  telefono: '+56912345678',
  zona: 'Curauma',
  bidonesSolicitados: 2,
  fechaCreacion: cuando,
  fechaCompletado: cuando,
  pagado: pagado,
  cierre: CierrePedido(
    bidones: 2,
    precio: precio,
    documento: DocumentoVenta.boleta,
    formaPago: pago,
    productos: productos,
  ),
);

final _pedidos = [
  _venta(
    'a',
    DateTime(2026, 12, 17, 10),
    productos: const [
      LineaProducto(id: 'b20', nombre: 'Bidon 20L', cantidad: 2),
      LineaProducto(id: 'b10', nombre: 'Bidon 10L', cantidad: 1),
    ],
  ),
  _venta(
    'b',
    DateTime(2026, 12, 16, 9),
    vendedor: 'beto@demo.cl',
    precio: 4000,
    pago: FormaPago.porCobrar,
    pagado: false,
  ),
  // Fuera del periodo.
  _venta('c', DateTime(2026, 11, 1, 9), precio: 99999),
  Pedido(
    id: 'd',
    vendedorEmail: 'ana@demo.cl',
    cliente: 'Cliente d',
    direccion: 'Calle d',
    telefono: '+56912345678',
    zona: 'Curauma',
    bidonesSolicitados: 1,
    fechaCreacion: DateTime(2026, 12, 17, 8),
    noEntregado: true,
    fechaNoEntregado: DateTime(2026, 12, 17, 11),
  ),
];

void main() {
  test('resume las ventas del periodo por vendedor, producto y pago', () {
    final reporte = reporteVentas(
      _pedidos,
      DateTime(2026, 12, 11),
      DateTime(2026, 12, 17),
    );

    expect(reporte.total.ventas, 2);
    expect(reporte.total.monto, 10000);
    expect(reporte.total.unidades, 5);
    expect(reporte.total.promedio, 5000);
    expect(reporte.porVendedor['ana@demo.cl']!.monto, 6000);
    expect(reporte.porVendedor['beto@demo.cl']!.monto, 4000);
    // El precio de la venta se reparte segun las unidades de cada producto.
    expect(reporte.porProducto['Bidon 20L']!.monto, 4000);
    expect(reporte.porProducto['Bidon 10L']!.monto, 2000);
    expect(reporte.porProducto['Sin detalle']!.unidades, 2);
    expect(reporte.porFormaPago[FormaPago.porCobrar]!.monto, 4000);
    expect(reporte.porCobrar.monto, 4000);
    expect(reporte.noEntregados, 1);
    expect(reporte.porDia.keys, ['2026-12-16', '2026-12-17']);
    expect(reporte.ventas.map((p) => p.id), ['a', 'b']);
  });

  test('el CSV trae una fila por venta', () {
    final reporte = reporteVentas(
      _pedidos,
      DateTime(2026, 12, 11),
      DateTime(2026, 12, 17),
    );
    final lineas = csvVentas(reporte, (c) => c.split('@').first).split('\r\n');

    expect(lineas, hasLength(3));
    expect(lineas.first, startsWith('Fecha;Vendedor;Cliente'));
    expect(lineas[2], contains('beto;Cliente b'));
    expect(lineas[2], endsWith('Por cobrar;No'));
  });

  test('la auditoria lista las columnas que cambiaron', () {
    final evento = EventoAuditoria.desdeFila({
      'tabla': 'pedidos',
      'registro_id': 'p1',
      'accion': 'update',
      'usuario': 'jefe@demo.cl',
      'fecha': '2026-12-17T12:00:00Z',
      'antes': {'cliente': 'Ana', 'zona': 'Curauma', 'actualizado': 'x'},
      'despues': {
        'cliente': 'Ana Maria',
        'zona': 'Curauma',
        'actualizado': 'y',
      },
    });
    expect(evento.cambios, ['cliente']);
  });

  testWidgets('la pantalla muestra los totales y exporta', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? descargado;

    await tester.pumpWidget(
      MaterialApp(
        home: PantallaReportes(
          repositorio: MemoriaPedidosRepository(_pedidos),
          cargarVendedores: () async => [
            {'correo': 'ana@demo.cl', 'nombre': 'Ana'},
            {'correo': 'beto@demo.cl', 'nombre': 'Beto'},
          ],
          auditoria: () async => [
            EventoAuditoria(
              tabla: 'pedidos',
              registroId: 'p1',
              accion: 'delete',
              usuario: 'ana@demo.cl',
              fecha: DateTime(2026, 12, 17, 9),
            ),
          ],
          ahora: () => DateTime(2026, 12, 17, 18),
          descargar: (nombre, contenido) async {
            descargado = nombre;
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(r'$10.000'), findsOneWidget);
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('Bidon 20L'), findsOneWidget);

    await tester.tap(find.text('Hoy'));
    await tester.pumpAndSettle();
    expect(find.text(r'$6.000'), findsWidgets);

    await tester.tap(find.byTooltip('Exportar ventas'));
    await tester.pumpAndSettle();
    expect(descargado, 'ventas_2026-12-17_a_2026-12-17.csv');

    await tester.tap(find.text('Actividad'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Borrado en pedidos'), findsOneWidget);
    expect(find.textContaining('Ana · 17/12/2026'), findsOneWidget);
  });
}
