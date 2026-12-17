// Demo sin Supabase ni login, con datos de ejemplo en memoria:
//   flutter run -d chrome -t lib/main_demo.dart
// Al recargar la pagina todo vuelve a empezar.
import 'package:flutter/material.dart';

import 'location_service.dart';
import 'models/carga_vendedor.dart';
import 'models/cliente.dart';
import 'models/pedido.dart';
import 'models/producto_inventario.dart';
import 'pantalla_clientes.dart';
import 'pantalla_pedidos_admin.dart';
import 'pantalla_ruta.dart';
import 'pantalla_vendedor.dart';
import 'services/cargas_service.dart';
import 'services/pedidos_service.dart';
import 'widgets/carga_vendedor_dialog.dart';
import 'widgets/stock_vendedores.dart';
import 'colores.dart';
import 'pantalla_reportes.dart';

const _email = 'vendedor@demo.cl';
const _nombre = 'Juan';

/// Lugar inventado donde "anda" el vendedor de la demo (centro de Valparaiso).
const _ubicacionDemo = UbicacionActual(latitude: -33.0472, longitude: -71.6127);

Pedido _ejemplo(
  int orden,
  String cliente,
  String direccion,
  String zona,
  int bidones,
) => Pedido(
  id: 'demo_$orden',
  vendedorEmail: _email,
  cliente: cliente,
  direccion: direccion,
  zona: zona,
  telefono: '+56912345678',
  bidonesSolicitados: bidones,
  orden: orden,
  fechaCreacion: DateTime.now(),
);

/// Ya entregado hoy, para que se vea el avance del repartidor.
Pedido _entregadoHoy() => Pedido(
  id: 'demo_entregado',
  vendedorEmail: _email,
  cliente: 'Panadería La Espiga',
  direccion: 'Av. Argentina 850',
  zona: 'Valparaíso',
  telefono: '+56922223333',
  bidonesSolicitados: 4,
  fechaCreacion: DateTime.now(),
  fechaCompletado: DateTime.now().subtract(const Duration(minutes: 40)),
  cierre: const CierrePedido(
    bidones: 4,
    precio: 10000,
    documento: DocumentoVenta.boleta,
    formaPago: FormaPago.efectivo,
    productos: [LineaProducto(id: 'p20', nombre: 'Bidón 20L', cantidad: 4)],
  ),
);

/// Venta con factura de hoy, para ver la pestaña Facturas.
Pedido _facturaHoy() => Pedido(
  id: 'demo_factura',
  vendedorEmail: _email,
  cliente: 'Oficina Contable',
  direccion: 'Av. Universidad 100',
  zona: 'Curauma',
  telefono: '+56933334444',
  bidonesSolicitados: 6,
  fechaCreacion: DateTime.now(),
  fechaCompletado: DateTime.now().subtract(const Duration(minutes: 20)),
  cierre: const CierrePedido(
    bidones: 6,
    precio: 23800,
    documento: DocumentoVenta.factura,
    formaPago: FormaPago.transferencia,
    productos: [LineaProducto(id: 'p20', nombre: 'Bidón 20L', cantidad: 6)],
    factura: DatosFactura(
      rut: '76.123.456-0',
      razonSocial: 'Oficina Contable SpA',
      giro: 'Servicios contables',
    ),
  ),
);

ProductoInventario _producto(String id, String nombre, String categoria) =>
    ProductoInventario(
      id: id,
      nombre: nombre,
      categoria: categoria,
      descripcion: '',
      stockActual: 40,
      stockMinimo: 5,
      unidad: 'unidad',
      precioUnidad: 2500,
      estado: 'Disponible',
    );

/// Lo que carga un camion de Activa: bidones, agua con gas y dispensadores.
MemoriaCargasRepository cargasDemo() => MemoriaCargasRepository(
  productos: [
    _producto('p20', 'Bidón 20L', 'Bidones'),
    _producto('p10', 'Bidón 10L', 'Bidones'),
    _producto('p5', 'Bidón 5L', 'Bidones'),
    _producto('soda', 'Agua soda', 'Botellas'),
    _producto('d_fc', 'Dispensador agua fría/caliente', 'Accesorios'),
    _producto('d_ped', 'Dispensador de pedestal', 'Accesorios'),
    _producto('d_usb', 'Dispensador recargable USB', 'Accesorios'),
  ],
  cargas: [
    CargaVendedor(
      vendedorEmail: _email,
      fecha: DateTime.now(),
      productoId: 'p20',
      productoNombre: 'Bidón 20L',
      cargados: 30,
    ),
    CargaVendedor(
      vendedorEmail: _email,
      fecha: DateTime.now(),
      productoId: 'p10',
      productoNombre: 'Bidón 10L',
      cargados: 12,
    ),
  ],
);

