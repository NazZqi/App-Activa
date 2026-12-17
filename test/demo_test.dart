import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ruteando_app/main_demo.dart';

void main() {
  testWidgets('la demo abre los dos roles sin cuenta', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(DemoRuteando(repositorio: repositorioDemo()));

    await tester.tap(find.text('Soy el vendedor'));
    await tester.pumpAndSettle();
    expect(find.text('Hola, Juan'), findsOneWidget);
    expect(find.textContaining('Compartiendo tu ubicacion'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Soy el administrador'));
    await tester.pumpAndSettle();
    expect(find.text('Armar la ruta en el mapa'), findsNothing);
    await tester.tap(find.text('Ver y crear pedidos'));
    await tester.pumpAndSettle();
    expect(find.text('Pedidos y repartidores'), findsOneWidget);
    expect(find.byTooltip('Cuenta'), findsNothing);
  });
}
