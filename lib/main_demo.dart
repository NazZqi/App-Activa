// Demo sin Supabase ni login, con datos de ejemplo en memoria:
//   flutter run -d chrome -t lib/main_demo.dart
// Al recargar la pagina todo vuelve a empezar.
import 'package:flutter/material.dart';

import 'location_service.dart';
import 'models/cliente.dart';
import 'models/pedido.dart';
import 'pantalla_clientes.dart';
import 'pantalla_pedidos_admin.dart';
import 'pantalla_ruta.dart';
import 'pantalla_vendedor.dart';
import 'services/pedidos_service.dart';
import 'colores.dart';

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
  ),
);

MemoriaPedidosRepository repositorioDemo() => MemoriaPedidosRepository(
  [
    _entregadoHoy(),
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

void main() => runApp(DemoRuteando(repositorio: repositorioDemo()));

class DemoRuteando extends StatelessWidget {
  const DemoRuteando({super.key, required this.repositorio});

  final PedidosRepository repositorio;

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

  Widget _inicioVendedor() => PantallaVendedor(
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