MemoriaPedidosRepository repositorioDemo() => MemoriaPedidosRepository(
  [
    _entregadoHoy(),
    _facturaHoy(),
    _ejemplo(0, 'Almacén Don Luis', 'Av. Pedro Montt 2050', 'Valparaíso', 3),
    _ejemplo(1, 'Oficina Contable', 'Av. Universidad 320', 'Curauma', 5),
    _ejemplo(2, 'Familia Rojas', '1 Norte 461', 'Viña del Mar', 2),
  ],
  const [
    Cliente(
      nombre: 'Panadería La Espiga',
      direccion: 'Av. Argentina 850',
      zona: 'Valparaíso',
      telefono: '+56922223333',
    ),
    Cliente(
      nombre: 'Peluquería Sol',
      direccion: 'Av. Libertad 500',
      zona: 'Viña del Mar',
      telefono: '+56944445555',
    ),
  ],
)..guardarUbicacion(_email, _ubicacionDemo.latitude, _ubicacionDemo.longitude);

Future<List<Map<String, String>>> _vendedores() async => [
  {'correo': _email, 'nombre': _nombre},
];

void main() =>
    runApp(DemoRuteando(repositorio: repositorioDemo(), cargas: cargasDemo()));

class DemoRuteando extends StatelessWidget {
  DemoRuteando({super.key, required this.repositorio, CargasRepository? cargas})
    : _cargas = cargas ?? cargasDemo();

  final PedidosRepository repositorio;

  /// Productos y carga del camion; sin indicar, los de ejemplo.
  final CargasRepository _cargas;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Activa (demo)',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: azulActiva,
          primary: azulActiva,
        ),
        fontFamily: 'NotoSans',
      ),
      home: Builder(
        builder: (context) => _Menu(
          titulo: 'Demo de Activa',
          logo: true,
          pregunta: '¿Quién quieres ser?',
          opciones: [
            (
              Icons.support_agent,
              'Soy el administrador',
              () => _abrir(context, _inicioAdmin()),
            ),
            (
              Icons.local_shipping,
              'Soy el vendedor',
              () => _abrir(context, _inicioVendedor()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inicioAdmin() => Builder(
    builder: (context) => _Menu(
      titulo: 'Administrador',
      pregunta: '¿Qué quieres hacer?',
      opciones: [
        (
          Icons.receipt_long,
          'Ver y crear pedidos',
          () => _abrir(
            context,
            PantallaPedidosAdmin(
              repositorio: repositorio,
              cargarVendedores: _vendedores,
            ),
          ),
        ),
        (
          Icons.bar_chart,
          'Ver reportes de ventas',
          () => _abrir(
            context,
            PantallaReportes(
              repositorio: repositorio,
              cargarVendedores: _vendedores,
              auditoria: () async => [],
            ),
          ),
        ),
        (
          Icons.inventory_2_outlined,
          'Ver el stock de los vendedores',
          () => _abrir(context, _stockVendedores()),
        ),
        (
          Icons.groups,
          'Ver y crear clientes',
          () => _abrir(context, PantallaClientes(repositorio: repositorio)),
        ),
        (
          Icons.map,
          'Armar la ruta en el mapa',
          () => _abrir(
            context,
            PantallaRuta(
              pedidos: repositorio,
              cargarVendedores: _vendedores,
              demo: true,
            ),
          ),
        ),
      ],
    ),
  );

  /// El resumen de Inventario, solo con lo que se carga en el camion.
  Widget _stockVendedores() => Builder(
    builder: (context) => Scaffold(
      appBar: AppBar(
        title: const Text('Stock de vendedores · hoy'),
        backgroundColor: azulActiva,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: () => abrirCargaVendedor(
                context,
                cargas: _cargas,
                pedidos: repositorio,
                vendedores: () async => [(correo: _email, nombre: _nombre)],
              ),
              icon: const Icon(Icons.local_shipping_outlined),
              label: const Text('Registrar carga'),
            ),
          ),
          const SizedBox(height: 12),
          StockVendedores(
            cargas: _cargas,
            pedidos: repositorio,
            vendedores: () async => [(correo: _email, nombre: _nombre)],
          ),
        ],
      ),
    ),
  );

  Widget _inicioVendedor() => PantallaVendedor(
    cargas: _cargas,
    repositorio: repositorio,
    vendedorEmail: _email,
    nombre: _nombre,
    ubicar: () async => _ubicacionDemo,
  );

  void _abrir(BuildContext context, Widget pantalla) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => pantalla));
  }
}

/// Pantalla con botones grandes, facil de usar para cualquiera.
class _Menu extends StatelessWidget {
  const _Menu({
    required this.titulo,
    required this.pregunta,
    required this.opciones,
    this.logo = false,
  });

  final String titulo;
  final String pregunta;
  final List<(IconData, String, VoidCallback)> opciones;
  final bool logo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(titulo),
        backgroundColor: azulActiva,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (logo) ...[
                  Center(
                    child: Image.asset('imagenes/logo-activa.png', width: 180),
                  ),
                  const SizedBox(height: 24),
                ],
                Text(
                  pregunta,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                for (final (icono, texto, alTocar) in opciones) ...[
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: alTocar,
                    icon: Icon(icono, size: 36),
                    label: Text(texto),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(88),
                      textStyle: const TextStyle(fontSize: 22),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
