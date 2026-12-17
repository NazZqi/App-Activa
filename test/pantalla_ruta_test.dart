import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'falso_supabase.dart';
import 'package:ruteando_app/pantalla_ruta.dart';
import 'package:ruteando_app/services/supabase_rest_service.dart';

/// Los repartidores viven en Supabase: cada prueba trabaja
/// contra uno en memoria, con las filas que necesita.
FalsoSupabase _supabase(Map<String, List<Map<String, dynamic>>> tablas) {
  final falso = FalsoSupabase(tablas);
  final anterior = falso.instalar();
  addTearDown(() => supabaseRest = anterior);
  return falso;
}

const _empresa = 'empresa_vinculada_usuario_local';

void main() {
  testWidgets(
    'PantallaRuta ya no asigna rutas guardadas y muestra sus paradas',
    (WidgetTester tester) async {
      _supabase({
        'conductores_empresas': [
          {
            'id': _empresa,
            'lista': [
              {
                'nombre': 'Repartidor Uno',
                'rut': '11.111.111-1',
                'correo': 'repartidor1@test.cl',
                'telefono': '+56911111111',
                'empresa': '76.111.222-3',
                'rol': 'repartidor',
              },
            ],
          },
        ],
      });

      await tester.pumpWidget(const MaterialApp(home: PantallaRuta()));
      await tester.pumpAndSettle();

      // Los pedidos se siguen desde Pedidos; Rutas solo ordena.
      expect(find.text('Asignar ruta'), findsNothing);
      expect(find.text('Paradas (1)'), findsOneWidget);

      await tester.tap(find.text('Paradas (1)'));
      await tester.pumpAndSettle();
      expect(
        find.text('Terminal Rodoviario Valparaiso, Chile'),
        findsOneWidget,
      );
    },
  );

  testWidgets('PantallaRuta no permite agregar mas de 25 paradas', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({'rol_usuario_local': 'admin'});
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: PantallaRuta()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Paradas (1)'));
    await tester.pumpAndSettle();

    final agregarParada = find.widgetWithText(OutlinedButton, 'Agregar parada');

    for (var i = 1; i < 25; i++) {
      await tester.ensureVisible(agregarParada);
      await tester.tap(agregarParada);
      await tester.pump();
    }

    await tester.ensureVisible(agregarParada);
    await tester.tap(agregarParada);
    await tester.pump();

    expect(
      find.text(
        'No se pueden agregar mas de 25 paradas por ruta. '
        'Elimina una parada existente antes de agregar otra.',
      ),
      findsWidgets,
    );
  });

  testWidgets('PantallaRuta oculta vista previa de paradas para repartidor', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({'rol_usuario_local': 'repartidor'});

    await tester.pumpWidget(const MaterialApp(home: PantallaRuta()));
    await tester.pumpAndSettle();

    expect(find.text('Paradas por optimizar'), findsNothing);
    expect(find.text('Terminal Rodoviario Valparaiso, Chile'), findsNothing);
  });
}
