// Demo sin Supabase ni login, con datos de ejemplo en memoria:
//   flutter run -d chrome -t lib/main_demo.dart
import 'package:flutter/material.dart';

import 'models/cliente.dart';
import 'models/pedido.dart';
import 'pantalla_pedidos_admin.dart';
import 'pantalla_vendedor.dart';
import 'services/pedidos_service.dart';

const _email = 'vendedor@demo.cl';

Pedido _ejemplo(
  int orden,
  String cliente,
  String direccion,
  String zona,
  int bidones, {
  bool prioridad = false,
}) => Pedido(
  id: 'demo_$orden',
  vendedorEmail: _email,
  cliente: cliente,
  direccion: direccion,
  zona: zona,
  telefono: '+56912345678',
  bidonesSolicitados: bidones,
  orden: orden,
  prioridad: prioridad,
  fechaCreacion: DateTime.now(),
);

void main() {
  const clientes = [
    Cliente(
      nombre: 'Panadería La Espiga',
      direccion: 'Av. Argentina 850',
      zona: 'Valparaíso',
      telefono: '+56922223333',
    ),
    Cliente(
      nombre: 'Peluquería Sol',
      direccion: 'Calle Valparaíso 512',
      zona: 'Viña del Mar',
      telefono: '+56944445555',
    ),
  ];
  final repositorio = MemoriaPedidosRepository([
    _ejemplo(0, 'Almacén Don Luis', 'Av. Pedro Montt 2050', 'Valparaíso', 3),
    _ejemplo(1, 'Familia Rojas', '1 Norte 461', 'Viña del Mar', 2),
    _ejemplo(2, 'Oficina Contable', 'Av. Universidad 320', 'Curauma', 5),
    _ejemplo(3, 'Jardín Arcoíris', 'Av. Borgoño 14400', 'Curauma', 4),
  ], clientes);

  runApp(
    MaterialApp(
      title: 'Ruteando (demo)',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        fontFamily: 'NotoSans',
      ),
      home: Builder(
        builder: (context) => PantallaVendedor(
          repositorio: repositorio,
          vendedorEmail: _email,
          nombre: 'Vendedor',
          actions: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PantallaPedidosAdmin(
                    repositorio: repositorio,
                    cargarVendedores: () async => [
                      {'correo': _email, 'nombre': 'Vendedor'},
                    ],
                  ),
                ),
              ),
              child: const Text('Admin'),
            ),
          ],
        ),
      ),
    ),
  );
}
