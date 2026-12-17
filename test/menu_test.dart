import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ruteando_app/menu_drawer.dart';

void main() {
  // Sin sesion el rol es repartidor; el menu del admin se ve en la demo.
  testWidgets('el vendedor solo ve sus pedidos', (tester) async {
    final clave = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          key: clave,
          drawer: const AppMenuDrawer(currentRoute: '/mis-pedidos'),
        ),
      ),
    );
    clave.currentState!.openDrawer();
    await tester.pumpAndSettle();

    expect(find.text('Mis pedidos'), findsOneWidget);
    expect(find.text('Mi ruta asignada'), findsNothing);
    expect(find.text('Estado de entregas'), findsNothing);
  });
}
